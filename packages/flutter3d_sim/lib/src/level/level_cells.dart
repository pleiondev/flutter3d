/// A level cut along a [WorldCellGrid] into what is everywhere and what stands
/// in each cell: the documents a streamed world loads and unloads.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LightType, WorldPosition;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show FormatDocument, FormatSpec;

import 'cell_grid.dart';
import 'heightfield.dart';
import 'level.dart';

/// [shared], the part of a level that is everywhere, and [cells], a level
/// of its own for each cell something stands in.
///
/// **What goes where.** An entity goes to the cell its position is in, a
/// point, spot or area light to the cell it shines from, and a brush to the
/// cell its middle is in. What has no place, or more than one cell's worth
/// of it, is shared: a directional light, a brush wider or deeper than a
/// cell (a floor slab under the whole map would otherwise vanish with the
/// cell its middle happens to be in), the ground ([Level.heightfield]), and
/// every level-wide setting — the fog, the world, the music, the render
/// settings, the recipes, the geographic origin.
///
/// **A cell stands on its own.** Each cell's level carries the materials,
/// the prefabs and the behaviours the whole level has, so it validates and
/// builds alone; it changes nothing level-wide (no fog, no world), so
/// loading it over the shared part changes only what stands in it. It is
/// named `<level>@<cell>` ([CellKey.name]), the name a file of it can take.
///
/// **Cut and joined without loss.** [join] puts the parts back into the
/// level they were cut from, every item in its document order: what an
/// editor that edits a world cell by cell saves.
///
/// **The ground streams too, when asked.** With `streamGround` the
/// heightfield is cut along the grid as well: each cell's level carries
/// the samples under it ([Heightfield.region]), sharing its border samples
/// with its neighbours so the pieces meet without a gap, and [shared]
/// keeps none. A world whose ground runs past what fits in memory unloads
/// it with the cells; [join] lays the pieces back into one field.
final class LevelCells {
  LevelCells._(
    this.grid,
    this.shared,
    this.cells,
    this._placed,
    this._order, {
    required this.streamsGround,
  });

  /// [level] cut along [grid], the ground in [shared] unless
  /// [streamGround] cuts it along the grid too.
  factory LevelCells.split(
    Level level,
    WorldCellGrid grid, {
    bool streamGround = false,
  }) {
    // Ids are unique within a kind, not across kinds, so each is filed under
    // its kind.
    final order = <String, int>{};
    final placed = <String, CellKey>{};
    final brushes = <CellKey, List<Brush>>{};
    final lights = <CellKey, List<LevelLight>>{};
    final entities = <CellKey, List<EntityDef>>{};
    final sharedBrushes = <Brush>[];
    final sharedLights = <LevelLight>[];

    for (final (index, brush) in level.brushes.indexed) {
      order[_brushKey(brush)] = index;
      if (brush.size.x > grid.size ||
          brush.size.z > grid.size ||
          (grid.layered && brush.size.y > grid.size)) {
        sharedBrushes.add(brush);
      } else {
        (brushes[grid.cellOf(brush.center)] ??= <Brush>[]).add(brush);
      }
    }
    for (final (index, light) in level.lights.indexed) {
      order[_lightKey(light)] = index;
      if (light.type.base == LightType.directional) {
        sharedLights.add(light);
      } else {
        (lights[grid.cellOf(light.position)] ??= <LevelLight>[]).add(light);
      }
    }
    for (final (index, entity) in level.entities.indexed) {
      order[_entityKey(entity)] = index;
      final cell = grid.cellOf(entity.position);
      placed[entity.id] = cell;
      (entities[cell] ??= <EntityDef>[]).add(entity);
    }

    final ground = streamGround && level.heightfield != null
        ? _cutGround(level.heightfield!, grid)
        : const <CellKey, Heightfield>{};

    final keys = <CellKey>{
      ...brushes.keys,
      ...lights.keys,
      ...entities.keys,
      ...ground.keys,
    }.toList()..sort();
    return LevelCells._(
      grid,
      Level(
        name: level.name,
        brushes: sharedBrushes,
        lights: sharedLights,
        materials: level.materials,
        heightfield: ground.isEmpty ? level.heightfield : null,
        fogColor: level.fogColor,
        fogDensity: level.fogDensity,
        world: level.world,
        music: level.music,
        next: level.next,
        recipes: level.recipes,
        behaviors: level.behaviors,
        prefabs: level.prefabs,
        renderSettings: level.renderSettings,
        geoOrigin: level.geoOrigin,
        source: level.unknown,
      ),
      Map<CellKey, Level>.unmodifiable(<CellKey, Level>{
        for (final key in keys)
          key: Level(
            name: '${level.name}@${key.name}',
            brushes: brushes[key],
            lights: lights[key],
            entities: entities[key],
            materials: level.materials,
            heightfield: ground[key],
            behaviors: level.behaviors,
            prefabs: level.prefabs,
          ),
      }),
      placed,
      order,
      streamsGround: ground.isNotEmpty,
    );
  }

  /// [field] cut along [grid]: for each cell over it, the samples from the
  /// last at or before its near edge to the first at or past its far one.
  static Map<CellKey, Heightfield> _cutGround(
    Heightfield field,
    WorldCellGrid grid,
  ) {
    final low = grid.cellOf(field.origin);
    final high = grid.cellOf(
      field.origin.translated(field.width, 0, field.depth),
    );
    final cell = field.cellSize;
    final pieces = <CellKey, Heightfield>{};
    for (var x = low.x; x <= high.x; x++) {
      for (var z = low.z; z <= high.z; z++) {
        final key = CellKey(x, z, y: low.y);
        final corner = grid.cornerOf(key);
        final fromX = (corner.x - field.origin.x) / cell;
        final fromZ = (corner.z - field.origin.z) / cell;
        final c0 = math.max(0, fromX.floor());
        final r0 = math.max(0, fromZ.floor());
        final c1 = math.min(
          field.columns - 1,
          (fromX + grid.size / cell).ceil(),
        );
        final r1 = math.min(field.rows - 1, (fromZ + grid.size / cell).ceil());
        // A cell that only touches the field's far edge has no ground of
        // its own: its neighbour already holds that last row of samples.
        if (c1 - c0 < 1 || r1 - r0 < 1) continue;
        pieces[key] = field.region(c0, r0, c1 - c0 + 1, r1 - r0 + 1);
      }
    }
    return pieces;
  }

  /// [pieces] laid back into one field, each where its corner says.
  static Heightfield _joinGround(List<Heightfield> pieces) {
    final cell = pieces.first.cellSize;
    var minX = double.infinity;
    var minZ = double.infinity;
    for (final piece in pieces) {
      if (piece.cellSize != cell) {
        throw LevelFormatException(
          'the cells\' ground pieces are ${piece.cellSize} m and $cell m '
          'apart; pieces of one field share a sample spacing',
        );
      }
      minX = math.min(minX, piece.origin.x);
      minZ = math.min(minZ, piece.origin.z);
    }
    int columnOf(Heightfield piece) => ((piece.origin.x - minX) / cell).round();
    int rowOf(Heightfield piece) => ((piece.origin.z - minZ) / cell).round();
    var columns = 0;
    var rows = 0;
    for (final piece in pieces) {
      columns = math.max(columns, columnOf(piece) + piece.columns);
      rows = math.max(rows, rowOf(piece) + piece.rows);
    }
    final heights = Float32List(columns * rows);
    for (final piece in pieces) {
      final c0 = columnOf(piece);
      final r0 = rowOf(piece);
      for (var r = 0; r < piece.rows; r++) {
        for (var c = 0; c < piece.columns; c++) {
          heights[(r0 + r) * columns + c0 + c] = piece.sample(c, r);
        }
      }
    }
    return Heightfield(
      columns: columns,
      rows: rows,
      cellSize: cell,
      heights: heights,
      origin: WorldPosition(minX, pieces.first.origin.y, minZ),
      splatMap: pieces.first.splatMap,
      unknown: pieces.first.unknown,
    );
  }

  /// The grid the level was cut along.
  final WorldCellGrid grid;

  /// What is everywhere: the level-wide settings and what has no single
  /// cell, under the level's own name.
  final Level shared;

  /// A level for each cell something stands in, in key order. A cell with
  /// nothing in it has no entry.
  final Map<CellKey, Level> cells;

  /// Whether the ground was cut along the grid into [cells] rather than
  /// kept whole in [shared].
  final bool streamsGround;

  /// What a build step writes beside the parts' files, saying which they
  /// are and how they were cut.
  LevelCellManifest get manifest => LevelCellManifest(
    level: shared.name,
    grid: grid,
    cells: cells.keys.toList(),
    streamsGround: streamsGround,
  );

  /// Where each entity went, by id.
  final Map<String, CellKey> _placed;

  /// Each item's place in the level's document, by [_brushKey],
  /// [_lightKey] and [_entityKey].
  final Map<String, int> _order;

  static String _brushKey(Brush brush) => 'brush:${brush.id}';
  static String _lightKey(LevelLight light) => 'light:${light.id}';
  static String _entityKey(EntityDef entity) => 'entity:${entity.id}';

  /// The cell the entity [id] stands in, or null for an id the level does
  /// not have: where a quest's giver is, before its cell has loaded.
  CellKey? cellOfEntity(String id) => _placed[id];

  /// The level these parts were cut from: [shared] with every cell's
  /// brushes, lights and entities put back in their document order. An item
  /// added to a part after the split goes after the ones the level had, in
  /// the order of the parts.
  Level join() {
    List<T> merged<T>(
      List<T> own,
      Iterable<List<T>> ofCells,
      String Function(T) key,
    ) {
      final all = <T>[...own, for (final list in ofCells) ...list];
      // Ranked by the document, then by the order of the parts: a sort with
      // the index as the tie-break, since `List.sort` is not stable.
      final ranked =
          <(int, int, T)>[
            for (final (index, item) in all.indexed)
              (_order[key(item)] ?? _order.length, index, item),
          ]..sort((a, b) {
            final byDocument = a.$1.compareTo(b.$1);
            return byDocument != 0 ? byDocument : a.$2.compareTo(b.$2);
          });
      return <T>[for (final (_, _, item) in ranked) item];
    }

    return Level(
      name: shared.name,
      brushes: merged(
        shared.brushes,
        cells.values.map((Level cell) => cell.brushes),
        _brushKey,
      ),
      lights: merged(
        shared.lights,
        cells.values.map((Level cell) => cell.lights),
        _lightKey,
      ),
      entities: merged(
        shared.entities,
        cells.values.map((Level cell) => cell.entities),
        _entityKey,
      ),
      materials: shared.materials,
      heightfield: switch (<Heightfield>[
        for (final cell in cells.values) ?cell.heightfield,
      ]) {
        final pieces when pieces.isNotEmpty => _joinGround(pieces),
        _ => shared.heightfield,
      },
      fogColor: shared.fogColor,
      fogDensity: shared.fogDensity,
      world: shared.world,
      music: shared.music,
      next: shared.next,
      recipes: shared.recipes,
      behaviors: shared.behaviors,
      prefabs: shared.prefabs,
      renderSettings: shared.renderSettings,
      geoOrigin: shared.geoOrigin,
      source: shared.unknown,
    );
  }

  @override
  String toString() => 'LevelCells(${shared.name}: ${cells.length} cells)';
}

/// Which files a level split into cells was written as, and how it was
/// cut: what a build step writes beside them as `<level>.cells.json` and a
/// streamed world reads first.
///
/// **Names, not paths.** The shared part is `<level>.json` ([sharedFile])
/// and each cell `<level>@<cell>.json` ([fileOf]), the names
/// [LevelCells] already gives its levels, beside the manifest wherever it
/// was put; the reader joins them to its own folder or asset prefix.
///
/// **A format of the engine's**, `f3d.levelCells` ([format]), in the
/// envelope every document carries. A key this reader does not take, at
/// the top or inside `grid`, is kept ([unknown], [gridUnknown]) and written
/// back after the ones it does, so a tool of this version that rewrites a
/// later version's manifest loses nothing.
final class LevelCellManifest extends FormatDocument {
  /// The parts of [level] cut along [grid]: [cells], each a file of its
  /// own, the ground among them when [streamsGround].
  LevelCellManifest({
    required this.level,
    required this.grid,
    required List<CellKey> cells,
    this.streamsGround = false,
    super.unknown,
    Map<String, Object?> gridUnknown = const <String, Object?>{},
  }) : cells = List<CellKey>.unmodifiable(cells),
       gridUnknown = Map<String, Object?>.unmodifiable(gridUnknown);

  /// The manifest [json] holds; a [LevelFormatException] for anything
  /// else.
  ///
  /// The envelope is checked first: another format's document, or a
  /// manifest from a newer build, is refused with both version numbers.
  factory LevelCellManifest.fromJson(Map<String, Object?> json) {
    final document = format.read(json, refuse: LevelFormatException.new);
    final level = document['level'];
    final grid = document['grid'];
    final cells = document['cells'];
    if (level is! String ||
        grid is! Map<String, Object?> ||
        cells is! List<Object?>) {
      throw const LevelFormatException(
        'a cell manifest is {"level", "grid", "cells"} in its envelope',
      );
    }
    final size = grid['size'];
    final origin = grid['origin'];
    if (size is! num ||
        (origin != null &&
            (origin is! List<Object?> ||
                origin.length != 3 ||
                origin.any((Object? v) => v is! num)))) {
      throw const LevelFormatException(
        'a cell manifest\'s grid is {"size": metres, "origin": [x, y, z]}',
      );
    }
    final at = origin as List<Object?>?;
    return LevelCellManifest(
      level: level,
      grid: WorldCellGrid(
        size.toDouble(),
        origin: at == null
            ? WorldPosition.origin
            : WorldPosition(
                (at[0]! as num).toDouble(),
                (at[1]! as num).toDouble(),
                (at[2]! as num).toDouble(),
              ),
        layered: grid['layered'] == true,
      ),
      cells: <CellKey>[
        for (final name in cells)
          if (name is String)
            CellKey.tryParse(name) ??
                (throw LevelFormatException('"$name" is not a cell\'s name'))
          else
            throw LevelFormatException('a cell is named by text, not $name'),
      ],
      streamsGround: document['streamsGround'] == true,
      unknown: FormatDocument.unknownIn(document, known: _known, spec: format),
      gridUnknown: FormatDocument.nestedUnknownIn(grid, known: _gridKnown),
    );
  }

  /// Bumped when an existing field changes meaning.
  static const int formatVersion = 1;

  /// The manifest as a format: `f3d.levelCells`, a file named
  /// `<level>.cells.json` beside the parts it names.
  static const FormatSpec format = FormatSpec(
    id: 'f3d.levelCells',
    version: formatVersion,
    suffixes: <String>['.cells.json'],
    fixture: 'test/fixtures/v<N>/world.cells.json',
  );

  /// The keys this reader takes; anything else is kept in [unknown].
  static const Set<String> _known = <String>{
    'level',
    'grid',
    'cells',
    'streamsGround',
  };

  /// The keys of `grid` this reader takes; anything else is kept in
  /// [gridUnknown].
  static const Set<String> _gridKnown = <String>{'size', 'origin', 'layered'};

  @override
  FormatSpec get spec => format;

  /// The keys of `grid` this reader did not understand, as they were.
  final Map<String, Object?> gridUnknown;

  /// The level's name, which every file is named from.
  final String level;

  /// The grid the level was cut along.
  final WorldCellGrid grid;

  /// The cells that have a file, in key order.
  final List<CellKey> cells;

  /// Whether the ground is in the cells' files rather than the shared one.
  final bool streamsGround;

  /// The file of the part that is everywhere.
  String get sharedFile => '$level.json';

  /// The file of [cell]'s part.
  String fileOf(CellKey cell) => '$level@${cell.name}.json';

  /// The manifest's own file, beside the parts.
  String get file => '$level.cells.json';

  /// The manifest as its file holds it, in its envelope, with the keys it
  /// did not understand after its own.
  Map<String, Object?> toJson() => write(<String, Object?>{
    'level': level,
    'grid': FormatDocument.writeNested(<String, Object?>{
      'size': grid.size,
      if (grid.origin != WorldPosition.origin)
        'origin': <double>[grid.origin.x, grid.origin.y, grid.origin.z],
      if (grid.layered) 'layered': true,
    }, gridUnknown),
    if (streamsGround) 'streamsGround': true,
    'cells': <String>[for (final cell in cells) cell.name],
  });
}
