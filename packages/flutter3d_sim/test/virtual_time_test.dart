/// Virtual time: a clock that pauses, runs at a speed and clamps a hitch,
/// journalled as the time scale is, and multiplying with it.
///
///     dart test test/virtual_time_test.dart
library;

import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

const WorldTiming _binary = WorldTiming(stepRate: 64.0);
const double _tick = 1.0 / 64.0;

FrameSpan _gap(double seconds) =>
    FrameSpan(to: Duration(microseconds: (seconds * 1e6).round()));

void main() {
  group('VirtualTime', () {
    test('runs at its speed, holds still paused, and clamps a hitch', () {
      final time = VirtualTime(maxStepSeconds: 0.1);
      expect(time.elapsed(_gap(0.02)), closeTo(0.02, 1e-9));
      time.speed = 0.5;
      expect(time.elapsed(_gap(0.02)), closeTo(0.01, 1e-9));
      time.isPaused = true;
      expect(time.elapsed(_gap(0.02)), 0.0);
      time
        ..isPaused = false
        ..speed = 2.0;
      // Mutation: scale before clamping, and a hitch at double speed runs
      // two maximum steps.
      expect(time.elapsed(_gap(3.0)), closeTo(0.2, 1e-9));
      expect(time.clampedSeconds, closeTo(2.9, 1e-9));
      expect(time.seconds, closeTo(0.02 + 0.01 + 0.2, 1e-9));
    });

    test('reads another source in place of the wall clock', () {
      final manual = ManualTime();
      final time = VirtualTime(source: manual, speed: 3.0);
      manual.advance(0.05);
      expect(time.elapsed(_gap(1.0)), closeTo(0.15, 1e-9));
    });

    test('refuses a speed or a step it cannot run', () {
      expect(() => VirtualTime(speed: -1.0), throwsArgumentError);
      expect(() => VirtualTime(speed: double.nan), throwsArgumentError);
      expect(() => VirtualTime(maxStepSeconds: 0.0), throwsArgumentError);
      expect(() => VirtualTime()..speed = double.infinity, throwsArgumentError);
    });

    test('says each change to whoever listens, once', () {
      final time = VirtualTime();
      var heard = 0;
      final registration = time.onChange(() => heard++);
      time
        ..speed = 1.0
        ..isPaused = false;
      expect(heard, 0, reason: 'nothing changed');
      time
        ..speed = 0.5
        ..isPaused = true
        ..maxStepSeconds = 0.5;
      expect(heard, 3);
      registration.cancel();
      time.speed = 2.0;
      expect(heard, 3);
    });
  });

  group('on the loop', () {
    test('multiplies with timeScale', () {
      // Mutation: let the loop's scale replace the source's speed.
      final loop = EngineLoop(input: InputState(), timing: _binary)
        ..time = VirtualTime(speed: 0.5)
        ..timeScale = 0.5;
      var steps = 0;
      for (var i = 0; i < 64; i++) {
        steps += loop.frameAtVsync(
          Duration(microseconds: (i * _tick * 1e6).round()),
        )!;
      }
      // 63 gaps of a step each, at a quarter speed.
      expect(steps, 15);
    });

    test('is journalled where it changed, and a replay changes it there', () {
      final time = VirtualTime();
      final loop = EngineLoop(input: InputState(), timing: _binary)
        ..time = time;
      loop.runSteps(3);
      time.speed = 0.25;
      loop.runSteps(2);
      time.isPaused = true;
      expect(loop.journal, <LoopChange>[
        const LoopVirtualTime(step: 3, speed: 0.25, paused: false),
        const LoopVirtualTime(step: 5, speed: 0.25, paused: true),
      ]);
      expect(loop.journal.first.affectsSimulation, isFalse);

      // Through JSON, as a run file carries it.
      final written = <LoopChange>[
        for (final change in loop.journal) LoopChange.fromJson(change.toJson()),
      ];
      final replayTime = VirtualTime();
      final replay = EngineLoop(input: InputState(), timing: _binary)
        ..time = replayTime
        ..schedule(written);
      replay.runSteps(4);
      expect(replayTime.speed, 0.25);
      expect(replayTime.isPaused, isFalse);
      replay.runSteps(2);
      expect(replayTime.isPaused, isTrue);
      expect(
        replay.journal.map((c) => c.toJson()),
        loop.journal.map((c) => c.toJson()),
      );
    });

    test('a source the loop no longer reads is not journalled', () {
      final time = VirtualTime();
      final loop = EngineLoop(input: InputState())..time = time;
      loop.time = const TimeSource.realTime();
      time.speed = 0.5;
      expect(loop.journal, isEmpty);
    });
  });
}
