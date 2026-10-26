/// `f3d.rule`: the rule document read, checked as it is read, and written
/// back with what this build does not know.
///
///     dart test test/rule_document_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

Map<String, Object?> _rule(Map<String, Object?> fields) => <String, Object?>{
  'id': 'tank.warm',
  'inputs': <String, Object?>{
    'T': <String, Object?>{'probe': 'tank.water', 'unit': '°C'},
  },
  'when': 'T > 25 [°C]',
  'message': 'Warm.',
  ...fields,
};

Map<String, Object?> _document(List<Object?> rules) => <String, Object?>{
  'format': 'f3d.rule',
  'version': 1,
  'name': 'tank',
  'rules': rules,
};

Matcher _refusedWith(String text) => throwsA(
  isA<DocumentFormatException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  // The fixture is a file on disk, which a browser run of this package
  // cannot open; the rest of the file reads and writes in memory and runs
  // in both.
  group('the v1 fixture', testOn: 'vm', () {
    late final Map<String, Object?> json =
        jsonDecode(File('test/fixtures/v1/tank.f3d.rule').readAsStringSync())
            as Map<String, Object?>;

    test('reads, with every field of every rule', () {
      final document = RuleDocument.fromJson(json);
      expect(document.name, 'tank');
      expect(document.title, 'The tank on the site');
      expect(document.rules.map((r) => r.id), <String>[
        'tank.warm',
        'tank.freezing',
      ]);
      final warm = document.rule('tank.warm')!;
      expect(warm.inputs['T']!.probe, 'tank.water');
      expect(warm.inputs['T']!.unit, Unit.celsius);
      expect(warm.clear, 'T < 24 [°C]');
      expect(warm.severity, RuleSeverity.warning);
      expect(warm.acknowledge, isTrue);
      expect(warm.shownOn, 'tank.water');
      final freezing = document.rule('tank.freezing')!;
      expect(freezing.severity, RuleSeverity.alarm);
      expect(freezing.acknowledge, isFalse);
      expect(freezing.clear, isNull);
    });

    test('is written back as it was read, unknown keys included', () {
      // Mutation: drop `unknown` from `write` or `writeNested`, and
      // `dashboard` or `panel` is lost on a save.
      expect(RuleDocument.fromJson(json).toJson(), json);
    });

    test('is in the formats the simulation registers', () {
      expect(simFormats, contains(ruleFormat));
      expect(ruleFormat.id, 'f3d.rule');
      expect(ruleFormat.suffixes, <String>['.f3d.rule']);
    });
  });

  test('a condition is evaluated in its inputs\' units', () {
    final rule = Rule.fromJson(_rule(const <String, Object?>{}));
    expect(
      rule.raises.truth(<String, Object>{'T': Quantity(26, Unit.celsius)}),
      isTrue,
    );
    expect(
      rule.raises.truth(<String, Object>{'T': Quantity(298, Unit.kelvin)}),
      isFalse,
    );
  });

  group('is refused when read', () {
    test('a condition comparing a temperature with a length', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(<String, Object?>{'when': 'T > 3 [m]'}),
          ]),
        ),
        _refusedWith('rule "tank.warm" has a condition that does not read'),
      );
    });

    test('a condition that is not true or false', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(<String, Object?>{'when': 'T * 2'}),
          ]),
        ),
        _refusedWith('not true or false'),
      );
    });

    test('a clearing condition naming what no input binds', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(<String, Object?>{'clear': 'p < 1 [Pa]'}),
          ]),
        ),
        _refusedWith('does not read'),
      );
    });

    test('an input without a unit', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(<String, Object?>{
              'inputs': <String, Object?>{
                'T': <String, Object?>{'probe': 'tank.water'},
              },
            }),
          ]),
        ),
        _refusedWith('the input "T" is not a probe and a unit'),
      );
    });

    test('two rules of one id', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(const <String, Object?>{}),
            _rule(const <String, Object?>{}),
          ]),
        ),
        _refusedWith('tank.warm'),
      );
    });

    test('a rule shown on a probe it does not read', () {
      expect(
        () => RuleDocument.fromJson(
          _document(<Object?>[
            _rule(<String, Object?>{'show': 'site.air'}),
          ]),
        ),
        _refusedWith('site.air'),
      );
    });

    test('a document from a later version', () {
      expect(
        () => RuleDocument.fromJson(<String, Object?>{
          ..._document(const <Object?>[]),
          'version': ruleVersion + 1,
        }),
        throwsA(isA<DocumentFormatException>()),
      );
    });
  });

  test('a severity a later build added is kept by name and ranks as an '
      'alarm', () {
    final rule = Rule.fromJson(_rule(<String, Object?>{'severity': 'urgent'}));
    expect(rule.severity.name, 'urgent');
    expect(rule.severity.rank, RuleSeverity.alarm.rank);
    expect(rule.toJson()['severity'], 'urgent');
  });
}
