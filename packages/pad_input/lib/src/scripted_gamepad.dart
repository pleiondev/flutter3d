import 'dart:async';

import 'gamepad_platform_interface.dart';
import 'pad_snapshot.dart';

/// A [GamepadPlatform] a test holds the controllers of: it plugs a pad into
/// a slot, sets what the pad is doing, and pulls it out again.
///
/// **What a backend owes, kept.** A slot with no pad reads as disconnected;
/// [unplug] zeroes the pad *before* it says so on [connectionChanges], so a
/// game that reads it on hearing the news sees nothing held; the slots past
/// the first are real second players, not the first read twice. Install it
/// with `GamepadPlatform.instance = ScriptedGamepad()`, or hand it to a
/// `Gamepad` directly.
///
/// ```dart
/// final pads = ScriptedGamepad();
/// pads.plug().setDown(PadButton.faceSouth, down: true);
/// ```
final class ScriptedGamepad extends GamepadPlatform {
  /// A platform with no pad plugged in.
  ScriptedGamepad();

  final List<PadSnapshot?> _slots = List<PadSnapshot?>.filled(
    GamepadPlatform.maxPads,
    null,
  );
  final StreamController<PadConnection> _connections =
      StreamController<PadConnection>.broadcast(sync: true);
  int _reads = 0;

  @override
  bool get isSupported => true;

  @override
  Stream<PadConnection> get connectionChanges => _connections.stream;

  /// How many times a slot was read.
  int get reads => _reads;

  /// The pad in [slot], to set what it does; null when none is plugged in.
  PadSnapshot? pad({int slot = 0}) => _slots[slot];

  /// Plugs a pad into [slot] and says so; answers the pad, at rest, to set
  /// what it does. A slot already holding one keeps it.
  PadSnapshot plug({int slot = 0}) {
    final held = _slots[slot];
    if (held != null) return held;
    final pad = PadSnapshot()..isConnected = true;
    _slots[slot] = pad;
    _connections.add(PadConnection.connected);
    return pad;
  }

  /// Pulls the pad out of [slot]: zeroed first, then announced.
  void unplug({int slot = 0}) {
    final pad = _slots[slot];
    if (pad == null) return;
    pad.disconnect();
    _slots[slot] = null;
    _connections.add(PadConnection.disconnected);
  }

  /// Every rumble asked of a plugged-in pad, oldest first: what a test
  /// reads to see that a crash shook the controller.
  final List<PadRumbleContext> rumbles = <PadRumbleContext>[];

  /// Takes the rumble of a slot holding a pad, and answers false for an
  /// empty one, as a backend does for a pad that is not there.
  @override
  Future<bool> rumble(PadRumbleContext context) async {
    if (_slots[context.index] == null) return false;
    rumbles.add(context);
    return true;
  }

  @override
  void read(PadSnapshot out) => readPad(PadReadContext(index: 0, out: out));

  @override
  void readPad(PadReadContext context) {
    _reads++;
    final pad = _slots[context.index];
    if (pad == null) {
      context.out.disconnect();
    } else {
      context.out.copyFrom(pad);
    }
  }
}
