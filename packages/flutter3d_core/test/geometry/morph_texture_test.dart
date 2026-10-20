/// `MorphTexture.pack`'s layout: one column a vertex until a row is as wide
/// as the device allows, then the vertices wrap into further rows.
///
///     dart test test/geometry/morph_texture_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:test/test.dart';

/// A mesh of [vertexCount] vertices at the origin with [targets] targets,
/// target t moving vertex v by (v, t, 1).
MeshData _mesh(int vertexCount, {int targets = 1}) {
  const layout = VertexLayout.positionOnly;
  return MeshData(
    layout: layout,
    vertices: Float32List(vertexCount * layout.floatsPerVertex),
    indices: Uint32List.fromList(<int>[0, 1, 2]),
    morphTargets: <MorphTarget>[
      for (var t = 0; t < targets; t++)
        MorphTarget(
          vertexCount: vertexCount,
          positions: Float32List.fromList(<double>[
            for (var v = 0; v < vertexCount; v++) ...<double>[
              v.toDouble(),
              t.toDouble(),
              1.0,
            ],
          ]),
        ),
    ],
  );
}

/// The position delta [texture] holds for [vertex] of [target], read the way
/// `lib/morph.glsl` addresses it.
List<double> _positionAt(MorphTexture texture, int target, int vertex) {
  final column = vertex % texture.width;
  final band = vertex ~/ texture.width;
  final row = target * MorphTexture.rowsPerTarget * texture.bands + band;
  final at = (row * texture.width + column) * 4;
  return texture.pixels.sublist(at, at + 3);
}

void main() {
  test('a mesh narrower than the limit is one row a stream, as before', () {
    final packed = MorphTexture.pack(_mesh(100, targets: 2), maxWidth: 8192)!;
    expect(packed.width, 100);
    expect(packed.bands, 1);
    expect(packed.height, 2 * MorphTexture.rowsPerTarget);
    expect(_positionAt(packed, 1, 42), <double>[42, 1, 1]);
  });

  test('a mesh wider than the limit wraps into rows of the limit', () {
    // Mutation: keep one column a vertex — a 10 000-texel row, which a
    // device with an 8192 limit refuses, and vertex 9000 is past it.
    final packed = MorphTexture.pack(_mesh(10000, targets: 2), maxWidth: 8192)!;
    expect(packed.width, 8192);
    expect(packed.bands, 2);
    expect(packed.height, 2 * MorphTexture.rowsPerTarget * 2);
    expect(_positionAt(packed, 0, 9000), <double>[9000, 0, 1]);
    expect(_positionAt(packed, 1, 9000), <double>[9000, 1, 1]);
    expect(_positionAt(packed, 1, 8191), <double>[8191, 1, 1]);
  });
}
