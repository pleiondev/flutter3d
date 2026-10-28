/// A GLB whose only image is WebP (`EXT_texture_webp`) draws its texture
/// where the platform decodes WebP: natively that is `dart:ui`, which
/// `defaultImageDecoder` wraps. The loader's half, and the refusal where
/// the decoder does not read WebP, are in `flutter3d_core`'s
/// `test/formats/gltf_webp_test.dart`.
library;

import 'dart:io';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const String _fixtures = '../flutter3d_core/test/formats/fixtures/webp';

void main() {
  test('dart:ui decodes the WebP of a WebP-only GLB', () async {
    final asset = await GltfLoader().load(
      File('$_fixtures/webp_only.glb').readAsBytesSync(),
    );
    final binding = asset.materials.single.baseColorTexture!;
    final bytes = asset.images[binding.imageIndex].bytes;

    final decoded = await defaultImageDecoder(bytes);
    expect(decoded, isNotNull);
    expect((decoded!.width, decoded.height), (4, 4));
    // The fixture is solid red, losslessly encoded.
    expect(decoded.pixels.sublist(0, 4), <int>[255, 0, 0, 255]);

    final device = FakeBackend();
    await uploadEncodedImage(device, bytes, decodeImage: defaultImageDecoder);
    expect(device.uploadedTextures.single.width, 4);
  });
}
