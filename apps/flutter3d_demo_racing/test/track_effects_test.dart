/// The marks, the streaks, the gravel and the scrapes a race leaves.
///
///     flutter test test/track_effects_test.dart
///
/// Decided without a device, as the smoke is (`reactions_test.dart`), and
/// read from the race without writing to it: a race stepped with the
/// effects reading it saves to the same bytes as one stepped alone.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_demo_racing/src/effects.dart';
import 'package:flutter3d_demo_racing/src/staging.dart';
import 'package:flutter3d_demo_racing/src/track_effects.dart';
import 'package:flutter3d_game_physics/contacts.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

/// A car that reports exactly what a test wants it to report.
final class _Car with VehicleController {
  _Car({
    this.speed = 40.0,
    this.slipRatio = 0.0,
    this.slipAngle = 0.0,
    this.isGrounded = true,
    this.impactThisStep = 0.0,
    Vector3? at,
  }) : collider = Collider(
         shape: CollisionSphere(0.7),
         position: at ?? Vector3(0.0, 1.0, 0.0),
       );

  @override
  final Collider collider;

  @override
  Vector3 get position => collider.position;

  @override
  final Vector3 velocity = Vector3.zero();

  @override
  double headingYaw = 0.0;

  @override
  Matrix3 get visualBasis => _basis;
  final Matrix3 _basis = Matrix3.identity();

  @override
  double speed;

  @override
  double slipAngle;

  @override
  double slipRatio;

  @override
  bool isGrounded;

  @override
  double impactThisStep;

  @override
  double engineSpeed = 0.0;

  @override
  double trackDistance = 0.0;

  @override
  void step(VehicleStep context) {}

  @override
  void placeAt(VehiclePlacement placement) {}

  @override
  Map<String, Object?> save() => const <String, Object?>{};

  @override
  void restore(Map<String, Object?> from) {}
}

/// A race with [cars] racers, all of them on the road until told otherwise.
RaceState _race(TrackSpline track, int cars) =>
    RaceState(mode: RaceMode.race, track: track, racers: cars, laps: 3);

TrackSpline _ring() => TrackSpline(
  center: CatmullRom(<Vector3>[
    Vector3(40.0, 0.0, 0.0),
    Vector3(0.0, 0.0, 40.0),
    Vector3(-40.0, 0.0, 0.0),
    Vector3(0.0, 0.0, -40.0),
  ]),
  widths: List<double>.filled(4, 16.0),
  banks: List<double>.filled(4, 0.0),
  surfaces: const <SurfaceBand>[],
  checkpoints: const <double>[],
  grid: const StartGrid(s: 0.0, columns: 2),
);

void main() {
  final track = _ring();
  const dt = 1.0 / 60.0;

  group('tyre marks', () {
    test('a car driving clean lays none', () {
      final effects = TrackEffects(cars: 1);
      for (var i = 0; i < 30; i++) {
        effects.stepped(_race(track, 1), <VehicleController>[
          _Car(slipAngle: 0.05, at: Vector3(i * 0.5, 1.0, 0.0)),
        ], dt);
      }
      expect(effects.trails.single.marks.every((t) => t.count == 0), isTrue);
    });

    test('a car going sideways marks the road under both rear wheels', () {
      final effects = TrackEffects(cars: 1);
      for (var i = 0; i < 30; i++) {
        effects.stepped(_race(track, 1), <VehicleController>[
          _Car(slipAngle: 0.6, at: Vector3(0.0, 1.0, i * 0.5)),
        ], dt);
      }
      for (final mark in effects.trails.single.marks) {
        expect(mark.count, greaterThan(10));
        // On the road, under a car whose centre floats half a metre up.
        final p = Vector3.zero();
        mark.pointAt(mark.count - 1, p);
        expect(p.y, closeTo(0.53, 1e-6));
      }
      // Left and right of the car, not on top of each other.
      final left = Vector3.zero();
      final right = Vector3.zero();
      effects.trails.single.marks[0].pointAt(0, left);
      effects.trails.single.marks[1].pointAt(0, right);
      expect((left.x - right.x).abs(), closeTo(1.5, 1e-6));
    });

    test('wheels spinning mark too, and a car in the air does not', () {
      final effects = TrackEffects(cars: 2);
      for (var i = 0; i < 10; i++) {
        effects.stepped(_race(track, 2), <VehicleController>[
          _Car(slipRatio: -0.9, at: Vector3(0.0, 1.0, i * 0.7)),
          _Car(
            slipAngle: 0.6,
            isGrounded: false,
            at: Vector3(5.0, 1.0, i * 0.7),
          ),
        ], dt);
      }
      expect(effects.trails[0].marks.every((t) => t.count > 3), isTrue);
      expect(effects.trails[1].marks.every((t) => t.count == 0), isTrue);
    });

    test('a car off the road marks nothing and throws gravel', () {
      final effects = TrackEffects(cars: 1);
      final race = _race(track, 1)..progress[0].offRoad = true;
      final reaction = effects.stepped(race, <VehicleController>[
        _Car(slipAngle: 0.6),
      ], dt);
      expect(effects.trails.single.marks.every((t) => t.count == 0), isTrue);
      expect(reaction.bursts.single.effect, same(Effects.gravel));
      // The landing is what makes it gravel: against the frame's depth.
      expect(
        Effects.gravel.affectors.whereType<ParticleDepthCollision>(),
        isNotEmpty,
      );
    });

    test('a gap between two slides is laid clear, not bridged', () {
      final effects = TrackEffects(cars: 1);
      final mark = effects.trails.single.marks[0];
      for (var i = 0; i < 40; i++) {
        final sliding = i < 10 || i >= 30;
        effects.stepped(_race(track, 1), <VehicleController>[
          _Car(slipAngle: sliding ? 0.6 : 0.0, at: Vector3(0.0, 1.0, i * 1.0)),
        ], dt);
      }
      // Where the pen was up (the wheels 1.3 m behind the car's centre, so
      // past z = 8.7 and short of z = 28.7), no point is
      // laid: the clear point where the first mark ends and the clear one
      // where the second begins are the only two either side of the gap.
      final laid = <double>[];
      final p = Vector3.zero();
      for (var i = 0; i < mark.count; i++) {
        mark.pointAt(i, p);
        laid.add(p.z);
      }
      expect(laid.where((z) => z > 9.0 && z < 28.5), isEmpty);
      expect(laid.where((z) => z >= 28.5), isNotEmpty);
    });
  });

  group('light trails', () {
    test('streak behind a fast car and not behind a slow one', () {
      final effects = TrackEffects(cars: 2);
      for (var i = 0; i < 20; i++) {
        effects.stepped(_race(track, 2), <VehicleController>[
          _Car(speed: 40.0, at: Vector3(0.0, 1.0, i * 0.7)),
          _Car(speed: 12.0, at: Vector3(5.0, 1.0, i * 0.2)),
        ], dt);
      }
      expect(effects.trails[0].lights.every((t) => t.count > 5), isTrue);
      expect(effects.trails[1].lights.every((t) => t.count == 0), isTrue);
    });

    test('and fade within their lifetime', () {
      final effects = TrackEffects(cars: 1);
      for (var i = 0; i < 20; i++) {
        effects.stepped(_race(track, 1), <VehicleController>[
          _Car(speed: 40.0, at: Vector3(0.0, 1.0, i * 0.7)),
        ], dt);
      }
      effects.update(0.5);
      expect(effects.trails.single.lights.every((t) => t.count == 0), isTrue);
    });
  });

  group('barrier scrapes', () {
    test('a car sliding along a wall holds a scrape, and a clean one none', () {
      final effects = TrackEffects(cars: 2);
      for (var i = 0; i < 3; i++) {
        effects.stepped(_race(track, 2), <VehicleController>[
          _Car(impactThisStep: 0.4)..velocity.setValues(0.0, 0.0, 30.0),
          _Car(speed: 30.0)..velocity.setValues(0.0, 0.0, 30.0),
        ], dt);
      }
      final holding = effects.scrapes.holding;
      expect(holding, hasLength(1));
      expect(holding.single.kind, ContactCueKind.scrape);
      expect(
        holding.single.key,
        ContactSounds.contactKey(0, TrackEffects.barrierBody, 0),
      );
      expect(holding.single.gain, greaterThan(0.0));
    });

    test('and lets go of it when the car leaves the wall', () {
      final effects = TrackEffects(cars: 1);
      effects
        ..stepped(_race(track, 1), <VehicleController>[
          _Car(impactThisStep: 0.4)..velocity.setValues(0.0, 0.0, 30.0),
        ], dt)
        ..stepped(_race(track, 1), <VehicleController>[
          _Car(impactThisStep: 0.4)..velocity.setValues(0.0, 0.0, 30.0),
        ], dt)
        ..stepped(_race(track, 1), <VehicleController>[_Car()], dt);
      expect(effects.scrapes.holding, isEmpty);
    });

    test('every sound the scrapes play is one the bank can load', () {
      expect(TrackEffects.barrierSounds.all, isNotEmpty);
      for (final sound in TrackEffects.barrierSounds.all) {
        expect(sound.rateVariance, 0.0);
      }
    });
  });

  test(
    'a race read by the effects saves to the bytes of one stepped alone',
    () {
      Map<String, Object?> json() =>
          jsonDecode(File('assets/tracks/ring.json').readAsStringSync())
              as Map<String, Object?>;
      Staged staged() {
        final document = TrackDocument.fromJson(json());
        final world = CollisionWorld();
        document.level?.addTo(world);
        return stage(document, world, cars: 2, laps: 1);
      }

      String drive({TrackEffects? effects}) {
        final race = staged();
        for (var step = 0; step < 600; step++) {
          race.sim.inputs[0]
            ..throttle = step % 40 < 30 ? 1.0 : 0.0
            ..steer = step % 80 < 40 ? 0.6 : -0.6
            ..handbrake = step % 120 > 100;
          race.sim.inputs[1]
            ..throttle = 1.0
            ..steer = 0.3;
          race.sim.step(dt);
          effects?.stepped(race.race, race.cars, dt);
          effects?.update(dt);
        }
        return jsonEncode(race.sim.save().toJson());
      }

      final effects = TrackEffects(cars: 2);
      expect(drive(effects: effects), drive());
      // And the drive was one the effects had something to say about.
      expect(effects.all.any((t) => t.count > 0), isTrue);
    },
  );
}
