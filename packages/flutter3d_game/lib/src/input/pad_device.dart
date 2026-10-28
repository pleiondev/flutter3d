/// A gamepad in the game layer's own words: its buttons, its axes, what it
/// reads at one moment, and where that reading comes from.
///
/// **Why the game has its own words for a pad.** The device itself is
/// `pad_input`, a package on its own version line below 1.0 that may change
/// its API in any minor. A 1.x package that named `PadButton` or `Gamepad` in
/// its own signatures would pass every such change on to its users without a
/// major of its own. So this library names the pad in types the game owns,
/// and [PadDevice.platform] is the one place the plugin is reached: a change
/// to it is a change here, in a release of this package, and never in a
/// game's code.
library;

import 'dart:math' as math;

import 'package:pad_input/pad_input.dart';

/// One button on a pad, by the stable id a binding file writes.
///
/// **A value class, not an enum, and not a closed set**, for the reason the
/// device's own button type gives: a pad that reports a button this list does
/// not name still has a button, and a binding to it still round-trips. Two
/// buttons are equal by [id].
final class GamepadButton {
  /// The button called [id], the word an `InputSource.pad` source carries.
  const GamepadButton(this.id);

  /// Stable, self-describing, and written to disk in a player's bindings.
  final String id;

  /// The bottom face button: A on an Xbox pad, Cross on a PlayStation one.
  static const GamepadButton faceSouth = GamepadButton('face.south');

  /// The right face button: B on an Xbox pad, Circle on a PlayStation one.
  static const GamepadButton faceEast = GamepadButton('face.east');

  /// The left face button: X on an Xbox pad, Square on a PlayStation one.
  static const GamepadButton faceWest = GamepadButton('face.west');

  /// The top face button: Y on an Xbox pad, Triangle on a PlayStation one.
  static const GamepadButton faceNorth = GamepadButton('face.north');

  /// The directional pad pushed up, as a button.
  static const GamepadButton dpadUp = GamepadButton('dpad.up');

  /// The directional pad pushed down, as a button.
  static const GamepadButton dpadDown = GamepadButton('dpad.down');

  /// The directional pad pushed left, as a button.
  static const GamepadButton dpadLeft = GamepadButton('dpad.left');

  /// The directional pad pushed right, as a button.
  static const GamepadButton dpadRight = GamepadButton('dpad.right');

  /// The left bumper above the left trigger: LB, or L1.
  static const GamepadButton shoulderLeft = GamepadButton('shoulder.left');

  /// The right bumper above the right trigger: RB, or R1.
  static const GamepadButton shoulderRight = GamepadButton('shoulder.right');

  /// The triggers as buttons. Their travel is [GamepadAxis.triggerLeft] and
  /// [GamepadAxis.triggerRight]; whether that counts as pressed is a
  /// threshold, and `PadInput` keeps its own.
  static const GamepadButton triggerLeft = GamepadButton('trigger.left');

  /// The right trigger as a button; see [triggerLeft].
  static const GamepadButton triggerRight = GamepadButton('trigger.right');

  /// The left stick pressed in: L3.
  static const GamepadButton stickLeftClick = GamepadButton('stick.left.click');

  /// The right stick pressed in: R3.
  static const GamepadButton stickRightClick = GamepadButton(
    'stick.right.click',
  );

  /// The right one of the two middle buttons: Start, Menu or Options.
  static const GamepadButton start = GamepadButton('start');

  /// The left one of the two middle buttons: Back, View, Select or Share.
  static const GamepadButton back = GamepadButton('back');

  /// The pad's own logo button, which the platform often keeps for itself.
  static const GamepadButton guide = GamepadButton('guide');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<GamepadButton> values = <GamepadButton>[
    faceSouth,
    faceEast,
    faceWest,
    faceNorth,
    dpadUp,
    dpadDown,
    dpadLeft,
    dpadRight,
    shoulderLeft,
    shoulderRight,
    triggerLeft,
    triggerRight,
    stickLeftClick,
    stickRightClick,
    start,
    back,
    guide,
  ];

  /// The value whose [id] is [name], or null for a name this
  /// version does not know, which is what a file written by a later
  /// version can carry.
  static GamepadButton? byName(String name) {
    for (final value in values) {
      if (value.id == name) return value;
    }
    return null;
  }

  /// Every button this version names, for a rebinding screen that lists
  /// them. A later version appends; a pad may still hold one it does not
  /// name.
  static const List<GamepadButton> known = <GamepadButton>[
    faceSouth,
    faceEast,
    faceWest,
    faceNorth,
    dpadUp,
    dpadDown,
    dpadLeft,
    dpadRight,
    shoulderLeft,
    shoulderRight,
    triggerLeft,
    triggerRight,
    stickLeftClick,
    stickRightClick,
    start,
    back,
    guide,
  ];

  @override
  bool operator ==(Object other) => other is GamepadButton && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'GamepadButton($id)';
}

/// Something on a pad that has a magnitude: a stick's two axes in `[-1, 1]`,
/// Y positive downwards as a screen counts, and a trigger in `[0, 1]`.
///
/// A class with constants rather than an enum, so an axis a later minor adds
/// (a gyro, a touchpad) does not break a `switch` written against it: [name]
/// is what an `InputSource.padAxis` source writes, and [byName] reads it back.
final class GamepadAxis {
  const GamepadAxis._(this.name);

  /// The left stick's horizontal travel, -1 at full left to 1 at full right.
  static const GamepadAxis leftStickX = GamepadAxis._('leftStickX');

  /// The left stick's vertical travel, -1 at full up to 1 at full down.
  static const GamepadAxis leftStickY = GamepadAxis._('leftStickY');

  /// The right stick's horizontal travel, -1 at full left to 1 at full right.
  static const GamepadAxis rightStickX = GamepadAxis._('rightStickX');

  /// The right stick's vertical travel, -1 at full up to 1 at full down.
  static const GamepadAxis rightStickY = GamepadAxis._('rightStickY');

  /// The left trigger's travel, a fraction from nought at rest to one.
  static const GamepadAxis triggerLeft = GamepadAxis._('triggerLeft');

  /// The right trigger's travel, a fraction from nought at rest to one.
  static const GamepadAxis triggerRight = GamepadAxis._('triggerRight');

  /// Every axis this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<GamepadAxis> values = <GamepadAxis>[
    leftStickX,
    leftStickY,
    rightStickX,
    rightStickY,
    triggerLeft,
    triggerRight,
  ];

  /// The axis called [name], or null for a name this version does not know.
  static GamepadAxis? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name a binding file writes. Never
  /// renamed within a major.
  final String name;

  @override
  String toString() => 'GamepadAxis.$name';
}

/// What a pad is doing at one moment.
///
/// Mutable and reused, as the device's own snapshot is: a pad is read once a
/// frame, and a reading allocated per frame is garbage per frame.
///
/// A test or a custom pad makes one with `PadReading()` and sets it.
final class PadReading {
  /// Whether a pad answered. When it did not, nothing else here is said.
  bool isConnected = false;

  final Set<GamepadButton> _down = <GamepadButton>{};
  final Map<GamepadAxis, double> _axes = <GamepadAxis, double>{};

  /// How far [axis] is from rest: `[-1, 1]` for a stick, `[0, 1]` for a
  /// trigger, and 0 for an axis the pad did not report.
  double axis(GamepadAxis axis) => _axes[axis] ?? 0.0;

  /// Whether [button] is held.
  bool down(GamepadButton button) => _down.contains(button);

  /// Every button held, including ones [GamepadButton.known] does not name.
  Iterable<GamepadButton> get held => _down;

  /// Says [axis] reads [value].
  void setAxis(GamepadAxis axis, double value) => _axes[axis] = value;

  /// Says [button] is held, or is not.
  void setDown(GamepadButton button, {required bool down}) =>
      down ? _down.add(button) : _down.remove(button);

  /// Makes this reading say what [other] says.
  void copyFrom(PadReading other) {
    clear();
    isConnected = other.isConnected;
    _down.addAll(other._down);
    _axes.addAll(other._axes);
  }

  /// Every button up and every axis at rest, connected or not as it was.
  void clear() {
    _down.clear();
    _axes.clear();
  }

  /// Back to no pad at all: [clear], and not connected.
  void disconnect() {
    clear();
    isConnected = false;
  }
}

/// Where a `PadInput` reads a pad from.
///
/// **An `abstract base class` a test or a host extends**: a pad that does
/// what a test says, a pad a remote player's packets drive, a recorded pad.
/// [PadDevice.platform] is the controller the platform reports.
abstract base class PadDevice {
  /// A device a subclass describes.
  const PadDevice();

  /// The controller in [slot] (0 is the first) as the platform reports it,
  /// with its dead zones applied.
  ///
  /// Slot 0 is one device for the whole process, as the platform's own first
  /// pad is: two readers of it read the same controller.
  factory PadDevice.platform({int slot = 0}) =>
      _PlatformPad(slot == 0 ? Gamepad.instance : Gamepad(index: slot));

  /// Whether this build can read a pad at all. A build that cannot reads as
  /// a pad that is never connected.
  bool get isSupported => true;

  /// The fraction of a stick's travel that reads as centred. A device that
  /// applies no dead zone answers 0.
  double get stickDeadZone => 0.0;

  /// The fraction of a trigger's travel that reads as at rest.
  double get triggerDeadZone => 0.0;

  /// Sets the dead zones a player chose. A device that applies none, such as
  /// one a test drives, keeps nothing.
  void setDeadZones(PadDeadZones zones) {}

  /// Writes what the pad is doing now into [out].
  void read(PadReading out);

  /// Runs the pad's motors as [motors] says, answering whether a pad took
  /// it — since 1.0.0-rc.3.
  ///
  /// False by default, and for a pad with no motors or none plugged in: a
  /// device a test drives, or one written against an earlier release, stays
  /// still rather than failing.
  Future<bool> rumble(PadMotors motors) async => false;
}

/// How hard a pad's two motors run and for how long, in the game's words —
/// since 1.0.0-rc.3.
///
/// **Felt as well as seen and heard.** A crash, a landing or a hit shakes the
/// camera and makes a sound; a player who cannot see the shake well, or hear
/// the bang, can still feel it in their hands. [strong] is the heavy motor in
/// the left grip, [weak] the light one in the right; a pad with one motor
/// runs it at the greater of the two.
///
/// The four named pulses match the four a phone's haptics offer, by the same
/// names, so a reaction that buzzes a phone can rumble a pad through
/// [PadMotors.forPulse].
final class PadMotors {
  /// Both motors at [strong] and [weak], each from nought to one, for
  /// [duration].
  const PadMotors({
    this.strong = 0.0,
    this.weak = 0.0,
    this.duration = const Duration(milliseconds: 200),
  });

  /// The faintest tick, for moving between choices.
  static const PadMotors selection = PadMotors(
    weak: 0.2,
    duration: Duration(milliseconds: 40),
  );

  /// A step or a small bump.
  static const PadMotors light = PadMotors(
    weak: 0.4,
    duration: Duration(milliseconds: 80),
  );

  /// A firm knock.
  static const PadMotors medium = PadMotors(
    strong: 0.45,
    weak: 0.3,
    duration: Duration(milliseconds: 140),
  );

  /// A hard landing, a crash, an explosion close by.
  static const PadMotors heavy = PadMotors(
    strong: 0.9,
    weak: 0.5,
    duration: Duration(milliseconds: 260),
  );

  /// Both motors off.
  static const PadMotors stop = PadMotors(duration: Duration.zero);

  /// The pulse called [name] — `selection`, `light`, `medium` or `heavy`, a
  /// phone haptic's names — or null for a name this version does not know.
  static PadMotors? forPulse(String name) => switch (name) {
    'selection' => selection,
    'light' => light,
    'medium' => medium,
    'heavy' => heavy,
    _ => null,
  };

  /// The heavy motor, nought to one.
  final double strong;

  /// The light motor, nought to one.
  final double weak;

  /// How long the motors run before they stop on their own.
  final Duration duration;

  /// These motors with both strengths scaled by [amount], nought to one: a
  /// player's rumble strength. Nought or less, or not a number, is [stop].
  PadMotors scaled(double amount) => amount.isNaN || amount <= 0.0
      ? stop
      : PadMotors(
          strong: strong * math.min(1.0, amount),
          weak: weak * math.min(1.0, amount),
          duration: duration,
        );

  /// The stronger of this and [other], motor by motor, for the longer of
  /// the two times: two pulses in one frame felt as one.
  PadMotors max(PadMotors other) => PadMotors(
    strong: math.max(strong, other.strong),
    weak: math.max(weak, other.weak),
    duration: duration > other.duration ? duration : other.duration,
  );

  /// Whether this runs no motor.
  bool get isStop =>
      (strong <= 0.0 && weak <= 0.0) || duration <= Duration.zero;

  @override
  bool operator ==(Object other) =>
      other is PadMotors &&
      other.strong == strong &&
      other.weak == weak &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(strong, weak, duration);

  @override
  String toString() =>
      'PadMotors(strong: $strong, weak: $weak, duration: $duration)';
}

/// The dead zones a player chose, as [PadDevice.setDeadZones] is handed
/// them.
///
/// **One object, so a minor can hand a device more** — a zone per stick, an
/// outer zone — without breaking a device written against 1.0.
final class PadDeadZones {
  /// Dead zones of [stick] and [trigger], each a fraction of travel.
  const PadDeadZones({required this.stick, required this.trigger});

  /// The fraction of a stick's travel that reads as centered.
  final double stick;

  /// The fraction of a trigger's travel that reads as at rest.
  final double trigger;
}

/// The platform's pad, through `pad_input`, said in the game's words.
final class _PlatformPad extends PadDevice {
  _PlatformPad(this._pad);

  final Gamepad _pad;
  final PadSnapshot _snapshot = PadSnapshot();

  static const List<_AxisMatch> _axes = <_AxisMatch>[
    _AxisMatch(GamepadAxis.leftStickX, PadAxis.leftStickX),
    _AxisMatch(GamepadAxis.leftStickY, PadAxis.leftStickY),
    _AxisMatch(GamepadAxis.rightStickX, PadAxis.rightStickX),
    _AxisMatch(GamepadAxis.rightStickY, PadAxis.rightStickY),
    _AxisMatch(GamepadAxis.triggerLeft, PadAxis.triggerLeft),
    _AxisMatch(GamepadAxis.triggerRight, PadAxis.triggerRight),
  ];

  @override
  bool get isSupported => _pad.isSupported;

  /// The plugin's own, a fraction of a stick's travel.
  @override
  double get stickDeadZone => _pad.deadzone.stick;

  /// The plugin's own, a fraction of a trigger's travel.
  @override
  double get triggerDeadZone => _pad.deadzone.trigger;

  @override
  void setDeadZones(PadDeadZones zones) {
    final stick = zones.stick;
    final trigger = zones.trigger;
    _pad.deadzone = Deadzone(stick: stick, trigger: trigger);
  }

  @override
  Future<bool> rumble(PadMotors motors) => _pad.rumble(
    PadRumble(
      strong: motors.strong,
      weak: motors.weak,
      duration: motors.duration,
    ),
  );

  @override
  void read(PadReading out) {
    _pad.read(_snapshot);
    out
      ..clear()
      ..isConnected = _snapshot.isConnected;
    if (!_snapshot.isConnected) return;
    for (final _AxisMatch(:ours, :theirs) in _axes) {
      out.setAxis(ours, _snapshot.axis(theirs));
    }
    for (final button in _snapshot.held) {
      out.setDown(GamepadButton(button.id), down: true);
    }
  }
}

/// One of the game's pad axes and the plugin's axis it is read from.
final class _AxisMatch {
  const _AxisMatch(this.ours, this.theirs);

  final GamepadAxis ours;
  final PadAxis theirs;
}
