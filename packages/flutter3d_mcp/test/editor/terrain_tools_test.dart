/// `level.ground`, `level.sculpt`, `level.paint` and `view.viewports` /
/// `view.panes`: the ground sculpted and painted by an agent as the editor's own drag does it, one step of undo a
/// stroke, and the picture split and cut as the editor application's is.
///
///     dart test test/editor/terrain_tools_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_core/formats.dart' show decodePng;
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_mcp/editor.dart';
import 'package:test/test.dart';

/// A crate under a roof three metres up, lit from inside the room.
Map<String, Object?> _room() => <String, Object?>{
  'version': 1,
  'materials': <String, Object?>{
    'crate': <String, Object?>{
      'baseColor': <double>[0.9, 0.1, 0.1, 1.0],
    },
    'roof': <String, Object?>{
      'baseColor': <double>[0.1, 0.9, 0.1, 1.0],
    },
  },
  'brushes': <Object?>[
    <String, Object?>{
      'at': <double>[-3.0, 0.5, 0.0],
      'size': <double>[2.0, 1.0, 2.0],
      'material': 'crate',
    },
    <String, Object?>{
      'at': <double>[0.0, 3.25, 0.0],
      'size': <double>[12.0, 0.5, 12.0],
      'material': 'roof',
    },
  ],
  'lights': <Object?>[
    <String, Object?>{
      'type': 'point',
      'at': <double>[-3.0, 2.5, 0.0],
      'color': <double>[1.0, 1.0, 1.0],
      'intensity': 6.0,
      'range': 30.0,
    },
  ],
};

void main() {
  late Directory sandbox;
  late String levelPath;
  late EditorSession session;

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('terrain_tools');
    File('${sandbox.path}/pubspec.yaml').writeAsStringSync('name: game\n');
    levelPath = '${sandbox.path}/room.json';
    File(levelPath).writeAsStringSync(jsonEncode(_room()));
    session = EditorSession.open(levelPath);
  });
  tearDown(() async {
    await session.close();
    sandbox.deleteSync(recursive: true);
  });

  Future<Answer> call(String name, [Map<String, Object?>? arguments]) async =>
      editorTools
          .firstWhere((EditorTool it) => it.name == name)
          .runOn(session, arguments ?? const <String, Object?>{});

  test('a sculpt needs ground, and is one step of undo', () async {
    final refused = await call('level.sculpt', <String, Object?>{
      'tool': 'raise',
      'points': <Object?>[
        <double>[0.0, 0.0],
      ],
    });
    expect(refused.did, isFalse);
    expect(refused.says, contains('level.ground'));

    final ground = await call('level.ground', <String, Object?>{
      'columns': 33,
      'rows': 33,
      'origin': <double>[-16.0, 0.0, -16.0],
    });
    expect(ground.did, isTrue, reason: ground.says);
    expect(session.editing.level.heightfield!.columns, 33);

    // Mutation: dab only at the points given, not between them — the
    // middle of a 10 m stroke with a 2 m brush is left flat.
    final raised = await call('level.sculpt', <String, Object?>{
      'tool': 'raise',
      'points': <Object?>[
        <double>[-5.0, 0.0],
        <double>[5.0, 0.0],
      ],
      'radius': 2.0,
      'strength': 0.5,
    });
    expect(raised.did, isTrue, reason: raised.says);
    final field = session.editing.level.heightfield!;
    expect(field.heightAt(0.0, 0.0), greaterThan(0.4));
    expect(field.heightAt(0.0, 10.0), 0.0, reason: 'away from the stroke');
    expect(session.editing.history.undoSays, 'raise terrain');

    await call('undo');
    expect(session.editing.level.heightfield!.heightAt(0.0, 0.0), 0.0);
    expect(session.editing.history.undoSays, 'add ground');
  });

  test(
    'paint is undone, saved where the ground names it, and read back',
    () async {
      await call('level.ground', <String, Object?>{
        'columns': 17,
        'rows': 17,
        'origin': <double>[-8.0, 0.0, -8.0],
      });
      final painted = await call('level.paint', <String, Object?>{
        'layer': 2,
        'points': <Object?>[
          <double>[0.0, 0.0],
        ],
        'radius': 3.0,
        'strength': 1.0,
      });
      expect(painted.did, isTrue, reason: painted.says);
      expect(session.editing.terrainLayers!.weight(2, 8, 8), 1.0);
      expect(session.editing.level.heightfield!.splatMap, 'room.layers.png');

      // Undo takes the paint and the name; redo puts both back.
      await call('undo');
      expect(session.editing.terrainLayers, isNull);
      await call('redo');
      expect(session.editing.terrainLayers!.weight(2, 8, 8), 1.0);

      // Mutation: leave the splat map out of `save` — the paint is gone the
      // next time the level is opened.
      final saved = await call('save');
      expect(saved.did, isTrue, reason: saved.says);
      final picture = File('${sandbox.path}/room.layers.png');
      expect(picture.existsSync(), isTrue);
      await session.close();
      session = EditorSession.open(levelPath);
      expect(session.editing.terrainLayers, isNotNull);
      expect(session.editing.terrainLayers!.weight(2, 8, 8), 1.0);
      expect(session.editing.canUndo, isFalse);

      final layer = await call('level.paint', <String, Object?>{
        'layer': 7,
        'points': <Object?>[
          <double>[0.0, 0.0],
        ],
      });
      expect(layer.did, isFalse);
    },
  );

  test('a plan cut under the roof shows the room', () async {
    // Mutation: draw the flat panes without their cut — the plan's pixel
    // over the crate is the roof's dark top, not the crate's red.
    final split = await call('view.viewports', <String, Object?>{
      'layout': 'sideBySide',
      'panes': <Object?>[
        <String, Object?>{},
        <String, Object?>{
          'center': <double>[0.0, 0.0, 0.0],
          'span': 10.0,
        },
      ],
    });
    expect(split.did, isTrue);
    expect(split.says, contains('2 top on 0, 0, 0, 10.0 m tall'));
    expect(session.viewports.layout, ViewportLayout.sideBySide);

    // The plan is the right half, 160 by 200 px, 20 px a metre about its
    // middle: the crate at x −3 is 60 px left of it.
    List<int> crate(Answer answer) {
      final image = decodePng(answer.png!);
      final at = (100 * image.width + 160 + 80 - 60) * 4;
      return image.rgba.sublist(at, at + 3);
    }

    final whole = crate(
      await call('view.panes', <String, Object?>{
        'from': <double>[6.0, 2.0, 6.0],
        'at': <double>[0.0, 1.0, 0.0],
      }),
    );
    expect(whole[0], lessThanOrEqualTo(whole[1] + 8), reason: 'the roof');

    final cut = await call('view.viewports', <String, Object?>{
      'panes': <Object?>[
        <String, Object?>{},
        <String, Object?>{'cut': 2.0},
      ],
    });
    expect(cut.says, contains('cut at 2.0 m'));
    final room = crate(await call('view.panes'));
    expect(room[0], greaterThan(room[1] + 60), reason: 'the crate');

    final refused = await call('view.viewports', <String, Object?>{
      'layout': 'octuple',
    });
    expect(refused.did, isFalse);
    expect(refused.says, contains('quad'));
  });
}
