/// Reflecting a mesh across a plane through the origin, and welding the seam.
///
/// **A plain function, the same split `mergeByDistance` already made** between
/// the geometry (here) and the modifier-stack wrapper (`MirrorModifier`, in
/// `modifier.dart`) that just calls it with its own stored parameters. Testing
/// the geometry does not need a `Modifier` or a `ModifierContext` in the way.
library;

import 'package:vector_math/vector_math.dart';

import 'attributes.dart';
import 'edit_mesh.dart';
import 'merge.dart';

/// [base], unioned with itself reflected across the plane through the origin
/// with unit normal [normal], welded within [mergeDistance] of the seam when
/// given.
///
/// **Through the origin only.** An object's own local space already puts a
/// symmetry plane there for the ordinary case — mirroring across the middle
/// of the thing being modelled — and an arbitrary offset plane is a second
/// number nothing asks for yet; [normal] alone is enough to say which way.
///
/// **Every face is kept twice: once as it was, once reflected with its
/// winding reversed** (reflection inverts handedness, so a face that drew
/// outward before would draw inward after if wound the same way). A `base`
/// that already touches the plane — the ordinary case, since that is what
/// makes the result one closed shape rather than two — has its own
/// on-the-plane geometry doubled by this and needs [mergeDistance] to both
/// weld the coincident seam vertices and drop the coincident, oppositely
/// wound face each side leaves sitting exactly on the other (the same "wall
/// seen from both sides" case [mergeByDistance] already detects).
///
/// **[bisect] first cuts `base` along the plane and keeps the side [normal]
/// faces**, so a base that crosses the plane mirrors into one symmetric
/// shape instead of two overlapping ones. Each face is clipped against the
/// plane: a corner on the kept side or on the plane stays, one behind it
/// goes, and an edge that crosses gains a corner where it crosses, shared by
/// the two faces on that edge. A face wholly behind the plane goes; one
/// lying in it stays, and is doubled and welded like any seam.
EditMesh mirror(
  EditMesh base, {
  required Vector3 normal,
  double? mergeDistance,
  bool bisect = false,
}) {
  final axis = normal.normalized();
  final half = bisect ? _keptSide(base, axis) : base;
  final builder = EditMeshBuilder();
  final liveVertices = <int>[
    for (var v = 0; v < half.vertexSlotCount; v++)
      if (half.isVertexAlive(v)) v,
  ];
  final baseFaces = half.faces();
  final baseSlots = <int>[
    for (var f = 0; f < half.faceSlotCount; f++)
      if (half.isFaceAlive(f)) half.materialSlotOf(f),
  ];
  final hasSlots = half.hasLayer(MeshDomain.face, MeshAttribute.materialSlot);

  final kept = <int, int>{
    for (final int old in liveVertices)
      old: builder.addVertex(half.positionOf(old)),
  };
  final mirrored = <int, int>{
    for (final int old in liveVertices)
      old: builder.addVertex(_reflected(half.positionOf(old), axis)),
  };

  final newFaces = <int>[];
  for (final List<int> loop in baseFaces) {
    newFaces.add(builder.addFace(<int>[for (final int v in loop) kept[v]!]));
  }
  for (final List<int> loop in baseFaces) {
    newFaces.add(
      builder.addFace(<int>[for (final int v in loop.reversed) mirrored[v]!]),
    );
  }

  var result = builder.build();
  if (hasSlots) {
    result.beginStep();
    for (var i = 0; i < baseFaces.length; i++) {
      result.setMaterialSlot(newFaces[i], baseSlots[i]);
      result.setMaterialSlot(newFaces[baseFaces.length + i], baseSlots[i]);
    }
    result.endStep();
  }
  if (mergeDistance != null) {
    final MergedMesh(mesh: merged) = mergeByDistance(
      result,
      distance: mergeDistance,
    );
    result = merged;
  }
  return result;
}

/// How near the plane, in metres, a corner counts as lying on it: on the
/// plane it is kept and is not crossed into.
const double _onPlane = 1e-9;

/// [base] clipped to the side of the plane through the origin that [axis]
/// faces, its faces' material slots kept.
EditMesh _keptSide(EditMesh base, Vector3 axis) {
  final builder = EditMeshBuilder();
  double side(int v) => base.positionOf(v).dot(axis);
  final kept = <int, int>{};
  int keep(int v) =>
      kept.putIfAbsent(v, () => builder.addVertex(base.positionOf(v)));
  // One new corner per crossed edge, whichever face asks first, so the two
  // faces on the edge meet at it.
  final crossings = <(int, int), int>{};
  int cross(int a, int b) {
    final key = a < b ? (a, b) : (b, a);
    return crossings.putIfAbsent(key, () {
      final pa = base.positionOf(key.$1);
      final pb = base.positionOf(key.$2);
      final da = side(key.$1);
      final t = da / (da - side(key.$2));
      return builder.addVertex(pa + (pb - pa).scaled(t));
    });
  }

  final hasSlots = base.hasLayer(MeshDomain.face, MeshAttribute.materialSlot);
  final made = <(int, int)>[];
  for (var f = 0; f < base.faceSlotCount; f++) {
    if (!base.isFaceAlive(f)) continue;
    final loop = base.verticesOf(f);
    final clipped = <int>[];
    for (var i = 0; i < loop.length; i++) {
      final a = loop[i];
      final b = loop[(i + 1) % loop.length];
      final sa = side(a);
      final sb = side(b);
      if (sa >= -_onPlane) clipped.add(keep(a));
      if ((sa > _onPlane && sb < -_onPlane) ||
          (sa < -_onPlane && sb > _onPlane)) {
        clipped.add(cross(a, b));
      }
    }
    if (clipped.length < 3) continue;
    made.add((builder.addFace(clipped), base.materialSlotOf(f)));
  }
  final result = builder.build();
  if (hasSlots) {
    result.beginStep();
    for (final (face, slot) in made) {
      result.setMaterialSlot(face, slot);
    }
    result.endStep();
  }
  return result;
}

/// [p] reflected across the plane through the origin with unit normal
/// [axis]: `p - 2 * (p · axis) * axis`.
Vector3 _reflected(Vector3 p, Vector3 axis) => p - axis.scaled(2 * p.dot(axis));
