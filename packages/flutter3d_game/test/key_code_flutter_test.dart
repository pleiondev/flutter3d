/// The one key table (`KeyCode`) is Flutter's numbering: what
/// `DesktopInput` binds under Flutter and what a window binds under
/// `dart run` are the same numbers, so a player's saved `key:<id>` reads the
/// same on either host.
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every key of the table is the Flutter key of that id', () {
    // Mutation: number a key of the table otherwise, and a binding saved
    // under Flutter names another key in a window, or none.
    final flutterNames = <String, LogicalKeyboardKey>{
      'space': LogicalKeyboardKey.space,
      'quoteSingle': LogicalKeyboardKey.quoteSingle,
      'comma': LogicalKeyboardKey.comma,
      'minus': LogicalKeyboardKey.minus,
      'period': LogicalKeyboardKey.period,
      'slash': LogicalKeyboardKey.slash,
      'semicolon': LogicalKeyboardKey.semicolon,
      'equal': LogicalKeyboardKey.equal,
      'bracketLeft': LogicalKeyboardKey.bracketLeft,
      'backslash': LogicalKeyboardKey.backslash,
      'bracketRight': LogicalKeyboardKey.bracketRight,
      'backquote': LogicalKeyboardKey.backquote,
      'escape': LogicalKeyboardKey.escape,
      'enter': LogicalKeyboardKey.enter,
      'tab': LogicalKeyboardKey.tab,
      'backspace': LogicalKeyboardKey.backspace,
      'insert': LogicalKeyboardKey.insert,
      'delete': LogicalKeyboardKey.delete,
      'arrowRight': LogicalKeyboardKey.arrowRight,
      'arrowLeft': LogicalKeyboardKey.arrowLeft,
      'arrowDown': LogicalKeyboardKey.arrowDown,
      'arrowUp': LogicalKeyboardKey.arrowUp,
      'pageUp': LogicalKeyboardKey.pageUp,
      'pageDown': LogicalKeyboardKey.pageDown,
      'home': LogicalKeyboardKey.home,
      'end': LogicalKeyboardKey.end,
      'capsLock': LogicalKeyboardKey.capsLock,
      'f1': LogicalKeyboardKey.f1,
      'f2': LogicalKeyboardKey.f2,
      'f3': LogicalKeyboardKey.f3,
      'f4': LogicalKeyboardKey.f4,
      'f5': LogicalKeyboardKey.f5,
      'f6': LogicalKeyboardKey.f6,
      'f7': LogicalKeyboardKey.f7,
      'f8': LogicalKeyboardKey.f8,
      'f9': LogicalKeyboardKey.f9,
      'f10': LogicalKeyboardKey.f10,
      'f11': LogicalKeyboardKey.f11,
      'f12': LogicalKeyboardKey.f12,
      'shiftLeft': LogicalKeyboardKey.shiftLeft,
      'controlLeft': LogicalKeyboardKey.controlLeft,
      'altLeft': LogicalKeyboardKey.altLeft,
      'metaLeft': LogicalKeyboardKey.metaLeft,
      'shiftRight': LogicalKeyboardKey.shiftRight,
      'controlRight': LogicalKeyboardKey.controlRight,
      'altRight': LogicalKeyboardKey.altRight,
      'metaRight': LogicalKeyboardKey.metaRight,
    };
    expect(KeyCode.named.keys.toSet(), flutterNames.keys.toSet());
    for (final MapEntry(:key, :value) in KeyCode.named.entries) {
      expect(value, flutterNames[key]!.keyId, reason: key);
    }
    expect(KeyCode.of('W'), LogicalKeyboardKey.keyW.keyId);
    expect(KeyCode.of('z'), LogicalKeyboardKey.keyZ.keyId);
    expect(KeyCode.of('0'), LogicalKeyboardKey.digit0.keyId);
    expect(KeyCode.of('9'), LogicalKeyboardKey.digit9.keyId);
  });

  test('the keyboard defaults are the window defaults', () {
    // DesktopInput writes them by KeyCode now; the ids a saved table holds
    // are the ones it held when they were LogicalKeyboardKey ids.
    final map = DesktopInput.addDefaultsTo(
      ActionMap(actions: ActionSet.common),
    );
    expect(
      map.buttons[InputSource.key(LogicalKeyboardKey.keyW.keyId)],
      GameAction.moveForward,
    );
    expect(
      map.buttons[InputSource.key(LogicalKeyboardKey.shiftLeft.keyId)],
      GameAction.sprint,
    );
    expect(
      map.buttons[InputSource.key(LogicalKeyboardKey.arrowUp.keyId)],
      GameAction.moveForward,
    );
  });
}
