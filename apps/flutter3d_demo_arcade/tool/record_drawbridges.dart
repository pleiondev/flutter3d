/// Records `test/tapes/drawbridges.f3drun`: ten seconds flown through the
/// yard with its drawbridges, which `test/drawbridges_tape_test.dart` plays
/// back to the same digests.
///
/// A `flutter test`-shaped generator, as the yard needs Flame's harness and
/// the physics core's hook:
///
///     flutter test tool/record_drawbridges.dart
///
/// Run it again only when the drawbridges' simulation changes on purpose,
/// and give that change a simulation of its own: a tape recorded here is the
/// proof that the yard with drawbridges still plays as it did.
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

/// Where the tape goes, from the app's folder.
const String tapePath = 'test/tapes/drawbridges.f3drun';

void main() {
  test('records $tapePath', () async {
    final start = await preparePhysics();
    expect(start.fallbackBecause, isNull, reason: 'recorded on the core');
    final it = cpuTestDevice(width: 32, height: 24);
    final game = await initializeGame(
      () => ArcadeGame(withDrawbridges: true)..spawnWorld(it.device, Scene()),
    );
    final runs = ArcadeRuns(game, buildStamp: 'drawbridges-tape')..begin();
    final input = game.inputState;
    // Up the yard and across it, into both leaves as they rise and fall.
    for (var i = 0; i < 600; i++) {
      switch (i % 150) {
        case 0:
          input.press(GameAction.moveForward);
        case 50:
          input
            ..release(GameAction.moveForward)
            ..press(GameAction.moveLeft);
        case 90:
          input
            ..release(GameAction.moveLeft)
            ..press(GameAction.moveRight);
        case 140:
          input
            ..release(GameAction.moveRight)
            ..press(GameAction.moveBack);
        case 149:
          input.release(GameAction.moveBack);
      }
      game.update(1 / 60);
    }
    final demo = runs.demo()!;
    runs.dispose();
    game.onRemove();
    final file = File(tapePath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(demo.toJson()));
    // ignore: avoid_print
    print('wrote ${file.path} (${file.lengthSync()} bytes)');
  });
}
