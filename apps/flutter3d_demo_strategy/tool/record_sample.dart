/// The strategy's sample recording: a match on the shipped map played for
/// the ridge, written to `site/assets/samples/strategy.match.f3drun` and to
/// `test/tapes/hold_the_ridge.match.f3drun`, which
/// `test/objectives_test.dart` replays.
///
/// One recording in two places rather than the test reading the site's, so
/// the game's tests do not reach outside the game; and one script, so the
/// two cannot be recorded from different runs.
///
/// **The match it records is decided by the ridge.** Thirty of the near
/// camp's diggers are sent up the north-west hill at once and kept there;
/// the far side's bot sends guards as soon as it is a match with objectives,
/// up to twelve, and is outnumbered. The near side holds the ridge for its
/// minute and wins, and the file is what a match of
/// `strategyObjectivesSimulationVersion` looks like from start to finish:
/// its start, every order of every step, the far side's included, a
/// checkpoint every few steps and where the crowd stood each second.
///
/// A `flutter test`-shaped generator rather than `dart run`: the genre and
/// the game name `flutter: sdk: flutter`, and plain `dart run` fails
/// compiling the framework before this file's own code runs.
///
///     flutter test tool/record_sample.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_demo_strategy/src/command.dart';
import 'package:flutter3d_demo_strategy/src/level_document.dart';
import 'package:flutter3d_demo_strategy/src/map_world.dart';
import 'package:flutter3d_demo_strategy/src/match_recording.dart';
import 'package:flutter3d_demo_strategy/src/staging.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show contentDigestHex;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1.0 / 60.0;
const String _mapAsset = 'assets/levels/map_a.json';

/// The most a match may run before the recording gives up: three minutes.
const int _cap = 3 * 60 * 60;

void main() {
  test('records the ridge match to the site and to test/tapes', () {
    final String text = File(_mapAsset).readAsStringSync();
    final levelHash = contentDigestHex(
      jsonDecode(text) as Map<String, Object?>,
    );
    final StrategyStart live = openMatch(
      StrategyMap.parse(text),
      objectives: true,
    );
    final MapWorld world = mapWorldOf(live.simulation);
    final command = CommandPost(simulation: live.simulation, side: viewerSide);
    final recording = MatchRecording(
      level: _mapAsset,
      levelHash: levelHash,
      simulation: live.simulation,
    );

    // The near block's first three rows, up the hill.
    expect(
      command.selectWithin(Vector3(23.5, 0.0, 43.5), Vector3(35.0, 0.0, 46.8)),
      30,
    );
    expect(command.orderTo(Vector3(theRidge.x, 0.0, theRidge.z)), isTrue);

    var steps = 0;
    while (!live.match.standing.isOver && steps < _cap) {
      command.restock();
      live.match.step(_dt);
      recording.observe(live.simulation);
      steps++;
    }
    recording.stop(live.simulation);
    world.dispose();

    expect(live.match.standing.winner, viewerSide);
    expect(
      HoldObjectives.of(live.simulation)!.winner,
      viewerSide,
      reason: 'the match this records is the one the ridge decides',
    );

    final String written = jsonEncode(
      recording
          .recorded(buildStamp: 'strategy-sample', platform: 'recorder')
          .toJson(),
    );
    for (final String path in <String>[
      '../../site/assets/samples/strategy.match.f3drun',
      'test/tapes/hold_the_ridge.match.f3drun',
    ]) {
      final file = File(path)..createSync(recursive: true);
      file.writeAsStringSync(written);
      // ignore: avoid_print
      print('wrote $path (${file.lengthSync()} bytes, $steps steps)');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
