// Not a fixed step: `portableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flutter3d/flutter3d.dart';

import '../transform/bridged3d.dart';
import '../transform/object3d_component.dart' show shownInFlame;

/// Draws every hitbox under [root] that belongs to a bridged component into
/// [lines], on its component's plane at its component's elevation: green,
/// and red while it is colliding.
///
/// **Flame's `debugMode` draws hitboxes where Flame thinks they are**, flat
/// on its own canvas, which under a perspective 3D camera is nowhere near
/// the craft they belong to. These are drawn in the scene, among the craft,
/// so a hit that seems to miss can be seen to miss, or not.
///
/// A rectangle or a polygon is drawn through its corners, a circle as a
/// ring of [circleSegments] sides. A hitbox with no bridged ancestor has no
/// plane to be drawn on and is left out. One under an instance is drawn as
/// one under a node is, and one under a component in a bent space is bent
/// with it, point by point, as the component is placed.
void addHitboxes3d(DebugDraw lines, Component root, {int circleSegments = 24}) {
  final from = Vector3.zero();
  final to = Vector3.zero();
  for (final hitbox in root.descendants().whereType<ShapeHitbox>()) {
    final owner = hitbox.ancestors().whereType<Bridged3d>().firstOrNull;
    if (owner == null) continue;
    if (owner is HasVisibility && !shownInFlame(owner as HasVisibility)) {
      continue;
    }
    final plane = owner.plane;
    final space = owner.space;
    final lift = owner.elevation;
    final at = plane.constant + lift;
    final color = hitbox.isColliding ? _colliding : _clear;
    void place(Vector2 p, Vector3 out) => space == null
        ? plane.to3dInto(p.x, p.y, out, at: at)
        : space.place(p.x, p.y, lift, out);

    final List<Vector2> outline = switch (hitbox) {
      final PolygonComponent polygon => polygon.globalVertices(),
      final CircleHitbox circle => <Vector2>[
        for (var i = 0; i < circleSegments; i++)
          circle.absoluteCenter +
              Vector2(
                    math.cos(2.0 * math.pi * i / circleSegments),
                    math.sin(2.0 * math.pi * i / circleSegments),
                  ) *
                  (circle.radius * circle.absoluteScale.x.abs()),
      ],
      _ => const <Vector2>[],
    };
    for (var i = 0; i < outline.length; i++) {
      place(outline[i], from);
      place(outline[(i + 1) % outline.length], to);
      lines.addLine(from.clone(), to.clone(), color);
    }
  }
}

final LinearColor _clear = LinearColor.fromSrgb(0.3, 1.0, 0.4);
final LinearColor _colliding = LinearColor.fromSrgb(1.0, 0.3, 0.25);
