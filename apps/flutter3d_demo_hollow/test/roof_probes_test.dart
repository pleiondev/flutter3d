/// Which roof burns, answered by probes rather than by reading the world.
///
///     flutter test test/roof_probes_test.dart
///
/// The reel used to ask the core's world directly whether each roof was
/// alight, a read a simulation in another isolate cannot answer. The valley
/// now puts a probe on every hut and reads the roof in its own step; what
/// the loop publishes is all a reader needs.
library;

import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_hollow/src/looks.dart';
import 'package:flutter3d_demo_hollow/src/staging.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the probe on hut [k] read at the last step, or null for no reading.
double? _roof(EngineLoop loop, int k) {
  for (final reading in loop.probeReadings) {
    if (reading.probe == HollowRun.roofProbe(k)) return reading.value.single;
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => startPhysics(asked: 'native'));

  test('a probe on each hut says whether its roof burns', () async {
    final device = CpuDevice(
      width: 32,
      height: 32,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'Liquid': cpuUnlitStage,
      }),
    );
    final renderer = Renderer.create(device: device);
    final scene = Scene();
    final elements = await Elements.adopt(
      NativeWorld(),
      device: device,
      renderer: renderer,
      scene: scene,
      load: rootBundle.load,
    );
    final run = HollowRun(
      device: device,
      scene: scene,
      elements: elements,
      looks: await HollowLooks.load(device),
    );
    addTearDown(run.dispose);
    final loop = EngineLoop(input: run.input);
    run
      ..install(loop)
      ..probeRoofs(loop);

    loop.runSteps(1);
    final huts = run.village.huts;
    expect(huts, isNotEmpty);
    for (var k = 0; k < huts.length; k++) {
      expect(
        _roof(loop, k),
        0.0,
        reason: 'hut $k burns before anything lit it',
      );
    }

    // Mutation: have the sampler read the walls, and the roof never shows.
    run.world.setTemperature(huts.first.roof, 1000.0);
    loop.runSteps(3);
    expect(_roof(loop, 0), 1.0);
    expect(_roof(loop, huts.length - 1), 0.0);
  });
}
