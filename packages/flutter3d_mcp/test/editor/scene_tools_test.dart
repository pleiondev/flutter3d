/// `scene.tree`, `scene.node` and `scene.set`: the running game's scene as
/// an agent reads and tunes it. A running game is not here; what the game
/// answers is `flutter3d_app`'s `scene_inspection_test.dart`.
///
///     dart test test/editor/scene_tools_test.dart
library;

import 'dart:io';

import 'package:flutter3d_mcp/editor.dart';
import 'package:test/test.dart';

void main() {
  late Directory sandbox;
  late EditorSession session;

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('scene_tools');
    final project = Directory('${sandbox.path}/game')..createSync();
    File('${project.path}/pubspec.yaml').writeAsStringSync('name: game\n');
    Directory('${project.path}/assets/levels').createSync(recursive: true);
    final level = '${project.path}/assets/levels/level.first.json';
    File(level).writeAsStringSync(
      File('test/editor/fixtures/shooter.first.json').readAsStringSync(),
    );
    session = EditorSession.open(level);
  });
  tearDown(() => sandbox.deleteSync(recursive: true));

  EditorTool named(String name) =>
      editorTools.firstWhere((EditorTool it) => it.name == name);

  test('each asks for what its extension reads, and scene.set for values '
      'as an object', () {
    Map<String, Object?> schema(String name) => named(name).spec.inputSchema;
    List<Object?> required(String name) =>
        schema(name)['required'] as List<Object?>? ?? const <Object?>[];
    Map<String, Object?> properties(String name) =>
        schema(name)['properties']! as Map<String, Object?>;

    expect(
      properties('scene.tree').keys,
      containsAll(<String>['root', 'depth']),
    );
    expect(required('scene.tree'), isEmpty);
    expect(required('scene.node'), <String>['node']);
    expect(required('scene.set'), <String>['node', 'values']);
    expect(
      (properties('scene.set')['values']! as Map<String, Object?>)['type'],
      'object',
    );
    expect(editorToolNames['scene.tree']!.hints.readOnly, isTrue);
    expect(editorToolNames['scene.node']!.hints.readOnly, isTrue);
    // It changes the game: never offered as a read.
    expect(editorToolNames['scene.set']!.hints.readOnly, isNot(isTrue));
  });

  test('with no game running, each says to start one', () async {
    for (final name in <String>['scene.tree', 'scene.node', 'scene.set']) {
      final answer = await Future<Answer>.value(
        named(name).runOn(session, <String, Object?>{
          'node': 'lamp',
          'values': <String, Object?>{'visible': false},
        }),
      );
      expect(answer.did, isFalse, reason: name);
      expect(answer.says, contains('no game is running'), reason: name);
    }
  });
}
