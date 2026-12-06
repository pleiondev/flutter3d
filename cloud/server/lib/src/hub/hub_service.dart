/// The model hub's server: the `hello` and `resolve` answers `HubClient` in
/// `flutter3d_hub` reads, the files they name, and publishing.
///
/// **The client's own types write the answers.** `HubHello` and `HubModel`
/// from `flutter3d_hub` are what the client parses, so their `toJson` is what
/// the server sends; a field renamed on one side cannot drift from the other.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart' show ModelFormat, sniffModelFormat;
import 'package:flutter3d_hub/flutter3d_hub.dart';

import 'hub_store.dart';

/// How the hub is run: what it calls itself, where its mirror is, and what
/// it lets one account and one address do.
final class HubSettings {
  /// Settings for a hub calling itself [server].
  const HubSettings({
    required this.server,
    this.mirrors = const <Uri>[],
    this.quotaBytes = 1024 * 1024 * 1024,
    this.uploadLimitBytes = 100 * 1024 * 1024,
    this.requestsPerMinute = 120,
    this.token,
  });

  /// The name `hello` gives, for a message: `models.pleion.dev`.
  final String server;

  /// The static copies `hello` announces, in the order a client tries them.
  final List<Uri> mirrors;

  /// The most bytes one account may publish, all its versions together.
  final int quotaBytes;

  /// The largest file one publish takes, in bytes.
  final int uploadLimitBytes;

  /// How many requests one address may make in a minute before it is
  /// answered 429. Counted at the origin, which a CDN only reaches on a miss,
  /// so this is the rate limit on uncached requests.
  final int requestsPerMinute;

  /// What `Authorization: Bearer …` says for the operator: publishing as
  /// `pleion` from a tool, and withdrawing. Null: nobody can withdraw.
  final String? token;
}

/// Who is asking to publish or change a version.
final class HubCaller {
  /// [owner], as records name accounts; a [moderator] may withdraw.
  const HubCaller(this.owner, {this.moderator = false});

  /// `user:<id>`, or `pleion` for the operator.
  final String owner;

  /// Whether this caller may withdraw any version and change any state.
  final bool moderator;
}

/// One publish: the file and what is said about it.
final class HubPublish {
  /// [bytes] published by [caller] under [license].
  const HubPublish({
    required this.caller,
    required this.bytes,
    required this.license,
    this.uuid,
    this.name,
    this.author,
  });

  final HubCaller caller;
  final Uint8List bytes;
  final String? license;

  /// The model this is a new version of; null for a new model.
  final String? uuid;
  final String? name;
  final String? author;
}

/// What the hub answers one request with: a status, then a JSON body or a
/// file, and how long the answer may be kept.
final class HubAnswer {
  /// An answer with a JSON [body].
  const HubAnswer.json(this.status, Map<String, Object?> this.body, this.cache)
    : file = null,
      contentType = 'application/json; charset=utf-8';

  /// An answer with a [file].
  const HubAnswer.file(File this.file, this.contentType, this.cache)
    : status = 200,
      body = null;

  final int status;
  final Map<String, Object?>? body;
  final File? file;
  final String contentType;

  /// The `Cache-Control` header.
  final String cache;
}

/// The `Cache-Control` of a file: its name is its hash, so it never changes.
const String hubImmutable = 'public, max-age=31536000, immutable';

/// The `Cache-Control` of a `resolve` answer: a version never changes, but
/// it can be withdrawn, and a withdrawal should reach every edge in an hour.
/// A stale answer is still better than none when the origin is down.
const String hubAnswerCache = 'public, max-age=3600, stale-if-error=604800';

const String _helloCache = 'public, max-age=300';
const String _missCache = 'public, max-age=60';
const int _longestText = 200;
const int _longestReport = 4000;

/// The hub over a [DirectoryHubStore], answering as `HttpHubServer` asks.
final class HubService {
  /// A hub serving [store] by [settings].
  HubService({
    required this.store,
    required this.settings,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DirectoryHubStore store;
  final HubSettings settings;
  final DateTime Function() _clock;

  /// `GET hello.json`.
  HubAnswer hello(String? protocol) {
    if (_refusedProtocol(protocol) case final refused?) return refused;
    return HubAnswer.json(
      200,
      HubHello(
        protocol: HubProtocol.version,
        server: settings.server,
        mirrors: settings.mirrors,
      ).toJson(),
      _helloCache,
    );
  }

  /// `GET models/<uuid>/<version>.json`.
  Future<HubAnswer> resolve(
    String uuid,
    String version,
    String? protocol,
  ) async {
    if (_refusedProtocol(protocol) case final refused?) return refused;
    final number = RegExp(r'^[1-9][0-9]{0,8}$').hasMatch(version)
        ? int.parse(version)
        : null;
    final record = number == null ? null : await store.version(uuid, number);
    if (record == null) {
      return refusal(
        404,
        HubRefusal.notFound,
        'there is no version $version of hub model $uuid.',
        cache: _missCache,
      );
    }
    if (record.state == HubVersionState.withdrawn) {
      return refusal(
        410,
        HubRefusal.withdrawn,
        record.note ?? 'it was taken out of circulation.',
        cache: hubAnswerCache,
      );
    }
    return HubAnswer.json(200, answerOf(record), hubAnswerCache);
  }

  /// `GET blobs/<sha256>.<format>`: the bytes of a version that is not
  /// withdrawn.
  Future<HubAnswer> blob(String name) async {
    final match = RegExp(
      r'^([0-9a-f]{64})\.([a-z0-9]{1,16})$',
    ).firstMatch(name);
    final file = match == null ? null : await store.blob(match.group(1)!);
    if (match == null || file == null) {
      return refusal(
        404,
        HubRefusal.notFound,
        'no file is published as $name.',
        cache: _missCache,
      );
    }
    return HubAnswer.file(file, contentTypeOf(match.group(2)!), hubImmutable);
  }

  /// `POST /api/v1/hub/models`: files a new model, or a new version of one
  /// the caller published, and answers its pinned reference.
  Future<HubAnswer> publish(HubPublish request) async {
    final license = request.license?.trim() ?? '';
    if (license.isEmpty) {
      return _said(
        422,
        'a model is published under a licence: send license=<SPDX id or '
        'text>.',
      );
    }
    for (final (field, value) in <(String, String?)>[
      ('license', license),
      ('name', request.name),
      ('author', request.author),
    ]) {
      if ((value?.length ?? 0) > _longestText) {
        return _said(422, '$field is longer than $_longestText characters.');
      }
    }
    final bytes = request.bytes;
    if (bytes.isEmpty) return _said(422, 'the file is empty.');
    if (bytes.length > settings.uploadLimitBytes) {
      return _said(
        413,
        'the file has ${bytes.length} bytes, past the limit of '
        '${settings.uploadLimitBytes}.',
      );
    }
    final format = hubFormatOf(bytes);
    if (format == null) {
      return _said(
        422,
        'a hub model is one self-contained file, a .glb or an .f3d, and this '
        'is neither.',
      );
    }
    final uuid = request.uuid;
    if (uuid != null && !hubUuidPattern.hasMatch(uuid)) {
      return _said(422, '"$uuid" is not a hub model id.');
    }
    final used = await store.bytesOf(request.caller.owner);
    if (used + bytes.length > settings.quotaBytes) {
      return _said(
        413,
        'this account has published $used bytes, and this file would take '
        'it past its quota of ${settings.quotaBytes}.',
      );
    }
    final HubVersionRecord record;
    try {
      record = await store.add(
        NewHubVersion(
          uuid: uuid,
          bytes: bytes,
          format: format,
          license: license,
          owner: request.caller.owner,
          publishedAt: _clock(),
          author: _blankToNull(request.author),
          name: _blankToNull(request.name),
        ),
      );
    } on HubStoreRefusal catch (refused) {
      return _said(uuid == null ? 422 : 403, refused.message);
    }
    final model = answerOf(record);
    return HubAnswer.json(201, <String, Object?>{
      ...model,
      'reference': '${record.reference}#sha256=${record.sha256}',
    }, 'no-store');
  }

  /// `POST /api/v1/hub/models/<uuid>/<n>/state`: hides a version from the
  /// catalogue or shows it again (its publisher or a moderator), or
  /// withdraws it (a moderator).
  Future<HubAnswer> changeState(
    HubCaller caller,
    String uuid,
    int version,
    String stateName, {
    String? note,
  }) async {
    final state = HubVersionState.values.asNameMap()[stateName];
    if (state == null) {
      return _said(422, 'state is one of public, hidden and withdrawn.');
    }
    final record = await store.version(uuid, version);
    if (record == null) {
      return _said(404, 'there is no hub model $uuid@$version.');
    }
    if (!caller.moderator &&
        (record.owner != caller.owner || state == HubVersionState.withdrawn)) {
      return _said(
        403,
        state == HubVersionState.withdrawn
            ? 'withdrawing a version is for moderators; its publisher can '
                  'hide it.'
            : '$uuid@$version was published from another account.',
      );
    }
    if (record.state == HubVersionState.withdrawn) {
      return _said(409, '$uuid@$version was withdrawn, and stays withdrawn.');
    }
    final changed = await store.setState(uuid, version, state, note: note);
    return HubAnswer.json(200, changed!.toJson()..remove('owner'), 'no-store');
  }

  /// `POST /api/v1/hub/models/<uuid>/<n>/report`: a reader says a version
  /// should not be on the hub. Anybody may; it files the report for a
  /// moderator and changes nothing about the version, so a report cannot be
  /// used to take a model down.
  Future<HubAnswer> report(
    String uuid,
    int version, {
    required String? reason,
    String? details,
    String? contact,
  }) async {
    final why = HubReportReason.values.asNameMap()[reason];
    if (why == null) {
      return _said(
        422,
        'reason is one of ${HubReportReason.values.map((r) => r.name).join(', ')}.',
      );
    }
    if ((details?.length ?? 0) > _longestReport ||
        (contact?.length ?? 0) > _longestText) {
      return _said(
        422,
        'details take at most $_longestReport characters, contact '
        '$_longestText.',
      );
    }
    final filed = await store.addReport(
      uuid,
      version,
      why,
      details: details,
      contact: contact,
      at: _clock(),
    );
    if (filed == null) {
      return _said(404, 'there is no hub model $uuid@$version.');
    }
    return HubAnswer.json(201, <String, Object?>{
      'id': filed.id,
      'reference': '$uuid@$version',
    }, 'no-store');
  }

  /// `GET /api/v1/hub/reports`: the reports, newest first, for a moderator.
  Future<HubAnswer> reports(HubCaller caller) async {
    if (!caller.moderator) return _said(403, 'reports are for moderators.');
    return HubAnswer.json(200, <String, Object?>{
      'reports': <Object?>[
        for (final report in await store.reports()) report.toJson(),
      ],
    }, 'no-store');
  }

  /// The caller [authorization] names when it carries [HubSettings.token],
  /// or null. Compared in full whatever the first difference.
  HubCaller? operatorOf(String? authorization) {
    final token = settings.token;
    if (token == null) return null;
    final header = authorization ?? '';
    final given = utf8.encode(
      header.startsWith('Bearer ') ? header.substring(7) : '',
    );
    final wanted = utf8.encode(token);
    final difference = Iterable<int>.generate(wanted.length).fold<int>(
      given.length ^ wanted.length,
      (int sum, int i) => sum | (wanted[i] ^ (i < given.length ? given[i] : 0)),
    );
    return difference == 0 ? const HubCaller('pleion', moderator: true) : null;
  }

  /// [record]'s `resolve` answer, its file named relative to the answer, so
  /// a mirror that copies both serves its own copy.
  static Map<String, Object?> answerOf(HubVersionRecord record) => HubModel(
    protocol: HubProtocol.version,
    reference: HubReference(uuid: record.uuid, version: record.version),
    sha256: record.sha256,
    bytes: record.bytes,
    format: record.format,
    url: Uri.parse(blobPathOf(record, from: 'models/x/')),
    license: record.license,
    author: record.author,
    name: record.name,
  ).toJson();

  /// Where [record]'s file is, relative to [from] (a directory of the tree,
  /// `''` for the root).
  static String blobPathOf(HubVersionRecord record, {String from = ''}) =>
      '${'../' * '/'.allMatches(from).length}blobs/${record.sha256}.'
      '${record.format}';

  /// A `refusal` answer for [reason], saying [message].
  static HubAnswer refusal(
    int status,
    HubRefusal reason,
    String message, {
    String cache = 'no-store',
  }) => HubAnswer.json(status, refusalJson(reason, message), cache);

  /// A `refusal` body, as `hubRefusalFromJson` reads one.
  static Map<String, Object?> refusalJson(HubRefusal reason, String message) =>
      <String, Object?>{
        'protocol': '${HubProtocol.version}',
        'reason': reason.name,
        'message': message,
      };

  HubAnswer? _refusedProtocol(String? protocol) {
    if (protocol == null) return null;
    final version = HubProtocolVersion.tryParse(protocol);
    if (version != null && HubProtocol.version.reads(version)) return null;
    return refusal(
      400,
      HubRefusal.protocol,
      '${settings.server} speaks protocol ${HubProtocol.version}, and the '
      'request names "$protocol".',
    );
  }

  static HubAnswer _said(int status, String message) =>
      HubAnswer.json(status, <String, Object?>{'error': message}, 'no-store');

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

/// `glb` or `f3d` for a file the hub takes, or null.
String? hubFormatOf(Uint8List bytes) {
  final sniffed = sniffModelFormat(bytes);
  if (sniffed == ModelFormat.f3d) return 'f3d';
  // A glTF that is not a GLB is JSON naming files beside it.
  final glb =
      bytes.length >= 4 &&
      bytes[0] == 0x67 &&
      bytes[1] == 0x6C &&
      bytes[2] == 0x54 &&
      bytes[3] == 0x46;
  return sniffed == ModelFormat.gltf && glb ? 'glb' : null;
}

/// The `Content-Type` of a hub file by its format.
String contentTypeOf(String format) => switch (format) {
  'glb' => 'model/gltf-binary',
  _ => 'application/octet-stream',
};
