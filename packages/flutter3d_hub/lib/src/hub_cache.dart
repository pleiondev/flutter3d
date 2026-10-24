import 'dart:typed_data';

import 'hub_cache_device_stub.dart'
    if (dart.library.io) 'hub_cache_device_io.dart';
import 'hub_protocol.dart';
import 'hub_reference.dart';

/// Where the hub's client keeps what it fetched, on the device.
///
/// **Two tables, both of immutable things.** Files by their SHA-256: a copy
/// whose bytes hash to its key is the file, whoever served it, so nothing is
/// ever revalidated; the client hashes what it reads back and drops a copy
/// that does not match. And `resolve` answers by reference, so a reference
/// without a checksum is still read offline: a version on the hub is
/// immutable, and the answer for it never changes.
///
/// [HubCache.device] is the one a client keeps unless given another: a
/// directory on a platform with a file system, memory on the web (where the
/// browser's own cache holds the hub's `immutable` files). [MemoryHubCache]
/// is the stand-in for a test.
///
/// `base`: extend it, so a call a later minor adds arrives with a default
/// body.
abstract base class HubCache {
  /// A cache.
  const HubCache();

  /// This device's cache: a directory under the system's temporary one
  /// (`flutter3d_hub/`), which the operating system may clear and the
  /// client refills, or memory on the web.
  factory HubCache.device() => deviceHubCache();

  /// The file whose SHA-256 is [sha256], or null when none is kept.
  Future<Uint8List?> read(String sha256);

  /// Keeps [bytes] as the file whose SHA-256 is [sha256].
  Future<void> write(String sha256, Uint8List bytes);

  /// Drops the file whose SHA-256 is [sha256], if one is kept.
  Future<void> remove(String sha256);

  /// The `resolve` answer kept for [reference] (its checksum ignored), or
  /// null.
  Future<HubModel?> model(HubReference reference);

  /// Keeps [model] as the answer for its reference.
  Future<void> keepModel(HubModel model);
}

/// A cache in memory, gone with the program.
///
/// The web's cache, and the stand-in for [HubCache] in a test: a warm cache
/// is one a first load filled.
final class MemoryHubCache extends HubCache {
  /// An empty cache.
  MemoryHubCache();

  final Map<String, Uint8List> _files = <String, Uint8List>{};
  final Map<HubReference, HubModel> _models = <HubReference, HubModel>{};

  /// The hashes of the files kept, in the order they were written.
  Iterable<String> get files => _files.keys;

  @override
  Future<Uint8List?> read(String sha256) async => _files[sha256];

  @override
  Future<void> write(String sha256, Uint8List bytes) async =>
      _files[sha256] = bytes;

  @override
  Future<void> remove(String sha256) async => _files.remove(sha256);

  @override
  Future<HubModel?> model(HubReference reference) async =>
      _models[reference.withoutChecksum];

  @override
  Future<void> keepModel(HubModel model) async =>
      _models[model.reference.withoutChecksum] = model;
}
