/// A gamepad, read once per frame.
///
/// ```dart
/// final pad = Gamepad.instance;
/// final snapshot = PadSnapshot();
///
/// // Once per frame, in the frame that uses it:
/// pad.read(snapshot);
/// if (snapshot.down(PadButton.faceSouth)) jump();
/// final throttle = snapshot.pressure(PadButton.triggerRight);
/// ```
///
/// ## Pull, not push
///
/// The API is a snapshot the caller asks for, not a stream of button events, and
/// that is deliberate. A game with a fixed simulation step asks "what is the pad
/// doing now" exactly once per frame; a stream would push edge detection — was
/// this the frame the button went down — into every caller, and every caller
/// would get it slightly differently. It is also the only honest shape for the
/// browser, where `navigator.getGamepads()` *is* a poll and a stream would be a
/// polling loop wearing a costume.
///
/// ## What this package is not
///
/// It knows nothing about games: no actions, no bindings, no vocabulary. What
/// turns `face.south` into "jump" lives in the game layer beside the keyboard's
/// equivalent, for the same reason `flutter3d_pointer_lock` reports deltas and lets
/// `DesktopInput` decide what they mean.
///
/// ## One pad a player
///
/// A second player holds a second controller: `Gamepad(index: 1)` reads the
/// controller in the second slot, the next one to connect after the first,
/// and so on up to [GamepadPlatform.maxPads]. Every [Gamepad] of a process
/// reads through one platform, which tells the controllers apart.
///
/// ## Rumble
///
/// `pad.rumble(const PadRumble(strong: 0.8, duration: Duration(milliseconds:
/// 300)))` runs the controller's motors and answers whether the platform took
/// the request: Android, macOS and iOS, and the browser's `vibrationActuator`.
/// Windows and Linux answer false for now, and so does a pad with no motors.
///
/// Deliberately absent: motion sensors and battery level. Each would widen
/// every signature here for a caller that does not exist.
library;

import 'src/deadzone.dart';
import 'src/gamepad_platform_interface.dart';
import 'src/pad_button.dart';
import 'src/pad_snapshot.dart';

export 'src/deadzone.dart';
export 'src/gamepad_platform_interface.dart'
    show
        GamepadPlatform,
        PadConnection,
        PadReadContext,
        PadRumble,
        PadRumbleContext,
        UnsupportedGamepad;
export 'src/pad_button.dart';
export 'src/pad_snapshot.dart';

/// The gamepad a player is holding.
final class Gamepad {
  /// A reader for the controller in slot [index], through [platform] (the
  /// shared [GamepadPlatform.instance] when null) with [deadzone] applied.
  ///
  /// Asserts that [index] is from nought to below
  /// [GamepadPlatform.maxPads].
  Gamepad({
    GamepadPlatform? platform,
    Deadzone deadzone = const Deadzone(),
    this.index = 0,
  }) : _platform = platform ?? GamepadPlatform.instance,
       // ignore: prefer_initializing_formals
       deadzone = deadzone,
       assert(
         index >= 0 && index < GamepadPlatform.maxPads,
         'a slot a controller can be in',
       );

  /// Which player's controller this reads: nought for the first to
  /// connect, one for the second. See [GamepadPlatform.readPad].
  final int index;

  /// The one a game uses when it has not made its own: process-wide, one
  /// per process, like the platform channel under it. The engine reaches
  /// it only through a `PadDevice`, which a game or a test replaces.
  ///
  /// Constructed on first use, so a build that never touches a gamepad never
  /// touches a platform channel either.
  ///
  /// **The dead zone on it is shared by everything in the process**, which is
  /// the point where "one per process" stops being a convenience: it is a
  /// slider in a settings panel, so a second window's panel would be moving the
  /// first window's stick. A game is one window and this is right for it;
  /// anything else constructs its own, which the constructor has always
  /// allowed.
  static Gamepad get instance => _instance ??= Gamepad();
  static Gamepad? _instance;

  /// Drops the shared instance, releasing the platform's listeners.
  ///
  /// For tests: a dozen files share one process, and an instance built by the
  /// first of them holds a platform it was given before the second file
  /// installed its own fake.
  static Future<void> closeInstance() async {
    final existing = _instance;
    _instance = null;
    await existing?.close();
  }

  final GamepadPlatform _platform;

  /// How much of a stick's travel counts as rest.
  ///
  /// Mutable while the game runs, because it is a slider in a settings panel.
  /// Applied on the way out of [read], so no caller can forget it.
  Deadzone deadzone;

  /// Whether this build can see a gamepad at all.
  bool get isSupported => _platform.isSupported;

  /// Each attach and detach the platform reports, as it happens.
  ///
  /// Never fires where [isSupported] is false.
  Stream<PadConnection> get connectionChanges => _platform.connectionChanges;

  final List<double> _stick = <double>[0.0, 0.0];

  /// What [GamepadPlatform.readPad] is handed, made on the first read and
  /// set on each after: a read allocates nothing.
  PadReadContext? _reading;

  /// Fills [out] with what the pad is doing, dead zone already applied.
  void read(PadSnapshot out) {
    _platform.readPad(switch (_reading) {
      null => _reading = PadReadContext(index: index, out: out),
      final reading => reading..out = out,
    });
    if (!out.isConnected) return;

    _stick[0] = out.axis(PadAxis.leftStickX);
    _stick[1] = out.axis(PadAxis.leftStickY);
    deadzone.applyToStick(_stick);
    out
      ..setAxis(PadAxis.leftStickX, _stick[0])
      ..setAxis(PadAxis.leftStickY, _stick[1]);

    _stick[0] = out.axis(PadAxis.rightStickX);
    _stick[1] = out.axis(PadAxis.rightStickY);
    deadzone.applyToStick(_stick);
    out
      ..setAxis(PadAxis.rightStickX, _stick[0])
      ..setAxis(PadAxis.rightStickY, _stick[1]);

    for (final pair in const <List<Object>>[
      <Object>[PadAxis.triggerLeft, PadButton.triggerLeft],
      <Object>[PadAxis.triggerRight, PadButton.triggerRight],
    ]) {
      final axis = pair[0] as PadAxis;
      final button = pair[1] as PadButton;
      final value = deadzone.applyToTrigger(out.axis(axis));
      out.setAxis(axis, value);
      // A trigger's pressure travels with it, so a caller that reads the button
      // rather than the axis still gets the real number. Whether that counts as
      // "pressed" is a threshold, and a threshold is a game's decision.
      if (value > 0.0 || out.down(button)) {
        out.setDown(button, down: out.down(button), pressure: value);
      }
    }
  }

  /// Runs this controller's motors as [rumble] says, or stops them for
  /// [PadRumble.stop]; true when the platform took the request, false where
  /// there are no motors to run (see [GamepadPlatform.rumble]).
  ///
  /// The strengths are held between nought and one on the way down, so a
  /// game's arithmetic cannot ask a motor for more than it has.
  Future<bool> rumble(PadRumble rumble) =>
      _platform.rumble(PadRumbleContext(index: index, rumble: rumble.clamped));

  /// Releases the platform's listeners. The platform is every [Gamepad]'s
  /// in the process, so a second player's pad is let go of with the game,
  /// not with its player: this is for the one that owns the platform.
  Future<void> close() => _platform.close();
}
