/// Which crash leaves a car burning, and for how long: by the crash test its
/// fuel cell was built to, and by the fuel its split tank spills, not by
/// numbers of this game's own.
///
///     flutter test test/wrecks_test.dart
library;

import 'package:flutter3d_demo_racing/src/elements.dart';
import 'package:flutter3d_game_physics/wrecks.dart' show FuelCell;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a crash wrecks a car past what its fuel cell stands', () {
    final stands = FuelCell.racing.standsTo;
    // Mutation: the game's own fourteen metres a second — a crash the
    // cell is built to stand sets the car alight.
    expect(TrackElements.wrecks(before: 30.0, hit: stands - 0.5), isFalse);
    expect(TrackElements.wrecks(before: 30.0, hit: stands + 0.5), isTrue);
    // A car crawling into a wall is not wrecked by stopping.
    expect(TrackElements.wrecks(before: 10.0, hit: 10.0), isFalse);
  });

  test('a wreck burns as long as its spilt fuel lasts', () {
    // Mutation: a burner fed for ever, put out by a timer — no fuel is
    // spilt to run out.
    expect(TrackElements.spiltFuel, greaterThan(0.5));
    expect(TrackElements.spillBurns, inInclusiveRange(10.0, 60.0));
  });
}
