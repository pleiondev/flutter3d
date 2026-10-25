import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:vector_math/vector_math.dart';

import 'sections.dart';
import 'view_scale.dart';

/// What a snapped point landed on.
///
/// **In order of preference.** A corner within reach beats the middle of an
/// edge, which beats the edge, which beats the face: a person measuring
/// between two corners wants the corners exactly, and lands a pixel off them
/// every time. An open set: a later version adds kinds, so a `switch` over
/// it in an application is written with a default.
final class SnapKind {
  const SnapKind._(this.name);

  /// A vertex of the mesh.
  static const SnapKind vertex = SnapKind._('vertex');

  /// The midpoint of an edge.
  static const SnapKind edgeMidpoint = SnapKind._('edgeMidpoint');

  /// The nearest point on an edge.
  static const SnapKind edge = SnapKind._('edge');

  /// The surface where the ray met it.
  static const SnapKind face = SnapKind._('face');

  /// A point of the grid [Snapper.gridStep] lays over the scene.
  static const SnapKind grid = SnapKind._('grid');

  /// Every kind this version knows, in declaration order; a later version
  /// appends.
  static const List<SnapKind> values = <SnapKind>[
    vertex,
    edgeMidpoint,
    edge,
    face,
    grid,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static SnapKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The kind's name, as it is declared.
  final String name;

  @override
  String toString() => 'SnapKind.$name';
}

/// A point a pointer meant, after snapping.
final class SnapResult {
  /// [point] reached by snapping to [kind] on [node].
  SnapResult({
    required Vector3 point,
    required this.kind,
    this.node,
    Vector3? normal,
    Vector3? edgeFrom,
    Vector3? edgeTo,
  }) : point = Vector3.copy(point),
       normal = normal == null ? null : Vector3.copy(normal),
       edgeFrom = edgeFrom == null ? null : Vector3.copy(edgeFrom),
       edgeTo = edgeTo == null ? null : Vector3.copy(edgeTo);

  /// Where, in scene space.
  final Vector3 point;

  /// What it landed on.
  final SnapKind kind;

  /// The mesh it is on, when it came from the scene.
  final MeshNode? node;

  /// The surface normal there, when there is a surface.
  final Vector3? normal;

  /// The edge's two ends, for [SnapKind.edge] and [SnapKind.edgeMidpoint]:
  /// what an overlay highlights so a person sees which edge they are on.
  final Vector3? edgeFrom;

  /// The other end of [edgeFrom]'s edge.
  final Vector3? edgeTo;

  @override
  String toString() => 'SnapResult(${kind.name} at $point)';
}

/// Turns where a pointer is into the point a person meant: a corner, the
/// middle of an edge, the edge, or the surface.
///
/// **Over the raycaster, and over the mesh picker.** A model being viewed is
/// a scene of `MeshNode`s, and [pick] casts a [Raycaster] into it, then
/// looks at the triangle it hit: its corners and its edges are the only
/// features within reach of the hit, so snapping costs one triangle, not a
/// scan. A mesh being edited is an `EditMesh`, whose vertices and edges are
/// the real ones rather than a triangulation's, and [pickEditMesh] asks its
/// `MeshPicker`.
///
/// **The radius is in pixels.** [radiusPixels] is turned into scene units at
/// the depth of the hit through the [ViewScale], so the reach of a snap is
/// the same on screen whether the camera is on a screw or on the whole car.
///
/// **Cuts are honoured.** A point on a part cut away by [sections] is not a
/// point anybody can see, so [pick] looks past it to the first surface that
/// survives — what a measurement across a section means.
final class Snapper {
  /// A snapper reaching [radiusPixels] for the [kinds] it may snap to.
  Snapper({
    this.radiusPixels = 10.0,
    Set<SnapKind> kinds = const <SnapKind>{
      SnapKind.vertex,
      SnapKind.edgeMidpoint,
      SnapKind.edge,
      SnapKind.face,
    },
    ViewSections? sections,
    this.gridStep,
  }) : kinds = Set<SnapKind>.unmodifiable(kinds),
       sections = sections ?? ViewSections.none;

  /// How far from a feature a pointer may be and still land on it, in
  /// logical pixels.
  double radiusPixels;

  /// What this snapper may land on. [SnapKind.face] off means only features
  /// count, and a pointer over the middle of a face snaps to nothing.
  final Set<SnapKind> kinds;

  /// The cuts in force: a hit on what they cut away is passed through.
  ViewSections sections;

  /// When set and [kinds] holds [SnapKind.grid], a point on a face rounds to
  /// this many scene units on each axis.
  double? gridStep;

  /// How many cut-away surfaces [pick] looks past before giving up.
  static const int maxPassThrough = 16;

  /// Casts [caster]'s ray into [scene] and snaps what it hits; null when it
  /// hits nothing that survives the cuts, or nothing within reach of a kind
  /// this snapper lands on.
  SnapResult? pick(
    Scene scene,
    Raycaster caster,
    ViewScale view, {
    int layerMask = RenderLayers.all,
  }) {
    final origin = Vector3.copy(caster.ray.origin);
    final maxDistance = caster.maxDistance;
    try {
      var travelled = 0.0;
      for (var pass = 0; pass <= maxPassThrough; pass++) {
        final hit = caster.intersectScene(scene, layerMask: layerMask);
        if (hit == null) return null;
        if (sections.keeps(hit.point)) {
          return snapHit(hit, view.sceneSize(radiusPixels, hit.point));
        }
        // Past this surface by a hair and cast again: the part is cut here.
        final step = hit.distance + _kPassEpsilon;
        travelled += step;
        caster.ray.origin.add(caster.ray.direction * step);
        caster.maxDistance = maxDistance - travelled;
      }
      return null;
    } finally {
      caster.ray.origin.setFrom(origin);
      caster.maxDistance = maxDistance;
    }
  }

  /// Snaps [hit] to a feature of its triangle within [radius] scene units.
  ///
  /// A hit with no triangle behind it (an approximate hit on a bounding box,
  /// or a mesh with no CPU geometry) and a skinned mesh, whose triangles the
  /// raycaster poses but whose stored corners are the bind pose, snap to the
  /// surface only.
  SnapResult? snapHit(HitResult hit, double radius) {
    final node = hit.node;
    final source = node?.mesh.source;
    if (node != null &&
        source != null &&
        !hit.approximate &&
        hit.triangleIndex >= 0 &&
        node.skeleton == null) {
      final matrix = node.sceneMatrix;
      final base = hit.triangleIndex * 3;
      final corners = <Vector3>[
        for (var k = 0; k < 3; k++)
          matrix.transformed3(source.positionAt(source.indices[base + k])),
      ];
      final features = _FeatureEdges.of(source).ofTriangle(hit.triangleIndex);
      final feature = _onTriangle(
        hit.point,
        corners,
        features,
        radius,
        node,
        hit.normal,
      );
      if (feature != null) return feature;
    }
    return _onFace(hit.point, node, hit.normal);
  }

  /// Snaps where [ray] points on an edited mesh, in the mesh's own space,
  /// reaching [radius] of its units.
  ///
  /// Vertices first, then edges, then the face the ray hits: the order of
  /// [SnapKind]. [toScene] carries the answer into scene space when the mesh
  /// is drawn under a transform.
  SnapResult? pickEditMesh(
    MeshPicker picker,
    LocalRay ray, {
    required double radius,
    Matrix4? toScene,
  }) {
    Vector3 out(Vector3 v) => toScene == null ? v : toScene.transformed3(v);
    final mesh = picker.mesh;
    if (kinds.contains(SnapKind.vertex)) {
      final vertex = picker.vertexNear(ray, radius: radius, visibleOnly: true);
      if (vertex != EditMesh.none) {
        return SnapResult(
          point: out(mesh.positionOf(vertex)),
          kind: SnapKind.vertex,
        );
      }
    }
    if (kinds.contains(SnapKind.edge) ||
        kinds.contains(SnapKind.edgeMidpoint)) {
      final half = picker.edgeNear(ray, radius: radius, visibleOnly: true);
      if (half != EditMesh.none) {
        final from = mesh.positionOf(mesh.originOf(half));
        final to = mesh.positionOf(mesh.originOf(mesh.nextOf(half)));
        final mid = (from + to)..scale(0.5);
        final onLine = _closestOnSegmentToRay(ray, from, to);
        final kind =
            kinds.contains(SnapKind.edgeMidpoint) &&
                (onLine.distanceTo(mid) <= radius ||
                    !kinds.contains(SnapKind.edge))
            ? SnapKind.edgeMidpoint
            : SnapKind.edge;
        return SnapResult(
          point: out(kind == SnapKind.edgeMidpoint ? mid : onLine),
          kind: kind,
          edgeFrom: out(from),
          edgeTo: out(to),
        );
      }
    }
    final hit = picker.bvh.rayCast(ray);
    if (hit == null) return null;
    return _onFace(out(hit.point), null, null);
  }

  /// [point] rounded to the nearest multiple of [step] on each axis.
  static Vector3 toGrid(Vector3 point, double step) => Vector3(
    (point.x / step).roundToDouble() * step,
    (point.y / step).roundToDouble() * step,
    (point.z / step).roundToDouble() * step,
  );

  SnapResult? _onTriangle(
    Vector3 at,
    List<Vector3> corners,
    List<bool> features,
    double radius,
    MeshNode node,
    Vector3 normal,
  ) {
    if (kinds.contains(SnapKind.vertex)) {
      Vector3? best;
      var nearest = radius;
      for (final corner in corners) {
        final d = corner.distanceTo(at);
        if (d <= nearest) {
          nearest = d;
          best = corner;
        }
      }
      if (best != null) {
        return SnapResult(
          point: best,
          kind: SnapKind.vertex,
          node: node,
          normal: normal,
        );
      }
    }
    // A middle in reach wins over the edge it is on, then the nearest edge.
    for (final kind in const <SnapKind>[SnapKind.edgeMidpoint, SnapKind.edge]) {
      if (!kinds.contains(kind)) continue;
      SnapResult? best;
      var nearest = radius;
      for (var k = 0; k < 3; k++) {
        if (!features[k]) continue;
        final from = corners[k];
        final to = corners[(k + 1) % 3];
        final candidate = kind == SnapKind.edgeMidpoint
            ? ((from + to)..scale(0.5))
            : _closestOnSegment(at, from, to);
        final d = candidate.distanceTo(at);
        if (d > nearest) continue;
        nearest = d;
        best = SnapResult(
          point: candidate,
          kind: kind,
          node: node,
          normal: normal,
          edgeFrom: from,
          edgeTo: to,
        );
      }
      if (best != null) return best;
    }
    return null;
  }

  SnapResult? _onFace(Vector3 at, MeshNode? node, Vector3? normal) {
    final step = gridStep;
    if (step != null && step > 0 && kinds.contains(SnapKind.grid)) {
      return SnapResult(
        point: toGrid(at, step),
        kind: SnapKind.grid,
        node: node,
        normal: normal,
      );
    }
    if (!kinds.contains(SnapKind.face)) return null;
    return SnapResult(
      point: at,
      kind: SnapKind.face,
      node: node,
      normal: normal,
    );
  }
}

/// Which edges of a mesh's triangles are edges a person can see.
///
/// **A triangulated quad has a diagonal nobody drew.** Snapping to every
/// edge of the hit triangle would land on it, and a measurement from "the
/// edge of the panel" would start in the middle of a flat face. So an edge
/// counts only where the surface turns across it — the triangles on its two
/// sides face different ways — or where it is a border with nothing on the
/// other side. Corners split per face (a cube's twenty-four vertices) are
/// welded by position first, or every edge of a cube would read as a border.
///
/// Built once per `MeshData`, on the first snap that reaches it, and kept as
/// long as the mesh is: one pass over the index list.
final class _FeatureEdges {
  _FeatureEdges._(this._feature);

  static final Expando<_FeatureEdges> _cache = Expando<_FeatureEdges>();

  static _FeatureEdges of(MeshData mesh) =>
      _cache[mesh] ??= _FeatureEdges._build(mesh);

  /// Three flags per triangle, one per edge `k`→`k+1`.
  final List<bool> _feature;

  List<bool> ofTriangle(int triangle) =>
      _feature.sublist(triangle * 3, triangle * 3 + 3);

  static _FeatureEdges _build(MeshData mesh) {
    final weld = <(int, int, int), int>{};
    final at = Vector3.zero();
    final welded = List<int>.generate(mesh.vertexCount, (i) {
      mesh.positionAt(i, at);
      final key = (
        (at.x / _kWeld).round(),
        (at.y / _kWeld).round(),
        (at.z / _kWeld).round(),
      );
      return weld.putIfAbsent(key, () => weld.length);
    });
    final indices = mesh.indices;
    final triangles = indices.length ~/ 3;
    final normals = List<Vector3>.generate(triangles, (t) {
      final a = mesh.positionAt(indices[t * 3]);
      final b = mesh.positionAt(indices[t * 3 + 1]);
      final c = mesh.positionAt(indices[t * 3 + 2]);
      final n = (b - a).cross(c - a);
      return n.length2 > 0 ? n.normalized() : n;
    });
    // Each undirected welded edge, with the triangles on it.
    final sides = <(int, int), List<int>>{};
    for (var t = 0; t < triangles; t++) {
      for (var k = 0; k < 3; k++) {
        final p = welded[indices[t * 3 + k]];
        final q = welded[indices[t * 3 + (k + 1) % 3]];
        sides.putIfAbsent(p < q ? (p, q) : (q, p), () => <int>[]).add(t);
      }
    }
    final feature = List<bool>.filled(triangles * 3, true);
    for (var t = 0; t < triangles; t++) {
      for (var k = 0; k < 3; k++) {
        final p = welded[indices[t * 3 + k]];
        final q = welded[indices[t * 3 + (k + 1) % 3]];
        final on = sides[p < q ? (p, q) : (q, p)]!;
        if (on.length != 2) continue;
        final other = on[0] == t ? on[1] : on[0];
        feature[t * 3 + k] = normals[t].dot(normals[other]) < _kFlat;
      }
    }
    return _FeatureEdges._(feature);
  }
}

/// Corners closer than this are one corner, in the mesh's own units.
const double _kWeld = 1e-5;

/// The cosine above which two faces count as one flat surface: a turn of
/// under about two degrees is a tessellated curve, not an edge.
const double _kFlat = 0.9994;

/// How far past a cut-away surface the next cast starts, in scene units:
/// enough to leave the triangle, too little to skip a thin wall behind it.
const double _kPassEpsilon = 1e-4;

Vector3 _closestOnSegment(Vector3 p, Vector3 a, Vector3 b) {
  final ab = b - a;
  final length2 = ab.length2;
  if (length2 < 1e-24) return Vector3.copy(a);
  final t = ((p - a).dot(ab) / length2).clamp(0.0, 1.0);
  return a + ab * t;
}

/// The point of segment [a]–[b] nearest the line [ray] runs along.
Vector3 _closestOnSegmentToRay(LocalRay ray, Vector3 a, Vector3 b) {
  final u = b - a;
  final v = ray.direction;
  final w = a - ray.origin;
  final uu = u.dot(u);
  final uv = u.dot(v);
  final vv = v.dot(v);
  final uw = u.dot(w);
  final vw = v.dot(w);
  final denominator = uu * vv - uv * uv;
  final t = denominator.abs() < 1e-18
      ? 0.0
      : ((uv * vw - vv * uw) / denominator).clamp(0.0, 1.0);
  return a + u * math.max(0.0, t);
}
