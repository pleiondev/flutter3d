import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import 'events.dart';
import 'genre_systems.dart';
import 'race_state.dart';
import 'track.dart';
import 'vehicle/vehicle_controller.dart';

/// The moments inside a race's step that a game hangs its own rules off,
/// through [RacingSimulation.addSystem], in the order the step reaches them.
///
/// **Phases of the loop's kind** (`LoopPhase.step`), named for the genre, so
/// a system written for a loop phase is written the same way for one of
/// these: it is handed a `LoopContext` either way.
abstract final class RacingPhases {
  /// The top of a step of a race that is not finished, after the lights.
  static const LoopPhase begin = LoopPhase.step('racing.begin');

  /// Every car has driven, the cars have been pushed apart and handed to the
  /// dynamics: where a rule that changes how a car moves — a slipstream, a
  /// boost pad, a replacement controller writing the cars itself — belongs.
  /// Progress, the overlaps and the recoveries come after it.
  static const LoopPhase afterVehicles = LoopPhase.step('racing.afterVehicles');

  /// The bottom, after progress is read and fallen cars are put back.
  static const LoopPhase end = LoopPhase.step('racing.end');

  /// Every phase, in the order the step reaches them.
  static const List<LoopPhase> all = <LoopPhase>[begin, afterVehicles, end];
}

/// A racing game's step, in the order it has to happen in.
///
/// The sibling of `PlatformerSimulation`, and the third time this order has
/// been written down: mechanisms move, the broadphase catches up, dynamics run,
/// the bodies move, overlaps dispatch, events are published. What is new here
/// is everything between — cars pushing each other apart, a lap that only
/// counts if it was driven the whole way round, and putting a car back on the
/// track when it has left it.
///
/// ## What counts a lap
///
/// Crossing the finish line is not enough, and the checkpoints exist for one
/// reason: without them a car can drive ten metres past the line, turn round,
/// and cross it forwards again for a lap a second. So the line only counts when
/// every checkpoint has been passed since the last one, in order.
///
/// ## What this does not own
///
/// The cars. They are handed in already built, they are stepped here, and they
/// are otherwise none of this class's business — the same relationship the
/// platformer's simulation has with its runner. That is what lets a car be
/// driven with no race around it at all.
final class RacingSimulation {
  /// A simulation stepping [vehicles] through [collision], counting [race].
  ///
  /// Each car's progress starts where the car stands along the track. The
  /// player, car nought, is the one [assisted] by default.
  RacingSimulation({
    required this.collision,
    required this.vehicles,
    required this.race,
    this.mechanisms,
    this.dynamics,
    this.killPlane = -50.0,
    this.offRoadPatienceSeconds = 4.0,
    this.contactRestitution = 0.35,
    this.difficulty = Difficulty.normal,
    this.assisted = const <int>{0},
  }) : inputs = List<VehicleInput>.generate(
         vehicles.length,
         (_) => VehicleInput(),
         growable: false,
       ) {
    for (var i = 0; i < vehicles.length; i++) {
      race.progress[i].s = vehicles[i].trackDistance;
      _previousS.add(vehicles[i].trackDistance);
      _backwards.add(0.0);
      _offRoadFor.add(0.0);
    }
  }

  /// The world the cars sweep through and the walls they meet, stepped here
  /// with [mechanisms] and [dynamics].
  final CollisionWorld collision;

  /// The order the world is stepped in, shared with the other two games — see
  /// [WorldStep], which carries the reasons.
  late final WorldStep _world = WorldStep(
    collision: collision,
    mechanisms: mechanisms,
    dynamics: dynamics,
    raise: _publish,
  );

  /// The cars, in a fixed order. Nought is the player's.
  ///
  /// Fixed because the order is part of the answer: cars are pushed apart in
  /// pairs, and a set that iterated differently on another machine would
  /// separate them differently and take the replay with it.
  final List<VehicleController> vehicles;

  /// The lights, laps and order this simulation fills in each step.
  final RaceState race;

  /// The circuit's own machinery, gates and lamps a track document names,
  /// or null for a circuit with none.
  final MechanismWorld? mechanisms;

  /// The loose bodies in the world, or null when there are none to step.
  final RigidDynamics? dynamics;

  /// The one push every car's goes in, made the first time: a step
  /// allocates none.
  CharacterPush? _push;

  /// What each driver is asking for. Filled in before [step] — by the player's
  /// keys for car nought, and by an AI for the rest.
  final List<VehicleInput> inputs;

  /// What [VehicleController.step] is handed, set for each car each step:
  /// a step allocates none.
  final VehicleStep _vehicleStep = VehicleStep(dt: 0, input: VehicleInput());

  /// The height below which there is no track left.
  /// In metres.
  final double killPlane;

  /// How long a car may be off the racing surface before it is put back.
  ///
  /// Long enough to run wide and recover, short enough that cutting the course
  /// is not a strategy.
  /// In seconds.
  final double offRoadPatienceSeconds;

  /// How much of the speed of a bump between two cars comes back out of it.
  final double contactRestitution;

  /// True on the step the race ended.
  EventRegistry? _bus;

  /// Publishes what each step did onto [bus] from now on, from inside the
  /// step that did it — see `events.dart` — until the returned registration
  /// is cancelled. Unlike the flags beside them, the events name the car
  /// they happened to, so the field's moments are heard in the order they
  /// happened rather than by walking the grid. `RacingPlugin` calls this
  /// for the race it steps; a race stepped by hand publishes onto a
  /// [DirectBus], or nowhere.
  Registration publishTo(EventRegistry bus) {
    _bus = bus;
    return Registration(() {
      if (identical(_bus, bus)) _bus = null;
    });
  }

  void _publish(GameEvent event) => _bus?.publish(event);

  /// Adds [system] to [phase], one of [RacingPhases], under [name],
  /// returning the registration that removes it again.
  ///
  /// **Where a game replaces or extends what the cars do without editing the
  /// genre's step**: a rule is hung at a named moment inside the step rather
  /// than wrapped round it, so the order a tape replays stays the genre's.
  /// Run only while the race is not finished.
  ///
  /// Systems run in the order they were added, moved only by [settings]' `after`
  /// and `before`, which name other systems of the same phase (a name nothing
  /// registered is ignored) — the rule the engine's loop orders its own systems
  /// by. The system is handed the loop's `LoopContext` when a loop steps the
  /// race, with [LoopContext.phase] the genre's phase; stepped by hand, a
  /// context of the race's own, which publishes onto the bus of [publishTo] and
  /// has no `world`. The settings' `reads` and `writes` are the engine loop's to
  /// check; a genre's own step keeps no record of them.
  ///
  /// Throws an [ArgumentError] for a [name] already added or a [phase] that
  /// is not one of [RacingPhases.all].
  Registration addSystem(
    String name,
    LoopPhase phase,
    LoopSystem system, {
    SystemSettings settings = const SystemSettings(),
  }) => _systems.add(
    name,
    phase,
    system,
    after: settings.after,
    before: settings.before,
  );

  /// The names of [phase]'s systems, in the order they run.
  List<String> systemsIn(LoopPhase phase) => _systems.namesIn(phase);

  late final GenreSystems _systems = GenreSystems(
    RacingPhases.all,
    publish: (BusEvent event) => _bus?.publish(event),
  );

  /// Steps run by [step], for a system's `LoopContext.step` when no loop
  /// steps the race.
  int _steps = 0;

  /// The loop's context for the step being run, or null for one run by hand.
  LoopContext? _context;

  void _run(LoopPhase phase, double dt) {
    if (_systems.isEmpty) return;
    _systems.run(phase, dt, step: _steps, outer: _context);
  }

  /// Advances one fixed step.
  ///
  /// The order, and why each piece is where it is:
  ///
  /// 1.  clear last step's flags, so that nothing reads an event twice;
  /// 2.  run the lights — during a countdown a car may rev and may not move;
  /// 3.  mechanisms move, then `reindex`, then dynamics: a mover that has not
  ///     been reindexed is a mover the sweeps below find in last step's place;
  /// 4.  every car steps, in a fixed order;
  /// 5.  cars that have ended up inside each other are pushed apart — after the
  ///     driving, because it is the driving that put them there;
  /// 6.  dynamics are shoved: intent, never leftover velocity;
  /// 7.  progress is read — where each car is round the lap, which checkpoints
  ///     it has passed, whether it is going backwards or has left the road;
  /// 8.  overlaps dispatch, then kinematic deltas are cleared;
  /// 9.  mechanisms publish, or every event they raised stays unread while the
  ///     machinery goes on working — the platformer's second lesson;
  /// 10. cars that have fallen off the world, or spent too long off it, are put
  ///     back, and the broadphase is told, because it is still holding them
  ///     where they went.
  ///
  /// [context] is the loop's, when a loop steps the race, and what
  /// [addSystem]'s systems are handed.
  void step(double dt, {LoopContext? context}) {
    _context = context;
    _steps++;
    race.clearStepFlags();

    if (race.phase == RacePhase.finished) return;

    final racing = _runLights(dt);
    race.elapsedSeconds += dt;
    _run(RacingPhases.begin, dt);

    _world.movers(dt);
    _world.index(dt);

    for (var i = 0; i < vehicles.length; i++) {
      _readDrift(race.progress[i], vehicles[i], dt);
      inputs[i].shelter = _shelterFor(i);
      if (assisted.contains(i)) _assist(inputs[i], vehicles[i]);
      vehicles[i].step(
        _vehicleStep
          ..dt = dt
          ..input = racing ? inputs[i] : _revvingOnly(inputs[i]),
      );
      if (!racing) {
        // Held on the line. The wheels have turned, which is the point of
        // letting the throttle through, but the car has not.
        vehicles[i].velocity.setZero();
      }
    }

    _separateCars();

    if (dynamics != null) {
      for (final vehicle in vehicles) {
        dynamics!.push(
          (_push ??= CharacterPush(
              by: vehicle.collider,
              velocity: vehicle.velocity,
            ))
            ..by = vehicle.collider
            ..velocity = vehicle.velocity,
        );
      }
    }
    _run(RacingPhases.afterVehicles, dt);

    for (var i = 0; i < vehicles.length; i++) {
      _readProgress(i, dt, racing);
    }

    _world.settle();
    _world.publish();

    for (var i = 0; i < vehicles.length; i++) {
      _recover(i, dt);
    }
    _run(RacingPhases.end, dt);
  }

  /// Runs the countdown. Returns whether the cars may actually drive.
  bool _runLights(double dt) {
    if (race.phase != RacePhase.countdown) return true;

    final before = race.countdown.ceil();
    race.countdown -= dt;
    final after = race.countdown.ceil();
    if (after != before) {
      _publish(CountdownTicked(after));
    }

    if (race.countdown > 0.0) return false;

    race.countdown = 0.0;
    race.phase = RacePhase.running;
    _publish(const RaceStarted());
    return true;
  }

  /// The throttle and nothing else, for a car waiting on the lights.
  VehicleInput _revvingOnly(VehicleInput asked) {
    _held
      ..reset()
      ..throttle = asked.throttle;
    return _held;
  }

  /// Pushes apart any two cars that have ended up inside each other.
  ///
  /// Symmetric, and in a fixed pair order. Both halves matter: a car that gave
  /// way to every other car would be shuffled across the track by a crowd, and
  /// a pair order that varied would separate them differently on two machines
  /// running the same replay.
  void _separateCars() {
    for (var i = 0; i < vehicles.length; i++) {
      for (var j = i + 1; j < vehicles.length; j++) {
        final a = vehicles[i];
        final b = vehicles[j];

        _between
          ..setFrom(b.position)
          ..sub(a.position);
        final distance = _between.length;

        final overlap = _radiusOf(a) + _radiusOf(b) - distance;
        if (overlap <= 0.0) continue;

        if (distance < 1e-6) {
          // Exactly on top of one another, which a grid with a bad column gap
          // can manage. Any direction will do; a fixed one keeps it repeatable.
          _between.setValues(1.0, 0.0, 0.0);
        } else {
          _between.scale(1.0 / distance);
        }

        a.collider.position.addScaled(_between, -overlap / 2.0);
        b.collider.position.addScaled(_between, overlap / 2.0);

        // And the part of their speeds that was closing the gap, swapped and
        // damped. Without this they separate and immediately drive back into
        // each other, which reads as two cars vibrating against one another.
        final closing = b.velocity.dot(_between) - a.velocity.dot(_between);
        if (closing >= 0.0) continue;
        final exchange = -closing * (1.0 + contactRestitution) / 2.0;
        a.velocity.addScaled(_between, -exchange);
        b.velocity.addScaled(_between, exchange);
      }
    }
  }

  double _radiusOf(VehicleController vehicle) {
    final shape = vehicle.collider.shape;
    return shape is CollisionSphere ? shape.radius : 1.0;
  }

  /// Where this car has got to, and what that means.
  void _readProgress(int index, double dt, bool racing) {
    final racer = race.progress[index];
    final vehicle = vehicles[index];
    final track = race.track;
    final length = track.length;

    final previous = _previousS[index];
    final current = track.center.wrap(vehicle.trackDistance);
    final moved = _shortestDelta(previous, current, length);
    _previousS[index] = current;
    racer.s = current;

    // How far off the racing line, worked out from where the car already knows
    // it is rather than by searching the curve a second time.
    track.frameAt(current, _frame);
    _offset
      ..setFrom(vehicle.position)
      ..sub(_frame.position);
    racer.lateral = _offset.dot(_frame.right);

    final wasOffRoad = racer.offRoad;
    racer.offRoad = racer.lateral.abs() > track.widthAt(current) / 2.0;
    if (racer.offRoad && !wasOffRoad) {
      _publish(LeftTheRoad(racer));
    }

    if (!racing || racer.isFinished || !race.mode.countsProgress) {
      // The clock still runs where nothing else does, so a session has a
      // length even when no lap is being counted.
      if (!race.mode.countsProgress) racer.totalSeconds += dt;
      return;
    }

    racer.lapSeconds += dt;
    racer.totalSeconds += dt;

    _readWrongWay(racer, index, moved);
    _readCheckpoints(racer, previous, moved, length);
    _readLine(racer, previous, moved, length);
  }

  /// Going backwards, once it has gone on long enough to be deliberate.
  ///
  /// Measured as distance rather than as a moment, because a car sliding
  /// through a corner spends single steps pointing anywhere at all, and a
  /// warning that flashed on every one of those would mean nothing.
  void _readWrongWay(RacerProgress racer, int index, double moved) {
    if (moved < 0.0) {
      _backwards[index] -= moved;
    } else {
      _backwards[index] = math.max(0.0, _backwards[index] - moved);
    }

    final wrong = _backwards[index] > 12.0;
    if (wrong && !racer.wrongWay) {
      _publish(WentWrongWay(racer));
    }
    racer.wrongWay = wrong;
  }

  void _readCheckpoints(
    RacerProgress racer,
    double previous,
    double moved,
    double length,
  ) {
    final checkpoints = race.track.checkpoints;
    if (checkpoints.isEmpty || moved <= 0.0) return;

    // One step can cover several checkpoints on a short track at speed, so this
    // is a loop and not an `if`.
    while (racer.nextCheckpoint < checkpoints.length &&
        _swept(previous, moved, checkpoints[racer.nextCheckpoint], length)) {
      racer.nextCheckpoint += 1;
      _publish(CheckpointPassed(racer));
      _closeSector(racer);
    }
  }

  /// Adds up what a slide is worth, and closes it when the car straightens.
  ///
  /// **Held rather than banked per step**, because what a driver is doing is
  /// one slide and not sixty of them a second: a score that arrived in
  /// fragments could not say "that one was worth four hundred", which is the
  /// only thing anybody wants to hear.
  ///
  /// A slide ends when the car comes straight or stops, and a slide too short
  /// to see is worth nothing — otherwise every corner scores and the number
  /// stops meaning anything.
  void _readDrift(RacerProgress racer, VehicleController car, double dt) {
    final sideways = car.slipAngle.abs();
    final sliding =
        car.isGrounded && sideways >= driftAngle && car.speed >= driftSpeed;

    if (sliding) {
      racer.driftForSeconds += dt;
      // Linear in both, which is the shape every game that scores this uses:
      // a slow slide at a small angle should be worth almost nothing, or a
      // driver scores by wobbling.
      racer.driftScore += sideways * car.speed * dt;
      return;
    }

    if (racer.driftForSeconds >= driftMinimum) {
      racer.totalDrift += racer.driftScore;
      if (racer.driftScore > racer.bestDrift) {
        racer.bestDrift = racer.driftScore;
      }
      _publish(DriftScored(racer, racer.driftScore, racer.driftForSeconds));
    }
    racer.driftForSeconds = 0.0;
    racer.driftScore = 0.0;
  }

  /// How far sideways counts as a slide, in radians. About eight degrees.
  static const double driftAngle = 0.14;

  /// How fast the car has to be going for a slide to count, in metres a second.
  static const double driftSpeed = 8.0;

  /// How long a slide has to be held to be worth anything, in seconds.
  ///
  /// Half a second, so a twitch on the way into a corner scores nothing and
  /// the number goes on meaning something.
  static const double driftMinimum = 0.5;

  /// How hard this game is being.
  ///
  /// One axis is read — [Difficulty.assistance] — and it reaches the cars
  /// through [_assist]. The other three describe things a racing game has no
  /// number for: nothing damages the player, the player's own attacks do not
  /// exist, and the drivers have no reaction time to shorten. Saying so is
  /// better than inventing a mapping and calling it a setting.
  final Difficulty difficulty;

  /// Which cars the assists are applied to. The player by default.
  ///
  /// **A set rather than a flag on the car**, because whether a driver is
  /// being helped is a property of who is driving rather than of what they are
  /// driving, and an AI that inherited the player's traction control would be
  /// an AI that got faster on the easy setting.
  final Set<int> assisted;

  /// Softens what a driver asked for, by as much as the setting says.
  ///
  /// **Traction control, and only that.** It is the one assist this simulation
  /// has the numbers for: [VehicleController.slipRatio] already says how much
  /// faster the wheels are turning than the ground, which is exactly what a
  /// real one measures. A braking line is a drawing and belongs to the game; a
  /// stability assist would be a second steering model.
  ///
  /// Applied to the throttle rather than to the tyres, so a car that is helped
  /// and a car that is not are the same car — which is what makes a lap time
  /// set with assists comparable to one set without, once the setting is
  /// recorded beside it.
  ///
  /// **It refuses to act on a car that is sideways, and that is the whole
  /// design.** Measured on the shipped car: a full-throttle launch peaks at
  /// 0.078 of slip ratio, and a corner taken on the handbrake saturates it at
  /// 1.0 — so a traction control written on slip ratio alone would ignore the
  /// wheelspin it exists for and cut the throttle hard in the middle of every
  /// slide. In a game that scores drifts, that is the assist fighting the
  /// player at the one moment they are doing it on purpose.
  ///
  /// So it engages on spin *while the car is pointing where it is going*,
  /// which is what separates a launch from a drift.
  void _assist(VehicleInput input, VehicleController car) {
    final help = difficulty.assistance;
    if (help <= 0.0 || input.throttle <= 0.0) return;
    if (car.slipAngle.abs() >= driftAngle) return;

    // Above 0.05, because the launch this exists for peaks at 0.078 and
    // everything a car does rolling along sits below it.
    final spinning = ((car.slipRatio - 0.05) / 0.05).clamp(0.0, 1.0);
    if (spinning <= 0.0) return;

    input.throttle *= 1.0 - help * spinning;
  }

  /// How much of the air ahead of car [index] is already out of the way.
  ///
  /// **Read off the track rather than off the world**, because a tow is a
  /// thing that happens along a straight and the track's own distance is what
  /// says whether a car is *behind* another rather than merely near it. A car
  /// alongside is not sheltered by the one it is passing, and a world-space
  /// distance cannot tell the two apart at all.
  ///
  /// Falls off with distance and with how far across the road the two are,
  /// which is what makes a driver line up behind rather than sit beside. Zero
  /// beyond [slipstreamReach], so most of the field costs nothing to ask
  /// about.
  double _shelterFor(int index) {
    if (!race.mode.countsProgress) return 0.0;
    final mine = race.progress[index];
    var best = 0.0;
    for (var other = 0; other < race.progress.length; other++) {
      if (other == index) continue;
      final ahead = race.progress[other];
      final gap =
          ahead.progressAlong(race.track.length) -
          mine.progressAlong(race.track.length);
      if (gap <= 0.0 || gap > slipstreamReach) continue;

      // Directly behind is worth all of it; a car's width off line is worth
      // none. Linear, because a driver reads the effect rather than the curve.
      final across = (ahead.lateral - mine.lateral).abs();
      if (across > slipstreamWidth) continue;

      final shelter =
          (1.0 - gap / slipstreamReach) * (1.0 - across / slipstreamWidth);
      if (shelter > best) best = shelter;
    }
    return best;
  }

  /// How far behind a car the tow reaches, in metres along the track.
  ///
  /// Forty is about four car lengths, which is where a driver stops feeling it
  /// and starts having to commit to the move.
  static const double slipstreamReach = 40.0;

  /// How far across the road the tow reaches, in metres.
  static const double slipstreamWidth = 3.0;

  /// Closes the sector that has just ended, and says how it went.
  ///
  /// **Measured from the lap clock rather than from a stopwatch of its own**,
  /// so the sectors of a lap add up to the lap: a sector timed separately
  /// drifts from the lap by a step's worth of rounding every time, and a set of
  /// splits that does not sum to the time above it is a set nobody trusts.
  void _closeSector(RacerProgress racer) {
    final done = racer.sectorTimes.fold<double>(
      0.0,
      (double a, double b) => a + b,
    );
    final took = racer.lapSeconds - done;
    final index = racer.sectorTimes.length;
    racer.sectorTimes.add(took);

    while (racer.bestSectors.length <= index) {
      racer.bestSectors.add(null);
    }
    final best = racer.bestSectors[index];
    if (best == null || took < best) racer.bestSectors[index] = took;

    _publish(
      SectorCompleted(racer, index, took, best == null ? null : took - best),
    );
  }

  /// Crossing the finish line, which only counts having been all the way round.
  void _readLine(
    RacerProgress racer,
    double previous,
    double moved,
    double length,
  ) {
    if (moved <= 0.0) return;
    if (!_swept(previous, moved, 0.0, length)) return;

    if (racer.nextCheckpoint < race.track.checkpoints.length) {
      // Over the line without having been round: a cut course, or a car that
      // reversed over the line and drove forwards again. Nothing happens, and
      // the checkpoints it does have are kept — it still has to reach the rest.
      return;
    }

    // The run from the last checkpoint to the line, closed before the lap
    // time is taken and the clock reset.
    _closeSector(racer);

    racer.lap += 1;
    racer.nextCheckpoint = 0;
    racer.lastLap = racer.lapSeconds;
    _publish(LapCompleted(racer));

    final best = racer.bestLap;
    if (best == null || racer.lastLap < best) {
      racer.bestLap = racer.lastLap;
      _publish(BestLapSet(racer));
    }
    racer.lapSeconds = 0.0;
    racer.sectorTimes.clear();

    if (race.mode.endsAfterLaps && racer.lap >= race.laps) {
      racer.finishedAt = race.elapsedSeconds;
      _publish(RacerFinished(racer));
      if (race.progress.every((RacerProgress other) => other.isFinished)) {
        race.phase = RacePhase.finished;
        _publish(const RaceFinished());
      }
    }
  }

  /// Puts a car back when it has fallen off the world or spent too long off the
  /// track.
  void _recover(int index, double dt) {
    final racer = race.progress[index];
    final vehicle = vehicles[index];

    if (racer.offRoad) {
      _offRoadFor[index] += dt;
    } else {
      _offRoadFor[index] = 0.0;
    }

    final fell = vehicle.position.y < killPlane;
    final lost = _offRoadFor[index] > offRoadPatienceSeconds;
    if (!fell && !lost) return;

    // Back to the last checkpoint reached, facing the way the track goes. Not
    // to where it left the road: a car put back where it went off is a car put
    // back into the wall it went off into.
    final checkpoints = race.track.checkpoints;
    final at = racer.nextCheckpoint == 0
        ? 0.0
        : checkpoints[racer.nextCheckpoint - 1];

    race.track.frameAt(at, _frame);
    _spawn
      ..setFrom(_frame.position)
      ..y += 1.0;
    vehicle.placeAt(
      VehiclePlacement(
        position: _spawn,
        headingYaw: Portable.atan2(_frame.forward.x, _frame.forward.z),
        trackDistance: at,
      ),
    );

    _previousS[index] = race.track.center.wrap(at);
    _backwards[index] = 0.0;
    _offRoadFor[index] = 0.0;
    racer
      ..s = _previousS[index]
      ..offRoad = false
      ..wrongWay = false;
    _publish(Respawned(racer));

    // No `reindex` here, unlike the platformer's revive. That one runs at the
    // top of a step and returns before the step's own reindex; this runs at the
    // bottom, after the overlaps have dispatched, and the next step reindexes
    // before anything sweeps. A call here would be one nobody could observe.
  }

  /// Whether moving [moved] metres on from [from] passes [mark] going forwards.
  ///
  /// Both ends wrap, so the mark is tried a lap either side as well: a step that
  /// crosses the finish line has a `from` near the length and a mark at nought.
  static bool _swept(double from, double moved, double mark, double length) {
    final to = from + moved;
    for (final candidate in <double>[mark - length, mark, mark + length]) {
      if (candidate > from && candidate <= to) return true;
    }
    return false;
  }

  /// The shorter of the two ways round from [from] to [to], signed.
  static double _shortestDelta(double from, double to, double length) {
    var delta = (to - from) % length;
    if (delta > length / 2) delta -= length;
    return delta;
  }

  /// The race, the cars, and what this class remembers between steps.
  ///
  /// **The racing game could not be saved at all**, alone among the three:
  /// `save`/`restore` did not appear anywhere in the package. The other two
  /// have had them since they were written, and a snapshot is the same object
  /// three times over — a save file, a network packet and the input to a
  /// determinism test — so the gap was three gaps.
  ///
  /// What is here beyond the obvious is this class's own bookkeeping, and it is
  /// the half that is easy to forget because it is invisible: how far round the
  /// lap each car was last step, how long it has been going the wrong way, and
  /// how long it has been off the road. Drop them and a restored race
  /// immediately tells the leader they are going backwards, or gives a car that
  /// was one second from being put back on the track a fresh four.
  /// **A [Snapshot], which this one was not.** It returned a bare map, so it
  /// had no version, could not refuse a document from a newer build, and did
  /// not fit `RunSession.snapshotOf` — the signature every other genre answers.
  /// The one save mechanism the architecture describes had two users out of
  /// three.
  /// Puts every car back on the grid and starts the race again.
  ///
  /// **What a racing game needs and nothing here could do.** A player who has
  /// spun on the last corner wants the session back, not the application: the
  /// only way to restart was to build a new simulation, which means a new
  /// world, a new set of cars and a frame of stutter while the level is
  /// re-staged.
  ///
  /// [order] is which car takes which slot, fastest first — the shape
  /// [StartGrid.orderBy] hands back. Null keeps the order the field is in,
  /// which is what a restart of the same race wants; a game running a
  /// qualifying session passes the result.
  ///
  /// **The bests are kept and the session is not.** Lap records and sector
  /// times survive a restart because they are what a driver is chasing across
  /// the evening; laps, positions, damage and tyres do not, because they are
  /// the race that has just been abandoned.
  void restart({List<int>? order}) {
    final places = order ?? List<int>.generate(vehicles.length, (int i) => i);
    final position = Vector3.zero();
    final forward = Vector3.zero();

    for (var slot = 0; slot < places.length; slot++) {
      final car = places[slot];
      if (car < 0 || car >= vehicles.length) continue;
      race.track.startSlot(slot, position, forward);
      vehicles[car].placeAt(
        VehiclePlacement(
          position: position,
          headingYaw: Portable.atan2(forward.x, forward.z),
          trackDistance: race.track.grid.s,
        ),
      );
      inputs[car].reset();
      // The simulation's own per-car memory, which a restart has to forget as
      // well: where the car was last step, how far backwards it has driven,
      // and how long it has been off the road. Left behind, a car that
      // finished the last race off the tarmac is respawned on the first step
      // of the next one.
      _previousS[car] = race.track.center.wrap(race.track.grid.s);
      _backwards[car] = 0.0;
      _offRoadFor[car] = 0.0;

      final racer = race.progress[car];
      racer
        ..s = race.track.center.wrap(race.track.grid.s)
        ..lap = 0
        ..nextCheckpoint = 0
        ..lapSeconds = 0.0
        ..totalSeconds = 0.0
        ..lastLap = 0.0
        ..finishedAt = null
        ..offRoad = false
        ..wrongWay = false
        ..lateral = 0.0
        ..driftForSeconds = 0.0
        ..driftScore = 0.0;
      racer.sectorTimes.clear();
    }

    race
      ..elapsedSeconds = 0.0
      ..phase = race.mode.startsBehindLights
          ? RacePhase.countdown
          : RacePhase.running
      ..countdown = race.mode.startsBehindLights ? race.countdownSeconds : 0.0;
  }

  /// The race, every car, the per-car bookkeeping for wrong-way and off-road
  /// timing, the mechanisms and the dynamics' own state, as one snapshot
  /// [restore] reads back into the same level.
  Snapshot save() => Snapshot(<String, Object?>{
    'race': race.save(),
    'cars': <Map<String, Object?>>[
      for (final vehicle in vehicles) vehicle.save(),
    ],
    'previousS': List<double>.of(_previousS),
    'backwards': List<double>.of(_backwards),
    'offRoadFor': List<double>.of(_offRoadFor),
    // Declared by this class and saved by neither of the two lines that used
    // to be here. A circuit's own machinery — a gate, a lamp, whatever a track
    // document names — came back at whatever state the level file starts in.
    if (mechanisms != null) 'mechanisms': mechanisms!.save(),
    // What the dynamics carry beyond the bodies: nothing for the reference,
    // the core's own state for the native one, without which a rewind
    // stepped on from this snapshot would not repeat the run.
    'dynamics': ?dynamics?.saveState(),
  });

  /// Puts back what [save] wrote, then brings the collision world's
  /// broadphase and contacts up to date with the restored cars.
  ///
  /// Cars and rows are matched in order, as many as both have; a missing
  /// part leaves that part as it is.
  void restore(Snapshot snapshot) {
    final from = snapshot.data;
    final saved = from.object('race');
    if (saved != null) race.restore(saved);

    final cars = from['cars'];
    if (cars is List) {
      for (var i = 0; i < vehicles.length && i < cars.length; i++) {
        final row = cars[i];
        if (row is Map) vehicles[i].restore(row.cast<String, Object?>());
      }
    }

    _restoreDoubles(from['previousS'], _previousS);
    _restoreDoubles(from['backwards'], _backwards);
    _restoreDoubles(from['offRoadFor'], _offRoadFor);

    mechanisms?.restore(from['mechanisms']);

    // After the bodies' own restore, which it puts the core's state over.
    dynamics?.restoreState(from['dynamics']);

    // **`reindex` alone was a third of the job.** The broadphase disagrees
    // with every car that moved, which that call fixes — but the overlap set
    // and the kinematic deltas still describe the pre-restore world, so the
    // first step after a load dispatched somebody else's contacts. See
    // `WorldStep.afterRestore`, which is the whole tail and is what the other
    // two genres were already calling.
    _world.afterRestore();
  }

  static void _restoreDoubles(Object? from, List<double> into) {
    if (from is! List) return;
    for (var i = 0; i < into.length && i < from.length; i++) {
      final value = from[i];
      if (value is num) into[i] = value.toDouble();
    }
  }

  final List<double> _previousS = <double>[];
  final List<double> _backwards = <double>[];
  final List<double> _offRoadFor = <double>[];
  final VehicleInput _held = VehicleInput();
  final TrackFrame _frame = TrackFrame();
  final Vector3 _offset = Vector3.zero();
  final Vector3 _between = Vector3.zero();
  final Vector3 _spawn = Vector3.zero();
}
