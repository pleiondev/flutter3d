import 'dart:async';
import 'dart:ui' show Offset;

import 'pointer_lock_platform_interface.dart';

/// The pointer capture a phone gets: none, declared rather than merely absent.
///
/// **A declaration, not a new answer.** Off macOS the method channel has always
/// reported `isSupported == false`, because there is no pointer on a phone to
/// hold. What was missing was the pubspec saying so: a package that lists only
/// `macos` is listed for macOS alone on pub.dev, and every package depending on
/// it inherits that — `voxel_game` ran on all five platforms and pub.dev's
/// report called Android, iOS, Windows and Linux "blocked by `pointer_lock`".
/// pub.dev reads the pubspec and not the code, so the code saying no is
/// invisible to it.
///
/// Declared with `dartPluginClass`, so the generated registrant constructs this
/// and nothing native is involved: a platform whose honest answer is "there is
/// no pointer here" needs no channel to say it on.
final class PointerLockUnsupported extends PointerLockPlatform {
  /// Installed by the registrant on the platforms the pubspec declares this
  /// class for.
  ///
  /// Static and argument-less, which is the shape the Flutter tool looks for
  /// when it generates that call.
  static void registerWith() {
    PointerLockPlatform.instance = PointerLockUnsupported();
  }

  /// False, which is what makes a game show its touch controls instead of
  /// waiting for a pointer that will never move.
  @override
  bool get isSupported => false;

  /// Empty rather than a channel nobody answers: `PointerLock` subscribes in
  /// its constructor, so a real channel here would raise
  /// `MissingPluginException` on the first `PointerLock` a phone builds.
  @override
  Stream<Offset> get deltas => const Stream<Offset>.empty();

  @override
  Stream<CaptureState> get stateChanges => const Stream<CaptureState>.empty();

  /// No-ops, and deliberately not throwing: a caller that has checked
  /// [isSupported] should not have to check twice, and one that has not is
  /// better served by a camera that does not turn than by a crash.
  @override
  Future<void> capture() async {}

  @override
  Future<void> release() async {}

  @override
  Future<void> reset() async {}
}
