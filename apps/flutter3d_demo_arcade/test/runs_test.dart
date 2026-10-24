/// A run of the yard, recorded as it is flown and played back on a fresh
/// yard to the same digests.
library;

import 'package:flame_test/flame_test.dart' show initializeGame;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_demo_arcade/src/runs.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// A yard as `main.dart` builds it, meteors and all, mounted so its
/// components step.
Future<ArcadeGame> _yard({int level = 0}) async {
  final it = cpuTestDevice(width: 32, height: 24);
  final game = await initializeGame(
    () => ArcadeGame()
      ..levelIndex = level
      ..spawnWorld(it.device, Scene())
      ..rainMeteors(),
  );
  addTearDown(game.onRemove);
  return game;
}

/// Ten seconds of flying: weaving up and across the yard, into the bots and
/// the meteors' shadows, so the ship is hit and rams.
void _fly(ArcadeGame game, {int steps = 600}) {
  final input = game.inputState;
  for (var i = 0; i < steps; i++) {
    switch (i % 120) {
      case 0:
        input.press(GameAction.moveForward);
      case 40:
        input
          ..release(GameAction.moveForward)
          ..press(GameAction.moveLeft);
      case 70:
        input
          ..release(GameAction.moveLeft)
          ..press(GameAction.moveBack);
      case 100:
        input
          ..release(GameAction.moveBack)
          ..press(GameAction.moveRight);
      case 119:
        input.release(GameAction.moveRight);
    }
    game.update(1 / 60);
  }
}

void main() {
  setUpAll(preparePhysics);

  test('a run flown plays back on a fresh yard to the same digests', () async {
    // Mutation: drop `createEngineLoop` from `ArcadeGame`, and the tape
    // holds the loop's own silent input while the ship flew on the game's.
    final flown = await _yard();
    final runs = ArcadeRuns(flown)..begin();
    _fly(flown);
    final demo = runs.demo()!;
    runs.dispose();

    expect(demo.tape.steps, 600);
    expect(demo.checkpoints.steps, isNotEmpty);
    expect(flown.elapsed, greaterThan(0.0));

    final replayed = await _yard();
    final result = replayArcadeRun(demo: demo, game: replayed);

    expect(result.steps, 600);
    expect(result.divergence, isNull);
    expect(replayed.runState().toJson(), flown.runState().toJson());
  });

  test('a run played without its input parts from the recording', () async {
    // The other half of the claim: the checkpoints do see the flying, so a
    // tape that says nothing cannot pass for the run.
    final flown = await _yard();
    final runs = ArcadeRuns(flown)..begin();
    _fly(flown, steps: 120);
    final demo = runs.demo()!;
    runs.dispose();
    // The same yard left alone for as long: its tape, under the flown
    // run's checkpoints.
    final idle = await _yard();
    final idleRuns = ArcadeRuns(idle)..begin();
    for (var i = 0; i < 120; i++) {
      idle.update(1 / 60);
    }
    final idleTape = idleRuns.demo()!.toJson()['tape'];
    idleRuns.dispose();
    final silent = Demo.fromJson(<String, Object?>{
      ...demo.toJson(),
      'tape': idleTape,
    });

    final result = replayArcadeRun(demo: silent, game: await _yard());

    expect(result.divergence, isNotNull);
  });

  test('a run is refused on a yard that does not start where it did', () async {
    final flown = await _yard();
    final runs = ArcadeRuns(flown)..begin();
    _fly(flown, steps: 30);
    final demo = runs.demo()!;
    runs.dispose();

    final elsewhere = await _yard(level: 2);
    expect(
      () => replayArcadeRun(demo: demo, game: elsewhere),
      throwsA(isA<ReplayException>()),
    );
  });
}
