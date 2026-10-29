/// V takes the eye off the car and turns it round the falls, and the run
/// does not hear it: a key the window keeps, not one the step reads.
///
///     flutter test test/falls_eye_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_demo_hollow/src/eye.dart';
import 'package:flutter3d_demo_hollow/src/terrain.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample.dart';

void main() {
  test('the falls view looks at the cliff the river drops off', () {
    final target = fallsTarget;
    expect(target.x, closeTo(riverX(cliffTop), 1e-4));
    expect(target.z, inInclusiveRange(cliffTop, cliffFoot));
    // Below the lip and above the lagoon's floor at its foot.
    expect(target.y, lessThan(groundAt(target.x, cliffTop - 0.5)));
    expect(target.y, greaterThan(groundAt(target.x, cliffFoot + 1.0)));
    // An eye sent under the ground stands over it instead.
    final low = orbitEye(target, yaw: 0.0, pitch: -1.2, distance: 30.0);
    expect(
      low.y,
      greaterThanOrEqualTo(
        groundAt(low.x.clamp(0.0, hollowSize), low.z.clamp(0.0, hollowSize)) +
            1.5 -
            1e-4,
      ),
    );
  });

  testWidgets('V turns the eye round the falls, and back to the car', (
    WidgetTester tester,
  ) async {
    final (:run, loop: _) = await openValley(tester);
    await tester.pump(const Duration(milliseconds: 16));
    double toFalls() => run.eye.distanceTo(fallsTarget);
    final behindCar = toFalls();
    final start = HollowEye.falls.start;

    // Mutation: leave V out of `_onKey`, or `_placeCamera` following the
    // car whatever `_eye` says. The eye then stays behind the car.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pump(const Duration(milliseconds: 16));
    expect(toFalls(), closeTo(start.distance, 1e-3));
    expect(run.eye.z, greaterThan(cliffFoot), reason: "from the lagoon's side");
    // The window's key, not the run's: nothing the step reads was pressed.
    expect(run.input.heldNow, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pump(const Duration(milliseconds: 16));
    expect(toFalls(), isNot(closeTo(start.distance, 1e-3)));
    expect(behindCar, isNot(closeTo(start.distance, 1e-3)));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
