import 'dart:async';
import 'dart:ui' show Offset;

import 'pointer_lock_platform_interface.dart';

/// A [PointerLockPlatform] a test drives: it grants a capture unless told
/// not to, reports the motion a test [move]s the mouse by, and loses the
/// capture the way a window loses focus.
///
/// **As a platform reports.** A granted capture and every release, asked
/// for or not, arrive on [stateChanges]; a refused one reports nothing and
/// leaves the pointer free; motion is reported only while the pointer is
/// held, since a free mouse moves a cursor. [calls] keeps what the plugin
/// was asked, in order. Install it with
/// `PointerLockPlatform.instance = ScriptedPointerLock()`.
final class ScriptedPointerLock extends PointerLockPlatform {
  /// A platform that can ([isSupported]) or cannot capture the pointer.
  ScriptedPointerLock({this.isSupported = true});

  @override
  final bool isSupported;

  /// Whether the next [capture] is refused, as a browser refuses one with
  /// no user gesture. Settable.
  bool refuses = false;

  final StreamController<Offset> _deltas = StreamController<Offset>.broadcast(
    sync: true,
  );
  final StreamController<CaptureState> _states =
      StreamController<CaptureState>.broadcast(sync: true);
  final List<String> _calls = <String>[];
  bool _captured = false;

  /// Every call the plugin made, by name, oldest first.
  List<String> get calls => List<String>.unmodifiable(_calls);

  /// Whether the pointer is held now.
  bool get isCaptured => _captured;

  @override
  Stream<Offset> get deltas => _deltas.stream;

  @override
  Stream<CaptureState> get stateChanges => _states.stream;

  /// Moves the mouse by [delta]: reported while the pointer is held.
  void move(Offset delta) {
    if (_captured) _deltas.add(delta);
  }

  /// Takes the pointer away unasked, as Escape or a lost focus does.
  void loseFocus() => _set(false);

  @override
  Future<void> capture() async {
    _calls.add('capture');
    if (!isSupported || refuses) return;
    _set(true);
  }

  @override
  Future<void> release() async {
    _calls.add('release');
    _set(false);
  }

  @override
  Future<void> reset() async {
    _calls.add('reset');
    _set(false);
  }

  void _set(bool captured) {
    if (captured == _captured) return;
    _captured = captured;
    _states.add(captured ? CaptureState.captured : CaptureState.released);
  }
}
