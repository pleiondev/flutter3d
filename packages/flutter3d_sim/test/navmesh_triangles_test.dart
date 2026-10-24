/// A navigation mesh baked from triangles: two rooms read as a model's
/// geometry route through their doorway as the same rooms built of brushes
/// do.
///
///     dart test test/navmesh_triangles_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const NavMeshSettings _settings = NavMeshSettings(
  cellSize: 0.25,
  agentRadius: 0.35,
);

typedef _Box = (double, double, double, double, double, double);

/// Two rooms either side of a wall, the doorway at its north end.
const List<_Box> _rooms = <_Box>[
  (-6, -1, -4, 6, 0, 4),
  (0, 0, -4, 0.5, 3, 1.5),
  (0, 2.5, 1.5, 0.5, 3, 3.5),
  (0, 0, 3.5, 0.5, 3, 4),
];

Brush _brush(_Box b) => Brush(
  center: WorldPosition(
    (b.$1 + b.$4) / 2,
    (b.$2 + b.$5) / 2,
    (b.$3 + b.$6) / 2,
  ),
  size: Vector3(b.$4 - b.$1, b.$5 - b.$2, b.$6 - b.$3),
);

/// [boxes] as a closed triangle mesh, each face wound counter-clockwise
/// seen from outside, as a glb's are.
NavTriangles _triangles(List<_Box> boxes, {bool flipped = false}) {
  final positions = <double>[];
  final indices = <int>[];
  for (final (x0, y0, z0, x1, y1, z1) in boxes) {
    final base = positions.length ~/ 3;
    // 0..3 the bottom, 4..7 the top, each (x0,z0) (x0,z1) (x1,z1) (x1,z0).
    for (final y in <double>[y0, y1]) {
      positions.addAll(<double>[x0, y, z0, x0, y, z1, x1, y, z1, x1, y, z0]);
    }
    final faces = <List<int>>[
      <int>[4, 5, 6], <int>[4, 6, 7], // top, facing up
      <int>[0, 2, 1], <int>[0, 3, 2], // bottom, facing down
      <int>[0, 1, 5], <int>[0, 5, 4], // x0 side
      <int>[3, 7, 6], <int>[3, 6, 2], // x1 side
      <int>[0, 4, 7], <int>[0, 7, 3], // z0 side
      <int>[1, 2, 6], <int>[1, 6, 5], // z1 side
    ];
    for (final face in faces) {
      final ordered = flipped ? face.reversed : face;
      indices.addAll(ordered.map((i) => base + i));
    }
  }
  return NavTriangles(
    positions: Float32List.fromList(positions),
    indices: indices,
  );
}

final Vector3 _west = Vector3(-4, 0, -2);
final Vector3 _east = Vector3(4, 0, -2);

void main() {
  test('rooms read as triangles route through the doorway', () {
    // Mutation: a bake that ignores its triangles has nothing to stand on.
    final mesh = NavMesh.bake(
      const <Brush>[],
      settings: _settings,
      triangles: _triangles(_rooms),
    );
    expect(mesh.isEmpty, isFalse);
    final route = mesh.route(_west, _east)!;
    expect(route.complete, isTrue);
    // Round the wall's north end, not through it.
    expect(route.points.any((p) => p.z > 1.5), isTrue);
  });

  test('stands where the same rooms of brushes stand, away from edges', () {
    final fromBrushes = NavMesh.bake(
      _rooms.map(_brush).toList(),
      settings: _settings,
    );
    final fromTriangles = NavMesh.bake(
      const <Brush>[],
      settings: _settings,
      triangles: _triangles(_rooms),
    );
    for (var x = -5.0; x <= 5.0; x += 0.5) {
      for (var z = -3.0; z <= 3.0; z += 0.5) {
        // A metre from the wall and its doorway either way, where the two
        // rules for a column at an edge cannot disagree.
        if (x > -1.0 && x < 1.5) continue;
        final at = Vector3(x, 0.0, z);
        expect(
          fromTriangles.polygonAt(at) >= 0,
          fromBrushes.polygonAt(at) >= 0,
          reason: 'at $x, $z',
        );
      }
    }
  });

  test('a face turned down is no floor', () {
    // Mutation: taking a face's slope without its side — a ceiling seen
    // from below is level, and stood on.
    final mesh = NavMesh.bake(
      const <Brush>[],
      settings: _settings,
      triangles: _triangles(<_Box>[_rooms.first], flipped: true),
    );
    expect(mesh.polygonAt(_west), lessThan(0));
  });

  test('triangles and brushes bake together', () {
    // The floor from triangles, the wall from brushes.
    final mesh = NavMesh.bake(
      _rooms.skip(1).map(_brush).toList(),
      settings: _settings,
      triangles: _triangles(<_Box>[_rooms.first]),
    );
    final route = mesh.route(_west, _east)!;
    expect(route.complete, isTrue);
    expect(route.points.any((p) => p.z > 1.5), isTrue);
  });

  test('a bake with no triangles keeps its digest', () {
    final brushes = _rooms.map(_brush).toList();
    expect(
      NavMesh.bake(brushes, settings: _settings, triangles: null).digest,
      NavMesh.bake(brushes, settings: _settings).digest,
    );
  });
}
