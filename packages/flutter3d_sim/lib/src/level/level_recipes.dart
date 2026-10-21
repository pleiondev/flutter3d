import 'dart:math' as math;

import '../save/game_random.dart';
import 'json_reader.dart';
import 'level.dart';

/// A piece of a level written down as the instruction that builds it.
///
/// `{"kind": "room", "seed": 7, "params": {...}}` in a document's `recipes`
/// list. **A recipe is not expanded when the document is read**: [Level]
/// keeps it as it was written, so an editor that opens and saves the level
/// writes the recipe back rather than the forty brushes it stands for. The
/// brushes appear where a level is *used* — the loader, the validator, the
/// collision world and the visibility bake all call [expandRecipes] — and they
/// are the same brushes every time, because everything a kit decides by chance
/// it decides with [GameRandom] seeded from [seed].
final class LevelRecipe {
  /// A recipe for kit [kind], seed nought and no params unless given.
  const LevelRecipe({
    required this.kind,
    this.seed = 0,
    this.params = const <String, Object?>{},
  });

  /// Reads a recipe row. Throws a [LevelFormatException] for a missing
  /// `kind` or `params` that are not an object; the kind is not checked
  /// against [levelKits] until [expandRecipes].
  factory LevelRecipe.fromJson(Map<String, Object?> json) {
    final kind = json.textOrNull('kind');
    if (kind == null) {
      throw const LevelFormatException('a recipe has no "kind"');
    }
    final params = json['params'];
    return LevelRecipe(
      kind: kind,
      seed: json.integerOrNull('seed') ?? 0,
      params: switch (params) {
        null => const <String, Object?>{},
        final Map<String, Object?> map => map,
        _ => throw LevelFormatException(
          'recipe "$kind" has params that are not an object',
        ),
      },
    );
  }

  /// Which kit builds it: one of [levelKits]' keys.
  final String kind;

  /// What the kit's chances are drawn from. Same seed, same brushes.
  final int seed;

  /// The kit's own settings. See each kit for what it reads.
  final Map<String, Object?> params;

  /// The recipe row as written, `params` left out when empty.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind,
    'seed': seed,
    if (params.isNotEmpty) 'params': params,
  };
}

/// A kit: reads a recipe's params and draws into a sketch.
typedef LevelKit = void Function(LevelSketch sketch, LevelRecipe recipe);

/// The kits a document's `recipes` may name.
///
/// Three, all of which take a seed, and none of which knows a genre:
///
///  * `room` — floor, ceiling and four walls with doors cut in them, and
///    [RoomKit]'s optional `clutter` placed by the seed;
///  * `corridor` — a straight passage, with the same `clutter`;
///  * `scatter` — `count` copies of an entity or a brush, placed by the seed
///    on the floor of a box, no two closer than `spacing`.
const Map<String, LevelKit> levelKits = <String, LevelKit>{
  'room': RoomKit.build,
  'corridor': CorridorKit.build,
  'scatter': ScatterKit.build,
};

/// [level] with every recipe turned into the rows it stands for.
///
/// The brushes, entities and lights a recipe draws are appended after the
/// document's own, recipe by recipe in the order they are listed, and the
/// returned level has no recipes left — expanding it again changes nothing.
/// A level with no recipes comes back as itself.
///
/// **Prefab instances are expanded too**, after the recipes so a `scatter`
/// of instances expands like any instance — see [expandPrefabs]. Everything
/// that uses a level already calls this, so this is where a template's edit
/// reaches the game. A level with neither recipes nor instances is still the
/// very level it was given.
///
/// Throws [LevelFormatException] naming the recipe for a kind nobody knows or
/// params a kit cannot read, and for a prefab that is missing or contains
/// itself. The validator turns that into an error; the loader lets it
/// through, for the same reason it refuses any broken level.
Level expandRecipes(Level level) => expandPrefabs(_recipesExpanded(level));

Level _recipesExpanded(Level level) {
  if (level.recipes.isEmpty) return level;
  final sketch = LevelSketch();
  for (var index = 0; index < level.recipes.length; index++) {
    final recipe = level.recipes[index];
    final kit =
        levelKits[recipe.kind] ??
        (throw LevelFormatException(
          'recipe ${index + 1} is a "${recipe.kind}", and the kits are '
          '${levelKits.keys.join(', ')}',
        ));
    try {
      kit(sketch, recipe);
    } on LevelFormatException catch (e, stackTrace) {
      Error.throwWithStackTrace(
        LevelFormatException(
          'recipe ${index + 1} (${recipe.kind}): ${e.message}',
        ),
        stackTrace,
      );
    } on TypeError catch (e, stackTrace) {
      // A param of the wrong JSON type reaches a cast inside a kit. Named
      // like every other refusal of a document, rather than a stack trace.
      Error.throwWithStackTrace(
        LevelFormatException(
          'recipe ${index + 1} (${recipe.kind}): a param has the wrong type: $e',
        ),
        stackTrace,
      );
    }
  }
  return Level(
    name: level.name,
    brushes: <Brush>[...level.brushes, ...sketch.brushes.map(Brush.fromJson)],
    entities: <EntityDef>[
      ...level.entities,
      ...sketch.entities.map(EntityDef.fromJson),
    ],
    lights: <LevelLight>[
      ...level.lights,
      ...sketch.lights.map(LevelLight.fromJson),
    ],
    materials: level.materials,
    heightfield: level.heightfield,
    fogColor: level.fogColor,
    fogDensity: level.fogDensity,
    world: level.world,
    music: level.music,
    next: level.next,
    prefabs: level.prefabs,
    renderSettings: level.renderSettings,
    geoOrigin: level.geoOrigin,
    source: <String, Object?>{...level.toJson()}..remove('recipes'),
  );
}

// MARK: - The kits

/// A room, as a recipe.
///
/// Params, all optional but `size`:
///
///  * `at` — the middle of the floor, `[x, y, z]`; y is the floor's height.
///  * `size` — the inside, `[width, height, depth]`.
///  * `doors` — `[{side, offset, width, height, sill}]`, side one of `north`
///    (−Z), `south`, `east`, `west`; offset along the wall from its middle.
///  * `materials` — `{floor, wall, ceiling}`, the names the brushes use.
///  * `roofed` — false leaves the ceiling off. `probes` — false places none.
///  * `clutter` — `{count, size, material, margin}`: boxes the seed places on
///    the floor, clear of the walls by `margin` and of every doorway's
///    approach, and not on top of each other.
abstract final class RoomKit {
  /// Draws [recipe]'s room and its clutter into [sketch]. Throws a
  /// [LevelFormatException] for a missing `size` or a param it cannot
  /// read.
  static void build(LevelSketch sketch, LevelRecipe recipe) {
    final p = recipe.params;
    final at = _vector(p, 'at', const <double>[0.0, 0.0, 0.0]);
    final size = _vector(p, 'size', null);
    final materials = _materials(p);
    final doors = _doors(p);
    sketch.room(
      at,
      size,
      height: size[1],
      base: at[1],
      floor: materials.floor,
      wall: materials.wall,
      ceiling: materials.ceiling,
      doors: doors,
      ceilinged: _flag(p, 'roofed', fallback: true),
      probe: _flag(p, 'probes', fallback: true),
    );
    _clutter(
      sketch,
      recipe,
      floor: at[1],
      x: _Span(at[0] - size[0] / 2.0, at[0] + size[0] / 2.0),
      z: _Span(at[2] - size[2] / 2.0, at[2] + size[2] / 2.0),
      lanes: <_Rect>[
        for (final door in doors) _lane(door, at[0], at[2], size[0], size[2]),
      ],
    );
  }
}

/// A corridor, as a recipe.
///
/// Params: `from` and `to` (`[x, y, z]`, along one axis; the lower y is the
/// floor), `width` (3), `height` (3), `doors`, `materials` and `clutter` as
/// [RoomKit] reads them. Clutter keeps to the walls and leaves the middle
/// third of the width open, since a corridor blocked across is a wall.
abstract final class CorridorKit {
  /// Draws [recipe]'s corridor and its clutter into [sketch]. Throws a
  /// [LevelFormatException] for a missing `from` or `to`, or a param it
  /// cannot read.
  static void build(LevelSketch sketch, LevelRecipe recipe) {
    final p = recipe.params;
    final from = _vector(p, 'from', null);
    final to = _vector(p, 'to', null);
    final width = _number(p, 'width', 3.0);
    final materials = _materials(p);
    final base = math.min(from[1], to[1]);
    sketch.corridor(
      from,
      to,
      width: width,
      height: _number(p, 'height', 3.0),
      base: base,
      floor: materials.floor,
      wall: materials.wall,
      ceiling: materials.ceiling,
      doors: _doors(p),
    );
    final alongX = (from[0] - to[0]).abs() > 1e-6;
    final along = alongX
        ? _Span(math.min(from[0], to[0]), math.max(from[0], to[0]))
        : _Span(math.min(from[2], to[2]), math.max(from[2], to[2]));
    final across = alongX ? from[2] : from[0];
    final open = _Span(across - width / 6.0, across + width / 6.0);
    final wide = _Span(across - width / 2.0, across + width / 2.0);
    _clutter(
      sketch,
      recipe,
      floor: base,
      x: alongX ? along : wide,
      z: alongX ? wide : along,
      lanes: <_Rect>[
        alongX
            ? _Rect(x0: along.lo, x1: along.hi, z0: open.lo, z1: open.hi)
            : _Rect(x0: open.lo, x1: open.hi, z0: along.lo, z1: along.hi),
      ],
    );
  }
}

/// Copies of one thing, spread by the seed.
///
/// Params:
///
///  * `at`, `size` — the box to fill, centre and extent; things stand on its
///    floor, `at.y - size.y / 2`.
///  * `count` — how many. Fewer come out when the box cannot hold that many at
///    `spacing` (default 1) apart; the seed decides which fit, every time.
///  * `entity` — a row to copy, `type` and all; `at` is filled in, a `name`
///    gets ` 1`, ` 2`… appended so every copy has its own, and `turn: true`
///    gives each a yaw of its own.
///  * or `brush` — `{size, material, …}`, placed with its base on the floor.
abstract final class ScatterKit {
  /// Draws [recipe]'s copies into [sketch]. Throws a [LevelFormatException]
  /// unless exactly one of `entity` and `brush` is given, or for a missing
  /// `at` or `size`.
  static void build(LevelSketch sketch, LevelRecipe recipe) {
    final p = recipe.params;
    final at = _vector(p, 'at', null);
    final size = _vector(p, 'size', null);
    final count = (p['count'] as num? ?? 1).toInt();
    final spacing = _number(p, 'spacing', 1.0);
    final entity = p['entity'] as Map<String, Object?>?;
    final brush = p['brush'] as Map<String, Object?>?;
    if ((entity == null) == (brush == null)) {
      throw const LevelFormatException(
        'a scatter copies exactly one of "entity" or "brush"',
      );
    }
    final random = GameRandom(recipe.seed);
    final floor = at[1] - size[1] / 2.0;
    final footprint = brush == null
        ? const <double>[0.0, 0.0, 0.0]
        : _vector(brush, 'size', null);
    final points = _spread(
      random,
      count: count,
      spacing: spacing,
      x: _Span(
        at[0] - size[0] / 2.0 + footprint[0] / 2.0,
        at[0] + size[0] / 2.0 - footprint[0] / 2.0,
      ),
      z: _Span(
        at[2] - size[2] / 2.0 + footprint[2] / 2.0,
        at[2] + size[2] / 2.0 - footprint[2] / 2.0,
      ),
      footprint: _Spot(footprint[0], footprint[2]),
    );
    for (var index = 0; index < points.length; index++) {
      final _Spot(:x, :z) = points[index];
      if (entity != null) {
        final name = entity['name'];
        final turn = entity['turn'] == true;
        sketch.entities.add(<String, Object?>{
          for (final entry in entity.entries)
            if (entry.key != 'turn') entry.key: entry.value,
          'at': roundedVector(<num>[x, floor, z]),
          if (name is String) 'name': '$name ${index + 1}',
          if (turn) 'yaw': roundDecimal(random.nextDouble() * 2.0 * math.pi, 4),
        });
      } else {
        sketch.brushes.add(<String, Object?>{
          for (final entry in brush!.entries) entry.key: entry.value,
          'at': roundedVector(<num>[x, floor + footprint[1] / 2.0, z]),
          'size': roundedVector(footprint),
          'material': brush['material'] as String? ?? 'stone',
        });
      }
    }
  }
}

// MARK: - What the kits share

/// A rectangle on the floor, metres: from [x0] to [x1] along x and from
/// [z0] to [z1] along z.
final class _Rect {
  const _Rect({
    required this.x0,
    required this.x1,
    required this.z0,
    required this.z1,
  });

  final double x0, x1, z0, z1;
}

/// A stretch of one floor axis, from [lo] to [hi], metres.
final class _Span {
  const _Span(this.lo, this.hi);

  final double lo, hi;
}

/// A point on the floor, or a footprint's extents, [x] and [z] in metres.
final class _Spot {
  const _Spot(this.x, this.z);

  final double x, z;
}

/// The material names a kit's floor, walls and ceiling use.
final class _Materials {
  const _Materials({
    required this.floor,
    required this.wall,
    required this.ceiling,
  });

  final String floor, wall, ceiling;
}

bool _overlaps(_Rect a, _Rect b) =>
    a.x0 < b.x1 && a.x1 > b.x0 && a.z0 < b.z1 && a.z1 > b.z0;

/// Where a doorway's approach runs: the opening, carried two metres into the
/// room so nothing the seed places stands in front of it.
_Rect _lane(RoomDoor door, double cx, double cz, double w, double d) {
  const reach = 2.0;
  final half = door.width / 2.0;
  return switch (door.side) {
    'north' => _Rect(
      x0: cx + door.offset - half,
      x1: cx + door.offset + half,
      z0: cz - d / 2.0,
      z1: cz - d / 2.0 + reach,
    ),
    'south' => _Rect(
      x0: cx + door.offset - half,
      x1: cx + door.offset + half,
      z0: cz + d / 2.0 - reach,
      z1: cz + d / 2.0,
    ),
    'east' => _Rect(
      x0: cx + w / 2.0 - reach,
      x1: cx + w / 2.0,
      z0: cz + door.offset - half,
      z1: cz + door.offset + half,
    ),
    _ => _Rect(
      x0: cx - w / 2.0,
      x1: cx - w / 2.0 + reach,
      z0: cz + door.offset - half,
      z1: cz + door.offset + half,
    ),
  };
}

/// Boxes the seed places on a floor between [x] and [z], clear of [lanes].
void _clutter(
  LevelSketch sketch,
  LevelRecipe recipe, {
  required double floor,
  required _Span x,
  required _Span z,
  required List<_Rect> lanes,
}) {
  final clutter = recipe.params['clutter'];
  if (clutter == null) return;
  final spec = clutter as Map<String, Object?>;
  final size = _vector(spec, 'size', const <double>[1.0, 1.0, 1.0]);
  final margin = _number(spec, 'margin', 1.0);
  final points = _spread(
    GameRandom(recipe.seed),
    count: (spec['count'] as num? ?? 1).toInt(),
    spacing: math.max(size[0], size[2]) * 1.5,
    x: _Span(x.lo + margin + size[0] / 2.0, x.hi - margin - size[0] / 2.0),
    z: _Span(z.lo + margin + size[2] / 2.0, z.hi - margin - size[2] / 2.0),
    footprint: _Spot(size[0], size[2]),
    avoid: lanes,
  );
  for (final _Spot(x: px, z: pz) in points) {
    sketch.box(
      <num>[px, floor + size[1] / 2.0, pz],
      size,
      spec['material'] as String? ?? 'stone',
    );
  }
}

/// Up to [count] points between [x] and [z], at least [spacing] apart, whose
/// [footprint] touches nothing in [avoid] — drawn from [random] by rejection,
/// with a bounded number of tries so a box too small for the count gives back
/// fewer rather than hanging.
List<_Spot> _spread(
  GameRandom random, {
  required int count,
  required double spacing,
  required _Span x,
  required _Span z,
  required _Spot footprint,
  List<_Rect> avoid = const <_Rect>[],
}) {
  final out = <_Spot>[];
  if (count <= 0 || x.hi < x.lo || z.hi < z.lo) return out;
  for (var tries = 0; tries < count * 32 && out.length < count; tries++) {
    final px = x.lo + random.nextDouble() * (x.hi - x.lo);
    final pz = z.lo + random.nextDouble() * (z.hi - z.lo);
    final box = _Rect(
      x0: px - footprint.x / 2.0,
      x1: px + footprint.x / 2.0,
      z0: pz - footprint.z / 2.0,
      z1: pz + footprint.z / 2.0,
    );
    if (avoid.any((_Rect lane) => _overlaps(box, lane))) continue;
    final crowded = out.any(
      (_Spot q) =>
          (q.x - px) * (q.x - px) + (q.z - pz) * (q.z - pz) < spacing * spacing,
    );
    if (!crowded) out.add(_Spot(px, pz));
  }
  return out;
}

List<double> _vector(
  Map<String, Object?> params,
  String key,
  List<double>? fallback,
) {
  final value = params[key];
  if (value == null) {
    return fallback ??
        (throw LevelFormatException('"$key" is required, as [x, y, z]'));
  }
  if (value is! List || value.length != 3 || value.any((v) => v is! num)) {
    throw LevelFormatException('"$key" is $value, not [x, y, z]');
  }
  return <double>[for (final v in value) (v as num).toDouble()];
}

double _number(Map<String, Object?> params, String key, double fallback) =>
    switch (params[key]) {
      null => fallback,
      final num value => value.toDouble(),
      final other => throw LevelFormatException(
        '"$key" is $other, not a number',
      ),
    };

bool _flag(Map<String, Object?> params, String key, {required bool fallback}) =>
    switch (params[key]) {
      null => fallback,
      final bool value => value,
      final other => throw LevelFormatException(
        '"$key" is $other, not true or false',
      ),
    };

_Materials _materials(Map<String, Object?> params) {
  final named =
      (params['materials'] as Map<String, Object?>?) ??
      const <String, Object?>{};
  return _Materials(
    floor: named['floor'] as String? ?? 'floor',
    wall: named['wall'] as String? ?? 'wall',
    ceiling: named['ceiling'] as String? ?? 'ceiling',
  );
}

List<RoomDoor> _doors(Map<String, Object?> params) => <RoomDoor>[
  for (final door in (params['doors'] as List<Object?>?) ?? const <Object?>[])
    switch (door) {
      final Map<String, Object?> d => RoomDoor(
        side:
            d['side'] as String? ??
            (throw const LevelFormatException('a door has no "side"')),
        offset: _number(d, 'offset', 0.0),
        width: _number(d, 'width', 2.0),
        height: _number(d, 'height', 3.0),
        sill: (d['sill'] as num?)?.toDouble(),
      ),
      _ => throw LevelFormatException('a door is $door, not an object'),
    },
];
