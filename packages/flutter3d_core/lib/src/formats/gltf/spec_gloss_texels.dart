// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `KHR_materials_pbrSpecularGlossiness` turned into metal-rough, a colour at
/// a time and a texel at a time: what the glTF reader bakes an older
/// exporter's textures through.
///
/// Not exported: the reader is the one caller, and what it produces is an
/// ordinary metal-rough material with two ordinary images.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../image/jpeg_decoder.dart';
import '../image/png_decoder.dart';
import '../image/png_encoder.dart';
import '../image_sniff.dart';

/// The reflectance every dielectric is taken to have, F0 = 4 %, as the
/// metal-rough model assumes.
const double _dielectricSpecular = 0.04;

/// A diffuse colour ([dr], [dg], [db]) and a specular colour ([sr], [sg],
/// [sb]), linear, as a metal-rough base colour and metalness: the
/// conversion Khronos publishes beside the extension's archive.
///
/// Metalness is solved from how bright the two colours are; the base colour
/// is blended from the diffuse towards the specular by it.
({double r, double g, double b, double metallic}) metalRoughFromSpecular(
  double dr,
  double dg,
  double db,
  double sr,
  double sg,
  double sb,
) {
  double brightness(double r, double g, double b) =>
      math.sqrt(0.299 * r * r + 0.587 * g * g + 0.114 * b * b);

  final oneMinusSpecular = 1.0 - math.max(sr, math.max(sg, sb));
  final specularBrightness = brightness(sr, sg, sb);
  final metallic = specularBrightness < _dielectricSpecular
      ? 0.0
      : () {
          const a = _dielectricSpecular;
          final b =
              brightness(dr, dg, db) * oneMinusSpecular / (1.0 - a) +
              specularBrightness -
              2.0 * a;
          final c = a - specularBrightness;
          final discriminant = math.max(b * b - 4.0 * a * c, 0.0);
          return ((-b + math.sqrt(discriminant)) / (2.0 * a)).clamp(0.0, 1.0);
        }();

  double channel(double d, double s) {
    final fromDiffuse =
        d *
        oneMinusSpecular /
        (1.0 - _dielectricSpecular) /
        math.max(1.0 - metallic, 1e-4);
    final fromSpecular =
        (s - _dielectricSpecular * (1.0 - metallic)) / math.max(metallic, 1e-4);
    final t = metallic * metallic;
    return (fromDiffuse + (fromSpecular - fromDiffuse) * t).clamp(0.0, 1.0);
  }

  return (
    r: channel(dr, sr),
    g: channel(dg, sg),
    b: channel(db, sb),
    metallic: metallic,
  );
}

/// [encoded] as RGBA8, or null when it is not a PNG or a baseline JPEG this
/// package decodes (a KTX2, a WebP, a broken file).
DecodedImage? decodeForBaking(Uint8List encoded) {
  try {
    return switch (sniffImageMimeType(encoded)) {
      'image/png' => decodePng(encoded),
      'image/jpeg' => decodeJpeg(encoded),
      _ => null,
    };
  } on Object {
    return null;
  }
}

/// The two images a specular-glossiness material becomes, as PNGs of one
/// size: the base colour (sRGB, alpha straight) and the metal-rough map
/// (roughness in green, metalness in blue, linear).
typedef BakedMetalRough = ({
  Uint8List baseColorPng,
  Uint8List metallicRoughnessPng,
  int width,
  int height,
});

/// [specularGlossiness] (specular sRGB in RGB, glossiness linear in A) and
/// [diffuse] (sRGB, alpha straight; null for white), times their factors,
/// converted texel by texel into a base colour and a metal-rough map.
///
/// **The factors are baked in**: the material that wears the result has a
/// white base colour and metalness and roughness factors of one. The two
/// images may differ in size; the larger sets the result's, and the other
/// is read at the nearest texel, as the two would be sampled at one UV.
BakedMetalRough bakeSpecularGlossiness({
  required DecodedImage specularGlossiness,
  DecodedImage? diffuse,
  List<double> diffuseFactor = const <double>[1, 1, 1, 1],
  List<double> specularFactor = const <double>[1, 1, 1],

  /// The glossiness multiplier, a factor on the texel's alpha.
  double glossinessFactor = 1.0,
}) {
  final sg = specularGlossiness;
  final larger =
      diffuse != null && diffuse.width * diffuse.height > sg.width * sg.height
      ? diffuse
      : sg;
  final width = larger.width;
  final height = larger.height;
  final base = Uint8List(width * height * 4);
  final metalRough = Uint8List(width * height * 4);

  // The texel of [image] under the result's ([x], [y]), as a byte offset.
  int texel(DecodedImage image, int x, int y) {
    final ix = image.width == width ? x : (x * image.width) ~/ width;
    final iy = image.height == height ? y : (y * image.height) ~/ height;
    return (iy * image.width + ix) * 4;
  }

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final s = texel(sg, x, y);
      final sr = _srgbToLinear[sg.rgba[s]] * specularFactor[0];
      final sgreen = _srgbToLinear[sg.rgba[s + 1]] * specularFactor[1];
      final sb = _srgbToLinear[sg.rgba[s + 2]] * specularFactor[2];
      final gloss = sg.rgba[s + 3] / 255.0 * glossinessFactor;
      final (dr, dg, db, da) = switch (diffuse) {
        final DecodedImage image => () {
          final d = texel(image, x, y);
          return (
            _srgbToLinear[image.rgba[d]] * diffuseFactor[0],
            _srgbToLinear[image.rgba[d + 1]] * diffuseFactor[1],
            _srgbToLinear[image.rgba[d + 2]] * diffuseFactor[2],
            image.rgba[d + 3] / 255.0 * diffuseFactor[3],
          );
        }(),
        null => (
          diffuseFactor[0],
          diffuseFactor[1],
          diffuseFactor[2],
          diffuseFactor[3],
        ),
      };
      final solved = metalRoughFromSpecular(dr, dg, db, sr, sgreen, sb);
      final o = (y * width + x) * 4;
      base[o] = _linearToSrgbByte(solved.r);
      base[o + 1] = _linearToSrgbByte(solved.g);
      base[o + 2] = _linearToSrgbByte(solved.b);
      base[o + 3] = (da.clamp(0.0, 1.0) * 255.0).round();
      metalRough[o] = 0;
      metalRough[o + 1] = ((1.0 - gloss).clamp(0.0, 1.0) * 255.0).round();
      metalRough[o + 2] = (solved.metallic * 255.0).round();
      metalRough[o + 3] = 255;
    }
  }
  return (
    baseColorPng: encodeCompressedPng(width, height, base),
    metallicRoughnessPng: encodeCompressedPng(width, height, metalRough),
    width: width,
    height: height,
  );
}

/// Each sRGB byte as linear light.
final Float64List _srgbToLinear = Float64List.fromList(<double>[
  for (var i = 0; i < 256; i++)
    switch (i / 255.0) {
      final c when c <= 0.04045 => c / 12.92,
      final c => math.pow((c + 0.055) / 1.055, 2.4).toDouble(),
    },
]);

/// Linear light [c] as the nearest sRGB byte.
int _linearToSrgbByte(double c) {
  final clamped = c.clamp(0.0, 1.0);
  final encoded = clamped <= 0.0031308
      ? clamped * 12.92
      : 1.055 * math.pow(clamped, 1.0 / 2.4) - 0.055;
  return (encoded * 255.0).round();
}
