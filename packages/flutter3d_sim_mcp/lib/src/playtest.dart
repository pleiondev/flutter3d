import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show choosePhysics, usePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart';

const double _dt = 1.0 / 60.0;

/// How one playthrough ended.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class PlaytestOutcome {
  const PlaytestOutcome._(this.name);

  /// The run ended badly — [RunOutcome.lost].
  static const PlaytestOutcome died = PlaytestOutcome._('died');

  /// The run ended well — [RunOutcome.won].
  static const PlaytestOutcome exited = PlaytestOutcome._('exited');

  /// The player's own position moved less than [Playtest.stuckStride]
  /// metres over the last [Playtest.stuckAfter] steps — wedged in geometry,
  /// most often, or circling something a policy this blind can never think
  /// its way past.
  static const PlaytestOutcome stuck = PlaytestOutcome._('stuck');

  /// Neither of the above happened within [Playtest.maxSteps].
  static const PlaytestOutcome timedOut = PlaytestOutcome._('timedOut');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<PlaytestOutcome> values = <PlaytestOutcome>[
    died,
    exited,
    stuck,
    timedOut,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static PlaytestOutcome? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'PlaytestOutcome.$name';
}

/// The arguments one playthrough needs, bundled so [Isolate.run] has one
/// value to send rather than several — everything in it is data, which is
/// the whole reason it can cross an isolate boundary at all.
final class _PlaytestArgs {
  const _PlaytestArgs({
    required this.game,
    required this.physics,
    required this.levelPath,
    required this.seed,
    required this.maxSteps,
    required this.sampleEvery,
    required this.stuckAfter,
    required this.stuckStride,
  });

  final HeadlessGame game;
  final String physics;
  final String levelPath;
  final int seed;
  final int maxSteps;
  final int sampleEvery;
  final int stuckAfter;

  /// The distance that counts as moving, in metres.
  final double stuckStride;
}

/// One playthrough, played to an ending rather than to a snapshot —
/// [Playtest.run] asks for many of these at once.
final class PlaytestRun {
  /// One playthrough of [seed] that ended in [outcome] after [steps] steps;
  /// made by [Playtest.run].
  const PlaytestRun({
    required this.seed,
    required this.steps,
    required this.outcome,
    required this.positions,
  });

  /// The seed of the random policy that played it: the run's index in its
  /// batch.
  final int seed;

  /// How many fixed steps it ran before it ended, at most
  /// [Playtest.maxSteps].
  final int steps;

  /// How it ended: died, exited, stuck or out of steps.
  final PlaytestOutcome outcome;

  /// Sampled every [Playtest.sampleEvery] steps — the trail
  /// [Playtest.heatmap] bins into cells.
  final List<TrailPoint> positions;
}

/// `ai-01`: many independent playthroughs of the same level of [game], run in
/// parallel isolates, driven by nothing but a seeded random policy — where
/// a level swallows a player who never learns it, rather than where one
/// who is choosing well happens to go.
///
/// **Not `dart run flutter3d:playtest`, the literal command the plan
/// names.** This package draws frames, and the renderer it draws with needs
/// the Flutter SDK, so the terminal command is `ap-10`'s to build — what is
/// here is the mechanism that command would call, proven under `flutter test`
/// the same way `ai-00`'s own tools are.
///
/// **Isolates, because 200 runs of a crypt are 200 independent worlds and
/// nothing between them is shared** — one `Isolate.run` per playthrough
/// and `Future.wait` at the end, no lock, no queue. A run that hangs (an
/// infinite corridor a policy this dumb can loop forever) is bounded by
/// [maxSteps] rather than by a timeout on the isolate, since a killed
/// isolate would report nothing about why.
final class Playtest {
  /// Playthroughs of [game], each capped at [maxSteps] steps, a minute at
  /// sixty a second; a position kept every [sampleEvery] steps; and stuck
  /// when it moves less than [stuckStride] metres in [stuckAfter] steps.
  const Playtest({
    required this.game,
    this.maxSteps = 3600,
    this.sampleEvery = 10,
    this.stuckAfter = 300,
    this.stuckStride = 0.5,
  });

  /// What is played. It travels to every isolate a playthrough runs in, so it
  /// must be sendable — a const value holding plain data, the way
  /// `flutter3d_game_shooter`'s `ShooterHeadlessGame` is.
  final HeadlessGame game;

  /// A cap this run stops at regardless of outcome — a minute at sixty
  /// steps a second, long enough for a policy this blind to reach a
  /// crypt's first door and short enough that two hundred of them still
  /// finish before anyone is waiting on purpose.
  final int maxSteps;

  /// How often a position is kept for the heatmap — every step would be a
  /// trail with sixty points a second of a level three metres wide.
  final int sampleEvery;

  /// How many steps without moving [stuckStride] metres counts as stuck.
  final int stuckAfter;

  /// The distance that counts as moving, in metres.
  final double stuckStride;

  /// Plays [levelPath] [runs] times, seeded `0` through `runs - 1` so the
  /// same call reproduces the same batch.
  Future<List<PlaytestRun>> run(String levelPath, int runs) =>
      Future.wait(<Future<PlaytestRun>>[
        for (var seed = 0; seed < runs; seed++)
          Isolate.run(
            () => _playOneForIsolate(
              _PlaytestArgs(
                game: game,
                // An isolate starts on the reference; this one plays on the
                // session's physics.
                physics: usePhysics().name,
                levelPath: levelPath,
                seed: seed,
                maxSteps: maxSteps,
                sampleEvery: sampleEvery,
                stuckAfter: stuckAfter,
                stuckStride: stuckStride,
              ),
            ),
          ),
      ]);

  /// Bins every sampled position from [runs] into square cells [cellSize]
  /// metres on a side, counting how many positions from how many distinct
  /// runs landed in each — the JSON `ai-01`'s own row promises, and the
  /// same shape `ai-02`'s editor layer draws directly over the level.
  ///
  /// [Heatmap] does the binning, and N7's telemetry server bins real players'
  /// runs through it too, so the two reports are one format.
  static Map<String, Object?> heatmap(
    List<PlaytestRun> runs, {
    double cellSize = 1.0,
  }) => Heatmap.bin(
    <HeatmapTrail>[
      for (final run in runs)
        HeatmapTrail(
          run: run.seed,
          steps: run.steps,
          outcome: run.outcome.name,
          positions: run.positions,
          endedBadly: run.outcome == PlaytestOutcome.died,
        ),
    ],
    cellSize: cellSize,
    outcomeNames: <String>[
      for (final outcome in PlaytestOutcome.values) outcome.name,
    ],
  ).toJson();
}

/// A random policy's intent for one step — held for a stretch rather than
/// rerolled every step, the same reason every other synthetic driver in
/// this repository does that: noise averages to standing still, and a wall
/// a level is worth mapping is a wall this has to actually walk into.
final class _RandomDriver {
  _RandomDriver(this._dice, this._buttons);

  final GameRandom _dice;

  /// The game's own buttons, one of which may be held for a stretch.
  final List<GameAction> _buttons;

  double _moveX = 0.0;
  double _moveY = 0.0;
  double _lookX = 0.0;
  GameAction? _holding;
  int _holdFor = 0;

  void apply(InputState input) {
    if (_holdFor <= 0) {
      _moveX = _dice.nextDouble() * 2.0 - 1.0;
      _moveY = _dice.nextDouble() < 0.7 ? 1.0 : -0.3;
      _lookX = (_dice.nextDouble() * 2.0 - 1.0) * 0.05;
      // One roll for whether a button is down, as there always was, and a
      // second only when there is more than one to choose between — so a
      // one-button game plays exactly the seeds it always played.
      final bool pressing = _dice.nextDouble() < 0.1;
      _holding = !pressing || _buttons.isEmpty
          ? null
          : _buttons.length == 1
          ? _buttons.single
          : _buttons[_dice.nextInt(_buttons.length)];
      _holdFor = 20 + _dice.nextInt(80);
    }
    _holdFor--;
    input.setStickAxis(_moveX, _moveY);
    input.addLook(_lookX, 0.0);
    for (final GameAction button in _buttons) {
      final bool down = button == _holding;
      if (down == input.pressed(button)) continue;
      down ? input.press(button) : input.release(button);
    }
  }
}

/// The actual playthrough — a top-level function because [Isolate.run]
/// sends its argument to a fresh isolate with no access to anything a
/// [Playtest] instance closed over.
PlaytestRun _playOneForIsolate(_PlaytestArgs args) {
  choosePhysics(args.physics);
  final level = Level.fromJson(
    jsonDecode(File(args.levelPath).readAsStringSync()) as Map<String, Object?>,
  );
  final world = CollisionWorld(backend: usePhysics());
  level.addTo(world);
  world.backend.attach(world);
  final input = InputState();
  final run = args.game.start(
    HeadlessStart(level: level, world: world, input: input),
  );
  world.update();

  final driver = _RandomDriver(
    GameRandom(args.seed + 1),
    args.game.buttons.values.toList(),
  );
  final positions = <TrailPoint>[];
  var stuckSince = 0;
  var lastStuckCheck = run.position;

  for (var step = 1; step <= args.maxSteps; step++) {
    driver.apply(input);
    input.beginStep();
    run.step(_dt);
    input.endStep();

    if (step % args.sampleEvery == 0) {
      final at = run.position;
      positions.add(TrailPoint(x: at.x, z: at.z));
    }

    if (run.outcome.isOver) {
      return PlaytestRun(
        seed: args.seed,
        steps: step,
        outcome: run.outcome == RunOutcome.lost
            ? PlaytestOutcome.died
            : PlaytestOutcome.exited,
        positions: positions,
      );
    }

    stuckSince++;
    if (stuckSince >= args.stuckAfter) {
      final now = run.position;
      if (now.distanceTo(lastStuckCheck) < args.stuckStride) {
        return PlaytestRun(
          seed: args.seed,
          steps: step,
          outcome: PlaytestOutcome.stuck,
          positions: positions,
        );
      }
      stuckSince = 0;
      lastStuckCheck = now;
    }
  }

  return PlaytestRun(
    seed: args.seed,
    steps: args.maxSteps,
    outcome: PlaytestOutcome.timedOut,
    positions: positions,
  );
}
