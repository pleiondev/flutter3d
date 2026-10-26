/// Rules run in the loop: [RuleBook] raises and lowers each [Rule] inside
/// the step, posts what changed on the bus, and shows it on the entity of
/// its probe as a [RuleIndicator] a scene binding colours a node by.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import '../loop/engine_loop.dart';
import '../loop/game_event.dart';
import '../loop/probes.dart';
import 'rule.dart';

/// Where a [Rule] stands.
///
/// **An open set**, a class with constants, so a state a later minor adds
/// (shelved, out of service) breaks no `switch`. A state this build does
/// not know reads as [normal].
final class RuleState {
  const RuleState._(this.name);

  /// Not raised, and nothing waiting for a person.
  static const RuleState normal = RuleState._('normal');

  /// Raised, and not yet acknowledged where the rule asks for it.
  static const RuleState active = RuleState._('active');

  /// Raised, and acknowledged.
  static const RuleState acknowledged = RuleState._('acknowledged');

  /// Lowered again before anybody acknowledged it: still shown, so a limit
  /// crossed at night is seen in the morning.
  static const RuleState returned = RuleState._('returned');

  /// Every state this build knows, in the order a panel lists them.
  static const List<RuleState> values = <RuleState>[
    normal,
    active,
    acknowledged,
    returned,
  ];

  /// The state called [name], or [normal] for one this build does not know.
  static RuleState byName(String name) =>
      values.where((value) => value.name == name).firstOrNull ?? normal;

  /// The stable name, and the wire name.
  final String name;

  /// Whether the rule's condition holds: [active] or [acknowledged].
  bool get isRaised => this == active || this == acknowledged;

  /// Whether a person still has to acknowledge it: [active] or [returned].
  /// An [active] rule that asks for no acknowledgement answers true too;
  /// nothing waits on it, and acknowledging it does nothing.
  bool get awaitsAcknowledgement => this == active || this == returned;

  @override
  String toString() => 'RuleState.$name';
}

/// Where every rule of a [RuleBook] stands: a resource of the world, so a
/// save, a rewind and a rollback carry it like any other state.
final class RuleStates {
  /// [states] by rule id; a rule missing from it is [RuleState.normal].
  RuleStates(Map<String, RuleState> states)
    : states = Map<String, RuleState>.unmodifiable(states);

  /// Each rule's state by its id.
  final Map<String, RuleState> states;

  /// The state of [rule], [RuleState.normal] for one never raised.
  RuleState of(String rule) => states[rule] ?? RuleState.normal;

  /// These states with [rule] at [state].
  RuleStates withState(String rule, RuleState state) =>
      RuleStates(<String, RuleState>{...states, rule: state});

  /// How the states are written in a save: `{"<rule id>": "<state>"}`,
  /// leaving out a rule at [RuleState.normal].
  static final ComponentCodec<RuleStates> codec = ComponentCodec<RuleStates>.of(
    id: 'flutter3d.ruleStates',
    encode: (value) => <String, Object?>{
      for (final MapEntry(:key, :value) in value.states.entries)
        if (value != RuleState.normal) key: value.name,
    },
    decode: (context) => switch (context.data) {
      final Map<Object?, Object?> map => RuleStates(<String, RuleState>{
        for (final MapEntry(:key, :value) in map.entries)
          if (key is String && value is String) key: RuleState.byName(value),
      }),
      _ => null,
    },
  );
}

/// What the entity of a rule's probe shows: the most severe of the rules
/// shown on it that is not [RuleState.normal], or a normal one when none
/// is raised.
///
/// **A published component, for a scene binding** (`bindings:`): its codec
/// writes numbers a binding maps to a material's parameters, field to
/// parameter, as `{"color": "emissive", "flash": "emissiveStrength"}`.
/// [color] is the severity's while the rule is shown and black when it is
/// normal; [flash] is 1 while it waits for a person, a half once
/// acknowledged and 0 when normal.
final class RuleIndicator {
  /// The [rule] of [severity], at [state].
  const RuleIndicator({
    required this.rule,
    required this.state,
    required this.severity,
  });

  /// The id of the rule shown.
  final String rule;

  /// Where it stands.
  final RuleState state;

  /// How much it matters.
  final RuleSeverity severity;

  /// Linear red, green and blue: [severity]'s colour while shown, black
  /// when [state] is normal.
  List<double> get color =>
      state == RuleState.normal ? const <double>[0, 0, 0] : severity.color;

  /// How hard the indicator flashes, a fraction: 1 while it waits for a
  /// person, 0.5 once acknowledged, 0 when normal.
  double get flash => switch (state) {
    RuleState.normal => 0,
    RuleState.acknowledged => 0.5,
    _ => 1,
  };

  /// How it is written and published: the rule, its state and severity by
  /// name, and the numbers a binding reads (`color`, `flash`, `raised`,
  /// `rank`).
  static final ComponentCodec<RuleIndicator> codec =
      ComponentCodec<RuleIndicator>.of(
        id: 'flutter3d.ruleIndicator',
        encode: (value) => <String, Object?>{
          'rule': value.rule,
          'state': value.state.name,
          'severity': value.severity.name,
          'color': value.color,
          'flash': value.flash,
          'raised': value.state.isRaised ? 1.0 : 0.0,
          'rank': value.severity.rank.toDouble(),
        },
        decode: (context) => switch (context.data) {
          {
            'rule': final String rule,
            'state': final String state,
            'severity': final String severity,
          } =>
            RuleIndicator(
              rule: rule,
              state: RuleState.byName(state),
              severity: RuleSeverity.byName(severity),
            ),
          _ => null,
        },
      );

  @override
  bool operator ==(Object other) =>
      other is RuleIndicator &&
      other.rule == rule &&
      other.state == state &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(rule, state, severity);

  @override
  String toString() => 'RuleIndicator($rule: ${state.name})';
}

/// A rule was raised: its condition began to hold at this step.
final class RuleTripped extends GameEvent {
  /// [rule] raised, of [severity], saying [message].
  const RuleTripped({
    required this.rule,
    required this.severity,
    required this.message,
    required this.acknowledge,
  });

  /// The name it is declared and published under.
  static const String eventName = 'f3d.rule.tripped';

  /// Its codec: the rule's id, severity by name, message and whether it
  /// waits for a person.
  static final EventCodec<RuleTripped> codec = EventCodec<RuleTripped>.of(
    encode: (e) => <String, Object?>{
      'rule': e.rule,
      'severity': e.severity.name,
      'message': e.message,
      'acknowledge': e.acknowledge,
    },
    decode: (context) => switch (context.data) {
      {
        'rule': final String rule,
        'severity': final String severity,
        'message': final String message,
        'acknowledge': final bool acknowledge,
      } =>
        RuleTripped(
          rule: rule,
          severity: RuleSeverity.byName(severity),
          message: message,
          acknowledge: acknowledge,
        ),
      _ => null,
    },
  );

  /// The id of the rule raised.
  final String rule;

  /// How much it matters.
  final RuleSeverity severity;

  /// What a person reads.
  final String message;

  /// Whether it waits for a person to acknowledge it.
  final bool acknowledge;

  @override
  String get name => eventName;
}

/// A raised rule was lowered: its clearing condition held at this step.
final class RuleCleared extends GameEvent {
  /// [rule] lowered, still [awaitingAcknowledgement] or not.
  const RuleCleared({
    required this.rule,
    required this.awaitingAcknowledgement,
  });

  /// The name it is declared and published under.
  static const String eventName = 'f3d.rule.cleared';

  /// Its codec: the rule's id and whether it still waits for a person.
  static final EventCodec<RuleCleared> codec = EventCodec<RuleCleared>.of(
    encode: (e) => <String, Object?>{
      'rule': e.rule,
      'awaiting': e.awaitingAcknowledgement,
    },
    decode: (context) => switch (context.data) {
      {'rule': final String rule, 'awaiting': final bool awaiting} =>
        RuleCleared(rule: rule, awaitingAcknowledgement: awaiting),
      _ => null,
    },
  );

  /// The id of the rule lowered.
  final String rule;

  /// Whether it is still shown, [RuleState.returned], until somebody
  /// acknowledges it.
  final bool awaitingAcknowledgement;

  @override
  String get name => eventName;
}

/// A person acknowledged a rule, through the step's input.
final class RuleAcknowledged extends GameEvent {
  /// [rule] acknowledged.
  const RuleAcknowledged(this.rule);

  /// The name it is declared and published under.
  static const String eventName = 'f3d.rule.acknowledged';

  /// Its codec: the rule's id.
  static final EventCodec<RuleAcknowledged> codec =
      EventCodec<RuleAcknowledged>.of(
        encode: (e) => <String, Object?>{'rule': e.rule},
        decode: (context) => switch (context.data) {
          {'rule': final String rule} => RuleAcknowledged(rule),
          _ => null,
        },
      );

  /// The id of the rule acknowledged.
  final String rule;

  @override
  String get name => eventName;
}

/// The rules a loop runs (D53): each raised and lowered inside the step,
/// from the readings of the probes it names.
///
/// **In the step, so a replay trips the same rules at the same steps.** A
/// system of the `publish` phase reads the probes as the step leaves them,
/// the readings the loop publishes after it, and moves each rule:
/// [RuleTripped] when its `when` begins to hold, [RuleCleared] when it is
/// lowered, each on the step channel, where a run's event digest folds it
/// in. Where every rule stands is the world's resource [RuleStates], so a
/// rewind puts it back. A rule an input of which read nothing this step
/// stays as it was.
///
/// **An acknowledgement is input.** A person's press becomes
/// [acknowledgement], fed to the loop's input
/// (`InputState.feedExternal`); it is on the tape with its step, and an
/// assimilation moves the rule in the step that takes it, so a replay
/// acknowledges where the person did. [RuleAcknowledged] says so on the
/// bus.
///
/// **Shown on its probe's entity.** Every entity carrying a probe a rule
/// is shown on (`Rule.show`) gets a [RuleIndicator], published, which a
/// scene binding maps to a material's parameters, so the tank turns the
/// colour of its worst rule with no code in the view.
final class RuleBook {
  RuleBook._(this.loop, this.rules, this._registrations);

  /// Runs [rules] in [loop] until [dispose]. Throws an [ArgumentError] for
  /// two rules of one id, and a [NameTakenException] when another book
  /// already runs in [loop].
  factory RuleBook.install(EngineLoop loop, Iterable<Rule> rules) {
    final list = List<Rule>.unmodifiable(rules);
    final ids = <String>{};
    for (final rule in list) {
      if (!ids.add(rule.id)) {
        throw ArgumentError.value(rule.id, 'rules', 'two rules have the id');
      }
    }
    final world = loop.world;
    final components = world.components;
    if (components.codecOf<RuleStates>() == null) {
      components.add<RuleStates>(RuleStates.codec);
    }
    if (components.codecOf<RuleIndicator>() == null) {
      components.add<RuleIndicator>(RuleIndicator.codec, published: true);
    }
    _declare(loop.events);
    world.setResource<RuleStates>(
      RuleStates(<String, RuleState>{...?world.resource<RuleStates>()?.states}),
    );
    final byId = <String, Rule>{for (final rule in list) rule.id: rule};
    return RuleBook._(loop, list, <Registration>[
      loop.addAssimilation(
        '$systemName.acknowledge',
        Assimilation.of((context) {
          for (final input in context.from(acknowledgementSource)) {
            final rule = byId[input.tag];
            if (rule == null) continue;
            final states = context.world.resource<RuleStates>()!;
            final next = switch (states.of(rule.id)) {
              RuleState.active when rule.acknowledge => RuleState.acknowledged,
              RuleState.returned => RuleState.normal,
              _ => null,
            };
            if (next == null) continue;
            context.world.setResource<RuleStates>(
              states.withState(rule.id, next),
            );
            context.publish(RuleAcknowledged(rule.id));
          }
        }),
      ),
      loop.addSystem(
        systemName,
        LoopPhase.publish,
        (context) => _step(context, list, loop.probeSamplers),
      ),
    ]);
  }

  /// The name of the system that moves the rules; its acknowledgement's is
  /// this with `.acknowledge` after it.
  static const String systemName = 'flutter3d.rules';

  /// The source an [acknowledgement] arrives under.
  static const String acknowledgementSource = 'flutter3d.rule.acknowledge';

  /// A person's acknowledgement of [rule], as input: feed it to the loop
  /// (`loop.input.feedExternal`) and the next step takes it.
  static ExternalStateInput acknowledgement(String rule) => ExternalStateInput(
    source: acknowledgementSource,
    value: const <double>[1],
    tag: rule,
  );

  /// The loop the rules run in.
  final EngineLoop loop;

  /// The rules, in the order they were given.
  final List<Rule> rules;

  final List<Registration> _registrations;

  /// Where [rule] stands after the last step.
  RuleState stateOf(String rule) =>
      loop.world.resource<RuleStates>()?.of(rule) ?? RuleState.normal;

  /// Takes the rules out of the loop; their states and indicators stay in
  /// the world as they were.
  void dispose() {
    for (final registration in _registrations.reversed) {
      registration.cancel();
    }
    _registrations.clear();
  }

  static void _declare(EventRegistry events) {
    bool declared(String name) => events.declared.any((d) => d.name == name);
    if (!declared(RuleTripped.eventName)) {
      events.declare<RuleTripped>(
        RuleTripped.eventName,
        description: "A rule's condition began to hold.",
        codec: RuleTripped.codec,
      );
    }
    if (!declared(RuleCleared.eventName)) {
      events.declare<RuleCleared>(
        RuleCleared.eventName,
        description: 'A raised rule was lowered.',
        codec: RuleCleared.codec,
      );
    }
    if (!declared(RuleAcknowledged.eventName)) {
      events.declare<RuleAcknowledged>(
        RuleAcknowledged.eventName,
        description: 'A person acknowledged a rule.',
        codec: RuleAcknowledged.codec,
      );
    }
  }

  static void _step(
    LoopContext context,
    List<Rule> rules,
    ProbeSamplers samplers,
  ) {
    final world = context.world;
    // The readings the loop publishes once this phase is over, read here so
    // the step that crosses a limit is the step that trips the rule.
    final step = context.step + 1;
    final readings = <String, Quantity>{
      for (final reading in readProbes(
        world,
        samplers,
        step: step,
        seconds: step * context.dt,
      ))
        if (reading.value.length == 1)
          reading.probe: Quantity(reading.value.single, reading.unit),
    };
    var states = world.resource<RuleStates>()!;
    for (final rule in rules) {
      final values = <String, Object>{};
      for (final MapEntry(:key, :value) in rule.inputs.entries) {
        final reading = readings[value.probe];
        if (reading == null || !reading.unit.isCompatibleWith(value.unit)) {
          break;
        }
        values[key] = reading;
      }
      if (values.length != rule.inputs.length) continue;
      final now = states.of(rule.id);
      final RuleState? next;
      if (now.isRaised) {
        final lowered = switch (rule.lowers) {
          null => !rule.raises.truth(values),
          final lowers => lowers.truth(values),
        };
        next = !lowered
            ? null
            : now == RuleState.active && rule.acknowledge
            ? RuleState.returned
            : RuleState.normal;
      } else {
        next = rule.raises.truth(values) ? RuleState.active : null;
      }
      if (next == null) continue;
      states = states.withState(rule.id, next);
      context.publish(
        next == RuleState.active
            ? RuleTripped(
                rule: rule.id,
                severity: rule.severity,
                message: rule.message,
                acknowledge: rule.acknowledge,
              )
            : RuleCleared(
                rule: rule.id,
                awaitingAcknowledgement: next == RuleState.returned,
              ),
      );
    }
    if (!identical(states, world.resource<RuleStates>())) {
      world.setResource<RuleStates>(states);
    }
    _show(world, rules, states);
  }

  /// Puts on each probe's entity the worst of the rules shown on it,
  /// touching only the ones whose indicator changed.
  static void _show(SimWorld world, List<Rule> rules, RuleStates states) {
    final probes = <String, Entity>{
      for (final entity in world.query().having<Probe>().entities)
        world.get<Probe>(entity)!.id: entity,
    };
    final shown = <Entity, RuleIndicator>{};
    for (final rule in rules) {
      final entity = probes[rule.shownOn];
      if (entity == null) continue;
      final candidate = RuleIndicator(
        rule: rule.id,
        state: states.of(rule.id),
        severity: rule.severity,
      );
      final held = shown[entity];
      if (held == null || _outranks(candidate, held)) shown[entity] = candidate;
    }
    for (final MapEntry(key: entity, value: indicator) in shown.entries) {
      if (world.get<RuleIndicator>(entity) != indicator) {
        world.set<RuleIndicator>(entity, indicator);
      }
    }
  }

  /// Whether [a] is shown over [b]: shown over normal, then the more
  /// severe, then the one waiting for a person; the earlier rule otherwise.
  static bool _outranks(RuleIndicator a, RuleIndicator b) {
    final aShown = a.state != RuleState.normal;
    final bShown = b.state != RuleState.normal;
    if (aShown != bShown) return aShown;
    if (!aShown) return false;
    if (a.severity.rank != b.severity.rank) {
      return a.severity.rank > b.severity.rank;
    }
    return a.state.awaitsAcknowledgement && !b.state.awaitsAcknowledgement;
  }
}
