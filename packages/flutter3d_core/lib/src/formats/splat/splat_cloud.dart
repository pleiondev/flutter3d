// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A cloud of 3D Gaussians — `gfx-80n`.
///
/// **What a splat is, in one paragraph, because the name hides it.** A Gaussian
/// splat is not a point and not a sprite: it is an ellipsoid of fading opacity,
/// described by where its centre is, how far it reaches along three axes, which
/// way those axes point, what colour it is and how opaque its middle is. A
/// capture of a real place is a few million of them, fitted so that the sum of
/// what they cover, blended back to front, is the photographs it was fitted to.
/// Nothing about it is a mesh, which is why none of the engine's mesh path
/// applies.
///
/// **Flat arrays, not a list of objects.** A million splats is a million
/// allocations the moment each one is a class, and the sort below touches every
/// centre on every camera move. Everything here is `Float32List` in the layout
/// the draw wants, so loading is a copy and sorting is a permutation of indices
/// rather than of records.
///
/// This file is the data and the arithmetic that turns the stored parameters
/// into what a renderer needs. Nothing here draws.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../srgb.dart';

/// The spherical-harmonic normalisation the 3D Gaussian Splatting papers and
/// every exporter after them use for the zeroth band.
///
/// Copied rather than derived, the choice `inflate.dart` makes for RFC 1951's
/// tables: it is `0.5 * sqrt(1 / pi)`, and a version worked out here would be a
/// second answer to a question the file format has already answered.
const double splatShC0 = 0.28209479177387814;

/// A fitted cloud, in the units the file stored.
final class SplatCloud {
  /// A cloud of as many splats as [centers] holds triples.
  ///
  /// Throws an [ArgumentError] when the other arrays do not hold as many
  /// splats at their own strides, when [shDegree] is outside 0 to 4, or
  /// when [shRest] (null for none) does not match the degree.
  SplatCloud({
    required this.centers,
    required this.colors,
    required this.scales,
    required this.rotations,
    this.shDegree = 0,
    Float32List? shRest,
  }) : count = centers.length ~/ 3,
       shRest = shRest ?? Float32List(0) {
    if (colors.length != count * 4 ||
        scales.length != count * 3 ||
        rotations.length != count * 4) {
      throw ArgumentError(
        'A cloud of $count splats needs ${count * 3} centre floats, '
        '${count * 4} colour floats, ${count * 3} scale floats and '
        '${count * 4} rotation floats; got ${centers.length}, '
        '${colors.length}, ${scales.length} and ${rotations.length}.',
      );
    }
    if (shDegree < 0 || shDegree > 4) {
      throw ArgumentError('shDegree is $shDegree; a cloud carries 0 to 4.');
    }
    if (this.shRest.length != count * shRestFloatsPerSplat) {
      throw ArgumentError(
        'A cloud of $count splats at spherical-harmonic degree $shDegree '
        'needs ${count * shRestFloatsPerSplat} higher-band floats; got '
        '${this.shRest.length}.',
      );
    }
  }

  /// How many splats. Every array below is this long times its own stride.
  final int count;

  /// `xyz` per splat, in world units.
  final Float32List centers;

  /// Linear RGB and alpha per splat, already through the sigmoid and the
  /// spherical-harmonic constant — the file stores neither.
  final Float32List colors;

  /// The ellipsoid's reach along its own three axes, in world units, already
  /// through the exponential the file stores it under.
  final Float32List scales;

  /// `xyzw`, normalised. The file's own order is `w` first; this is not, so
  /// that it matches every other quaternion in this engine.
  final Float32List rotations;

  /// The highest spherical-harmonic band the source carried, 0 to 4 — glTF
  /// stops at 3, SPZ goes to 4.
  ///
  /// **Carried, not drawn.** [colors] is band 0 alone, which is the colour a
  /// splat has from every direction; the higher bands are what makes it
  /// change with the viewing angle, and nothing in the draw evaluates them
  /// yet. They are kept rather than dropped so that the stage which does
  /// evaluate them finds them already loaded, from any file that had them.
  final int shDegree;

  /// Bands 1 to [shDegree], [shRestFloatsPerSplat] floats a splat: each
  /// coefficient's `rgb` in the order the band lists them (lowest `m`
  /// first), band 1 before band 2. Empty at degree 0.
  final Float32List shRest;

  /// How many floats of [shRest] each splat owns: `3 × ((d + 1)² − 1)`, so
  /// 9, 24, 45 or 72 for degrees 1 to 4.
  int get shRestFloatsPerSplat => 3 * ((shDegree + 1) * (shDegree + 1) - 1);

  /// The 3×3 covariance of splat [index], written into [out] as six floats:
  /// `xx, xy, xz, yy, yz, zz`.
  ///
  /// **Six rather than nine, because it is symmetric**, and a renderer that
  /// uploaded nine would be sending three numbers it could have computed. The
  /// matrix is `R S Sᵀ Rᵀ`: scale the unit sphere into an ellipsoid, then turn
  /// it. Writing it out this way rather than multiplying two 3×3s is the same
  /// arithmetic with the zeros of the diagonal `S` taken out.
  void covarianceOf(int index, Float32List out, [int at = 0]) {
    final r = Quaternion(
      rotations[index * 4],
      rotations[index * 4 + 1],
      rotations[index * 4 + 2],
      rotations[index * 4 + 3],
    ).asRotationMatrix();
    final sx = scales[index * 3];
    final sy = scales[index * 3 + 1];
    final sz = scales[index * 3 + 2];

    // Columns of `R S`: each column of R scaled by the matching extent.
    final ax = r.entry(0, 0) * sx, ay = r.entry(1, 0) * sx;
    final az = r.entry(2, 0) * sx;
    final bx = r.entry(0, 1) * sy, by = r.entry(1, 1) * sy;
    final bz = r.entry(2, 1) * sy;
    final cx = r.entry(0, 2) * sz, cy = r.entry(1, 2) * sz;
    final cz = r.entry(2, 2) * sz;

    out[at] = ax * ax + bx * bx + cx * cx;
    out[at + 1] = ax * ay + bx * by + cx * cy;
    out[at + 2] = ax * az + bx * bz + cx * cz;
    out[at + 3] = ay * ay + by * by + cy * cy;
    out[at + 4] = ay * az + by * bz + cy * cz;
    out[at + 5] = az * az + bz * bz + cz * cz;
  }

  /// The indices of every splat, ordered far to near along [forward] from
  /// [eye], which is the order alpha blending has to draw them in.
  ///
  /// **Back to front and not a depth test, which is the whole of why this
  /// exists.** A Gaussian is translucent everywhere, so two of them overlapping
  /// give a different colour depending on which was drawn first; a depth buffer
  /// answers "which is in front" and blending needs "which is behind". Getting
  /// it backwards does not look like an ordering bug, it looks like the wrong
  /// colours.
  ///
  /// Writes into [into] when one long enough is given, so a frame that sorts
  /// every time the camera moves allocates nothing.
  Int32List sortedBackToFront(
    Vector3 eye,
    Vector3 forward, {
    Int32List? into,
    Float32List? depths,
  }) {
    final order = (into != null && into.length >= count)
        ? into
        : Int32List(count);
    final keys = (depths != null && depths.length >= count)
        ? depths
        : Float32List(count);

    for (var i = 0; i < count; i++) {
      order[i] = i;
      keys[i] =
          (centers[i * 3] - eye.x) * forward.x +
          (centers[i * 3 + 1] - eye.y) * forward.y +
          (centers[i * 3 + 2] - eye.z) * forward.z;
    }

    // Along the view axis rather than by true distance: the two disagree only
    // off to the sides of the frame, where the difference is smaller than the
    // splats are, and one multiply-add per splat beats a square root on a
    // million of them every time the camera turns.
    final view = order.sublist(0, count)
      ..sort((a, b) => keys[b].compareTo(keys[a]));
    order.setRange(0, count, view);
    return order;
  }
}

/// [logit] through the logistic function, which is how a file stores opacity.
double splatOpacity(double logit) => 1.0 / (1.0 + math.exp(-logit));

/// A zeroth-band spherical-harmonic coefficient as a colour channel, in the
/// space it was fitted in and unclamped — the raw sum the file's numbers make.
///
/// What the engine draws is [splatColor]'s answer, not this one.
double splatChannel(double coefficient) => 0.5 + splatShC0 * coefficient;

/// The colour space a splat's colours were fitted in, as
/// `KHR_gaussian_splatting`'s `colorSpace` names it.
///
/// A PLY or SPZ file does not say, and every trainer that writes one fits it
/// to sRGB-encoded photographs and blends it in that encoding, so [srgb] is
/// what their readers assume unless told otherwise.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class SplatColorSpace {
  const SplatColorSpace._(this.name);

  /// `srgb_rec709_display`: the fitted colours are sRGB-encoded.
  static const SplatColorSpace srgb = SplatColorSpace._('srgb');

  /// `lin_rec709_display`: the fitted colours are already linear.
  static const SplatColorSpace linear = SplatColorSpace._('linear');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<SplatColorSpace> values = <SplatColorSpace>[srgb, linear];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static SplatColorSpace? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'SplatColorSpace.$name';
}

/// A zeroth-band coefficient as the linear channel the engine blends, for a
/// cloud fitted in [space].
///
/// **Clamped at nought first**, because the fit was. The reference rasteriser
/// returns `max(0.5 + C0·c, 0)`, so a coefficient below `−0.5 / C0` never met
/// a gradient and a trained file is full of them; left negative, such a splat
/// subtracts light under a premultiplied blend and draws as a dark speck.
/// **Then decoded**, when the fit was in sRGB, since this engine blends in
/// linear light and encodes on the way out: a mid-grey fitted as 0.5 taken as
/// linear comes back out as about 0.735, which is the whole capture washed
/// out. The curve is defined on `[0, 1]`, so an sRGB channel clamps at one
/// too; a linear one keeps its highlights.
double splatColor(double coefficient, SplatColorSpace space) {
  final channel = math.max(0.0, splatChannel(coefficient));
  return switch (space) {
    SplatColorSpace.srgb => srgbToLinear(math.min(channel, 1.0)),
    SplatColorSpace.linear => channel,
    _ => throw UnsupportedError('no conversion from $space'),
  };
}
