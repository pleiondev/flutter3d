/// `f3d.rule`: conditions over probe readings that a twin or a laboratory
/// raises, with a severity, a message and whether a person must
/// acknowledge them.
library;

import 'dart:convert';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';

/// The `f3d.rule` version this build writes and the newest it reads.
const int ruleVersion = 1;

/// `f3d.rule` in the format registry: the id CONTRACTS reserved in rc.1,
/// filled.
const FormatSpec ruleFormat = FormatSpec(
  id: 'f3d.rule',
  version: ruleVersion,
  suffixes: <String>['.f3d.rule'],
  fixture: 'test/fixtures/v<N>/tank.f3d.rule',
);

/// How much a tripped [Rule] matters: what a panel sorts by and what a
/// bound node is coloured with.
///
/// **An open set**, a class with constants as `BindingInterpolation` is, so
/// a level a later minor adds breaks no `switch`. A severity this build
/// does not know is kept by its [name] and ranks as [alarm], so a later
/// build's level is neither lost on a save nor quietly made mild.
final class RuleSeverity {
  const RuleSeverity._(this.name, this.rank, this.color);

  /// Worth knowing; nothing to do.
  static const RuleSeverity info = RuleSeverity._('info', 0, <double>[
    0.1,
    0.35,
    1.0,
  ]);

  /// Something drifts towards a limit; look soon.
  static const RuleSeverity warning = RuleSeverity._('warning', 1, <double>[
    1.0,
    0.6,
    0.0,
  ]);

  /// A limit is crossed; act.
  static const RuleSeverity alarm = RuleSeverity._('alarm', 2, <double>[
    1.0,
    0.2,
    0.0,
  ]);

  /// Harm follows unless somebody acts now.
  static const RuleSeverity critical = RuleSeverity._('critical', 3, <double>[
    1.0,
    0.0,
    0.05,
  ]);

  /// Every severity this build knows, mildest first.
  static const List<RuleSeverity> values = <RuleSeverity>[
    info,
    warning,
    alarm,
    critical,
  ];

  /// The severity called [name]: one of [values], or a later build's kept
  /// by name with [alarm]'s rank and colour.
  static RuleSeverity byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return RuleSeverity._(name, alarm.rank, alarm.color);
  }

  /// The stable name, and the wire name.
  final String name;

  /// Its place among [values], from 0 for [info]: the larger outranks.
  final int rank;

  /// What a node showing it is tinted with, as linear red, green and blue
  /// from 0 to 1: what `RuleIndicator.color` carries while it is raised.
  final List<double> color;

  @override
  bool operator ==(Object other) => other is RuleSeverity && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'RuleSeverity.$name';
}

/// A name a [Rule]'s conditions read, bound to a probe: the reading of
/// [probe], as a quantity measuring what [unit] does.
final class RuleInput {
  /// Throws an [ArgumentError] for an empty [probe].
  RuleInput({required this.probe, required this.unit}) {
    if (probe.isEmpty) throw ArgumentError.value(probe, 'probe', 'empty');
  }

  /// The id of the probe read: `Probe.id`.
  final String probe;

  /// The unit the condition reads it in. A reading in any unit of the same
  /// dimension is converted; one of another dimension never satisfies the
  /// rule and is not read.
  final Unit unit;

  /// The input as a `.f3d.rule` file writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'probe': probe,
    'unit': unit.toJson(),
  };
}

/// A condition over probe readings and what it means when it holds (D53).
///
/// **Two expressions of the language in `flutter3d_foundation`.** [when]
/// raises the rule, and [clear], when given, lowers it again; without one,
/// the rule lowers as soon as [when] stops holding. A [clear] a little
/// below [when] (`T > 80 [°C]`, `T < 78 [°C]`) keeps a reading that hovers
/// at the limit from raising it every other step.
///
/// **Read in [inputs]' units, and checked when read.** Each input is a
/// scalar measuring what its unit does, so `T > 3 [m]` for a temperature,
/// or a condition that is not true or false, is refused when the document
/// opens rather than when the plant gets hot.
final class Rule {
  /// Throws an [ArgumentError] for an empty [id] or [message], for no
  /// [inputs], or for a condition that does not read as a truth value in
  /// [inputs]' scope (an [ExpressionSyntaxException] says which, and
  /// where).
  Rule({
    required this.id,
    required Map<String, RuleInput> inputs,
    required this.when,
    this.clear,
    this.severity = RuleSeverity.warning,
    required this.message,
    this.acknowledge = false,
    this.show,
    Map<String, Object?> unknown = const <String, Object?>{},
  }) : inputs = Map<String, RuleInput>.unmodifiable(inputs),
       unknown = Map<String, Object?>.unmodifiable(unknown),
       raises = _condition(when, 'when', inputs),
       lowers = clear == null ? null : _condition(clear, 'clear', inputs) {
    if (id.isEmpty) throw ArgumentError.value(id, 'id', 'empty');
    if (message.isEmpty) {
      throw ArgumentError.value(message, 'message', 'empty');
    }
    if (show case final String probe
        when !inputs.values.any((input) => input.probe == probe)) {
      throw ArgumentError.value(probe, 'show', 'is not a probe it reads');
    }
  }

  /// Reads one entry of a document's `rules`. Throws a
  /// [DocumentFormatException] naming what is wrong.
  factory Rule.fromJson(Map<String, Object?> json) {
    Never wrong(String what) => throw DocumentFormatException(what);
    final id = switch (json['id']) {
      final String value when value.isNotEmpty => value,
      _ => wrong('a rule names no "id"'),
    };
    final what = 'rule "$id"';
    String text(String key) => switch (json[key]) {
      final String value when value.isNotEmpty => value,
      _ => wrong('$what has no "$key"'),
    };
    String? optionalText(String key) => switch (json[key]) {
      null => null,
      final String value when value.isNotEmpty => value,
      _ => wrong('$what has a "$key" that is not text'),
    };
    RuleInput input(Object? name, Object? written) => switch (written) {
      {'probe': final String probe, 'unit': final Object unit}
          when probe.isNotEmpty =>
        RuleInput(probe: probe, unit: Unit.fromJson(unit)),
      _ => wrong('$what: the input "$name" is not a probe and a unit'),
    };
    final inputs = switch (json['inputs']) {
      final Map<Object?, Object?> map when map.isNotEmpty =>
        <String, RuleInput>{
          for (final MapEntry(:key, :value) in map.entries)
            '$key': input(key, value),
        },
      _ => wrong('$what has no "inputs" naming a probe'),
    };
    final acknowledge = switch (json['acknowledge']) {
      null => false,
      final bool value => value,
      _ => wrong('$what has an "acknowledge" that is not true or false'),
    };
    try {
      return Rule(
        id: id,
        inputs: inputs,
        when: text('when'),
        clear: optionalText('clear'),
        severity: switch (optionalText('severity')) {
          null => RuleSeverity.warning,
          final String name => RuleSeverity.byName(name),
        },
        message: text('message'),
        acknowledge: acknowledge,
        show: optionalText('show'),
        unknown: FormatDocument.nestedUnknownIn(json, known: _known),
      );
    } on ExpressionSyntaxException catch (error) {
      wrong('$what has a condition that does not read: $error');
    } on ArgumentError catch (error) {
      wrong('$what: ${error.name} "${error.invalidValue}" ${error.message}');
    }
  }

  /// Its id, unique among the rules a loop runs: what its events and its
  /// acknowledgement name.
  final String id;

  /// The names the conditions read, each bound to a probe.
  final Map<String, RuleInput> inputs;

  /// The condition that raises it, as written: `T > 80 [°C]`.
  final String when;

  /// The condition that lowers it once raised, as written, or null for
  /// "when [when] stops holding".
  final String? clear;

  /// How much it matters.
  final RuleSeverity severity;

  /// What a person reads when it is raised.
  final String message;

  /// Whether a person must acknowledge it: if so it stays shown, once
  /// lowered, until somebody has.
  final bool acknowledge;

  /// The probe whose entity shows the rule's state (`RuleIndicator`), or
  /// null for the probe of its first input.
  final String? show;

  /// Keys this build does not know, kept as they were read.
  final Map<String, Object?> unknown;

  /// [when], compiled.
  final CompiledExpression raises;

  /// [clear], compiled, or null.
  final CompiledExpression? lowers;

  /// The probe whose entity shows the rule: [show], or the first input's.
  String get shownOn => show ?? inputs.values.first.probe;

  /// The scope its conditions read in: each input as a quantity of its
  /// unit's dimension.
  ExpressionScope get scope => _scopeOf(inputs);

  static ExpressionScope _scopeOf(Map<String, RuleInput> inputs) =>
      ExpressionScope.quantities(<String, Unit>{
        for (final MapEntry(:key, :value) in inputs.entries) key: value.unit,
      });

  static CompiledExpression _condition(
    String text,
    String what,
    Map<String, RuleInput> inputs,
  ) {
    if (inputs.isEmpty) throw ArgumentError.value(inputs, 'inputs', 'none');
    final expression = parseExpression(text, scope: _scopeOf(inputs));
    if (!expression.type.isBoolean) {
      throw ArgumentError.value(
        text,
        what,
        'is a ${expression.type}, not true or false',
      );
    }
    return CompiledExpression(expression);
  }

  static const Set<String> _known = <String>{
    'id',
    'inputs',
    'when',
    'clear',
    'severity',
    'message',
    'acknowledge',
    'show',
  };

  /// The rule as a `.f3d.rule` file writes it, leaving out what is at its
  /// default.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'id': id,
    'inputs': <String, Object?>{
      for (final MapEntry(:key, :value) in inputs.entries) key: value.toJson(),
    },
    'when': when,
    'clear': ?clear,
    'severity': severity.name,
    'message': message,
    if (acknowledge) 'acknowledge': true,
    'show': ?show,
  }, unknown);

  @override
  String toString() => 'Rule($id: $when)';
}

/// A `.f3d.rule` file: the rules one twin or one laboratory runs.
///
/// **A rule's conditions are checked as it is read**, their units included,
/// and two rules of one id are refused: a typo is found when the file
/// opens, not when the plant reaches the limit. Keys this build does not
/// know are kept, at the top and in each rule.
final class RuleDocument extends FormatDocument {
  /// Throws an [ArgumentError] for an empty [name] or two rules of one id.
  RuleDocument({
    required this.name,
    this.title,
    List<Rule> rules = const <Rule>[],
    super.unknown,
  }) : rules = List<Rule>.unmodifiable(rules) {
    if (name.isEmpty) throw ArgumentError.value(name, 'name', 'empty');
    final seen = <String>{};
    for (final rule in rules) {
      if (!seen.add(rule.id)) {
        throw ArgumentError.value(rule.id, 'rules', 'two rules have the id');
      }
    }
  }

  /// Reads a document, lifted from any earlier version, or throws a
  /// [DocumentFormatException] saying what is wrong.
  factory RuleDocument.fromJson(Map<String, Object?> json) {
    final document = ruleFormat.read(json, refuse: DocumentFormatException.new);
    Never wrong(String what) => throw DocumentFormatException(what);
    final name = switch (document['name']) {
      final String value when value.isNotEmpty => value,
      _ => wrong('a rule document names no "name"'),
    };
    final rules = switch (document['rules']) {
      null => const <Rule>[],
      final List<Object?> list => <Rule>[
        for (final entry in list)
          entry is Map
              ? Rule.fromJson(entry.cast<String, Object?>())
              : wrong('rule document "$name" has a rule that is not an object'),
      ],
      _ => wrong('rule document "$name" has "rules" that are not a list'),
    };
    try {
      return RuleDocument(
        name: name,
        title: switch (document['title']) {
          null => null,
          final String title => title,
          _ => wrong('rule document "$name" has a "title" that is not text'),
        },
        rules: rules,
        unknown: FormatDocument.unknownIn(
          document,
          known: _known,
          spec: ruleFormat,
        ),
      );
    } on ArgumentError catch (error) {
      wrong('rule document "$name": ${error.message} "${error.invalidValue}"');
    }
  }

  /// Reads [text], a whole `.f3d.rule` file.
  factory RuleDocument.parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DocumentFormatException(
          'a rule document is not JSON: ${error.message}',
        ),
        stackTrace,
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const DocumentFormatException('a rule document is a JSON object');
    }
    return RuleDocument.fromJson(decoded);
  }

  static const Set<String> _known = <String>{'name', 'title', 'rules'};

  @override
  FormatSpec get spec => ruleFormat;

  /// What the rules are called, as a file names them (`tank`).
  final String name;

  /// What a person reads them as, or null.
  final String? title;

  /// The rules, in the order a panel lists them.
  final List<Rule> rules;

  /// The rule called [id], or null.
  Rule? rule(String id) => rules.where((rule) => rule.id == id).firstOrNull;

  /// The document as a `.f3d.rule` file writes it.
  Map<String, Object?> toJson() => write(<String, Object?>{
    'name': name,
    'title': ?title,
    'rules': <Object?>[for (final rule in rules) rule.toJson()],
  });

  /// [toJson] as text, indented the way the fixtures are written.
  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}
