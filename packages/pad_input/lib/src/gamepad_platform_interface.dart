import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'pad_snapshot.dart';
import 'platform_default.dart';

/// Whether a pad is attached.
///
/// Two states rather than a bool, for the reason `flutter3d_pointer_lock`'s
/// `CaptureState` has two: the interesting part is *which way* it changed. A
/// game that sees `disconnected` has to release whatever the pad was holding,
/// and a game that sees `connected` may want to say so on screen.
///
/// **Closed for good**: connected or not: a yes or a no, kept as two states for
/// which way it changed. No member can be added without changing what the type
/// means, so it stays an enum and a `switch` over it may name every case.
enum PadConnection {
  /// The pad went away; whatever it was holding should be released.
  disconnected,

  /// A pad arrived and is now read.
  connected,
}

/// The platform side of a gamepad.
///
/// Split out so everything above it — the dead zone, the button vocabulary, the
/// translation into a game's actions — can be tested without a device. That
/// matters more here than anywhere else in this repository: the specification
/// records that an earlier gamepad stub was **deleted rather than finished**,
/// because a backend written without a controller in hand is wrong in a way no
/// test shows. What a fake platform can prove is everything on this side of the
/// channel, and that is most of the code.
abstract base class GamepadPlatform extends PlatformInterface {
  /// Registers the subclass with the platform token, so [instance] accepts
  /// it.
  GamepadPlatform() : super(token: _token);

  static final Object _token = Object();

  /// Chosen at compile time — see `platform_default.dart`. The browser gets a
  /// real implementation; everything else gets [UnsupportedGamepad] until a
  /// native backend is written with a controller in hand.
  static GamepadPlatform _instance = defaultGamepadPlatform();

  /// The implementation a `Gamepad` uses when it is given none:
  /// process-wide, set once by the platform package at registration.
  ///
  /// Setting it replaces the platform, which is how a test installs a fake;
  /// the setter throws an `AssertionError` for an implementation that was
  /// not built through the [GamepadPlatform] constructor.
  static GamepadPlatform get instance => _instance;

  static set instance(GamepadPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// False where this package has no implementation.
  ///
  /// A **whitelist**, never try-and-see: asking the channel and catching the
  /// failure means every unsupported platform pays a `MissingPluginException`
  /// at first use, and a listener that has already been attached cannot be
  /// un-attached. `flutter3d_pointer_lock` learnt this and says so.
  bool get isSupported;

  /// Attaching and detaching, as it happens.
  Stream<PadConnection> get connectionChanges;

  /// Fills [out] with what the pad is doing now.
  ///
  /// Synchronous, because it is read inside the frame that uses it. An
  /// asynchronous read would be a value that is stale by an unknown amount,
  /// which is the one thing a fixed-step simulation cannot work with.
  void read(PadSnapshot out);

  /// How many controllers can be held at once: the slots [readPad] reads.
  static const int maxPads = 4;

  /// Reads the controller in the context's slot into its snapshot: the
  /// first player's is slot 0, the next one to connect slot 1, and so on, as
  /// the lights on a console's controllers are numbered.
  ///
  /// **A second player, not a second look at the first.** [read] is the
  /// first slot; a backend that tells controllers apart answers the others.
  /// One that does not, as this default, reports every slot past the first
  /// as disconnected rather than showing the first pad twice.
  void readPad(PadReadContext context) {
    if (context.index == 0) {
      read(context.out);
    } else {
      context.out.disconnect();
    }
  }

  /// Runs the motors of the controller in the context's slot, or stops them
  /// for [PadRumble.stop]: true when the platform took the request, false
  /// where the pad, the platform or this backend has no motors to run.
  ///
  /// **Never throws, never waits for the rumble to end.** The future answers
  /// once the request is handed over; the motors stop on their own after
  /// [PadRumble.duration]. This default has no motors and answers false, so
  /// a backend written against 1.0 compiles and stays silent.
  Future<bool> rumble(PadRumbleContext context) async => false;

  /// Stops listening. Called when the last owner goes away.
  Future<void> close() async {}
}

/// How hard a controller's two motors run, and for how long: what
/// `Gamepad.rumble` asks for.
///
/// The two motors of every pad since the DualShock: [strong] is the heavy,
/// low-frequency one in the left grip (an engine, a crash), [weak] the
/// light, high-frequency one in the right (gravel, a heartbeat). A pad with
/// one motor runs it at the greater of the two.
final class PadRumble {
  /// Both motors at [strong] and [weak], each from nought to one, for
  /// [duration].
  const PadRumble({
    this.strong = 0.0,
    this.weak = 0.0,
    this.duration = const Duration(milliseconds: 200),
  });

  /// Both motors off, now.
  static const PadRumble stop = PadRumble(duration: Duration.zero);

  /// The heavy motor, nought to one.
  final double strong;

  /// The light motor, nought to one.
  final double weak;

  /// How long the motors run before they stop on their own.
  final Duration duration;

  /// This rumble with each strength held between nought and one (a value
  /// that is not a number is nought) and a negative duration made nought:
  /// what a backend is handed.
  PadRumble get clamped => PadRumble(
    strong: _unit(strong),
    weak: _unit(weak),
    duration: duration.isNegative ? Duration.zero : duration,
  );

  /// Whether this runs no motor: both strengths nought, or no time to run.
  bool get isStop =>
      (strong <= 0.0 && weak <= 0.0) || duration <= Duration.zero;

  static double _unit(double value) =>
      value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) =>
      other is PadRumble &&
      other.strong == strong &&
      other.weak == weak &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(strong, weak, duration);

  @override
  String toString() =>
      'PadRumble(strong: $strong, weak: $weak, duration: $duration)';
}

/// What [GamepadPlatform.rumble] is handed: the slot whose motors run and
/// how. One object, as [PadReadContext] is, so a minor can hand a backend
/// more (the triggers' own motors) without breaking one written against 1.0.
final class PadRumbleContext {
  /// A request to run slot [index]'s motors as [rumble] says.
  const PadRumbleContext({required this.index, required this.rumble});

  /// The slot: 0 for the first controller to connect.
  final int index;

  /// The motors' strengths and time, already [PadRumble.clamped].
  final PadRumble rumble;
}

/// What [GamepadPlatform.readPad] is handed: the slot to read and the
/// snapshot to fill.
///
/// **One object, so a minor can hand a backend more** — whether rumble is
/// wanted, the frame's time — without breaking a backend written against
/// 1.0. **Reused**: a `Gamepad` owns one and sets it before every read, so
/// a frame's read allocates nothing; a backend reads it during the call and
/// does not keep it.
final class PadReadContext {
  /// A request to read slot [index] into [out].
  PadReadContext({required this.index, required this.out});

  /// The slot read: 0 for the first controller to connect.
  int index;

  /// Where the pad's state goes.
  PadSnapshot out;
}

/// The platform for a build with no gamepad implementation.
///
/// Public because a test in another package wants a pad that is honestly
/// absent, which is not the same as the default instance — on the web the
/// default is a real implementation.
///
/// Answers "no pad, ever" without opening a channel, so a game on a platform
/// this package does not serve behaves exactly as it did before the package
/// existed. There is no `MissingPluginException` to catch because nothing is
/// called.
///
/// A build with no gamepad support installs one, `UnsupportedGamepad()`.
final class UnsupportedGamepad extends GamepadPlatform {
  @override
  bool get isSupported => false;

  @override
  Stream<PadConnection> get connectionChanges =>
      const Stream<PadConnection>.empty();

  @override
  void read(PadSnapshot out) => out.disconnect();
}
