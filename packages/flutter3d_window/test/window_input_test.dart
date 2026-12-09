/// A window's keys, mouse and gamepads, written into the input model: what
/// each event presses, releases and turns, without a window.
library;

import 'package:flutter3d_sim/flutter3d_sim.dart'
    show GameAction, InputState, KeyCode;
import 'package:flutter3d_window/flutter3d_window.dart';
import 'package:test/test.dart';

GamepadState _pad({
  int slot = 0,
  double leftX = 0.0,
  double leftY = 0.0,
  double rightX = 0.0,
  double rightY = 0.0,
  Set<int> down = const <int>{},
}) => GamepadState(
  slot: slot,
  axes: <double>[leftX, leftY, rightX, rightY, -1.0, -1.0],
  buttons: <bool>[for (var b = 0; b < 15; b++) down.contains(b)],
);

void main() {
  late InputState input;
  late WindowInput window;

  setUp(() {
    input = InputState();
    window = WindowInput(input);
  });

  test('WASD and the arrows hold the movement actions', () {
    // Mutation: bind W to another action, or drop the arrows, and walking
    // forward reads nothing.
    window.handle(WindowKeyEvent(WindowKey.of('w'), isDown: true));
    expect(input.held(GameAction.moveForward), isTrue);
    expect(input.moveAxis.y, 1.0);
    window
      ..handle(const WindowKeyEvent(WindowKey.up, isDown: true))
      ..handle(WindowKeyEvent(WindowKey.of('W'), isDown: false));
    expect(
      input.held(GameAction.moveForward),
      isTrue,
      reason: 'the up arrow still holds it',
    );
    window.handle(const WindowKeyEvent(WindowKey.up, isDown: false));
    expect(input.held(GameAction.moveForward), isFalse);
    window.handle(WindowKeyEvent(WindowKey.of('d'), isDown: true));
    expect(input.moveAxis.x, 1.0);
  });

  test('a repeat is not a press, and an unbound key is nothing', () {
    // Mutation: press on every repeat, and the action's holds pile up so
    // one release no longer lets it go.
    final w = WindowKey.of('W');
    window
      ..handle(WindowKeyEvent(w, isDown: true))
      ..handle(WindowKeyEvent(w, isDown: true, isRepeat: true))
      ..handle(WindowKeyEvent(w, isDown: true, isRepeat: true))
      ..handle(WindowKeyEvent(w, isDown: false));
    expect(input.held(GameAction.moveForward), isFalse);
    window.handle(WindowKeyEvent(WindowKey.of('Q'), isDown: true));
    expect(input.heldNow, isEmpty);
  });

  test('losing focus lets go of what the window pressed, and only that', () {
    // Mutation: ignore focus, and a key let go while another program had
    // the keyboard walks the player on by themselves.
    input.press(GameAction.jump); // another device's
    window
      ..handle(WindowKeyEvent(WindowKey.of('W'), isDown: true))
      ..handle(const WindowKeyEvent(WindowKey.leftShift, isDown: true))
      ..handle(const WindowFocusEvent(isFocused: false));
    expect(input.held(GameAction.moveForward), isFalse);
    expect(input.held(GameAction.sprint), isFalse);
    expect(input.held(GameAction.jump), isTrue);
    // The key's own release, arriving late, changes nothing.
    window.handle(WindowKeyEvent(WindowKey.of('W'), isDown: false));
    expect(input.held(GameAction.moveForward), isFalse);
  });

  test('the mouse turns the look only while the cursor is captured', () {
    // Mutation: add the cursor's position rather than its movement, or
    // turn while the cursor is free, and the view spins on the first move.
    window
      ..handle(const WindowCursorEvent(100.0, 100.0))
      ..handle(const WindowCursorEvent(130.0, 90.0));
    expect(input.lookDelta.x, 0.0);
    window
      ..isCursorCaptured = true
      ..resetCursor()
      ..handle(const WindowCursorEvent(500.0, 500.0))
      ..handle(const WindowCursorEvent(510.0, 496.0))
      ..handle(const WindowCursorEvent(515.0, 497.0));
    expect(input.lookDelta.x, 15.0);
    expect(input.lookDelta.y, -3.0);
  });

  test('the left stick walks past its dead zone, forward up', () {
    // Mutation: drop the dead zone, or keep the pad's down-positive y, and
    // a resting stick drifts or pushing it up walks backwards.
    window.handleGamepads(<GamepadState>[_pad(leftX: 0.1, leftY: -0.1)], 0.016);
    expect(input.moveAxis.length, 0.0);
    window.handleGamepads(<GamepadState>[_pad(leftY: -1.0)], 0.016);
    expect(input.moveAxis.y, closeTo(1.0, 1e-9));
    window.handleGamepads(<GamepadState>[_pad()], 0.016);
    expect(input.moveAxis.length, 0.0, reason: 'back to rest, it stops');
  });

  test('a dead zone rescales the stick from nought', () {
    // Mutation: return the raw stick past the dead zone, and the smallest
    // push past it jumps to a fifth of full speed.
    final small = stickWithDeadZone(0.0, 0.25, 0.2);
    expect(small.x, 0.0);
    expect(small.y, closeTo(0.0625, 1e-9));
    expect(stickWithDeadZone(0.0, 1.0, 0.2).y, closeTo(1.0, 1e-9));
    expect(stickWithDeadZone(0.15, 0.0, 0.2).length, 0.0);
  });

  test('pad buttons press on their edges, and a pad that goes lets go', () {
    // Mutation: press while held rather than when it goes down, or forget a
    // pad that disconnected, and jump stays held for ever.
    window.handleGamepads(<GamepadState>[
      _pad(down: <int>{WindowGamepadButton.a}),
    ], 0.016);
    expect(input.held(GameAction.jump), isTrue);
    window.handleGamepads(<GamepadState>[
      _pad(down: <int>{WindowGamepadButton.a}),
    ], 0.016);
    window.handleGamepads(<GamepadState>[_pad()], 0.016);
    expect(
      input.held(GameAction.jump),
      isFalse,
      reason: 'one press, one release',
    );
    window.handleGamepads(<GamepadState>[
      _pad(slot: 2, down: <int>{WindowGamepadButton.x}),
    ], 0.016);
    expect(input.held(GameAction.use), isTrue);
    window.handleGamepads(const <GamepadState>[], 0.016);
    expect(input.held(GameAction.use), isFalse);
  });

  test('the right stick turns the look by the frame time', () {
    // Mutation: ignore the frame time, and the look turns faster the
    // faster the frames come.
    window.handleGamepads(<GamepadState>[_pad(rightX: 1.0)], 0.5);
    expect(input.lookDelta.x, closeTo(window.stickLook * 0.5, 1e-9));
  });

  test('the standard layout is GLFW\'s, index for index', () {
    // Mutation: renumber a button or an axis, and a pad's A reads as
    // another button, or its triggers as a stick. GLFW 3.4's glfw3.h,
    // GLFW_GAMEPAD_BUTTON_* and GLFW_GAMEPAD_AXIS_*.
    expect(<int>[
      WindowGamepadButton.a,
      WindowGamepadButton.b,
      WindowGamepadButton.x,
      WindowGamepadButton.y,
      WindowGamepadButton.leftBumper,
      WindowGamepadButton.rightBumper,
      WindowGamepadButton.back,
      WindowGamepadButton.start,
      WindowGamepadButton.guide,
      WindowGamepadButton.leftThumb,
      WindowGamepadButton.rightThumb,
      WindowGamepadButton.dpadUp,
      WindowGamepadButton.dpadRight,
      WindowGamepadButton.dpadDown,
      WindowGamepadButton.dpadLeft,
    ], List<int>.generate(15, (i) => i));
    expect(<int>[
      WindowGamepadAxis.leftX,
      WindowGamepadAxis.leftY,
      WindowGamepadAxis.rightX,
      WindowGamepadAxis.rightY,
      WindowGamepadAxis.leftTrigger,
      WindowGamepadAxis.rightTrigger,
    ], List<int>.generate(6, (i) => i));
  });

  test('triggers, the d-pad and unbound buttons do nothing by default', () {
    // Mutation: read a trigger as a stick, or bind every button, and a
    // pad at rest with its triggers pulled walks or jumps.
    final pad = GamepadState(
      slot: 0,
      axes: const <double>[0.0, 0.0, 0.0, 0.0, 1.0, 1.0],
      buttons: <bool>[
        for (var b = 0; b < 15; b++)
          b != WindowGamepadButton.a &&
              b != WindowGamepadButton.x &&
              b != WindowGamepadButton.leftThumb,
      ],
    );
    window.handleGamepads(<GamepadState>[pad], 0.016);
    expect(input.moveAxis.length, 0.0);
    expect(input.lookDelta.length, 0.0);
    expect(input.heldNow, isEmpty);
  });

  test('a pad\'s buttons bind as a game asks, in place of the defaults', () {
    // Mutation: merge the game's buttons into the defaults, or ignore
    // them, and a game cannot move jump off A.
    final bound = WindowInput(
      input,
      gamepadButtons: const <int, GameAction>{
        WindowGamepadButton.rightBumper: GameAction.sprint,
      },
    );
    bound.handleGamepads(<GamepadState>[
      _pad(down: <int>{WindowGamepadButton.a, WindowGamepadButton.rightBumper}),
    ], 0.016);
    expect(input.held(GameAction.sprint), isTrue);
    expect(input.held(GameAction.jump), isFalse);
  });

  test('the first pad off rest walks, and a second does not add to it', () {
    // Mutation: sum the pads, or let the last one win, and two pads
    // connected walk at twice the speed or the idle one stops the walker.
    window.handleGamepads(<GamepadState>[
      _pad(),
      _pad(slot: 1, leftX: 1.0),
      _pad(slot: 2, leftX: -1.0),
    ], 0.016);
    expect(input.moveAxis.x, closeTo(1.0, 1e-9));
    expect(input.moveAxis.y, 0.0);
  });

  test('a button past the pad\'s own is not down', () {
    // Mutation: index the list unchecked, and a pad reporting fewer
    // buttons throws in the middle of a frame.
    final pad = GamepadState(
      slot: 0,
      axes: const <double>[0.0, 0.0, 0.0, 0.0, -1.0, -1.0],
      buttons: const <bool>[true],
    );
    expect(pad.isDown(WindowGamepadButton.a), isTrue);
    expect(pad.isDown(WindowGamepadButton.dpadLeft), isFalse);
  });

  test('a binding is by the one key table, which a Flutter view shares', () {
    // Mutation: look the GLFW number up in the bindings rather than its
    // KeyCode, and a table written for Flutter binds nothing here.
    final bound = WindowInput(
      input,
      keys: <int, GameAction>{KeyCode.of('J'): GameAction.jump},
    );
    final glfwJ = WindowKey.of('J');
    expect(KeyCode.of('J'), isNot(glfwJ));
    bound.handle(WindowKeyEvent(glfwJ, isDown: true));
    expect(input.held(GameAction.jump), isTrue);
    expect(
      const WindowKeyEvent(WindowKey.escape, isDown: true).code,
      KeyCode.escape,
    );
    expect(const WindowKeyEvent(-1, isDown: true).code, isNull);
    bound.handle(const WindowKeyEvent(-1, isDown: true));
    bound.handle(WindowKeyEvent(glfwJ, isDown: false));
    expect(input.held(GameAction.jump), isFalse);
  });
}
