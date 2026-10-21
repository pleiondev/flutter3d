/// The endpoint fit every block encoder in this directory starts from, in one
/// place — `gfx-83n`.
///
/// BC1, ASTC and the universal block all begin the same way: find the line a
/// block's sixteen colours actually lie along, and take the two pixels
/// furthest apart on it as the endpoints. Each had its own copy, and
/// `astc4x4_encoder.dart`'s copy carried a comment apologising for being one
/// — Dart's library privacy put `bc1_encoder.dart`'s out of reach, and the
/// answer to that is a file both can import rather than a third transcription.
library;

import 'rgba8_image.dart';

/// A colour as three unrounded channels on the 8-bit scale, `0..255` — a
/// pixel taken into the fit, or a direction through colour space.
final class RgbPoint {
  /// A colour of [r], [g] and [b].
  const RgbPoint(this.r, this.g, this.b);

  /// Red in 8-bit units, `0..255` (or a direction's red component).
  final double r;

  /// Green in 8-bit units, `0..255` (or a direction's green component).
  final double g;

  /// Blue in 8-bit units, `0..255` (or a direction's blue component).
  final double b;
}

/// A block endpoint as whole numbers: three channels at whatever precision
/// the format stores them — `0..255` for the universal block, the format's own
/// range after quantisation for ASTC.
final class RgbEndpoint {
  /// An endpoint of [r], [g] and [b].
  const RgbEndpoint(this.r, this.g, this.b);

  /// Red, in the format's own range.
  final int r;

  /// Green, in the format's own range.
  final int g;

  /// Blue, in the format's own range.
  final int b;
}

/// The two pixels [blockEndpoints] picks: the far end of the block's line
/// and the near one.
final class BlockEndpoints {
  /// The pair [high] and [low].
  const BlockEndpoints({required this.high, required this.low});

  /// The pixel furthest along the principal axis.
  final RgbPoint high;

  /// The pixel furthest back along it.
  final RgbPoint low;
}

/// The alpha range [blockAlphaRange] finds, `0..255` each.
final class AlphaRange {
  /// The range from [low] to [high].
  const AlphaRange({required this.high, required this.low});

  /// The largest alpha in the block.
  final int high;

  /// The smallest alpha in the block.
  final int low;
}

/// The dominant direction sixteen `(r, g, b)` points vary along, found by
/// power iteration on their covariance matrix rather than an eigenvalue
/// solver — a 3×3 matrix converges in a handful of iterations and needs no
/// dependency this package does not already carry.
RgbPoint principalAxis(
  List<RgbPoint> rgb,
  double meanR,
  double meanG,
  double meanB,
) {
  var cRR = 0.0, cRG = 0.0, cRB = 0.0, cGG = 0.0, cGB = 0.0, cBB = 0.0;
  for (final RgbPoint(:r, :g, :b) in rgb) {
    final dr = r - meanR, dg = g - meanG, db = b - meanB;
    cRR += dr * dr;
    cRG += dr * dg;
    cRB += dr * db;
    cGG += dg * dg;
    cGB += dg * db;
    cBB += db * db;
  }

  // Seeded along the block's own colour range rather than an arbitrary axis:
  // a block that varies in only one channel (a pure red gradient, say) would
  // otherwise converge slower from a symmetric start, and eight iterations
  // is a budget chosen assuming a reasonable seed.
  var vr = cRR + cRG + cRB;
  var vg = cRG + cGG + cGB;
  var vb = cRB + cGB + cBB;
  if (vr == 0 && vg == 0 && vb == 0) return const RgbPoint(1, 0, 0); // flat

  for (var i = 0; i < 8; i++) {
    final nr = cRR * vr + cRG * vg + cRB * vb;
    final ng = cRG * vr + cGG * vg + cGB * vb;
    final nb = cRB * vr + cGB * vg + cBB * vb;
    final length = _length(nr, ng, nb);
    if (length == 0) break;
    vr = nr / length;
    vg = ng / length;
    vb = nb / length;
  }
  final length = _length(vr, vg, vb);
  return length == 0
      ? const RgbPoint(1, 0, 0)
      : RgbPoint(vr / length, vg / length, vb / length);
}

/// The two pixels of [pixels] furthest apart when projected onto the block's
/// own [principalAxis] — not the axis's own extremes, which need not be
/// colours any real pixel has.
///
/// **A block's sixteen colours rarely spread along an axis aligned with R, G
/// or B**, so picking `min`/`max` per channel finds a box around the data
/// rather than a line through it — visibly worse on the kind of smooth
/// gradient a real texture is made of.
///
/// A flat block projects every pixel to the same point, so [high] and [low]
/// land on the same pixel; any endpoint works, and the block decodes solid
/// either way.
BlockEndpoints blockEndpoints(List<Rgba8Texel> pixels) {
  final rgb = <RgbPoint>[
    for (final Rgba8Texel(:r, :g, :b) in pixels)
      RgbPoint(r.toDouble(), g.toDouble(), b.toDouble()),
  ];

  var meanR = 0.0, meanG = 0.0, meanB = 0.0;
  for (final RgbPoint(:r, :g, :b) in rgb) {
    meanR += r;
    meanG += g;
    meanB += b;
  }
  meanR /= 16;
  meanG /= 16;
  meanB /= 16;

  final RgbPoint(r: axisR, g: axisG, b: axisB) = principalAxis(
    rgb,
    meanR,
    meanG,
    meanB,
  );

  var minT = double.infinity, maxT = -double.infinity;
  var minIndex = 0, maxIndex = 0;
  for (var i = 0; i < 16; i++) {
    final RgbPoint(:r, :g, :b) = rgb[i];
    final t = (r - meanR) * axisR + (g - meanG) * axisG + (b - meanB) * axisB;
    if (t < minT) {
      minT = t;
      minIndex = i;
    }
    if (t > maxT) {
      maxT = t;
      maxIndex = i;
    }
  }

  return BlockEndpoints(
    high: rgb[maxIndex],
    low: minIndex == maxIndex ? rgb[maxIndex] : rgb[minIndex],
  );
}

double _length(double x, double y, double z) => _sqrt(x * x + y * y + z * z);

/// Newton's method rather than `dart:math`'s `sqrt`, to keep this file — and
/// the encoders that import it — free of an import the rest of them do not
/// need. Twelve iterations converges far past what an 8-bit endpoint holds.
double _sqrt(double x) {
  if (x <= 0) return 0;
  var guess = x;
  for (var i = 0; i < 12; i++) {
    guess = 0.5 * (guess + x / guess);
  }
  return guess;
}

/// The alpha range of one block, brightest first — the endpoint pair the
/// alpha half of a block format starts from, and a straight min/max because
/// alpha is one channel and has no axis to find.
AlphaRange blockAlphaRange(List<Rgba8Texel> pixels) {
  var lo = 255, hi = 0;
  for (final Rgba8Texel(:a) in pixels) {
    if (a < lo) lo = a;
    if (a > hi) hi = a;
  }
  return AlphaRange(high: hi, low: lo);
}
