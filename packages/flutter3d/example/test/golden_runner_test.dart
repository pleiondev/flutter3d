/// What a frame the device declined part of settles in a golden run, and
/// that a run draws without the display.
///
///     flutter test test/golden_runner_test.dart
///
/// A refused pipeline is told once, on the first frame that needed it, and its
/// draws are skipped from then on. The runner used to look only at its capture
/// frame, by which time the list was empty, so a scene missing whatever that
/// pipeline drew was compared — or recorded — as if it were the whole picture.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_example/src/spike/golden_runner.dart';
import 'package:flutter3d_example/src/spike/golden_scene.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _scene = GoldenScene(name: 'refusing', source: 'Teapot');

const _refusal = PipelineRefusedException(
  pipeline: 'MeshVertex+GrassOpaque',
  backend: 'FakeBackend',
  reason: PipelineRefusalReason.link,
  detail: 'the driver would not link it',
);

/// Ended the run with [code]; thrown so that `Never` holds in a test.
final class RunEnded implements Exception {
  const RunEnded(this.code);
  final int code;
}

FrameResult _frame(
  GraphicsDevice device, {
  List<PipelineRefusedException> refusals = const [],
  int? width,
  bool held = false,
}) => FrameResult(
  frame: device.createTexture(
    RenderTargetDescriptor(
      width: width ?? _scene.width,
      height: _scene.height,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  ),
  held: held,
  cpuMicros: 1,
  submitMicros: 1,
  drawCalls: 1,
  triangles: 1,
  instances: 1,
  culled: 0,
  pipelineSwitches: 1,
  debugLines: 0,
  lights: 0,
  lightsDropped: 0,
  pipelines: 1,
  shadowCasters: 0,
  skinnedDraws: 0,
  pipelineRefusals: refusals,
);

void main() {
  for (final update in [false, true]) {
    test('a refusal on an early frame fails the scene there '
        '(${update ? 'recording' : 'comparing'})', () {
      // Mutation: drop the refusal check from `GoldenRunner.offer`, and the
      // refused frame is counted like any other; nothing ends the run, and the
      // capture frame eighty-nine frames later carries no refusal to fail on.
      final said = <String>[];
      final runner = GoldenRunner.forTest(
        _scene,
        update: update,
        say: said.add,
        exit: (code) => throw RunEnded(code),
      );
      final device = FakeBackend();

      runner
        ..offer(device, _frame(device))
        ..offer(device, _frame(device));
      expect(said, isEmpty);

      expect(
        () => runner.offer(device, _frame(device, refusals: const [_refusal])),
        throwsA(isA<RunEnded>().having((e) => e.code, 'code', 1)),
      );
      expect(said, hasLength(1));
      expect(said.single, startsWith('GOLDEN refusing: FAILED — '));
      expect(said.single, contains(_refusal.message));
      expect(said.single, contains('on frame 3'));

      // Ended for good: a later frame, the capture frame included, says
      // nothing more and is neither compared nor recorded.
      for (var i = 0; i < GoldenRunner.captureFrame; i++) {
        runner.offer(device, _frame(device));
      }
      expect(said, hasLength(1));
    });
  }

  test('a held frame is not counted towards the capture frame', () async {
    // Mutation: drop the `held` check from `GoldenRunner.offer`, and the held
    // answer on the ninetieth call is taken as the capture: the picture of the
    // frame before, which is how the temporal scenes missed under load. The
    // held frame here carries a target of the wrong width so that capturing
    // it says so in the verdict.
    final said = <String>[];
    final ended = <Object>[];
    final runner = GoldenRunner.forTest(
      _scene,
      say: said.add,
      exit: (code) => throw RunEnded(code),
    );
    final device = FakeBackend();
    // The verdict is reached after an await and ends by throwing, so it is
    // caught here rather than left to fail the test as an unhandled error.
    void offer(FrameResult frame) => runZonedGuarded(
      () => runner.offer(device, frame),
      (error, _) => ended.add(error),
    );

    for (var i = 1; i < GoldenRunner.captureFrame; i++) {
      offer(_frame(device));
    }
    offer(_frame(device, width: 1, held: true));
    await pumpEventQueue();
    expect(said, isEmpty, reason: 'a held frame was taken as the capture');

    offer(_frame(device));
    await pumpEventQueue();
    expect(said, isNotEmpty);
    expect(said.first, isNot(contains('rendered 1x')));
  });

  testWidgets('a golden run draws while the application is hidden', (
    tester,
  ) async {
    // Mutation: make `drive` start nothing, and the ticker never runs: a
    // hidden application gets no frame the framework schedules, which is the
    // run that sat until its time ran out because its window was covered.
    // ignore: invalid_use_of_protected_member
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(
      // ignore: invalid_use_of_protected_member
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    var ticks = 0;
    final ticker = Ticker((_) => ticks++)..start();
    final runner = GoldenRunner.forTest(
      _scene,
      say: (_) {},
      exit: (code) => throw RunEnded(code),
    )..drive();

    // Time passes and nothing pumps: only the runner can draw a frame here.
    await tester.binding.delayed(GoldenRunner.pumpInterval * 10);
    // Stopped before the test ends rather than in a tear-down, which runs
    // after the binding has checked for timers and tickers left behind.
    runner.stop();
    ticker.dispose();
    expect(ticks, greaterThanOrEqualTo(5));
  });
}
