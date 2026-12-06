/// The model hub's store: every published version of every model, and the
/// bytes they name.
///
/// **Files, not rows.** A version is immutable once published, the answers
/// the hub gives are a function of the versions alone, and the static mirror
/// is a byte copy of what the server serves; a directory tree holds all three
/// with nothing to keep in step, can be backed up with `rsync`, and is what
/// `tool/hub_mirror.dart` reads to write the mirror.
///
/// ```text
/// <root>/versions/<uuid>/<n>.json   a HubVersionRecord
/// <root>/blobs/<sha256>             the file, by its own hash
/// <root>/reports/<id>.json          a HubReport, for a moderator to read
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Where a published version stands. Only [public] and [hidden] answer with
/// the file; nothing ever goes back to being unpublished.
enum HubVersionState {
  /// In the catalogue and resolvable.
  public,

  /// Out of the catalogue, still resolvable: a reference written into
  /// somebody's code keeps working. What an author does instead of deleting.
  hidden,

  /// Out of circulation: resolving it answers `withdrawn` with the note, and
  /// the file is not served. A moderator's decision (a report, a DMCA
  /// notice); the record stays, so the reference is still named.
  withdrawn,
}

/// Why a reader reports a version.
enum HubReportReason {
  /// The reporter holds the copyright, or acts for who does: a DMCA notice's
  /// first line. The content policy says what a notice must carry.
  copyright,

  /// Unlawful, or harmful to somebody who is named in it.
  illegal,

  /// Abusive, hateful or sexual in a way the content policy turns away.
  abuse,

  /// Anything else; the details say what.
  other,
}

/// One report of one version, as the store keeps it for a moderator.
final class HubReport {
  /// A report [id] of [uuid]@[version], made at [reportedAt].
  const HubReport({
    required this.id,
    required this.uuid,
    required this.version,
    required this.reason,
    required this.reportedAt,
    this.details,
    this.contact,
  });

  /// Reads a report the store wrote; throws a [FormatException] for one it
  /// did not.
  factory HubReport.fromJson(Map<String, Object?> json) {
    T field<T>(String key) => json[key] is T
        ? json[key] as T
        : throw FormatException('a hub report has no "$key"');
    return HubReport(
      id: field<String>('id'),
      uuid: field<String>('uuid'),
      version: field<int>('version'),
      reason: HubReportReason.values.byName(field<String>('reason')),
      reportedAt: DateTime.parse(field<String>('reportedAt')),
      details: json['details'] as String?,
      contact: json['contact'] as String?,
    );
  }

  /// The report's own name: its time and a random tail, so a listing sorts
  /// by when it was made.
  final String id;

  /// The model reported.
  final String uuid;

  /// The version reported.
  final int version;

  /// Why.
  final HubReportReason reason;

  /// When it was made, UTC.
  final DateTime reportedAt;

  /// What the reporter says: for a copyright report the work, where it is
  /// and the statements the content policy asks for.
  final String? details;

  /// How a moderator can reach the reporter, as the reporter wrote it; never
  /// shown to anybody else.
  final String? contact;

  /// The report as the store writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'uuid': uuid,
    'version': version,
    'reason': reason.name,
    'reportedAt': reportedAt.toUtc().toIso8601String(),
    'details': ?details,
    'contact': ?contact,
  };
}

/// One published version of one model, as the store keeps it.
final class HubVersionRecord {
  /// A record of [uuid]@[version].
  const HubVersionRecord({
    required this.uuid,
    required this.version,
    required this.sha256,
    required this.bytes,
    required this.format,
    required this.license,
    required this.owner,
    required this.publishedAt,
    this.author,
    this.name,
    this.state = HubVersionState.public,
    this.note,
  });

  /// Reads a record the store wrote; throws a [FormatException] for one it
  /// did not.
  factory HubVersionRecord.fromJson(Map<String, Object?> json) {
    T field<T>(String key) => json[key] is T
        ? json[key] as T
        : throw FormatException('a hub record has no "$key"');
    return HubVersionRecord(
      uuid: field<String>('uuid'),
      version: field<int>('version'),
      sha256: field<String>('sha256'),
      bytes: field<int>('bytes'),
      format: field<String>('format'),
      license: field<String>('license'),
      owner: field<String>('owner'),
      publishedAt: DateTime.parse(field<String>('publishedAt')),
      author: json['author'] as String?,
      name: json['name'] as String?,
      state: HubVersionState.values.byName(field<String>('state')),
      note: json['note'] as String?,
    );
  }

  /// The model, a lowercase UUID.
  final String uuid;

  /// The version, from 1.
  final int version;

  /// The SHA-256 of the file, lowercase hex.
  final String sha256;

  /// The file's size in bytes.
  final int bytes;

  /// `glb` or `f3d`: the one self-contained file a hub model is.
  final String format;

  /// The licence it was published under: an SPDX identifier or its text.
  final String license;

  /// Who published it, as the service names accounts (`user:<id>`, or the
  /// operator's `pleion`). Never sent to a client.
  final String owner;

  /// When it was published, UTC.
  final DateTime publishedAt;

  /// Who made it, as the publisher wrote it.
  final String? author;

  /// Its name on the hub.
  final String? name;

  /// Where it stands.
  final HubVersionState state;

  /// Why it was withdrawn or hidden; what a withdrawn version answers with.
  final String? note;

  /// `<uuid>@<n>`, as a reference spells it.
  String get reference => '$uuid@$version';

  /// The record put in state [to], with [because] as its note when given; nothing else about a
  /// version ever changes.
  HubVersionRecord withState(HubVersionState to, {String? because}) =>
      HubVersionRecord(
        uuid: uuid,
        version: version,
        sha256: sha256,
        bytes: bytes,
        format: format,
        license: license,
        owner: owner,
        publishedAt: publishedAt,
        author: author,
        name: name,
        state: to,
        note: because ?? note,
      );

  /// The record as the store writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'uuid': uuid,
    'version': version,
    'sha256': sha256,
    'bytes': bytes,
    'format': format,
    'license': license,
    'owner': owner,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    'author': ?author,
    'name': ?name,
    'state': state.name,
    'note': ?note,
  };
}

/// What [HubStore.add] files: a version's metadata and its bytes.
final class NewHubVersion {
  /// A new version of [uuid], or the first version of a new model when it is
  /// null.
  const NewHubVersion({
    required this.bytes,
    required this.format,
    required this.license,
    required this.owner,
    required this.publishedAt,
    this.uuid,
    this.author,
    this.name,
  });

  /// The model this is a version of; null for a new model.
  final String? uuid;
  final Uint8List bytes;
  final String format;
  final String license;
  final String owner;
  final DateTime publishedAt;
  final String? author;
  final String? name;
}

/// Why [HubStore.add] filed nothing.
final class HubStoreRefusal implements Exception {
  /// A refusal saying [message].
  const HubStoreRefusal(this.message);

  /// A sentence.
  final String message;

  @override
  String toString() => 'HubStoreRefusal: $message';
}

/// The UUID pattern a model's id has: lowercase, as references spell it.
final RegExp hubUuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

/// The hub's store in a directory: see the library's doc for the layout.
///
/// **One writer.** Publishing runs one at a time inside this process, which
/// is the service's only process; a version number is picked and its file
/// written before the next publish looks.
final class DirectoryHubStore {
  /// The store under [root], created on the first write.
  DirectoryHubStore(String root) : root = Directory(root);

  /// The directory.
  final Directory root;

  Future<void> _writes = Future<void>.value();

  /// The record of [uuid]@[version], or null when there is none.
  Future<HubVersionRecord?> version(String uuid, int version) async {
    if (!hubUuidPattern.hasMatch(uuid) || version < 1) return null;
    final file = _recordFile(uuid, version);
    if (!await file.exists()) return null;
    return HubVersionRecord.fromJson(
      jsonDecode(await file.readAsString()) as Map<String, Object?>,
    );
  }

  /// Every version of [uuid], oldest first.
  Future<List<HubVersionRecord>> versionsOf(String uuid) async {
    if (!hubUuidPattern.hasMatch(uuid)) return const <HubVersionRecord>[];
    final directory = Directory('${root.path}/versions/$uuid');
    if (!await directory.exists()) return const <HubVersionRecord>[];
    final names = await _names(directory, directories: false);
    final numbers = <int>[
      for (final name in names)
        if (RegExp(r'^([1-9][0-9]*)\.json$').firstMatch(name) case final m?)
          int.parse(m.group(1)!),
    ]..sort();
    return <HubVersionRecord>[for (final n in numbers) ?await version(uuid, n)];
  }

  /// Every version in the store, by model and then version.
  Future<List<HubVersionRecord>> all() async {
    final directory = Directory('${root.path}/versions');
    if (!await directory.exists()) return const <HubVersionRecord>[];
    final uuids = (await _names(
      directory,
      directories: true,
    )).where(hubUuidPattern.hasMatch).toList()..sort();
    return <HubVersionRecord>[
      for (final uuid in uuids) ...await versionsOf(uuid),
    ];
  }

  /// The bytes published under [sha256], or null when there are none.
  Future<File?> blob(String sha256) async {
    if (!_sha256Pattern.hasMatch(sha256)) return null;
    final file = File('${root.path}/blobs/$sha256');
    return await file.exists() ? file : null;
  }

  /// Files [version] under the next free number of its model (1 for a new
  /// one, with a fresh UUID). Refuses a version of a model somebody else
  /// published, or of a model that does not exist.
  Future<HubVersionRecord> add(NewHubVersion version) => _serially(() async {
    final uuid = version.uuid;
    final int number;
    final String id;
    if (uuid == null) {
      id = _newUuid();
      number = 1;
    } else {
      final earlier = await versionsOf(uuid);
      if (earlier.isEmpty) {
        throw HubStoreRefusal('there is no hub model $uuid to add to.');
      }
      if (earlier.first.owner != version.owner) {
        throw HubStoreRefusal(
          'hub model $uuid was published from another account.',
        );
      }
      id = uuid;
      number = earlier.last.version + 1;
    }
    final hash = sha256.convert(version.bytes).toString();
    final blob = File('${root.path}/blobs/$hash');
    if (!await blob.exists()) await _atomicWrite(blob, version.bytes);
    final record = HubVersionRecord(
      uuid: id,
      version: number,
      sha256: hash,
      bytes: version.bytes.length,
      format: version.format,
      license: version.license,
      owner: version.owner,
      publishedAt: version.publishedAt.toUtc(),
      author: version.author,
      name: version.name,
    );
    await _writeRecord(record);
    return record;
  });

  /// Puts [uuid]@[version] in [state], with [note]; null when there is no
  /// such version. A withdrawn version stays withdrawn.
  Future<HubVersionRecord?> setState(
    String uuid,
    int version,
    HubVersionState state, {
    String? note,
  }) => _serially(() async {
    final record = await this.version(uuid, version);
    if (record == null) return null;
    if (record.state == HubVersionState.withdrawn) return record;
    final changed = record.withState(state, because: note);
    await _writeRecord(changed);
    if (state == HubVersionState.withdrawn) await _retire(changed.sha256);
    return changed;
  });

  /// Moves the file [sha256] out of `blobs/` into `withdrawn/` when no
  /// version that is not withdrawn names it, so it is no longer served;
  /// kept, because a withdrawal can be a mistake a moderator undoes by hand.
  Future<void> _retire(String sha256) async {
    final live = (await all()).any(
      (HubVersionRecord r) =>
          r.sha256 == sha256 && r.state != HubVersionState.withdrawn,
    );
    final file = await blob(sha256);
    if (live || file == null) return;
    await Directory('${root.path}/withdrawn').create(recursive: true);
    await file.rename('${root.path}/withdrawn/$sha256');
  }

  /// Files a report of [uuid]@[version]; null when there is no such version.
  Future<HubReport?> addReport(
    String uuid,
    int version,
    HubReportReason reason, {
    String? details,
    String? contact,
    DateTime? at,
  }) => _serially(() async {
    if (await this.version(uuid, version) == null) return null;
    final when = (at ?? DateTime.now()).toUtc();
    final stamp = when.toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    final id = '$stamp-${_random.nextInt(1 << 32).toRadixString(16)}';
    final report = HubReport(
      id: id,
      uuid: uuid,
      version: version,
      reason: reason,
      reportedAt: when,
      details: details,
      contact: contact,
    );
    await _atomicWrite(
      File('${root.path}/reports/$id.json'),
      utf8.encode(const JsonEncoder.withIndent('  ').convert(report.toJson())),
    );
    return report;
  });

  /// Every report, newest first.
  Future<List<HubReport>> reports() async {
    final directory = Directory('${root.path}/reports');
    if (!await directory.exists()) return const <HubReport>[];
    final names = (await _names(directory, directories: false))
        .where((String n) => n.endsWith('.json'))
        .toList()
      ..sort();
    return <HubReport>[
      for (final name in names.reversed)
        HubReport.fromJson(
          jsonDecode(await File('${directory.path}/$name').readAsString())
              as Map<String, Object?>,
        ),
    ];
  }

  /// The bytes [owner] has published, counted once per version.
  Future<int> bytesOf(String owner) async => <HubVersionRecord>[
    for (final record in await all())
      if (record.owner == owner) record,
  ].fold<int>(0, (int sum, HubVersionRecord r) => sum + r.bytes);

  /// The names of [directory]'s subdirectories, or of its files.
  static Future<List<String>> _names(
    Directory directory, {
    required bool directories,
  }) => directory
      .list()
      .where((FileSystemEntity e) => directories ? e is Directory : e is File)
      .map((FileSystemEntity e) => e.path.split(Platform.pathSeparator).last)
      .toList();

  Future<T> _serially<T>(Future<T> Function() write) {
    final done = _writes.then((_) => write());
    _writes = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  File _recordFile(String uuid, int version) =>
      File('${root.path}/versions/$uuid/$version.json');

  Future<void> _writeRecord(HubVersionRecord record) => _atomicWrite(
    _recordFile(record.uuid, record.version),
    utf8.encode(const JsonEncoder.withIndent('  ').convert(record.toJson())),
  );

  /// Written beside its name and renamed, so a reader sees the old file or
  /// the whole new one.
  static Future<void> _atomicWrite(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final temporary = File(
      '${target.path}.$pid.${Random().nextInt(1 << 32)}.partial',
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } on Object {
      if (await temporary.exists()) await temporary.delete();
      rethrow;
    }
  }

  static final Random _random = Random.secure();

  /// A version 4 UUID, lowercase.
  static String _newUuid() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = <String>[
      for (final b in bytes) b.toRadixString(16).padLeft(2, '0'),
    ].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}
