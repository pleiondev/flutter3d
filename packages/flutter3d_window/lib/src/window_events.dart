/// What a window says happened, as plain values: keys, buttons, the
/// cursor, a resize, a request to close, focus — and what a gamepad holds.
///
/// **No `dart:ffi` here**, so a test writes these by hand and hands them
/// to `WindowInput` without a window.
library;

import 'package:flutter3d_sim/flutter3d_sim.dart' show KeyCode;

/// One thing the window reported since the last poll.
///
/// **An abstract final hierarchy, opened by a minor.** A kind a later
/// version reports is a class added here; a switch over the kinds keeps a
/// default.
abstract final class WindowEvent {
  /// For the event kinds below.
  const WindowEvent();
}

/// A key went down, came up, or repeated while held.
final class WindowKeyEvent extends WindowEvent {
  /// [key] (a [WindowKey] code) went down when [isDown], up otherwise;
  /// [isRepeat] when the system repeated a held key.
  const WindowKeyEvent(
    this.key, {
    required this.isDown,
    this.isRepeat = false,
    this.modifiers = 0,
  });

  /// The key, by GLFW's code: a [WindowKey] constant, or the upper-case
  /// letter's or digit's character code.
  final int key;

  /// The key in the engine's one table, [KeyCode], which a Flutter view
  /// numbers its keys by too; null for a key the table does not hold.
  int? get code => KeyCode.fromGlfw(key);

  /// Whether the key went down (or repeated) rather than up.
  final bool isDown;

  /// Whether the system repeated a key already held.
  final bool isRepeat;

  /// The modifier keys held, as GLFW's bits: shift 1, control 2, alt 4,
  /// super 8.
  final int modifiers;

  @override
  String toString() =>
      'WindowKeyEvent($key, ${isDown ? (isRepeat ? 'repeat' : 'down') : 'up'})';
}

/// A mouse button went down or came up.
final class WindowMouseButtonEvent extends WindowEvent {
  /// [button] (a [WindowMouseButton] index) went down when [isDown].
  const WindowMouseButtonEvent(this.button, {required this.isDown});

  /// The button: [WindowMouseButton.left], `right` or `middle`, or a higher
  /// index for the others.
  final int button;

  /// Whether it went down rather than up.
  final bool isDown;
}

/// The cursor is somewhere new.
final class WindowCursorEvent extends WindowEvent {
  /// The cursor at ([x], [y]).
  const WindowCursorEvent(this.x, this.y);

  /// Where the cursor is across the window, in screen units (points on
  /// macOS) from its left edge. While the cursor is captured it is not
  /// bounded by the window, and only its movement means anything.
  final double x;

  /// Where the cursor is down the window, in screen units from its top
  /// edge.
  final double y;
}

/// The wheel or the trackpad scrolled.
final class WindowScrollEvent extends WindowEvent {
  /// A scroll of [dx] across and [dy] down.
  const WindowScrollEvent(this.dx, this.dy);

  /// How far it scrolled across, in the system's scroll steps.
  final double dx;

  /// How far it scrolled up the page, in the system's scroll steps.
  final double dy;
}

/// The window's framebuffer changed size: the size a frame is drawn at.
final class WindowResizeEvent extends WindowEvent {
  /// A framebuffer of [width] by [height] pixels.
  const WindowResizeEvent(this.width, this.height);

  /// The framebuffer's width in pixels; nought while minimised.
  final int width;

  /// The framebuffer's height in pixels; nought while minimised.
  final int height;
}

/// The user asked the window to close: its close button, or the system's
/// quit.
final class WindowCloseEvent extends WindowEvent {
  /// The request.
  const WindowCloseEvent();
}

/// The window gained or lost the keyboard.
final class WindowFocusEvent extends WindowEvent {
  /// Focus gained when [isFocused], lost otherwise.
  const WindowFocusEvent({required this.isFocused});

  /// Whether the window has the keyboard now.
  final bool isFocused;
}

/// Key codes, as GLFW numbers them: a letter or a digit is its upper-case
/// character code (`'W'.codeUnitAt(0)`), and the keys below have their own.
///
/// What [WindowKeyEvent.key] holds. A binding is written in [KeyCode], the
/// table a Flutter view shares, and [KeyCode.fromGlfw] crosses from these.
abstract final class WindowKey {
  /// The key for [character], a letter or a digit, upper or lower case.
  static int of(String character) {
    if (character.length != 1) {
      throw ArgumentError.value(character, 'character', 'is not one character');
    }
    return character.toUpperCase().codeUnitAt(0);
  }

  /// The space bar.
  static const int space = 32;

  /// Escape.
  static const int escape = 256;

  /// Return.
  static const int enter = 257;

  /// Tab.
  static const int tab = 258;

  /// The right arrow.
  static const int right = 262;

  /// The left arrow.
  static const int left = 263;

  /// The down arrow.
  static const int down = 264;

  /// The up arrow.
  static const int up = 265;

  /// The left shift key.
  static const int leftShift = 340;

  /// The left control key, for a game that binds it in `WindowInput`'s
  /// keys.
  static const int leftControl = 341;

  /// The left alt (option) key, for a game that binds it.
  static const int leftAlt = 342;

  /// The right shift key, for a game that binds it beside the left one.
  static const int rightShift = 344;
}

/// Mouse buttons, as GLFW numbers them.
abstract final class WindowMouseButton {
  /// The primary button.
  static const int left = 0;

  /// The secondary button.
  static const int right = 1;

  /// The wheel's button.
  static const int middle = 2;
}

/// One gamepad as it stands, in the standard layout: an Xbox pad's names,
/// whatever pad it is.
final class GamepadState {
  /// The pad in [slot], with [axes] and [buttons] in the standard order.
  GamepadState({
    required this.slot,
    required List<double> axes,
    required List<bool> buttons,
  }) : axes = List<double>.unmodifiable(axes),
       buttons = List<bool>.unmodifiable(buttons);

  /// Which of the system's joystick slots it is in, from nought; a pad keeps
  /// its slot while it stays connected.
  final int slot;

  /// The six axes: the left stick across and down, the right stick across
  /// and down, each from -1 to 1 with down positive, then the left and
  /// right triggers from -1 at rest to 1 pulled.
  final List<double> axes;

  /// The fifteen buttons, down when true: see the [WindowGamepadButton] indices.
  final List<bool> buttons;

  /// Whether [button], a [WindowGamepadButton] index, is down.
  bool isDown(int button) => button < buttons.length && buttons[button];
}

/// The axes of a [GamepadState], by index.
abstract final class WindowGamepadAxis {
  /// The left stick, across: -1 left, 1 right.
  static const int leftX = 0;

  /// The left stick, down: -1 up, 1 down.
  static const int leftY = 1;

  /// The right stick, across.
  static const int rightX = 2;

  /// The right stick, down.
  static const int rightY = 3;

  /// The left trigger: -1 at rest, 1 pulled.
  static const int leftTrigger = 4;

  /// The right trigger.
  static const int rightTrigger = 5;
}

/// The buttons of a [GamepadState], by index.
abstract final class WindowGamepadButton {
  /// The bottom face button (A on an Xbox pad, cross on a PlayStation one).
  static const int a = 0;

  /// The right face button.
  static const int b = 1;

  /// The left face button.
  static const int x = 2;

  /// The top face button.
  static const int y = 3;

  /// The left shoulder button, for a game that binds it in `WindowInput`'s
  /// gamepad buttons.
  static const int leftBumper = 4;

  /// The right shoulder button, for a game that binds it.
  static const int rightBumper = 5;

  /// Back, view or select.
  static const int back = 6;

  /// Start, menu or options.
  static const int start = 7;

  /// The guide button.
  static const int guide = 8;

  /// The left stick pressed in.
  static const int leftThumb = 9;

  /// The right stick pressed in, for a game that binds it.
  static const int rightThumb = 10;

  /// The d-pad's up.
  static const int dpadUp = 11;

  /// The d-pad's right.
  static const int dpadRight = 12;

  /// The d-pad's down.
  static const int dpadDown = 13;

  /// The d-pad's left.
  static const int dpadLeft = 14;
}
