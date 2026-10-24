/// The editor's [EditorEventRegistry]: what happens to the document, said
/// to the application and to every plugin listening.
library;

import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import 'editing.dart';

/// A listener that threw while hearing [event]: whose it was, and what it
/// threw.
final class EditorEventFault {
  /// [plugin]'s listener threw [error] while hearing [event]; [plugin] is
  /// null for one the application added.
  const EditorEventFault({
    required this.event,
    required this.plugin,
    required this.error,
    required this.stackTrace,
  });

  /// What it was hearing.
  final EditorEvent event;

  /// The id of the plugin whose listener it was, or null for the
  /// application's.
  final String? plugin;

  /// What it threw.
  final Object error;

  /// Where.
  final StackTrace stackTrace;

  @override
  String toString() =>
      '${plugin == null ? 'the application' : 'plugin "$plugin"'} threw '
      'hearing ${event.name}: $error';
}

/// What happens to an editor's document, said to whoever listens: the slot a
/// plugin finds with `host.maybeRegistry<EditorEventRegistry>()`, which
/// `EditorPieces` brings along as a companion, as it brings `EditorHints`.
///
/// **The editor says it; this hands it on.** An editor calls [emit] (or one
/// of [opened], [closed], [noteSelection], [undo] and [redo], which make
/// the event from the document) at each moment the event names: the editor
/// application from its keys and panels, the MCP editor server from its
/// tools. Listeners hear it in order, the application's first, then each
/// plugin's by install order, and a listener that throws is reported to
/// [onFault] and costs nobody else their hearing.
///
/// **The selection is said when it differs**, not each time something
/// selects: [noteSelection] compares what is selected now with what it last
/// said for the document, so an editor calls it after anything that may
/// have changed the selection (a click, a tool, an undo) and a plugin hears
/// one event per change.
final class EditorEvents extends EditorEventRegistry {
  /// An editor's registry, with no listeners.
  EditorEvents() : _store = _EventStore(), _scope = null;

  EditorEvents._scoped(EditorEvents root, PluginScope scope)
    : _store = root._store,
      _scope = scope;

  final _EventStore _store;
  final PluginScope? _scope;

  /// Hears each listener that throws, with the event and its plugin, until
  /// the answer is cancelled; the editor application writes it to its
  /// console. With nobody hearing, a throw goes unsaid, though it still
  /// costs only that listener. Shared by every plugin's view.
  Registration onFault(void Function(EditorEventFault fault) hear) {
    _store.faults.add(hear);
    return Registration(() => _store.faults.remove(hear));
  }

  @override
  Registration listen(void Function(EditorEvent event) listener) {
    final added = _Listener(listener, _scope, _store.sequence++);
    _store.listeners.add(added);
    final registration = Registration(() => _store.listeners.remove(added));
    _scope?.track(registration);
    return registration;
  }

  /// Says [event] to every listener, in order.
  void emit(EditorEvent event) {
    final ordered = List<_Listener>.of(_store.listeners)
      ..sort(_Listener.compare);
    for (final listener in ordered) {
      // Withdrawn by an earlier listener during this round: not heard.
      if (!_store.listeners.contains(listener)) continue;
      try {
        listener.hear(event);
      } on Object catch (error, stackTrace) {
        final fault = EditorEventFault(
          event: event,
          plugin: listener.scope?.manifest.id,
          error: error,
          stackTrace: stackTrace,
        );
        for (final hear in List.of(_store.faults)) {
          hear(fault);
        }
      }
    }
  }

  /// Says [editing] opened, and takes what it has selected as what the next
  /// [noteSelection] compares with.
  void opened(Editing editing) {
    _store.selections[editing.path] = selectionOf(editing);
    emit(EditorDocumentOpened(editing.path));
  }

  /// Says [editing] closed, and forgets what it had selected.
  void closed(Editing editing) {
    _store.selections.remove(editing.path);
    emit(EditorDocumentClosed(editing.path));
  }

  /// Says what [editing] has selected when it differs from what was last
  /// said for it, and answers whether it said anything.
  bool noteSelection(Editing editing) {
    final now = selectionOf(editing);
    final before = _store.selections[editing.path] ?? const [];
    if (_same(before, now)) return false;
    _store.selections[editing.path] = now;
    emit(EditorSelectionChanged(editing.path, selection: now));
    return true;
  }

  /// Takes back [editing]'s last step and says so, then what is selected
  /// after it when that changed; answers the step's name, or null when
  /// there was nothing to undo and nothing was said.
  String? undo(Editing editing) {
    final step = editing.history.undoSays;
    if (step == null) return null;
    editing.history.undo();
    emit(EditorUndone(editing.path, step: step));
    noteSelection(editing);
    return step;
  }

  /// Makes [editing]'s last undone step again and says so, as [undo] does.
  String? redo(Editing editing) {
    final step = editing.history.redoSays;
    if (step == null) return null;
    editing.history.redo();
    emit(EditorRedone(editing.path, step: step));
    noteSelection(editing);
    return step;
  }

  /// What [editing] has selected, in the words an event carries: the
  /// primary first, each with its list's name, its index and its id.
  static List<EditorSelectedPiece> selectionOf(Editing editing) =>
      <EditorSelectedPiece>[
        for (final picked in editing.selection)
          EditorSelectedPiece(
            kind: picked.kind.name,
            index: picked.index,
            id: editing.idOf(picked),
          ),
      ];

  static bool _same(List<EditorSelectedPiece> a, List<EditorSelectedPiece> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  EditorEvents forPlugin(PluginScope scope) =>
      EditorEvents._scoped(this, scope);
}

/// What an [EditorEvents] and all its scoped views share.
final class _EventStore {
  final List<_Listener> listeners = <_Listener>[];
  final Map<String, List<EditorSelectedPiece>> selections =
      <String, List<EditorSelectedPiece>>{};
  final List<void Function(EditorEventFault fault)> faults =
      <void Function(EditorEventFault fault)>[];
  int sequence = 0;
}

final class _Listener {
  _Listener(this.hear, this.scope, this.sequence);

  final void Function(EditorEvent event) hear;
  final PluginScope? scope;
  final int sequence;

  int get rank => scope?.rank ?? -1;

  /// The application's first, then by rank, then as added; the rank read
  /// now, so a reorder of the plugins reorders who hears first.
  static int compare(_Listener a, _Listener b) {
    final byRank = a.rank.compareTo(b.rank);
    return byRank != 0 ? byRank : a.sequence.compareTo(b.sequence);
  }
}
