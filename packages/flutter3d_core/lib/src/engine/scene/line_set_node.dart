// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import '../../geometry/mesh_data.dart';
import '../../geometry/vertex_layout.dart';
import '../geometry/device_mesh.dart';
import '../render/material.dart';
import 'mesh_node.dart';
import 'point_cloud_node.dart' show PointSizing;

/// Floats a vertex in `VertexLayout.standard`.
const int _stride = 16;

/// Separate line segments, or separate points, in one draw: a CAD model's
/// edges, a wireframe, a lidar's rays, a graph's links, a robot's planned
/// path drawn segment by segment.
///
/// **Widened on the GPU.** Each segment is four vertices of
/// `RenderMaterial.polyline`'s layout, and the `PolylineVertex` stage turns
/// them into a band [width] across wherever the camera puts it; a camera
/// move rebuilds nothing. [sizing] reads the width as pixels, the usual for
/// an edge that reads the same at any zoom, or as metres in the world, for a
/// cable or a laser that thins with distance. Both are one number the stage
/// reads, so changing either costs nothing but the next frame.
///
/// **Coloured per point**, linear as every vertex colour is, so a segment
/// blends from one end's colour to the other's; without colours every point
/// is [LineSetNode.new]'s `color`. Unlit, as a polyline is: a mark, not a
/// surface.
///
/// **Points in the node's own space, float32**, like every runtime position
/// (CONTRACTS, **World positions are `WorldPosition`**): a set measured from
/// far away is placed by putting the node there and the points near it.
///
/// [points] draws each point as a square [width] across, turned to the eye,
/// in the same draw and the same stage: glTF's `POINTS`.
///
/// **Written in place** when made [LineSetNode.live]: room for [capacity]
/// segments from the start, [write] copies into it, and [count] says how many
/// are drawn — the rest of the buffer is there and not drawn, through
/// [MeshNode.drawRange]. [drawRange] is the node's own for that reason.
final class LineSetNode extends MeshNode {
  LineSetNode._(
    this._device,
    DeviceMesh mesh,
    RenderMaterial material,
    this._positions,
    this._colors, {
    required this.capacity,
    required this.points,
    required this.live,
    required this.color,
    required int count,
    super.name,
  }) : _count = count,
       super(mesh, material) {
    drawRange = DrawRange(count: count * 6);
  }

  /// Segments between the points in [positions] (three floats a point, the
  /// node's space): each pair in [indices], or each two points in turn —
  /// nought to one, two to three — when [indices] is null. With [points], each
  /// index (or each point) is a square instead.
  ///
  /// [colors] is four linear floats a point; null draws every point in
  /// [color]. Throws an [ArgumentError] for lists that do not line up.
  factory LineSetNode({
    required GraphicsDevice device,
    required Float32List positions,
    Uint32List? indices,
    Float32List? colors,
    LinearColor color = LinearColor.white,
    double width = 2.0,
    PointSizing sizing = PointSizing.pixels,
    bool points = false,
    String? name,
  }) {
    if (positions.length % 3 != 0) {
      throw ArgumentError(
        '${positions.length} floats are not whole points of three.',
      );
    }
    final pointCount = positions.length ~/ 3;
    if (colors != null && colors.length != pointCount * 4) {
      throw ArgumentError(
        '${colors.length} colour floats for $pointCount points; four a point.',
      );
    }
    final per = points ? 1 : 2;
    final order =
        indices ??
        Uint32List.fromList(<int>[
          for (var i = 0; i < pointCount - pointCount % per; i++) i,
        ]);
    if (order.length % per != 0) {
      throw ArgumentError('${order.length} indices are not whole segments.');
    }
    for (final i in order) {
      if (i >= pointCount) {
        throw ArgumentError('index $i names no point of $pointCount.');
      }
    }
    final count = order.length ~/ per;
    // The node keeps each primitive's own points, so it reads and writes them
    // the way a live set does: `per` points a primitive, in order.
    final own = Float32List(count * per * 3);
    final tints = Float32List(count * per * 4);
    for (var k = 0; k < order.length; k++) {
      final i = order[k];
      own.setRange(k * 3, k * 3 + 3, positions, i * 3);
      if (colors != null) {
        tints.setRange(k * 4, k * 4 + 4, colors, i * 4);
      } else {
        _fill(tints, k, color);
      }
    }
    return LineSetNode._build(
      device,
      own,
      tints,
      capacity: count,
      count: count,
      points: points,
      live: false,
      color: color,
      width: width,
      sizing: sizing,
      name: name,
    );
  }

  /// An empty set with room for [capacity] segments (or points), written with
  /// [write] as frames arrive — a sensor's rays, a simulation's links.
  factory LineSetNode.live({
    required GraphicsDevice device,
    required int capacity,
    LinearColor color = LinearColor.white,
    double width = 2.0,
    PointSizing sizing = PointSizing.pixels,
    bool points = false,
    String? name,
  }) {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
    final per = points ? 1 : 2;
    final tints = Float32List(capacity * per * 4);
    for (var k = 0; k < capacity * per; k++) {
      _fill(tints, k, color);
    }
    return LineSetNode._build(
      device,
      Float32List(capacity * per * 3),
      tints,
      capacity: capacity,
      count: 0,
      points: points,
      live: true,
      color: color,
      width: width,
      sizing: sizing,
      name: name,
    );
  }

  factory LineSetNode._build(
    GraphicsDevice device,
    Float32List positions,
    Float32List colors, {
    required int capacity,
    required int count,
    required bool points,
    required bool live,
    required LinearColor color,
    required double width,
    required PointSizing sizing,
    String? name,
  }) {
    final vertices = Float32List(capacity * 4 * _stride);
    _expand(vertices, positions, colors, 0, capacity, points: points);
    final indices = Uint32List(capacity * 6);
    for (var q = 0; q < capacity; q++) {
      final v = q * 4;
      indices
        ..[q * 6] = v
        ..[q * 6 + 1] = v + 1
        ..[q * 6 + 2] = v + 2
        ..[q * 6 + 3] = v + 1
        ..[q * 6 + 4] = v + 3
        ..[q * 6 + 5] = v + 2;
    }
    final mesh = DeviceMesh.upload(
      device,
      MeshData(
        layout: VertexLayout.standard,
        vertices: vertices,
        indices: indices,
      ),
      // A live set is rewritten whole frames at a time; a second copy on
      // the host would double every write for a raycast that cannot hit a
      // band of no area anyway.
      keepSourceData: !live,
    );
    return LineSetNode._(
        device,
        mesh,
        RenderMaterial.polyline(name: name),
        positions,
        colors,
        capacity: capacity,
        points: points,
        live: live,
        color: color,
        count: count,
        name: name,
      )
      ..width = width
      ..sizing = sizing;
  }

  /// Another node drawing [other]'s lines from the same buffer, uploaded
  /// once: a model's edges in every instance of it. Its own width and sizing,
  /// starting at [other]'s; not live, whatever [other] is, since the buffer
  /// is [other]'s to write.
  factory LineSetNode.sharing(LineSetNode other, {String? name}) =>
      LineSetNode._(
          other._device,
          other.mesh as DeviceMesh,
          RenderMaterial.polyline(name: name ?? other.material.name),
          other._positions,
          other._colors,
          capacity: other.capacity,
          points: other.points,
          live: false,
          color: other.color,
          count: other.count,
          name: name ?? other.name,
        )
        ..width = other.width
        ..sizing = other.sizing;

  final GraphicsDevice _device;

  /// How many segments (or points) the set holds room for.
  final int capacity;

  /// Whether each primitive is a point drawn as a square rather than a
  /// segment.
  final bool points;

  /// Whether the set is written in place ([LineSetNode.live]).
  final bool live;

  /// The colour of a point given none, linear.
  final LinearColor color;

  final Float32List _positions;
  final Float32List _colors;

  /// Each primitive's points, three floats a point — two a segment, one a
  /// point — in the node's space. Live, read-only by contract.
  Float32List get positions => _positions;

  /// Each primitive's colours, four linear floats a point. Live, read-only
  /// by contract.
  Float32List get colors => _colors;

  /// Pixels or metres across, as [sizing] says.
  double get width => material.polylineViewport![3];

  set width(double value) {
    if (!(value > 0)) throw ArgumentError.value(value, 'width');
    material.polylineViewport![3] = value;
    markBoundsDirty();
  }

  /// How [width] is read: [PointSizing.pixels] or, as `scene`, metres.
  PointSizing get sizing => material.polylineViewport![2] > 0
      ? PointSizing.scene
      : PointSizing.pixels;

  set sizing(PointSizing value) {
    material.polylineViewport![2] = value == PointSizing.scene ? 1.0 : 0.0;
    markBoundsDirty();
  }

  /// How many segments (or points) are drawn.
  int get count => _count;
  int _count;

  /// Draws the first [value] of a live set; the rest are kept.
  set count(int value) {
    if (!live) throw StateError('a line set made whole keeps its count');
    if (value < 0 || value > capacity) {
      throw RangeError.range(value, 0, capacity, 'count');
    }
    _count = value;
    drawRange = DrawRange(count: value * 6);
    markBoundsDirty();
  }

  /// Writes segments (six floats each, both ends, the node's space) — or
  /// points (three floats each) for a set of [points] — into a live set from
  /// [offset], with [colors] (four linear floats a point) when given and
  /// [color] when not, and draws up to the last one written.
  void write(Float32List positions, {Float32List? colors, int offset = 0}) {
    if (!live) throw StateError('write is for LineSetNode.live');
    final per = points ? 1 : 2;
    final n = positions.length ~/ (3 * per);
    if (positions.length != n * 3 * per) {
      throw ArgumentError(
        '${positions.length} floats are not whole primitives of ${3 * per}.',
      );
    }
    if (offset < 0 || offset + n > capacity) {
      throw RangeError(
        '$n primitives from $offset do not fit a capacity of $capacity',
      );
    }
    if (colors != null && colors.length < n * per * 4) {
      throw ArgumentError('${colors.length} colour floats for $n primitives');
    }
    _positions.setRange(offset * per * 3, (offset + n) * per * 3, positions);
    if (colors != null) {
      _colors.setRange(offset * per * 4, (offset + n) * per * 4, colors);
    } else {
      for (var k = offset * per; k < (offset + n) * per; k++) {
        _fill(_colors, k, color);
      }
    }
    final vertices = Float32List(n * 4 * _stride);
    _expand(vertices, _positions, _colors, offset, n, points: points, into: 0);
    (mesh as DeviceMesh).overwriteVertices(
      _device,
      offset * 4,
      ByteData.sublistView(vertices),
    );
    if (offset + n > _count) {
      _count = offset + n;
      drawRange = DrawRange(count: _count * 6);
    }
    markBoundsDirty();
  }

  final Aabb3 _bounds = Aabb3();

  /// Round the primitives drawn, widened by half a [width] when it is metres;
  /// the mesh's own box would be the empty set a live one started as.
  ///
  /// Live: the object's own cache, read-only by contract.
  @override
  Aabb3 get localBounds {
    final n = _count * (points ? 1 : 2);
    if (n == 0) {
      _bounds.min.setZero();
      _bounds.max.setZero();
      return _bounds;
    }
    final p = _positions;
    _bounds.min.setValues(p[0], p[1], p[2]);
    _bounds.max.setValues(p[0], p[1], p[2]);
    for (var i = 1; i < n; i++) {
      final x = p[i * 3], y = p[i * 3 + 1], z = p[i * 3 + 2];
      _bounds.min.setValues(
        math.min(_bounds.min.x, x),
        math.min(_bounds.min.y, y),
        math.min(_bounds.min.z, z),
      );
      _bounds.max.setValues(
        math.max(_bounds.max.x, x),
        math.max(_bounds.max.y, y),
        math.max(_bounds.max.z, z),
      );
    }
    if (sizing == PointSizing.scene) {
      final half = width * 0.5;
      _bounds.min.sub(Vector3.all(half));
      _bounds.max.add(Vector3.all(half));
    }
    return _bounds;
  }

  static void _fill(Float32List colors, int point, LinearColor color) {
    colors
      ..[point * 4] = color.r
      ..[point * 4 + 1] = color.g
      ..[point * 4 + 2] = color.b
      ..[point * 4 + 3] = color.a;
  }

  /// Writes primitives [first] to [first] + [n] of [positions] and [colors]
  /// as four `PolylineVertex` vertices each into [out], from primitive
  /// [into] of it ([first] when null).
  ///
  /// A segment's four are its two ends twice, one a side, each pointing at
  /// the other end, so the stage widens it across its own direction. A
  /// point's four sit on it with nothing to point at, and the distance along
  /// the line, -1 on the lower edge and -2 on the upper, tells the stage to
  /// make a square.
  static void _expand(
    Float32List out,
    Float32List positions,
    Float32List colors,
    int first,
    int n, {
    required bool points,
    int? into,
  }) {
    final per = points ? 1 : 2;
    final base = into ?? first;
    for (var q = 0; q < n; q++) {
      final a = (first + q) * per;
      final b = points ? a : a + 1;
      final length = points
          ? 0.0
          : math.sqrt(
              math.pow(positions[b * 3] - positions[a * 3], 2) +
                  math.pow(positions[b * 3 + 1] - positions[a * 3 + 1], 2) +
                  math.pow(positions[b * 3 + 2] - positions[a * 3 + 2], 2),
            );
      for (var c = 0; c < 4; c++) {
        final end = c < 2 ? a : b;
        final other = c < 2 ? b : a;
        final at = ((base + q) * 4 + c) * _stride;
        // Both ends point the same way, from a to b, so the band is one
        // width along its whole length.
        out
          ..[at] = positions[end * 3]
          ..[at + 1] = positions[end * 3 + 1]
          ..[at + 2] = positions[end * 3 + 2]
          ..[at + 3] = positions[(c < 2 ? end : other) * 3]
          ..[at + 4] = positions[(c < 2 ? end : other) * 3 + 1]
          ..[at + 5] = positions[(c < 2 ? end : other) * 3 + 2]
          ..[at + 6] = points ? (c < 2 ? -1.0 : -2.0) : (c < 2 ? 0.0 : length)
          ..[at + 7] = (c & 1).toDouble()
          ..[at + 8] = positions[(c < 2 ? other : end) * 3]
          ..[at + 9] = positions[(c < 2 ? other : end) * 3 + 1]
          ..[at + 10] = positions[(c < 2 ? other : end) * 3 + 2]
          ..[at + 11] = (c & 1) == 0 ? -0.5 : 0.5
          ..[at + 12] = colors[end * 4]
          ..[at + 13] = colors[end * 4 + 1]
          ..[at + 14] = colors[end * 4 + 2]
          ..[at + 15] = colors[end * 4 + 3];
      }
    }
  }
}
