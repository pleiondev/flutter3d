/// A level cut along a [WorldCellGrid] into what is everywhere and what stands
/// in each cell: the documents a streamed world loads and unloads.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;

import 'cell_grid.dart';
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
final class LevelCells {
  LevelCells._(this.grid, this.shared, this.cells, this._placed, this._order);

  /// [level] cut along [grid].
  factory LevelCells.split(Level level, WorldCellGrid grid) {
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

    final keys = <CellKey>{
      ...brushes.keys,
      ...lights.keys,
      ...entities.keys,
    }.toList()..sort();
    return LevelCells._(
      grid,
      Level(
        name: level.name,
        brushes: sharedBrushes,
        lights: sharedLights,
        materials: level.materials,
        heightfield: level.heightfield,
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
            behaviors: level.behaviors,
            prefabs: level.prefabs,
          ),
      }),
      placed,
      order,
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
      heightfield: shared.heightfield,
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
