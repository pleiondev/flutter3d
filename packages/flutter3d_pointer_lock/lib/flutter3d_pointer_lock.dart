/// Locks the mouse pointer in place and reports its motion as relative deltas.
///
/// Flutter exposes no pointer lock on any desktop platform, which makes a
/// first-person camera impossible out of the box: the cursor reaches the edge of
/// the window and the view stops turning.
///
/// ## Pull, not push
///
/// The delta is drained with [PointerLock.drainDelta] rather than delivered by a
/// stream. That is the shape a game wants. A simulation running on a fixed
/// timestep asks "how far did the mouse move since the last step" once per step;
/// handing it a stream of individual mouse events only moves the accumulation
/// into every caller, and each of them has to get it right.
library;

import 'dart:async';
import 'dart:ui' show Offset;

import 'src/pointer_lock_platform_interface.dart';

export 'src/pointer_lock_platform_interface.dart'
    show CaptureState, PointerLockPlatform;
export 'src/scripted_pointer_lock.dart';

/// Pointer capture, and the motion accumulated while it is held.
final class PointerLock {
  /// Takes a platform so tests can supply a fake one; production code should use
  /// [instance].
  PointerLock({PointerLockPlatform? platform})
    : _platform = platform ?? PointerLockPlatform.instance {
    _stateSubscription = _platform.stateChanges.listen(_onStateChanged);

    // Fired and not awaited, on purpose, and this is the whole reason `reset`
    // exists: after a hot restart the native side may still be holding the
    // pointer with the cursor hidden, and nothing else will ever ask for it
    // back. Failures are swallowed because a platform without an implementation
    // has nothing to reset.
    if (_platform.isSupported) {
      unawaited(_platform.reset().catchError((Object _) {}));
    }
  }

  /// The instance an application uses when it has not made its own:
  /// process-wide, one per process, like the platform channel under it.
  /// The engine reaches it only through a `MouseCapture`, which a game or
  /// a test replaces.
  ///
  /// **One per process, and everything in it is shared**: the accumulated
  /// motion, the captured flag, the subscription to the platform's state. That
  /// is right for a game, which is one window with one pointer, and wrong for
  /// anything with two — a second window reading this drains the first window's
  /// motion. An application with two of them constructs two, which the
  /// constructor has always allowed.
  ///
  /// Made on first use rather than at load, so a build that never captures a
  /// pointer never subscribes to a platform channel — and so that
  /// [disposeInstance] can be followed by another [instance].
  static PointerLock get instance => _instance ??= PointerLock();
  static PointerLock? _instance;

  /// Drops the shared instance, cancelling its subscriptions.
  ///
  /// **For tests, and for a reason a test binary makes unavoidable:** a dozen
  /// test files share one process, so an `instance` created by the first one
  /// keeps listening to a platform channel through every file that follows —
  /// and a fake platform installed by the second file is one the already-built
  /// instance never sees. `late final` subscriptions outliving the test that
  /// caused them is the shape of half the flaky tests there are.
  static Future<void> disposeInstance() async {
    final existing = _instance;
    _instance = null;
    await existing?.dispose();
  }

  final PointerLockPlatform _platform;

  StreamSubscription<Offset>? _deltaSubscription;
  late final StreamSubscription<CaptureState> _stateSubscription;
  final StreamController<CaptureState> _stateController =
      StreamController<CaptureState>.broadcast();

  double _dx = 0.0;
  double _dy = 0.0;
  bool _isCaptured = false;

  /// False where there is no pointer to capture, so a caller can offer another
  /// control scheme instead of discovering the gap at the first call.
  bool get isSupported => _platform.isSupported;

  /// Each change of [isSupported], as its new value.
  ///
  /// Only a phone or a tablet changes its answer: it can capture while a mouse
  /// is connected, and it learns that a moment after start. A game that picks
  /// touch controls from [isSupported] listens here to swap them for the
  /// mouse when one arrives and back when it leaves.
  Stream<bool> get onSupportChanged => _platform.supportChanges;

  /// Whether the platform last reported the pointer as captured.
  ///
  /// Follows [onStateChanged], so it turns false on a release the
  /// application did not ask for as well as on [release].
  bool get isCaptured => _isCaptured;

  /// Capture and release, including releases the application did not ask for.
  ///
  /// Losing window focus drops the capture — anything else would leave a hidden
  /// cursor over another application, which the user cannot recover from. A game
  /// should treat an unrequested [CaptureState.released] as a reason to pause.
  Stream<CaptureState> get onStateChanged => _stateController.stream;

  /// Holds the pointer in place and starts accumulating motion.
  ///
  /// Does nothing where [isSupported] is false, rather than throwing: a caller
  /// that has already checked should not have to check twice, and one that has
  /// not is better served by a camera that does not turn than by a crash.
  Future<void> capture() async {
    if (!_platform.isSupported || _isCaptured) return;

    // Whatever moved the pointer before the capture belongs to the cursor, not
    // to the camera. Keeping it would snap the view on the first frame.
    _dx = 0.0;
    _dy = 0.0;

    _deltaSubscription ??= _platform.deltas.listen(_accumulate);
    await _platform.capture();
  }

  /// Releases the pointer. Motion accumulated but not yet taken is kept, so a
  /// release between two simulation steps does not lose the last fragment.
  ///
  /// The other half of [capture], not a teardown: the lock can be captured
  /// again. [dispose] is the teardown.
  Future<void> release() async {
    if (!_platform.isSupported || !_isCaptured) return;
    await _platform.release();
    _setCaptured(false);
  }

  /// Returns the motion accumulated since the last call and resets it.
  ///
  /// Synchronous by design: it is called from inside the simulation step, where
  /// awaiting anything would mean the step no longer sees a consistent snapshot
  /// of its inputs.
  Offset drainDelta() {
    final delta = Offset(_dx, _dy);
    _dx = 0.0;
    _dy = 0.0;
    return delta;
  }

  void _accumulate(Offset delta) {
    _dx += delta.dx;
    _dy += delta.dy;
  }

  void _onStateChanged(CaptureState state) {
    _setCaptured(state == CaptureState.captured);
  }

  void _setCaptured(bool value) {
    if (_isCaptured == value) return;
    _isCaptured = value;
    _stateController.add(value ? CaptureState.captured : CaptureState.released);
  }

  /// Lets go of the platform's streams. Nothing may be called after it.
  Future<void> dispose() async {
    await _deltaSubscription?.cancel();
    await _stateSubscription.cancel();
    await _stateController.close();
  }
}
