// The yard with motorised drawbridges (`drawbridges.f3drun`, under the
// arcade's second genre version) played back on the core through the
// game's own loop, as `drawbridges_tape_test.dart` plays it. Copied into
// `apps/flutter3d_demo_arcade/test/tape_parity/` for its run by
// `tool/digest_platforms.sh versioned`, which compares the lines across
// targets.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'dart:convert';

import 'package:flame_test/flame_test.dart' show initializeGame;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_demo_arcade/src/runs.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

import 'digests.dart';
import 'staged_io.dart' if (dart.library.js_interop) 'staged_web.dart';

void main() {
  test('drawbridges on the core', () async {
    await loadPhysicsCore(url: stagedCoreUrl);
    final started = await preparePhysics();
    expect(started.fallbackBecause, isNull);
    print('parity physics ${started.backend.name}');
    final demo = Demo.fromJson(
      jsonDecode(await readStaged('drawbridges.f3drun'))
          as Map<String, Object?>,
    );
    final it = cpuTestDevice(width: 32, height: 24);
    final game = await initializeGame(
      () => ArcadeGame(withDrawbridges: true)..spawnWorld(it.device, Scene()),
    );
    addTearDown(game.onRemove);
    final lines = DigestLines('drawbridges')..start(demo.start.toJson());
    var steps = 0;
    final observing = game.engineLoop.onStepEnd((StepEventSummary summary) {
      if (summary.resimulated) return;
      steps++;
      lines.after(steps, () => game.runState().toJson());
    });
    final result = replayArcadeRun(demo: demo, game: game);
    observing.cancel();
    lines
      ..end(steps, game.runState().toJson())
      ..printAll();
    expect(result.steps, demo.tape.steps);
    expect(steps, result.steps);
    expect(result.divergence, isNull);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
