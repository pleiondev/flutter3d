/// The drawbridges: leaves on hinges whose motors raise them into walls
/// across the bots' lanes and lower them again, in a yard that says so in
/// its simulation, and nowhere else.
library;

import 'dart:math' as math;

import 'package:flame_test/flame_test.dart' show initializeGame;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ArcadeGame> _yard({bool drawbridges = true}) async {
  final it = cpuTestDevice(width: 32, height: 24);
  final game = await initializeGame(
    () =>
        ArcadeGame(withDrawbridges: drawbridges)
          ..spawnWorld(it.device, Scene()),
  );
  addTearDown(game.onRemove);
  return game;
}

void _wait(ArcadeGame game, double seconds) {
  for (var i = 0; i < (seconds * 60).round(); i++) {
    game.update(1 / 60);
  }
}

void main() {
  setUpAll(() async {
    final start = await preparePhysics();
    expect(
      start.fallbackBecause,
      isNull,
      reason: 'the drawbridges need the core',
    );
  });

  test(
    'a yard without them is the yard every run so far was flown in',
    () async {
      final game = await _yard(drawbridges: false);
      expect(game.drawbridges, isEmpty);
      expect(game.simulationVersion, ArcadeGame.simulation);
      expect(game.runState().toJson(), isNot(contains('drawbridges')));
    },
  );

  test('a yard with them names a simulation of its own', () {
    expect(
      ArcadeGame(withDrawbridges: true).simulationVersion,
      isNot(ArcadeGame.simulation),
    );
    expect(ArcadeGame.drawbridgeSimulation.genre, ArcadeGame.simulation.genre);
    expect(ArcadeGameDrawbridges.canRaise, isTrue);
  });

  test(
    'the motors raise each leaf on its timetable and lower it again',
    () async {
      final game = await _yard();
      expect(game.drawbridges, hasLength(2));
      final first = game.drawbridges.first;
      expect(first.angle, closeTo(0.0, 0.02));

      // Mutation: drop the motor's speed in `_driveDrawbridges`, and the leaf
      // lies where it was built.
      _wait(game, ArcadeGameDrawbridges.cycle / 2.0 + 2.0);
      expect(first.angle, closeTo(math.pi / 2.0, 0.08));
      expect(first.isRaised, isTrue);
      // Its hinge holds it to the ground: the leaf turned, it did not fly off.
      expect(
        first.leaf.position.y,
        closeTo(ArcadeGameDrawbridges.leafReach / 2.0, 0.15),
      );
      // And it is drawn standing: the leaf's far end, in the node's own
      // space, is a leaf's reach above the hinge.
      final tip = first.node.sceneMatrix.transformed3(
        first.reach * (ArcadeGameDrawbridges.leafReach / 2.0),
      );
      expect(
        tip.y - first.hinge.y,
        closeTo(ArcadeGameDrawbridges.leafReach, 0.15),
      );

      _wait(game, ArcadeGameDrawbridges.cycle / 2.0);
      expect(first.angle, closeTo(0.0, 0.08));
      expect(first.isRaised, isFalse);
    },
  );

  test('a raised leaf stops the ship flying into it', () async {
    final game = await _yard();
    final bridge = game.drawbridges.first;
    // Up, and held there for the rest of this test.
    _wait(game, ArcadeGameDrawbridges.cycle / 2.0 + 2.0);
    expect(bridge.isRaised, isTrue);
    // The ship across the bridge's lane, beside the leaf, flying at it.
    final ship = game.ship.body;
    ship.collider.position.setValues(
      bridge.hinge.x + 3.0,
      ArcadeGame.shipStart.y,
      bridge.hinge.z,
    );
    game.inputState.press(GameAction.moveLeft);
    _wait(game, 1.0);
    expect(ship.position.x, greaterThan(bridge.hinge.x));
    expect(bridge.isRaised, isTrue);
  });
}
