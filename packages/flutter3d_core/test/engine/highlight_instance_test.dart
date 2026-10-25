/// A selected instance is outlined, not its batch:
/// `RenderSettings.highlightedInstances` draws a box round one copy.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Unit cubes at x = −3, 0 and 3, in a batch moved up by two.
InstancedMeshNode _row() {
  final batch = InstancedMeshNode(
    CpuMesh(CuboidShape(size: Vector3.all(1.0)).build()),
    RenderMaterial(),
    capacity: 3,
    name: 'row',
  )..setPosition(0.0, 2.0, 0.0);
  for (final x in <double>[-3.0, 0.0, 3.0]) {
    batch.addInstance(Matrix4.translationValues(x, 0.0, 0.0));
  }
  return batch;
}

/// The box round every vertex [lines] holds.
Aabb3 _extent(DebugDraw lines) {
  final floats = Float32List.sublistView(lines.vertexBytes);
  final box = Aabb3.minMax(
    Vector3.all(double.infinity),
    Vector3.all(double.negativeInfinity),
  );
  for (var i = 0; i < lines.vertexCount; i++) {
    final at = i * DebugDraw.floatsPerVertex;
    box.hullPoint(Vector3(floats[at], floats[at + 1], floats[at + 2]));
  }
  return box;
}

void main() {
  test('one copy is outlined by its own box, in the scene\'s space', () {
    // Mutation: outline the batch — the box spans x from −3.5 to 3.5;
    // leave the node's transform out — the box sits at y = 0.
    final batch = _row();
    final scene = Scene()..add(batch);
    final lines = DebugDraw()
      ..buildForScene(
        scene,
        const DebugDrawSettings(),
        highlightedInstances: <InstanceRef>[InstanceRef(batch, 2)],
      );

    expect(lines.lineCount, 12, reason: 'one box');
    final box = _extent(lines);
    expect(box.min.x, closeTo(2.5, 1e-5));
    expect(box.max.x, closeTo(3.5, 1e-5));
    expect(box.min.y, closeTo(1.5, 1e-5));
    expect(box.max.y, closeTo(2.5, 1e-5));
  });

  test('a copy past the drawn ones, or of a hidden batch, is skipped', () {
    // Mutation: draw every ref — a box round a slot nothing draws.
    final batch = _row();
    final scene = Scene()..add(batch);
    final lines = DebugDraw()
      ..buildForScene(
        scene,
        const DebugDrawSettings(),
        highlightedInstances: <InstanceRef>[InstanceRef(batch, 3)],
      );
    expect(lines.isEmpty, isTrue);

    batch.isVisible = false;
    lines.buildForScene(
      scene,
      const DebugDrawSettings(),
      highlightedInstances: <InstanceRef>[InstanceRef(batch, 0)],
    );
    expect(lines.isEmpty, isTrue);
  });

  test('the setting is part of what makes two settings equal', () {
    // Mutation: leave it out of `==` — a selection that moved to another
    // copy compares equal, and a steady frame is not redrawn.
    final batch = _row();
    final one = RenderSettings(
      highlightedInstances: <InstanceRef>[InstanceRef(batch, 0)],
    );
    expect(
      one,
      RenderSettings(
        highlightedInstances: <InstanceRef>[InstanceRef(batch, 0)],
      ),
    );
    expect(one == one.copyWith(highlightedInstances: <InstanceRef>[]), isFalse);
    expect(
      one ==
          one.copyWith(
            highlightedInstances: <InstanceRef>[InstanceRef(batch, 1)],
          ),
      isFalse,
    );
    expect(const RenderSettings().highlightedInstances, isEmpty);
  });
}
