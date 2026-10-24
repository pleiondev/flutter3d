/// The editor application says what happens to its document to the
/// installed plugins: opening one in place of another, saving, undoing,
/// the selection, a game played from it, and a listener that throws.
///
///     flutter test test/document_events_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_editor/src/document_events.dart';
import 'package:flutter3d_editor/src/editor_log.dart';
import 'package:flutter3d_editor/src/editor_plugins.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_play/attach.dart' show ScriptedPlayedGame;
import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter_test/flutter_test.dart';

import 'editor_cubit_helpers.dart';

/// A compiled plugin that keeps what it hears, `<event> <path>`, and
/// throws on a save when [throwOnSave].
final class _Hearing extends Flutter3dPlugin {
  _Hearing(this.heard, {this.throwOnSave = false});

  final List<String> heard;
  final bool throwOnSave;

  @override
  PluginManifest get manifest => PluginManifest(
    id: 'acme.hearing',
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {
    host.maybeRegistry<EditorEventRegistry>()?.listen((EditorEvent event) {
      heard.add('$event');
      if (throwOnSave && event is EditorDocumentSaved) {
        throw StateError('no saving here');
      }
    });
  }
}

Editing _other() => Editing.parse(
  '{"version": 1, "brushes": [], "lights": [], "entities": []}',
  path: '/levels/other.json',
);

void main() {
  // Mutation: `open` without closing the document it replaces.
  test('a document opened in place of another closes it first', () {
    final heard = <String>[];
    final events = DocumentEvents(log: EditorLog())
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(heard)]);
    events
      ..open(openTestDocument())
      ..open(_other())
      ..close();
    expect(heard, <String>[
      'document.opened /levels/test.json',
      'document.closed /levels/test.json',
      'document.opened /levels/other.json',
      'document.closed /levels/other.json',
    ]);
  });

  // Mutation: the close sent to the plugins installed for the next
  // project, which never heard the open.
  test('the close goes to the plugins that heard the open', () {
    final first = <String>[];
    final second = <String>[];
    final events = DocumentEvents(log: EditorLog())
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(first)])
      ..open(openTestDocument());
    events.close();
    events
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(second)])
      ..open(_other());
    expect(first, <String>[
      'document.opened /levels/test.json',
      'document.closed /levels/test.json',
    ]);
    expect(second, <String>['document.opened /levels/other.json']);
  });

  // Mutation: `undo` through the history without saying so.
  test('saving, undoing and selecting are said in order', () {
    final heard = <String>[];
    final events = DocumentEvents(log: EditorLog())
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(heard)]);
    final editing = openTestDocument();
    events.open(editing);
    editing.select(Piece.brush, 1);
    events.noteSelection();
    editing.history.run(const Delete());
    events.noteSelection();
    events
      ..saving(to: '/levels/test.json')
      ..saved(to: '/levels/test.json');
    expect(events.undo(), 'delete the selection');
    expect(heard, <String>[
      'document.opened /levels/test.json',
      'selection.changed /levels/test.json',
      'selection.changed /levels/test.json',
      'document.saving /levels/test.json',
      'document.saved /levels/test.json',
      'history.undone /levels/test.json',
    ]);
  });

  // Mutation: `watch` without listening to the run's state.
  test('a game played from the editor is said to start and stop', () async {
    final heard = <String>[];
    final events = DocumentEvents(log: EditorLog())
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(heard)])
      ..open(openTestDocument());
    final game = ScriptedPlayedGame();
    events.watch(game);
    await game.start();
    await pumpEventQueue();
    game.exit(0);
    await pumpEventQueue();
    events.dispose();
    expect(heard.skip(1), <String>[
      'play.started /levels/test.json',
      'play.stopped /levels/test.json',
    ]);
  });

  // Mutation: no `onFault`, so a plugin's throw goes unsaid.
  test('a plugin that throws hearing an event is said in the console', () {
    final log = EditorLog();
    final events = DocumentEvents(log: log)
      ..plugins = EditorPlugins(
        plugins: <Flutter3dPlugin>[_Hearing(<String>[], throwOnSave: true)],
      )
      ..open(openTestDocument())
      ..saved(to: '/levels/test.json');
    final said = log.entries.last;
    expect(said.error, isTrue);
    expect(said.text, contains('acme.hearing'));
    expect(said.text, contains('document.saved'));
    events.close();
  });
}
