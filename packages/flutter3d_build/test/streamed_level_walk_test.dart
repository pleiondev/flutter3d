/// A walk across a streamed level: its cells load and unload within the
/// memory budget, and what the run did in a cell is there on the way back.
///
///     dart test test/streamed_level_walk_test.dart
///
/// Mutation: drop `CellRunState.detach` from `onLeave` and the opened
/// crate is shut again on the way back; drop the budget check in
/// `CellStreamer.update` and the walk goes over its limit.
library;

import 'package:flutter3d_core/flutter3d_core.dart'
    show CellChange, CellStreamer, MemoryBudget, MemoryCategory, ResourceCache;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show SnapshotPart, SnapshotRestoreContext;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// A road 400 m long with a crate every 10 m.
Level _road() => Level(
  name: 'road',
  entities: <EntityDef>[
    for (var i = 0; i < 40; i++)
      EntityDef(
        id: 'crate$i',
        type: 'crate',
        position: WorldPosition(i * 10.0 + 5, 0, 5),
      ),
  ],
);

/// What a game made of a cell's level: its crates, and which are open.
final class _Loaded {
  _Loaded(this.level);

  final Level level;
  final Set<String> open = <String>{};

  SnapshotPart part() => SnapshotPart.of(
    id: 'crates',
    capture: () => open.toList()..sort(),
    restore: (SnapshotRestoreContext context) => open
      ..clear()
      ..addAll((context.data! as List<Object?>).cast<String>()),
  );
}

void main() {
  test(
    'a walk across a streamed level stays in budget and keeps the run',
    () async {
      final cells = LevelCells.split(_road(), WorldCellGrid(20));
      final budget = MemoryBudget(limits: {MemoryCategory.meshes: 600});
      final cache = ResourceCache<CellKey, _Loaded>(
        load: (CellKey cell) async => _Loaded(cells.cells[cell] ?? Level()),
        budget: budget,
        sizeOf: (_Loaded loaded) => 100,
        categoryOf: (_) => MemoryCategory.meshes,
      );
      final runState = CellRunState();
      final snapshots = Snapshots()..add(runState);
      final world = <CellKey, _Loaded>{};
      final streamer = CellStreamer<CellKey, _Loaded>(
        cache: cache,
        cellsWithin: cells.grid.cellsWithin,
        distanceTo: cells.grid.distanceTo,
        loadRadius: 20,
        unloadRadius: 30,
        expectedSize: (_) => 100,
        onEnter: (CellChange<CellKey, _Loaded> change) {
          final CellChange(:cell, value: loaded) = change;
          // A fresh copy of the cell, as the level file has it.
          final fresh = _Loaded(loaded.level);
          world[cell] = fresh;
          runState.attach(cell, fresh.part());
        },
        onLeave: (CellChange<CellKey, _Loaded> change) {
          final cell = change.cell;
          runState.detach(cell);
          world.remove(cell);
        },
      );

      Future<void> walkTo(double x) async {
        streamer.update(WorldPosition(x, 0, 5));
        await Future<void>.delayed(Duration.zero);
        expect(
          budget.usedOf(MemoryCategory.meshes),
          lessThanOrEqualTo(600),
          reason: 'at $x m',
        );
        // The ground underfoot is always in.
        expect(
          world.keys,
          contains(cells.grid.cellOf(WorldPosition(x, 0, 5))),
          reason: 'at $x m',
        );
      }

      await walkTo(5);
      final start = cells.grid.cellOf(const WorldPosition(5, 0, 5));
      world[start]!.open.add('crate0');

      for (var x = 5.0; x <= 395; x += 5) {
        await walkTo(x);
      }
      expect(world.containsKey(start), isFalse);
      expect(runState.holds(start), isTrue);
      // A save taken far away still holds the crate opened at the start.
      final saved = Snapshot.fromJson(snapshots.capture().toJson());

      for (var x = 395.0; x >= 5; x -= 5) {
        await walkTo(x);
      }
      expect(world[start]!.open, <String>{'crate0'});

      // And a run restored from the save finds it too, before the cell loads.
      world[start]!.open.clear();
      snapshots.restore(saved);
      expect(world[start]!.open, <String>{'crate0'});
      streamer.dispose();
    },
  );
}
