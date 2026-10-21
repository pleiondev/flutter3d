import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition, WorldPositionVector;
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:vector_math/vector_math.dart';

import 'brush_index.dart';
import 'brush_surface.dart';
import 'level.dart';
import 'level_visibility.dart';
import 'lightmap_layout.dart';
import 'surface_builder.dart';

export 'brush_surface.dart';

/// One visible block face: whose it is, which of the six, and its frame —
/// the centre, the outward normal, the two axes across it and the half
/// extents along them. What the geometry emits a quad from and what the
/// lightmap plans a rectangle for, so the two agree about every face.
final class BrushFace {
  /// Face [face] of brush [brush], centred on ([centerX], [centerY],
  /// [centerZ]) and [halfU] by [halfV] across its axes [u] and [v].
  const BrushFace({
    required this.brush,
    required this.face,
    required this.normal,
    required this.u,
    required this.v,
    required this.centerX,
    required this.centerY,
    required this.centerZ,
    required this.halfU,
    required this.halfV,
  });

  /// The index of the brush in `Level.brushes`.
  final int brush;

  /// Which of the six faces, as an index into [BrushGeometry.faceAxes].
  final int face;

  /// The outward normal.
  final Vector3 normal;

  /// The first axis across the face.
  final Vector3 u;

  /// The second axis across the face; `cross(u, v) == normal`.
  final Vector3 v;

  /// The x of the face's centre.
  final double centerX;

  /// The y of the face's centre.
  final double centerY;

  /// The z of the face's centre.
  final double centerZ;

  /// Half the face's extent along [u], in metres.
  final double halfU;

  /// Half the face's extent along [v], in metres.
  final double halfV;

  @override
  bool operator ==(Object other) =>
      other is BrushFace &&
      other.brush == brush &&
      other.face == face &&
      other.normal == normal &&
      other.u == u &&
      other.v == v &&
      other.centerX == centerX &&
      other.centerY == centerY &&
      other.centerZ == centerZ &&
      other.halfU == halfU &&
      other.halfV == halfV;

  @override
  int get hashCode => Object.hash(
    brush,
    face,
    normal,
    u,
    v,
    centerX,
    centerY,
    centerZ,
    halfU,
    halfV,
  );

  @override
  String toString() =>
      'BrushFace(brush: $brush, face: $face, normal: $normal, u: $u, v: $v, '
      'centerX: $centerX, centerY: $centerY, centerZ: $centerZ, '
      'halfU: $halfU, halfV: $halfV)';
}

/// Where a face reads its baked light — null for none — and whether it has
/// to measure its corners rather than count them off its own rectangle.
final class _Placement {
  const _Placement(this.placed, {required this.measured});

  final LightmapFace? placed;
  final bool measured;
}

/// A corner of a face's rectangle, as signs along its u and v axes.
final class _Corner {
  const _Corner(this.su, this.sv);

  final double su, sv;
}

/// A face's four corners, wound round it.
const List<_Corner> _corners = <_Corner>[
  _Corner(-1.0, -1.0),
  _Corner(1.0, -1.0),
  _Corner(1.0, 1.0),
  _Corner(-1.0, 1.0),
];

/// Turns a level's brushes into drawable triangles.
///
/// ## UVs come from world space
///
/// A face's texture coordinates are its world position projected onto the two
/// axes of that face, so a texture repeats every metre regardless of how large
/// the brush is. The alternative — stretching one copy of the texture across
/// each face — makes a two-metre wall and a twenty-metre wall look like
/// different materials, and is the single most recognisable sign of a level
/// nobody unwrapped. It also means two brushes meeting in a line have
/// continuous texturing across the seam, for free.
///
/// ## Hidden faces are dropped
///
/// A face whose centre lies inside another solid brush cannot be seen and is
/// not emitted. In a level built by stacking blocks that is a large fraction of
/// them. The test is deliberately conservative — strictly inside, not merely
/// touching — so a face that is merely coplanar with a neighbour survives; a
/// generator that removed those would eventually remove one that was visible,
/// and a hole in a wall is far worse than a triangle nobody sees.
final class BrushGeometry {
  /// A builder that drops hidden faces and indexes brushes in 8-metre
  /// cells, unless told otherwise.
  const BrushGeometry({this.cullHiddenFaces = true, this.cellSize = 8.0});

  /// Whether a face whose centre is strictly inside another solid brush is
  /// left out.
  final bool cullHiddenFaces;

  /// Cell side for the index used to find neighbouring brushes.
  final double cellSize;

  /// The six faces, as an outward normal and the two axes across it.
  ///
  /// `cross(u, v) == normal`, which is what makes the corner order below wind
  /// counter-clockwise seen from outside. Get one of these wrong and the face
  /// is culled as a back face, which looks like a hole rather than like a
  /// winding error.
  static final List<BrushFaceAxes> faceAxes = <BrushFaceAxes>[
    BrushFaceAxes(
      normal: Vector3(1.0, 0.0, 0.0),
      u: Vector3(0.0, 0.0, -1.0),
      v: Vector3(0.0, 1.0, 0.0),
    ),
    BrushFaceAxes(
      normal: Vector3(-1.0, 0.0, 0.0),
      u: Vector3(0.0, 0.0, 1.0),
      v: Vector3(0.0, 1.0, 0.0),
    ),
    BrushFaceAxes(
      normal: Vector3(0.0, 1.0, 0.0),
      u: Vector3(1.0, 0.0, 0.0),
      v: Vector3(0.0, 0.0, -1.0),
    ),
    BrushFaceAxes(
      normal: Vector3(0.0, -1.0, 0.0),
      u: Vector3(1.0, 0.0, 0.0),
      v: Vector3(0.0, 0.0, 1.0),
    ),
    BrushFaceAxes(
      normal: Vector3(0.0, 0.0, 1.0),
      u: Vector3(1.0, 0.0, 0.0),
      v: Vector3(0.0, 1.0, 0.0),
    ),
    BrushFaceAxes(
      normal: Vector3(0.0, 0.0, -1.0),
      u: Vector3(-1.0, 0.0, 0.0),
      v: Vector3(0.0, 1.0, 0.0),
    ),
  ];

  /// One surface per material actually used, per answer about shadows — and,
  /// given [visibility], per visibility cell as well.
  ///
  /// **A batch is the smallest thing a frame can leave out**, so a level
  /// whose walls are three batches is a level that draws all its walls from
  /// everywhere. With a table, each face joins the batch of the cell its
  /// centre falls in: a room's walls become that room's batches, and a frame
  /// in the next room draws none of them. The cost is draw calls — a batch
  /// per material per cell rather than per material — which is the price of
  /// having something to skip. Without a table the batching is what it was,
  /// which keeps every recorded picture where it is.
  ///
  /// With [lightmap], every vertex also carries its second texture
  /// coordinate — the face's place in the atlas — and [BrushSurface.lightmapUvs]
  /// is filled; without one it is null and the batches are what they were.
  ///
  /// [origins] says, for each of `level.brushes`, which brush of the *authored*
  /// level it came out of — `Breaches.origins`. It is how a lightmap survives a
  /// breach. An atlas is planned by brush index, and a cut replaces one brush
  /// with up to six in its place, so without it every face after the first hole
  /// would read somebody else's texels; with it a piece asks the atlas for the
  /// face it is part of, and measures where in that face it lies. A piece's
  /// face towards the hole is on no planned plane and takes the neutral texel,
  /// which is the one part of a breached wall that genuinely has no baked light.
  ///
  /// [perBrush] makes every brush a surface of its own, with
  /// [BrushSurface.brush] saying which — a draw per brush instead of a
  /// handful, for a caller that has to name the brush a pixel belongs to
  /// rather than draw the level fast. Off, the batches are exactly what they
  /// were.
  List<BrushSurface> build(
    Level level, {
    LevelVisibility? visibility,
    LightmapLayout? lightmap,
    List<int>? origins,
    bool perBrush = false,
  }) {
    final builders = <String, SurfaceBuilder>{};

    // Keyed by material, by the draw order — `P7` — and by the shadow
    // answer, because a batch is the
    // smallest thing that can be taken out of the shadow pass — and by the
    // cell, when there is a table to say which cell a face is in. A level
    // with no fences and no table produces exactly the batches it always did.
    SurfaceBuilder builderFor(int index, double x, double y, double z) {
      final brush = level.brushes[index];
      final slot = visibility == null ? -1 : visibility.slotOf(x, y, z);
      final own = perBrush ? '|#$index' : '';
      final layer = brush.depthLayerIn(level.materialFor(brush));
      // And by the depth layer, which a batch draws with as one: written
      // only when it is not nought, so the keys of a level without layers
      // are the keys they always were.
      final key =
          '${brush.material}|${brush.shadowCasting.name}|$slot$own'
          '|${brush.drawOrder}${layer == 0 ? '' : '|L$layer'}';
      return builders.putIfAbsent(
        key,
        () => SurfaceBuilder(
          brush.material,
          shadowCasting: brush.shadowCasting,
          drawOrder: brush.drawOrder,
          depthLayer: layer,
          lightmapped: lightmap != null,
          brush: perBrush ? index : null,
        ),
      );
    }

    // Where a face reads its baked light, and whether it has to measure. A
    // whole face counts its corners off its own rectangle, which is what every
    // level built without a hole in it does and what every recorded picture
    // was drawn with; a piece of a cut brush is a smaller rectangle somewhere
    // inside a planned one, so it measures.
    _Placement placeOf(BrushFace face) {
      final layout = lightmap;
      if (layout == null) return const _Placement(null, measured: false);
      if (origins == null) {
        return _Placement(
          layout.faceOf(face.brush, face.face),
          measured: false,
        );
      }
      final planned = layout.faceOf(origins[face.brush], face.face);
      final kept =
          planned != null &&
          layout.isOnPlane(planned, face.centerX, face.centerY, face.centerZ);
      return _Placement(kept ? planned : null, measured: true);
    }

    for (final face in blockFaces(level)) {
      final brush = level.brushes[face.brush];
      final _Placement(:placed, :measured) = placeOf(face);
      _emitFace(
        face,
        level.materialFor(brush),
        builderFor(face.brush, face.centerX, face.centerY, face.centerZ),
        lightmap,
        placed,
        measured: measured,
      );
    }
    for (var index = 0; index < level.brushes.length; index++) {
      final brush = level.brushes[index];
      final ramp = brush.ramp;
      if (ramp == null) continue;
      final center = brush.center.toVector3Relative(WorldPosition.origin);
      _emitRamp(
        brush,
        ramp,
        level.materialFor(brush),
        builderFor(index, center.x, center.y, center.z),
        lightmap,
      );
    }

    return <BrushSurface>[
      for (final builder in builders.values)
        if (builder.isNotEmpty) builder.finish(),
    ];
  }

  /// Every block face the level draws, in brush order and then face order.
  ///
  /// The same rules [build] draws by — a ramp keeps two of its six, a face
  /// whose centre is inside another solid brush is not there — stated once,
  /// so the lightmap's planner and the geometry cannot disagree about which
  /// faces exist.
  Iterable<BrushFace> blockFaces(Level level) sync* {
    final index = BrushIndex(level, cellSize);
    for (var b = 0; b < level.brushes.length; b++) {
      final brush = level.brushes[b];
      final half = brush.halfExtents;
      // The level's float32 frame, as the centre was read when it was a
      // `Vector3`: a level builds to the same bits it always did.
      final center = brush.center.toVector3Relative(WorldPosition.origin);
      final ramp = brush.ramp;
      for (var f = 0; f < faceAxes.length; f++) {
        final BrushFaceAxes(:normal, :u, :v) = faceAxes[f];
        // A ramp keeps two of the block's six faces — the floor and the wall
        // at the top of the climb — loses the one at the thin end entirely,
        // and trades the other three for a slope and two triangles.
        if (ramp != null && !rampKeeps(ramp, normal)) continue;
        // Distance from the centre to this face, along its own normal.
        final offset =
            normal.x.abs() * half.x +
            normal.y.abs() * half.y +
            normal.z.abs() * half.z;
        final centerX = center.x + normal.x * offset;
        final centerY = center.y + normal.y * offset;
        final centerZ = center.z + normal.z * offset;
        if (cullHiddenFaces &&
            index.containsPoint(centerX, centerY, centerZ, brush)) {
          continue;
        }
        yield BrushFace(
          brush: b,
          face: f,
          normal: normal,
          u: u,
          v: v,
          centerX: centerX,
          centerY: centerY,
          centerZ: centerZ,
          // Half the face, measured along its own two axes.
          halfU: u.x.abs() * half.x + u.y.abs() * half.y + u.z.abs() * half.z,
          halfV: v.x.abs() * half.x + v.y.abs() * half.y + v.z.abs() * half.z,
        );
      }
    }
  }

  void _emitFace(
    BrushFace face,
    LevelMaterial material,
    SurfaceBuilder out,
    LightmapLayout? lightmap,
    LightmapFace? placed, {
    required bool measured,
  }) {
    final scale = material.texelsPerMeter;
    final normal = face.normal;
    final u = face.u;
    final v = face.v;
    final centerX = face.centerX;
    final centerY = face.centerY;
    final centerZ = face.centerZ;
    final halfU = face.halfU;
    final halfV = face.halfV;

    final first = out.vertexCount;
    for (final _Corner(:su, :sv) in _corners) {
      final x = centerX + u.x * halfU * su + v.x * halfV * sv;
      final y = centerY + u.y * halfU * su + v.y * halfV * sv;
      final z = centerZ + u.z * halfU * su + v.z * halfV * sv;
      final layout = lightmap, at = placed;
      final LightmapUv(u: lu, v: lv) = layout == null
          ? const LightmapUv(u: 0.0, v: 0.0)
          : at == null
          ? layout.neutralUv
          : measured
          ? layout.uvOfPoint(at, x, y, z)
          : layout.uvAt(at, su, sv);

      out.addVertex(
        x,
        y,
        z,
        normal.x,
        normal.y,
        normal.z,
        u.x,
        u.y,
        u.z,
        // World position projected onto the face's axes: continuous across
        // the seam between two brushes, and independent of face size.
        (x * u.x + y * u.y + z * u.z) * scale,
        (x * v.x + y * v.y + z * v.z) * scale,
        lightmapU: lu,
        lightmapV: lv,
      );
    }

    out.addQuad(first);
  }

  /// Whether a ramp keeps the block face pointing along [normal].
  ///
  /// Two of the six: the floor, and the wall at the top of the climb. The face
  /// at the thin end is gone entirely — that is the corner being cut — and the
  /// two sides and the top are replaced by triangles and a slope.
  static bool rampKeeps(WedgeUphill uphill, Vector3 normal) {
    if (normal.y != 0.0) return normal.y < 0.0;
    return normal.x == uphill.x && normal.z == uphill.z;
  }

  /// The slope and the two triangles under it.
  ///
  /// None of them is planned in a lightmap — a wedge is not a box face — so
  /// with a layout their vertices point at its reserved texel.
  void _emitRamp(
    Brush brush,
    WedgeUphill uphill,
    LevelMaterial material,
    SurfaceBuilder out,
    LightmapLayout? lightmap,
  ) {
    final half = brush.halfExtents;
    final center = brush.center.toVector3Relative(WorldPosition.origin);
    final scale = material.texelsPerMeter;
    final axis = uphill.axis;
    final side = axis == 0 ? 2 : 0;
    final LightmapUv(u: lightmapU, v: lightmapV) =
        lightmap?.neutralUv ?? const LightmapUv(u: 0.0, v: 0.0);

    // The slope is a rectangle centred on the brush's own centre, because the
    // cut runs corner to corner. Its two axes are the side of the brush and the
    // line straight up the hill, and `cross(u, v) == normal` holds by
    // construction — which is what winds the corners the right way round.
    final normal = CollisionWedge(half, uphill: uphill).slopeNormal;
    final u = Vector3.zero()..[side] = 1.0;
    final v = normal.cross(u);
    final halfU = half[side];
    final halfV = math.sqrt(half[axis] * half[axis] + half.y * half.y);

    final first = out.vertexCount;
    for (final _Corner(:su, :sv) in _corners) {
      final x = center.x + u.x * halfU * su + v.x * halfV * sv;
      final y = center.y + u.y * halfU * su + v.y * halfV * sv;
      final z = center.z + u.z * halfU * su + v.z * halfV * sv;
      out.addVertex(
        x,
        y,
        z,
        normal.x,
        normal.y,
        normal.z,
        u.x,
        u.y,
        u.z,
        (x * u.x + y * u.y + z * u.z) * scale,
        (x * v.x + y * v.y + z * v.z) * scale,
        lightmapU: lightmapU,
        lightmapV: lightmapV,
      );
    }
    out.addQuad(first);

    // The two ends, which are right-angled triangles: along the floor from the
    // thin edge to the tall end, and up the tall end to the top of the slope.
    final thin = center[axis] - uphill.sign * half[axis];
    final tall = center[axis] + uphill.sign * half[axis];
    final bottom = center.y - half.y;
    final top = center.y + half.y;

    for (final outward in <double>[-1.0, 1.0]) {
      final faceNormal = Vector3.zero()..[side] = outward;
      final at = center[side] + outward * half[side];
      final corners = <Vector3>[
        _at(axis, side, thin, bottom, at),
        _at(axis, side, tall, bottom, at),
        _at(axis, side, tall, top, at),
      ];
      // Wound from the geometry rather than from four cases worked out by
      // hand: a face wound the wrong way is culled as a back face, which looks
      // like a hole and not like a mistake.
      final winding = (corners[1] - corners[0]).cross(corners[2] - corners[0]);
      if (winding.dot(faceNormal) < 0.0) {
        final swap = corners[1];
        corners[1] = corners[2];
        corners[2] = swap;
      }

      // The face's own axes, so the texture runs along the level rather than
      // along the triangle. Any pair perpendicular to the normal will do; the
      // world projection makes the choice invisible across a seam.
      final faceU = Vector3.zero()..[axis] = 1.0;
      final faceV = faceNormal.cross(faceU);
      final base = out.vertexCount;
      for (final corner in corners) {
        out.addVertex(
          corner.x,
          corner.y,
          corner.z,
          faceNormal.x,
          faceNormal.y,
          faceNormal.z,
          faceU.x,
          faceU.y,
          faceU.z,
          corner.dot(faceU) * scale,
          corner.dot(faceV) * scale,
          lightmapU: lightmapU,
          lightmapV: lightmapV,
        );
      }
      out.addTriangle(base);
    }
  }

  /// A point given as a coordinate along the climb, a height, and the side.
  static Vector3 _at(
    int axis,
    int side,
    double along,
    double height,
    double across,
  ) {
    final point = Vector3(0.0, height, 0.0);
    point[axis] = along;
    point[side] = across;
    return point;
  }
}

/// One of a block's six faces as [BrushGeometry.faceAxes] lists it: the
/// outward normal and the two axes across the face, all unit vectors, with
/// `cross(u, v) == normal`.
final class BrushFaceAxes {
  /// A face facing [normal], with [u] and [v] across it.
  const BrushFaceAxes({required this.normal, required this.u, required this.v});

  /// The face's outward normal, a unit vector in the block's frame.
  final Vector3 normal;

  /// The face's first axis across it, a unit vector.
  final Vector3 u;

  /// The face's second axis across it, a unit vector.
  final Vector3 v;

  @override
  bool operator ==(Object other) =>
      other is BrushFaceAxes &&
      other.normal == normal &&
      other.u == u &&
      other.v == v;

  @override
  int get hashCode => Object.hash(normal, u, v);

  @override
  String toString() => 'BrushFaceAxes(normal: $normal, u: $u, v: $v)';
}
