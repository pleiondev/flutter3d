/// The editor runs a plugin's command through `PluginCommand.applyIn`,
/// handing it an `EditorCommandContext`; a command written against
/// 1.0.0-rc.2, with only `apply`, runs as it did.
///
///     dart test test/plugin_command_context_test.dart
///
/// Mutation: call `command.apply(editing)` for every command in
/// `EditorHistory.run` again, and the first test finds the context never
/// handed over and the command's step missing.
library;

import 'dart:convert';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Overrides only what a 1.0.0-rc.3 command can: `applyIn`.
final class _Raise extends PluginCommand {
  _Raise();

  final List<EditorCommandContext> heard = <EditorCommandContext>[];

  @override
  String get name => 'boats.raise';

  @override
  String get says => 'raise';

  @override
  Map<String, Object?> get arguments => const <String, Object?>{};

  @override
  bool applyIn(EditorCommandContext context) {
    heard.add(context);
    context.editing.nudgeAll(Vector3(0.0, 1.0, 0.0));
    return true;
  }

  @override
  bool apply(Editing editing) => false;
}

/// A command as rc.2 wrote them: `apply` alone.
final class _Lift extends PluginCommand {
  const _Lift();

  @override
  String get name => 'boats.lift';

  @override
  String get says => 'lift';

  @override
  Map<String, Object?> get arguments => const <String, Object?>{};

  @override
  bool apply(Editing editing) {
    editing.nudgeAll(Vector3(0.0, 2.0, 0.0));
    return true;
  }
}

Editing _open() => Editing.parse(
  jsonEncode(<String, Object?>{
    'version': 1,
    'name': 'test',
    'brushes': <Object?>[
      <String, Object?>{
        'at': <double>[0.0, 0.0, 0.0],
        'size': <double>[2.0, 2.0, 2.0],
        'material': 'stone',
      },
    ],
  }),
  path: '/levels/test.json',
)..select(Piece.brush, 0);

void main() {
  test('the history runs a plugin command through applyIn, with the '
      'session in its context, as one step of undo', () {
    final editing = _open();
    final raise = _Raise();

    expect(editing.history.run(raise), isTrue);
    expect(raise.heard.single.editing, same(editing));
    expect(editing.brush!.center.y, 1.0);
    expect(editing.history.undoSays, 'raise');
    editing.history.undo();
    expect(editing.brush!.center.y, 0.0);
  });

  test('a command with only apply runs through the default applyIn', () {
    final editing = _open();

    expect(editing.history.run(const _Lift()), isTrue);
    expect(editing.brush!.center.y, 2.0);
    expect(
      const _Lift().applyIn(EditorCommandContext(editing: editing)),
      isTrue,
    );
    expect(editing.brush!.center.y, 4.0);
  });
}
