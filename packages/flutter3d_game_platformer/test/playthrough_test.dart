/// The whole of SPEC stage 5's acceptance, as a test: a game that is not a
/// shooter, played to its exit, with nothing rendered and nothing mocked.
///
/// The level is built in code rather than loaded from an asset because what is
/// under test is the machinery, not a document — and a level a test can adjust
/// by one number is a level that can be made to prove one thing at a time.
library;

import 'dart:convert';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition, WorldPositionVector;
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

import 'heard.dart';

const double _dt = 1.0 / 60.0;

/// A save as text, which is the only form two runs can be compared in.
String _canonical(Snapshot snapshot) => jsonEncode(snapshot.toJson());

/// A run along +Z: ground, a gap to clear, a ledge only two jumps reach, and
/// the exit on top of it.
Level _level() => Level(
  name: 'first steps',
  materials: <String, LevelMaterial>{'rock': LevelMaterial()},
  brushes: <Brush>[
    // The starting ground, z from -1 to 6.
    Brush(
      center: WorldPosition(0.0, -0.5, 2.5),
      size: Vector3(6.0, 1.0, 7.0),
      material: 'rock',
    ),
    // The far side, z from 9 to 17.
    Brush(
      center: WorldPosition(0.0, -0.5, 13.0),
      size: Vector3(6.0, 1.0, 8.0),
      material: 'rock',
    ),
    // The ledge, z from 17 to 21, its top at y = 2.4 — above one jump's
    // 1.88 m and under two. See the assertions in 'jumping'.
    Brush(
      center: WorldPosition(0.0, 1.2, 19.0),
      size: Vector3(6.0, 2.4, 4.0),
      material: 'rock',
    ),
  ],
  lights: <LevelLight>[
    LevelLight(
      position: WorldPosition(0.0, 6.0, 8.0),
      intensity: 20.0,
      range: 40.0,
    ),
  ],
  entities: <EntityDef>[
    EntityDef(
      type: EntityTypes.playerSpawn,
      position: WorldPosition(0.0, 0.0, 0.0),
    ),
    EntityDef(
      type: PlatformerEntities.collectible,
      name: 'first coin',
      position: WorldPosition(0.0, 1.0, 4.0),
      properties: <String, Object?>{'what': 'coin'},
    ),
    EntityDef(
      type: PlatformerEntities.checkpoint,
      name: 'before the gap',
      position: WorldPosition(0.0, 1.0, 5.0),
      properties: <String, Object?>{
        'order': 1,
        'respawn': <double>[0.0, 1.0, 4.5],
      },
    ),
    // In the gap, wide and deep: falling in is the failure this level is
    // about, so it kills rather than nibbling.
    EntityDef(
      type: PlatformerEntities.hazard,
      name: 'the pit',
      position: WorldPosition(0.0, -2.0, 7.5),
      properties: <String, Object?>{
        'size': <double>[6.0, 4.0, 3.0],
        'instant': true,
      },
    ),
    EntityDef(
      type: EntityTypes.exit,
      name: 'the way on',
      position: WorldPosition(0.0, 3.4, 19.0),
      properties: <String, Object?>{'next': 'second steps'},
    ),
  ],
);

/// Everything the application would assemble, minus anything that draws.
final class _Run {
  _Run() {
    LevelValidator(
      registry: platformerRegistry(),
      rules: platformerRules(),
    ).assertValid(level);

    level.addTo(world);
    mechanisms = MechanismWorld(world);
    level.spawnInto(
      SpawnContext(world: world, actors: actors, mechanisms: mechanisms),
      registry: platformerRegistry(),
    );

    final start = (level.playerStart?.position ?? WorldPosition.origin)
        .toVector3Relative(WorldPosition.origin);
    runner = Runner(
      body: CharacterController(
        world: world,
        // The authored point is where the feet go; the body is a box centred
        // on its middle. The dungeon's application does the same sum.
        position: start + Vector3(0.0, 0.9, 0.0),
        settings: const MovementSettings(),
      ),
    );
    sim = PlatformerSimulation(
      runner: runner,
      collision: world,
      input: input,
      startAt: start,
      mechanisms: mechanisms,
      random: GameRandom(1),
    );
    sim.publishTo(heard.bus);
  }

  final Level level = _level();
  final CollisionWorld world = CollisionWorld(properties: platformerWorld);
  final InputState input = InputState();
  late final ActorSystem actors = ActorSystem(
    world: world,
    random: GameRandom(1),
  );
  late final MechanismWorld mechanisms;
  late final Runner runner;
  late final PlatformerSimulation sim;

  /// What [sim] publishes, step by step.
  final Heard heard = Heard();

  late final double _floorY = runner.position.y;
  bool _forwardHeld = false;
  bool _jumpHeld = false;

  /// One step, with whatever is being held this step.
  ///
  /// **Presses and releases only on the edges, the way a keyboard does.** The
  /// first version of this called `release` on every step the button was not
  /// wanted, which fires the release edge sixty times a second — and the
  /// release edge is what cuts a jump short. Every jump in this file was
  /// therefore a tapped jump, the double-jump test landed before it could take
  /// its second, and the level could not be finished. A harness that does not
  /// behave like a device is a harness that tests itself.
  void step({bool forward = false, bool jump = false, bool dash = false}) {
    input.beginStep();
    _hold(GameAction.moveForward, forward, _forwardHeld);
    _forwardHeld = forward;
    _hold(GameAction.jump, jump, _jumpHeld);
    _jumpHeld = jump;
    if (dash) input.press(PlatformerActions.dash);
    sim.step(_dt);
    // Taken every step, the way a game hears a step, and kept so that a
    // predicate can ask what happened without consuming it.
    lastStep = heard.take();
    input.endStep();
    if (dash) input.release(PlatformerActions.dash);
    final above = runner.position.y - _floorY;
    if (above > _rise) _rise = above;
  }

  /// What the last [step] reported. Empty on a step that said nothing.
  List<GameEvent> lastStep = const <GameEvent>[];

  /// The collectibles the last step reported.
  Iterable<Collectible> get taken =>
      lastStep.whereType<CollectibleTaken>().map((e) => e.collectible);

  void _hold(GameAction action, bool wanted, bool was) {
    if (wanted == was) return;
    if (wanted) {
      input.press(action);
    } else {
      input.release(action);
    }
  }

  /// Runs forward, jumping whenever [jumpAt] says to, for at most [steps].
  ///
  /// A predicate rather than a list of step numbers: a script keyed to frame
  /// counts passes until somebody changes a tuning value by five per cent, and
  /// then fails in a way that says nothing about what broke.
  void run(
    int steps, {
    bool Function(_Run run)? jumpAt,
    bool Function(_Run run)? until,
  }) {
    for (var i = 0; i < steps; i++) {
      if (until != null && until(this)) return;
      step(forward: true, jump: jumpAt != null && jumpAt(this));
    }
  }

  double get z => runner.position.z;
  double get y => runner.position.y;

  /// The highest the body has been above where it started, in metres.
  ///
  /// Tracked as it goes rather than sampled, because the apex falls between two
  /// steps and a loop that reads `y` afterwards misses it by however much the
  /// step happened to be worth.
  double get rise => _rise;
  double _rise = 0.0;
}

void main() {
  group('the level', () {
    test('a platformer level validates against a platformer registry', () {
      // The format is the shooter's format, and it holds a level with no
      // monsters, no weapons and no pickups in it because none of those were
      // ever the format's. This is the cheapest half of stage 5's acceptance,
      // and it fails loudly if a genre's words leak back into `EntityTypes`.
      final issues = LevelValidator(
        registry: platformerRegistry(),
        rules: platformerRules(),
      ).validate(_level());

      expect(issues.where((LevelIssue i) => i.isError), isEmpty);
    });

    test('the whole game builds with no renderer', () {
      expect(_Run().sim.state, RunState.running);
    });
  });

  group('jumping', () {
    test('one jump does not reach the ledge and two do', () {
      // The level is built around these two numbers. Mutation: set
      // `airJumpSpeed` to zero and the second fails; raise `jumpSpeed` to 11
      // and the first does, taking the reason for the ledge with it.
      const double ledge = 2.4;

      final single = _Run();
      final ground = single.y;
      for (var i = 0; i < 100; i++) {
        single.step(jump: true);
      }
      expect(
        single.rise,
        lessThan(ledge),
        reason: 'one jump must not clear a ${ledge}m ledge',
      );
      expect(single.y, closeTo(ground, 0.05), reason: 'and it comes back down');

      final twice = _Run();
      for (var i = 0; i < 24; i++) {
        twice.step(jump: true);
      }
      // Released at the top, then pressed again — which is what a player does
      // and, more to the point, the only way to get a second press edge.
      twice.step();
      for (var i = 0; i < 100; i++) {
        twice.step(jump: true);
      }
      expect(twice.rise, greaterThan(ledge), reason: 'two must clear it');
    });

    test('a jump released early is shorter than one held', () {
      // Variable jump height, which is the control that makes a platformer a
      // platformer. Mutation: set `jumpCut` to 1.0 — the two runs then agree to
      // within a millimetre and this fails.
      double apexOf({required bool holdIt}) {
        final run = _Run()..step(jump: true);
        for (var i = 0; i < 80; i++) {
          run.step(jump: holdIt);
        }
        return run.rise;
      }

      final held = apexOf(holdIt: true);
      final tapped = apexOf(holdIt: false);

      expect(tapped, lessThan(held - 0.4));
    });

    test('the air jump is spent once and comes back on landing', () {
      final run = _Run();
      // Off the edge of the world's ground rather than off a jump, so the
      // first jump is the air one and the budget is unambiguous.
      run.step(jump: true);
      expect(run.runner.airJumpsLeft, 1, reason: 'the ground jump is free');

      for (var i = 0; i < 20; i++) {
        run.step();
      }
      run.step(jump: true);
      expect(run.runner.airJumpsLeft, 0);

      run.step(jump: true);
      expect(run.runner.airJumpsLeft, 0, reason: 'a third jump is not a jump');

      for (var i = 0; i < 120; i++) {
        run.step();
      }
      expect(run.runner.isGrounded, isTrue, reason: 'it should be back down');
      expect(run.runner.airJumpsLeft, 1, reason: 'landing refills it');
    });
  });

  group('the run', () {
    test('the coin is collected by walking over it', () {
      final run = _Run()
        ..run(180, until: (_Run r) => r.runner.purse['coin'] > 0);
      expect(run.runner.purse['coin'], 1);
    });

    test('and the step says so, for whoever has to make a noise about it', () {
      // The purse is not the whole answer. A game hears a pickup through
      // `takenThisStep`, which is filled from the mechanism world's published
      // events — and this step forgot to publish them, so for as long as the
      // platformer has existed the coin has been counted in silence. The purse
      // filling up is exactly why nobody noticed.
      //
      // Mutation: drop `mechanisms?.publish()` from `PlatformerSimulation.step`.
      final run = _Run()..run(180, until: (_Run r) => r.taken.isNotEmpty);

      expect(run.taken, hasLength(1));
      expect(run.taken.single.name, 'first coin');
      expect(run.taken.single.what, 'coin');

      // And gone again on the next step, so a sound plays once.
      run.step();
      expect(run.taken, isEmpty);
    });

    test('and a coin a level names, with no worth written, scores', () {
      // Mutation: drop the worth from `CollectibleKind.spawn`. The kind built
      // every collectible at the class's default of nought, so a level's
      // coins went into the purse and never into the score.
      final run = _Run()
        ..run(
          180,
          until: (_Run r) => r.lastStep.any((e) => e is CollectibleTaken),
        );

      final taken = run.lastStep.whereType<CollectibleTaken>().single;
      expect(taken.collectible.worth, 1.0, reason: 'one point a coin');
      expect(taken.scored, 1.0, reason: 'the first in a chain is not raised');
      expect(run.sim.scoring.total, 1.0);
    });

    test('a revived runner stands on the floor rather than inside it', () {
      // **The bug a player found in four seconds.** A level says where a
      // checkpoint is the way a person points at the floor; a body is a box
      // about its centre. Teleporting the centre to the authored point buries
      // the runner half a body deep, and what follows is a death loop with no
      // way out of it — it slides, falls, dies and comes back to the same spot.
      //
      // Mutation: drop the `halfExtents.y` in `Runner.reviveAt`.
      final run = _Run();
      final standing = run.y;

      run.runner.reviveAt(Vector3(0.0, 0.0, 2.0));
      expect(run.runner.position.y, closeTo(standing, 0.01));

      // And it stays there: a buried body is not grounded and does not rest.
      for (var i = 0; i < 30; i++) {
        run.step();
      }
      expect(run.runner.isGrounded, isTrue);
      expect(run.runner.position.y, closeTo(standing, 0.05));
    });

    test('dying once does not become dying forever', () {
      // The death loop as the player met it: fall in, come back, fall in again
      // without having moved. One fall must stay one fall.
      final run = _Run()..run(240, until: (_Run r) => r.sim.deaths > 0);
      expect(run.sim.deaths, 1);

      for (var i = 0; i < 120; i++) {
        run.step();
      }
      expect(
        run.sim.deaths,
        1,
        reason: 'standing still after a revive is safe',
      );
      expect(run.runner.isGrounded, isTrue);
    });

    test('falling in the pit puts the runner back at the checkpoint', () {
      final run = _Run()
        // Forward until past the checkpoint and into the gap. No jumping, so
        // the gap is a hole rather than an obstacle.
        ..run(240, until: (_Run r) => r.sim.deaths > 0);

      expect(run.sim.deaths, greaterThan(0));
      // One more step to carry out the revival the fall scheduled.
      run.step();
      expect(run.sim.state, RunState.running);
      expect(
        run.runner.position.z,
        closeTo(4.5, 0.6),
        reason: 'the checkpoint said 4.5, not the level start',
      );
      expect(run.runner.health.isAlive, isTrue);
    });

    test('the level can be finished', () {
      final run = _Run()
        ..run(
          900,
          // Three windows, and the gaps between them are as load-bearing as the
          // windows: releasing is what ends the first jump and what makes the
          // second press an edge at all.
          //
          //   5.2 - 8.5   clear the pit, one jump, held the whole way up
          //  13.4 - 15.6  the first half of the double jump, likewise held
          //  15.75- 18.0  the second, which is over 2.8 m by the ledge's face
          //
          // Each window is long enough to cover the whole ascent on purpose.
          // The first draft cut them short and the runner fell in the pit: the
          // release edge is what ends a jump, so letting go at the top of a
          // window means letting go halfway up.
          jumpAt: (_Run r) =>
              (r.z > 5.2 && r.z < 8.5) ||
              (r.z > 13.4 && r.z < 15.6) ||
              (r.z > 15.75 && r.z < 18.0),
          until: (_Run r) => r.sim.state == RunState.finished,
        );

      expect(run.sim.state, RunState.finished);
      expect(run.sim.nextLevel, 'second steps');
      expect(run.runner.purse['coin'], 1, reason: 'the coin is on the way');
    });
  });

  group('two runs of one tape', _determinismTests);

  group('scoring a run', () {
    // **The purse counted and nothing scored.** A level had one way to reward
    // a player and no way to reward a player who was good, which is the whole
    // of what a platformer's scoring is for.

    test('a coin is worth what it says, times the chain in hand', () {
      final scoring = Scoring(growth: 0.5);

      expect(scoring.score(100.0), 100.0);
      expect(scoring.score(100.0), 150.0);
    });

    test('and the event carries what it was actually worth', () {
      // Recomputing it later reads the multiplier after it has moved on, and
      // the number a game floats over the coin is this one.
      final taken = CollectibleTaken(
        Collectible(
          collider: Collider(
            shape: CollisionBox(Vector3.all(0.5)),
            position: Vector3.zero(),
          ),
          what: 'coin',
          worth: 100.0,
        ),
        250.0,
      );

      expect(taken.collectible.worth, 100.0);
      expect(taken.scored, 250.0);
    });

    test('and a death breaks the chain rather than letting it ride', () {
      // A run that survived dying would be a run nobody had to protect.
      final scoring = Scoring(windowSeconds: 30.0)
        ..score(10.0)
        ..score(10.0);

      final lost = scoring.breakChain();

      expect(lost, greaterThan(0.0));
      expect(scoring.isRunning, isFalse);
      expect(scoring.total, greaterThan(0.0), reason: 'the points were taken');
    });
  });
}

/// Two runs of one tape, and the halves that stop that from proving nothing.
///
/// **The gap this fills was easy to mistake for covered.** `snapshot_test.dart`
/// reads as the determinism file and is not one: every test in it saves and
/// restores, which proves a *field survives the trip* and says nothing about
/// whether two plays of the same tape are the same play. The distinction is the
/// one the testing page draws — a determinism test where every run agrees might
/// be testing determinism, or might be testing that nothing happens — and both
/// sibling genres already answer it. The racer compares two twenty-second races
/// for exact equality and then proves a different driver drives differently;
/// the shooter compares canonical saves and then spends one extra press to show
/// the comparison can see a difference at all.
///
/// **There is no seed axis here, and that is a fact about the genre rather than
/// a thinner test.** A shooter rolls for its monsters, so a different seed is a
/// different world; nothing in a platformer rolls at all — `enemy.dart` never
/// touches `Brain.random`, and the `GameRandom` the simulation carries is there
/// because a simulation carries one. Asserting that two seeds differ here would
/// assert something false; asserting they agree would be a test that cannot
/// fail. So the third assertion is the one this genre can make: a run picked up
/// from a restore is the run it was picked up from.
void _determinismTests() {
  // The tape that finishes the level, reused on purpose: a run that reaches the
  // exit has jumped a pit, taken a coin, double-jumped a ledge and tripped an
  // exit, so the save it ends on has few fields still sitting at nought — which
  // is the condition under which comparing two of them means anything.
  bool tape(_Run r) =>
      (r.z > 5.2 && r.z < 8.5) ||
      (r.z > 13.4 && r.z < 15.6) ||
      (r.z > 15.75 && r.z < 18.0);

  test('are the same run, to the byte', () {
    final a = _Run()..run(900, jumpAt: tape, until: _finished);
    final b = _Run()..run(900, jumpAt: tape, until: _finished);

    expect(a.sim.state, RunState.finished, reason: 'a tape that ends nowhere');
    expect(_canonical(a.sim.save()), _canonical(b.sim.save()));
  });

  test('and a tape that misses the pit is a different run', () {
    // The half that stops the test above from passing because the runner stood
    // still.
    //
    // **It was an extra jump first, and the two runs still agreed byte for
    // byte.** Two reasons, and both are facts about this genre worth writing
    // down. A jump on flat ground changes nothing that outlives the landing:
    // horizontal speed is held at 6 m/s in the air as on the ground, so the
    // runner arrives everywhere at exactly the same step whether it jumped on
    // the way or not. And the comparison was made at step two hundred, by which
    // point both runs had reached the exit — a finished run stops stepping, so
    // every tape that finishes converges on the same frozen save.
    //
    // So the difference has to be one the run cannot recover from. Dropping the
    // first jump window is that: the runner walks into the pit, the hazard is
    // instant, and the save carries a death and a respawn the other never had.
    final a = _Run()..run(200, jumpAt: tape);
    final b = _Run()
      ..run(
        200,
        jumpAt: (_Run r) =>
            (r.z > 13.4 && r.z < 15.6) || (r.z > 15.75 && r.z < 18.0),
      );

    expect(a.sim.state, RunState.finished, reason: 'the tape stopped working');
    expect(b.sim.deaths, greaterThan(0), reason: 'it was supposed to fall in');
    expect(_canonical(a.sim.save()), isNot(_canonical(b.sim.save())));
  });

  test('and a run picked up from a restore is the run it was picked up from', () {
    // What a round-trip test cannot see: a field that comes back and still
    // leaves the next step different.
    //
    // Mutation: comment out `readVector(from['velocity'], velocity)` in
    // `CharacterController.restore`. **All nineteen tests in
    // `snapshot_test.dart` still pass** — they ask whether a field survives the
    // trip, and a velocity that is simply never read back is not a field they
    // look at — while this one fails: the resumed runner starts from rest,
    // reaches the pit a few steps late and jumps it from the wrong place.
    //
    // The save is taken on the starting ground, before the first jump window,
    // so the restored run presses jump on the same steps as the run it is being
    // compared with — a save taken mid-window would hand the fresh harness a
    // press edge the original never made, and the divergence would be the
    // harness's rather than the simulation's.
    final whole = _Run()..run(900, jumpAt: tape, until: _finished);

    final part = _Run()..run(900, jumpAt: tape, until: (_Run r) => r.z > 4.0);
    final midway = part.sim.save();

    final resumed = _Run()..sim.restore(midway);
    resumed.run(900, jumpAt: tape, until: _finished);

    expect(resumed.sim.state, RunState.finished, reason: 'it stopped early');
    expect(_canonical(resumed.sim.save()), _canonical(whole.sim.save()));
  });
}

bool _finished(_Run r) => r.sim.state == RunState.finished;
