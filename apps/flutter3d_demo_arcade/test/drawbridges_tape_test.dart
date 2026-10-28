/// The recorded run through the yard with drawbridges
/// (`tool/record_drawbridges.dart`), played back on a fresh yard to the
/// digests it was recorded with, and refused by a yard without them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flame_test/flame_test.dart' show initializeGame;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_demo_arcade/src/runs.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

Demo _tape() => Demo.fromJson(
  jsonDecode(File('test/tapes/drawbridges.f3drun').readAsStringSync())
      as Map<String, Object?>,
);

Future<ArcadeGame> _yard({required bool drawbridges}) async {
  final it = cpuTestDevice(width: 32, height: 24);
  final game = await initializeGame(
    () =>
        ArcadeGame(withDrawbridges: drawbridges)
          ..spawnWorld(it.device, Scene()),
  );
  addTearDown(game.onRemove);
  return game;
}

void main() {
  setUpAll(() async {
    final start = await preparePhysics();
    expect(start.fallbackBecause, isNull, reason: 'the tape is the core\'s');
  });

  test('the tape plays back on a fresh yard to every digest', () async {
    // Mutation: change anything the leaves compute — the motor's torque, the
    // timetable, a leaf's mass — and a checkpoint names the step it parts.
    final demo = _tape();
    expect(demo.physics, usePhysics().name);
    expect(demo.tape.steps, 600);

    final result = replayArcadeRun(
      demo: demo,
      game: await _yard(drawbridges: true),
    );

    expect(result.steps, 600);
    expect(result.divergence, isNull);
  });

  test('a yard without drawbridges refuses it, by its simulation', () async {
    // Mutation: record under `ArcadeGame.simulation` whatever the yard, and
    // the tape is taken by a yard it cannot play in.
    final plain = await _yard(drawbridges: false);
    expect(
      () => replayArcadeRun(demo: _tape(), game: plain),
      throwsA(
        isA<ReplayException>().having(
          (e) => e.toString(),
          'message',
          contains('simulation'),
        ),
      ),
    );
    // And a yard with them refuses a run of the yard without.
    final runs = ArcadeRuns(plain)..begin();
    plain.update(1 / 60);
    final demo = runs.demo()!;
    runs.dispose();
    final bridged = await _yard(drawbridges: true);
    expect(
      () => replayArcadeRun(demo: demo, game: bridged),
      throwsA(isA<ReplayException>()),
    );
  });
}
