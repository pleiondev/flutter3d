/// A race on Rapier: its own setting, its own simulation number and its own
/// tape, and the core's tape left exactly as it was.
///
///     flutter test test/rapier_tape_test.dart
///
/// Rapier is built by its package's hook, which `flutter test` runs; where
/// neither a prebuilt library nor cargo is there, the replay is skipped and
/// the numbers are still checked.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_demo_racing/src/race_options.dart';
import 'package:flutter3d_demo_racing/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show usePhysics;
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

const double _dt = 1.0 / 60.0;

const GameAction _throttle = GameAction('throttle');
const GameAction _brake = GameAction('brake');
const GameAction _left = GameAction('steerLeft');
const GameAction _right = GameAction('steerRight');
const GameAction _handbrake = GameAction('handbrake');

Demo _read(String path) => Demo.fromJson(
  jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
);

/// The same four lines as `main.dart`'s private `_readDriver`.
void _readDriver(RacingSimulation sim, InputState input) {
  sim.inputs[0]
    ..throttle = input.magnitude(_throttle)
    ..brake = input.magnitude(_brake)
    ..handbrake = input.held(_handbrake)
    ..steer = input.magnitude(_right) - input.magnitude(_left);
}

void main() {
  const rapierTape = 'test/tapes/racing_rapier.f3drun';
  const coreTape = '../../site/assets/samples/racing.f3drun';

  group('the simulation a race names', () {
    test('a race on Rapier has a number of its own, the core keeps its', () {
      // Mutation: one number for both, which plays a Rapier tape on the core.
      expect(
        simulationVersionOn(const RapierPhysics()),
        isNot(racingSimulationVersion),
      );
      expect(
        racingSimulationVersion.refusalOn(racingOnRapierSimulationVersion),
        isNotNull,
      );
      expect(simulationVersionOn(usePhysics()), racingSimulationVersion);
      expect(simulationVersionOn(const DartPhysics()), racingSimulationVersion);
    });

    test(
      'the Rapier tape names Rapier, and a build on the core refuses it',
      () {
        final demo = _read(rapierTape);
        expect(demo.physics, 'rapier');
        expect(demo.simulation, racingOnRapierSimulationVersion);
        expect(demo.refusalOn(racingOnRapierSimulationVersion), isNull);
        expect(demo.refusalOn(racingSimulationVersion), isNotNull);
      },
    );

    test('the core tape still plays on the core\'s simulation', () {
      final demo = _read(coreTape);
      expect(demo.physics, isNot('rapier'));
      expect(demo.refusalOn(simulationVersionOn(usePhysics())), isNull);
      expect(demo.refusalOn(racingOnRapierSimulationVersion), isNotNull);
    });
  });

  group('the settings', () {
    test('the physics is the core unless Rapier is written', () {
      expect(physicsOf(const GameSettings()), RacePhysics.core);
      expect(
        physicsOf(
          const GameSettings().withValue(RaceSettingKeys.physics, 'rapier'),
        ),
        RacePhysics.rapier,
      );
      expect(
        physicsOf(
          const GameSettings().withValue(RaceSettingKeys.physics, 'havok'),
        ),
        RacePhysics.core,
      );
    });

    test('the effects start off on a phone and on elsewhere', () {
      expect(effectsOn(const GameSettings(), handheld: true), isFalse);
      expect(effectsOn(const GameSettings(), handheld: false), isTrue);
      final chosen = const GameSettings().withValue(
        RaceSettingKeys.effects,
        true,
      );
      expect(effectsOn(chosen, handheld: true), isTrue);
    });

    test('each track effect is a row of its own, the board given up first', () {
      // Mutation: put the effects back under one row, and a warm device
      // takes the trails off with the board, or keeps the board with them.
      expect(racingQualityTable.effects, <GameEffect>[
        GameEffect.videoSurfaces,
        GameEffect.depthCollision,
        GameEffect.ribbonTrails,
      ]);
      final quality = GameQuality(table: racingQualityTable)
        ..adaptive.recordFrame(12000, thermalPressure: 0.0)
        ..adaptive.recordFrame(12000, thermalPressure: 1.0);
      bool on(GameEffect effect) => trackEffectOn(
        const GameSettings(),
        effect,
        handheld: false,
        quality: quality,
      );
      expect(on(GameEffect.videoSurfaces), isFalse);
      expect(on(GameEffect.depthCollision), isTrue);
      expect(on(GameEffect.ribbonTrails), isTrue);
      expect(
        effectsOn(const GameSettings(), handheld: false, quality: quality),
        isTrue,
      );
    });

    test('the effects follow the quality preset until the player says', () {
      // Mutation: ignore the quality and Low on a desktop still throws
      // gravel, High on a phone never does.
      const none = GameSettings();
      const system = Accommodations();
      GameQuality at(String preset, {required bool phone}) => GameQuality.of(
        none.withValue(GameSettingKeys.qualityPreset, preset),
        system,
        phone: phone,
        table: racingQualityTable,
      );
      expect(
        effectsOn(none, handheld: false, quality: at('low', phone: false)),
        isFalse,
      );
      expect(
        effectsOn(none, handheld: true, quality: at('high', phone: true)),
        isTrue,
      );
      expect(
        effectsOn(
          none,
          handheld: true,
          quality: GameQuality.of(
            none,
            system,
            phone: true,
            table: racingQualityTable,
          ),
        ),
        isFalse,
      );
      expect(
        effectsOn(
          none.withValue(RaceSettingKeys.effects, true),
          handheld: false,
          quality: at('low', phone: false),
        ),
        isTrue,
      );
    });

    test('the core asked for is the fallback, with nothing to say', () async {
      final got = await backendFor(RacePhysics.core, fallback: usePhysics());
      expect(got.backend, same(usePhysics()));
      expect(got.reason, isNull);
    });

    test(
      'Rapier asked for is Rapier where it is built, else a reason',
      () async {
        final got = await backendFor(
          RacePhysics.rapier,
          fallback: usePhysics(),
        );
        if (RapierPhysics.isAvailable) {
          expect(got.backend, isA<RapierPhysics>());
          expect(got.reason, isNull);
        } else {
          expect(got.backend, same(usePhysics()));
          expect(got.reason, contains('Rapier'));
        }
      },
    );
  });

  test('the Rapier tape replays on Rapier to the same checkpoints', () {
    final demo = _read(rapierTape);
    final json =
        jsonDecode(File('assets/tracks/ring.json').readAsStringSync())
            as Map<String, Object?>;
    expect(demo.levelHash, contentDigestHex(json));
    final document = TrackDocument.fromJson(json);
    final world = CollisionWorld(backend: const RapierPhysics());
    document.level?.addTo(world);
    final staged = stage(document, world, cars: 1, laps: 1);
    staged.sim.restore(demo.start);
    final input = InputState();
    final playback = InputTapePlayback.tape(demo.tape);
    final trace = DigestTrace();
    var steps = 0;
    while (!playback.isFinished) {
      playback.applyTo(input);
      _readDriver(staged.sim, input);
      staged.sim.step(_dt);
      steps++;
      trace.observe(steps, staged.sim.save().toJson());
      input.endStep();
    }
    expect(steps, demo.steps);
    expect(trace.divergenceFromHex(demo.checkpoints.hexDigests), isNull);
  }, skip: RapierPhysics.isAvailable ? false : 'Rapier is not built here');
}
