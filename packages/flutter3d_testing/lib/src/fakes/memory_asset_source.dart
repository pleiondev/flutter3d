import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';

/// An [AssetSource] over bytes a test already holds: a model file and the
/// files beside it, by name.
///
/// **Read the way the engine's own sources read a file.** [read] refuses a
/// read already called off with `ResourceLoadCanceledException`, tells
/// progress once the bytes are there, and answers the whole file whatever
/// range is asked, as `FileAssetSource` and `BundleAssetSource` do and as
/// the contract allows — and [resolveUri] answers a `data:` URI from inside
/// the model and a relative name from [files], refusing a name that climbs
/// out of the model's directory as `FileAssetSource` does. A name not in
/// [files] fails as a file that is not there.
///
/// [reads] keeps every read, so a test can ask whether a loader read the
/// whole file or a range of it, and how many times.
///
/// ```dart
/// final source = MemoryAssetSource(
///   'crate.gltf', gltfBytes, files: {'crate.bin': binBytes},
/// );
/// final document = await decodeModel(ModelLoadRequest(source));
/// ```
final class MemoryAssetSource extends AssetSource {
  /// A source whose file is [bytes], named [path], with [files] beside it
  /// by name. [version] and [contentHash] are what the source says of the
  /// file, as a hub source says them.
  MemoryAssetSource(
    this.path,
    this.bytes, {
    Map<String, Uint8List> files = const <String, Uint8List>{},
    this.version,
    this.contentHash,
  }) : files = Map<String, Uint8List>.unmodifiable(files);

  /// The file's name, which the key is made from.
  final String path;

  /// The file itself.
  final Uint8List bytes;

  /// The files the model references, by their name relative to it.
  final Map<String, Uint8List> files;

  @override
  final int? version;

  @override
  final String? contentHash;

  final List<AssetRead> _reads = <AssetRead>[];

  /// Every read of the file, oldest first.
  List<AssetRead> get reads => List<AssetRead>.unmodifiable(_reads);

  @override
  String get key => version == null ? 'memory:$path' : 'memory:$path@$version';

  @override
  Future<Uint8List> read(AssetRead request) async {
    _reads.add(request);
    request.throwIfCanceled(key);
    request.progress(bytes.length, total: bytes.length);
    return bytes;
  }

  @override
  AssetUriResolver get resolveUri => (AssetRequest request) async {
    final uri = request.uri;
    if (uri.startsWith('data:')) return decodeDataUri(uri);
    final relative = safeRelativeAssetPath(uri);
    final file = files[relative];
    if (file == null) {
      throw StateError(
        'Referenced file not found: "$relative" beside $path '
        '(${files.isEmpty ? 'no files are' : 'these are: ${files.keys.join(', ')}'})',
      );
    }
    return file;
  };
}
