import 'dart:typed_data';

import 'hub_cache.dart';
import 'hub_protocol.dart';
import 'hub_reference.dart';

/// The browser's stand-in for the directory cache: a browser has no
/// directory to keep files in, so every call refuses by name.
/// `HubCache.device()` is what a web build uses, which keeps the files in
/// memory.
final class DirectoryHubCache extends HubCache {
  /// A cache that cannot be made in a browser; [path] is kept to say so.
  DirectoryHubCache(this.path);

  /// The directory asked for.
  final String path;

  Never _refuse() => throw UnsupportedError(
    'a DirectoryHubCache needs a file system, which a browser does not have; '
    'use HubCache.device() there ("$path" was asked for)',
  );

  @override
  Future<Uint8List?> read(String sha256) async => _refuse();

  @override
  Future<void> write(String sha256, Uint8List bytes) async => _refuse();

  @override
  Future<void> remove(String sha256) async => _refuse();

  @override
  Future<HubModel?> model(HubReference reference) async => _refuse();

  @override
  Future<void> keepModel(HubModel model) async => _refuse();
}
