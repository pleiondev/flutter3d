/// The dive's sample run: opened on the software rasteriser, a scripted
/// swim recorded through the loop the application installs it in, and
/// played back the way F9 plays a saved one.
///
/// Shared by `test/replay_test.dart` and `tool/record_sample.dart`, so the
/// tape the test replays and the one the site offers are recorded the same
/// way.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_reef/main.dart';
import 'package:flutter3d_demo_reef/src/showcase.dart';
import 'package:flutter3d_demo_reef/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show DemoRecording, DemoReplay, replayDemoOnLoop;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show usePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the replay test's tape is kept.
const String diveTape = 'test/tapes/dive.f3drun';

/// The dive's part of the loop's snapshots, as `main.dart` registers it.
const String divePart = 'reef.run';

/// How long the sample is: four seconds of the dive.
const int sampleSteps = 240;

/// The dive opened in its application on the software rasteriser, with
/// [showcase]'s looks, none unless told: its run and the loop it is
/// installed in.
Future<({ReefRun run, EngineLoop loop})> openDive(
  WidgetTester tester, {
  ReefShowcase showcase = ReefShowcase.off,
}) async {
  tester.view.physicalSize = const Size(96, 54);
  tester.view.devicePixelRatio = 0.12;
  addTearDown(tester.view.reset);
  ({ReefRun run, EngineLoop loop})? opened;
  await tester.pumpWidget(
    ReefApp(
      device: CpuDevice(
        width: 96,
        height: 54,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
        materialCompiler: materialLanguageCompiler,
      ),
      showcase: showcase,
      onRun: (run, loop) => opened = (run: run, loop: loop),
    ),
  );
  for (var round = 0; round < 300 && opened == null; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(opened, isNotNull, reason: 'the reef was never laid');
  return opened!;
}

/// The swim the sample plays: every kind of input the dive reads, not a
/// route to anywhere in particular.
void swim(InputState input, int step) {
  if (step % 40 < 28) {
    input.press(GameAction.moveForward);
  } else {
    input.release(GameAction.moveForward);
  }
  if (step % 90 == 20) input.press(GameAction.moveLeft);
  if (step % 90 == 50) input.release(GameAction.moveLeft);
  if (step % 120 == 10) input.press(ReefActions.dump);
  if (step % 120 == 40) input.release(ReefActions.dump);
  if (step % 120 == 70) input.press(ReefActions.fill);
  if (step % 120 == 85) input.release(ReefActions.fill);
}

/// [steps] steps of [swim] recorded from where [run] is now, stepped
/// through [loop] as the window's frames step it.
Demo recordDive(ReefRun run, EngineLoop loop, {int steps = sampleSteps}) {
  final start = run.save();
  final recording = DemoRecording(
    physics: usePhysics(),
    level: 'reef:wreck',
    levelHash: StateDigest.of(start.toJson()).toRadixString(16),
    start: start,
    seed: 0,
    checkpointEvery: 120,
    simulation: reefSimulation,
    bodies: run.poses,
  );
  final attached = recording.attach(loop);
  final observing = loop.onStepEnd((summary) {
    if (!summary.resimulated) recording.observe(run.save);
  });
  for (var step = 0; step < steps; step++) {
    swim(run.input, step);
    loop.runSteps(1);
  }
  run.input.clear();
  observing.cancel();
  attached.cancel();
  return recording.demo(buildStamp: 'reef-sample');
}

/// [demo] played back into [loop] as F9 plays it.
DemoReplay replayDive(Demo demo, EngineLoop loop) => replayDemoOnLoop(
  demo: demo,
  loop: loop,
  part: divePart,
  simulation: reefSimulation,
  actions: ReefActions.set,
);

/// The tape at [path], read.
Demo readDive(String path) => Demo.fromJson(
  jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
);
