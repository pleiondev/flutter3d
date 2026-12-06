/// A hand's standing and what a genre does with it — `HandStatus`,
/// 1.0.0-rc.3.
///
///     dart test test/hand_status_test.dart
library;

import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

void main() {
  const jump = GameAction('jump');

  test('three standings, and only a fresh hand is final', () {
    expect(HandStatus.values, <HandStatus>[
      HandStatus.fresh,
      HandStatus.held,
      HandStatus.dropped,
    ]);
    expect(HandStatus.fresh.isFinal, isTrue);
    expect(HandStatus.held.isFinal, isFalse);
    expect(HandStatus.dropped.isFinal, isFalse);
    expect(HandStatus.held.isSent, isTrue);
    expect(HandStatus.dropped.isSent, isFalse);
    expect(HandStatus.byName('held'), HandStatus.held);
    expect(HandStatus.byName('spectating'), isNull);
  });

  test('a dropped hand lets go, and the others leave the state alone', () {
    InputState held() => InputState()..press(jump);
    for (final hand in <HandStatus>[HandStatus.fresh, HandStatus.held]) {
      final state = held();
      expect(state.letGoWhenDropped(hand), isFalse);
      expect(state.held(jump), isTrue);
    }
    final state = held();
    expect(state.letGoWhenDropped(HandStatus.dropped), isTrue);
    expect(state.held(jump), isFalse);
  });

  test('the same hands give the same state, wherever they are applied', () {
    // The server's copy and a client's, fed the same standings in the same
    // order: a packet lost to one is a dropped hand to both.
    final server = InputState();
    final client = InputState();
    for (final hand in <HandStatus>[
      HandStatus.fresh,
      HandStatus.held,
      HandStatus.dropped,
      HandStatus.held,
    ]) {
      for (final side in <InputState>[server, client]) {
        if (!side.letGoWhenDropped(hand)) side.press(jump);
      }
      expect(server.held(jump), client.held(jump));
    }
  });
}
