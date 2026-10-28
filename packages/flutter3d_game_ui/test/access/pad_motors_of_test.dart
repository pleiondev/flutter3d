/// A reaction felt in a pad's two motors.
///
///     flutter test test/access/pad_motors_of_test.dart
library;

import 'package:flutter3d_game/flutter3d_game.dart' show PadMotors;
import 'package:flutter3d_game_kit/reactions.dart';
import 'package:flutter3d_game_ui/access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('a reaction with nothing to feel stops nothing and starts nothing', () {
    expect(padMotorsOf(Reaction.none).isStop, isTrue);
    expect(
      padMotorsOf(const Reaction(jolts: <Felt>[Felt.widen(0.2)])).isStop,
      isTrue,
      reason: 'a widening is a look, not a knock',
    );
  });

  test('a phone\'s pulse is the pad\'s pulse of the same name', () {
    // Mutation: drop the haptics from `padMotorsOf` and a reaction that only
    // buzzes a phone leaves a pad still.
    expect(
      padMotorsOf(const Reaction(haptics: <Haptic>[Haptic.heavy])),
      PadMotors.heavy,
    );
  });

  test('a kick knocks by how far it goes, a shake by how wide', () {
    expect(
      padMotorsOf(Reaction(jolts: <Felt>[Felt.kick(Vector3(0, -0.05, 0))])),
      PadMotors.light,
    );
    expect(
      padMotorsOf(Reaction(jolts: <Felt>[Felt.kick(Vector3(0, -0.18, 0))])),
      PadMotors.medium,
    );
    final shake = padMotorsOf(
      const Reaction(jolts: <Felt>[Felt.shake(0.25, seconds: 0.4)]),
    );
    expect(shake.strong, closeTo(PadMotors.heavy.strong / 2, 1e-9));
    expect(shake.duration, const Duration(milliseconds: 400));
  });

  test('one frame\'s jolts are felt as one rumble, the strongest of each', () {
    final both = padMotorsOf(
      Reaction(
        jolts: <Felt>[
          Felt.kick(Vector3(0, -0.05, 0)),
          const Felt.shake(0.5, seconds: 0.3),
        ],
        haptics: const <Haptic>[Haptic.selection],
      ),
    );
    expect(both.strong, PadMotors.heavy.strong);
    expect(both.weak, PadMotors.heavy.weak);
    expect(both.duration, const Duration(milliseconds: 300));
  });
}
