/// The yard's runs, written down as they are flown and played back on a
/// fresh yard: the tape of the stick, a digest of the whole yard every
/// quarter of a second ([ArcadeGame.runState]), and the loop's events.
library;

import 'package:flutter3d_game/flutter3d_game.dart'
    show DemoFile, DemoRecording, DemoReplay, Registration;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show usePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'arcade_game.dart';

/// What a run file names as its level: the yard and its four levels, which
/// are code rather than a document.
const String arcadeLevelName = 'arcade-yard';

/// The yard and its levels as a run file checks them: a run flown in a yard
/// of another size, or against other bots, says so instead of parting at
/// its first turn.
String get arcadeLevelHash => StateDigest.of(<String, Object?>{
  'yard': <double>[arenaHalfWidth, arenaHalfDepth],
  'levels': <Object?>[
    for (final level in arcadeLevels)
      <Object?>[
        level.bots,
        level.botSpeed,
        level.maxHits,
        level.hunters,
        level.chaseRadius,
        level.dodgeRadius,
      ],
  ],
}).toRadixString(16).padLeft(8, '0');

/// The run [game] is flown through, recorded from the moment [begin] is
/// called, and written to [file] each time a level ends.
///
/// **A run is the yard from take-off.** It starts from the yard as a fresh
/// game builds it, so it plays back on a fresh game ([replayArcadeRun]) and
/// nothing has to be put back first. A level lost and tried again goes on
/// in the same run, as the player went on.
final class ArcadeRuns {
  /// Runs of [game], kept in [file] when there is one.
  ArcadeRuns(this.game, {this.file, this.buildStamp = 'dev'});

  /// The yard being flown.
  final ArcadeGame game;

  /// Where the run goes when a level ends; null keeps it in memory only.
  final DemoFile? file;

  /// What the build calls itself in a run file.
  final String buildStamp;

  DemoRecording? _recording;
  Registration? _attached;
  Registration? _observer;
  bool _ended = false;

  /// How many steps the run holds.
  int get steps => _recording?.steps ?? 0;

  /// Starts recording from the yard as it stands; a run already being
  /// recorded is dropped.
  void begin() {
    dispose();
    final recording = DemoRecording(
      physics: usePhysics(),
      level: arcadeLevelName,
      levelHash: arcadeLevelHash,
      start: game.runState(),
      // The bots' choices are seeded in the game; the tape needs no dice.
      seed: 0,
      simulation: game.simulationVersion,
    );
    final loop = game.engineLoop;
    _attached = recording.attach(loop);
    _recording = recording;
    _ended = false;
    _observer = loop.onStepEnd((StepEventSummary summary) {
      if (summary.resimulated) return;
      recording.observe(game.runState);
      // The run written down when a level is lost or cleared, once each.
      final ended = game.gameOver || game.levelCleared;
      if (ended && !_ended) file?.write(recording.demo(buildStamp: buildStamp));
      _ended = ended;
    });
  }

  /// The run so far, or null when nothing is being recorded.
  Demo? demo() => _recording?.demo(buildStamp: buildStamp);

  /// Stops recording.
  void dispose() {
    _observer?.cancel();
    _observer = null;
    _attached?.cancel();
    _attached = null;
    _recording = null;
  }
}

/// Plays [demo] on [game], a yard fresh from `spawnWorld` (and
/// `rainMeteors`, if the run had meteors), mounted so its components step,
/// and says whether every checkpoint came out as it was recorded.
///
/// Throws [ReplayException] when [game] does not stand where the run
/// started — another level, or meteors where there were none — or when the
/// run was recorded on another simulation.
DemoReplay replayArcadeRun({required Demo demo, required ArcadeGame game}) {
  final playback = InputTapePlayback(demo, simulation: game.simulationVersion);
  if (demo.level != arcadeLevelName || demo.levelHash != arcadeLevelHash) {
    throw ReplayException(
      'the run was flown in ${demo.level} (${demo.levelHash}), not this '
      'yard ($arcadeLevelHash)',
    );
  }
  if (StateDigest.of(game.runState().toJson()) !=
      StateDigest.of(demo.start.toJson())) {
    throw const ReplayException(
      'the yard does not stand where the run started',
    );
  }
  final expected = <int, int>{
    for (var i = 0; i < demo.checkpoints.steps.length; i++)
      demo.checkpoints.steps[i]: demo.checkpoints.digests[i],
  };
  final loop = game.engineLoop;
  final previous = loop.playback;
  final wasMuted = loop.input.muted;
  loop.playback = playback;
  loop.input.muted = true;
  var played = 0;
  Divergence? divergence;
  try {
    while (!playback.isFinished) {
      loop.runSteps(1);
      played++;
      final digest = expected[played];
      if (digest != null && divergence == null) {
        final found = StateDigest.of(game.runState().toJson());
        if (found != digest) {
          divergence = Divergence(step: played, expected: digest, found: found);
        }
      }
    }
  } finally {
    loop.playback = previous;
    loop.input.muted = wasMuted;
  }
  return DemoReplay(steps: played, divergence: divergence);
}
