/// `flutter3d cells`: a level on disk cut into the files of a streamed
/// world, the same bytes the build step writes.
///
///     dart test test/cells_command_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

Level _valley() => Level(
  name: 'valley',
  heightfield: Heightfield(
    columns: 41,
    rows: 11,
    cellSize: 1.0,
    heights: Float32List(41 * 11),
  ),
  entities: <EntityDef>[
    for (var i = 0; i < 4; i++)
      EntityDef(
        id: 'hut$i',
        type: 'hut',
        position: WorldPosition(i * 10.0 + 1, 0, 1),
      ),
  ],
);

Map<String, String> _files(Directory dir) => <String, String>{
  for (final f in dir.listSync().whereType<File>())
    f.uri.pathSegments.last: f.readAsStringSync(),
};

void main() {
  late Directory scratch;
  late File level;
  setUp(() {
    scratch = Directory.systemTemp.createTempSync('cells_command_');
    level = File('${scratch.path}/valley.json')
      ..writeAsStringSync(jsonEncode(_valley().toJson()));
  });
  tearDown(() => scratch.deleteSync(recursive: true));

  test('writes what writeLevelCells writes, byte for byte', () async {
    // Mutation: drop `--ground` on the way to writeLevelCells, and the
    // cells carry no ground while the step's own do.
    final cut = Directory('${scratch.path}/cut');
    final code = await runFlutter3d(<String>[
      'cells',
      '--cell',
      '10',
      '--ground',
      '-o',
      cut.path,
      level.path,
    ]);
    expect(code, CliExit.ok);
    final reference = Directory('${scratch.path}/reference');
    writeLevelCells(
      _valley(),
      WorldCellGrid(10),
      reference,
      streamGround: true,
    );
    expect(_files(cut), _files(reference));
    expect(_files(cut).keys, contains('valley.cells.json'));
  });

  test('cuts into cells/ beside the level by default, at 16 metres', () async {
    // Mutation: default the size to the visibility bake's 3 metres, and
    // the manifest names a grid nobody asked for.
    expect(await runFlutter3d(<String>['cells', level.path]), CliExit.ok);
    final manifest = LevelCellManifest.fromJson(
      jsonDecode(
            File('${scratch.path}/cells/valley.cells.json').readAsStringSync(),
          )
          as Map<String, Object?>,
    );
    expect(manifest.grid.size, 16);
    expect(manifest.grid.layered, isFalse);
    expect(manifest.streamsGround, isFalse);
  });

  test('refuses to write the shared part over the level it reads', () async {
    // Mutation: drop the check, and valley.json becomes its own shared part
    // with its entities gone into the cells.
    final before = level.readAsStringSync();
    final code = await runFlutter3d(<String>[
      'cells',
      '-o',
      scratch.path,
      level.path,
    ]);
    expect(code, CliExit.failure);
    expect(level.readAsStringSync(), before);
    expect(File('${scratch.path}/valley.cells.json').existsSync(), isFalse);
  });

  test('a size that is not a length is a usage error', () async {
    expect(
      await runFlutter3d(<String>['cells', '--cell', '0', level.path]),
      CliExit.usage,
    );
    expect(await runFlutter3d(<String>['cells']), CliExit.usage);
  });
}
