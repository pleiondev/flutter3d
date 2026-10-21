/// Where each brush face lives in the lightmap, decided from the level alone.
///
/// ## Planned, not stored
///
/// The baker and the geometry both need to know which texels a face owns:
/// the baker to write them, the geometry to hand each vertex its second
/// texture coordinate. Rather than the baker writing a table that the
/// geometry then reads — a second thing to keep beside the level, a second
/// thing to go stale — the layout is a pure function of the level and the
/// texel density, computed the same way on both sides. The sidecar carries
/// only pixels and a hash; anything that would change the layout changes
/// the hash, and a stale sidecar is refused with a word.
///
/// ## Planar, because the faces are
///
/// A brush face is a rectangle with its own two axes, so its unwrap is the
/// rectangle itself: texel `(i, j)` is the point `origin + u·(i+½)/density +
/// v·(j+½)/density`. There is no seam to hide and no distortion to spread,
/// which is the whole reason a brush level is the one kind of level a
/// lightmap is cheap for. Faces are packed on shelves, tallest first, with a
/// texel of padding between them so a bilinear sample at a face's edge
/// reads its own padding and not the neighbour's light.
///
/// A ramp's slope and end triangles are not planned: a wedge is not a box
/// face, and a level has a handful of them. They point every vertex at the
/// reserved texel in the corner, which the baker leaves at the level's
/// average indirect light rather than black.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'brush_geometry.dart';
import 'level.dart';

/// One face's place in the atlas and its frame in the world.
final class LightmapFace {
  /// Face [face] of brush [brush], framed in the world and placed at
  /// ([x], [y]) in the atlas.
  const LightmapFace({
    required this.brush,
    required this.face,
    required this.origin,
    required this.u,
    required this.v,
    required this.normal,
    required this.extentU,
    required this.extentV,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// Index of the brush in `Level.brushes`, and which of
  /// [BrushGeometry.faceAxes] this is.
  final int brush;

  /// Index of the face in [BrushGeometry.faceAxes], nought to five.
  final int face;

  /// The face's corner at texel `(0, 0)`, and the unit axes texels run along.
  final Vector3 origin;

  /// The unit axis texel `x` runs along, in the world.
  final Vector3 u;

  /// The unit axis texel `y` runs along, in the world.
  final Vector3 v;

  /// The face's outward normal, a unit vector in the world.
  final Vector3 normal;

  /// The face's size along [u] and [v], in metres.
  final double extentU;

  /// The face's size along [v], in metres.
  final double extentV;

  /// The rectangle of texels this face owns.
  final int x;

  /// The top row of the face's rectangle in the atlas, in texels.
  final int y;

  /// Width of the face's rectangle, in texels.
  final int width;

  /// Height of the face's rectangle, in texels.
  final int height;

  /// Count of texels the face owns: [width] times [height].
  int get texelCount => width * height;
}

/// The atlas: its size, its density, and every face's place in it.
///
/// **In `flutter3d_sim`, though no step reads it**, because it is a level
/// asset rather than a picture: baked from the level's brushes, stored in a
/// format sim registers and read beside the level document, with no renderer
/// type in it — the same reason the navigation mesh lives here. A view
/// package would have to reach back into the level format for every one of
/// those, and the renderer already reads it from here.
final class LightmapLayout {
  LightmapLayout._({
    required this.texelsPerMeter,
    required this.width,
    required this.height,
    required this.faces,
  }) : _byFace = <_FaceKey, LightmapFace>{
         for (final face in faces) _FaceKey(face.brush, face.face): face,
       };

  /// Texels along a metre of face.
  final double texelsPerMeter;

  /// Width of the atlas, in texels; at most [maxSize].
  final int width;

  /// Height of the atlas, in texels; at most [maxSize].
  final int height;

  /// Every planned face, in the order they were planned.
  final List<LightmapFace> faces;
  final Map<_FaceKey, LightmapFace> _byFace;

  /// A texel between neighbouring faces, and around the reserved corner.
  static const int padding = 1;

  /// Where the reserved texel is: the one every unplanned vertex points at.
  static const int reservedX = 0;

  /// The reserved texel's row, with [reservedX] its column.
  static const int reservedY = 0;

  /// The largest atlas this will plan. Past it the level wants a lower
  /// density, and the planner says so rather than guessing one.
  ///
  /// **A getter, not a constant**: it is what this build plans, not a limit
  /// a caller should compile in, and a later release may raise it.
  static int get maxSize => _maxSize;
  static const int _maxSize = 4096;

  /// Count of texels in the atlas: [width] times [height].
  int get texelCount => width * height;

  /// Where face [face] of brush [brush] is planned, or null for one that
  /// is not: a ramp's faces, or a brush the plan did not include.
  LightmapFace? faceOf(int brush, int face) => _byFace[_FaceKey(brush, face)];

  /// The second texture coordinate of a face's corner, where `su` and `sv`
  /// are −1 or 1 along [LightmapFace.u] and [LightmapFace.v] — the same
  /// corners `BrushGeometry` emits.
  LightmapUv uvAt(LightmapFace face, double su, double sv) => LightmapUv(
    u: (face.x + (su + 1.0) * 0.5 * face.extentU * texelsPerMeter) / width,
    v: (face.y + (sv + 1.0) * 0.5 * face.extentV * texelsPerMeter) / height,
  );

  /// The second texture coordinate of any point on [face]'s plane.
  ///
  /// [uvAt] answers for the four corners of the whole face, which is all the
  /// geometry needs while a face is whole. A breach cuts a wall into pieces
  /// whose faces are *parts* of one planned face — same plane, same axes, a
  /// smaller rectangle inside it — and a piece's corner is nowhere near the
  /// original's, so its place in the atlas has to be measured rather than
  /// counted off. Not clamped, deliberately: a point off the face is a caller
  /// with the wrong face, and reading a neighbour's texels would look like
  /// light and not like a mistake. Compare [texelOf], which clamps because the
  /// baker is walking texels it already owns.
  LightmapUv uvOfPoint(LightmapFace face, double x, double y, double z) {
    final dx = x - face.origin.x;
    final dy = y - face.origin.y;
    final dz = z - face.origin.z;
    final along = dx * face.u.x + dy * face.u.y + dz * face.u.z;
    final across = dx * face.v.x + dy * face.v.y + dz * face.v.z;
    return LightmapUv(
      u: (face.x + along * texelsPerMeter) / width,
      v: (face.y + across * texelsPerMeter) / height,
    );
  }

  /// Whether [point] lies on [face]'s plane, to within a millimetre.
  ///
  /// What tells a piece's face that survived a cut from one the cut made: the
  /// slab left beside a hole keeps the wall's outer face, and its face towards
  /// the hole is a new surface the atlas never planned and has no light for.
  bool isOnPlane(LightmapFace face, double x, double y, double z) {
    final away =
        (x - face.origin.x) * face.normal.x +
        (y - face.origin.y) * face.normal.y +
        (z - face.origin.z) * face.normal.z;
    return away.abs() <= 1e-3;
  }

  /// The centre of the reserved texel.
  LightmapUv get neutralUv =>
      LightmapUv(u: (reservedX + 0.5) / width, v: (reservedY + 0.5) / height);

  /// The texel a point on [face] falls in, clamped to the face's rectangle.
  LightmapTexel texelOf(LightmapFace face, Vector3 point) {
    final dx = point.x - face.origin.x;
    final dy = point.y - face.origin.y;
    final dz = point.z - face.origin.z;
    final along = dx * face.u.x + dy * face.u.y + dz * face.u.z;
    final across = dx * face.v.x + dy * face.v.y + dz * face.v.z;
    return LightmapTexel(
      x: (along * texelsPerMeter).floor().clamp(0, face.width - 1),
      y: (across * texelsPerMeter).floor().clamp(0, face.height - 1),
    );
  }

  /// The world position of the centre of texel `(i, j)` of [face].
  void texelCenter(LightmapFace face, int i, int j, Vector3 out) {
    final along = (i + 0.5) / texelsPerMeter;
    final across = (j + 0.5) / texelsPerMeter;
    out
      ..setFrom(face.origin)
      ..addScaled(face.u, along)
      ..addScaled(face.v, across);
  }

  /// Plans the atlas for [level] at [texelsPerMeter].
  ///
  /// Deterministic: the faces come in brush order, the packing sorts them
  /// stably, and nothing here reads anything but the level. Throws
  /// [StateError] when the level wants more than [maxSize] texels on a side,
  /// which is a level that wants a lower density.
  ///
  /// Deterministic across the sidecar as well, which is why the density is
  /// narrowed to a `float32` before anything is measured with it. `Lightmap`
  /// stores it as `float32`, and the loader re-plans from what it read: a
  /// density the baker took from `--density 0.1` and a plan made from the
  /// 0.100000001490116 that comes back are not obliged to round a face's
  /// `ceil()` the same way, and one face a texel wider re-packs every shelf
  /// under it. Narrowing here makes the two plans the same plan by
  /// construction rather than by luck, for every density anyone can type.
  static LightmapLayout plan(
    Level level, {
    double texelsPerMeter = 4.0,
    bool cullHiddenFaces = true,
    double cellSize = 8.0,
  }) {
    final density = (Float32List(1)..[0] = texelsPerMeter)[0];
    final geometry = BrushGeometry(
      cullHiddenFaces: cullHiddenFaces,
      cellSize: cellSize,
    );
    final planned = <_Planned>[
      for (final face in geometry.blockFaces(level)) _Planned(face, density),
    ];
    // Tallest first, then widest, then the level's own order, so two runs
    // over the same level pack the same way.
    planned.sort((a, b) {
      final byHeight = b.height.compareTo(a.height);
      if (byHeight != 0) return byHeight;
      final byWidth = b.width.compareTo(a.width);
      if (byWidth != 0) return byWidth;
      final byBrush = a.face.brush.compareTo(b.face.brush);
      if (byBrush != 0) return byBrush;
      return a.face.face.compareTo(b.face.face);
    });

    final area = planned.fold<int>(
      0,
      (sum, p) => sum + (p.width + padding) * (p.height + padding),
    );
    final width = _powerOfTwoAtLeast(
      math.sqrt(area * 1.2).ceil(),
    ).clamp(64, maxSize);

    // Shelves down the atlas, starting below the reserved corner.
    final faces = <LightmapFace>[];
    var shelfY = 1 + padding;
    var shelfHeight = 0;
    var cursorX = padding;
    for (final p in planned) {
      if (p.width > width - padding) {
        throw StateError(
          'a ${p.width}-texel face does not fit an atlas $width wide; lower '
          'the density',
        );
      }
      if (cursorX + p.width > width - padding) {
        shelfY += shelfHeight + padding;
        shelfHeight = 0;
        cursorX = padding;
      }
      faces.add(p.placedAt(cursorX, shelfY));
      cursorX += p.width + padding;
      shelfHeight = math.max(shelfHeight, p.height);
    }
    final used = shelfY + shelfHeight + padding;
    final height = _powerOfTwoAtLeast(used).clamp(64, maxSize);
    if (used > maxSize) {
      throw StateError(
        'the level wants $used rows of lightmap at $density texels a '
        'metre, more than $maxSize; lower the density',
      );
    }
    return LightmapLayout._(
      texelsPerMeter: density,
      width: width,
      height: height,
      faces: faces,
    );
  }

  static int _powerOfTwoAtLeast(int n) {
    var p = 1;
    while (p < n) {
      p <<= 1;
    }
    return p;
  }
}

/// Which planned face: face [face] of brush [brush], equal by value since it
/// keys [LightmapLayout]'s lookup.
final class _FaceKey {
  const _FaceKey(this.brush, this.face);

  final int brush, face;

  @override
  bool operator ==(Object other) =>
      other is _FaceKey && other.brush == brush && other.face == face;

  @override
  int get hashCode => Object.hash(brush, face);
}

/// A face measured and waiting for a place.
final class _Planned {
  _Planned(this.face, double density)
    : width = math.max(1, (face.halfU * 2.0 * density).ceil()),
      height = math.max(1, (face.halfV * 2.0 * density).ceil());

  final BrushFace face;
  final int width;
  final int height;

  LightmapFace placedAt(int x, int y) => LightmapFace(
    brush: face.brush,
    face: face.face,
    origin: Vector3(
      face.centerX - face.u.x * face.halfU - face.v.x * face.halfV,
      face.centerY - face.u.y * face.halfU - face.v.y * face.halfV,
      face.centerZ - face.u.z * face.halfU - face.v.z * face.halfV,
    ),
    u: face.u,
    v: face.v,
    normal: face.normal,
    extentU: face.halfU * 2.0,
    extentV: face.halfV * 2.0,
    x: x,
    y: y,
    width: width,
    height: height,
  );
}

/// A place in a [LightmapLayout]'s atlas as the second texture coordinate:
/// what [LightmapLayout.uvAt], [LightmapLayout.uvOfPoint] and
/// [LightmapLayout.neutralUv] answer.
final class LightmapUv {
  /// The coordinate ([u], [v]), each a fraction of the atlas.
  const LightmapUv({required this.u, required this.v});

  /// Across the atlas, a fraction of its width from 0 to 1.
  final double u;

  /// Down the atlas, a fraction of its height from 0 to 1.
  final double v;

  @override
  bool operator ==(Object other) =>
      other is LightmapUv && other.u == u && other.v == v;

  @override
  int get hashCode => Object.hash(u, v);

  @override
  String toString() => 'LightmapUv($u, $v)';
}

/// A texel of a [LightmapFace], counted from the face's own corner: what
/// [LightmapLayout.texelOf] answers.
final class LightmapTexel {
  /// The texel ([x], [y]) of a face, from its own corner.
  const LightmapTexel({required this.x, required this.y});

  /// Texels along the face's `u` axis, from 0 to its width less one.
  final int x;

  /// Texels along the face's `v` axis, from 0 to its height less one.
  final int y;

  @override
  bool operator ==(Object other) =>
      other is LightmapTexel && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'LightmapTexel($x, $y)';
}
