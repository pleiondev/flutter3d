/// Ground held for a time: counted in the step, saved with the match, won by
/// the judgement, contested by the bot, and shown by a rule book that only
/// reads it.
///
///     flutter test test/objectives_test.dart
library;

import 'dart:convert';

import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

import 'match_test.dart' show mirror;

const double _dt = 1.0 / 30.0;

/// Round side nought's three workers where [mirror] stands them.
const HoldObjective _camp = HoldObjective(
  id: 'camp',
  x: 22.0,
  z: 16.0,
  radius: 3.0,
  seconds: 5.0,
  title: 'the camp',
);

/// Half way between the two camps, where nobody stands.
const HoldObjective _middle = HoldObjective(
  id: 'middle',
  x: 22.0,
  z: 36.0,
  radius: 4.0,
  seconds: 5.0,
  title: 'the middle',
);

StrategyMatch _quiet() => mirror(produce: false, policies: false);

void _steps(StrategyMatch match, int count) {
  for (var i = 0; i < count; i++) {
    match.step(_dt);
  }
}

void main() {
  test('a side alone on the ground holds it and wins once it has held it for '
      'its seconds; without objectives the same match plays on', () {
    final match = _quiet();
    final objectives = HoldObjectives.attach(
      match.simulation,
      const <HoldObjective>[_camp],
    );
    _steps(match, 30);
    expect(objectives.holderOf(0), 0);
    expect(objectives.heldSeconds(0, 0), closeTo(1.0, 1e-9));
    expect(objectives.heldSeconds(0, 1), 0.0);
    expect(match.standing.isOver, isFalse);
    // Five seconds is a hundred and fifty steps of a thirtieth, crossed on
    // the hundred and fiftieth and not a step later. Mutation: the judgement
    // not asking the objectives leaves the match running.
    _steps(match, 119);
    expect(match.standing.isOver, isFalse);
    _steps(match, 1);
    expect(match.standing.isOver, isTrue);
    expect(match.standing.winner, 0);

    final bare = _quiet();
    _steps(bare, 150);
    expect(bare.standing.isOver, isFalse);
  });

  test('a tie holds nothing, and a broken hold starts again from nought', () {
    final match = _quiet();
    final objectives = HoldObjectives.attach(
      match.simulation,
      const <HoldObjective>[_camp],
    );
    _steps(match, 30);
    expect(objectives.heldSeconds(0, 0), greaterThan(0.0));
    // As many of the other side walk in as stand there: a tie.
    final StrategySimulation simulation = match.simulation;
    for (final StrategyUnit unit in simulation.units.where(
      (StrategyUnit it) => it.side == 1,
    )) {
      unit.position
        ..x = 22.0
        ..z = 16.5;
    }
    _steps(match, 1);
    expect(objectives.holderOf(0), isNull);
    expect(objectives.heldSeconds(0, 0), 0.0);
    expect(objectives.heldSeconds(0, 1), 0.0);
  });

  test('the counts ride in the snapshot, and a match without objectives '
      'saves what it saved before they existed', () {
    final match = _quiet();
    HoldObjectives.attach(match.simulation, const <HoldObjective>[_camp]);
    _steps(match, 40);
    final Snapshot saved = match.save();
    expect(jsonEncode(saved.toJson()), contains('hold objectives'));

    final again = _quiet();
    final HoldObjectives restored = HoldObjectives.attach(
      again.simulation,
      const <HoldObjective>[_camp],
    );
    again.restore(saved);
    expect(restored.heldSeconds(0, 0), closeTo(40 * _dt, 1e-9));
    _steps(match, 20);
    _steps(again, 20);
    expect(
      jsonEncode(again.save().toJson()),
      jsonEncode(match.save().toJson()),
    );

    final bare = _quiet();
    _steps(bare, 40);
    expect(
      jsonEncode(bare.save().toJson()),
      isNot(contains('hold objectives')),
    );
  });

  test('a match with objectives is a simulation of its own number, and a '
      'tape of either is refused by the other', () {
    final with_ = _quiet();
    final without = _quiet();
    final HoldObjectives objectives = HoldObjectives.attach(
      with_.simulation,
      const <HoldObjective>[_middle],
    );
    expect(
      strategySimulationVersionOf(without.simulation),
      strategySimulationVersion,
    );
    expect(
      strategySimulationVersionOf(with_.simulation),
      strategyObjectivesSimulationVersion,
    );
    expect(
      strategyObjectivesSimulationVersion.refusalOn(strategySimulationVersion),
      contains(StrategyObjectivesVersion.id),
    );
    expect(
      strategySimulationVersion.refusalOn(strategyObjectivesSimulationVersion),
      contains(StrategyObjectivesVersion.id),
    );
    objectives.dispose();
    expect(HoldObjectives.of(with_.simulation), isNull);
    expect(
      strategySimulationVersionOf(with_.simulation),
      strategySimulationVersion,
    );
  });

  test('the bot keeps guards on an objective, and sends nobody there in a '
      'match without one', () {
    int heading(StrategyMatch match) => match.simulation.units
        .where(
          (StrategyUnit unit) =>
              unit.side == 1 &&
              (unit.order.goal?.distanceTo(Vector3(_middle.x, 0, _middle.z)) ??
                      double.infinity) <
                  _middle.radius,
        )
        .length;

    final match = mirror(workers: 6);
    HoldObjectives.attach(match.simulation, const <HoldObjective>[_middle]);
    _steps(match, 40);
    // Mutation: `_contest` not called leaves nobody on the way.
    expect(heading(match), 3);

    final bare = mirror(workers: 6);
    _steps(bare, 40);
    expect(heading(bare), 0);
  });

  group('rules in a loop', () {
    ({EngineLoop loop, StrategyMatch match, ObjectiveRules rules}) stage() {
      final match = _quiet();
      final objectives = HoldObjectives.attach(
        match.simulation,
        const <HoldObjective>[_camp],
      );
      final loop = EngineLoop(input: InputState())
        ..addSystem(
          'test.step',
          LoopPhase.physics,
          (LoopContext context) => match.step(context.dt, context: context),
        );
      final rules = ObjectiveRules.install(
        loop,
        objectives,
        viewer: 1,
        warnSeconds: 2.0,
      );
      return (loop: loop, match: match, rules: rules);
    }

    test('the other side holding it raises a warning, then an alarm, shown '
        'on the objective', () {
      final (:loop, :match, :rules) = stage();
      loop.runSteps(2);
      expect(rules.book.stateOf('camp.ours'), RuleState.normal);
      expect(rules.book.stateOf('camp.theirs.0'), RuleState.active);
      expect(rules.book.stateOf('camp.falling.0'), RuleState.normal);
      expect(rules.indicatorOf(0)?.severity, RuleSeverity.warning);
      expect(rules.indicatorOf(0)?.state, RuleState.active);
      // Two seconds from a five-second hold: three seconds in.
      while (HoldObjectives.of(match.simulation)!.heldSeconds(0, 0) <= 3.05) {
        loop.runSteps(1);
      }
      expect(rules.book.stateOf('camp.falling.0'), RuleState.active);
      expect(rules.indicatorOf(0)?.severity, RuleSeverity.alarm);
    });

    test('says what it shows, and makes way for the next match\'s rules', () {
      final (:loop, :match, :rules) = stage();
      loop.runSteps(2);
      expect(rules.noticeOf(0), 'Side 0 holds the camp.');
      rules.dispose();
      final int probes = loop.world.query().having<Probe>().entities.length;
      expect(probes, 0);
      final again = ObjectiveRules.install(
        loop,
        HoldObjectives.of(match.simulation)!,
        viewer: 0,
      );
      loop.runSteps(1);
      expect(again.noticeOf(0), 'You hold the camp.');
      expect(again.indicatorOf(0)?.severity, RuleSeverity.info);
    });

    test('and changes nothing the match computes', () {
      final (:loop, :match, rules: _) = stage();
      loop.runSteps(60);
      final shown = _quiet();
      HoldObjectives.attach(shown.simulation, const <HoldObjective>[_camp]);
      final bareLoop = EngineLoop(input: InputState())
        ..addSystem(
          'test.step',
          LoopPhase.physics,
          (LoopContext context) => shown.step(context.dt, context: context),
        );
      bareLoop.runSteps(60);
      expect(
        jsonEncode(match.save().toJson()),
        jsonEncode(shown.save().toJson()),
      );
    });
  });
}
