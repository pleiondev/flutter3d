/// The material layers' textures, packed into the maps the layered stage
/// samples — `M1`.
///
/// **Packed at load, because the stage has no sampler to spare.** glTF gives
/// a clear coat, its roughness, a transmission and a thickness a texture
/// each; the layered stage reads all four from one coat map, since WebGL2
/// promises a stage sixteen samplers and metal-rough already binds fourteen.
/// The images are decoded here, one channel of each is copied into its lane,
/// and the result is uploaded once per material.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'texture_upload.dart';

/// One lane of a packed map: which image, and which of its channels (0 red
/// to 3 alpha) goes there. A null lane in [packLanes] stays white, which
/// multiplies its factor by one.
///
/// Two lanes are equal when they read the same channel of the same image
/// object; the pixels are not compared.
final class PackedLane {
  /// The lane read from [channel] of [image].
  const PackedLane({required this.image, required this.channel});

  /// The decoded image the lane is read from.
  final Rgba8Image image;

  /// The channel of [image] the lane takes, 0 red to 3 alpha.
  final int channel;

  @override
  bool operator ==(Object other) =>
      other is PackedLane &&
      identical(other.image, image) &&
      other.channel == channel;

  @override
  int get hashCode => Object.hash(identityHashCode(image), channel);

  @override
  String toString() =>
      'PackedLane(image: ${image.width}x${image.height}, channel: $channel)';
}

/// [lanes] — red, green, blue, alpha — packed into one RGBA8 image, or null
/// when every lane is empty.
///
/// The size is the largest of the sources, and each is read at the nearest
/// texel to the same place: sources authored at different sizes line up in
/// texture space, which is what their shared coordinates promise.
Rgba8Image? packLanes(List<PackedLane?> lanes) {
  final present = <PackedLane>[for (final lane in lanes) ?lane];
  if (present.isEmpty) return null;
  final width = present
      .map((lane) => lane.image.width)
      .reduce((a, b) => a > b ? a : b);
  final height = present
      .map((lane) => lane.image.height)
      .reduce((a, b) => a > b ? a : b);
  final pixels = Uint8List(width * height * 4)
    ..fillRange(0, width * height * 4, 255);
  for (var lane = 0; lane < lanes.length; lane++) {
    final source = lanes[lane];
    if (source == null) continue;
    final image = source.image;
    for (var y = 0; y < height; y++) {
      final sy = (y * image.height) ~/ height;
      for (var x = 0; x < width; x++) {
        final sx = (x * image.width) ~/ width;
        pixels[(y * width + x) * 4 + lane] =
            image.pixels[(sy * image.width + sx) * 4 + source.channel];
      }
    }
  }
  return Rgba8Image(width: width, height: height, pixels: pixels);
}

/// A packed map on [device], as [uploadCoatMap] and [uploadSheenMap] share
/// it.
final class PackedMap {
  /// [texture], sampled with [sampler].
  const PackedMap({required this.texture, required this.sampler});

  /// The packed texture on the device.
  final TextureHandle texture;

  /// How it is sampled: the first source's sampling.
  final SamplerDescriptor sampler;

  @override
  bool operator ==(Object other) =>
      other is PackedMap &&
      other.texture == texture &&
      other.sampler == sampler;

  @override
  int get hashCode => Object.hash(texture, sampler);

  @override
  String toString() => 'PackedMap(texture: $texture, sampler: $sampler)';
}

/// [layers]' coat map on [device]: red the clear coat, green its roughness,
/// blue the transmission and alpha the thickness — `M3`. Null when no such
/// texture is there or none of them decodes, which binds white — the factors
/// alone: absent, not refused. A device that refuses the packed texture
/// throws its [DeviceResourceException].
///
/// [image] decodes one binding's image; a caller that has already decoded it
/// for another slot hands back the same pixels. The sampler is the first
/// source's: a coat and its roughness authored together are sampled alike.
Future<PackedMap?> uploadCoatMap(
  GraphicsDevice device,
  MaterialExtensions layers, {
  required Future<Rgba8Image?> Function(TextureBinding binding) image,
}) => _uploadPacked(device, layers.coatMapSources, image);

/// [layers]' sheen map on [device] — `M2`: the sheen colour's red, green and
/// blue, still sRGB as authored, and its roughness in alpha. Null, and white,
/// as [uploadCoatMap].
Future<PackedMap?> uploadSheenMap(
  GraphicsDevice device,
  MaterialExtensions layers, {
  required Future<Rgba8Image?> Function(TextureBinding binding) image,
}) => _uploadPacked(device, layers.sheenMapSources, image);

/// [layers]' specular map on [device], for `LightingModel.pbrLayeredFull`:
/// the specular colour's red, green and blue, still sRGB as authored, and
/// the strength in alpha (`MaterialExtensions.specularMapSources`). Null,
/// and white, as [uploadCoatMap].
Future<PackedMap?> uploadSpecularMap(
  GraphicsDevice device,
  MaterialExtensions layers, {
  required Future<Rgba8Image?> Function(TextureBinding binding) image,
}) => _uploadPacked(device, layers.specularMapSources, image);

Future<PackedMap?> _uploadPacked(
  GraphicsDevice device,
  List<PackedMapSource?> sources,
  Future<Rgba8Image?> Function(TextureBinding binding) image,
) async {
  final lanes = <PackedLane?>[
    for (final source in sources)
      switch (source == null ? null : await image(source.binding)) {
        final Rgba8Image decoded => PackedLane(
          image: decoded,
          channel: source!.channel,
        ),
        null => null,
      },
  ];
  final packed = packLanes(lanes);
  if (packed == null) return null;
  final sampling = sources.nonNulls.first.binding.sampling;
  return PackedMap(
    texture: uploadRgba8(device, packed, sampling: sampling),
    sampler: samplerOptionsFor(sampling),
  );
}
