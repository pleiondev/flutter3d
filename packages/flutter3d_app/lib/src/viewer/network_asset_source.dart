/// A model read over HTTP: [NetworkAssetSource], and the [NetworkAssetCache]
/// that revalidates what it read rather than reading it again.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';

import 'network_fetch.dart';
import 'network_reply.dart';

/// A model and the files it names, read over `http:` or `https:`.
///
///     final decoders = ModelDecoders()
///       ..addSource('https', NetworkAssetSource.sourceFactory());
///     ...
///     Model3D(source: 'https://example.com/chair.glb', onProgress: ...)
///
/// **Registered by the application, under the scheme it chooses.** The
/// engine registers no source for `http` or `https` in the shared
/// [ModelDecoders] table; an application that wants every path with a
/// scheme read over the network adds this one ([sourceFactory]) under the
/// scheme it likes: `https` itself, or a short name of its own resolved
/// against a [sourceFactory] `base` (`cdn:chair.glb`). `ModelViewer3D` reads
/// a URL with its own instance and registers nothing.
///
/// **What a read asks, it does** ([AssetRead]): progress per chunk with the
/// length the server sends, a cancel that aborts the request in flight, and
/// a byte range sent as a `Range` header, taken from the whole file where a
/// server answers the range with all of it — a splat pager reads its pages
/// this way.
///
/// **The files a glTF names are read beside it.** `resolveUri` resolves a
/// reference against [uri], so `textures/wood.png` and `../shared/a.bin`
/// both read, with the same [headers] and [cache]; a reference that leaves
/// the file's origin (another host, port or scheme) is refused rather than
/// fetched, so a file can neither send the headers elsewhere nor make the
/// application call a server it never named.
///
/// **Revalidated, not read twice**, with a [cache]: a file read with an
/// `ETag` or a `Last-Modified` is kept, and the next whole read asks the
/// server whether it changed (`If-None-Match`, `If-Modified-Since`); a 304
/// hands back the kept bytes. Reads of one file already in flight share it.
///
/// **Sendable**, as an [AssetSource] must be: it holds a [Uri], a map of
/// strings and a cache that is only a name for entries the reading isolate
/// keeps; every request opens and closes its own client.
///
/// A 404 or a 410 fails the read with [AssetNotFoundException], so a missing
/// model is a missing model; any other status but 200, 206 and 304 fails it
/// with [NetworkAssetException].
final class NetworkAssetSource extends AssetSource {
  /// The file at [uri], an `http:` or `https:` URL, requested with
  /// [headers] (an `Authorization`, a CDN's token) and revalidated through
  /// [cache] when one is given. Throws an [ArgumentError] for another scheme.
  NetworkAssetSource(
    this.uri, {
    Map<String, String> headers = const <String, String>{},
    this.cache,
  }) : headers = Map<String, String>.unmodifiable(headers) {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw ArgumentError.value(
        uri,
        'uri',
        'a NetworkAssetSource reads http: and https: URLs',
      );
    }
  }

  /// What to register under a scheme: a source for each path with it.
  ///
  /// With no [base], the path after the scheme is read as a [scheme] URL,
  /// so `addSource('https', NetworkAssetSource.sourceFactory())` reads
  /// `https://host/a.glb` as it is. With [base], the path is resolved
  /// against it: `addSource('cdn', NetworkAssetSource.sourceFactory(base:
  /// Uri.parse('https://cdn.example.com/models/')))` reads `cdn:chair.glb`
  /// from `https://cdn.example.com/models/chair.glb`. Every source made
  /// carries [headers] and [cache].
  static AssetSourceFactory sourceFactory({
    String scheme = 'https',
    Uri? base,
    Map<String, String> headers = const <String, String>{},
    NetworkAssetCache? cache,
  }) {
    final kept = Map<String, String>.unmodifiable(headers);
    return (String path) => NetworkAssetSource(
      base?.resolve(path) ?? Uri.parse('$scheme:$path'),
      headers: kept,
      cache: cache,
    );
  }

  /// Where the file is.
  final Uri uri;

  /// Sent with every request this source and the files beside it make.
  final Map<String, String> headers;

  /// Where a whole file read is kept and revalidated from; null reads the
  /// network every time.
  final NetworkAssetCache? cache;

  /// The URL itself, which no bundle key (`bundle:`) or file path collides
  /// with.
  @override
  String get key => uri.toString();

  @override
  Future<Uint8List> read(AssetRead request) async {
    final range = request.range;
    if (range != null) return _readRange(range, request);
    final cache = this.cache;
    if (cache == null) return _readWhole(request, null);
    return cache._store.read(this, request);
  }

  /// The file referenced as [reference] from this one, resolved against
  /// [uri], with the same headers and cache. Throws an [ArgumentError] for
  /// a reference to another origin.
  NetworkAssetSource sibling(String reference) {
    final target = uri.resolve(reference);
    if (target.scheme != uri.scheme ||
        target.host != uri.host ||
        target.port != uri.port) {
      throw ArgumentError(
        'Refusing to load "$reference": it leaves ${uri.scheme}://'
        '${uri.host}:${uri.port}, where the model is.',
      );
    }
    return NetworkAssetSource(target, headers: headers, cache: cache);
  }

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) => sibling(request.uri).read(AssetRead.whole);

  /// One GET of the whole file, conditional on [kept]'s validators when
  /// there is a kept copy; answers the reply as it came.
  Future<NetworkReply> _fetchWhole(
    void Function(int received, int? total) onChunk,
    AssetCancel? cancel,
    _Kept? kept,
  ) => networkFetch(
    uri,
    <String, String>{
      ...headers,
      'If-None-Match': ?kept?.etag,
      'If-Modified-Since': ?kept?.lastModified,
    },
    onChunk: onChunk,
    cancel: cancel,
  );

  /// The whole file with no cache: one GET, its status checked.
  Future<Uint8List> _readWhole(AssetRead request, _Kept? kept) async {
    final reply = await _fetchWhole(
      (int received, int? total) => request.progress(received, total: total),
      request.cancel,
      kept,
    );
    _check(reply.status);
    return reply.bytes;
  }

  Future<Uint8List> _readRange(AssetByteRange range, AssetRead request) async {
    final end = range.end;
    final length = range.length;
    final reply = await networkFetch(
      uri,
      <String, String>{
        ...headers,
        'Range': 'bytes=${range.start}-${end == null ? '' : end - 1}',
      },
      onChunk: (int received, int? total) =>
          request.progress(received, total: length ?? total),
      cancel: request.cancel,
    );
    _check(reply.status);
    // A server that ignores ranges sends the whole file: the range is taken
    // from it, so a range is a saving, never a different answer.
    return reply.status == 206 ? reply.bytes : range.of(reply.bytes);
  }

  /// Throws for a status that carries no file.
  void _check(int status) {
    if (status == 200 || status == 206 || status == 304) return;
    if (status == 404 || status == 410) {
      throw AssetNotFoundException(key, detail: 'the server answered $status');
    }
    throw NetworkAssetException(uri, status);
  }

  @override
  bool operator ==(Object other) =>
      other is NetworkAssetSource &&
      other.uri == uri &&
      identical(other.cache, cache) &&
      _sameHeaders(other.headers, headers);

  @override
  int get hashCode => Object.hash(uri, cache);

  static bool _sameHeaders(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length &&
      a.entries.every((MapEntry<String, String> e) => b[e.key] == e.value);

  @override
  String toString() => 'NetworkAssetSource($uri)';
}

/// A server answered a [NetworkAssetSource] with a status that carries no
/// file and does not say it is missing: a 401, a 403, a 500.
final class NetworkAssetException extends ResourceException {
  /// The refusal of [uri] with [statusCode].
  const NetworkAssetException(this.uri, this.statusCode);

  /// What was asked for.
  final Uri uri;

  /// What the server answered.
  final int statusCode;

  @override
  String get message => '$uri answered HTTP $statusCode';

  @override
  String toString() => 'NetworkAssetException: $message';
}

/// The files [NetworkAssetSource]s read whole, kept with the validators the
/// server sent so the next read asks whether they changed instead of reading
/// them again.
///
/// **A name, not a container.** The entries live in the isolate that reads
/// (the one a model is loaded from: the loaders read there and send only the
/// bytes on), keyed by this cache; the object itself holds two numbers, so a
/// source carrying it stays sendable. A copy that reached another isolate
/// would find nothing kept there, and read the network.
///
/// **Bounded by [maxBytes]**: past it the files read longest ago go first.
/// A file sent with neither an `ETag` nor a `Last-Modified` is not kept,
/// since there would be no way to ask whether it is still good; nor is a
/// byte range, which is not the file.
final class NetworkAssetCache {
  /// A cache keeping at most [maxBytes] of files.
  NetworkAssetCache({this.maxBytes = 64 * 1024 * 1024}) : _id = _nextId++;

  /// The cache `ModelViewer3D` reads through when it is given none, so a page
  /// of viewers of one model reads it once.
  static final NetworkAssetCache shared = NetworkAssetCache();

  static int _nextId = 0;
  static final Map<int, _Store> _stores = <int, _Store>{};

  final int _id;

  /// How many bytes of files are kept at most.
  final int maxBytes;

  _Store get _store => _stores[_id] ??= _Store(maxBytes);

  /// How many bytes are kept now.
  int get bytes => _stores[_id]?.bytes ?? 0;

  /// Whether a copy of [uri] is kept.
  bool contains(Uri uri) => _stores[_id]?.kept.containsKey('$uri') ?? false;

  /// Forgets the copy of [uri], if one is kept.
  void remove(Uri uri) => _stores[_id]?.remove('$uri');

  /// Forgets every copy.
  void clear() => _stores.remove(_id);
}

/// One kept file and its validators.
final class _Kept {
  _Kept(this.bytes, {this.etag, this.lastModified});

  final Uint8List bytes;
  final String? etag;
  final String? lastModified;
}

/// What a [NetworkAssetCache] keeps in this isolate: the files, longest
/// unused first, and the reads in flight.
final class _Store {
  _Store(this.maxBytes);

  final int maxBytes;
  final LinkedHashMap<String, _Kept> kept = LinkedHashMap<String, _Kept>();
  final Map<String, _SharedRead> inFlight = <String, _SharedRead>{};
  int bytes = 0;

  Future<Uint8List> read(NetworkAssetSource source, AssetRead request) {
    final key = source.key;
    final shared = inFlight[key] ??= _SharedRead(this, source, key)..start();
    return shared.join(request);
  }

  void keep(String key, _Kept file) {
    remove(key);
    if (file.bytes.length > maxBytes) return;
    kept[key] = file;
    bytes += file.bytes.length;
    while (bytes > maxBytes && kept.isNotEmpty) {
      remove(kept.keys.first);
    }
  }

  /// [key]'s copy, moved to the newest end.
  _Kept? take(String key) {
    final file = kept.remove(key);
    if (file != null) kept[key] = file;
    return file;
  }

  void remove(String key) {
    final file = kept.remove(key);
    if (file != null) bytes -= file.bytes.length;
  }
}

/// One whole read that every reader of the same file joins while it lasts:
/// told its progress, handed its bytes, and called off only when the last
/// of them calls off.
final class _SharedRead {
  _SharedRead(this.store, this.source, this.key);

  final _Store store;
  final NetworkAssetSource source;
  final String key;
  final AssetCancel _cancel = AssetCancel();
  final Completer<Uint8List> _done = Completer<Uint8List>();
  final Set<AssetRead> _readers = <AssetRead>{};
  (int, int?)? _last;

  void start() {
    // A read every reader left fails with nobody waiting; that is not an
    // error anybody should hear about.
    _done.future.ignore();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      final kept = store.take(key);
      final reply = await source._fetchWhole(_chunk, _cancel, kept);
      source._check(reply.status);
      final bytes = reply.status == 304 && kept != null
          ? kept.bytes
          : reply.bytes;
      if (reply.status == 200 &&
          (reply.etag != null || reply.lastModified != null)) {
        store.keep(
          key,
          _Kept(bytes, etag: reply.etag, lastModified: reply.lastModified),
        );
      }
      _done.complete(bytes);
    } catch (error, stack) {
      _done.completeError(error, stack);
    } finally {
      if (identical(store.inFlight[key], this)) store.inFlight.remove(key);
    }
  }

  void _chunk(int received, int? total) {
    _last = (received, total);
    for (final reader in List<AssetRead>.of(_readers)) {
      reader.progress(received, total: total);
    }
  }

  Future<Uint8List> join(AssetRead request) async {
    request.throwIfCanceled(key);
    _readers.add(request);
    if (_last case (final received, final total)) {
      request.progress(received, total: total);
    }
    final cancel = request.cancel;
    try {
      if (cancel == null) return await _done.future;
      final called = cancel.whenCanceled.then<Uint8List>(
        (_) => throw ResourceLoadCanceledException(key),
      )..ignore();
      return await Future.any(<Future<Uint8List>>[_done.future, called]);
    } finally {
      _readers.remove(request);
      // The last reader gone while the read still runs: nobody wants it,
      // and a reader that comes after starts a read of its own.
      if (_readers.isEmpty && !_done.isCompleted) {
        _cancel.cancel();
        if (identical(store.inFlight[key], this)) store.inFlight.remove(key);
      }
    }
  }
}
