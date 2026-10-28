/// A lesson that watches and asks: rules over a probe's reading that raise a
/// warning inside the step and wait for the student to acknowledge it, and
/// the lesson's checked questions, with their attempts remembered.
///
/// Quoted by `lesson_assessment.md` and shown whole in the Source tab.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_education/experiment.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        EngineLoop,
        EntityDef,
        InputState,
        ProbeSampler,
        RuleBook,
        RuleDocument,
        RuleIndicator,
        RuleState;

// #region rules
/// Two rules over the beaker's thermometer, as a `.f3d.rule` file. The
/// conditions are checked, units and all, when the file is read. The warning
/// waits for a person to acknowledge it; the alarm does not.
const String beakerRules = '''
{
  "format": "f3d.rule",
  "version": 1,
  "name": "beaker",
  "title": "The beaker on the hot plate",
  "rules": [
    {
      "id": "beaker.warm",
      "inputs": {"T": {"probe": "beaker.water", "unit": "°C"}},
      "when": "T > 40 [°C]",
      "clear": "T < 38 [°C]",
      "severity": "warning",
      "message": "The water is above 40 °C.",
      "acknowledge": true
    },
    {
      "id": "beaker.hot",
      "inputs": {"T": {"probe": "beaker.water", "unit": "°C"}},
      "when": "T > 75 [°C]",
      "severity": "alarm",
      "message": "The water is above 75 °C."
    }
  ]
}
''';
// #endregion rules

// #region questions
/// The lesson's steps, as a level holds them: each `edu_step` that asks
/// something carries the question under `check`.
List<EntityDef> lessonSteps() => <EntityDef>[
  EntityDef(type: 'edu_step', name: 'intro'),
  EntityDef(
    type: 'edu_step',
    name: 'trip',
    properties: <String, Object?>{
      'check': <String, Object?>{
        'question': 'At what temperature does the warning go up?',
        'answers': <Object?>['40 °C', '40'],
        'attempts': 2,
      },
    },
  ),
  EntityDef(
    type: 'edu_step',
    name: 'acknowledged',
    properties: <String, Object?>{
      'check': <String, Object?>{
        'question': 'Acknowledged and still hot: what state is the warning in?',
        'answers': <Object?>['acknowledged'],
      },
    },
  ),
];
// #endregion questions

/// The water's temperature in °C, as the page's model of the hot plate
/// keeps it: what the probe reads.
final class _Beaker {
  const _Beaker(this.celsius);

  final double celsius;
}

/// Where the hot plate's reading comes in from.
const String _plate = 'lab.plate';

/// The `lesson-assessment` page: a beaker of water on a hot plate, a lamp
/// over it coloured by the rules, and two questions in the panel. Its check
/// trips the warning, acknowledges it and answers the questions, on a loop
/// of its own.
final class LessonAssessmentDemo extends ShowcaseDemo {
  late final RuleDocument _rules;
  late final EngineLoop _loop;
  late final RuleBook _book;
  late final Entity _thermometer;
  late final CheckSession _session;
  late final MeshNode _water;
  late final MeshNode _lamp;
  final List<ExternalStateInput> _pending = <ExternalStateInput>[];
  final List<CheckAttempt> _answers = <CheckAttempt>[];

  /// How hard the hot plate heats, nought to one. The "Hot plate" slider
  /// writes it.
  double power = 0.7;

  /// The water's temperature, °C.
  @visibleForTesting
  double celsius = 20.0;

  /// Where the warning stands, for a test.
  @visibleForTesting
  RuleState get warning => _book.stateOf('beaker.warm');

  /// The session, for a test.
  @visibleForTesting
  CheckSession get session => _session;

  /// What the lamp shows, for a test.
  @visibleForTesting
  RuleIndicator? get indicator => _loop.world.get<RuleIndicator>(_thermometer);

  static const List<String> _tripOptions = <String>[
    'not answered',
    '25 °C',
    '40 °C',
    '75 °C',
  ];
  static const List<String> _stateOptions = <String>[
    'not answered',
    'active',
    'acknowledged',
    'normal',
  ];
  int _tripChoice = 0;
  int _stateChoice = 0;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 3.2
      ..pitch = 0.35
      ..yaw = 0.5;
    context.orbit.target.setValues(0.0, 0.5, 0.0);
  }

  @override
  Scene build(DemoContext context) {
    // #region loop
    // The loop the lesson runs in. A sampler turns the beaker's state into
    // a reading, a probe on an entity names it, and the hot plate's reading
    // is fed in as input each step, so a replay heats the same water.
    _loop = EngineLoop(input: InputState())
      ..world.setResource<_Beaker>(const _Beaker(20));
    _loop.probeSamplers.add(
      'lab.temperature',
      ProbeSampler.of(
        (sample) =>
            Quantity(sample.world.resource<_Beaker>()!.celsius, Unit.celsius),
      ),
    );
    _thermometer = _loop.world.spawn();
    _loop.world.set<Probe>(
      _thermometer,
      Probe(
        id: 'beaker.water',
        quantity: 'lab.temperature',
        unit: Unit.celsius,
      ),
    );
    _loop.addAssimilation(
      'lab.plate',
      Assimilation.of((context) {
        for (final input in context.from(_plate)) {
          context.world.setResource<_Beaker>(
            _Beaker(input.quantity.valueIn(Unit.celsius)),
          );
        }
      }),
    );
    _loop.onStepInput((input) {
      _pending.forEach(input.feedExternal);
      _pending.clear();
    });
    // #endregion loop

    // #region install
    // The rules run in the step's publish phase. Each change of state is an
    // event on the step channel, and the worst rule shown on the probe's
    // entity is published there as a `RuleIndicator`.
    _rules = RuleDocument.parse(beakerRules);
    _book = RuleBook.install(_loop, _rules.rules);
    // #endregion install

    // #region session
    // The session belongs to the lesson, not to the step on screen, so a
    // student who comes back to a question finds their attempts spent.
    _session = CheckSession.forLesson(lessonSteps());
    _session.onAnswer(_answers.add);
    // #endregion session

    final DeviceMesh box = DeviceMesh.upload(
      context.device,
      CuboidShape(size: Vector3.all(1.0)).build(),
    );
    _water =
        MeshNode(
            box,
            RenderMaterial(
              name: 'water',
              baseColor: LinearColor.fromSrgb(0.3, 0.5, 0.9, 1.0),
            ),
            name: 'water',
          )
          ..setScale(0.5, 0.5, 0.5)
          ..setPosition(0.0, 0.35, 0.0);
    _lamp = MeshNode(
      DeviceMesh.upload(
        context.device,
        const SphereShape(radius: 0.12, segments: 20, rings: 10).build(),
      ),
      RenderMaterial(
        name: 'lamp',
        baseColor: LinearColor.fromSrgb(0.2, 0.2, 0.2, 1.0),
      ),
      name: 'lamp',
    )..setPosition(0.0, 1.05, 0.0);
    final Scene scene = Scene()
      ..ambientIntensity = 0.35 * LightNode.legacyUnit
      ..add(_water)
      ..add(_lamp)
      ..add(
        MeshNode(
            box,
            RenderMaterial(
              name: 'plate',
              baseColor: LinearColor.fromSrgb(0.25, 0.25, 0.28, 1.0),
            ),
            name: 'plate',
          )
          ..setScale(0.9, 0.1, 0.9)
          ..setPosition(0.0, 0.05, 0.0),
      )
      ..add(
        LightNode(name: 'sun', intensity: 2.5 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.3, -0.7, -0.4)),
      );
    _show();
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region heat
    // The page's own hot plate: it heats towards a temperature set by the
    // power and loses heat to the room, three times faster than life so the
    // rule trips while you watch. The reading goes in as input.
    final double toward = 20.0 + 60.0 * power;
    celsius += (toward - celsius) * 0.3 * dt;
    _pending.add(
      ExternalStateInput.quantity(_plate, Quantity(celsius, Unit.celsius)),
    );
    _loop.runSteps(1);
    // #endregion heat
    _show();
  }

  void _show() {
    // #region lamp
    // The lamp is the indicator: the severity's colour while a rule is up,
    // dim when everything is normal, and fainter once acknowledged.
    final RuleIndicator? shown = indicator;
    final List<double> c = shown?.color ?? const <double>[0, 0, 0];
    final double flash = shown?.flash ?? 0.0;
    _lamp.material.baseColor = LinearColor(
      0.05 + c[0] * (0.4 + 0.6 * flash),
      0.05 + c[1] * (0.4 + 0.6 * flash),
      0.05 + c[2] * (0.4 + 0.6 * flash),
    );
    // #endregion lamp
    final double warm = ((celsius - 20.0) / 60.0).clamp(0.0, 1.0);
    _water.material.baseColor = LinearColor.fromSrgb(
      0.3 + 0.6 * warm,
      0.5 - 0.2 * warm,
      0.9 - 0.6 * warm,
      1.0,
    );
  }

  /// Takes [response] as the next answer to [id], unless it is settled.
  void _answer(String id, String response) {
    if (_session.outcomeOf(id).isSettled) return;
    _session.answer(id, response);
  }

  String _status(String id) => switch (_session.outcomeOf(id)) {
    CheckOutcome.correct => 'right',
    CheckOutcome.revealed => 'answer: ${_session.question(id)!.answers.first}',
    _ when _session.remaining(id) == 1 => 'last try',
    _ => '${_session.remaining(id)} tries left',
  };

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Hot plate',
      min: 0.0,
      max: 1.0,
      value: () => power,
      onChanged: (double v) => power = v,
      format: (double v) => '${celsius.toStringAsFixed(1)} °C',
    ),
    ToggleControl(
      // #region acknowledge
      // An acknowledgement is input, so it is on the tape and moves the
      // rule in the step that takes it.
      'Acknowledge the warning (${warning.name})',
      value: () => warning == RuleState.acknowledged,
      onChanged: (bool v) {
        if (v) _pending.add(RuleBook.acknowledgement('beaker.warm'));
      },
      // #endregion acknowledge
    ),
    ChoiceControl(
      'When does the warning go up? (${_status('trip')})',
      options: _tripOptions,
      index: () => _tripChoice,
      onChanged: (int i) {
        _tripChoice = i;
        if (i > 0) _answer('trip', _tripOptions[i]);
      },
    ),
    ChoiceControl(
      'Acknowledged and hot, it is... (${_status('acknowledged')})',
      options: _stateOptions,
      index: () => _stateChoice,
      onChanged: (int i) {
        _stateChoice = i;
        if (i > 0) _answer('acknowledged', _stateOptions[i]);
      },
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('nothing reached the frame');
    if (warning != RuleState.normal || _rules.rules.length != 2) {
      throw StateError('the beaker started with $warning');
    }
    // #region check
    // A loop of its own, fed by hand: 45 °C trips the warning in that step,
    // and the acknowledgement fed two steps later moves it on.
    final EngineLoop loop = EngineLoop(input: InputState())
      ..world.setResource<_Beaker>(const _Beaker(20));
    loop.probeSamplers.add(
      'lab.temperature',
      ProbeSampler.of(
        (sample) =>
            Quantity(sample.world.resource<_Beaker>()!.celsius, Unit.celsius),
      ),
    );
    final Entity probe = loop.world.spawn();
    loop.world.set<Probe>(
      probe,
      Probe(
        id: 'beaker.water',
        quantity: 'lab.temperature',
        unit: Unit.celsius,
      ),
    );
    loop.addAssimilation(
      'lab.plate',
      Assimilation.of((context) {
        for (final input in context.from(_plate)) {
          context.world.setResource<_Beaker>(
            _Beaker(input.quantity.valueIn(Unit.celsius)),
          );
        }
      }),
    );
    final Map<int, ExternalStateInput> fed = <int, ExternalStateInput>{
      0: ExternalStateInput.quantity(_plate, Quantity(45, Unit.celsius)),
      2: RuleBook.acknowledgement('beaker.warm'),
    };
    var step = 0;
    loop.onStepInput((input) {
      if (fed[step] case final ExternalStateInput i) input.feedExternal(i);
      step++;
    });
    final RuleBook book = RuleBook.install(loop, _rules.rules);
    loop.runSteps(1);
    final RuleIndicator? lit = loop.world.get<RuleIndicator>(probe);
    if (book.stateOf('beaker.warm') != RuleState.active ||
        lit == null ||
        lit.flash != 1) {
      throw StateError('45 °C did not raise the warning');
    }
    loop.runSteps(2);
    if (book.stateOf('beaker.warm') != RuleState.acknowledged) {
      throw StateError('the acknowledgement did not reach the rule');
    }

    // A wrong answer spends an attempt; the right one, in any case, settles
    // the question.
    final CheckSession session = CheckSession.forLesson(lessonSteps());
    if (session.questions.keys.join(',') != 'trip,acknowledged' ||
        session.answer('trip', '25 °C').outcome != CheckOutcome.asking ||
        session.remaining('trip') != 1 ||
        session.answer('trip', ' 40 °c ').outcome != CheckOutcome.correct) {
      throw StateError('the questions were not asked as written');
    }
    // #endregion check
  }
}
