import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

/// A band of colour left behind a moving point, fading as it ages: a sword's
/// swing, a comet's tail, a car's light streaks, a spell thrown across a
/// room.
///
/// **Wide in metres, not in pixels.** `LineStripNode` draws a line a fixed
/// number of pixels across, which is right for a route on a map and wrong
/// for a streak that should thin as it flies away. A ribbon is [width]
/// metres across where it was laid, narrowing to nothing at its tail when
/// [taper] says, and its colour's alpha falls from the head's to nought over
/// [lifetimeSeconds], so the trail is as long as the point's recent path
/// and no longer.
///
/// **Turned to face the eye**, unless [normal] says which way it lies: each
/// point's side is across its direction of travel and the line to the eye,
/// so a streak seen edge-on is still a streak. A tyre mark or a wake lies
/// on the ground with `normal` up.
///
/// **Plain data.** This keeps the points and writes the vertices
/// ([writeVertices]); [RibbonTrailNode] draws them. A point is laid each
/// time the head has moved [spacing] metres from the last one, and between
/// laid points the newest one follows the head, so a slow mover's trail is
/// smooth and a fast one's has no gaps.
final class RibbonTrail {
  /// A trail with room for [capacity] points, each living [lifetimeSeconds]
  /// seconds, [width] metres across in [color], a point laid every
  /// [spacing] metres.
  ///
  /// Throws an [ArgumentError] for fewer than two points, or a lifetime,
  /// width or spacing that is not above nought.
  RibbonTrail({
    this.capacity = 64,
    this.lifetimeSeconds = 0.5,
    this.width = 0.2,
    this.spacing = 0.05,
    this.color = LinearColor.white,
    this.taper = true,
    Vector3? normal,
  }) : normal = normal?.normalized() {
    if (capacity < 2) {
      throw ArgumentError.value(capacity, 'capacity', 'a ribbon of one point');
    }
    if (!(lifetimeSeconds > 0.0) || !(width > 0.0) || !(spacing > 0.0)) {
      throw ArgumentError(
        'A ribbon needs a lifetime, a width and a spacing above nought; '
        'it was given $lifetimeSeconds s, $width m and $spacing m.',
      );
    }
    _x = Float64List(capacity);
    _y = Float64List(capacity);
    _z = Float64List(capacity);
    _age = Float64List(capacity);
    _w = Float64List(capacity);
    _colors = List<LinearColor>.filled(capacity, color);
  }

  /// How many points the trail holds before it lets go of the oldest.
  final int capacity;

  /// How long a point lasts after it is laid, in seconds.
  final double lifetimeSeconds;

  /// How wide the trail is laid, in metres, unless [moveTo] says.
  final double width;

  /// How far the head moves before another point is laid, in metres.
  final double spacing;

  /// The colour the trail is laid in, linear, unless [moveTo] says. Its
  /// alpha is the head's; the tail's is nought.
  final LinearColor color;

  /// Whether the trail narrows to nothing at its tail as well as fading.
  final bool taper;

  /// The way the ribbon lies, unit length, or null for a ribbon turned to
  /// face the eye.
  final Vector3? normal;

  // A ring of points, oldest at [_first]; [_count] of them are live.
  late final Float64List _x, _y, _z, _age, _w;
  late final List<LinearColor> _colors;
  int _first = 0;
  int _count = 0;

  /// Whether the head moved since the last point was laid: then the newest
  /// point follows it rather than a new one being laid.
  bool _following = false;

  /// How many points are live.
  int get count => _count;

  /// Whether there is nothing to draw: fewer than two live points.
  bool get isEmpty => _count < 2;

  int _slot(int i) => (_first + i) % capacity;

  /// The [i]th live point, oldest first, into [out].
  void pointAt(int i, Vector3 out) {
    RangeError.checkValidIndex(i, null, 'i', _count);
    final s = _slot(i);
    out.setValues(_x[s], _y[s], _z[s]);
  }

  /// How old the [i]th live point is, oldest first, in seconds.
  double ageAt(int i) {
    RangeError.checkValidIndex(i, null, 'i', _count);
    return _age[_slot(i)];
  }

  /// Moves the head to [head], laying a point when it has gone [spacing]
  /// metres from the last one, [width] and [color] there unless given.
  void moveTo(Vector3 head, {double? width, LinearColor? color}) {
    final w = width ?? this.width;
    final c = color ?? this.color;
    if (_count == 0) {
      _lay(head, w, c);
      return;
    }
    // The point before the newest is the last one laid for good while the
    // newest follows the head.
    final anchor = _following && _count >= 2 ? _count - 2 : _count - 1;
    final a = _slot(anchor);
    final dx = head.x - _x[a], dy = head.y - _y[a], dz = head.z - _z[a];
    final moved = dx * dx + dy * dy + dz * dz;
    if (_following && moved < spacing * spacing) {
      _set(_slot(_count - 1), head, w, c);
      return;
    }
    if (_following) {
      // The follower has gone far enough: it stays where the spacing put
      // it, and a new follower takes the head.
      _following = false;
    }
    final n = _slot(_count - 1);
    final ex = head.x - _x[n], ey = head.y - _y[n], ez = head.z - _z[n];
    if (ex * ex + ey * ey + ez * ez < 1e-12) return;
    _lay(head, w, c);
    _following = true;
  }

  void _lay(Vector3 at, double w, LinearColor c) {
    if (_count == capacity) {
      _first = (_first + 1) % capacity;
      _count--;
    }
    _set(_slot(_count), at, w, c);
    _count++;
  }

  void _set(int s, Vector3 at, double w, LinearColor c) {
    _x[s] = at.x;
    _y[s] = at.y;
    _z[s] = at.z;
    _w[s] = w;
    _age[s] = 0.0;
    _colors[s] = c;
  }

  /// Ages every point by [dt] seconds and lets go of the ones older than
  /// [lifetimeSeconds].
  void update(double dt) {
    for (var i = 0; i < _count; i++) {
      _age[_slot(i)] += dt;
    }
    while (_count > 0 && _age[_first] >= lifetimeSeconds) {
      _first = (_first + 1) % capacity;
      _count--;
    }
    if (_count < 2) _following = false;
  }

  /// Lets go of every point: a teleport, a respawn.
  void clear() {
    _count = 0;
    _first = 0;
    _following = false;
  }

  /// Floats one vertex takes: `VertexLayout.standard`'s.
  static int get floatsPerVertex => VertexLayout.standard.floatsPerVertex;

  /// Writes two vertices a point into [out], oldest first, in
  /// `VertexLayout.standard`, turned to face [eye] unless [normal] is set,
  /// and answers how many points were written. The rest of the trail's
  /// [capacity] is written as copies of the head, triangles of no area.
  ///
  /// Texture coordinates run from the head (`u` 0) to the tail (`u` 1) by
  /// age, and across from one edge (`v` 0) to the other (`v` 1).
  ///
  /// Throws an [ArgumentError] when [out] is shorter than [capacity] points.
  int writeVertices(Float32List out, Vector3 eye) {
    final stride = floatsPerVertex;
    if (out.length < capacity * 2 * stride) {
      throw ArgumentError.value(
        out.length,
        'out',
        'room for ${capacity * 2} vertices of $stride floats',
      );
    }
    final side = Vector3.zero();
    final along = Vector3.zero();
    final facing = Vector3.zero();
    final p = Vector3.zero();
    final q = Vector3.zero();
    for (var i = 0; i < _count; i++) {
      final s = _slot(i);
      p.setValues(_x[s], _y[s], _z[s]);
      // Along the trail: the central difference, one-sided at the ends.
      final ahead = _slot(math.min(i + 1, _count - 1));
      final behind = _slot(math.max(i - 1, 0));
      along.setValues(
        _x[ahead] - _x[behind],
        _y[ahead] - _y[behind],
        _z[ahead] - _z[behind],
      );
      if (along.length2 < 1e-12) along.setValues(0.0, 0.0, -1.0);
      along.normalize();
      final lying = normal;
      if (lying != null) {
        facing.setFrom(lying);
      } else {
        facing
          ..setFrom(eye)
          ..sub(p);
        if (facing.length2 < 1e-12) facing.setValues(0.0, 0.0, 1.0);
        facing.normalize();
      }
      along.crossInto(facing, side);
      if (side.length2 < 1e-12) {
        // Travelling straight at the eye: any side will do.
        side.setValues(1.0, 0.0, 0.0);
      }
      side.normalize();
      final fade = (_age[s] / lifetimeSeconds).clamp(0.0, 1.0);
      final half = 0.5 * _w[s] * (taper ? 1.0 - fade : 1.0);
      final c = _colors[s];
      final alpha = c.a * (1.0 - fade);
      for (var edge = 0; edge < 2; edge++) {
        final sign = edge == 0 ? -1.0 : 1.0;
        q
          ..setFrom(side)
          ..scale(sign * half)
          ..add(p);
        _vertex(
          out,
          (2 * i + edge) * stride,
          q,
          facing,
          fade,
          edge,
          along,
          c,
          alpha,
        );
      }
    }
    // The unused rest collapses onto the head.
    final from = _count * 2 * stride;
    if (_count == 0) {
      out.fillRange(0, capacity * 2 * stride, 0.0);
    } else {
      final head = (_count * 2 - 1) * stride;
      for (var at = from; at < capacity * 2 * stride; at += stride) {
        out.setRange(at, at + stride, out, head);
      }
    }
    return _count;
  }

  static void _vertex(
    Float32List out,
    int at,
    Vector3 position,
    Vector3 normal,
    double u,
    int v,
    Vector3 tangent,
    LinearColor c,
    double alpha,
  ) {
    out
      ..[at] = position.x
      ..[at + 1] = position.y
      ..[at + 2] = position.z
      ..[at + 3] = normal.x
      ..[at + 4] = normal.y
      ..[at + 5] = normal.z
      ..[at + 6] = u
      ..[at + 7] = v.toDouble()
      ..[at + 8] = tangent.x
      ..[at + 9] = tangent.y
      ..[at + 10] = tangent.z
      ..[at + 11] = 1.0
      ..[at + 12] = c.r
      ..[at + 13] = c.g
      ..[at + 14] = c.b
      ..[at + 15] = alpha;
  }

  /// The triangles of a trail of [capacity] points, two a segment, wound
  /// one way; the material draws both sides.
  static Uint32List indicesFor(int capacity) {
    final out = Uint32List((capacity - 1) * 6);
    for (var i = 0; i < capacity - 1; i++) {
      final a = 2 * i;
      out.setAll(i * 6, <int>[a, a + 1, a + 2, a + 1, a + 3, a + 2]);
    }
    return out;
  }

  /// The material a trail is drawn with: its vertex colours unlit, blended
  /// over what is behind ([additive] adds them instead, for light), seen
  /// from both sides and writing no depth, so it never hides another
  /// translucent thing behind it.
  static RenderMaterial material({bool additive = false, String? name}) =>
      RenderMaterial(
        name: name ?? 'ribbon trail',
        lighting: LightingModel.unlit,
        alphaMode: MaterialAlphaMode.blend,
        blendMode: additive
            ? MaterialBlendMode.additive
            : MaterialBlendMode.alpha,
        doubleSided: true,
        depthWrite: false,
      );
}

/// A [RibbonTrail], drawn: one mesh with room for the whole trail, its
/// vertices rewritten in place each [update].
///
/// The trail's points are in this node's own space; at the scene's root
/// with no transform of its own, that is scene space. Drawn with
/// [RibbonTrail.material] unless given another, and casting no shadow.
final class RibbonTrailNode extends MeshNode {
  RibbonTrailNode._(
    this._device,
    this.trail,
    DeviceMesh mesh,
    RenderMaterial material,
    this._vertices, {
    super.name,
  }) : super(mesh, material) {
    castsShadow = false;
  }

  /// A node drawing [trail] on [device], with [material] or the trail's
  /// own.
  factory RibbonTrailNode({
    required GraphicsDevice device,
    required RibbonTrail trail,
    RenderMaterial? material,
    String? name,
  }) {
    final vertices = Float32List(
      trail.capacity * 2 * RibbonTrail.floatsPerVertex,
    );
    trail.writeVertices(vertices, Vector3.zero());
    final mesh = DeviceMesh.upload(
      device,
      MeshData(
        layout: VertexLayout.standard,
        vertices: Float32List.fromList(vertices),
        indices: RibbonTrail.indicesFor(trail.capacity),
      ),
    );
    return RibbonTrailNode._(
      device,
      trail,
      mesh,
      material ?? RibbonTrail.material(),
      vertices,
      name: name,
    );
  }

  final GraphicsDevice _device;
  final Float32List _vertices;

  /// The trail drawn.
  final RibbonTrail trail;

  /// Ages the trail by [dt] seconds and rewrites the mesh turned towards
  /// [eye], a point in this node's space: the camera's position, for a
  /// node at the root.
  void update(double dt, Vector3 eye) {
    trail.update(dt);
    refresh(eye);
  }

  /// Rewrites the mesh from the trail as it is, turned towards [eye].
  void refresh(Vector3 eye) {
    trail.writeVertices(_vertices, eye);
    (mesh as DeviceMesh).overwriteVertices(
      _device,
      0,
      ByteData.sublistView(_vertices),
    );
    markBoundsDirty();
  }

  final Aabb3 _bounds = Aabb3();

  /// Round the points drawn, widened by the trail's width, rather than the
  /// mesh as it was uploaded, which was a trail of no points.
  ///
  /// Live: the object's own cache, read-only by contract.
  @override
  Aabb3 get localBounds {
    final p = Vector3.zero();
    if (trail.count == 0) {
      _bounds.min.setZero();
      _bounds.max.setZero();
      return _bounds;
    }
    trail.pointAt(0, p);
    _bounds.min.setFrom(p);
    _bounds.max.setFrom(p);
    for (var i = 1; i < trail.count; i++) {
      trail.pointAt(i, p);
      Vector3.min(_bounds.min, p, _bounds.min);
      Vector3.max(_bounds.max, p, _bounds.max);
    }
    final pad = Vector3.all(trail.width);
    _bounds.min.sub(pad);
    _bounds.max.add(pad);
    return _bounds;
  }
}
