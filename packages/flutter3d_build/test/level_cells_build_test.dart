/// A level written out as the files a streamed world loads, and the
/// manifest naming them.
///
///     dart test test/level_cells_build_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

Level _valley({int huts = 3}) => Level(
  name: 'valley',
  heightfield: Heightfield(
    columns: 21,
    rows: 11,
    cellSize: 1.0,
    heights: Float32List(21 * 11),
  ),
  entities: <EntityDef>[
    for (var i = 0; i < huts; i++)
      EntityDef(
        id: 'hut$i',
        type: 'hut',
        position: WorldPosition(i * 10.0 + 1, 0, 1),
      ),
  ],
);

void main() {
  late Directory out;
  setUp(() => out = Directory.systemTemp.createTempSync('level_cells_'));
  tearDown(() => out.deleteSync(recursive: true));

  test('each part a file, the manifest naming them, read back whole', () {
    // Mutation: skip writing the cells, and the manifest names files that
    // are not there.
    final manifest = writeLevelCells(
      _valley(),
      WorldCellGrid(10),
      out,
      streamGround: true,
    );
    final names = <String>{
      for (final f in out.listSync()) f.uri.pathSegments.last,
    };
    expect(names, contains('valley.cells.json'));
    expect(names, contains(manifest.sharedFile));
    for (final cell in manifest.cells) {
      expect(names, contains(manifest.fileOf(cell)));
    }
    expect(names.where((n) => n.endsWith('.partial')), isEmpty);

    Map<String, Object?> read(String name) =>
        jsonDecode(File('${out.path}/$name').readAsStringSync())
            as Map<String, Object?>;
    final back = LevelCellManifest.fromJson(read('valley.cells.json'));
    expect(back.cells, manifest.cells);
    expect(back.streamsGround, isTrue);
    final ground = <Heightfield>[
      for (final cell in back.cells)
        ?Level.fromJson(read(back.fileOf(cell))).heightfield,
    ];
    expect(ground, isNotEmpty);
    expect(Level.fromJson(read(back.sharedFile)).heightfield, isNull);
  });

  test('a cell the new cut does not have is taken out of the folder', () {
    final before = writeLevelCells(_valley(huts: 3), WorldCellGrid(10), out);
    final after = writeLevelCells(_valley(huts: 1), WorldCellGrid(10), out);
    expect(after.cells.length, lessThan(before.cells.length));
    final names = <String>{
      for (final f in out.listSync()) f.uri.pathSegments.last,
    };
    for (final cell in before.cells) {
      expect(
        names.contains(before.fileOf(cell)),
        after.cells.contains(cell),
        reason: cell.name,
      );
    }
  });
}
