/// A ray names the point of a cloud it passes: a point is a cloud's
/// instance, answered by its index in `PointCloudNode.positions`.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A 100 by 100 grid of points a tenth of a metre apart in the z = 0
/// plane, point `row * 100 + column` at (column / 10, row / 10, 0).
Float32List _grid() {
  final positions = Float32List(100 * 100 * 3);
  for (var row = 0; row < 100; row++) {
    for (var column = 0; column < 100; column++) {
      final i = (row * 100 + column) * 3;
      positions[i] = column / 10;
      positions[i + 1] = row / 10;
    }
  }
  return positions;
}

/// A ray from ([x], [y], 5) straight down −z.
Raycaster _down(double x, double y) =>
    Raycaster()..ray.setFrom(Vector3(x, y, 5.0), Vector3(0.0, 0.0, -1.0));

void main() {
  test('a ray names the point of ten thousand it passes', () {
    // A small leaf, so the walk opens cells. Mutation: test only the
    // points of the first leaf the ray reaches — most points answer null;
    // answer the octree's order entry rather than the point — the index is
    // a shuffled one.
    final cloud = PointCloudNode(
      PointCloud(positions: _grid()),
      leafCapacity: 64,
    );
    Scene().add(cloud);

    for (final (row, column) in <(int, int)>[(0, 0), (37, 81), (99, 12)]) {
      final hit = _down(
        column / 10 + 0.01,
        row / 10 - 0.01,
      ).intersectPoints(cloud, radius: 0.03);
      expect(hit?.instanceIndex, row * 100 + column, reason: '($row, $column)');
      expect(hit!.distance, closeTo(5.0, 1e-5));
      expect(identical(hit.cloud, cloud), isTrue);
    }
    expect(
      _down(0.05, 0.05).intersectPoints(cloud, radius: 0.03),
      isNull,
      reason: 'between four points, further than the radius from each',
    );
  });

  test('the point nearest the eye along the ray wins', () {
    // Two points on one line of sight. Mutation: keep the last point
    // within the radius rather than the nearest — the far one answers.
    final cloud = PointCloudNode.live(capacity: 2)
      ..write(Float32List.fromList(<double>[0, 0, -2, 0, 0, 1]));
    Scene().add(cloud);
    final hit = _down(0.0, 0.0).intersectPoints(cloud, radius: 0.1)!;
    expect(hit.instanceIndex, 1);
    expect(hit.distance, closeTo(4.0, 1e-5));
    expect(hit.point.z, closeTo(1.0, 1e-5));
  });

  test('a cloud moved in the scene is hit where it stands', () {
    // Mutation: leave the node's transform out of the point — the moved
    // point is missed and the ray at its old place hits.
    final cloud = PointCloudNode.live(capacity: 1)
      ..write(Float32List.fromList(<double>[0, 0, 0]))
      ..setPosition(3.0, 0.0, 0.0);
    Scene().add(cloud);
    expect(
      _down(3.0, 0.0).intersectPoints(cloud, radius: 0.1)?.instanceIndex,
      0,
    );
    expect(_down(0.0, 0.0).intersectPoints(cloud, radius: 0.1), isNull);
  });

  test('a hidden cloud is missed', () {
    // Mutation: ignore visibility — the hidden point answers.
    final cloud = PointCloudNode.live(capacity: 1)
      ..write(Float32List.fromList(<double>[0, 0, 0]))
      ..isVisible = false;
    Scene().add(cloud);
    expect(_down(0.0, 0.0).intersectPoints(cloud, radius: 0.1), isNull);
    expect(
      _down(0.0, 0.0).intersectPoints(cloud, radius: 0.1, visibleOnly: false),
      isNotNull,
    );
  });
}
