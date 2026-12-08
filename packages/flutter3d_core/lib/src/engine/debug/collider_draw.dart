// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

import '../render/debug_draw.dart';
import '../render/debug_draw_gizmos.dart';

/// Colours the collision overlay draws in, one per kind of thing in a
/// collision world, so a screenshot of one reads without a legend. Linear,
/// as [DebugColors] are, picked as the display values below.
abstract final class ColliderColors {
  /// Grey-green, for level geometry that never moves.
  static final LinearColor solid = LinearColor.fromSrgb(0.45, 0.8, 0.5);

  /// Bright green, for a body or a kinematic collider that moves.
  static final LinearColor moving = LinearColor.fromSrgb(0.3, 1.0, 0.4);

  /// Blue-grey, for a body asleep: still in the world, not stepped.
  static final LinearColor sleeping = LinearColor.fromSrgb(0.45, 0.55, 0.7);

  /// Amber, for a trigger: it reports and blocks nothing.
  static final LinearColor trigger = LinearColor.fromSrgb(1.0, 0.75, 0.2);

  /// Red, for a contact point and its normal.
  static final LinearColor contact = LinearColor.fromSrgb(1.0, 0.25, 0.25);
}

/// The shapes a collision world is made of, as lines: oriented boxes,
/// spheres, capsules and contact points, each in scene space as every line
/// of [DebugDraw] is.
///
/// **Shapes, not a physics engine.** The engine's renderer knows nothing of
/// colliders; a package that holds a collision world reads its shapes and
/// draws them through these, from `Renderer.addDebugLines`, so the
/// collision world can be seen over the scene where it really is.
extension DebugDrawColliders on DebugDraw {
  /// The twelve edges of a box reaching [halfExtents] from [center] along
  /// its own axes, turned by [rotation] (none: the world's axes).
  void addOrientedBox(
    Vector3 center,
    Vector3 halfExtents,
    LinearColor color, {
    Quaternion? rotation,
  }) {
    final corners = List<Vector3>.generate(8, (i) {
      final corner = Vector3(
        (i & 1) == 0 ? -halfExtents.x : halfExtents.x,
        (i & 2) == 0 ? -halfExtents.y : halfExtents.y,
        (i & 4) == 0 ? -halfExtents.z : halfExtents.z,
      );
      rotation?.rotate(corner);
      return corner..add(center);
    });
    const edges = <int>[
      0, 1, 1, 3, 3, 2, 2, 0, //
      4, 5, 5, 7, 7, 6, 6, 4, //
      0, 4, 1, 5, 2, 6, 3, 7, //
    ];
    for (var i = 0; i < edges.length; i += 2) {
      addLine(corners[edges[i]], corners[edges[i + 1]], color);
    }
  }

  /// A capsule: a segment `2 * halfHeight` long along its own up axis,
  /// centred on [center] and turned by [rotation], grown by [radius] — two
  /// rings at the cap centres, four lines joining them, and the two
  /// half-circles of each cap in the planes of its axis. A [halfHeight] of
  /// nought draws the sphere it is.
  void addCapsule(
    Vector3 center,
    double radius,
    double halfHeight,
    LinearColor color, {
    Quaternion? rotation,
    int segments = 16,
  }) {
    if (radius <= 0.0 || segments < 4) return;
    Vector3 at(double x, double y, double z) {
      final point = Vector3(x, y, z);
      rotation?.rotate(point);
      return point..add(center);
    }

    final step = 2 * math.pi / segments;
    for (final cap in <double>[-halfHeight, halfHeight]) {
      // The ring round the cap centre.
      for (var i = 0; i < segments; i++) {
        final a = i * step, b = (i + 1) * step;
        addLine(
          at(math.cos(a) * radius, cap, math.sin(a) * radius),
          at(math.cos(b) * radius, cap, math.sin(b) * radius),
          color,
        );
      }
      // The dome, as two half-circles over it.
      final sign = cap < 0 ? -1.0 : 1.0;
      final half = segments ~/ 2;
      for (var i = 0; i < half; i++) {
        final a = i * math.pi / half, b = (i + 1) * math.pi / half;
        final ya = cap + sign * math.sin(a) * radius;
        final yb = cap + sign * math.sin(b) * radius;
        addLine(
          at(math.cos(a) * radius, ya, 0.0),
          at(math.cos(b) * radius, yb, 0.0),
          color,
        );
        addLine(
          at(0.0, ya, math.cos(a) * radius),
          at(0.0, yb, math.cos(b) * radius),
          color,
        );
      }
    }
    if (halfHeight > 0.0) {
      for (final (x, z) in <(double, double)>[
        (radius, 0.0),
        (-radius, 0.0),
        (0.0, radius),
        (0.0, -radius),
      ]) {
        addLine(at(x, -halfHeight, z), at(x, halfHeight, z), color);
      }
    }
  }

  /// A contact: a small cross of [size] at [point] and a line [length]
  /// long along [normal], the way the bodies were pushed apart.
  void addContact(
    Vector3 point,
    Vector3 normal, {
    double size = 0.05,
    double length = 0.25,
    LinearColor? color,
  }) {
    final tint = color ?? ColliderColors.contact;
    addJointCross(point, size, tint);
    if (normal.length2 < 1e-20) return;
    addLine(point, point + normal.normalized() * length, tint);
  }
}
