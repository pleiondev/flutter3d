/// The editor's events for plugins: [EditorEvents], the registry a plugin
/// hears the selection, opening, saving, closing, play and undo through.
///
///     dart test test/editor_events_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:convert';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, InputState;
import 'package:test/test.dart';

final class _Scope extends PluginScope {
  _Scope(String id, this.rank)
    : manifest = PluginManifest(
        id: id,
        apiVersion: const PluginApiVersion(1, 0),
      );

  @override
  final PluginManifest manifest;

  @override
  int rank;

  final List<Registration> registrations = <Registration>[];

  @override
  void track(Registration registration) => registrations.add(registration);

  void switchOff() {
    for (final registration in registrations.reversed) {
      registration.cancel();
    }
    registrations.clear();
  }
}

/// A plugin that keeps every event it hears, by name.
final class _Listening extends Flutter3dPlugin {
  _Listening(this.heard);

  final List<String> heard;

  @override
  PluginManifest get manifest => PluginManifest(
    id: 'acme.listening',
    apiVersion: const PluginApiVersion(1, 0),
  );

  @override
  void install(PluginHost host) {
    host.maybeRegistry<EditorEventRegistry>()?.listen(
      (EditorEvent event) => heard.add(event.name),
    );
  }
}

Editing _open() => Editing.parse(
  jsonEncode(<String, Object?>{
    'version': 1,
    'name': 'test',
    'brushes': <Object?>[],
    'lights': <Object?>[],
    'entities': <Object?>[
      <String, Object?>{
        'type': 'boat',
        'id': 'boat-1',
        'at': <double>[1.0, 0.0, 0.0],
      },
      <String, Object?>{
        'type': 'torch',
        'id': 'torch-1',
        'at': <double>[4.0, 0.0, 0.0],
      },
    ],
  }),
  path: '/levels/test.json',
);

void main() {
  // Mutation: `EditorPieces.companions` without the events, so
  // `maybeRegistry` answers null.
  test('a plugin finds the events beside the pieces, and hears them', () {
    final heard = <String>[];
    final pieces = EditorPieces();
    EngineLoop(
      input: InputState(),
      registries: <PluginRegistry>[pieces],
      plugins: <Flutter3dPlugin>[_Listening(heard)],
    );
    final editing = _open();
    pieces.events
      ..opened(editing)
      ..emit(const EditorDocumentSaving('/levels/test.json', to: 'x'));
    expect(heard, <String>['document.opened', 'document.saving']);
  });

  // Mutation: listeners called in the order they were added, whoever
  // added them.
  test('the application hears first, then each plugin by its rank', () {
    final events = EditorEvents();
    final heard = <String>[];
    final second = _Scope('acme.second', 1);
    final first = _Scope('acme.first', 0);
    events.forPlugin(second).listen((_) => heard.add('second'));
    events.forPlugin(first).listen((_) => heard.add('first'));
    events.listen((_) => heard.add('application'));
    events.forPlugin(first).listen((_) => heard.add('first again'));
    events.emit(const EditorDocumentOpened('/levels/test.json'));
    expect(heard, <String>['application', 'first', 'first again', 'second']);
  });

  // Mutation: the scoped `listen` without `scope.track`.
  test('a plugin switched off hears nothing more', () {
    final events = EditorEvents();
    final scope = _Scope('acme.off', 0);
    final heard = <String>[];
    events.forPlugin(scope).onDocumentSaved((_) => heard.add('saved'));
    events.emit(const EditorDocumentSaved('/a.json', to: '/a.json'));
    scope.switchOff();
    events.emit(const EditorDocumentSaved('/a.json', to: '/a.json'));
    expect(heard, <String>['saved']);
  });

  // Mutation: `emit` without the try, so the first throw ends the round.
  test('a listener that throws costs its own hearing, and is reported', () {
    final faults = <PluginFaulted>[];
    final events = EditorEvents()..onFault(faults.add);
    final heard = <String>[];
    events.forPlugin(_Scope('acme.broken', 0)).listen((_) {
      throw StateError('broken');
    });
    events.forPlugin(_Scope('acme.fine', 1)).listen((EditorEvent e) {
      heard.add(e.name);
    });
    events.emit(const EditorDocumentClosed('/a.json'));
    expect(heard, <String>['document.closed']);
    final fault = faults.single;
    expect(fault.plugin, 'acme.broken');
    expect(fault.subject, 'document.closed');
    expect(fault.kind, PluginFaultKind.listener);
    expect(fault.quarantined, isFalse);
    expect(fault.error, isA<StateError>());
    expect(PluginFaultKind.byName('listener'), PluginFaultKind.listener);
  });

  // Mutation: the loop hearing only the registries it is handed, not their
  // companions, so the editor's events (a companion of its pieces) never
  // reach the bus; or `EditorEvents` without `PluginFaultSource`.
  test('a plugin listener that throws is published on the frame channel', () {
    final pieces = EditorPieces();
    final loop = EngineLoop(
      input: InputState(),
      registries: <PluginRegistry>[pieces],
    );
    final published = <PluginFaulted>[];
    loop.events.onFrame<PluginFaulted>('test', (d) => published.add(d.event));
    pieces.events.forPlugin(_Scope('acme.broken', 0)).listen((_) {
      throw StateError('broken');
    });
    pieces.events.emit(const EditorDocumentClosed('/a.json'));
    loop.frame(0.0);
    expect(published.single.plugin, 'acme.broken');
    expect(published.single.kind, PluginFaultKind.listener);
  });

  // Mutation: `_only` not narrowing, so every `on…` hears every event.
  test('each on… hears its own event and no other', () {
    final events = EditorEvents();
    final heard = <String>[];
    events
      ..onSelectionChanged((_) => heard.add('selection'))
      ..onDocumentOpened((_) => heard.add('opened'))
      ..onDocumentSaving((_) => heard.add('saving'))
      ..onDocumentSaved((_) => heard.add('saved'))
      ..onDocumentClosed((_) => heard.add('closed'))
      ..onPlayStarted((_) => heard.add('play started'))
      ..onPlayStopped((_) => heard.add('play stopped'))
      ..onUndone((_) => heard.add('undone'))
      ..onRedone((_) => heard.add('redone'));
    const path = '/a.json';
    for (final event in <EditorEvent>[
      EditorSelectionChanged(path, selection: const <EditorSelectedPiece>[]),
      const EditorDocumentOpened(path),
      const EditorDocumentSaving(path, to: path),
      const EditorDocumentSaved(path, to: path),
      const EditorDocumentClosed(path),
      const EditorPlayStarted(path),
      const EditorPlayStopped(path),
      const EditorUndone(path, step: 'move'),
      const EditorRedone(path, step: 'move'),
    ]) {
      events.emit(event);
    }
    expect(heard, <String>[
      'selection',
      'opened',
      'saving',
      'saved',
      'closed',
      'play started',
      'play stopped',
      'undone',
      'redone',
    ]);
  });

  group('the selection', () {
    // Mutation: `noteSelection` emitting whether or not anything changed.
    test('is said when it changes, and only then', () {
      final events = EditorEvents();
      final heard = <List<EditorSelectedPiece>>[];
      events.onSelectionChanged(
        (EditorSelectionChanged e) => heard.add(e.selection),
      );
      final editing = _open();
      events.opened(editing);
      expect(events.noteSelection(editing), isFalse);
      editing.select(Piece.entity, 0);
      expect(events.noteSelection(editing), isTrue);
      expect(events.noteSelection(editing), isFalse);
      editing.toggle(Piece.entity, 1);
      events.noteSelection(editing);
      editing.select(null, null);
      events.noteSelection(editing);
      expect(heard, <List<EditorSelectedPiece>>[
        const <EditorSelectedPiece>[
          EditorSelectedPiece(kind: 'entity', index: 0, id: 'boat-1'),
        ],
        const <EditorSelectedPiece>[
          EditorSelectedPiece(kind: 'entity', index: 0, id: 'boat-1'),
          EditorSelectedPiece(kind: 'entity', index: 1, id: 'torch-1'),
        ],
        const <EditorSelectedPiece>[],
      ]);
    });

    // Mutation: `undo` without noting the selection after the step.
    test('an undo that takes the selected thing away says both', () {
      final events = EditorEvents();
      final heard = <String>[];
      events.listen((EditorEvent e) => heard.add('$e'));
      final editing = _open();
      events.opened(editing);
      editing.select(Piece.entity, 0);
      expect(editing.history.run(const Duplicate()), isTrue);
      events.noteSelection(editing);
      heard.clear();
      expect(events.undo(editing), isNotNull);
      expect(heard, <String>[
        'history.undone /levels/test.json',
        'selection.changed /levels/test.json',
      ]);
      // The copy comes back, unselected: the selection did not change.
      expect(events.redo(editing), isNotNull);
      expect(heard.last, 'history.redone /levels/test.json');
    });

    // Mutation: `undo` emitting for an empty history.
    test('nothing to undo says nothing', () {
      final events = EditorEvents();
      final heard = <EditorEvent>[];
      events.listen(heard.add);
      final editing = _open();
      expect(events.undo(editing), isNull);
      expect(events.redo(editing), isNull);
      expect(heard, isEmpty);
    });
  });

  // Mutation: `toJson` without `details`.
  test('an event reads as JSON by its word', () {
    final changed = EditorSelectionChanged(
      '/a.json',
      selection: const <EditorSelectedPiece>[
        EditorSelectedPiece(kind: 'brush', index: 2),
      ],
    );
    expect(changed.toJson(), <String, Object?>{
      'event': 'selection.changed',
      'path': '/a.json',
      'selection': <Object?>[
        <String, Object?>{'kind': 'brush', 'index': 2},
      ],
    });
    expect(
      const EditorUndone('/a.json', step: 'move').toJson(),
      <String, Object?>{
        'event': 'history.undone',
        'path': '/a.json',
        'step': 'move',
      },
    );
  });

  // Mutation: `EditorSelectedPiece.index` a required `int` again, so a
  // brush face has to invent a row; or `toJson` writing `index: null`.
  test('a piece that is no row is named by its id alone', () {
    const face = EditorSelectedPiece(kind: 'face', id: 'wall-3.face-2');
    expect(face.index, isNull);
    expect(face.toJson(), <String, Object?>{
      'kind': 'face',
      'id': 'wall-3.face-2',
    });
    expect('$face', 'face (wall-3.face-2)');
    expect(
      face,
      isNot(
        const EditorSelectedPiece(kind: 'face', index: 0, id: 'wall-3.face-2'),
      ),
    );
  });

  // Mutation: `EditorEvent.path` a `String` again, so an event about the
  // project has to invent a document; or `toJson` writing `path: null`.
  test('an event about no one document carries no path', () {
    final events = EditorEvents();
    final heard = <EditorEvent>[];
    events.listen(heard.add);
    events.emit(const _ProjectOpened());
    final event = heard.single;
    expect(event.path, isNull);
    expect(event.toJson(), <String, Object?>{
      'event': 'project.opened',
      'root': '/game',
    });
    expect('$event', 'project.opened');
    // A document event still hands its reader a String.
    final String closed = const EditorDocumentClosed('/a.json').path;
    expect(closed, '/a.json');
  });
}

/// An event a later editor might say, about the project rather than one
/// document.
final class _ProjectOpened extends EditorEvent {
  const _ProjectOpened() : super(null);

  @override
  String get name => 'project.opened';

  @override
  Map<String, Object?> get details => const <String, Object?>{'root': '/game'};
}
