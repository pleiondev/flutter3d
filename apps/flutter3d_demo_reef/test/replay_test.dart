/// The dive's tape plays back where it went: the committed one, and one
/// recorded now.
///
///     flutter test test/replay_test.dart
///
/// **Played with the showcase on, recorded with it off**: the murk, the
/// soft coral and the caustics read the dive and never write it, so the
/// tape replays under them byte for byte.
///
/// Mutation: change a number the dive steps with — the diver's `thrust`,
/// 61 rather than 60 — and the committed tape parts from its checkpoints
/// at step 120. A look that wrote the dive would do the same.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_demo_reef/src/showcase.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample.dart';

void main() {
  testWidgets('the dive plays back its tape, and a run recorded now', (
    WidgetTester tester,
  ) async {
    final (:run, :loop) = await openDive(
      tester,
      showcase: const ReefShowcase(),
    );

    final kept = replayDive(readDive(diveTape), loop);
    expect(kept.steps, sampleSteps);
    expect(kept.divergence, isNull, reason: 'the committed tape');
    expect(kept.eventDivergence, isNull, reason: 'the committed tape');

    final now = replayDive(recordDive(run, loop, steps: 120), loop);
    expect(now.steps, 120);
    expect(now.divergence, isNull);
    expect(now.eventDivergence, isNull);

    await tester.pumpWidget(const SizedBox());
  });
}
