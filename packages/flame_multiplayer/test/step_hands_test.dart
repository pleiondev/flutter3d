/// A game's view of each player's hand on a step: fresh, held from the last
/// one heard, or dropped with the machine that sent it, read the same from
/// a rollback's step and from a party's.
///
///     dart test test/step_hands_test.dart
library;

import 'package:flame_multiplayer/flame_multiplayer.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show HandStatus;
import 'package:test/test.dart';

const Map<String, Object?> _fire = <String, Object?>{'fire': true};

void main() {
  group('from a rollback step', () {
    final step = RollbackStep(
      step: 40,
      frames: const <int, Map<String, Object?>>{0: _fire, 1: _fire, 2: _fire},
      predicted: const <int>{1},
      disconnected: const <int>{2},
      resimulated: false,
    );
    final hands = StepHands.rollback(step);

    test('a heard hand is fresh, a guessed one held, a gone one dropped', () {
      expect(hands.step, 40);
      expect(hands.handOf(0), PlayerHand.fresh);
      // Mutation: reading a prediction as fresh lets a game play a hit
      // marker it will have to take back.
      expect(hands.handOf(1), PlayerHand.held);
      expect(hands.handOf(2), PlayerHand.dropped);
      expect(hands.dropped, <int>[2]);
      expect(hands.held, <int>[1]);
    });

    test('a dropped player lets go when the game says so', () {
      // Mutation: feeding the last hand to a player whose machine is gone
      // keeps them firing for the rest of the match.
      expect(hands.frameOf(2, dropped: DroppedHand.release), isEmpty);
      expect(hands.frameOf(2), _fire, reason: 'held by default, as rc.2 did');
      expect(hands.frameOf(1, dropped: DroppedHand.release), _fire);
      expect(hands.frames(dropped: DroppedHand.release), <int, Object?>{
        0: _fire,
        1: _fire,
        2: <String, Object?>{},
      });
    });

    test('a slot the step does not have is refused', () {
      expect(() => hands.handOf(7), throwsRangeError);
    });
  });

  group('from a party step', () {
    final hands = StepHands.party(
      PartyStep(
        step: 9,
        frames: const <int, Map<String, Object?>>{0: _fire, 1: _fire, 2: _fire},
        inputs: const <int, PartyInput>{
          1: PartyInput.reused,
          2: PartyInput.gone,
        },
      ),
    );

    test('the same three views, from the party\'s words', () {
      expect(hands.handOf(0), PlayerHand.fresh);
      expect(hands.handOf(1), PlayerHand.held);
      expect(hands.handOf(2), PlayerHand.dropped);
      expect(hands.slots, <int>[0, 1, 2]);
    });
  });

  test('a name this build does not know is none of its values', () {
    // Open sets: a minor may name more, and a reader of an older build
    // answers null rather than guessing.
    expect(PlayerHand.byName('fresh'), PlayerHand.fresh);
    expect(PlayerHand.byName('benched'), isNull);
  });

  test('a hand reads as the genre\'s standing, from either net layer', () {
    expect(PlayerHand.fresh.status, HandStatus.fresh);
    expect(PlayerHand.held.status, HandStatus.held);
    expect(PlayerHand.dropped.status, HandStatus.dropped);
    final rollback = StepHands.rollback(
      RollbackStep(
        step: 1,
        frames: const <int, Map<String, Object?>>{0: _fire, 1: _fire, 2: _fire},
        predicted: const <int>{1},
        disconnected: const <int>{2},
        resimulated: false,
      ),
    );
    expect(
      <HandStatus>[for (final s in rollback.slots) rollback.handOf(s).status],
      <HandStatus>[HandStatus.fresh, HandStatus.held, HandStatus.dropped],
    );
  });
}
