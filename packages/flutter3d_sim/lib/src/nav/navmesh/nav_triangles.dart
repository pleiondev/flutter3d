/// Triangles a navigation mesh is baked from, beside or instead of brushes:
/// a building read from a glb, a scanned room, a mesh an editor sculpted.
///
/// ## In the level's frame, float32
///
/// The positions are where the triangles are in the level, relative to its
/// origin — the frame its brushes are rasterised in — as three float32s a
/// vertex, the shape a model's geometry already has once its node's
/// transform is applied. A glb's nodes are placed by the application that
/// read it; this takes what they cover.
///
/// ## Which faces are floors
///
/// A face is a floor when it faces up, by its winding — counter-clockwise
/// seen from the side it faces, glTF's — and is no steeper than the bake's
/// slope. Every other face is solid and nothing stands on it: a wall, a
/// ceiling seen from below, the underside of a table.
///
/// ## What is deliberately not here
///
/// A closed mesh is not filled: the floor under a hollow pillar has the
/// pillar's top as its ceiling, as in any bake from triangles. Its sides
/// fence it off and the erosion takes it, unless the pillar is wider than
/// a body and hollow on purpose.
library;

import 'dart:typed_data';

/// Triangles in the level's frame: [positions] three float32s a vertex,
/// [indices] three a triangle.
final class NavTriangles {
  /// Triangles over [positions] by [indices], walked on as [area] where a
  /// face is a floor. Asserts both lengths are multiples of three.
  NavTriangles({
    required Float32List positions,
    required List<int> indices,
    this.area = 1,
  }) : positions = Float32List.fromList(positions),
       indices = Uint32List.fromList(indices),
       assert(positions.length % 3 == 0, 'three floats a vertex'),
       assert(indices.length % 3 == 0, 'three corners a triangle');

  /// Each vertex's x, y and z, in metres, relative to the level's origin.
  final Float32List positions;

  /// Each triangle's three corners, by vertex.
  final Uint32List indices;

  /// The surface a floor face is, by number (`NavArea`); ground unless said.
  final int area;

  /// How many triangles there are.
  int get triangleCount => indices.length ~/ 3;

  /// Whether there is no triangle at all.
  bool get isEmpty => indices.isEmpty;
}
