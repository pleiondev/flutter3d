/// A ray names the copy of a batch it hit: each instance is the mesh under
/// its own transform, tested a copy at a time, not the batch's box.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A batch of unit cubes on the CPU, one copy at each of [at].
InstancedMeshNode _cubes(List<Matrix4> at) {
  final batch = InstancedMeshNode(
    CpuMesh(CuboidShape(size: Vector3.all(1.0)).build()),
    RenderMaterial(),
    capacity: at.length,
    name: 'cubes',
  );
  for (final m in at) {
    batch.addInstance(m);
  }
  return batch;
}

/// A ray from ([x], [y], 5) straight down −z into [scene].
HitResult? _down(Scene scene, double x, [double y = 0.0]) {
  final caster = Raycaster();
  caster.ray.setFrom(Vector3(x, y, 5.0), Vector3(0.0, 0.0, -1.0));
  return caster.intersectScene(scene);
}

void main() {
  test('a ray names the copy it hit, on its triangles', () {
    // Mutation: test the batch's box, as rc.2 did — every hit answers
    // approximate with no instance.
    final scene = Scene();
    final batch = scene.add(
      _cubes(<Matrix4>[
        Matrix4.translationValues(-3.0, 0.0, 0.0),
        Matrix4.translationValues(0.0, 0.0, 0.0),
        Matrix4.translationValues(3.0, 0.0, 0.0),
      ]),
    );

    for (final (x, index) in <(double, int)>[(-3.0, 0), (0.0, 1), (3.0, 2)]) {
      final hit = _down(scene, x)!;
      expect(identical(hit.node, batch), isTrue);
      expect(hit.instanceIndex, index);
      expect(hit.approximate, isFalse);
      expect(hit.triangleIndex, greaterThanOrEqualTo(0));
      expect(hit.distance, closeTo(4.5, 1e-5));
      expect(hit.point.x, closeTo(x, 1e-5));
      expect(hit.normal.z, closeTo(1.0, 1e-5));
    }
  });

  test('a ray between copies misses, where the batch\'s box would not', () {
    // Mutation: the same — the union of the copies spans the gap.
    final scene = Scene()
      ..add(
        _cubes(<Matrix4>[
          Matrix4.translationValues(-3.0, 0.0, 0.0),
          Matrix4.translationValues(3.0, 0.0, 0.0),
        ]),
      );
    expect(_down(scene, 1.5), isNull);
  });

  test('the nearer of two copies on the line wins', () {
    // Mutation: keep the last copy that hits rather than the nearest — the
    // far one, added second, answers.
    final scene = Scene()
      ..add(
        _cubes(<Matrix4>[
          Matrix4.translationValues(0.0, 0.0, 2.0),
          Matrix4.translationValues(0.0, 0.0, 0.0),
        ]),
      );
    final hit = _down(scene, 0.0)!;
    expect(hit.instanceIndex, 0);
    expect(hit.distance, closeTo(2.5, 1e-5));
  });

  test('a copy is the mesh under its transform inside the node\'s', () {
    // A batch moved ten metres along x, its one copy scaled by two and
    // turned a quarter round y: the cube's face at local −x is the one the
    // ray meets, two metres across, so the hit is a metre short of the
    // copy's centre, and its normal is the world's +z.
    //
    // Mutation: use the node's normal matrix for an instance's hit — the
    // normal comes back along x; leave the node's transform out of the
    // copy's — the ray at x = 10 misses.
    final scene = Scene()
      ..add(
        _cubes(<Matrix4>[
          Matrix4.compose(
            Vector3.zero(),
            Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), math.pi / 2),
            Vector3.all(2.0),
          ),
        ])..setPosition(10.0, 0.0, 0.0),
      );

    final hit = _down(scene, 10.0, 0.5)!;
    expect(hit.instanceIndex, 0);
    expect(hit.distance, closeTo(4.0, 1e-5));
    expect(hit.normal.z, closeTo(1.0, 1e-5));
    expect(_down(scene, 11.5), isNull, reason: 'past the copy\'s face');
  });

  test('a plain mesh hit has no instance', () {
    // Mutation: report instance 0 for every hit.
    final scene = Scene()
      ..add(
        MeshNode(
          CpuMesh(CuboidShape(size: Vector3.all(1.0)).build()),
          RenderMaterial(),
        ),
      );
    final hit = _down(scene, 0.0)!;
    expect(hit.instanceIndex, isNull);
  });
}
