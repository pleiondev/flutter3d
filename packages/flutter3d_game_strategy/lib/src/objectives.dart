/// Ground a side has to stand on: "hold the ridge for sixty seconds", a
/// third way to win a match, and the rules a loop raises while it is held.
///
/// **A rule of the simulation, behind its own number.** Who holds an
/// objective and for how long is counted inside the step, saved in the
/// match's snapshot and settled by [StrategyMatch]'s judgement, so a replay
/// of a tape ends on the same step with the same winner. A simulation with
/// objectives is a different simulation from one without them, and says so:
/// [strategySimulationVersionOf] answers [strategyObjectivesSimulationVersion]
/// for it, so a tape recorded with objectives is refused by a match without
/// them, and the other way round. A simulation nobody attached objectives
/// to steps, saves and digests exactly as it did before they existed.
///
/// **Shown by the engine's rules, which only read it.** [ObjectiveRules]
/// puts a probe for each side's held time into a loop's world and runs a
/// `RuleBook` over them: "you hold the ridge", "they hold the ridge", "they
/// are fifteen seconds from taking it". The book raises and lowers those in
/// the loop's publish phase and puts a `RuleIndicator` on the objective's
/// marker, which a view tints the objective by; nothing it does reaches the
/// match.
library;

import 'dart:math' as math;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'simulation.dart';
import 'simulation_version.dart';
import 'step_phases.dart';
import 'unit.dart';

/// A circle of ground a side wins by holding: standing on it with more
/// units than any other side for [seconds] without a break.
final class HoldObjective {
  /// The circle of [radius] metres round ([x], [z]), won by holding it for
  /// [seconds]. Asserts that both are positive and [id] is not empty.
  const HoldObjective({
    required this.id,
    required this.x,
    required this.z,
    this.radius = 10.0,
    this.seconds = 60.0,
    this.title = 'the objective',
  }) : assert(radius > 0.0, 'a circle nobody can stand in'),
       assert(seconds > 0.0, 'held as soon as it is reached'),
       assert(id != '', 'an objective rules cannot name');

  /// Its name: what its probes and rules are named by (`ridge`).
  final String id;

  /// The centre, on the ground plane, in metres.
  final double x;

  /// The centre, on the ground plane, in metres.
  final double z;

  /// How far from the centre counts as on it, in metres.
  final double radius;

  /// How long a side must hold it without a break to win, in seconds.
  final double seconds;

  /// What a person reads it as, in a sentence: `the ridge`.
  final String title;

  /// Whether [unit] stands on it, measured across the ground.
  bool holds(StrategyUnit unit) {
    final double dx = unit.position.x - x;
    final double dz = unit.position.z - z;
    return dx * dx + dz * dz <= radius * radius;
  }
}

/// The objectives of one simulation, counted in its step.
///
/// **One step, three answers.** At the bottom of each step
/// ([StrategyPhases.end], after the map's world has had its turn) every
/// objective is given a holder: the side with strictly more units on it than
/// any other, or nobody on a tie or an empty circle. The holder's count goes
/// up by a step; every other side's starts again from nought, so a hold is
/// sixty seconds unbroken, not sixty seconds in all.
///
/// **Counted in steps, not seconds.** A sum of sixtieths drifts from the
/// whole number it is meant to reach, and a finishing line that depends on
/// the drift is one a browser and a desktop might cross a step apart; a
/// count of steps times the step's length crosses it on the same step
/// everywhere.
final class HoldObjectives {
  HoldObjectives._(this.simulation, this.objectives)
    : _held = <List<int>>[
        for (final HoldObjective _ in objectives)
          List<int>.filled(simulation.sides, 0),
      ],
      _holders = List<int?>.filled(objectives.length, null);

  /// Hangs [objectives] on [simulation]: counted at the bottom of each of
  /// its steps and saved in its snapshot, until [dispose].
  ///
  /// Throws a [StateError] when [simulation] already has objectives, and an
  /// [ArgumentError] for none or for two of one id.
  factory HoldObjectives.attach(
    StrategySimulation simulation,
    List<HoldObjective> objectives,
  ) {
    if (of(simulation) != null) {
      throw StateError('the simulation already has objectives');
    }
    if (objectives.isEmpty) {
      throw ArgumentError.value(objectives, 'objectives', 'none');
    }
    final ids = <String>{};
    for (final HoldObjective objective in objectives) {
      if (!ids.add(objective.id)) {
        throw ArgumentError.value(objective.id, 'objectives', 'named twice');
      }
    }
    return HoldObjectives._(
      simulation,
      List<HoldObjective>.unmodifiable(objectives),
    ).._hang();
  }

  /// The objectives hung on [simulation], or null for a match without any.
  static HoldObjectives? of(StrategySimulation simulation) {
    final EcsWorld entities = simulation.entities;
    if (entities.components.codecOf<HoldObjectives>() == null) return null;
    final Entity? entity = entities.queryOf<HoldObjectives>().firstOrNull;
    return entity == null ? null : entities.get<HoldObjectives>(entity);
  }

  /// The name of the system that counts them, in [StrategyPhases.end].
  static const String systemName = 'strategy.objectives';

  /// The simulation they are counted in.
  final StrategySimulation simulation;

  /// The objectives, in the order given.
  final List<HoldObjective> objectives;

  /// Steps held without a break, by objective and then by side.
  final List<List<int>> _held;

  /// Who held each objective at the last step, or null.
  final List<int?> _holders;

  /// The length of the steps counted, in seconds: the last step's.
  double _stepSeconds = 0.0;

  Registration? _system;

  /// Who holds objective [index] after the last step, or null for nobody.
  int? holderOf(int index) => _holders[index];

  /// How long [side] has held objective [index] without a break, in seconds.
  double heldSeconds(int index, int side) => _held[index][side] * _stepSeconds;

  /// How long [side] has still to hold objective [index], in seconds; zero
  /// once it has held it long enough.
  double secondsLeft(int index, int side) {
    final double left = objectives[index].seconds - heldSeconds(index, side);
    return left > 0.0 ? left : 0.0;
  }

  /// The first side, by objective and then by side, that has held an
  /// objective for its seconds, or null while nobody has.
  int? get winner {
    for (var i = 0; i < objectives.length; i++) {
      for (var side = 0; side < simulation.sides; side++) {
        if (_held[i][side] > 0 && secondsLeft(i, side) == 0.0) return side;
      }
    }
    return null;
  }

  /// How many of [side]'s units stand on objective [index] now.
  int countOn(int index, int side) {
    final HoldObjective objective = objectives[index];
    var count = 0;
    for (final StrategyUnit unit in simulation.units) {
      if (unit.side == side && objective.holds(unit)) count++;
    }
    return count;
  }

  void _hang() {
    _system = simulation.addSystem(
      systemName,
      StrategyPhases.end,
      (LoopContext context) => _count(context.dt),
    );
    final EcsWorld entities = simulation.entities;
    entities.components.add<HoldObjectives>(
      InPlaceCodec<HoldObjectives>.of(
        id: 'hold objectives',
        encode: (HoldObjectives it) => it._save(),
        restore: (ComponentRestoreContext<HoldObjectives> context) {
          final HoldObjectives it = context.value;
          final Object? data = context.data;
          it._restore(data);
        },
      ),
    );
    entities.set<HoldObjectives>(entities.spawn(), this);
  }

  void _count(double dt) {
    _stepSeconds = dt;
    final int sides = simulation.sides;
    final counts = List<int>.filled(sides, 0);
    for (var i = 0; i < objectives.length; i++) {
      counts.fillRange(0, sides, 0);
      final HoldObjective objective = objectives[i];
      for (final StrategyUnit unit in simulation.units) {
        if (unit.side < sides && objective.holds(unit)) counts[unit.side]++;
      }
      int? holder;
      var most = 0;
      for (var side = 0; side < sides; side++) {
        if (counts[side] > most) {
          most = counts[side];
          holder = side;
        } else if (counts[side] == most) {
          holder = null;
        }
      }
      _holders[i] = holder;
      final List<int> held = _held[i];
      for (var side = 0; side < sides; side++) {
        held[side] = side == holder ? held[side] + 1 : 0;
      }
    }
  }

  Map<String, Object?> _save() => <String, Object?>{
    'step': _stepSeconds,
    'held': <List<int>>[for (final List<int> held in _held) List<int>.of(held)],
    'holders': List<int?>.of(_holders),
  };

  void _restore(Object? data) {
    if (data is! Map) return;
    final Object? step = data['step'];
    if (step is num) _stepSeconds = step.toDouble();
    final Object? held = data['held'];
    if (held is List) {
      for (var i = 0; i < _held.length && i < held.length; i++) {
        final Object? row = held[i];
        if (row is! List) continue;
        for (
          var side = 0;
          side < _held[i].length && side < row.length;
          side++
        ) {
          final Object? steps = row[side];
          if (steps is int) _held[i][side] = steps;
        }
      }
    }
    final Object? holders = data['holders'];
    if (holders is List) {
      for (var i = 0; i < _holders.length && i < holders.length; i++) {
        final Object? side = holders[i];
        _holders[i] = side is int ? side : null;
      }
    }
  }

  /// Takes the objectives off the simulation: it steps and saves without
  /// them from here on.
  void dispose() {
    _system?.cancel();
    _system = null;
    final EcsWorld entities = simulation.entities;
    for (final Entity entity in entities.queryOf<HoldObjectives>().toList()) {
      if (identical(entities.get<HoldObjectives>(entity), this)) {
        entities.despawn(entity);
      }
    }
  }
}

/// The strategy simulation [simulation] runs: [strategySimulationVersion],
/// or [strategyObjectivesSimulationVersion] once objectives are hung on it.
///
/// What a recording writes into its file and what a replay of one is
/// checked against.
SimulationVersion strategySimulationVersionOf(StrategySimulation simulation) =>
    HoldObjectives.of(simulation) == null
    ? strategySimulationVersion
    : strategyObjectivesSimulationVersion;

/// [HoldObjectives] shown in a loop: a probe per side and objective in the
/// loop's world reading how long that side has held it, and a [RuleBook]
/// over them.
///
/// **Three rules an objective, from [viewer]'s side.** `<id>.ours`, info,
/// while [viewer] holds it; `<id>.theirs.<side>`, a warning, while another
/// side does; `<id>.falling.<side>`, an alarm, once that side is within
/// [warnSeconds] of taking it. Every rule is shown on the objective's
/// [markerOf] entity, so its `RuleIndicator` is the worst of them: blue
/// while it is yours, amber while it is theirs, red when it is nearly lost.
///
/// **It reads and never writes.** The samplers read the match's counts; the
/// book writes its states and indicators into the loop's world, which is
/// not the match's, and its events onto the loop's bus.
final class ObjectiveRules {
  ObjectiveRules._(
    this.loop,
    this.objectives,
    this.book,
    this._markers,
    this._probes,
    this._registrations,
  );

  /// Puts [objectives]' probes into [loop]'s world and runs their rules, as
  /// seen by [viewer]. Throws as `RuleBook.install` does when another book
  /// runs in [loop].
  factory ObjectiveRules.install(
    EngineLoop loop,
    HoldObjectives objectives, {
    required int viewer,
    double warnSeconds = 15.0,
  }) {
    final SimWorld world = loop.world;
    final readings = <String, (int, int)>{};
    final markers = <Entity>[];
    final probes = <Entity>[];
    for (var i = 0; i < objectives.objectives.length; i++) {
      final HoldObjective objective = objectives.objectives[i];
      for (var side = 0; side < objectives.simulation.sides; side++) {
        final String id = probeId(objective, side);
        readings[id] = (i, side);
        final Entity entity = world.spawn();
        world.set<Probe>(
          entity,
          Probe(id: id, quantity: quantity, unit: Unit.second),
        );
        probes.add(entity);
        if (side == viewer) markers.add(entity);
      }
    }
    final Registration sampler = loop.probeSamplers.add(
      quantity,
      ProbeSampler.of((ProbeSample sample) {
        final (int, int)? at = readings[sample.probe.id];
        if (at == null) return null;
        final (int index, int side) = at;
        return Quantity(objectives.heldSeconds(index, side), Unit.second);
      }),
    );
    final RuleBook book = RuleBook.install(
      loop,
      rulesFor(objectives, viewer: viewer, warnSeconds: warnSeconds),
    );
    return ObjectiveRules._(
      loop,
      objectives,
      book,
      markers,
      probes,
      <Registration>[sampler],
    );
  }

  /// The quantity a held-time probe reads: seconds held without a break.
  static const String quantity = 'f3d.strategy.held';

  /// The id of the probe reading how long [side] has held [objective].
  static String probeId(HoldObjective objective, int side) =>
      '${objective.id}.held.$side';

  /// The rules [ObjectiveRules.install] runs for [objectives], from
  /// [viewer]'s side.
  static List<Rule> rulesFor(
    HoldObjectives objectives, {
    required int viewer,
    double warnSeconds = 15.0,
  }) => <Rule>[
    for (final HoldObjective objective in objectives.objectives) ...<Rule>[
      Rule(
        id: '${objective.id}.ours',
        inputs: <String, RuleInput>{
          'mine': RuleInput(
            probe: probeId(objective, viewer),
            unit: Unit.second,
          ),
        },
        when: 'mine > 0 [s]',
        severity: RuleSeverity.info,
        message: 'You hold ${objective.title}.',
      ),
      for (var side = 0; side < objectives.simulation.sides; side++)
        if (side != viewer) ...<Rule>[
          Rule(
            id: '${objective.id}.theirs.$side',
            inputs: _inputs(objective, viewer: viewer, side: side),
            when: 'theirs > 0 [s]',
            message: 'Side $side holds ${objective.title}.',
            show: probeId(objective, viewer),
          ),
          Rule(
            id: '${objective.id}.falling.$side',
            inputs: _inputs(objective, viewer: viewer, side: side),
            // Never below nought: an objective shorter than the warning is
            // nearly lost from the moment anybody else holds it, and not
            // before.
            when:
                'theirs > '
                '${_seconds(math.max(0.0, objective.seconds - warnSeconds))} '
                '[s]',
            severity: RuleSeverity.alarm,
            message:
                'Side $side is ${_seconds(warnSeconds)} seconds from taking '
                '${objective.title}.',
            show: probeId(objective, viewer),
          ),
        ],
    ],
  ];

  static Map<String, RuleInput> _inputs(
    HoldObjective objective, {
    required int viewer,
    required int side,
  }) => <String, RuleInput>{
    'mine': RuleInput(probe: probeId(objective, viewer), unit: Unit.second),
    'theirs': RuleInput(probe: probeId(objective, side), unit: Unit.second),
  };

  static String _seconds(double seconds) => seconds == seconds.roundToDouble()
      ? seconds.round().toString()
      : seconds.toString();

  /// The loop the rules run in.
  final EngineLoop loop;

  /// What they read.
  final HoldObjectives objectives;

  /// The rules running.
  final RuleBook book;

  final List<Entity> _markers;
  final List<Entity> _probes;
  final List<Registration> _registrations;

  /// The entity objective [index]'s rules are shown on: the one carrying
  /// the viewer's held-time probe.
  Entity markerOf(int index) => _markers[index];

  /// What objective [index] shows after the last step, or null before the
  /// first.
  RuleIndicator? indicatorOf(int index) =>
      loop.world.get<RuleIndicator>(_markers[index]);

  /// What a person reads about objective [index] now: the message of the
  /// rule its indicator shows, or null while none is raised.
  String? noticeOf(int index) {
    final RuleIndicator? shown = indicatorOf(index);
    if (shown == null || !shown.state.isRaised) return null;
    for (final Rule rule in book.rules) {
      if (rule.id == shown.rule) return rule.message;
    }
    return null;
  }

  /// Takes the rules, the samplers and the probes out of the loop, so the
  /// next match's can go in; the rule states stay in its world.
  void dispose() {
    book.dispose();
    for (final Registration registration in _registrations.reversed) {
      registration.cancel();
    }
    _registrations.clear();
    final SimWorld world = loop.world;
    for (final Entity probe in _probes) {
      if (world.isAlive(probe)) world.despawn(probe);
    }
    _probes.clear();
  }
}
