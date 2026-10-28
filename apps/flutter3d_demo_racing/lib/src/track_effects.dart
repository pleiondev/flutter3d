/// What a race leaves on the circuit and in the air besides smoke: tyre
/// marks where a car slid, light trails behind a fast one, gravel that skips
/// off the road, and the scrape of a barrier.
///
/// **Read from the race, never written to it.** [TrackEffects.stepped] is
/// handed the cars once a step, after the step, and only reads them: where
/// they are, how they slip, how hard a wall pushed back. A race stepped with
/// these on and the same race with them off save to the same bytes, which
/// `track_effects_test.dart` checks, so no tape notices them.
///
/// **Decided here, drawn by the screen.** This file keeps the trails as data
/// ([RibbonTrail]) and answers the gravel and the scrapes as values; the
/// screen hangs a [RibbonTrailNode] on each trail, bursts the gravel into its
/// particles and plays the scrapes on its mixer. A test asks all of it
/// without a device.
library;

import 'package:flutter3d/flutter3d.dart' show LinearColor;
import 'package:flutter3d_effects/flutter3d_effects.dart' show HearingScale;
import 'package:flutter3d_game_kit/reactions.dart';
import 'package:flutter3d_game_physics/contacts.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart' show ContactPhase;
import 'package:flutter3d_sim/flutter3d_sim.dart' show ContactEvent;
import 'package:vector_math/vector_math.dart';

import 'effects.dart';

/// The trails one car leaves: a mark under each rear wheel and a streak
/// behind each tail light.
final class CarTrails {
  /// Fresh trails, nothing laid.
  CarTrails()
    : marks = <RibbonTrail>[_mark(), _mark()],
      lights = <RibbonTrail>[_light(), _light()];

  /// The rear wheels' marks, left then right: on the road, facing up.
  final List<RibbonTrail> marks;

  /// The tail lights' streaks, left then right: turned to the eye.
  final List<RibbonTrail> lights;

  /// Whether each mark was being laid at the last step.
  final List<bool> marking = <bool>[false, false];

  /// Whether each streak was being laid at the last step.
  final List<bool> streaking = <bool>[false, false];

  /// Every trail of this car.
  Iterable<RibbonTrail> get all => <RibbonTrail>[...marks, ...lights];

  static RibbonTrail _mark() => RibbonTrail(
    capacity: 192,
    lifetimeSeconds: 6.0,
    width: 0.24,
    spacing: 0.6,
    color: TrackEffects.rubber,
    taper: false,
    normal: Vector3(0.0, 1.0, 0.0),
  );

  static RibbonTrail _light() => RibbonTrail(
    capacity: 48,
    lifetimeSeconds: 0.3,
    width: 0.16,
    spacing: 0.5,
    color: TrackEffects.tailLight,
  );
}

/// Tyre marks, light trails, gravel and barrier scrapes, for every car.
final class TrackEffects {
  /// Effects for [cars] cars, at the thresholds the game ships with; a test
  /// passes its own.
  TrackEffects({
    required int cars,
    this.slideAbove = 0.22,
    this.spinAbove = 0.35,
    this.movingAbove = 3.0,
    this.streakAbove = 24.0,
    ContactSounds? scrapes,
  }) : trails = List<CarTrails>.generate(cars, (_) => CarTrails()),
       scrapes = scrapes ?? ContactSounds(table: barrierSounds),
       _touching = List<bool>.filled(cars, false);

  /// Rubber laid on tarmac: near black, more than half opaque at the head.
  static final LinearColor rubber = LinearColor(0.015, 0.015, 0.018, 0.6);

  /// A tail light, linear and above one, so the bloom takes it.
  static final LinearColor tailLight = LinearColor(2.6, 0.12, 0.08, 0.9);

  /// What a trail lays while it is not being drawn: nothing to see, so a
  /// gap between two slides is not bridged by a stripe.
  static final LinearColor _nothing = LinearColor(0.0, 0.0, 0.0, 0.0);

  /// How far sideways, in radians, a car must be before its wheels mark.
  final double slideAbove;

  /// How far the wheels must be out of step with the road before they mark.
  final double spinAbove;

  /// Below this speed, in metres per second, nothing marks or is thrown.
  final double movingAbove;

  /// Above this speed, in metres per second, the tail lights streak.
  final double streakAbove;

  /// Each car's trails, by the index the race addresses it by.
  final List<CarTrails> trails;

  /// The barrier scrapes, from the contacts [stepped] makes of the cars.
  final ContactSounds scrapes;

  /// Whether each car was against a wall at the last step.
  final List<bool> _touching;

  /// A car against a barrier, heard: steel scraping along concrete, as loud
  /// as the speed the wall takes out of it each second times how fast it
  /// slides along. The impact is the game's own bump, so only the scrape is
  /// here.
  static final ContactSoundTable barrierSounds = ContactSoundTable(
    pairs: const <ContactPair>[
      ContactPair(
        carMaterial,
        barrierMaterial,
        ContactVoice(
          scrape: ContactSoundTable.stoneScrape,
          // Metres per second taken out of a car a second, times metres per
          // second along the wall: a car leaning on the barrier at a
          // crawl is quiet, one sliding down it at sixty is at full.
          scrapeScale: HearingScale(
            quiet: 20.0,
            loud: 6000.0,
            reference: 600.0,
            pitch: -0.06,
            slowest: 0.8,
            fastest: 1.5,
          ),
          rate: 1.15,
        ),
      ),
    ],
  );

  /// The catalogue id a car is heard as.
  static const String carMaterial = 'f3d.steel';

  /// The catalogue id a barrier is heard as.
  static const String barrierMaterial = 'f3d.concrete';

  /// The body id the barrier is heard as, beside the cars' own indices.
  static const int barrierBody = 1 << 20;

  /// Every trail of every car.
  Iterable<RibbonTrail> get all => <RibbonTrail>[
    for (final car in trails) ...car.all,
  ];

  /// Reads one step of [race] and its [cars], after the step: lays the
  /// trails, hears the scrapes and answers the gravel to burst.
  ///
  /// [dt] is the step's length, in seconds.
  Reaction stepped(RaceState race, List<VehicleController> cars, double dt) {
    final bursts = <Shown>[];
    final contacts = <ContactEvent>[];
    final count = cars.length < trails.length ? cars.length : trails.length;
    for (var i = 0; i < count; i++) {
      final car = cars[i];
      final carTrails = trails[i];
      final basis = car.visualBasis;
      final right = basis.getColumn(0);
      final up = basis.getColumn(1);
      final forward = basis.getColumn(2);
      final racer = i < race.progress.length ? race.progress[i] : null;
      final offRoad = racer?.offRoad ?? false;
      final moving = car.isGrounded && car.speed > movingAbove;

      final marks =
          moving &&
          !offRoad &&
          (car.slipAngle.abs() > slideAbove || car.slipRatio.abs() > spinAbove);
      for (var side = 0; side < 2; side++) {
        final sign = side == 0 ? -1.0 : 1.0;
        final wheel = car.position.clone()
          ..addScaled(up, -0.47)
          ..addScaled(right, sign * 0.75)
          ..addScaled(forward, -1.3);
        carTrails.marking[side] = _pen(
          carTrails.marks[side],
          wheel,
          down: marks,
          wasDown: carTrails.marking[side],
          ink: rubber,
        );
        final lamp = car.position.clone()
          ..addScaled(right, sign * 0.6)
          ..addScaled(forward, -2.15);
        carTrails.streaking[side] = _pen(
          carTrails.lights[side],
          lamp,
          down: car.speed > streakAbove,
          wasDown: carTrails.streaking[side],
          ink: tailLight,
        );
      }

      if (moving && offRoad) {
        bursts.add(
          Shown(
            Effects.gravel,
            car.position.clone()
              ..addScaled(up, -0.45)
              ..addScaled(forward, -1.2),
            direction: (up.clone()..addScaled(forward, -0.6))..normalize(),
          ),
        );
      }

      final against = car.impactThisStep;
      if (against > 0.0) {
        final point = car.position.clone()..addScaled(up, -0.2);
        contacts.add(
          ContactEvent(
            bodyA: i,
            bodyB: barrierBody,
            materialA: carMaterial,
            materialB: barrierMaterial,
            phase: _touching[i] ? ContactPhase.persist : ContactPhase.begin,
            point: point,
            // Across the car: the wall is beside it, and what the scrape
            // reads is how fast the car slides along it.
            normal: right,
            impulse: against,
            relativeVelocity: car.velocity.clone(),
          ),
        );
      }
      _touching[i] = against > 0.0;
    }
    scrapes.step(contacts, dt);
    return Reaction(bursts: bursts);
  }

  /// Ages every trail by [dt] seconds of the frame.
  void update(double dt) {
    for (final trail in all) {
      trail.update(dt);
    }
  }

  /// Lets go of every trail and every scrape: a circuit left.
  void clear() {
    for (final trail in all) {
      trail.clear();
    }
    _touching.fillRange(0, _touching.length, false);
    scrapes.silence();
  }

  /// Moves [trail]'s head to [at], laying [ink] while [down]; answers
  /// [down], what the next step is told it was.
  ///
  /// A trail is one ribbon, so a gap between two slides is laid in nothing:
  /// lifting the pen lays a clear point where the mark ends, and putting it
  /// down lays another where the next begins, so the ribbon between them
  /// fades from clear to clear and is not seen.
  static bool _pen(
    RibbonTrail trail,
    Vector3 at, {
    required bool down,
    required bool wasDown,
    required LinearColor ink,
  }) {
    if (down) {
      if (!wasDown) trail.moveTo(at, color: _nothing);
      trail.moveTo(at, color: ink);
    } else if (wasDown) {
      trail.moveTo(at, color: _nothing);
    }
    return down;
  }
}
