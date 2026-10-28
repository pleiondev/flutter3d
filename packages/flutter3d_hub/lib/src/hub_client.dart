import 'dart:typed_data';

import 'http_hub_server.dart';
import 'hub_cache.dart';
import 'hub_cache_policy.dart';
import 'hub_protocol.dart';
import 'hub_reference.dart';
import 'hub_refused.dart';
import 'hub_transport.dart';
import 'sha256.dart';

/// The hub's client: what turns a [HubReference] into the bytes of the file
/// it names, checked.
///
/// ```dart
/// final bytes = await HubClient.shared.fetch(
///   HubReference.parse('0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3'),
/// );
/// ```
///
/// **In this order, for every fetch:**
///
/// 1. The cache, where the policy reads it: the file under the reference's
///    checksum, or under the hash of the `resolve` answer kept for the
///    reference. A copy that hashes right is the file and the network is not
///    asked; one that does not is dropped.
/// 2. The [server], then each of the [mirrors] in turn, where the policy
///    lets the network be used: `hello`, `resolve`, the file. A source that
///    does not answer (`HubRefusal.offline`) passes the fetch to the next;
///    any other refusal (`notFound`, `withdrawn`, another major of the
///    protocol) is the answer, since every mirror holds the same immutable
///    files.
/// 3. The bytes hashed against the answer, and against the reference's
///    checksum when it has one: a mismatch is refused with
///    `HubRefusal.hashMismatch` and nothing is loaded or kept.
/// 4. The file and the answer kept, where the policy writes the cache.
///
/// [shared] is the client `HubAssetSource` reads through. An application
/// that wants its cache somewhere else, or a test with a fake hub, sets it
/// before its first hub load.
final class HubClient {
  /// A client asking [server] first and then [mirrors], through
  /// [transport], keeping what it fetched in [cache].
  ///
  /// Each defaults to the hub's own: [defaultServer], [defaultMirrors],
  /// [HubTransport.platform] and [HubCache.device].
  factory HubClient({
    HubServer? server,
    List<HubServer>? mirrors,
    HubTransport? transport,
    HubCache? cache,
  }) {
    final reach = transport ?? HubTransport.platform();
    return HubClient._(
      server ?? HttpHubServer(defaultServer, transport: reach),
      <HubServer>[
        ...mirrors ??
            <HubServer>[
              for (final mirror in defaultMirrors)
                HttpHubServer(mirror, transport: reach),
            ],
      ],
      reach,
      cache ?? HubCache.device(),
    );
  }

  HubClient._(this.server, this.mirrors, this.transport, this.cache);

  /// The hub: models.pleion.dev.
  static final Uri defaultServer = Uri.parse('https://models.pleion.dev/');

  /// Where the hub's public files are mirrored, asked in this order when the
  /// hub does not answer.
  static final List<Uri> defaultMirrors = List<Uri>.unmodifiable(<Uri>[
    Uri.parse('https://mirror.models.pleion.dev/'),
  ]);

  static HubClient? _shared;

  /// The client `HubAssetSource` reads through: the hub's own server and
  /// mirrors, this platform's transport and this device's cache, made the
  /// first time it is asked for.
  static HubClient get shared => _shared ??= HubClient();

  /// Puts [client] in place of [shared], for every hub load from now on.
  static set shared(HubClient client) => _shared = client;

  /// How [server], [mirrors] and the files they name are reached.
  final HubTransport transport;

  /// Where fetched files and `resolve` answers are kept.
  final HubCache cache;

  /// The server asked first.
  final HubServer server;

  /// The servers asked, in order, when [server] does not answer; extended
  /// by the mirrors a server's `hello` announces.
  final List<HubServer> mirrors;

  final Map<HubServer, Future<HubHello>> _hellos =
      <HubServer, Future<HubHello>>{};

  /// The bytes of the file [reference] names, by [policy].
  ///
  /// [onProgress] is told as the file arrives from the network, [received]
  /// bytes of [total]; a file read from the cache is told once, whole.
  /// Throws a [HubRefusedException] for every way it can fail.
  Future<Uint8List> fetch(
    HubReference reference, {
    HubCachePolicy policy = HubCachePolicy.standard,
    void Function(int received, int? total)? onProgress,
  }) async {
    if (policy.readCache) {
      if (await _cached(reference, policy) case final Uint8List bytes) {
        onProgress?.call(bytes.length, bytes.length);
        return bytes;
      }
    }
    if (!policy.useNetwork) {
      throw HubRefusedException(
        HubRefusal.offline,
        reference: reference,
        detail: policy.readCache
            ? 'it is not in the cache, and the cache policy does not let the '
                  'network be asked.'
            : 'the cache policy lets neither the cache nor the network be '
                  'used.',
      );
    }
    final (model, bytes) = await _fromNetwork(reference, policy, onProgress);
    if (policy.writeCache) {
      await cache.write(model.sha256, bytes);
      await cache.keepModel(model);
    }
    return bytes;
  }

  /// What [reference] is, by [policy]: the answer kept in the cache, or the
  /// [server]'s (a mirror's when it does not answer), held to the
  /// reference's checksum.
  Future<HubModel> resolve(
    HubReference reference, {
    HubCachePolicy policy = HubCachePolicy.standard,
  }) async {
    if (policy.readCache) {
      if (await cache.model(reference) case final HubModel kept
          when reference.sha256 == null || reference.sha256 == kept.sha256) {
        return kept;
      }
    }
    if (!policy.useNetwork) {
      throw HubRefusedException(
        HubRefusal.offline,
        reference: reference,
        detail:
            'no answer for it is in the cache, and the cache policy does not '
            'let the network be asked.',
      );
    }
    final model = await _eachSource(
      reference,
      (HubServer source) => _resolveAt(source, reference),
    );
    if (policy.writeCache) await cache.keepModel(model);
    return model;
  }

  /// The cached copy of [reference]'s file, checked; null when there is
  /// none that hashes right, and the bad one dropped.
  Future<Uint8List?> _cached(
    HubReference reference,
    HubCachePolicy policy,
  ) async {
    final sha256 = reference.sha256 ?? (await cache.model(reference))?.sha256;
    if (sha256 == null) return null;
    final bytes = await cache.read(sha256);
    if (bytes == null) return null;
    if (sha256Hex(bytes) == sha256) return bytes;
    await cache.remove(sha256);
    if (!policy.useNetwork) {
      throw HubRefusedException(
        HubRefusal.hashMismatch,
        reference: reference,
        detail:
            'the cached copy does not hash to $sha256, and the cache policy '
            'does not let the network be asked for another.',
      );
    }
    return null;
  }

  Future<(HubModel, Uint8List)> _fromNetwork(
    HubReference reference,
    HubCachePolicy policy,
    void Function(int received, int? total)? onProgress,
  ) => _eachSource(reference, (HubServer source) async {
    final model = await _resolveAt(source, reference);
    if (policy.maxBytes case final int limit when model.bytes > limit) {
      throw HubRefusedException(
        HubRefusal.tooLarge,
        reference: reference,
        detail: 'the file has ${model.bytes} bytes, past the limit of $limit.',
      );
    }
    final response = await transport.load(
      HubTransportRequest(
        model.url,
        maxBytes: policy.maxBytes,
        onProgress: onProgress,
      ),
    );
    if (response.status == 429) throw rateLimitedRefusal(model.url, reference);
    if (!response.isOk) {
      throw HubRefusedException(
        response.status >= 500 ? HubRefusal.offline : HubRefusal.notFound,
        reference: reference,
        detail: '${model.url} answered ${response.status}.',
      );
    }
    final bytes = response.body;
    final hash = sha256Hex(bytes);
    if (hash != model.sha256) {
      throw HubRefusedException(
        HubRefusal.hashMismatch,
        reference: reference,
        detail:
            'the file from ${model.url} hashes to $hash, and the hub says '
            '${model.sha256}. It was not loaded.',
      );
    }
    return (model, bytes);
  });

  /// [source]'s answer for [reference], after its `hello`, held to the
  /// protocol and the checksum.
  Future<HubModel> _resolveAt(HubServer source, HubReference reference) async {
    final hello = await _greet(source);
    for (final mirror in hello.mirrors) {
      if (!_knows(mirror)) {
        mirrors.add(HttpHubServer(mirror, transport: transport));
      }
    }
    return HubProtocol.resolve(source, reference);
  }

  /// [source]'s `hello`, asked once; asked again after it failed.
  Future<HubHello> _greet(HubServer source) async {
    try {
      return await (_hellos[source] ??= HubProtocol.greet(source));
    } on Object {
      // The failed answer, already awaited above.
      _hellos.remove(source)?.ignore();
      rethrow;
    }
  }

  bool _knows(Uri base) => <HubServer>[server, ...mirrors].any(
    (HubServer s) =>
        s is HttpHubServer &&
        (s.base == base || s.base == base.replace(path: '${base.path}/')),
  );

  /// [attempt] at [server], then at each mirror while the one before did not
  /// answer.
  Future<T> _eachSource<T>(
    HubReference reference,
    Future<T> Function(HubServer source) attempt,
  ) async {
    final unanswered = <String>[];
    // The list grows as a hello names mirrors, so it is walked by index.
    for (var i = 0; i <= mirrors.length; i++) {
      final source = i == 0 ? server : mirrors[i - 1];
      try {
        return await attempt(source);
      } on HubRefusedException catch (refused, stackTrace) {
        if (refused.reason != HubRefusal.offline) {
          // The answer, named by the source that gave it (a server's own
          // refusal and the protocol's checks name no host), and by the
          // model asked for (the protocol's checks name none).
          Error.throwWithStackTrace(
            HubRefusedException(
              refused.reason,
              reference: refused.reference ?? reference,
              detail: _name(source, refused),
              cause: refused.cause,
            ),
            stackTrace,
          );
        }
        unanswered.add(_name(source, refused));
      }
    }
    throw HubRefusedException(
      HubRefusal.offline,
      reference: reference,
      detail:
          'neither the hub nor a mirror answered (${unanswered.join('; ')}), '
          'and no copy is in the cache.',
    );
  }

  /// [refused]'s detail with the host that gave it in front, unless the
  /// detail names it already (`host:port` where the port is not the
  /// scheme's).
  static String _name(HubServer source, HubRefusedException refused) {
    final where = source is HttpHubServer ? source.base.authority : '$source';
    final detail = refused.detail;
    if (detail.isEmpty) return '$where refused';
    return detail.contains(where) ? detail : '$where: $detail';
  }
}
