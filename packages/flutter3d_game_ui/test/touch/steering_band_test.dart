/// The analogue wheel a thumb steers with, for a player with no keyboard.
///
///     flutter test test/steering_band_test.dart
///
/// Moved here from the racing demo with the band itself. What is checked is
/// what a finger means to the vehicle: the arithmetic a game that steers with
/// it performs on whatever the devices said.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_game_ui/touch.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

const GameAction _left = GameAction('steerLeft');
const GameAction _right = GameAction('steerRight');

/// The steering the game would ask the car for, given what the devices said.
double _steer(InputState input) =>
    input.magnitude(_right) - input.magnitude(_left);

void main() {
  testWidgets('the wheel is analogue, which is the whole point of it', (
    WidgetTester tester,
  ) async {
    // A car steered by two buttons is either straight or at full lock, which is
    // undriveable at speed — the same complaint that made the racing demo read
    // magnitudes instead of presses.
    //
    // Mutation: write `to.sign` rather than `to` in `_steer` — the quarter
    // reads as full lock and this fails; drop `_release` from `onPointerUp`
    // and the last expectation does.
    final input = InputState();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SteeringBand(state: input, left: _left, right: _right),
        ),
      ),
    );

    final band = tester.getRect(find.byType(SteeringBand));
    // A quarter of the way right of centre.
    final gesture = await tester.startGesture(
      Offset(band.center.dx + band.width * 0.25, band.center.dy),
    );
    await tester.pump();

    expect(_steer(input), closeTo(0.5, 1e-6));

    await gesture.moveTo(Offset(band.left + 1, band.center.dy));
    await tester.pump();
    expect(
      _steer(input),
      closeTo(-1.0, 0.02),
      reason: 'the far left of the band is not full left lock',
    );

    await gesture.up();
    await tester.pump();
    expect(
      _steer(input),
      0.0,
      reason:
          'the wheel stayed over after the thumb '
          'came off, which is a car that drives into the wall by itself',
    );
  });

  testWidgets('and one side of it speaks at a time', (
    WidgetTester tester,
  ) async {
    // The obvious shape sets both actions. A game subtracts them, so a
    // wheel that asks for full left *and* full right is a wheel that does
    // nothing at all — and it looks fine on screen.
    //
    // Mutation: set the left side to `to.abs()` — this fails.
    final input = InputState();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SteeringBand(state: input, left: _left, right: _right),
        ),
      ),
    );

    final band = tester.getRect(find.byType(SteeringBand));
    await tester.startGesture(Offset(band.right - 1, band.center.dy));
    await tester.pump();

    expect(input.magnitude(_right), closeTo(1.0, 0.02));
    expect(input.magnitude(_left), 0.0);
  });

  testWidgets('and the thumb on the wheel outranks a key held down', (
    WidgetTester tester,
  ) async {
    // **The mutation that survived the first version of this file**, and the
    // reason the idle side is set to nought rather than withdrawn: a magnitude
    // absent falls back to whatever is held, so on a machine with both a
    // keyboard and a screen a forgotten key steers against the thumb. Setting
    // both says the wheel is what the player is moving; releasing withdraws
    // both, and the keyboard has it back.
    //
    // Mutation: `clearMagnitude` the idle side in `_steer` rather than set it
    // to nought — the first expectation fails.
    final input = InputState()..press(_left);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SteeringBand(state: input, left: _left, right: _right),
        ),
      ),
    );

    final band = tester.getRect(find.byType(SteeringBand));
    final gesture = await tester.startGesture(
      Offset(band.right - 1, band.center.dy),
    );
    await tester.pump();

    expect(
      _steer(input),
      closeTo(1.0, 0.02),
      reason: 'a key nobody is looking at is steering against the thumb',
    );

    await gesture.up();
    await tester.pump();

    expect(
      _steer(input),
      -1.0,
      reason: 'the wheel kept the wheel after the thumb came off it',
    );
  });

  testWidgets('and a second thumb on the band does not take it', (
    WidgetTester tester,
  ) async {
    // One control, one pointer. A band that took the newest would jump to
    // wherever a stray finger landed on it — which is where a player's other
    // hand rests.
    //
    // Mutation: drop the `_pointer != null` guard from `onPointerDown` — this
    // fails.
    final input = InputState();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SteeringBand(state: input, left: _left, right: _right),
        ),
      ),
    );

    final band = tester.getRect(find.byType(SteeringBand));
    await tester.startGesture(
      Offset(band.right - 1, band.center.dy),
      pointer: 1,
    );
    await tester.pump();
    await tester.startGesture(
      Offset(band.left + 1, band.center.dy),
      pointer: 2,
    );
    await tester.pump();

    expect(
      _steer(input),
      closeTo(1.0, 0.02),
      reason: 'the second finger took the wheel',
    );
  });
}
