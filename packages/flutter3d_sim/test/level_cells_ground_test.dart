/// The ground cut along a world's cells, so it streams with them, and the
/// manifest a build step writes beside the parts.
///
///     dart test test/level_cells_ground_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// 41 by 21 samples a metre apart from (-5, 0, 3), each sample's height
/// its own column and row, so a sample out of place is a wrong number.
Heightfield _ground() => Heightfield(
  columns: 41,
  rows: 21,
  cellSize: 1.0,
  heights: Float32List.fromList(<double>[
    for (var r = 0; r < 21; r++)
      for (var c = 0; c < 41; c++) c + r / 100,
  ]),
  origin: const WorldPosition(-5, 0, 3),
);

Level _valley() => Level(
  name: 'valley',
  heightfield: _ground(),
  entities: <EntityDef>[
    EntityDef(id: 'hut', type: 'hut', position: const WorldPosition(2, 0, 4)),
  ],
);

void main() {
  test('each cell carries the ground under it, sharing its borders', () {
    // Mutation: leave `streamGround` out of the split, and the ground stays
    // whole in the shared part.
    final cells = LevelCells.split(
      _valley(),
      WorldCellGrid(10),
      streamGround: true,
    );
    expect(cells.streamsGround, isTrue);
    expect(cells.shared.heightfield, isNull);
    // X from -5 to 35 crosses cells -1..3, Z from 3 to 23 cells 0..2.
    final grounded = <String>[
      for (final MapEntry(:key, :value) in cells.cells.entries)
        if (value.heightfield != null) key.name,
    ];
    expect(grounded, hasLength(15));
    final piece = cells.cells[const CellKey(0, 0)]!.heightfield!;
    // Cell (0, 0) is x 0..10, z 0..10: columns 5..15, rows 0..7.
    expect((piece.columns, piece.rows), (11, 8));
    expect(piece.origin, const WorldPosition(0, 0, 3));
    expect(piece.sample(0, 0), closeTo(5.0, 1e-6));
    expect(
      piece.heightAt(4.5, 5.5),
      closeTo(_ground().heightAt(4.5, 5.5), 1e-5),
    );
    // Its neighbour along X starts on the sample it ends on.
    final next = cells.cells[const CellKey(1, 0)]!.heightfield!;
    expect(next.origin.x, 10.0);
    expect(next.sample(0, 3), piece.sample(10, 3));
  });

  test('joined, the pieces are the field they were cut from', () {
    final whole = _ground();
    final joined = LevelCells.split(
      _valley(),
      WorldCellGrid(10, origin: const WorldPosition(0.5, 0, 0.25)),
      streamGround: true,
    ).join();
    final field = joined.heightfield!;
    expect((field.columns, field.rows), (whole.columns, whole.rows));
    expect(field.origin, whole.origin);
    expect(field.copyOfSamples(), whole.copyOfSamples());
    expect(joined.entities.single.id, 'hut');
  });

  test('without streaming the ground stays in the shared part', () {
    final cells = LevelCells.split(_valley(), WorldCellGrid(10));
    expect(cells.streamsGround, isFalse);
    expect(cells.shared.heightfield, isNotNull);
    expect(
      cells.cells.values.every((Level c) => c.heightfield == null),
      isTrue,
    );
  });

  test('the manifest names every part and reads back the same', () {
    final cells = LevelCells.split(
      _valley(),
      WorldCellGrid(10, origin: const WorldPosition(1, 2, 3), layered: true),
      streamGround: true,
    );
    final manifest = cells.manifest;
    expect(manifest.sharedFile, 'valley.json');
    expect(manifest.file, 'valley.cells.json');
    expect(manifest.fileOf(cells.cells.keys.first), startsWith('valley@'));
    final back = LevelCellManifest.fromJson(
      jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>,
    );
    expect(back.level, 'valley');
    expect(back.cells, manifest.cells);
    expect(back.grid.size, 10.0);
    expect(back.grid.origin, const WorldPosition(1, 2, 3));
    expect(back.grid.layered, isTrue);
    expect(back.streamsGround, isTrue);
    expect(
      () => LevelCellManifest.fromJson(const <String, Object?>{'level': 'x'}),
      throwsA(isA<LevelFormatException>()),
    );
  });

  test('a region outside the field is refused', () {
    final field = _ground();
    expect(() => field.region(40, 0, 2, 2), throwsRangeError);
    expect(() => field.region(0, 0, 1, 5), throwsArgumentError);
  });
}
