import 'dart:async';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_play/attach.dart'
    show PlayRunning, PlayState, PlayStopped, PlayedGame;
import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginFaulted, Registration;

import 'editor_log.dart';
import 'editor_plugins.dart';

/// What the screen says to the installed plugins about its document: the
/// one place it opens, closes, saves, undoes, selects and plays through, so
/// a plugin listening on `EditorEventRegistry` hears the editor application
/// as it hears the MCP editor server.
///
/// **The plugins change; the document's story does not.** The editor
/// installs its plugins again when a level of another project opens, so the
/// screen [close]s the open document while the old set is still [plugins]
/// (they heard it open, and hear it close), then sets the new set and
/// [open]s the next one. A listener that throws is written to [log] as an
/// error, naming its plugin.
final class DocumentEvents {
  /// Says nothing until [plugins] is set; writes a listener's throw to
  /// [log].
  DocumentEvents({required this.log});

  /// Where a listener that throws is said.
  final EditorLog log;

  EditorEvents? _events;
  Registration? _hearingFaults;
  Editing? _open;
  PlayedGame? _watched;
  StreamSubscription<PlayState>? _watching;
  bool _up = false;

  /// The plugins that hear from now on.
  set plugins(EditorPlugins installed) {
    _hearingFaults?.cancel();
    final events = installed.pieces.events;
    _events = events;
    _hearingFaults = events.onFault((PluginFaulted fault) {
      final who = fault.plugin == null
          ? 'the application'
          : 'plugin "${fault.plugin}"';
      log.add(
        'plugins: $who threw hearing ${fault.subject}: ${fault.error}',
        error: true,
      );
    });
  }

  /// Installs [installed] in place of the plugins hearing now, around the
  /// open document: the old set hears it close, the new set hears it open.
  /// What a reload of the project's plugins goes through, so a plugin
  /// installed again starts from the document as one installed with it.
  void reinstall(EditorPlugins installed) {
    final open = _open;
    close();
    plugins = installed;
    if (open != null) this.open(open);
  }

  /// Says [editing] opened, closing the document open before it first.
  void open(Editing editing) {
    if (!identical(_open, editing)) close();
    _open = editing;
    _events?.opened(editing);
  }

  /// Says the open document closed; nothing when none is open.
  void close() {
    final open = _open;
    if (open == null) return;
    _open = null;
    _events?.closed(open);
  }

  /// Says the selection, when it changed since it was last said.
  void noteSelection() {
    if (_open case final open?) _events?.noteSelection(open);
  }

  /// Says the open document is about to be written to [to].
  void saving({required String to}) =>
      _say((String path) => EditorDocumentSaving(path, to: to));

  /// Says the open document was written to [to].
  void saved({required String to}) =>
      _say((String path) => EditorDocumentSaved(path, to: to));

  /// Undoes the open document's last step and says so; the step's name, or
  /// null for nothing to undo.
  String? undo() => switch ((_open, _events)) {
    (final open?, final events?) => events.undo(open),
    (final open?, null) => _quietly(open, undo: true),
    _ => null,
  };

  /// Redoes the open document's last undone step and says so, as [undo].
  String? redo() => switch ((_open, _events)) {
    (final open?, final events?) => events.redo(open),
    (final open?, null) => _quietly(open, undo: false),
    _ => null,
  };

  /// Watches [run], the game played from this editor, and says when it
  /// comes up and when it stops after that; a run watched before is let go.
  ///
  /// Watching the run already watched changes nothing, so the screen hands
  /// over its run each time it plays or attaches, before it starts it.
  void watch(PlayedGame run) {
    if (identical(run, _watched)) return;
    _watched = run;
    unawaited(_watching?.cancel());
    _up = false;
    _watching = run.state.changes.listen((PlayState state) {
      switch (state) {
        case PlayRunning() when !_up:
          _up = true;
          _say(EditorPlayStarted.new);
        case PlayStopped() when _up:
          _up = false;
          _say(EditorPlayStopped.new);
        default:
          break;
      }
    });
  }

  /// Lets go of the run [watch] was given.
  void dispose() {
    unawaited(_watching?.cancel());
    _watching = null;
    _watched = null;
  }

  void _say(EditorEvent Function(String path) event) {
    if (_open case final open?) _events?.emit(event(open.path));
  }

  static String? _quietly(Editing open, {required bool undo}) {
    final history = open.history;
    final step = undo ? history.undoSays : history.redoSays;
    undo ? history.undo() : history.redo();
    return step;
  }
}
