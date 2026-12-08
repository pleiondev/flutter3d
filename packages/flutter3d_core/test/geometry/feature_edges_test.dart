// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `findFeatureEdges`: creases past an angle, an open surface's rim, and
/// corners welded by position so a flat-shaded mesh has edges at all.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:test/test.dart';

/// Segments in [edges], six floats each.
int _segments(Float32List edges) => edges.length ~/ 6;

void main() {
  test('a flat-shaded cube has its twelve edges', () {
    // Twenty-four corners, four a face: no two faces share an index, so the
    // weld is what finds an edge at all. Mutation: key edges by index rather
    // than by welded corner — every edge is a boundary of one face, and with
    // boundaries off there are none.
    final cube = CuboidShape().build();
    expect(_segments(findFeatureEdges(cube, boundaries: false)), 12);
    expect(_segments(findFeatureEdges(cube)), 12);
  });

  test('every end lies on the cube, along one axis', () {
    final edges = findFeatureEdges(CuboidShape().build());
    for (var s = 0; s < _segments(edges); s++) {
      var changed = 0;
      for (var axis = 0; axis < 3; axis++) {
        expect(edges[s * 6 + axis].abs(), closeTo(0.5, 1e-6));
        if (edges[s * 6 + axis] != edges[s * 6 + 3 + axis]) changed++;
      }
      expect(changed, 1);
    }
  });

  test(
    'a smooth sphere has no creases until the angle is below its facets',
    () {
      final sphere = const SphereShape(segments: 16, rings: 8).build();
      // Neighbouring facets of sixteen around turn by 22.5 degrees at most.
      // Mutation: compare the cosine the wrong way round — every edge is a
      // crease and the sphere comes out a wire cage.
      expect(_segments(findFeatureEdges(sphere)), 0);
      expect(
        _segments(findFeatureEdges(sphere, creaseAngle: 5 * math.pi / 180)),
        greaterThan(100),
      );
    },
  );

  test('an open surface keeps its rim, unless boundaries are off', () {
    final plane = const PlaneShape(
      width: 2,
      depth: 2,
      widthSegments: 2,
      depthSegments: 2,
    ).build();
    // Two by two quads: eight rim segments and no creases inside.
    expect(_segments(findFeatureEdges(plane)), 8);
    expect(_segments(findFeatureEdges(plane, boundaries: false)), 0);
  });

  test('a crease is kept by the angle its faces turn', () {
    // Two triangles folded along x by 60 degrees.
    final s = math.sin(math.pi / 3), c = math.cos(math.pi / 3);
    final fold = MeshData(
      layout: VertexLayout.positionOnly,
      vertices: Float32List.fromList(<double>[
        0, 0, 0, //
        1, 0, 0, //
        0, 1, 0, //
        0, -c, -s, //
      ]),
      indices: Uint32List.fromList(<int>[0, 1, 2, 1, 0, 3]),
    );
    expect(
      _segments(
        findFeatureEdges(fold, creaseAngle: math.pi / 2, boundaries: false),
      ),
      0,
    );
    final edges = findFeatureEdges(
      fold,
      creaseAngle: math.pi / 6,
      boundaries: false,
    );
    expect(edges, <double>[0, 0, 0, 1, 0, 0]);
  });

  test('a mesh with no triangles has no edges', () {
    expect(
      findFeatureEdges(
        MeshData(
          layout: VertexLayout.positionOnly,
          vertices: Float32List(0),
          indices: Uint32List(0),
        ),
      ),
      isEmpty,
    );
  });
}
