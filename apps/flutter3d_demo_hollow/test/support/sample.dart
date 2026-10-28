/// The valley's sample run: opened on the software rasteriser, a scripted
/// drive recorded through the loop the application installs it in, and
/// played back the way F9 plays a saved one.
///
/// Shared by `test/replay_test.dart` and `tool/record_sample.dart`, so the
/// tape the test replays and the one the site offers are recorded the same
/// way.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart' show GraphicsDevice;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_hollow/main.dart';
import 'package:flutter3d_demo_hollow/src/show.dart';
import 'package:flutter3d_demo_hollow/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show DemoRecording, DemoReplay, replayDemoOnLoop;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show startPhysics, usePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the replay test's tape is kept.
const String valleyTape = 'test/tapes/valley.f3drun';

/// The valley's part of the loop's snapshots, as `main.dart` registers it.
const String valleyPart = 'hollow.run';

/// How long the sample is: four seconds of the valley.
const int sampleSteps = 240;

/// The software rasteriser, the river and the lava drawn unlit.
GraphicsDevice _cpuDevice() => CpuDevice(
  width: 96,
  height: 54,
  shaders: CpuShaderLibrary(<String, CpuStage>{
    ...builtinCpuShaders(),
    'Liquid': cpuUnlitStage,
  }),
  // The rings' stage, from its material source.
  materialCompiler: materialLanguageCompiler,
);

/// The valley opened in its application on the software rasteriser, with
/// [show]'s parts, none unless told: its run and the loop it is installed
/// in.
Future<({HollowRun run, EngineLoop loop})> openValley(
  WidgetTester tester, {
  HollowShowSettings show = HollowShowSettings.off,
}) async {
  await tester.runAsync(() => startPhysics(asked: 'native'));
  tester.view.physicalSize = const Size(96, 54);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  ({HollowRun run, EngineLoop loop})? opened;
  await tester.pumpWidget(
    HollowApp(
      device: _cpuDevice(),
      show: show,
      onRun: (run, loop) => opened = (run: run, loop: loop),
    ),
  );
  for (var round = 0; round < 300 && opened == null; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(opened, isNotNull, reason: 'the valley never opened');
  return opened!;
}

/// The drive the sample plays: throttle, steering and the brake, not a
/// route to anywhere in particular.
void drive(InputState input, int step) {
  if (step % 60 < 45) {
    input.press(GameAction.moveForward);
  } else {
    input.release(GameAction.moveForward);
  }
  if (step % 80 == 20) input.press(GameAction.moveLeft);
  if (step % 80 == 45) input.release(GameAction.moveLeft);
  if (step % 120 == 100) input.press(HollowActions.brake);
  if (step % 120 == 115) input.release(HollowActions.brake);
}

/// [steps] steps of [drive] recorded from where [run] is now, stepped
/// through [loop] as the window's frames step it.
Demo recordValley(HollowRun run, EngineLoop loop, {int steps = sampleSteps}) {
  final start = run.save();
  final recording = DemoRecording(
    physics: usePhysics(),
    level: 'hollow:valley',
    levelHash: StateDigest.of(start.toJson()).toRadixString(16),
    start: start,
    seed: 7,
    checkpointEvery: 120,
    simulation: hollowSimulation,
    bodies: run.poses,
  );
  final attached = recording.attach(loop);
  final observing = loop.onStepEnd((summary) {
    if (!summary.resimulated) recording.observe(run.save);
  });
  for (var step = 0; step < steps; step++) {
    drive(run.input, step);
    loop.runSteps(1);
  }
  run.input.clear();
  observing.cancel();
  attached.cancel();
  return recording.demo(buildStamp: 'hollow-sample');
}

/// [demo] played back into [loop] as F9 plays it.
DemoReplay replayValley(Demo demo, EngineLoop loop) => replayDemoOnLoop(
  demo: demo,
  loop: loop,
  part: valleyPart,
  simulation: hollowSimulation,
  actions: HollowActions.set,
);

/// The tape at [path], read.
Demo readValley(String path) => Demo.fromJson(
  jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
);
