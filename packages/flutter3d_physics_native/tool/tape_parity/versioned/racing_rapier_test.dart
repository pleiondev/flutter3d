// The racing tape recorded on Rapier (`racing_rapier.f3drun`, under
// `racingOnRapierSimulationVersion`) played on Rapier: natively the library
// its package's hook builds, in a browser the same crate compiled to
// WebAssembly. Copied into `apps/flutter3d_demo_racing/test/tape_parity/`
// for its run by `tool/digest_platforms.sh versioned`, which compares the
// lines across targets.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'dart:convert';

import 'package:flutter3d_demo_racing/src/race_options.dart';
import 'package:flutter3d_demo_racing/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter_test/flutter_test.dart';

import 'digests.dart';
import 'staged_io.dart' if (dart.library.js_interop) 'staged_web.dart';

const double _dt = 1.0 / 60.0;

const GameAction _throttle = GameAction('throttle');
const GameAction _brake = GameAction('brake');
const GameAction _left = GameAction('steerLeft');
const GameAction _right = GameAction('steerRight');
const GameAction _handbrake = GameAction('handbrake');

/// As `main.dart` reads the driver.
void _readDriver(RacingSimulation sim, InputState input) {
  sim.inputs[0]
    ..throttle = input.magnitude(_throttle)
    ..brake = input.magnitude(_brake)
    ..handbrake = input.held(_handbrake)
    ..steer = input.magnitude(_right) - input.magnitude(_left);
}

void main() {
  test('racing_rapier on Rapier', () async {
    await RapierPhysics.load(url: stagedRapierUrl);
    expect(RapierPhysics.isAvailable, isTrue, reason: 'Rapier is not built');
    print('parity physics rapier');
    final demo = Demo.fromJson(
      jsonDecode(await readStaged('racing_rapier.f3drun'))
          as Map<String, Object?>,
    );
    expect(demo.refusalOn(racingOnRapierSimulationVersion), isNull);
    final document = TrackDocument.fromJson(
      jsonDecode(await readStaged('ring.json')) as Map<String, Object?>,
    );
    final world = CollisionWorld(backend: const RapierPhysics());
    document.level?.addTo(world);
    final staged = stage(document, world, cars: 1, laps: 1);
    staged.sim.restore(demo.start);
    final lines = DigestLines('racing_rapier')
      ..start(staged.sim.save().toJson());
    final input = InputState();
    final playback = InputTapePlayback.tape(demo.tape);
    final trace = DigestTrace();
    var steps = 0;
    while (!playback.isFinished) {
      playback.applyTo(input);
      _readDriver(staged.sim, input);
      staged.sim.step(_dt);
      steps++;
      final save = staged.sim.save().toJson();
      trace.observe(steps, save);
      lines.after(steps, () => save);
      input.endStep();
    }
    lines
      ..end(steps, staged.sim.save().toJson())
      ..printAll();
    expect(steps, demo.steps);
    expect(trace.divergenceFromHex(demo.checkpoints.hexDigests), isNull);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
