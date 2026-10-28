/// The sandbox written as a streamed world: its cells, each with its tile
/// of ground and the edits standing in it, read back near a point or whole.
///
///     flutter test test/world_cells_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_app/flutter3d_app.dart' show MemoryStorage;
import 'package:flutter3d_build/flutter3d_build.dart' show writeLevelCells;
import 'package:flutter3d_demo_sandbox/src/staging.dart';
import 'package:flutter3d_demo_sandbox/src/world_cells.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_voxel/flutter3d_voxel.dart';
import 'package:flutter_test/flutter_test.dart';

/// The top of column ([x], [z]): one above its highest block.
int _top(VoxelWorld world, int x, int z) {
  var y = world.sizeY - 1;
  while (y >= 0 && !world.isSolid(x, y, z)) {
    y--;
  }
  return y + 1;
}

/// A fresh world with a pit dug in its near corner and a tower of two
/// blocks built in its far one.
SandboxRun _built() {
  final run = SandboxRun.fresh();
  final world = run.blocks;
  final pit = _top(world, 3, 3);
  world
    ..edit(3, pit - 1, 3, Voxels.empty)
    ..edit(3, pit - 2, 3, Voxels.empty);
  final tower = _top(world, 60, 60);
  world
    ..edit(60, tower, 60, Voxels.stone)
    ..edit(60, tower + 1, 60, Voxels.stone);
  return run;
}

void main() {
  test('the cells read back whole are the save they were cut from', () async {
    // Mutation: leave the body out of the level — no cell holds it, and the
    // read is refused; drop the dug blocks (`Voxels.empty`) from the
    // entities — the pit comes back filled.
    final run = _built();
    final storage = MemoryStorage();
    final manifest = await writeSandboxCells(run.snapshot(), storage);
    expect(manifest.streamsGround, isTrue);
    expect(manifest.cells, hasLength(16), reason: 'four chunks by four');
    final back = await (await SandboxCells.open(storage))!.snapshot();
    expect(jsonEncode(back.toJson()), jsonEncode(run.snapshot().toJson()));
    final reopened = SandboxRun.fromSaved(jsonEncode(back.toJson()));
    expect(reopened.blocks.editCount, run.blocks.editCount);
    run.dispose();
    reopened.dispose();
  });

  test('the files are the ones the build step writes, byte for byte', () {
    // Mutation: write the cells compact rather than indented — the game's
    // files and the build's part, and a world cut by one cannot be checked
    // against one cut by the other.
    final run = _built();
    final into = Directory.systemTemp.createTempSync('sandbox_cells_');
    addTearDown(() => into.deleteSync(recursive: true));
    final snapshot = run.snapshot();
    writeLevelCells(
      sandboxWorldLevel(snapshot),
      sandboxCellGrid,
      into,
      streamGround: true,
    );
    final built = <String, String>{
      for (final file in into.listSync().whereType<File>())
        file.uri.pathSegments.last: file.readAsStringSync(),
    };
    expect(sandboxCellFiles(snapshot), built);
    run.dispose();
  });

  test(
    'a cell read near the body carries its ground and its edits alone',
    () async {
      // Mutation: stream the ground in the shared part — the near cells have
      // no tile, and the tile's heights cannot show the pit.
      final run = _built();
      final storage = MemoryStorage();
      await writeSandboxCells(run.snapshot(), storage);
      final cells = (await SandboxCells.open(storage))!;
      final near = await cells.near(const WorldPosition(3.5, 0.0, 3.5), 4.0);
      expect(near.keys, <CellKey>[const CellKey(0, 0)]);
      final corner = near[const CellKey(0, 0)]!;
      expect(
        corner.entities.where((e) => e.type == editType).map((e) => e.id),
        unorderedEquals(<String>[
          'edit 3_${_top(run.blocks, 3, 3)}_3',
          'edit 3_${_top(run.blocks, 3, 3) + 1}_3',
        ]),
      );
      final ground = corner.heightfield!;
      expect(ground.sample(3, 3), _top(run.blocks, 3, 3).toDouble());
      expect(ground.columns, 17, reason: 'a cell and the edge it shares');
      final far = await cells.near(const WorldPosition(60.5, 0.0, 60.5), 2.0);
      final tower = far.values.single.entities.where((e) => e.type == editType);
      expect(tower, hasLength(2));
      run.dispose();
    },
  );

  test('cells a later write no longer has are forgotten', () async {
    final run = _built();
    final storage = MemoryStorage();
    await writeSandboxCells(run.snapshot(), storage);
    storage.documents['$sandboxCellsLevel@9_9.json'] = '{}';
    final manifest = LevelCellManifest.fromJson(
      jsonDecode(storage.documents['$sandboxCellsLevel.cells.json']!)
          as Map<String, Object?>,
    );
    // A manifest of an earlier, larger world, naming a cell this one has
    // not.
    storage.documents['$sandboxCellsLevel.cells.json'] = jsonEncode(
      LevelCellManifest(
        level: manifest.level,
        grid: manifest.grid,
        cells: <CellKey>[...manifest.cells, const CellKey(9, 9)],
        streamsGround: true,
      ).toJson(),
    );
    await writeSandboxCells(run.snapshot(), storage);
    expect(
      storage.documents.keys,
      isNot(contains('$sandboxCellsLevel@9_9.json')),
    );
    run.dispose();
  });
}
