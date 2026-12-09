/// The window's keys, mouse and gamepads, written into the engine's one
/// input model.
library;

import 'dart:math' as math;

import 'package:flutter3d_sim/flutter3d_sim.dart'
    show GameAction, InputState, KeyCode;
import 'package:vector_math/vector_math.dart' show Vector2;

import 'window_events.dart';

/// Translates what a window and its gamepads report into an [InputState]:
/// keys and buttons into the actions they are bound to, the mouse's
/// movement while the cursor is captured and the right stick into the look,
/// the left stick into the movement axis.
///
/// **Edges, not levels.** A key's repeat is not a press, and a key that
/// comes up while another program had the keyboard never says so: when the
/// window loses focus, every key it saw go down is let go, so the player
/// does not walk on by themselves. Only what this translator pressed is
/// released, so another device holding the same action keeps it held.
final class WindowInput {
  /// A translator writing into [input], keys bound by [keys] and gamepad
  /// buttons by [gamepadButtons].
  ///
  /// [deadZone] is the share of a stick's travel, from nought to one, that
  /// reads as rest. [stickLook] is how far the right stick held over turns
  /// the look each second, in the screen units the mouse reports.
  WindowInput(
    this.input, {
    Map<int, GameAction>? keys,
    Map<int, GameAction>? gamepadButtons,
    this.deadZone = 0.2,
    this.stickLook = 900.0,
  }) : keys = Map<int, GameAction>.unmodifiable(keys ?? defaultKeys),
       gamepadButtons = Map<int, GameAction>.unmodifiable(
         gamepadButtons ?? defaultGamepadButtons,
       );

  /// What WASD, the arrows, shift, space and E are bound to by default, by
  /// [KeyCode]: the keys `flutter3d_game`'s `DesktopInput` binds under
  /// Flutter, by the same numbers.
  static final Map<int, GameAction> defaultKeys = <int, GameAction>{
    KeyCode.of('W'): GameAction.moveForward,
    KeyCode.arrowUp: GameAction.moveForward,
    KeyCode.of('S'): GameAction.moveBack,
    KeyCode.arrowDown: GameAction.moveBack,
    KeyCode.of('A'): GameAction.moveLeft,
    KeyCode.arrowLeft: GameAction.moveLeft,
    KeyCode.of('D'): GameAction.moveRight,
    KeyCode.arrowRight: GameAction.moveRight,
    KeyCode.shiftLeft: GameAction.sprint,
    KeyCode.space: GameAction.jump,
    KeyCode.of('E'): GameAction.use,
  };

  /// What a gamepad's buttons are bound to by default: the bottom face
  /// button jumps, the left one uses, the left stick pressed in sprints.
  static const Map<int, GameAction> defaultGamepadButtons = <int, GameAction>{
    WindowGamepadButton.a: GameAction.jump,
    WindowGamepadButton.x: GameAction.use,
    WindowGamepadButton.leftThumb: GameAction.sprint,
  };

  /// What the events are written into.
  final InputState input;

  /// Each key's action, by [KeyCode]: the window's GLFW numbers are crossed
  /// into it, so a table written for a Flutter view binds the same keys
  /// here.
  final Map<int, GameAction> keys;

  /// Each gamepad button's action, by [WindowGamepadButton] index.
  final Map<int, GameAction> gamepadButtons;

  /// The share of a stick's travel, from nought to one, that reads as rest.
  final double deadZone;

  /// How far the right stick held all the way over turns the look in a
  /// second, in screen units.
  final double stickLook;

  /// Whether the cursor is captured: only then does the mouse's movement
  /// turn the look. Whoever captures the cursor says so here.
  bool isCursorCaptured = false;

  final Set<int> _keysDown = <int>{};
  final Map<int, Set<int>> _padButtonsDown = <int, Set<int>>{};
  double? _lastX;
  double? _lastY;
  bool _stickMoved = false;

  /// Writes [event] into [input].
  void handle(WindowEvent event) {
    switch (event) {
      case WindowKeyEvent(:final code?, :final isDown, :final isRepeat):
        if (isRepeat) return;
        final action = keys[code];
        if (action == null) return;
        if (isDown) {
          if (_keysDown.add(code)) input.press(action);
        } else if (_keysDown.remove(code)) {
          input.release(action);
        }
      case WindowCursorEvent(:final x, :final y):
        final lastX = _lastX;
        final lastY = _lastY;
        _lastX = x;
        _lastY = y;
        if (!isCursorCaptured || lastX == null || lastY == null) return;
        input.addLook(x - lastX, y - lastY);
      case WindowFocusEvent(isFocused: false):
        releaseAll();
      default:
        // Buttons, the wheel, a resize, a close, focus gained: the app's,
        // not an action's.
        return;
    }
  }

  /// Forgets where the cursor was, so the next movement is measured from
  /// where it is then: what a capture or a release of the cursor calls, as
  /// the cursor jumps.
  void resetCursor() {
    _lastX = null;
    _lastY = null;
  }

  /// Writes the gamepads as they stand into [input], over [seconds] of
  /// frame time: the buttons that went down or up since the last call, the
  /// left stick as the movement axis, the right stick turning the look.
  ///
  /// The first pad with a stick off rest moves; a pad that is gone lets go
  /// of what it held.
  void handleGamepads(List<GamepadState> pads, double seconds) {
    final present = <int>{for (final pad in pads) pad.slot};
    for (final slot in _padButtonsDown.keys.toList()) {
      if (present.contains(slot)) continue;
      for (final button in _padButtonsDown.remove(slot)!) {
        final action = gamepadButtons[button];
        if (action != null) input.release(action);
      }
    }
    var moved = false;
    for (final pad in pads) {
      final down = _padButtonsDown.putIfAbsent(pad.slot, () => <int>{});
      for (final MapEntry(key: button, value: action)
          in gamepadButtons.entries) {
        final isDown = pad.isDown(button);
        if (isDown && down.add(button)) input.press(action);
        if (!isDown && down.remove(button)) input.release(action);
      }
      if (moved) continue;
      final move = stickWithDeadZone(
        pad.axes[WindowGamepadAxis.leftX],
        pad.axes[WindowGamepadAxis.leftY],
        deadZone,
      );
      final look = stickWithDeadZone(
        pad.axes[WindowGamepadAxis.rightX],
        pad.axes[WindowGamepadAxis.rightY],
        deadZone,
      );
      if (move.x != 0.0 || move.y != 0.0) {
        // The pad's down is positive; the movement axis's forward is.
        input.setStickAxis(move.x, -move.y);
        moved = true;
      }
      if (look.x != 0.0 || look.y != 0.0) {
        input.addLook(
          look.x * stickLook * seconds,
          look.y * stickLook * seconds,
        );
      }
    }
    if (!moved && _stickMoved) input.setStickAxis(0.0, 0.0);
    _stickMoved = moved;
  }

  /// Lets go of every key and button this translator pressed.
  void releaseAll() {
    for (final key in _keysDown) {
      final action = keys[key];
      if (action != null) input.release(action);
    }
    _keysDown.clear();
    for (final buttons in _padButtonsDown.values) {
      for (final button in buttons) {
        final action = gamepadButtons[button];
        if (action != null) input.release(action);
      }
      buttons.clear();
    }
    if (_stickMoved) input.setStickAxis(0.0, 0.0);
    _stickMoved = false;
  }
}

/// A stick at ([x], [y]) with the inner [deadZone] of its travel read as
/// rest and the rest rescaled to start from nought, so the smallest push
/// past it is a small movement rather than a jump; never longer than one.
/// [deadZone] is a share of the travel, from nought to one.
Vector2 stickWithDeadZone(double x, double y, double deadZone) {
  final length = math.sqrt(x * x + y * y);
  if (length <= deadZone || length == 0.0) return Vector2.zero();
  final scaled = math.min(1.0, (length - deadZone) / (1.0 - deadZone));
  return Vector2(x / length * scaled, y / length * scaled);
}
