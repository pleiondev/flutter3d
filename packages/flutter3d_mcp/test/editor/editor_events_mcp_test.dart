/// The editor's events seen by an agent and by a plugin of the MCP editor
/// server: what `editor.events` answers after a cursor, and what a plugin
/// listening through `EditorPieces.events` hears of an agent's tools.
///
///     dart test test/editor/editor_events_mcp_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_play/testing.dart';
import 'package:flutter3d_mcp/editor.dart';
import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

final class _Scope extends PluginScope {
  _Scope(String id)
    : manifest = PluginManifest(
        id: id,
        apiVersion: const PluginApiVersion(1, 0),
      );

  @override
  final PluginManifest manifest;

  @override
  int get rank => 0;

  @override
  void track(Registration registration) {}
}

const String _level = '''
{
  "version": 1,
  "materials": {"stone": {"baseColor": [0.5, 0.5, 0.5, 1]}},
  "brushes": [{"at": [0, 0, 0], "size": [4, 1, 4], "material": "stone"}]
}
''';

Future<Answer> _call(
  EditorSession session,
  String name, [
  Map<String, Object?> arguments = const <String, Object?>{},
]) async => editorTools
    .firstWhere((EditorTool it) => it.name == name)
    .runOn(session, arguments);

/// What `editor.events` answered, read back.
Future<Map<String, Object?>> _events(
  EditorSession session, [
  Map<String, Object?> arguments = const <String, Object?>{},
]) async {
  final answer = await _call(session, 'editor.events', arguments);
  expect(answer.did, isTrue, reason: answer.says);
  return jsonDecode(answer.says) as Map<String, Object?>;
}

List<String> _names(Map<String, Object?> read) => <String>[
  for (final event in read['events']! as List<Object?>)
    (event! as Map<String, Object?>)['event']! as String,
];

void main() {
  late Directory directory;
  late String path;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('editor_events');
    path = '${directory.path}/one.json';
    File(path).writeAsStringSync(_level);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  EditorSession open({EditorPieces? pieces, PlaySession? play}) =>
      EditorSession(
        Editing.parse(_level, path: path),
        pieces: pieces,
        play: play,
      );

  // Mutation: the session without its journal, or without `opened`.
  test('an agent reads what happened since its cursor, and no more', () async {
    final session = open();
    await _call(session, 'select', <String, Object?>{
      'kind': 'brush',
      'index': 0,
    });
    await _call(session, 'duplicate');
    await _call(session, 'undo');
    await _call(session, 'redo');
    await _call(session, 'save');

    final all = await _events(session);
    expect(_names(all), <String>[
      'document.opened',
      'selection.changed',
      'selection.changed',
      'history.undone',
      'selection.changed',
      'history.redone',
      'document.saving',
      'document.saved',
    ]);
    final events = all['events']! as List<Object?>;
    expect((events.first! as Map<String, Object?>)['sequence'], 1);
    expect(
      events[1],
      containsPair('selection', <Object?>[
        <String, Object?>{'kind': 'brush', 'index': 0, 'id': isA<String>()},
      ]),
    );
    expect(events.last, containsPair('to', path));

    // Mutation: `since` ignored, so the cursor sees everything again.
    final next = all['next']! as int;
    expect(
      _names(await _events(session, <String, Object?>{'since': next})),
      isEmpty,
    );
    await _call(session, 'select', <String, Object?>{
      'kind': 'brush',
      'index': 1,
    });
    final later = await _events(session, <String, Object?>{'since': next});
    expect(_names(later), <String>['selection.changed']);

    // Mutation: `kinds` ignored.
    final saves = await _events(session, <String, Object?>{
      'kinds': <String>['document.saved'],
    });
    expect(_names(saves), <String>['document.saved']);
  });

  // Mutation: `save` emitting `document.saving` after the write.
  test('a plugin that changes the document as it is saved has the change '
      'written', () async {
    final pieces = EditorPieces();
    late final EditorSession session;
    pieces.forPlugin(_Scope('acme.stamp')).events.onDocumentSaving((_) {
      session.editing.setLights(const []);
    });
    final heard = <String>[];
    pieces
        .forPlugin(_Scope('acme.log'))
        .events
        .listen((EditorEvent event) => heard.add(event.name));
    session = open(pieces: pieces);
    session.editing.addLight(Vector3(1.0, 2.0, 0.0));
    expect(session.editing.level.lights, isNotEmpty);
    await _call(session, 'save');
    final written =
        jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
    expect(written['lights'] ?? const <Object?>[], isEmpty);
    expect(heard, <String>[
      'document.opened',
      'document.saving',
      'document.saved',
    ]);
  });

  // Mutation: a refused save still saying `document.saving`.
  test('a save the editor refuses says nothing', () async {
    final generated = jsonEncode(<String, Object?>{
      ...jsonDecode(_level) as Map<String, Object?>,
      'generatedBy': 'tool/levels.dart',
    });
    File(path).writeAsStringSync(generated);
    final session = EditorSession(Editing.parse(generated, path: path));
    final refused = await _call(session, 'save');
    expect(refused.did, isFalse);
    expect(_names(await _events(session)), <String>['document.opened']);
  });

  // Mutation: `PlaySession` without watching its run's state.
  test('a game started and stopped is said, the stop on its own too', () async {
    late FakeFlutterTool tool;
    final play = PlaySession(
      levelPath: path,
      projectRootOf: (String _) => directory.path,
      newRun: (String root, String? device) {
        final fake = fakeFlutterRun(projectRoot: root, device: device);
        tool = fake.tool;
        return fake.run;
      },
      waitFor: const Duration(seconds: 5),
    );
    final session = open(play: play);
    final started = _call(session, 'play');
    await pumpEventQueue();
    tool.running();
    await started;
    await pumpEventQueue();
    tool.exit(0);
    await pumpEventQueue();
    expect(_names(await _events(session)), <String>[
      'document.opened',
      'play.started',
      'play.stopped',
    ]);
  });

  // Mutation: `close` without `closed`.
  test('closing the session says the document closed', () async {
    final pieces = EditorPieces();
    final heard = <String>[];
    pieces.events.onDocumentClosed(
      (EditorDocumentClosed e) => heard.add(e.path),
    );
    final session = open(pieces: pieces);
    await session.close();
    expect(heard, <String>[path]);
  });
}
