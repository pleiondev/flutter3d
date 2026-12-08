// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Which surfaces fight in depth, by name — `A5`.
///
/// **Two faces in one plane trade pixels every frame.** A label modelled on
/// the bottle it sits on, a floor laid twice, a decal exported flush with
/// its wall: the depth test cannot order two surfaces at the same depth, so
/// which one shows changes from pixel to pixel and from frame to frame as
/// the camera moves. On screen it is a shimmer; in a bug report it is "the
/// label flickers". What is missing is which two surfaces, and that is a
/// question about geometry, answerable without a GPU.
///
/// [CoplanarOverlapFinder] answers it for any set of triangle soups: two
/// surfaces whose triangles lie in one plane — facing the same way, or
/// either way when one of them is drawn double-sided — and overlap with an
/// area, not just along an edge. [DepthConflictProbe] asks it of a scene
/// seen through a camera, with the gap a depth buffer can still tell apart
/// at each distance; `flutter3d convert` asks it of every model it reads
/// and warns.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../scene/camera_node.dart';
import '../scene/instanced_mesh_node.dart';
import '../scene/scene.dart';

/// One surface the finder looks at: triangles in one space, with a label.
final class CoplanarSurface {
  /// [indices] into [positions] (x, y, z each, in the space every surface
  /// handed to one search shares), three a triangle.
  CoplanarSurface({
    required this.label,
    required this.positions,
    required this.indices,
    this.doubleSided = false,
    this.depthLayer = 0,
    this.owner,
  });

  /// What a report calls it.
  final String label;

  /// Three floats a vertex.
  final Float32List positions;

  /// Three a triangle.
  final List<int> indices;

  /// Whether its back faces are drawn too, which makes a face turned the
  /// other way in the same plane a conflict as well.
  final bool doubleSided;

  /// The surface's depth layer — `RenderMaterial.depthLayer`. Two surfaces
  /// on different layers are already ordered and are not reported.
  final int depthLayer;

  /// Whatever the caller wants back with a conflict: the scene node, a
  /// surface index.
  final Object? owner;
}

/// Two surfaces that lie in one plane over some area.
final class CoplanarOverlap {
  /// The surfaces [a] and [b], overlapping over [area] in [pairs] pairs of
  /// triangles at most [gap] apart, one of them near [at].
  const CoplanarOverlap({
    required this.a,
    required this.b,
    required this.pairs,
    required this.area,
    required this.gap,
    required this.at,
  });

  /// The surface handed in first.
  final CoplanarSurface a;

  /// The surface handed in after it.
  final CoplanarSurface b;

  /// How many pairs of triangles overlap.
  final int pairs;

  /// The area they share, in the square of the positions' unit, summed over
  /// the pairs.
  final double area;

  /// The largest distance between the planes of an overlapping pair: nought
  /// for an exact copy, a little more for a face lifted by less than the
  /// depth buffer can see. In the positions' unit.
  final double gap;

  /// A point inside one of the overlaps, where to look.
  final Vector3 at;

  /// What a tool shows.
  Map<String, Object?> toJson() => <String, Object?>{
    'a': a.label,
    'b': b.label,
    'pairs': pairs,
    'area': area,
    'gap': gap,
    'at': <double>[at.x, at.y, at.z],
  };

  @override
  String toString() =>
      '"${a.label}" and "${b.label}" share a plane over '
      '${area.toStringAsPrecision(3)} ($pairs triangle pairs, '
      '${gap.toStringAsPrecision(2)} apart) near '
      '(${at.x.toStringAsFixed(3)}, ${at.y.toStringAsFixed(3)}, '
      '${at.z.toStringAsFixed(3)})';
}

/// Finds the pairs of surfaces that lie in one plane over an area.
final class CoplanarOverlapFinder {
  /// A finder that takes two faces as one plane when their normals are
  /// within [angle] radians and their planes within [distance], and
  /// ignores overlaps smaller than [minArea] a pair.
  const CoplanarOverlapFinder({
    this.angle = 0.01,
    this.distance = 1e-5,
    this.minArea = 1e-10,
  });

  /// How far apart two normals may point, in radians, for one plane.
  final double angle;

  /// How far apart two planes may be for one plane, where [find] is given
  /// no tolerance of its own, in the positions' unit.
  final double distance;

  /// The smallest area a pair of triangles must share to count: two
  /// triangles that only touch along an edge share none.
  final double minArea;

  /// Every pair of [surfaces] that lie in one plane over an area, the
  /// largest area first. [tolerance], when given, is how far apart two
  /// planes may be near a point, in place of [distance] — the gap a depth
  /// buffer can tell apart at that point's distance from the camera.
  List<CoplanarOverlap> find(
    List<CoplanarSurface> surfaces, {
    double Function(Vector3 point)? tolerance,
  }) {
    final tris = <_Tri>[
      for (final (index, surface) in surfaces.indexed)
        ..._trianglesOf(surface, index),
    ];
    if (tris.length < 2) return const <CoplanarOverlap>[];
    final cosine = math.cos(angle);
    final groups = <int, _Group>{};
    final seen = <int>{};

    void test(int i, int j) {
      final s = tris[i];
      final t = tris[j];
      if (s.surface == t.surface) return;
      final key = i < j ? i * tris.length + j : j * tris.length + i;
      if (!seen.add(key)) return;
      final sa = surfaces[s.surface];
      final sb = surfaces[t.surface];
      if (sa.depthLayer != sb.depthLayer) return;
      final facing = s.normal.dot(t.normal);
      if (facing < cosine &&
          !(facing < -cosine && (sa.doubleSided || sb.doubleSided))) {
        return;
      }
      final allowed = tolerance?.call(s.centre) ?? distance;
      final gap = math.max(s.farthestOf(t), t.farthestOf(s));
      if (gap > allowed) return;
      final shared = s.sharedArea(t);
      if (shared <= minArea) return;
      final (first, second) = s.surface < t.surface ? (s, t) : (t, s);
      final group = groups.putIfAbsent(
        first.surface * surfaces.length + second.surface,
        () => _Group(first.surface, second.surface, first.centre),
      );
      group
        ..pairs += 1
        ..area += shared
        ..gap = math.max(group.gap, gap);
    }

    _broadPhase(tris, test);
    final found = <CoplanarOverlap>[
      for (final group in groups.values)
        CoplanarOverlap(
          a: surfaces[group.a],
          b: surfaces[group.b],
          pairs: group.pairs,
          area: group.area,
          gap: group.gap,
          at: group.at,
        ),
    ]..sort((x, y) => y.area.compareTo(x.area));
    return List<CoplanarOverlap>.unmodifiable(found);
  }
}

/// How finely a depth buffer tells two depths apart — what
/// [DepthConflictProbe] holds a gap to.
final class DepthPrecision {
  const DepthPrecision._(this.name, this._step);

  /// The name it is written down as.
  final String name;

  final double Function(double distance, double near) _step;

  /// A 32-bit float depth run the other way round, near at one — the
  /// engine's default where the device has it (`RenderSettings
  /// .reversedDepth`): a step a few parts in ten million of the distance.
  static const DepthPrecision reversedFloat = DepthPrecision._(
    'reversedFloat',
    _reversedFloatStep,
  );

  /// A 24-bit depth the ordinary way round — WebGL2 without clip control:
  /// a step that grows with the square of the distance over the near
  /// plane.
  static const DepthPrecision standard24 = DepthPrecision._(
    'standard24',
    _standard24Step,
  );

  /// Every value this version names, in declaration order; a later
  /// version appends.
  static const List<DepthPrecision> values = <DepthPrecision>[
    reversedFloat,
    standard24,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static DepthPrecision? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The smallest gap in depth this buffer tells apart at [distance] from
  /// the eye, with the near plane at [near].
  double stepAt(double distance, double near) => _step(distance, near);

  @override
  String toString() => 'DepthPrecision.$name';
}

double _reversedFloatStep(double distance, double near) =>
    distance * 1.1920929e-7;

double _standard24Step(double distance, double near) =>
    distance * distance / math.max(near, 1e-6) * 5.9604645e-8;

/// Names the pairs of nodes in a scene that fight in depth, seen from a
/// camera — `A5`.
///
/// Every visible mesh node whose geometry is held on the CPU is taken in
/// scene space; two of them whose faces lie in one plane — closer than
/// [steps] of the depth buffer's own steps at their distance from [camera]
/// — and overlap are reported, the node of each as its surface's
/// [CoplanarSurface.owner]. Nodes whose materials sit on different
/// `RenderMaterial.depthLayer`s are already ordered and are left out: a
/// depth layer is the engine's answer to the conflict this names.
///
/// Instanced nodes are left out: their copies are placed on the GPU.
final class DepthConflictProbe {
  /// A probe holding gaps to [steps] steps of [precision].
  const DepthConflictProbe({
    this.precision = DepthPrecision.reversedFloat,
    this.steps = 4.0,
    this.finder = const CoplanarOverlapFinder(),
  });

  /// The depth buffer the frame is drawn into.
  final DepthPrecision precision;

  /// How many of its steps two planes may be apart and still fight: a few,
  /// since the rasteriser rounds each surface's depth on its own.
  final double steps;

  /// What compares the triangles.
  final CoplanarOverlapFinder finder;

  /// The pairs of [scene]'s nodes that fight in depth seen from [camera],
  /// the largest shared area first.
  List<CoplanarOverlap> find(Scene scene, CameraNode camera) {
    final eye = camera.sceneMatrix.getTranslation();
    final near = camera.projection.near;
    final surfaces = <CoplanarSurface>[];
    for (final node in scene.meshes) {
      if (node is InstancedMeshNode || !node.isVisibleInHierarchy) continue;
      final source = node.mesh.source;
      if (source == null) continue;
      final stride = source.layout.floatsPerVertex;
      final matrix = node.sceneMatrix;
      final count = source.vertexCount;
      final positions = Float32List(count * 3);
      final p = Vector3.zero();
      for (var v = 0; v < count; v++) {
        p.setValues(
          source.vertices[v * stride],
          source.vertices[v * stride + 1],
          source.vertices[v * stride + 2],
        );
        matrix.transform3(p);
        positions
          ..[v * 3] = p.x
          ..[v * 3 + 1] = p.y
          ..[v * 3 + 2] = p.z;
      }
      surfaces.add(
        CoplanarSurface(
          label: node.name ?? 'unnamed ${node.runtimeType}',
          positions: positions,
          indices: source.indices,
          doubleSided: node.material.doubleSided,
          depthLayer: node.material.depthLayer,
          owner: node,
        ),
      );
    }
    return finder.find(
      surfaces,
      tolerance: (Vector3 point) =>
          steps * precision.stepAt(point.distanceTo(eye), near),
    );
  }
}

final class _Group {
  _Group(this.a, this.b, this.at);

  final int a;
  final int b;
  final Vector3 at;
  int pairs = 0;

  /// Summed, in the square of the positions' unit.
  double area = 0.0;

  /// The largest, in the positions' unit.
  double gap = 0.0;
}

/// One triangle, ready to be compared.
final class _Tri {
  _Tri(this.surface, this.v0, this.v1, this.v2, this.normal)
    : centre = (v0 + v1 + v2)..scale(1.0 / 3.0),
      offset = normal.dot(v0),
      min = _corner(v0, v1, v2, math.min),
      max = _corner(v0, v1, v2, math.max);

  final int surface;
  final Vector3 v0;
  final Vector3 v1;
  final Vector3 v2;
  final Vector3 normal;
  final Vector3 centre;

  /// The plane's distance from the origin, in the positions' unit.
  final double offset;
  final Vector3 min;
  final Vector3 max;

  /// The largest distance of [other]'s corners from this plane.
  double farthestOf(_Tri other) => math.max(
    (normal.dot(other.v0) - offset).abs(),
    math.max(
      (normal.dot(other.v1) - offset).abs(),
      (normal.dot(other.v2) - offset).abs(),
    ),
  );

  /// The area this triangle and [other] share, both laid flat in this
  /// triangle's plane: [other] clipped by this one's three edges.
  double sharedArea(_Tri other) {
    final u = (v1 - v0)..normalize();
    final w = normal.cross(u);
    List<double> flat(Vector3 p) {
      final d = p - v0;
      return <double>[d.dot(u), d.dot(w)];
    }

    // This triangle turns counter-clockwise about its own normal in the
    // (u, w) plane by construction, so "inside" is left of each edge.
    final clip = <List<double>>[flat(v0), flat(v1), flat(v2)];
    var polygon = <List<double>>[
      flat(other.v0),
      flat(other.v1),
      flat(other.v2),
    ];
    for (var e = 0; e < 3 && polygon.isNotEmpty; e++) {
      final a = clip[e];
      final b = clip[(e + 1) % 3];
      double side(List<double> p) =>
          (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]);
      final next = <List<double>>[];
      for (var i = 0; i < polygon.length; i++) {
        final p = polygon[i];
        final q = polygon[(i + 1) % polygon.length];
        final sp = side(p);
        final sq = side(q);
        if (sp >= 0) next.add(p);
        if ((sp >= 0) != (sq >= 0)) {
          final t = sp / (sp - sq);
          next.add(<double>[
            p[0] + (q[0] - p[0]) * t,
            p[1] + (q[1] - p[1]) * t,
          ]);
        }
      }
      polygon = next;
    }
    var twice = 0.0;
    for (var i = 0; i < polygon.length; i++) {
      final p = polygon[i];
      final q = polygon[(i + 1) % polygon.length];
      twice += p[0] * q[1] - q[0] * p[1];
    }
    return twice.abs() / 2.0;
  }
}

/// The corner of the box round [a], [b] and [c] that [pick] chooses.
Vector3 _corner(
  Vector3 a,
  Vector3 b,
  Vector3 c,
  double Function(double, double) pick,
) => Vector3(
  pick(pick(a.x, b.x), c.x),
  pick(pick(a.y, b.y), c.y),
  pick(pick(a.z, b.z), c.z),
);

/// [surface]'s triangles, the degenerate ones left out.
Iterable<_Tri> _trianglesOf(CoplanarSurface surface, int index) sync* {
  final p = surface.positions;
  final ix = surface.indices;
  Vector3 at(int i) => Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]);
  final vertices = p.length ~/ 3;
  for (var t = 0; t + 2 < ix.length; t += 3) {
    final (i0, i1, i2) = (ix[t], ix[t + 1], ix[t + 2]);
    if (i0 >= vertices || i1 >= vertices || i2 >= vertices) continue;
    final v0 = at(i0);
    final v1 = at(i1);
    final v2 = at(i2);
    final normal = (v1 - v0).cross(v2 - v0);
    final twice = normal.length;
    if (twice < 1e-12) continue;
    yield _Tri(index, v0, v1, v2, normal..scale(1.0 / twice));
  }
}

/// Calls [test] for every two triangles whose boxes share a cell of a grid
/// sized to the triangles, once per pair or more; [test] keeps its own
/// record of the pairs it has seen.
///
/// **A grid, because the answer is local.** Two triangles that share a
/// plane over an area also share a box, and a model of a hundred thousand
/// triangles compared all against all is five billion comparisons.
void _broadPhase(List<_Tri> tris, void Function(int i, int j) test) {
  final lo = Vector3.copy(tris.first.min);
  final hi = Vector3.copy(tris.first.max);
  var sizes = 0.0;
  for (final t in tris) {
    Vector3.min(lo, t.min, lo);
    Vector3.max(hi, t.max, hi);
    final extent = t.max - t.min;
    sizes += math.max(extent.x, math.max(extent.y, extent.z));
  }
  final span = hi - lo;
  final largest = math.max(span.x, math.max(span.y, span.z));
  // Twice the mean triangle, so most triangles touch a cell or eight; never
  // finer than a 256th of the whole, which bounds the cells a long
  // triangle covers.
  final cell = math.max(
    math.max(2.0 * sizes / tris.length, largest / 256.0),
    1e-9,
  );
  int coord(double v, double origin) => ((v - origin) / cell).floor();
  final cells = <int, List<int>>{};
  final big = <int>[];
  for (final (i, t) in tris.indexed) {
    final x0 = coord(t.min.x, lo.x), x1 = coord(t.max.x, lo.x);
    final y0 = coord(t.min.y, lo.y), y1 = coord(t.max.y, lo.y);
    final z0 = coord(t.min.z, lo.z), z1 = coord(t.max.z, lo.z);
    if ((x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 64) {
      big.add(i);
      continue;
    }
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        for (var z = z0; z <= z1; z++) {
          (cells[(x * 1024 + y) * 1024 + z] ??= <int>[]).add(i);
        }
      }
    }
  }
  for (final list in cells.values) {
    for (var a = 0; a < list.length; a++) {
      for (var b = a + 1; b < list.length; b++) {
        test(list[a], list[b]);
      }
    }
  }
  // A triangle too large for the grid is compared with every other whose
  // box it meets.
  for (final i in big) {
    final t = tris[i];
    for (var j = 0; j < tris.length; j++) {
      if (j == i) continue;
      final o = tris[j];
      if (o.max.x < t.min.x || o.min.x > t.max.x) continue;
      if (o.max.y < t.min.y || o.min.y > t.max.y) continue;
      if (o.max.z < t.min.z || o.min.z > t.max.z) continue;
      test(i, j);
    }
  }
}
