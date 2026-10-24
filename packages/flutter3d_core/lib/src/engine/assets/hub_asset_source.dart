import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';

/// A model on the hub, models.pleion.dev, named by its reference.
///
/// ```dart
/// final chair = HubAssetSource(
///   HubReference.parse('0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3'),
/// );
/// ```
///
/// **Its identity is the reference.** [key] is `hub:<uuid>@<n>`, so the
/// version is part of it and two versions never share a cache entry; the
/// checksum is not, because a version on the hub is immutable and a
/// reference with a checksum names the same file as one without.
/// [contentHash] is the reference's checksum and [version] its version.
///
/// **Sendable**: the reference and the policy are plain data, so the source
/// travels with a `ModelLoadRequest` to the decoding isolate like any other.
///
/// **Read through `HubClient.shared`** (in `flutter3d_hub`): the device's
/// cache, then the hub and its mirrors, every file hashed against the hub's
/// answer and the reference's checksum, by [cache]. A refusal is a
/// `HubRefusedException`. The read happens on the isolate that asked for
/// the load, so the client an application sets there is the one used.
final class HubAssetSource extends AssetSource {
  /// The hub model [reference], fetched and kept as [cache] allows.
  const HubAssetSource(this.reference, {this.cache = HubCachePolicy.standard});

  /// The model and version, with the checksum to hold its bytes to if the
  /// reference carries one.
  final HubReference reference;

  /// Where the model may come from and whether it is kept.
  final HubCachePolicy cache;

  @override
  String get key => 'hub:${reference.withoutChecksum}';

  @override
  String? get contentHash => reference.sha256;

  @override
  int get version => reference.version;

  @override
  Future<Uint8List> read(AssetRead request) => HubClient.shared.fetch(
    reference,
    policy: cache,
    onProgress: (int received, int? total) =>
        request.progress(received, total: total),
  );

  /// **A hub model is one self-contained file** (a `.glb` or an `.f3d`), so
  /// the only thing it may reference is a `data:` URI inside itself.
  @override
  AssetUriResolver get resolveUri => (AssetRequest request) async {
    final uri = request.uri;
    if (uri.startsWith('data:')) return decodeDataUri(uri);
    throw HubRefusedException(
      HubRefusal.notFound,
      reference: reference,
      detail:
          'a hub model is one self-contained file, and this one names "$uri" '
          'beside it.',
    );
  };
}
