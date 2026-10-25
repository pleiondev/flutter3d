/// A point cloud in the scene: [PointCloudNode], its octree, and what a
/// frame draws of it under a point budget.
///
/// **Drawn by a `PointCloudContributor`**, added to the renderer as a
/// splat cloud's is; the node is the cloud's place in the scene, its data
/// and the choice of which points a view gets.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:vector_math/vector_math.dart';

import '../../formats/points/point_cloud.dart';
import 'scene.dart';
import 'scene_node.dart';

/// One cell of a [PointOctree]: a box, and the run of the tree's points
/// inside it — [start] to [start] + [count] of [PointOctree.order] — split
/// among up to eight [children], or kept whole in a leaf.
final class PointOctreeCell {
  PointOctreeCell._(this.bounds, this.start, this.count, this.depth);

  /// The box round the cell's points, in the cloud's space.
  final Aabb3 bounds;

  /// Where its points begin in [PointOctree.order].
  final int start;

  /// How many points it holds, its children's included.
  final int count;

  /// How far down the tree it is; the root is nought.
  final int depth;

  /// Its children, empty for a leaf.
  final List<PointOctreeCell> children = <PointOctreeCell>[];

  /// Whether the cell holds its points itself.
  bool get isLeaf => children.isEmpty;
}

/// An octree over a cloud's points, so a view draws the cells it can see and
/// as many points of each as its size on screen is worth.
///
/// **Every cell's points are one run**, the tree built by sorting the
/// points into their cells in place; within a leaf they are shuffled, with
/// a fixed seed, so any evenly spaced pick from a run — every second point,
/// every tenth — is an even thinning of the cell rather than one corner of
/// it. That is the whole of the level of detail: a far cell is drawn at a
/// stride, a near one whole, with no second copy of any point.
final class PointOctree {
  PointOctree._(this.order, this.root);

  /// Builds the tree over [positions] (three floats a point), splitting any
  /// cell of more than [leafCapacity] points down to [maxDepth].
  factory PointOctree.build(
    Float32List positions, {
    int leafCapacity = 4096,
    int maxDepth = 16,
  }) {
    final count = positions.length ~/ 3;
    final order = Uint32List(count);
    for (var i = 0; i < count; i++) {
      order[i] = i;
    }
    final scratch = Uint32List(count);
    final random = math.Random(0x5EED);

    Aabb3 boundsOf(int start, int n) {
      final min = Vector3.all(double.infinity);
      final max = Vector3.all(double.negativeInfinity);
      for (var k = start; k < start + n; k++) {
        final i = order[k] * 3;
        final x = positions[i], y = positions[i + 1], z = positions[i + 2];
        if (x < min.x) min.x = x;
        if (y < min.y) min.y = y;
        if (z < min.z) min.z = z;
        if (x > max.x) max.x = x;
        if (y > max.y) max.y = y;
        if (z > max.z) max.z = z;
      }
      if (n == 0) {
        min.setZero();
        max.setZero();
      }
      return Aabb3.minMax(min, max);
    }

    PointOctreeCell split(int start, int n, int depth) {
      final bounds = boundsOf(start, n);
      final cell = PointOctreeCell._(bounds, start, n, depth);
      final size = bounds.max - bounds.min;
      if (n <= leafCapacity || depth >= maxDepth || size.length2 == 0.0) {
        // A leaf: shuffled, so a stride through it is an even thinning.
        for (var k = n - 1; k > 0; k--) {
          final j = random.nextInt(k + 1);
          final t = order[start + k];
          order[start + k] = order[start + j];
          order[start + j] = t;
        }
        return cell;
      }
      final centre = bounds.center;
      final counts = List<int>.filled(8, 0);
      int octant(int i) =>
          (positions[i * 3] >= centre.x ? 1 : 0) |
          (positions[i * 3 + 1] >= centre.y ? 2 : 0) |
          (positions[i * 3 + 2] >= centre.z ? 4 : 0);
      for (var k = start; k < start + n; k++) {
        counts[octant(order[k])]++;
      }
      final offsets = List<int>.filled(8, 0);
      for (var o = 1; o < 8; o++) {
        offsets[o] = offsets[o - 1] + counts[o - 1];
      }
      final fill = List<int>.of(offsets);
      for (var k = start; k < start + n; k++) {
        final i = order[k];
        scratch[start + fill[octant(i)]++] = i;
      }
      order.setRange(start, start + n, scratch, start);
      for (var o = 0; o < 8; o++) {
        if (counts[o] == 0) continue;
        cell.children.add(split(start + offsets[o], counts[o], depth + 1));
      }
      return cell;
    }

    final root = split(0, count, 0);
    return PointOctree._(order, root);
  }

  /// The points by cell: index `k` of a cell's run is point `order[k]`.
  final Uint32List order;

  /// The cell round every point.
  final PointOctreeCell root;
}

/// A run of points a view draws: every [stride]th of [count] points of
/// [PointOctree.order] (or of the cloud itself, for a live cloud) from
/// [start].
final class PointRun {
  /// The run from [start] of [count] points, every [stride]th drawn.
  const PointRun({
    required this.start,
    required this.count,
    required this.stride,
  });

  /// The index the run starts at.
  final int start;

  /// How many points the run spans.
  final int count;

  /// Every how many points one is drawn: one draws them all.
  final int stride;

  @override
  bool operator ==(Object other) =>
      other is PointRun &&
      other.start == start &&
      other.count == count &&
      other.stride == stride;

  @override
  int get hashCode => Object.hash(start, count, stride);

  @override
  String toString() =>
      'PointRun(start: $start, count: $count, '
      'stride: $stride)';
}

/// How a [PointCloudNode]'s points are sized on screen.
final class PointSizing {
  const PointSizing._(this.name);

  /// The stable name.
  final String name;

  /// [PointCloudNode.pointSize] pixels across whatever the distance: the
  /// usual for a scan, which reads as a surface at any zoom.
  static const PointSizing pixels = PointSizing._('pixels');

  /// [PointCloudNode.pointSize] metres across: a point that grows as the
  /// camera nears it, for a sparse cloud meant to read as solid.
  static const PointSizing scene = PointSizing._('scene');

  /// Both, in declaration order.
  static const List<PointSizing> values = <PointSizing>[pixels, scene];

  /// The value called [name], or null for a name this version does not
  /// know.
  static PointSizing? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'PointSizing.$name';
}

/// A cloud of coloured points in the scene, read from a file
/// ([PointCloudNode.new] over a [PointCloud]) or written as it arrives
/// ([PointCloudNode.live], for a sensor).
///
/// **Under a budget.** A frame draws at most [budget] points of it: the
/// octree's cells in view, each at as many points as its size on screen is
/// worth, thinned evenly when the total is over. A cloud of a million
/// points therefore costs a phone what [budget] says, wherever the camera
/// is.
///
/// **Positions are float32 in the node's space**, which is placed at the
/// cloud's [PointCloud.origin] when it is added from a file: a survey a
/// country's width from zero keeps its millimetres (CONTRACTS, **World
/// positions are `WorldPosition`**).
///
/// Drawn as squares turned to the eye — two triangles a point, the same on
/// every backend — unlit, in the colours the file gave, with the frame's
/// fog. Section cuts (`RenderSettings.clipping`) take points away on the
/// host, one test a point, unless [clippable] is false.
///
/// A tap names a point as it names a copy of a batch:
/// `Raycaster.intersectPoints` answers the point's index in [positions].
final class PointCloudNode extends SceneNode {
  /// [cloud], placed at its origin, drawn [pointSize] pixels across under a
  /// [budget].
  PointCloudNode(
    PointCloud cloud, {
    this.pointSize = 2.0,
    this.sizing = PointSizing.pixels,
    this.budget = 1000000,
    this.defaultColor = const <int>[255, 255, 255, 255],
    int leafCapacity = 4096,
    super.name,
  }) : capacity = cloud.count,
       _positions = cloud.positions,
       _colors = cloud.colors,
       _count = cloud.count,
       _origin = cloud.origin,
       _octree = PointOctree.build(cloud.positions, leafCapacity: leafCapacity),
       live = false;

  /// An empty cloud with room for [capacity] points, written with [write]
  /// as frames arrive — a lidar's sweep, a depth camera's frame, a
  /// simulation's particles. No octree: a live cloud is drawn whole, thinned
  /// evenly when over the [budget].
  PointCloudNode.live({
    required this.capacity,
    this.pointSize = 2.0,
    this.sizing = PointSizing.pixels,
    this.budget = 1000000,
    this.defaultColor = const <int>[255, 255, 255, 255],
    super.name,
  }) : _positions = Float32List(capacity * 3),
       _colors = Uint8List(capacity * 4),
       _count = 0,
       _origin = null,
       _octree = null,
       live = true {
    if (capacity < 0) throw ArgumentError.value(capacity, 'capacity');
  }

  /// How many points the cloud holds room for.
  final int capacity;

  /// Whether the cloud is written in place ([PointCloudNode.live]).
  final bool live;

  /// Pixels or metres across, as [sizing] says.
  double pointSize;

  /// How [pointSize] is read.
  PointSizing sizing;

  /// The most points one view draws.
  int budget;

  /// The colour of a point the file or [write] gave none, sRGB bytes.
  final List<int> defaultColor;

  /// Whether `RenderSettings.clipping` cuts the cloud.
  bool clippable = true;

  final Float32List _positions;
  final Uint8List? _colors;
  int _count;
  final WorldPosition? _origin;
  final PointOctree? _octree;

  /// Counts every change to the points, so a drawer knows when what it
  /// built from them is stale.
  int get version => _version;
  int _version = 0;

  /// Positions, three floats a point in the node's space; live, read-only by
  /// contract.
  Float32List get positions => _positions;

  /// Colours, four sRGB bytes a point; live, read-only by contract. Null for
  /// a cloud read with none, which draws in [defaultColor].
  Uint8List? get colors => _colors;

  /// How many points are drawn: all of a file's, and of a live cloud as many
  /// as [write] has reached (or [count] was set to).
  int get count => _count;

  /// Draws the first [value] points of a live cloud; the rest are kept.
  set count(int value) {
    if (!live) throw StateError('a cloud read from a file keeps its count');
    if (value < 0 || value > capacity) {
      throw RangeError.range(value, 0, capacity, 'count');
    }
    _count = value;
    _version++;
    _boundsVersion = -1;
  }

  /// The tree over a file's points; null for a live cloud. For a tool that
  /// draws or walks the cells.
  PointOctree? get octree => _octree;

  /// Writes [positions] (three floats a point, the node's space) into a live
  /// cloud from point [offset], with [colors] (four sRGB bytes a point) when
  /// given and [defaultColor] when not, and draws up to the last point
  /// written. One copy, no allocation: a frame of a hundred thousand points
  /// ten times a second is a hundred thousand copies a tenth of a second.
  void write(Float32List positions, {Uint8List? colors, int offset = 0}) {
    if (!live) throw StateError('write is for PointCloudNode.live');
    final n = positions.length ~/ 3;
    if (offset < 0 || offset + n > capacity) {
      throw RangeError(
        '$n points from $offset do not fit a capacity of $capacity',
      );
    }
    if (colors != null && colors.length < n * 4) {
      throw ArgumentError('colors hold ${colors.length} bytes for $n points');
    }
    _positions.setRange(offset * 3, (offset + n) * 3, positions);
    final out = _colors!;
    if (colors != null) {
      out.setRange(offset * 4, (offset + n) * 4, colors);
    } else {
      for (var i = offset; i < offset + n; i++) {
        out
          ..[i * 4] = defaultColor[0]
          ..[i * 4 + 1] = defaultColor[1]
          ..[i * 4 + 2] = defaultColor[2]
          ..[i * 4 + 3] = defaultColor[3];
      }
    }
    if (offset + n > _count) _count = offset + n;
    _version++;
    _boundsVersion = -1;
  }

  @override
  void onAttachedToScene(Scene scene) {
    super.onAttachedToScene(scene);
    final origin = _origin;
    if (origin != null && !_placed) {
      // A file's points are measured from its origin; the node stands there
      // once, the first time it joins a scene, in that scene's space.
      _placed = true;
      setWorldPosition(origin);
    }
  }

  bool _placed = false;

  final Aabb3 _bounds = Aabb3();
  int _boundsVersion = -1;

  /// The box round the points drawn, in the node's own space.
  ///
  /// Live: the object's own cache, read-only by contract.
  @override
  Aabb3? get ownBounds {
    if (_boundsVersion == _version) return _bounds;
    _boundsVersion = _version;
    final tree = _octree;
    if (tree != null) {
      _bounds.copyFrom(tree.root.bounds);
      return _bounds;
    }
    if (_count == 0) {
      _bounds.min.setZero();
      _bounds.max.setZero();
      return _bounds;
    }
    final p = _positions;
    _bounds.min.setValues(p[0], p[1], p[2]);
    _bounds.max.setValues(p[0], p[1], p[2]);
    for (var i = 1; i < _count; i++) {
      final x = p[i * 3], y = p[i * 3 + 1], z = p[i * 3 + 2];
      if (x < _bounds.min.x) _bounds.min.x = x;
      if (y < _bounds.min.y) _bounds.min.y = y;
      if (z < _bounds.min.z) _bounds.min.z = z;
      if (x > _bounds.max.x) _bounds.max.x = x;
      if (y > _bounds.max.y) _bounds.max.y = y;
      if (z > _bounds.max.z) _bounds.max.z = z;
    }
    return _bounds;
  }

  /// The runs of points a view through [viewProjection], [viewportHeight]
  /// pixels tall, draws: the octree's cells inside the view, each at the
  /// points its size on screen is worth — about one a pixel of its box's
  /// projected area — and all of them thinned by one stride when the total
  /// passes [budget].
  ///
  /// Written into [out], which is cleared first; answers how many points the
  /// runs hold.
  int selectRuns(
    Matrix4 viewProjection,
    double viewportHeight,
    List<PointRun> out,
  ) {
    out.clear();
    if (_count == 0 || budget <= 0) return 0;
    final tree = _octree;
    if (tree == null) {
      final stride = math.max(1, (_count / budget).ceil());
      out.add(PointRun(start: 0, count: _count, stride: stride));
      return (_count + stride - 1) ~/ stride;
    }
    final model = viewProjection * sceneMatrix;
    final frustum = Frustum.matrix(model);
    final wanted = <(PointOctreeCell, double)>[];
    var total = 0.0;

    void visit(PointOctreeCell cell) {
      if (cell.count == 0 || !frustum.intersectsWithAabb3(cell.bounds)) {
        return;
      }
      final area = _projectedArea(model, cell.bounds, viewportHeight);
      // A cell smaller on screen than its points need, or a leaf, is drawn as
      // one run; a larger one is opened.
      if (cell.isLeaf || area < cell.count) {
        final want = math.min(cell.count.toDouble(), math.max(1.0, area));
        wanted.add((cell, want));
        total += want;
        return;
      }
      cell.children.forEach(visit);
    }

    visit(tree.root);
    final scale = total > budget ? budget / total : 1.0;
    var drawn = 0;
    for (final (cell, want) in wanted) {
      final n = math.max(1.0, want * scale);
      final stride = math.max(1, (cell.count / n).ceil());
      out.add(PointRun(start: cell.start, count: cell.count, stride: stride));
      drawn += (cell.count + stride - 1) ~/ stride;
    }
    return drawn;
  }

  /// The pixels [box] covers through [model] (clip from the node's space),
  /// from the screen rectangle round its eight corners; the whole screen's
  /// area for a box that reaches behind the eye.
  static double _projectedArea(Matrix4 model, Aabb3 box, double height) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    final corner = Vector4.zero();
    for (var i = 0; i < 8; i++) {
      corner.setValues(
        i & 1 == 0 ? box.min.x : box.max.x,
        i & 2 == 0 ? box.min.y : box.max.y,
        i & 4 == 0 ? box.min.z : box.max.z,
        1.0,
      );
      model.transform(corner);
      if (corner.w <= 1e-6) return height * height * 4.0;
      final x = corner.x / corner.w, y = corner.y / corner.w;
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }
    final w = (maxX.clamp(-1.0, 1.0) - minX.clamp(-1.0, 1.0)) * 0.5 * height;
    final h = (maxY.clamp(-1.0, 1.0) - minY.clamp(-1.0, 1.0)) * 0.5 * height;
    return math.max(0.0, w) * math.max(0.0, h);
  }

  /// The point a run's [k]th entry names: through the octree's order for a
  /// file, itself for a live cloud.
  int pointAt(int k) => _octree?.order[k] ?? k;

  /// Where point [i] is in the world, given the scene's [origin]: for a
  /// caller that measures between points.
  WorldPosition worldPositionOf(int i, {required WorldPosition origin}) {
    final p = sceneMatrix.transformed3(
      Vector3(_positions[i * 3], _positions[i * 3 + 1], _positions[i * 3 + 2]),
    );
    return origin.translated(p.x, p.y, p.z);
  }
}
