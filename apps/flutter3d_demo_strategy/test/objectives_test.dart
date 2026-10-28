/// The ridge: where it is, what staging a match for it changes, and the
/// recorded match it decides, replayed to the same digests.
///
///     flutter test test/objectives_test.dart
///
/// `test/tapes/hold_the_ridge.match.f3drun` is written by
/// `tool/record_sample.dart`, with the same bytes as the site's sample. It
/// is the tape of `strategyObjectivesSimulationVersion`: every match
/// recorded before objectives is on `strategySimulationVersion` and is
/// replayed by `demo_test.dart` as it always was.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_demo_strategy/src/level_document.dart';
import 'package:flutter3d_demo_strategy/src/map_world.dart';
import 'package:flutter3d_demo_strategy/src/match_recording.dart';
import 'package:flutter3d_demo_strategy/src/objective.dart';
import 'package:flutter3d_demo_strategy/src/staging.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

const double _dt = 1.0 / 60.0;
const String _mapAsset = 'assets/levels/map_a.json';
const String _tape = 'test/tapes/hold_the_ridge.match.f3drun';

StrategyMap _map() => StrategyMap.parse(File(_mapAsset).readAsStringSync());

void main() {
  test('the ridge is the high ground between the camps, and a crowd can '
      'walk onto it', () {
    final StrategySimulation simulation = openMatch(_map()).simulation;
    final Heightfield ground = simulation.ground;
    final double crown = ground.heightAt(theRidge.x, theRidge.z);
    for (final Building hall in simulation.buildings) {
      expect(crown, greaterThan(hall.center.y + 4.0));
      final double dx = hall.center.x - theRidge.x;
      final double dz = hall.center.z - theRidge.z;
      final double away = dx * dx + dz * dz;
      expect(away, inInclusiveRange(70.0 * 70.0, 90.0 * 90.0));
    }
    final NavGrid grid = simulation.grid;
    expect(grid.isWalkable(grid.cellAtPoint(theRidge.x, theRidge.z)), isTrue);
  });

  test('a match staged for the ridge is a simulation of its own number with '
      'the line further off; one staged without it is the match it was', () {
    final StrategyStart plain = openMatch(_map());
    final StrategyStart ridge = openMatch(_map(), objectives: true);
    expect(HoldObjectives.of(plain.simulation), isNull);
    expect(
      strategySimulationVersionOf(plain.simulation),
      strategySimulationVersion,
    );
    expect(
      strategySimulationVersionOf(ridge.simulation),
      strategyObjectivesSimulationVersion,
    );
    expect(ridge.match.goal.delivered, plain.match.goal.delivered * 2.0);
    expect(objectiveText(plain.simulation, side: viewerSide), isNull);
    expect(
      objectiveText(ridge.simulation, side: viewerSide),
      'nobody · 60 s to hold',
    );
    // A recording names the simulation it was made on.
    expect(
      MatchRecording(
        level: _mapAsset,
        levelHash: 'x',
        simulation: ridge.simulation,
      ).demo(buildStamp: 'test').simulation,
      strategyObjectivesSimulationVersion,
    );
  });

  test('the recorded ridge match replays to its digests and is won on the '
      'ridge, and is refused by a match not played for it', () {
    final RecordedMatch recorded = RecordedMatch.fromJson(
      jsonDecode(File(_tape).readAsStringSync()) as Map<String, Object?>,
    );
    final MatchDemo demo = recorded.demo;
    expect(demo.refusalOn(strategyObjectivesSimulationVersion), isNull);
    expect(
      demo.refusalOn(strategySimulationVersion),
      contains(StrategyObjectivesVersion.id),
    );
    expect(
      () => OrderTapePlayback(demo, simulation: strategySimulationVersion),
      throwsA(isA<ReplayException>()),
    );

    final StrategyStart replay = openMatch(_map(), objectives: true);
    final MapWorld world = mapWorldOf(replay.simulation);
    final StrategySimulation simulation = replay.simulation;
    simulation.restore(demo.start);
    final playback = OrderTapePlayback(
      demo,
      simulation: strategySimulationVersionOf(simulation),
    );
    final checkpoints = DigestTrace();
    var steps = 0;
    while (!playback.isFinished) {
      playback.applyTo(simulation.orders);
      simulation.step(_dt);
      steps++;
      if (steps % checkpoints.every == 0) {
        checkpoints.observe(steps, simulation.save().toJson());
      }
    }
    world.dispose();
    // Mutation: the objectives' count not saved with the simulation, or
    // counted at another point of the step, and the digests part.
    expect(checkpoints.divergenceFromHex(demo.checkpoints.hexDigests), isNull);
    final HoldObjectives objectives = HoldObjectives.of(simulation)!;
    expect(objectives.winner, viewerSide);
    expect(objectives.heldSeconds(0, viewerSide), closeTo(60.0, 1e-6));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
