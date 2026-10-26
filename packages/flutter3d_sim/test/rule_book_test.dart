/// Rules in the loop: raised and lowered inside the step from the probes'
/// readings, acknowledged through input, replayed at the same steps, and
/// shown on the probe's entity for a scene binding to colour.
///
///     dart test test/rule_book_test.dart
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// The plant's water temperature as the model keeps it, in °C.
final class _Plant {
  const _Plant(this.celsius);

  final double celsius;
}

const String _source = 'plant.water';

ExternalStateInput _reading(double celsius) =>
    ExternalStateInput.quantity(_source, Quantity(celsius, Unit.celsius));

final Rule _warm = Rule(
  id: 'tank.warm',
  inputs: <String, RuleInput>{
    'T': RuleInput(probe: 'tank.water', unit: Unit.celsius),
  },
  when: 'T > 25 [°C]',
  clear: 'T < 24 [°C]',
  message: 'The water is above 25 °C.',
  acknowledge: true,
);

final Rule _hot = Rule(
  id: 'tank.hot',
  inputs: <String, RuleInput>{
    'T': RuleInput(probe: 'tank.water', unit: Unit.kelvin),
  },
  when: 'T > 313.15 [K]',
  severity: RuleSeverity.alarm,
  message: 'The water is above 40 °C.',
);

/// A loop with the plant in it: the water's temperature set from each
/// reading fed, a probe on a body reading it, and [rules] run.
({EngineLoop loop, RuleBook book, Entity tank}) _plant(List<Rule> rules) {
  final loop = EngineLoop(input: InputState())
    ..world.setResource<_Plant>(const _Plant(20));
  loop.probeSamplers.add(
    'test.temperature',
    ProbeSampler.of(
      (sample) =>
          Quantity(sample.world.resource<_Plant>()!.celsius, Unit.celsius),
    ),
  );
  final tank = loop.world.spawn();
  loop.world.set<Probe>(
    tank,
    Probe(id: 'tank.water', quantity: 'test.temperature', unit: Unit.celsius),
  );
  loop.addAssimilation(
    'test.plant',
    Assimilation.of((context) {
      for (final input in context.from(_source)) {
        context.world.setResource<_Plant>(
          _Plant(input.quantity.valueIn(Unit.celsius)),
        );
      }
    }),
  );
  return (loop: loop, book: RuleBook.install(loop, rules), tank: tank);
}

/// Feeds [fed]'s inputs at their steps from now on.
void _feed(EngineLoop loop, Map<int, List<ExternalStateInput>> fed) {
  var step = 0;
  loop.onStepInput((input) {
    (fed[step] ?? const <ExternalStateInput>[]).forEach(input.feedExternal);
    step++;
  });
}

/// Every rule event, as `<step>:<name>:<rule>`, from now on.
List<String> _heard(EngineLoop loop) {
  final heard = <String>[];
  loop.onStepEnd((summary) {
    for (final event in summary.events) {
      final rule = switch (event) {
        RuleTripped(:final rule) => rule,
        RuleCleared(:final rule) => rule,
        RuleAcknowledged(:final rule) => rule,
        _ => null,
      };
      if (rule != null) heard.add('${summary.step}:${event.name}:$rule');
    }
  });
  return heard;
}

void main() {
  test('a rule trips on the step its probe crosses, and clears below its '
      'clearing condition', () {
    final (:loop, :book, tank: _) = _plant(<Rule>[_warm, _hot]);
    final heard = _heard(loop);
    _feed(loop, <int, List<ExternalStateInput>>{
      1: <ExternalStateInput>[_reading(26)],
      // Under the limit, over the clearing condition: still raised.
      // Mutation: lower on `!when` despite `clear`, and step 2 clears.
      2: <ExternalStateInput>[_reading(24.5)],
      3: <ExternalStateInput>[_reading(41)],
      4: <ExternalStateInput>[_reading(23)],
    });
    final states = <RuleState>[];
    for (var i = 0; i < 6; i++) {
      loop.runSteps(1);
      states.add(book.stateOf('tank.warm'));
    }
    expect(states, <RuleState>[
      RuleState.normal,
      RuleState.active,
      RuleState.active,
      RuleState.active,
      // Lowered before anybody acknowledged it: still shown.
      RuleState.returned,
      RuleState.returned,
    ]);
    // The alarm asks for no acknowledgement, and lowers straight to normal.
    expect(book.stateOf('tank.hot'), RuleState.normal);
    expect(heard, <String>[
      '1:f3d.rule.tripped:tank.warm',
      '3:f3d.rule.tripped:tank.hot',
      '4:f3d.rule.cleared:tank.warm',
      '4:f3d.rule.cleared:tank.hot',
    ]);
  });

  test('an acknowledgement is input: it moves the rule in the step that '
      'takes it, and is on the tape', () {
    final (:loop, :book, tank: _) = _plant(<Rule>[_warm]);
    final heard = _heard(loop);
    final recorder = InputTapeRecorder(seed: 0);
    loop.recorders.add(recorder);
    final fed = <int, List<ExternalStateInput>>{
      0: <ExternalStateInput>[_reading(30)],
      2: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
      // Lowered once acknowledged: back to normal, nothing waits.
      4: <ExternalStateInput>[_reading(20)],
      5: <ExternalStateInput>[_reading(30)],
      6: <ExternalStateInput>[_reading(20)],
      // Returned unacknowledged, then acknowledged.
      8: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
      // An acknowledgement of a rule at normal changes nothing.
      9: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
    };
    _feed(loop, fed);
    final states = <RuleState>[];
    for (var i = 0; i < 10; i++) {
      loop.runSteps(1);
      states.add(book.stateOf('tank.warm'));
    }
    expect(states, <RuleState>[
      RuleState.active,
      RuleState.active,
      RuleState.acknowledged,
      RuleState.acknowledged,
      RuleState.normal,
      RuleState.active,
      RuleState.returned,
      RuleState.returned,
      RuleState.normal,
      RuleState.normal,
    ]);
    expect(heard, <String>[
      '0:f3d.rule.tripped:tank.warm',
      '2:f3d.rule.acknowledged:tank.warm',
      '4:f3d.rule.cleared:tank.warm',
      '5:f3d.rule.tripped:tank.warm',
      '6:f3d.rule.cleared:tank.warm',
      '8:f3d.rule.acknowledged:tank.warm',
    ]);
    expect(recorder.tape.frames[2].external, fed[2]);
  });

  test('a replay trips and acknowledges the same rules at the same steps, '
      'with the same event digests', () {
    final live = _plant(<Rule>[_warm, _hot]);
    final heard = _heard(live.loop);
    final digests = <int>[];
    live.loop.onStepEnd((summary) => digests.add(summary.digest));
    final recorder = InputTapeRecorder(seed: 0);
    live.loop.recorders.add(recorder);
    _feed(live.loop, <int, List<ExternalStateInput>>{
      1: <ExternalStateInput>[_reading(45)],
      3: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
      5: <ExternalStateInput>[_reading(10)],
    });
    live.loop.runSteps(8);

    final replay = _plant(<Rule>[_warm, _hot]);
    final replayed = _heard(replay.loop);
    final replayedDigests = <int>[];
    replay.loop.onStepEnd((summary) => replayedDigests.add(summary.digest));
    replay.loop.playback = InputTapePlayback.tape(recorder.tape);
    replay.loop.runSteps(8);

    expect(heard, isNotEmpty);
    expect(replayed, heard);
    expect(replayedDigests, digests);
    expect(replay.loop.digest(), live.loop.digest());
  });

  test('a rewind puts every rule back where it stood', () {
    final (:loop, :book, tank: _) = _plant(<Rule>[_warm]);
    _feed(loop, <int, List<ExternalStateInput>>{
      0: <ExternalStateInput>[_reading(30)],
      2: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
    });
    loop.runSteps(1);
    final at1 = loop.capture();
    loop.runSteps(3);
    expect(book.stateOf('tank.warm'), RuleState.acknowledged);
    // Mutation: register `RuleStates` without its codec, and the rewind
    // leaves it acknowledged.
    loop.rewindTo(1, state: at1);
    expect(book.stateOf('tank.warm'), RuleState.active);
  });

  group('the probe\'s entity shows its worst rule', () {
    test('as a published component a binding maps to a material', () {
      final (:loop, book: _, :tank) = _plant(<Rule>[_warm, _hot]);
      _feed(loop, <int, List<ExternalStateInput>>{
        1: <ExternalStateInput>[_reading(30)],
        2: <ExternalStateInput>[_reading(45)],
        3: <ExternalStateInput>[_reading(20)],
      });
      const binding = SceneBindingSpec(
        component: 'flutter3d.ruleIndicator',
        nodeKind: 'f3d.mesh',
        parameters: <String, String>{
          'color': 'emissive',
          'flash': 'emissiveStrength',
        },
      );
      final shown = <Map<String, Object?>>[];
      loop.onPublished((state) {
        final fields =
            state.components[binding.component]![tank]!
                as Map<Object?, Object?>;
        shown.add(<String, Object?>{
          for (final field in binding.parameters.keys) field: fields[field],
          'rule': fields['rule'],
        });
      });
      loop.runSteps(4);
      expect(shown, <Map<String, Object?>>[
        <String, Object?>{
          'color': <double>[0, 0, 0],
          'flash': 0.0,
          'rule': 'tank.warm',
        },
        <String, Object?>{
          'color': RuleSeverity.warning.color,
          'flash': 1.0,
          'rule': 'tank.warm',
        },
        // The alarm outranks the warning while both are raised.
        <String, Object?>{
          'color': RuleSeverity.alarm.color,
          'flash': 1.0,
          'rule': 'tank.hot',
        },
        // The alarm is lowered; the warning still waits for a person.
        <String, Object?>{
          'color': RuleSeverity.warning.color,
          'flash': 1.0,
          'rule': 'tank.warm',
        },
      ]);
    });

    test('and reads back through its codec', () {
      final (:loop, book: _, :tank) = _plant(<Rule>[_warm]);
      _feed(loop, <int, List<ExternalStateInput>>{
        0: <ExternalStateInput>[_reading(30)],
        1: <ExternalStateInput>[RuleBook.acknowledgement('tank.warm')],
      });
      loop.runSteps(2);
      final indicator = loop.published.read(RuleIndicator.codec, tank);
      expect(
        indicator,
        const RuleIndicator(
          rule: 'tank.warm',
          state: RuleState.acknowledged,
          severity: RuleSeverity.warning,
        ),
      );
      expect(indicator!.flash, 0.5);
    });
  });

  test('a rule an input of which read nothing stays as it was', () {
    final unread = Rule(
      id: 'pump.dry',
      inputs: <String, RuleInput>{
        'T': RuleInput(probe: 'tank.water', unit: Unit.celsius),
        'p': RuleInput(probe: 'pump.pressure', unit: Unit.pascal),
      },
      when: 'T > 0 [°C] && p < 1 [Pa]',
      message: 'The pump runs dry.',
    );
    final (:loop, :book, tank: _) = _plant(<Rule>[unread]);
    loop.runSteps(3);
    expect(book.stateOf('pump.dry'), RuleState.normal);
  });

  test('a second book in one loop is refused, and a disposed book stops', () {
    final (:loop, :book, tank: _) = _plant(<Rule>[_warm]);
    expect(
      () => RuleBook.install(loop, <Rule>[_hot]),
      throwsA(isA<NameTakenException>()),
    );
    book.dispose();
    _feed(loop, <int, List<ExternalStateInput>>{
      0: <ExternalStateInput>[_reading(30)],
    });
    loop.runSteps(2);
    expect(book.stateOf('tank.warm'), RuleState.normal);
  });
}
