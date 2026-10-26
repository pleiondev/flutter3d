/// `render.gpuHistory`, `render.memoryHistory` and `net.history`: the
/// inspector's panels as an agent reads them from a running game. What the
/// game answers is `flutter3d_app`'s `profile_panels_test.dart`.
///
///     dart test test/editor/history_tools_test.dart
library;

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_play/flutter3d_editor_play.dart';
import 'package:flutter3d_mcp/editor.dart';
import 'package:test/test.dart';

const String _level = '''
{
  "version": 1,
  "materials": {"stone": {"baseColor": [0.5, 0.5, 0.5, 1]}},
  "brushes": [{"at": [0, 0, 0], "size": [4, 1, 4], "material": "stone"}]
}
''';

const List<String> _tools = <String>[
  'render.gpuHistory',
  'render.memoryHistory',
  'net.history',
];

void main() {
  test('each asks the game its own extension and says the answer', () async {
    final asked = <String>[];
    final play = PlaySession(
      levelPath: '/game/assets/levels/one.json',
      ask:
          (
            String vmService,
            String method, {
            Map<String, String> args = const <String, String>{},
          }) async {
            asked.add('$vmService $method $args');
            return GameExtensionReply(json: <String, Object?>{'asked': method});
          },
    );
    final session = EditorSession(
      Editing.parse(_level, path: '/game/assets/levels/one.json'),
      play: play,
    );

    for (final name in _tools) {
      final tool = editorTools.firstWhere((EditorTool it) => it.name == name);
      final before = await Future<Answer>.value(
        tool.runOn(session, const <String, Object?>{}),
      );
      expect(before.did, isFalse, reason: name);
      expect(before.says, contains('no game is running'), reason: name);

      final answer = await Future<Answer>.value(
        tool.runOn(session, const <String, Object?>{'vmService': 'ws://g/ws'}),
      );
      expect(answer.did, isTrue, reason: name);
      // Mutation: ask every panel through one extension.
      expect(answer.says, contains('ext.flutter3d.$name'));
      expect(asked.last, 'ws://g/ws ext.flutter3d.$name {}');
      expect(editorToolNames[name]!.hints.readOnly, isTrue, reason: name);
    }
  });
}
