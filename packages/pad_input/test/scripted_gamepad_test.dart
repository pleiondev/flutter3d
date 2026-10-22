/// `ScriptedGamepad` keeps what a backend owes, read through the real
/// `Gamepad` a game reads its pad with.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:pad_input/pad_input.dart';
import 'package:pad_input/testing.dart';

void main() {
  test('a pad plugged in is read in its slot, and nowhere else', () {
    // Mutation: answer every slot with the first pad in `readPad` — one
    // controller plays both players.
    final pads = ScriptedGamepad();
    pads.plug().setDown(PadButton.faceSouth, down: true);
    final first = PadSnapshot();
    final second = PadSnapshot();
    Gamepad(platform: pads).read(first);
    Gamepad(platform: pads, index: 1).read(second);
    expect(first.isConnected, isTrue);
    expect(first.down(PadButton.faceSouth), isTrue);
    expect(second.isConnected, isFalse);
  });

  test('a pad pulled out is zeroed before it says so', () async {
    // Mutation: announce first, then zero — a game reading the pad on the
    // news still sees the button held.
    final pads = ScriptedGamepad();
    pads.plug().setDown(PadButton.faceSouth, down: true);
    final seen = <bool>[];
    final listening = pads.connectionChanges.listen((PadConnection change) {
      final out = PadSnapshot();
      pads.read(out);
      seen.add(out.down(PadButton.faceSouth));
    });
    pads.unplug();
    await listening.cancel();
    expect(seen, <bool>[false]);
    expect(pads.pad(), isNull);
  });

  test('installs as the platform, which an implements-fake cannot', () {
    final before = GamepadPlatform.instance;
    addTearDown(() => GamepadPlatform.instance = before);
    final pads = ScriptedGamepad();
    GamepadPlatform.instance = pads;
    expect(GamepadPlatform.instance, same(pads));
  });
}
