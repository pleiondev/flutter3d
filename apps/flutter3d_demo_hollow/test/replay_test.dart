/// The valley's tape plays back where it went: the committed one, and one
/// recorded now.
///
///     flutter test test/replay_test.dart
///
/// **Played with the show on, recorded with it off**: the rings, the
/// ribbons and the rollers' sounds read the run and never write it, so the
/// tape replays under them byte for byte.
///
/// Mutation: change a number the valley steps with — the car's `_push`,
/// 910 rather than 900 — and the committed tape parts from its checkpoints
/// at step 120. A look that wrote the run would do the same.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_demo_hollow/src/show.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample.dart';

void main() {
  testWidgets('the valley plays back its tape, and a run recorded now', (
    WidgetTester tester,
  ) async {
    final (:run, :loop) = await openValley(
      tester,
      show: const HollowShowSettings(),
    );

    final kept = replayValley(readValley(valleyTape), loop);
    expect(kept.steps, sampleSteps);
    expect(kept.divergence, isNull, reason: 'the committed tape');
    expect(kept.eventDivergence, isNull, reason: 'the committed tape');

    final now = replayValley(recordValley(run, loop, steps: 120), loop);
    expect(now.steps, 120);
    expect(now.divergence, isNull);
    expect(now.eventDivergence, isNull);

    await tester.pumpWidget(const SizedBox());
  });
}
