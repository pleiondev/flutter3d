/// A lesson in a headset: the planets of the inner solar system around the
/// learner, a panel of crisp text beside them, and the trigger to go on.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

/// One step of the lesson: what the panel says, and which body it is about.
final class LessonStep {
  /// A step about the body called [focus].
  const LessonStep(this.title, this.text, this.focus);

  /// The panel's heading.
  final String title;

  /// The panel's paragraph.
  final String text;

  /// The body named by the step, which is drawn larger while it is shown.
  final String focus;
}

/// The steps, in order.
const List<LessonStep> innerPlanets = <LessonStep>[
  LessonStep(
    'The Sun',
    'Everything you see turns around it. Pull the trigger to go on.',
    'sun',
  ),
  LessonStep(
    'Mercury',
    'The closest planet: a year there is 88 days long.',
    'mercury',
  ),
  LessonStep('Venus', 'Thick clouds keep it hotter than Mercury.', 'venus'),
  LessonStep('Earth', 'The only planet we know to carry life.', 'earth'),
  LessonStep('Mars', 'Red from the iron in its dust.', 'mars'),
];

/// The lesson's state: the scene's bodies, the step shown, the panel.
final class HeadsetLesson {
  /// The lesson over [steps].
  HeadsetLesson({this.steps = innerPlanets});

  /// What the lesson says, step by step.
  final List<LessonStep> steps;

  /// The step shown, as the panel reads it.
  final ValueNotifier<int> step = ValueNotifier<int>(0);

  /// The panel beside the planets, a metre and a half ahead and to the left.
  late final XrPanel panel = XrPanel(
    pose: RigidPose(
      position: Vector3(-0.9, 1.5, -1.5),
      orientation: Quaternion.axisAngle(Vector3(0, 1, 0), 0.5),
    ),
    width: 0.8,
    height: 0.45,
    pixelWidth: 1024,
    pixelHeight: 576,
    shape: XrPanelShape.cylinder,
    radius: 1.6,
    child: ValueListenableBuilder<int>(
      valueListenable: step,
      builder: (BuildContext context, int index, Widget? _) =>
          _Card(step: steps[index], index: index, count: steps.length),
    ),
  );

  final Map<String, MeshNode> _bodies = <String, MeshNode>{};

  /// The trigger's action: the lesson goes on when it is pressed.
  static const GameAction next = GameAction.use;

  /// The bodies, placed in a ring in front of the learner, and the system
  /// that goes on when [next] is pressed, calling [onStep] with the new
  /// step.
  void build(Flutter3dEngine engine, {void Function(int step)? onStep}) {
    final scene = engine.scene
      ..ambientColor = LinearColor.fromSrgb(0.2, 0.22, 0.3, 1.0)
      ..ambientIntensity = 4000;
    final bodies = <(String, double, double, LinearColor)>[
      ('sun', 0.0, 0.35, LinearColor.fromSrgb(1.0, 0.8, 0.3, 1.0)),
      ('mercury', 0.7, 0.05, LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0)),
      ('venus', 1.0, 0.09, LinearColor.fromSrgb(0.9, 0.75, 0.5, 1.0)),
      ('earth', 1.35, 0.1, LinearColor.fromSrgb(0.2, 0.45, 0.9, 1.0)),
      ('mars', 1.7, 0.07, LinearColor.fromSrgb(0.8, 0.35, 0.2, 1.0)),
    ];
    for (final (i, (name, distance, radius, color)) in bodies.indexed) {
      final body = MeshNode(
        DeviceMesh.upload(engine.device, SphereShape(radius: radius).build()),
        RenderMaterial(baseColor: color),
        name: name,
      )..setPosition(distance * 0.8 - 0.4, 1.4 + 0.05 * i, -2.0);
      scene.add(body);
      _bodies[name] = body;
    }
    _focus();
    engine.loop.addSystem('lesson.next', LoopPhase.rules, (context) {
      if (!engine.loop.input.pressed(next)) return;
      if (step.value + 1 >= steps.length) return;
      step.value++;
      panel.invalidate();
      _focus();
      onStep?.call(step.value);
    });
  }

  void _focus() {
    final focus = steps[step.value].focus;
    for (final MapEntry(key: name, value: body) in _bodies.entries) {
      final scale = name == focus ? 1.4 : 1.0;
      body.setScale(scale, scale, scale);
    }
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.step, required this.index, required this.count});

  final LessonStep step;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xEE101828),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${index + 1} / $count',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 28),
          ),
          const SizedBox(height: 12),
          Text(
            step.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 64,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            step.text,
            style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 36),
          ),
        ],
      ),
    ),
  );
}
