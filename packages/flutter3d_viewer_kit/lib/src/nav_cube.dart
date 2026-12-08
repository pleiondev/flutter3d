// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:vector_math/vector_math.dart';

/// One of the twenty-six places on a navigation cube: six faces, twelve
/// edges and eight corners.
///
/// **Named by which way it faces.** Each of [x], [y] and [z] is −1, 0 or 1,
/// and not all three are zero: (0, 0, 1) is the front face, (1, 1, 0) the
/// edge between the right and the top, (1, 1, 1) the top front right corner.
/// The view it stands for looks at the model from that direction, so
/// [direction] is where the camera goes, seen from the target.
final class NavCubeRegion {
  /// The region facing ([x], [y], [z]).
  NavCubeRegion(this.x, this.y, this.z) {
    if (x.abs() > 1 ||
        y.abs() > 1 ||
        z.abs() > 1 ||
        (x == 0 && y == 0 && z == 0)) {
      throw ArgumentError('a region is three of -1, 0 and 1, not all zero');
    }
  }

  /// Every region, faces first, then edges, then corners.
  static final List<NavCubeRegion> all = <NavCubeRegion>[
    for (final count in const <int>[1, 2, 3])
      for (var x = -1; x <= 1; x++)
        for (var y = -1; y <= 1; y++)
          for (var z = -1; z <= 1; z++)
            if (x.abs() + y.abs() + z.abs() == count) NavCubeRegion(x, y, z),
  ];

  /// Right (1) or left (−1).
  final int x;

  /// Top (1) or bottom (−1).
  final int y;

  /// Front (1) or back (−1).
  final int z;

  /// Whether this is a face.
  bool get isFace => x.abs() + y.abs() + z.abs() == 1;

  /// Whether this is an edge.
  bool get isEdge => x.abs() + y.abs() + z.abs() == 2;

  /// Whether this is a corner.
  bool get isCorner => x.abs() + y.abs() + z.abs() == 3;

  /// From the target towards the camera, unit length.
  Vector3 get direction =>
      Vector3(x.toDouble(), y.toDouble(), z.toDouble())..normalize();

  /// The orbit angles that look from [direction], as `OrbitController`
  /// measures them: the camera sits at `(sin yaw · cos pitch, sin pitch,
  /// cos yaw · cos pitch)` from the target.
  ///
  /// Straight down or up has no yaw of its own, and keeps [currentYaw] so
  /// the picture does not spin as it arrives. The pitch is held [poleMargin]
  /// short of the pole, where an orbit's up vector is undefined; an orbit
  /// clamps there anyway.
  NavCubeView view({double currentYaw = 0.0, double poleMargin = 1e-3}) {
    final d = direction;
    final limit = math.pi / 2 - poleMargin;
    final pitch = math.asin(d.y.clamp(-1.0, 1.0)).clamp(-limit, limit);
    final yaw = (x == 0 && z == 0) ? currentYaw : math.atan2(d.x, d.z);
    return NavCubeView(yaw: yaw, pitch: pitch);
  }

  /// What the region is called: `Front`, `Top Right`, `Top Front Right`.
  String get label => <String>[
    if (y == 1) 'Top',
    if (y == -1) 'Bottom',
    if (z == 1) 'Front',
    if (z == -1) 'Back',
    if (x == 1) 'Right',
    if (x == -1) 'Left',
  ].join(' ');

  @override
  bool operator ==(Object other) =>
      other is NavCubeRegion && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'NavCubeRegion($label)';
}

/// The orbit angles a [NavCubeRegion] looks from.
final class NavCubeView {
  /// [yaw] and [pitch], in radians.
  const NavCubeView({required this.yaw, required this.pitch});

  /// The turn about the vertical axis, in radians.
  final double yaw;

  /// The elevation, in radians.
  final double pitch;

  /// [from] turned to this view: the same target and distance, this yaw
  /// (plus or minus whole turns, whichever is nearest [from]'s, so the
  /// camera takes the short way round) and this pitch.
  ///
  /// What an orbit the application does not hand out flies to:
  /// `controller.flyToPose(view.poseFrom(controller.pose))` turns an
  /// `OrbitCamera3D` or a product viewer as [applyTo] turns an
  /// `OrbitController`.
  OrbitPose poseFrom(OrbitPose from) =>
      from.copyWith(yaw: _nearestTurn(from.yaw, yaw), pitch: pitch);

  /// Swings [orbit] to this view over [seconds], at once when zero.
  void applyTo(OrbitController orbit, {double seconds = 0.35}) {
    if (seconds > 0) {
      final to = poseFrom(orbit.pose);
      orbit.animateTo(yaw: to.yaw, pitch: to.pitch, seconds: seconds);
    } else {
      orbit
        ..yaw = yaw
        ..pitch = pitch
        ..apply();
    }
  }

  /// [target] plus or minus whole turns, whichever is nearest [from], so
  /// the camera takes the short way round.
  static double _nearestTurn(double from, double target) {
    const turn = 2 * math.pi;
    return target + ((from - target) / turn).roundToDouble() * turn;
  }

  @override
  String toString() => 'NavCubeView(yaw: $yaw, pitch: $pitch)';
}

/// One face of the cube as it is painted: four corners on screen, how far
/// back it is, and the region it stands for.
final class NavCubeFace {
  NavCubeFace._(this.region, this.corners, this.depth, this.facing);

  /// The face's region.
  final NavCubeRegion region;

  /// The four corners in the cube's square, x right and y up, from −1 to 1
  /// across the cube's [NavCube.extent].
  final List<Vector2> corners;

  /// How far the face's centre is from the viewer, in units of the cube's
  /// [NavCube.extent]; paint the greatest first.
  final double depth;

  /// How squarely the face looks at the viewer, a cosine from 0 (edge on)
  /// to 1, unitless.
  /// A painter shades by it, and skips a face at or below zero.
  final double facing;
}

/// The cube in the corner of a viewer that shows which way the camera faces
/// and swings it to a face, an edge or a corner when tapped.
///
/// **Arithmetic and nothing else.** [faces] says where the six faces are on
/// screen for a camera at a given yaw and pitch, nearest last, which is all
/// a painter needs; [hit] says which of the twenty-six regions a point of
/// the cube's square lands on, which is all a tap needs. The widget that
/// paints and listens is the application's, drawn in whatever style it
/// has; what it must not get wrong — the cube turning the same way as the
/// model, and a tap on a corner meaning that corner — is here and tested.
///
/// The cube is seen through an orthographic camera with the main camera's
/// orientation, so it turns as the model does and never grows a
/// perspective of its own.
final class NavCube {
  /// A cube whose edge and corner bands are [band] of a face's half width.
  NavCube({this.band = 0.3, this.extent = 1.6});

  /// How wide the strips along a face's sides are, as a fraction of half the
  /// face: a tap within them means the edge or the corner, not the face.
  final double band;

  /// How much of the square the cube's diagonal view spans: the half width
  /// of the square in cube units. A cube of half size one seen corner on is
  /// √3 across from its centre, so a little over 1.6 keeps it inside.
  final double extent;

  /// The six faces for a camera at [yaw] and [pitch], farthest first.
  List<NavCubeFace> faces({required double yaw, required double pitch}) {
    final basis = _Basis(yaw, pitch);
    final out = <NavCubeFace>[];
    for (final region in NavCubeRegion.all.where((r) => r.isFace)) {
      final normal = Vector3(
        region.x.toDouble(),
        region.y.toDouble(),
        region.z.toDouble(),
      );
      // Two directions across the face, perpendicular to its normal.
      final u = region.y != 0 ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
      final v = normal.cross(u);
      final corners = <Vector2>[
        for (final (a, b) in const <(double, double)>[
          (-1, -1),
          (1, -1),
          (1, 1),
          (-1, 1),
        ])
          basis.project(normal + u * a + v * b, extent),
      ];
      out.add(
        NavCubeFace._(
          region,
          corners,
          -normal.dot(basis.back),
          normal.dot(basis.back),
        ),
      );
    }
    out.sort((a, b) => b.depth.compareTo(a.depth));
    return out;
  }

  /// The region under the point ([sx], [sy]) of the cube's square — x right
  /// and y up, both from −1 to 1 — for a camera at [yaw] and [pitch]; null
  /// when the point misses the cube.
  NavCubeRegion? hit(
    double sx,
    double sy, {
    required double yaw,
    required double pitch,
  }) {
    final basis = _Basis(yaw, pitch);
    final origin =
        basis.right * (sx * extent) +
        basis.up * (sy * extent) +
        basis.back * 10.0;
    final direction = -basis.back;
    final at = _boxEntry(origin, direction);
    if (at == null) return null;
    final p = origin + direction * at;
    final edge = 1.0 - band;
    int component(double value) => value > edge ? 1 : (value < -edge ? -1 : 0);
    final x = component(p.x);
    final y = component(p.y);
    final z = component(p.z);
    // A point on a face always has that face's component; the bands add the
    // neighbours it is near.
    return NavCubeRegion(x, y, z);
  }
}

/// The main camera's orientation, as the cube's own orthographic view.
final class _Basis {
  _Basis(double yaw, double pitch)
    : back = Vector3(
        math.sin(yaw) * math.cos(pitch),
        math.sin(pitch),
        math.cos(yaw) * math.cos(pitch),
      ),
      right = Vector3(math.cos(yaw), 0, -math.sin(yaw)) {
    up = back.cross(right)..normalize();
  }

  /// From the target towards the camera.
  final Vector3 back;

  /// The screen's right.
  final Vector3 right;

  /// The screen's up.
  late final Vector3 up;

  Vector2 project(Vector3 p, double extent) =>
      Vector2(p.dot(right) / extent, p.dot(up) / extent);
}

/// Where a ray enters the cube from −1 to 1, or null.
double? _boxEntry(Vector3 from, Vector3 along) {
  var enter = 0.0;
  var leave = double.infinity;
  for (var axis = 0; axis < 3; axis++) {
    final d = along[axis];
    final o = from[axis];
    if (d.abs() < 1e-12) {
      if (o < -1 || o > 1) return null;
      continue;
    }
    final a = (-1 - o) / d;
    final b = (1 - o) / d;
    enter = math.max(enter, math.min(a, b));
    leave = math.min(leave, math.max(a, b));
    if (enter > leave) return null;
  }
  return enter;
}
