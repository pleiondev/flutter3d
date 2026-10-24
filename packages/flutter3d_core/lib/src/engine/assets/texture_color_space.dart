/// What the numbers in a texture mean: sRGB-encoded colour, or linear light
/// — 41 N1.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// How a texture's texels encode colour, which a colour slot reads to know
/// whether to decode them.
///
/// **A colour slot works in linear light**: the base colour and the emissive
/// map are decoded from sRGB in the shader, because that is how an image is
/// authored and stored. A texture whose texels already are linear light — a
/// video or camera frame delivered linear, a picture the engine rendered, an
/// HDR emissive map — decoded again comes out dark and crushed. Its upload
/// says so instead, and the slot reads it as it stands.
///
/// **An open set.** A final class with const instances rather than an enum,
/// as `ShadowFilter` is, so a wide-gamut space added in a minor breaks
/// nobody's `switch`; a slot reads every space but [linear] as sRGB.
///
/// **Carried by the texture, not by the slot.** The upload paths record it
/// against the handle — `uploadEncodedImage`'s and `uploadRgba8`'s
/// `colorSpace:`, which a texture source of one's own (a video frame) calls
/// [assign] for — and [of] answers it wherever the texture is bound, so one
/// texture in two materials is read the same way in both. A texture nothing
/// assigned is [srgb], which is what every colour slot read before there was
/// a choice; one in a format whose sampler decodes sRGB itself
/// (`TextureFormat.isSrgb`) samples as linear light and is [linear].
final class TextureColorSpace {
  const TextureColorSpace._(this.name);

  /// The name it is written down as.
  final String name;

  /// sRGB-encoded colour: what PNG and JPEG images hold, and what a colour
  /// slot decodes. The default.
  static const TextureColorSpace srgb = TextureColorSpace._('srgb');

  /// Linear light, read by a colour slot as it stands: a float texture, a
  /// frame rendered or decoded linear, a texture whose sampler decodes it.
  static const TextureColorSpace linear = TextureColorSpace._('linear');

  /// The spaces this version knows.
  static const List<TextureColorSpace> values = <TextureColorSpace>[
    srgb,
    linear,
  ];

  /// The space called [name], or null for a name this version does not know.
  static TextureColorSpace? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static final Expando<TextureColorSpace> _assigned =
      Expando<TextureColorSpace>('TextureColorSpace');

  /// The space [texture]'s texels are in: what was [assign]ed to it, else
  /// [linear] for a format whose sampler decodes sRGB, else [srgb].
  static TextureColorSpace of(TextureHandle texture) =>
      _assigned[texture] ?? (texture.format.isSrgb ? linear : srgb);

  /// Records that [texture]'s texels are in [space], and returns it.
  ///
  /// For a texture made some way other than the upload paths: a video frame,
  /// a camera, a target the application renders into and then binds as a
  /// material's map. Kept with the handle for as long as the handle lives.
  static TextureHandle assign(TextureHandle texture, TextureColorSpace space) {
    _assigned[texture] = space;
    return texture;
  }

  /// Whether a colour slot reads texels in this space as they stand, rather
  /// than decoding them from sRGB: true for [linear] alone.
  bool get readAsLinear => identical(this, linear);

  @override
  String toString() => 'TextureColorSpace.$name';
}
