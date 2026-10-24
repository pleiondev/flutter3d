/// The upload paths record what a texture's texels mean — `TextureColorSpace`,
/// 41 N1 — for a colour slot to read.
///
///     dart test test/engine/texture_color_space_test.dart
///
/// What the slot then does with it is drawn in
/// `flutter3d_cpu/test/texture_color_space_test.dart`; this holds the half
/// that needs no rasteriser: which space each upload records.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show TextureHandle;
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

import '../formats/helpers/build_ktx2.dart';

/// A four-by-four KTX2 file of [vkFormat] holding [bytesPerTexel] zeros a
/// texel.
Uint8List _ktx2(int vkFormat, int bytesPerTexel) => buildKtx2(
  vkFormat: vkFormat,
  levels: <List<int>>[List<int>.filled(16 * bytesPerTexel, 0)],
);

void main() {
  test('a KTX2 file of floats holds linear light, any other sRGB', () {
    // Mutation: answer sRGB for every format, and an HDR emissive map is
    // decoded as though it were an encoded colour.
    expect(
      Ktx2Texture.parse(_ktx2(VkFormat.r16g16b16a16Sfloat, 8)).colorSpace,
      TextureColorSpace.linear,
    );
    expect(
      Ktx2Texture.parse(_ktx2(VkFormat.r32g32b32a32Sfloat, 16)).colorSpace,
      TextureColorSpace.linear,
    );
    expect(
      Ktx2Texture.parse(_ktx2(VkFormat.r8g8b8a8Srgb, 4)).colorSpace,
      TextureColorSpace.srgb,
    );
    expect(
      Ktx2Texture.parse(_ktx2(VkFormat.r8g8b8a8UNorm, 4)).colorSpace,
      TextureColorSpace.srgb,
    );
  });

  test('an upload records the file\'s space, or the one it is told', () async {
    final device = FakeBackend();
    Future<TextureHandle> upload(
      Uint8List bytes, {
      TextureColorSpace? colorSpace,
    }) => uploadEncodedImage(
      device,
      bytes,
      decodeImage: (_) async => null,
      colorSpace: colorSpace,
    );

    final rgba = await upload(_ktx2(VkFormat.r8g8b8a8UNorm, 4));
    final floats = await upload(_ktx2(VkFormat.r16g16b16a16Sfloat, 8));
    final told = await upload(
      _ktx2(VkFormat.r8g8b8a8UNorm, 4),
      colorSpace: TextureColorSpace.linear,
    );
    final overruled = await upload(
      _ktx2(VkFormat.r16g16b16a16Sfloat, 8),
      colorSpace: TextureColorSpace.srgb,
    );
    expect(TextureColorSpace.of(rgba), TextureColorSpace.srgb);
    expect(TextureColorSpace.of(floats), TextureColorSpace.linear);
    expect(TextureColorSpace.of(told), TextureColorSpace.linear);
    expect(TextureColorSpace.of(overruled), TextureColorSpace.srgb);
  });

  test('pixels uploaded as they are say what they are told', () {
    final device = FakeBackend();
    final image = Rgba8Image(
      width: 1,
      height: 1,
      pixels: Uint8List.fromList(<int>[1, 2, 3, 255]),
    );
    expect(
      TextureColorSpace.of(uploadRgba8(device, image)),
      TextureColorSpace.srgb,
    );
    expect(
      TextureColorSpace.of(
        uploadRgba8(device, image, colorSpace: TextureColorSpace.linear),
      ),
      TextureColorSpace.linear,
    );
    // Assigned after the fact, as a video source would.
    final frame = uploadRgba8(device, image);
    expect(
      TextureColorSpace.of(
        TextureColorSpace.assign(frame, TextureColorSpace.linear),
      ),
      TextureColorSpace.linear,
    );
    expect(TextureColorSpace.linear.readAsLinear, isTrue);
    expect(TextureColorSpace.srgb.readAsLinear, isFalse);
  });
}
