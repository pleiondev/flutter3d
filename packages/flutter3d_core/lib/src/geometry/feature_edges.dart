// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The edges of a triangle mesh worth drawing as lines: creases, where the
/// two faces meeting at an edge turn by more than an angle, and the
/// boundaries of an open surface — what a CAD viewer draws round a part.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'mesh_data.dart';

/// [mesh]'s feature edges as separate segments, six floats each (both ends,
/// in the mesh's space): the layout `LineSetNode` and `ModelLines` take.
///
/// **An edge is a feature** where the faces either side of it turn by more
/// than [creaseAngle] radians, where only one face has it and [boundaries]
/// is true (the rim of an open surface, a hole), and where three or more
/// faces share it. A flat-shaded cube gives its twelve edges at any angle
/// below a right angle; a smooth sphere gives none until the angle is
/// smaller than its facets turn.
///
/// **Welded by position first.** A flat-shaded or UV-seamed mesh writes a
/// corner once per face, so two faces meeting at an edge often share no
/// index; corners nearer than a millionth of the mesh's size are one corner
/// here. A seam that is only a seam in the texture is then no edge at all.
///
/// Degenerate triangles are skipped. Each edge comes out once, in the order
/// its first face lists it, so one mesh gives the same list every time.
Float32List findFeatureEdges(
  MeshData mesh, {

  /// In radians.
  double creaseAngle = math.pi / 4,
  bool boundaries = true,
}) {
  final indices = mesh.indices;
  final vertices = mesh.vertices;
  final stride = mesh.layout.floatsPerVertex;
  if (indices.length < 3 || mesh.vertexCount == 0) return Float32List(0);

  // Corners closer than this are one corner: a millionth of the mesh's
  // diagonal, so the weld means the same for a screw and for a building.
  final box = mesh.computeBounds();
  final diagonal = (box.max - box.min).length;
  final cell = diagonal > 0 ? diagonal * 1e-6 : 1.0;
  final corner = Int32List(mesh.vertexCount);
  final welded = <(int, int, int), int>{};
  for (var v = 0; v < mesh.vertexCount; v++) {
    final o = v * stride;
    final key = (
      (vertices[o] / cell).round(),
      (vertices[o + 1] / cell).round(),
      (vertices[o + 2] / cell).round(),
    );
    corner[v] = welded.putIfAbsent(key, () => v);
  }

  // Each edge's first face normal, the angle's cosine against its second,
  // and how many faces it has; keyed by its two welded corners, lower first.
  final cosine = math.cos(creaseAngle);
  final slots = <int, int>{};
  final ends = <int>[];
  final normals = <double>[];
  final faces = <int>[];
  final turned = <bool>[];
  final span = mesh.vertexCount;
  for (var t = 0; t + 2 < indices.length; t += 3) {
    final a = corner[indices[t]];
    final b = corner[indices[t + 1]];
    final c = corner[indices[t + 2]];
    if (a == b || b == c || a == c) continue;
    final ax = vertices[a * stride],
        ay = vertices[a * stride + 1],
        az = vertices[a * stride + 2];
    final ux = vertices[b * stride] - ax,
        uy = vertices[b * stride + 1] - ay,
        uz = vertices[b * stride + 2] - az;
    final vx = vertices[c * stride] - ax,
        vy = vertices[c * stride + 1] - ay,
        vz = vertices[c * stride + 2] - az;
    var nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (length == 0) continue;
    nx /= length;
    ny /= length;
    nz /= length;
    for (final (p, q) in <(int, int)>[(a, b), (b, c), (c, a)]) {
      final key = p < q ? p * span + q : q * span + p;
      final slot = slots[key];
      if (slot == null) {
        slots[key] = faces.length;
        ends
          ..add(p)
          ..add(q);
        normals
          ..add(nx)
          ..add(ny)
          ..add(nz);
        faces.add(1);
        turned.add(false);
        continue;
      }
      faces[slot]++;
      final dot =
          normals[slot * 3] * nx +
          normals[slot * 3 + 1] * ny +
          normals[slot * 3 + 2] * nz;
      if (dot < cosine) turned[slot] = true;
    }
  }

  final kept = <int>[
    for (var s = 0; s < faces.length; s++)
      if (faces[s] > 2 || turned[s] || (boundaries && faces[s] == 1)) s,
  ];
  final out = Float32List(kept.length * 6);
  for (var k = 0; k < kept.length; k++) {
    for (var end = 0; end < 2; end++) {
      final v = ends[kept[k] * 2 + end];
      out.setRange(k * 6 + end * 3, k * 6 + end * 3 + 3, vertices, v * stride);
    }
  }
  return out;
}
