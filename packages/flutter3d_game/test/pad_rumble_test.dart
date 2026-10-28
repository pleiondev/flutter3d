/// A pad's motors, asked for in the game's words.
///
///     flutter test test/pad_rumble_test.dart
library;

import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pad_input/pad_input.dart';
import 'package:pad_input/testing.dart';

void main() {
  late ScriptedGamepad pads;

  setUp(() {
    pads = ScriptedGamepad();
    GamepadPlatform.instance = pads;
  });

  test('the platform pad runs its motors as the game says', () async {
    // Mutation: leave `_PlatformPad.rumble` out, and the default answers
    // false for every controller there is.
    pads.plug(slot: 1);
    final device = PadDevice.platform(slot: 1);

    expect(await device.rumble(PadMotors.heavy), isTrue);
    expect(pads.rumbles.single.index, 1);
    expect(
      pads.rumbles.single.rumble,
      PadRumble(
        strong: PadMotors.heavy.strong,
        weak: PadMotors.heavy.weak,
        duration: PadMotors.heavy.duration,
      ),
    );
  });

  test(
    'a pad input rumbles only a pad it found, at the player\'s strength',
    () async {
      pads.plug(slot: 2);
      final input = PadInput(
        state: InputState(),
        pad: PadDevice.platform(slot: 2),
      );

      expect(
        await input.rumble(PadMotors.medium),
        isFalse,
        reason: 'nothing has been read yet, so no pad is known to be there',
      );
      expect(pads.rumbles, isEmpty);

      input
        ..update(1 / 60)
        ..applySettings(
          const GameSettings().withValue(GameSettingKeys.padRumble, 0.5),
        );
      expect(await input.rumble(PadMotors.medium), isTrue);
      expect(pads.rumbles.single.rumble.strong, PadMotors.medium.strong * 0.5);

      input.applySettings(
        const GameSettings().withValue(GameSettingKeys.padRumble, 0.0),
      );
      expect(
        await input.rumble(PadMotors.heavy),
        isFalse,
        reason: 'a rumble turned all the way down asks nothing of the pad',
      );
      expect(pads.rumbles, hasLength(1));
    },
  );

  test('a device written before rumble stays still', () async {
    expect(await const _Still().rumble(PadMotors.heavy), isFalse);
  });

  test('the pulses a phone has are a pad\'s too, by name', () {
    expect(PadMotors.forPulse('heavy'), PadMotors.heavy);
    expect(PadMotors.forPulse('selection'), PadMotors.selection);
    expect(PadMotors.forPulse('thunder'), isNull);
    expect(
      PadMotors.light.max(PadMotors.medium).strong,
      PadMotors.medium.strong,
    );
    expect(PadMotors.heavy.scaled(0.0).isStop, isTrue);
    expect(PadMotors.heavy.scaled(double.nan).isStop, isTrue);
  });
}

final class _Still extends PadDevice {
  const _Still();

  @override
  void read(PadReading out) => out.disconnect();
}
