import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show RigidPose;

import 'head_pose.dart';

/// Whatever knows where the head is.
///
/// A base class with two implementations in mind and one written: a phone's
/// rotation sensor now, a headset's `xrLocateViews` later. The difference
/// between them is not only accuracy — a runtime also states *when* the pose is
/// for, and a phone cannot — so this deliberately promises only the pose, and
/// the timing belongs to whatever drives the frame.
///
/// **Extended outside this package, and stays extendable through 1.x.** A
/// tracker `extends HeadTracker` and says where the head is; [start] and
/// [stop] do nothing by default, which is right for a tracker with no device
/// behind it, and a member added in a minor release arrives with a body, so a
/// tracker written against 1.0 keeps compiling.
///
/// **Not only for stereo.** [pose] is a plain [ValueListenable], so a mono
/// view — a sky map held up to the stars, a room the phone is turned around
/// in — drives its one `CameraNode` from it with a listener, no `StereoRig`
/// involved:
///
/// ```dart
/// final tracker = SensorHeadTracker();
/// void follow() => camera.setRotation(tracker.pose.value.orientation);
/// tracker.pose.addListener(follow);
/// await tracker.start();
/// // ... and when the view goes:
/// tracker.pose.removeListener(follow);
/// tracker.dispose();
/// ```
///
/// The orientation is already in the engine's frame (Y up, a camera looking
/// down its −Z; `decodeSensorEvent` does the turning), so it goes into the
/// camera as it is; a view with its own north multiplies a fixed turn in
/// front of it. [SensorHeadTracker] reads Android's rotation sensor only: on
/// iOS, as on the desktop and the web, no plugin answers and the pose stays
/// where it was.
abstract base class HeadTracker {
  /// A tracker; a subclass starts nothing here, [start] does.
  HeadTracker();

  /// The latest pose. A listenable rather than a stream so that a widget can be
  /// rebuilt by it without an application holding a subscription.
  ValueListenable<RigidPose> get pose;

  /// Begins following the head. Nothing to begin by default.
  Future<void> start() async {}

  /// Stops following it; the pose stays where it was. Nothing to stop by
  /// default.
  ///
  /// A state transition, not a teardown: [start] may follow it. A tracker
  /// that holds a platform resource lets go of it in its own `dispose`.
  Future<void> stop() async {}
}

/// A [HeadTracker] a test turns by hand: the head is where [turnTo] put it,
/// and only while the tracker follows it.
///
/// **As a sensor behaves.** A pose given while the tracker is stopped is
/// not seen, as a sensor nobody listens to reports nothing; [stop] leaves
/// the pose where it was, and [start] may follow it. [starts] and [stops]
/// count the calls, for a test of who turned the tracker on.
final class ScriptedHeadTracker extends HeadTracker {
  /// A stopped tracker at the identity pose.
  ScriptedHeadTracker();

  final ValueNotifier<RigidPose> _pose = ValueNotifier<RigidPose>(
    RigidPose.identity(),
  );
  bool _following = false;
  int _starts = 0;
  int _stops = 0;

  @override
  ValueListenable<RigidPose> get pose => _pose;

  /// Whether the tracker follows the head now.
  bool get isFollowing => _following;

  /// How many times [start] was called.
  int get starts => _starts;

  /// How many times [stop] was called.
  int get stops => _stops;

  /// The head turns to [pose]: seen when the tracker follows it.
  void turnTo(RigidPose pose) {
    if (_following) _pose.value = pose;
  }

  @override
  Future<void> start() async {
    _starts++;
    _following = true;
  }

  @override
  Future<void> stop() async {
    _stops++;
    _following = false;
  }

  /// Releases [pose]. Nothing may be called after it.
  void dispose() => _pose.dispose();
}

/// A head tracked by the device's own rotation sensor.
///
/// Three degrees of freedom and no more: the sensor says which way the phone is
/// pointing and nothing about where it is. Leaning forward moves nothing, which
/// is honest — a neck model guessing a translation from a rotation is a
/// guess that reads as the room sliding about.
///
/// **Android only.** The package carries an Android side and no iOS one: on
/// an iPhone, as on the desktop and the web, [start] finds no plugin, says so
/// once in the log, and the pose stays where it was. A game that needs a
/// head there extends [HeadTracker] over a motion plugin of its own.
final class SensorHeadTracker extends HeadTracker {
  /// A tracker at the identity pose that opens the
  /// `dev.flutter3d/stereo/head` channel only at [start].
  SensorHeadTracker();

  static const EventChannel _channel = EventChannel(
    'dev.flutter3d/stereo/head',
  );

  final ValueNotifier<RigidPose> _pose = ValueNotifier<RigidPose>(
    RigidPose.identity(),
  );

  StreamSubscription<dynamic>? _subscription;

  @override
  ValueListenable<RigidPose> get pose => _pose;

  @override
  Future<void> start() async {
    if (_subscription != null) return;
    _subscription = _channel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is! List) return;
        _pose.value = decodeSensorEvent(
          event.map((dynamic v) => (v as num).toDouble()).toList(),
        );
      },
      onError: (Object error) {
        // **A platform with no plugin behind the channel is not an error the
        // caller can act on**, and it is the ordinary case on desktop, on the
        // web and on iOS: the pose simply stays where it was, the scene draws,
        // and stereo is still stereo — it just does not follow a head. Said
        // once rather than per frame, because the channel reports it on every
        // listen attempt.
        if (error is MissingPluginException) {
          debugPrint(
            'flutter3d_stereo: no rotation sensor on this platform, so the '
            'head stays where it is. Point it yourself through StereoRig.',
          );
          return;
        }
        debugPrint('flutter3d_stereo: the rotation sensor failed: $error');
      },
    );
  }

  @override
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  /// Stops listening to the sensor and releases [pose]. Nothing may be
  /// called after it.
  void dispose() {
    unawaited(stop());
    _pose.dispose();
  }
}
