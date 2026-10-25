/// A level cut into cells keyed by where they lie, and a run's state kept
/// for a cell while it is unloaded: the level half of world streaming.
///
///     dart test test/level_cells_test.dart
///
/// Mutation: floor the cell index by truncation and the cell west of the
/// origin is the origin's; drop the brush-size check in the split and the
/// floor slab vanishes with the cell its middle is in; make `detach` drop
/// the captured state and the opened door is shut again on the way back.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A strip of ground 100 m long with a crate, a lamp and a door every 10 m
/// along X, a slab under the whole strip, and the sun.
Level _strip() => Level(
  name: 'strip',
  fogDensity: 0.01,
  brushes: <Brush>[
    Brush(
      id: 'slab',
      center: const WorldPosition(50, -0.5, 0),
      size: Vector3(100, 1, 8),
      material: 'stone',
    ),
    for (var i = 0; i < 10; i++)
      Brush(
        id: 'post$i',
        center: WorldPosition(i * 10.0 + 5, 1, 2),
        size: Vector3(1, 2, 1),
        material: 'stone',
      ),
  ],
  lights: <LevelLight>[
    LevelLight(id: 'sun', type: LightType.directional),
    for (var i = 0; i < 10; i++)
      LevelLight(
        id: 'lamp$i',
        type: LightType.point,
        position: WorldPosition(i * 10.0 + 5, 3, 0),
      ),
  ],
  entities: <EntityDef>[
    for (var i = 0; i < 10; i++) ...<EntityDef>[
      EntityDef(
        id: 'crate$i',
        type: 'crate',
        position: WorldPosition(i * 10.0 + 2, 0, 0),
      ),
      EntityDef(
        id: 'door$i',
        type: 'door',
        position: WorldPosition(i * 10.0 + 8, 0, 1),
      ),
    ],
  ],
  materials: <String, LevelMaterial>{'stone': LevelMaterial()},
);

/// A cell's doors as a game keeps them: which are open.
final class _Doors {
  final Set<String> open = <String>{};

  SnapshotPart part(CellKey cell) => SnapshotPart.of(
    id: 'doors.${cell.name}',
    capture: () => (open.toList()..sort()),
    restore: (SnapshotRestoreContext context) => open
      ..clear()
      ..addAll((context.data! as List<Object?>).cast<String>()),
  );
}

void main() {
  group('WorldCellGrid', () {
    test('keys a position by the cell it lies in, west of the origin too', () {
      final grid = WorldCellGrid(10);
      expect(grid.cellOf(const WorldPosition(0, 0, 0)), const CellKey(0, 0));
      expect(
        grid.cellOf(const WorldPosition(9.99, 50, 3)),
        const CellKey(0, 0),
      );
      expect(grid.cellOf(const WorldPosition(10, 0, 0)), const CellKey(1, 0));
      expect(
        grid.cellOf(const WorldPosition(-0.01, 0, -10.5)),
        const CellKey(-1, -2),
      );
      // Columns: height never moves a position out of its cell.
      expect(grid.cellOf(const WorldPosition(1, -900, 1)).y, 0);
    });

    test('keeps a millimetre apart ten thousand kilometres out', () {
      final grid = WorldCellGrid(100, origin: const WorldPosition(1e7, 0, 1e7));
      expect(
        grid.cellOf(const WorldPosition(1e7 + 99.999, 0, 1e7)),
        const CellKey(0, 0),
      );
      expect(
        grid.cellOf(const WorldPosition(1e7 + 100.001, 0, 1e7)),
        const CellKey(1, 0),
      );
    });

    test('layers in height only when asked to', () {
      final grid = WorldCellGrid(10, layered: true);
      expect(
        grid.cellOf(const WorldPosition(1, -0.5, 1)),
        const CellKey(0, 0, y: -1),
      );
      expect(
        grid.distanceTo(const CellKey(0, 0, y: 2), WorldPosition.origin),
        closeTo(20, 1e-9),
      );
      expect(
        WorldCellGrid(
          10,
        ).distanceTo(const CellKey(0, 0), const WorldPosition(5, 99, 5)),
        0,
      );
    });

    test('measures from a point to the nearest edge of a cell', () {
      final grid = WorldCellGrid(10);
      const at = WorldPosition(5, 0, 5);
      expect(grid.distanceTo(const CellKey(0, 0), at), 0);
      expect(grid.distanceTo(const CellKey(1, 0), at), closeTo(5, 1e-9));
      expect(
        grid.distanceTo(const CellKey(1, 1), at),
        closeTo(5 * 1.4142135623730951, 1e-9),
      );
    });

    test('lists the cells within a radius, nearest first', () {
      final grid = WorldCellGrid(10);
      final near = grid.cellsWithin(const WorldPosition(5, 0, 5), 6);
      expect(near.first, const CellKey(0, 0));
      expect(near.toSet(), <CellKey>{
        const CellKey(0, 0),
        const CellKey(1, 0),
        const CellKey(-1, 0),
        const CellKey(0, 1),
        const CellKey(0, -1),
      });
      // 5·√2 ≈ 7.07: the diagonals come in past it, after the sides.
      final wider = grid.cellsWithin(const WorldPosition(5, 0, 5), 7.5);
      expect(wider, hasLength(9));
      expect(wider.sublist(5).every((c) => c.x != 0 && c.z != 0), isTrue);
      expect(grid.cellsWithin(WorldPosition.origin, -1), isEmpty);
    });

    test('refuses a size that is no size', () {
      expect(() => WorldCellGrid(0), throwsArgumentError);
      expect(() => WorldCellGrid(double.infinity), throwsArgumentError);
      expect(
        () => WorldCellGrid(10).cellsWithin(WorldPosition.origin, double.nan),
        throwsArgumentError,
      );
    });

    test('names a key so a file and a snapshot can name it back', () {
      for (final key in const <CellKey>[
        CellKey(0, 0),
        CellKey(-3, 12),
        CellKey(4, -1, y: -2),
      ]) {
        expect(CellKey.tryParse(key.name), key);
      }
      expect(CellKey.tryParse('three_four'), isNull);
      expect(CellKey.tryParse('1'), isNull);
      expect(
        const CellKey(1, 0).compareTo(const CellKey(0, 5)),
        greaterThan(0),
      );
    });
  });

  group('LevelCells', () {
    test('puts each brush, light and entity in the cell it stands in', () {
      final cells = LevelCells.split(_strip(), WorldCellGrid(20));
      expect(cells.cells.keys, <CellKey>[
        for (var x = 0; x < 5; x++) CellKey(x, 0),
      ]);
      final second = cells.cells[const CellKey(1, 0)]!;
      expect(second.entities.map((e) => e.id), <String>[
        'crate2',
        'door2',
        'crate3',
        'door3',
      ]);
      expect(second.brushes.map((b) => b.id), <String>['post2', 'post3']);
      expect(second.lights.map((l) => l.id), <String>['lamp2', 'lamp3']);
      // Each cell stands on its own: what its brushes are made of is there.
      expect(second.materials.keys, <String>['stone']);
      expect(second.name, 'strip@1_0');
      expect(cells.cellOfEntity('door3'), const CellKey(1, 0));
    });

    test('keeps what is everywhere in the shared part', () {
      final cells = LevelCells.split(_strip(), WorldCellGrid(20));
      // The slab is wider than a cell: it would vanish with the cell its
      // middle is in. The sun has no position at all.
      expect(cells.shared.brushes.map((b) => b.id), <String>['slab']);
      expect(cells.shared.lights.map((l) => l.id), <String>['sun']);
      expect(cells.shared.entities, isEmpty);
      expect(cells.shared.fogDensity, 0.01);
      expect(cells.cellOfEntity('nobody'), isNull);
      for (final cell in cells.cells.values) {
        expect(cell.fogDensity, 0);
      }
    });

    test('joins back into the level it was cut from', () {
      final level = _strip();
      final joined = LevelCells.split(level, WorldCellGrid(20)).join();
      expect(joined.toJson(), level.toJson());
      expect(joined.digestHex, level.digestHex);
    });
  });

  group('CellRunState', () {
    test('keeps a cell\'s state while it is away and puts it back', () {
      final state = CellRunState();
      const cell = CellKey(3, 0);
      final doors = _Doors();
      state.attach(cell, doors.part(cell));
      doors.open.add('door6');
      state.detach(cell);
      expect(state.isAttached(cell), isFalse);
      expect(state.holds(cell), isTrue);

      // The cell comes back as a fresh load, every door shut.
      final again = _Doors();
      state.attach(cell, again.part(cell));
      expect(again.open, <String>{'door6'});
      expect(state.holds(cell), isFalse);
    });

    test('rides in the run\'s snapshot, loaded cells and away ones', () {
      final snapshots = Snapshots();
      final state = CellRunState();
      snapshots.add(state);
      const near = CellKey(0, 0);
      const away = CellKey(5, 0);
      final nearDoors = _Doors();
      final awayDoors = _Doors();
      state
        ..attach(near, nearDoors.part(near))
        ..attach(away, awayDoors.part(away));
      awayDoors.open.add('door10');
      state.detach(away);
      nearDoors.open.add('door0');

      final saved = snapshots.capture();
      // What the save holds goes through JSON and back whole.
      final read = Snapshot.fromJson(saved.toJson());

      nearDoors.open.clear();
      state.attach(away, _Doors().part(away));
      state.detach(away);
      final fresh = CellRunState();
      final other = Snapshots()..add(fresh);
      final otherNear = _Doors();
      fresh.attach(near, otherNear.part(near));
      other.restore(read);
      expect(otherNear.open, <String>{'door0'});
      expect(fresh.holds(away), isTrue);
      final otherAway = _Doors();
      fresh.attach(away, otherAway.part(away));
      expect(otherAway.open, <String>{'door10'});

      snapshots.restore(read);
      expect(nearDoors.open, <String>{'door0'});
    });

    test('captures nothing when no cell has state', () {
      expect(CellRunState().capture(), isNull);
    });

    test('refuses a cell attached twice and one detached unattached', () {
      final state = CellRunState();
      const cell = CellKey(0, 0);
      state.attach(cell, _Doors().part(cell));
      expect(() => state.attach(cell, _Doors().part(cell)), throwsStateError);
      expect(() => state.detach(const CellKey(1, 0)), throwsStateError);
    });

    test('refuses a cell state from a newer part than the one attached', () {
      final state = CellRunState();
      const cell = CellKey(0, 0);
      state
        ..attach(
          cell,
          SnapshotPart.of(
            id: 'doors',
            version: 2,
            capture: () => 1,
            restore: (_) {},
          ),
        )
        ..detach(cell);
      expect(
        () => state.attach(cell, _Doors().part(cell)),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('2')),
        ),
      );
    });
  });
}
