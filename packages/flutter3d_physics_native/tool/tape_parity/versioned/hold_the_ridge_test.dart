// The ridge match (`hold_the_ridge.match.f3drun`, under
// `strategyObjectivesSimulationVersion`) replayed on the core: its order
// tape into a match staged for the ridge, as `objectives_test.dart` plays
// it. Copied into `apps/flutter3d_demo_strategy/test/tape_parity/` for its
// run by `tool/digest_platforms.sh versioned`, which compares the lines
// across targets.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'dart:convert';

import 'package:flutter3d_demo_strategy/src/level_document.dart';
import 'package:flutter3d_demo_strategy/src/map_world.dart';
import 'package:flutter3d_demo_strategy/src/match_recording.dart';
import 'package:flutter3d_demo_strategy/src/staging.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

import 'digests.dart';
import 'staged_io.dart' if (dart.library.js_interop) 'staged_web.dart';

const double _dt = 1.0 / 60.0;

void main() {
  test('hold_the_ridge on the core', () async {
    await loadPhysicsCore(url: stagedCoreUrl);
    final started = await startPhysics(asked: 'native');
    expect(started.fallbackBecause, isNull);
    print('parity physics ${started.backend.name}');
    final demo = RecordedMatch.fromJson(
      jsonDecode(await readStaged('hold_the_ridge.match.f3drun'))
          as Map<String, Object?>,
    ).demo;
    final map = StrategyMap.parse(await readStaged('map_a.json'));
    final StrategyStart replay = openMatch(map, objectives: true);
    final MapWorld world = mapWorldOf(replay.simulation);
    final StrategySimulation simulation = replay.simulation
      ..restore(demo.start);
    final lines = DigestLines('hold_the_ridge')
      ..start(simulation.save().toJson());
    final playback = OrderTapePlayback(
      demo,
      simulation: strategySimulationVersionOf(simulation),
    );
    final checkpoints = DigestTrace();
    var steps = 0;
    while (!playback.isFinished) {
      playback.applyTo(simulation.orders);
      simulation.step(_dt);
      steps++;
      if (steps % checkpoints.every == 0 || steps % digestEvery == 0) {
        final save = simulation.save().toJson();
        if (steps % checkpoints.every == 0) checkpoints.observe(steps, save);
        lines.after(steps, () => save);
      }
    }
    lines
      ..end(steps, simulation.save().toJson())
      ..printAll();
    world.dispose();
    expect(checkpoints.divergenceFromHex(demo.checkpoints.hexDigests), isNull);
    expect(HoldObjectives.of(simulation)!.winner, viewerSide);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
