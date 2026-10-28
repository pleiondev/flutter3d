import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart'
    show decodePng, encodeCompressedPng;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import 'editing.dart';

/// What a stroke over the ground does.
///
/// Four of them change heights and one changes colour, and that split is
/// the shape of the rest of this file: a height is the level's own
/// ([Level.heightfield], written back into the document as one step of
/// undo), a colour is the terrain-layers material's splat map
/// ([TerrainLayerMask], a picture beside the level).
///
/// A class with constants rather than an enum, as every set in this package
/// that may grow.
final class TerrainTool {
  const TerrainTool._(this.name);

  /// Lifts the ground under the brush.
  static const TerrainTool raise = TerrainTool._('raise');

  /// Sinks it.
  static const TerrainTool lower = TerrainTool._('lower');

  /// Pulls every sample toward the mean of its neighbours: takes the edge
  /// off a cliff without moving the hill.
  static const TerrainTool smooth = TerrainTool._('smooth');

  /// Pulls every sample toward the height under the brush where the stroke
  /// began: a terrace, a road bed, a floor for a building.
  static const TerrainTool flatten = TerrainTool._('flatten');

  /// Paints one of the four layers into the splat map.
  static const TerrainTool paint = TerrainTool._('paint');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<TerrainTool> values = <TerrainTool>[
    raise,
    lower,
    smooth,
    flatten,
    paint,
  ];

  /// The value called [name], or null for one this version does not know.
  static TerrainTool? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name: what a tool server or a saved setting writes.
  final String name;

  /// Whether it changes heights rather than the splat map.
  bool get sculpts => !identical(this, paint);

  @override
  String toString() => 'TerrainTool.$name';
}

/// How big a dab is, how hard it pushes and how softly it fades.
final class TerrainBrush {
  /// A brush [radius] metres across the middle, pushing [strength] each
  /// dab, fading over the outer [falloff] of its radius.
  const TerrainBrush({
    this.radius = 4.0,
    this.strength = 0.25,
    this.falloff = 0.5,
  }) : assert(radius > 0.0, 'a brush of no size touches nothing'),
       assert(falloff >= 0.0 && falloff <= 1.0, 'falloff is a fraction');

  /// How far from the middle a dab reaches, in metres.
  final double radius;

  /// How hard one dab pushes: metres at the middle for raising and
  /// lowering, and a fraction of the way there for the others.
  final double strength;

  /// The outer fraction of [radius] a dab fades over: nought a hard edge,
  /// one a dab that fades from its very middle.
  final double falloff;

  /// How much of a dab reaches [distance] metres from its middle, from one
  /// to nought, with a smooth step across the fade so a stroke leaves no
  /// ring.
  double weightAt(double distance) {
    if (distance >= radius) return 0.0;
    final inner = radius * (1.0 - falloff);
    if (distance <= inner) return 1.0;
    final t = 1.0 - (distance - inner) / (radius - inner);
    return t * t * (3.0 - 2.0 * t);
  }

  /// The same brush with what is given changed.
  TerrainBrush copyWith({double? radius, double? strength, double? falloff}) =>
      TerrainBrush(
        radius: radius ?? this.radius,
        strength: strength ?? this.strength,
        falloff: falloff ?? this.falloff,
      );
}

/// Where a ray meets the ground.
abstract final class TerrainPicking {
  /// Where [from] pointing [along] first meets [field]'s drawn surface, or
  /// null when it never does.
  ///
  /// Marched in steps of half a cell across the part of the ray over the
  /// field and between its lowest and highest samples, then narrowed by
  /// halving: the surface is triangles ([Heightfield.heightAt]), and a step
  /// of half a cell cannot step over a peak of one sample. A flat pane's ray
  /// starts a kilometre up and a fly camera's beside a hill; clipping to the
  /// field's box first makes both cost the same.
  static Vector3? hit(Heightfield field, Vector3 from, Vector3 along) {
    var low = double.infinity, high = -double.infinity;
    for (var row = 0; row < field.rows; row++) {
      for (var column = 0; column < field.columns; column++) {
        final h = field.sample(column, row);
        low = math.min(low, h);
        high = math.max(high, h);
      }
    }
    final x0 = field.origin.x, z0 = field.origin.z;
    final span = _clip(
      from,
      along,
      Vector3(x0, low - 1e-3, z0),
      Vector3(x0 + field.width, high + 1e-3, z0 + field.depth),
    );
    if (span == null) return null;
    final (enter, leave) = span;
    double above(double t) {
      final x = from.x + along.x * t, z = from.z + along.z * t;
      return from.y + along.y * t - field.heightAt(x, z);
    }

    final step = field.cellSize * 0.5;
    var t0 = enter;
    var a0 = above(t0);
    if (a0 <= 0.0) return from + along * t0;
    while (t0 < leave) {
      final t1 = math.min(t0 + step, leave);
      final a1 = above(t1);
      if (a1 <= 0.0) {
        var lo = t0, hi = t1;
        for (var i = 0; i < 24; i++) {
          final mid = (lo + hi) / 2.0;
          if (above(mid) > 0.0) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        return from + along * hi;
      }
      t0 = t1;
      a0 = a1;
    }
    return null;
  }

  /// The part of the ray inside the box [min]–[max], as distances along it.
  static (double, double)? _clip(
    Vector3 from,
    Vector3 along,
    Vector3 min,
    Vector3 max,
  ) {
    var enter = 0.0;
    var leave = double.infinity;
    for (var axis = 0; axis < 3; axis++) {
      final d = along[axis], o = from[axis];
      if (d.abs() < 1e-12) {
        if (o < min[axis] || o > max[axis]) return null;
        continue;
      }
      final one = (min[axis] - o) / d, other = (max[axis] - o) / d;
      enter = math.max(enter, math.min(one, other));
      leave = math.min(leave, math.max(one, other));
      if (enter > leave) return null;
    }
    return (enter, leave);
  }
}

/// One stroke of sculpting: every dab from the press to the release, into a
/// working copy of the ground, written back into the document as one step.
///
/// **The working copy is what is drawn while the stroke lasts.** [field]
/// shares its samples, so a dab shows on the next frame without the level
/// being read from JSON again sixty times a second; the document changes
/// once, at [finish], and undo puts the ground back the way it was before
/// the press, as one step named for the tool.
final class TerrainStroke {
  TerrainStroke._(
    Editing editing,
    TerrainTool tool,
    TerrainBrush brush,
    Heightfield ground,
  ) : this._over(editing, tool, brush, ground, ground.copyOfSamples());

  TerrainStroke._over(
    this.editing,
    this.tool,
    this.brush,
    this._ground,
    this._samples,
  ) : field = Heightfield(
        columns: _ground.columns,
        rows: _ground.rows,
        cellSize: _ground.cellSize,
        heights: _samples,
        origin: _ground.origin,
        splatMap: _ground.splatMap,
        unknown: _ground.unknown,
      );

  /// A stroke of [tool] with [brush] over [editing]'s ground, or null when
  /// the level has no ground or [tool] paints rather than sculpts.
  static TerrainStroke? begin(
    Editing editing,
    TerrainTool tool,
    TerrainBrush brush,
  ) {
    final ground = editing.level.heightfield;
    if (ground == null || !tool.sculpts) return null;
    return TerrainStroke._(editing, tool, brush, ground);
  }

  /// The document the stroke is written into.
  final Editing editing;

  /// What the stroke does.
  final TerrainTool tool;

  /// The brush it does it with.
  final TerrainBrush brush;

  final Heightfield _ground;
  final Float32List _samples;

  /// The ground as the stroke has left it so far, sharing the working
  /// samples: what to draw while the pointer is down.
  final Heightfield field;

  /// The height the first dab landed on, which [TerrainTool.flatten] pulls
  /// toward for the rest of the stroke.
  double? _level;

  /// How many dabs changed anything: for an editor's status line, or a
  /// tool that reports what a stroke did.
  int get dabs => _dabs;
  int _dabs = 0;

  /// Dabs at ([x], [z]) in the world, [scale] times the brush's strength —
  /// a caller that dabs once a frame passes the frame's share of a second
  /// times a rate, so a slow hand and a fast one raise the same hill. True
  /// when a sample changed.
  bool dab(double x, double z, {double scale = 1.0}) {
    final cell = field.cellSize;
    final ox = field.origin.x, oz = field.origin.z;
    final c0 = math.max(0, ((x - brush.radius - ox) / cell).floor());
    final c1 = math.min(
      field.columns - 1,
      ((x + brush.radius - ox) / cell).ceil(),
    );
    final r0 = math.max(0, ((z - brush.radius - oz) / cell).floor());
    final r1 = math.min(
      field.rows - 1,
      ((z + brush.radius - oz) / cell).ceil(),
    );
    if (c0 > c1 || r0 > r1) return false;
    final level = _level ??= field.heightAt(x, z);
    final push = brush.strength * scale;
    // Smoothing reads the neighbours as they were before this dab, or the
    // order the samples are visited in would decide the shape.
    final before = identical(tool, TerrainTool.smooth)
        ? Float32List.fromList(_samples)
        : null;
    var changed = false;
    for (var row = r0; row <= r1; row++) {
      for (var column = c0; column <= c1; column++) {
        final dx = ox + column * cell - x, dz = oz + row * cell - z;
        final w = brush.weightAt(math.sqrt(dx * dx + dz * dz));
        if (w <= 0.0) continue;
        final at = row * field.columns + column;
        final h = _samples[at];
        final next = switch (tool) {
          TerrainTool.raise => h + push * w,
          TerrainTool.lower => h - push * w,
          TerrainTool.flatten => h + (level - h) * (push * w).clamp(0.0, 1.0),
          TerrainTool.smooth =>
            h + (_mean(before!, column, row) - h) * (push * w).clamp(0.0, 1.0),
          _ => h,
        };
        if (next != h) {
          _samples[at] = next;
          changed = true;
        }
      }
    }
    if (changed) _dabs++;
    return changed;
  }

  double _mean(Float32List heights, int column, int row) {
    var sum = 0.0;
    var count = 0;
    for (
      var r = math.max(0, row - 1);
      r <= math.min(field.rows - 1, row + 1);
      r++
    ) {
      for (
        var c = math.max(0, column - 1);
        c <= math.min(field.columns - 1, column + 1);
        c++
      ) {
        sum += heights[r * field.columns + c];
        count++;
      }
    }
    return sum / count;
  }

  /// What the step of undo the stroke leaves is called.
  String get says => '${tool.name} terrain';

  /// Writes the stroke into the document as one step of undo, or nothing
  /// when no dab changed anything. True when it wrote.
  ///
  /// The selection survives: only the ground changed, and the selection is
  /// held by id.
  bool finish() {
    if (_dabs == 0) return false;
    final current = editing.level.heightfield;
    if (!identical(current, _ground)) {
      // The document moved under the stroke (an undo mid-drag, a reload):
      // writing the stroke over it would put back ground nobody has.
      return false;
    }
    editing.history.remember(says);
    editing.level = withHeightfield(editing.level, field);
    return true;
  }
}

/// One stroke of paint: every dab from the press to the release, into a
/// copy of the ground's splat map, handed to the document as one step.
///
/// **The same shape as [TerrainStroke], for the same reason.** The copy
/// ([mask]) is what is drawn while the pointer is down; at [finish] it
/// becomes [Editing.terrainLayers] after the history has remembered the one
/// before, so undo takes the whole stroke back and redo puts it back. A
/// ground that names no splat map yet is given one in the same step —
/// [TerrainLayerMask.nameBeside] the level — so the picture written on save
/// is one the level points at, and undoing the first stroke takes the name
/// away with the paint.
final class TerrainPaintStroke {
  TerrainPaintStroke._(
    this.editing,
    this.layer,
    this.brush,
    this._ground,
    this._kept,
    this.mask,
  );

  /// A stroke laying [layer] (nought to three) with [brush] over
  /// [editing]'s ground, or null when the level has no ground.
  ///
  /// It paints a copy of [Editing.terrainLayers], or a mask of layer nought
  /// one texel per sample when the document has none yet.
  static TerrainPaintStroke? begin(
    Editing editing,
    int layer,
    TerrainBrush brush,
  ) {
    RangeError.checkValueInInterval(layer, 0, 3, 'layer');
    final ground = editing.level.heightfield;
    if (ground == null) return null;
    final kept = editing.terrainLayers;
    return TerrainPaintStroke._(
      editing,
      layer,
      brush,
      ground,
      kept,
      kept?.copy() ?? TerrainLayerMask(ground.columns, ground.rows),
    );
  }

  /// The document the stroke is handed to.
  final Editing editing;

  /// The layer it lays on, nought to three.
  final int layer;

  /// The brush it lays it with.
  final TerrainBrush brush;

  final Heightfield _ground;
  final TerrainLayerMask? _kept;

  /// The splat map as the stroke has left it so far: what to draw while the
  /// pointer is down, and what [finish] hands the document.
  final TerrainLayerMask mask;

  /// How many dabs changed a texel.
  int get dabs => _dabs;
  int _dabs = 0;

  /// Dabs at ([x], [z]) in the world, [scale] times the brush's strength, as
  /// [TerrainStroke.dab] does. True when a texel changed.
  bool dab(double x, double z, {double scale = 1.0}) {
    final changed = mask.paint(_ground, x, z, layer, brush, scale: scale);
    if (changed) _dabs++;
    return changed;
  }

  /// What the step of undo the stroke leaves is called.
  String get says => 'paint terrain layer $layer';

  /// Hands the stroke to the document as one step of undo, or nothing when
  /// no dab changed anything or the document moved under the stroke (an
  /// undo mid-drag, a reload). True when it did.
  bool finish() {
    if (_dabs == 0) return false;
    if (!identical(editing.level.heightfield, _ground) ||
        !identical(editing.terrainLayers, _kept)) {
      return false;
    }
    editing.history.remember(says);
    if (_ground.splatMap == null) {
      editing.level = withHeightfield(
        editing.level,
        Heightfield(
          columns: _ground.columns,
          rows: _ground.rows,
          cellSize: _ground.cellSize,
          heights: _ground.copyOfSamples(),
          origin: _ground.origin,
          splatMap: TerrainLayerMask.nameBeside(editing.path),
          unknown: _ground.unknown,
        ),
      );
    }
    editing.terrainLayers = mask;
    return true;
  }
}

/// [level] with its ground replaced by [ground], everything else as it was.
///
/// Through the document's JSON, as every whole-document change in this
/// package is, so a key this build does not know is kept.
Level withHeightfield(Level level, Heightfield? ground) {
  final json = level.toJson();
  if (ground == null) {
    json.remove('heightfield');
  } else {
    json['heightfield'] = ground.toJson();
  }
  return Level.fromJson(json);
}

/// The splat map of the terrain-layers material: four layers' weights over
/// the ground, as a picture.
///
/// **Red, green and blue are layers one, two and three; layer nought is
/// what is left.** That is how the material reads `material_layer_mask` —
/// layer nought is the ground everywhere, and each channel lays its layer
/// over it — so painting layer nought takes the other three away, and
/// painting any other takes from the rest in proportion, so the weights of
/// a texel never add up to more than the whole. Alpha is kept at 255.
///
/// **It covers the field, corner to corner**: texel (0, 0) is the field's
/// origin and the last texel its far corner, so a dab at a world position
/// lands where [Heightfield] says that position is. It is a picture beside
/// the level ([pathBeside]), not a part of the document: a level written
/// before it existed reads as it did, and the material that draws the
/// ground is the game's to choose.
final class TerrainLayerMask {
  /// A mask [width] × [height] texels of layer nought everywhere, or of
  /// [rgba] when given (`width * height * 4` bytes, copied).
  TerrainLayerMask(this.width, this.height, {Uint8List? rgba})
    : assert(width > 0 && height > 0, 'a mask of no texels covers nothing'),
      rgba = rgba == null ? _blank(width, height) : Uint8List.fromList(rgba) {
    if (this.rgba.length != width * height * 4) {
      throw ArgumentError(
        'a ${width}x$height mask is ${width * height * 4} bytes, not '
        '${this.rgba.length}',
      );
    }
  }

  /// A mask read from the PNG [bytes] a [toPng] wrote.
  factory TerrainLayerMask.fromPng(Uint8List bytes) {
    final image = decodePng(bytes);
    return TerrainLayerMask(image.width, image.height, rgba: image.rgba);
  }

  /// Texels across and down.
  final int width, height;

  /// The texels, row by row from the field's origin, four bytes each.
  final Uint8List rgba;

  static Uint8List _blank(int width, int height) {
    final bytes = Uint8List(width * height * 4);
    for (var i = 3; i < bytes.length; i += 4) {
      bytes[i] = 255;
    }
    return bytes;
  }

  /// Where the mask of the level at [levelPath] lives: beside it, named for
  /// it, `crypt.json` → `crypt.layers.png`.
  static String pathBeside(String levelPath) {
    final dot = levelPath.lastIndexOf('.');
    final slash = levelPath.lastIndexOf('/');
    final stem = dot > slash ? levelPath.substring(0, dot) : levelPath;
    return '$stem.layers.png';
  }

  /// [pathBeside]'s file name alone, `crypt.layers.png`: what a ground
  /// painted for the first time names as its `Heightfield.splatMap`, a
  /// path relative to the level.
  static String nameBeside(String levelPath) {
    final beside = pathBeside(levelPath);
    return beside.substring(beside.lastIndexOf('/') + 1);
  }

  /// Where the splat map of the level at [levelPath] with [ground] lives:
  /// the path the ground names, relative to the level's folder, or
  /// [pathBeside] for ground that names none.
  static String pathFor(String levelPath, Heightfield? ground) {
    final named = ground?.splatMap;
    if (named == null) return pathBeside(levelPath);
    if (named.startsWith('/')) return named;
    final slash = levelPath.lastIndexOf('/');
    return slash < 0 ? named : '${levelPath.substring(0, slash + 1)}$named';
  }

  /// The weight of layer [layer] (nought to three) at texel ([x], [y]),
  /// from nought to one.
  double weight(int layer, int x, int y) {
    final at = (y * width + x) * 4;
    final r = rgba[at], g = rgba[at + 1], b = rgba[at + 2];
    return switch (layer) {
      0 => (255 - r - g - b).clamp(0, 255) / 255.0,
      1 => r / 255.0,
      2 => g / 255.0,
      3 => b / 255.0,
      _ => throw RangeError.range(layer, 0, 3, 'layer'),
    };
  }

  /// Paints [layer] with [brush] at ([x], [z]) on [field], [scale] times
  /// the brush's strength. True when a texel changed.
  bool paint(
    Heightfield field,
    double x,
    double z,
    int layer,
    TerrainBrush brush, {
    double scale = 1.0,
  }) {
    RangeError.checkValueInInterval(layer, 0, 3, 'layer');
    // Metres a texel covers, each way.
    final sx = field.width / math.max(1, width - 1);
    final sz = field.depth / math.max(1, height - 1);
    final u = (x - field.origin.x) / sx, v = (z - field.origin.z) / sz;
    final x0 = math.max(0, (u - brush.radius / sx).floor());
    final x1 = math.min(width - 1, (u + brush.radius / sx).ceil());
    final y0 = math.max(0, (v - brush.radius / sz).floor());
    final y1 = math.min(height - 1, (v + brush.radius / sz).ceil());
    var changed = false;
    for (var ty = y0; ty <= y1; ty++) {
      for (var tx = x0; tx <= x1; tx++) {
        final dx = (tx - u) * sx, dz = (ty - v) * sz;
        final w =
            (brush.weightAt(math.sqrt(dx * dx + dz * dz)) *
                    brush.strength *
                    scale)
                .clamp(0.0, 1.0);
        if (w <= 0.0) continue;
        changed = _blend(tx, ty, layer, w) || changed;
      }
    }
    return changed;
  }

  /// Moves texel ([x], [y]) [amount] of the way to all [layer].
  bool _blend(int x, int y, int layer, double amount) {
    final at = (y * width + x) * 4;
    final weights = <double>[for (var c = 0; c < 3; c++) rgba[at + c] / 255.0];
    final next = <double>[
      for (var c = 0; c < 3; c++)
        weights[c] + ((c == layer - 1 ? 1.0 : 0.0) - weights[c]) * amount,
    ];
    var changed = false;
    for (var c = 0; c < 3; c++) {
      final byte = (next[c] * 255.0).round().clamp(0, 255);
      if (byte != rgba[at + c]) {
        rgba[at + c] = byte;
        changed = true;
      }
    }
    // Rounding can leave the three a byte over the whole; take it from the
    // largest, which is the one a person is painting toward.
    final over = rgba[at] + rgba[at + 1] + rgba[at + 2] - 255;
    if (over > 0) {
      var largest = 0;
      for (var c = 1; c < 3; c++) {
        if (rgba[at + c] > rgba[at + largest]) largest = c;
      }
      rgba[at + largest] -= over;
    }
    return changed;
  }

  /// The mask as PNG bytes, for writing beside the level.
  Uint8List toPng() => encodeCompressedPng(width, height, rgba);

  /// A copy, for keeping the mask as it was before a stroke.
  TerrainLayerMask copy() => TerrainLayerMask(width, height, rgba: rgba);
}
