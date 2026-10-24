/// `EnvironmentMap.equirectToCubeFaces(bilinear: true)`: a face texel
/// between panorama pixels is their blend, across the seam as well.
///
///     dart test test/engine/environment_equirect_bilinear_test.dart
///
/// **Measured on a panorama whose columns alternate black and white.**
/// Nearest sampling can only ever hand back one or the other; the centre of
/// the +Z face looks at the seam between the last column and the first, and
/// the centre of −Z between the second and third, so a bilinear read lands
/// half way at both, and the +Z one only if longitude wraps.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

/// Four columns by two rows, black, white, black, white, alpha whole.
ByteData _stripes() {
  final data = ByteData(4 * 2 * 4);
  for (var y = 0; y < 2; y++) {
    for (var x = 0; x < 4; x++) {
      final at = (y * 4 + x) * 4;
      final level = x.isOdd ? 255 : 0;
      data
        ..setUint8(at, level)
        ..setUint8(at + 1, level)
        ..setUint8(at + 2, level)
        ..setUint8(at + 3, 255);
    }
  }
  return data;
}

/// Red of the texel at the centre of [face], [size] even, as the mean of
/// the four texels around it.
double _centre(List<ByteData> faces, int face, int size) {
  final half = size ~/ 2;
  var sum = 0;
  for (final (x, y) in <(int, int)>[
    (half - 1, half - 1),
    (half, half - 1),
    (half - 1, half),
    (half, half),
  ]) {
    sum += faces[face].getUint8((y * size + x) * 4);
  }
  return sum / 4;
}

void main() {
  test('nearest, the default, hands back only the pixels it was given', () {
    final faces = EnvironmentMap.equirectToCubeFaces(
      _stripes(),
      width: 4,
      height: 2,
      size: 8,
    )!;
    for (final face in faces) {
      for (var i = 0; i < 64; i++) {
        expect(face.getUint8(i * 4), anyOf(0, 255));
      }
    }
  });

  test('bilinear blends the two columns either side of a direction', () {
    final faces = EnvironmentMap.equirectToCubeFaces(
      _stripes(),
      width: 4,
      height: 2,
      size: 64,
      bilinear: true,
    )!;
    // −Z looks between columns one and two, white and black.
    expect(_centre(faces, 5, 64), closeTo(127.5, 6.0));
    // +Z looks at the seam, between column three and column zero: half way
    // only when the right edge's neighbour is the left edge.
    expect(_centre(faces, 4, 64), closeTo(127.5, 6.0));
    // Alpha stays whole: four whole alphas blend to a whole one.
    expect(faces[4].getUint8(3), 255);
  });

  test('bilinear clamps at the poles rather than wrapping top to bottom', () {
    final data = ByteData(4 * 2 * 4);
    for (var i = 0; i < 4; i++) {
      // The top row white, the bottom black.
      data
        ..setUint8(i * 4, 255)
        ..setUint8(i * 4 + 3, 255)
        ..setUint8((4 + i) * 4 + 3, 255);
    }
    final faces = EnvironmentMap.equirectToCubeFaces(
      data,
      width: 4,
      height: 2,
      size: 8,
      bilinear: true,
    )!;
    // Straight up is above the first row's centre: the first row, whole.
    expect(_centre(faces, 2, 8), greaterThan(250));
    expect(_centre(faces, 3, 8), lessThan(5));
  });
}
