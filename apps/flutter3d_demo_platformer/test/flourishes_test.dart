/// The switch for the looks rc.3 gave the game, and the promise that lets
/// them ship without a simulation version of their own: a run with them on
/// steps to the same bytes as the run without them.
///
///     flutter test test/flourishes_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_platformer/src/flourishes.dart';
import 'package:flutter3d_demo_platformer/src/level_flourishes.dart';
import 'package:flutter3d_demo_platformer/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter_test/flutter_test.dart';

Level _level(String name) => Level.fromJson(
  jsonDecode(File('assets/levels/$name.json').readAsStringSync())
      as Map<String, Object?>,
);

CpuDevice _device() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  group('the setting', () {
    test('is off on a phone and on elsewhere, until the player says', () {
      // Mutation: drop `!isPhone` and a handset draws grass it cannot pay for.
      const none = GameSettings();
      expect(flourishesOn(none, TargetPlatform.android), isFalse);
      expect(flourishesOn(none, TargetPlatform.iOS), isFalse);
      expect(flourishesOn(none, TargetPlatform.macOS), isTrue);
      final on = none.copyWith(
        values: <String, Object>{flourishesKey.id: true},
      );
      expect(flourishesOn(on, TargetPlatform.android), isTrue);
    });

    test('follows the quality preset until the player says', () {
      // Mutation: ignore the quality and Low on a desktop still grows
      // grass, High on a phone never does.
      const none = GameSettings();
      const system = Accommodations();
      GameQuality at(String preset, {required bool phone}) => GameQuality.of(
        none.withValue(GameSettingKeys.qualityPreset, preset),
        system,
        phone: phone,
        table: platformerQualityTable,
      );
      expect(
        flourishesOn(
          none,
          TargetPlatform.macOS,
          quality: at('low', phone: false),
        ),
        isFalse,
      );
      expect(
        flourishesOn(
          none,
          TargetPlatform.android,
          quality: at('high', phone: true),
        ),
        isTrue,
      );
      expect(
        flourishesOn(
          none,
          TargetPlatform.android,
          quality: GameQuality.of(
            none,
            system,
            phone: true,
            table: platformerQualityTable,
          ),
        ),
        isFalse,
      );
      final off = none.withValue(flourishesKey, false);
      expect(
        flourishesOn(
          off,
          TargetPlatform.macOS,
          quality: at('high', phone: false),
        ),
        isFalse,
      );
    });
  });

  group('the rows', () {
    test('each look is a row of its own, the grass given up first', () {
      // Mutation: put the looks back under one row, and a warm device takes
      // the scarf off with the grass, or keeps the grass with the scarf.
      expect(platformerQualityTable.effects, <GameEffect>[
        GameEffect.grass,
        GameEffect.subEmitters,
        GameEffect.ribbonTrails,
        GameEffect.springBones,
      ]);
      final quality = GameQuality(table: platformerQualityTable)
        ..adaptive.recordFrame(12000, thermalPressure: 0.0)
        ..adaptive.recordFrame(12000, thermalPressure: 1.0);
      const none = GameSettings();
      bool on(GameEffect effect) =>
          flourishOn(none, effect, TargetPlatform.macOS, quality: quality);
      expect(on(GameEffect.grass), isFalse);
      expect(on(GameEffect.subEmitters), isTrue);
      expect(on(GameEffect.springBones), isTrue);
      expect(
        flourishesOn(none, TargetPlatform.macOS, quality: quality),
        isTrue,
        reason: 'the looks stay up with one of them given up',
      );
    });

    test('a look given up leaves the scene, and comes back to it', () {
      // Mutation: let `use` only skip the look's updates, and the scarf
      // hangs in the picture, frozen, while auto has given it up.
      final scene = Scene();
      final looks = LevelFlourishes(
        level: _level('ascent'),
        device: _device(),
        scene: scene,
      )..dressRunner(floor: -0.5, top: 0.5, width: 0.6);
      final strips = looks.kept;
      expect(strips, isNotEmpty);
      expect(strips.every((s) => s.parent != null), isTrue);
      looks.use((effect) => effect != GameEffect.springBones);
      expect(strips.every((s) => s.parent == null), isTrue);
      looks.use((_) => true);
      expect(strips.every((s) => s.parent != null), isTrue);
    });
  });

  group('the run', () {
    test('steps to the same bytes with the looks on as with them off', () {
      // The looks read the run and never write it. Mutation: let `frame`
      // nudge the runner and the two runs part.
      String run({required bool looks}) {
        final level = _level('ascent');
        final world = CollisionWorld();
        level.addTo(world);
        final input = InputState();
        final staged = stage(
          level,
          world,
          input: input,
          registry: platformerRegistry(),
        );
        world.update();
        final device = _device();
        final scene = Scene();
        final node = scene.add(SceneNode(name: 'runner'));
        final dressed = looks
            ? (LevelFlourishes(level: level, device: device, scene: scene)
                ..dressRunner(floor: -0.5, top: 0.5, width: 0.6))
            : null;
        for (var i = 0; i < 240; i++) {
          if (i % 40 < 30) {
            input.press(GameAction.moveForward);
          } else {
            input.release(GameAction.moveForward);
          }
          if (i % 50 == 0) input.press(PlatformerActions.dash);
          if (i % 50 == 1) input.release(PlatformerActions.dash);
          staged.step(1.0 / 60.0);
          final p = staged.runner.position;
          node.setPosition(p.x, p.y, p.z);
          dressed
            ?..heard(const <GameEvent>[Dashed()])
            ..frame(
              dt: 1.0 / 60.0,
              runner: node,
              middle: p,
              eye: p + Vector3(0.0, 2.0, -5.0),
              time: i / 60.0,
            );
          input.endStep();
        }
        return jsonEncode(staged.sim.save().toJson());
      }

      expect(run(looks: true), run(looks: false));
    });
  });
}
