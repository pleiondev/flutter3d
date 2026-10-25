/// The collision overlay's shapes: a turned box is drawn turned, a capsule
/// reaches its caps, and a contact shows its cross and its normal.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Every vertex the buffer holds, as points.
List<Vector3> _points(DebugDraw lines) {
  final floats = lines.vertexBytes.buffer.asFloat32List(
    lines.vertexBytes.offsetInBytes,
    lines.vertexCount * DebugDraw.floatsPerVertex,
  );
  return <Vector3>[
    for (var v = 0; v < lines.vertexCount; v++)
      Vector3(
        floats[v * DebugDraw.floatsPerVertex],
        floats[v * DebugDraw.floatsPerVertex + 1],
        floats[v * DebugDraw.floatsPerVertex + 2],
      ),
  ];
}

void main() {
  test('an oriented box is twelve edges through its turned corners', () {
    final lines = DebugDraw()
      ..addOrientedBox(
        Vector3(10.0, 0.0, 0.0),
        Vector3(2.0, 0.5, 0.5),
        ColliderColors.solid,
        // A quarter turn about up: the long side now lies along z.
        rotation: Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), math.pi / 2),
      );
    expect(lines.lineCount, 12);
    final points = _points(lines);
    // Mutation: ignore the rotation, and the box reaches x = 12.
    for (final p in points) {
      expect((p.x - 10.0).abs(), closeTo(0.5, 1e-5));
      expect(p.z.abs(), closeTo(2.0, 1e-5));
    }
  });

  test('a capsule reaches its caps and its radius, and none is drawn '
      'without a radius', () {
    final lines = DebugDraw()
      ..addCapsule(Vector3(0.0, 5.0, 0.0), 0.5, 1.0, ColliderColors.moving);
    final points = _points(lines);
    final top = points.map((p) => p.y).reduce(math.max);
    final bottom = points.map((p) => p.y).reduce(math.min);
    final side = points.map((p) => p.x.abs()).reduce(math.max);
    // Mutation: draw the caps at the segment's ends without the radius.
    expect(top, closeTo(5.0 + 1.0 + 0.5, 1e-5));
    expect(bottom, closeTo(5.0 - 1.0 - 0.5, 1e-5));
    expect(side, closeTo(0.5, 1e-5));

    final none = DebugDraw()
      ..addCapsule(Vector3.zero(), 0.0, 1.0, ColliderColors.moving);
    expect(none.isEmpty, isTrue);
  });

  test('a contact is a cross and a line along its normal', () {
    final lines = DebugDraw()
      ..addContact(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 2.0, 0.0), length: 0.5);
    expect(lines.lineCount, 4);
    final points = _points(lines);
    // The normal is normalised before it is scaled.
    expect(points.last, Vector3(1.0, 0.5, 0.0));

    final flat = DebugDraw()..addContact(Vector3.zero(), Vector3.zero());
    expect(flat.lineCount, 3, reason: 'no normal, no line for it');
  });
}
