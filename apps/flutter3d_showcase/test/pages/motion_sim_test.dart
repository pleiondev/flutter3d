/// The motion and simulation pages, run past their first frame: sparks that
/// land on the depth the renderer read back and strike glints, a crate held
/// kinematic and let go on the run's physics backend, a ponytail that
/// hangs and trails its head, and a lesson whose warning trips, is
/// acknowledged and clears while its questions count their attempts.
///
///     flutter test test/pages/motion_sim_test.dart
@Tags(['golden', 'skip_very_good_optimization'])
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_education/experiment.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter3d_showcase/pages/animation/spring_bones.dart';
import 'package:flutter3d_showcase/pages/physics_particles/rapier.dart';
import 'package:flutter3d_showcase/pages/physics_particles/sub_emitters_and_ribbons.dart';
import 'package:flutter3d_showcase/pages/sim_audio_xr/lesson_assessment.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show RuleSeverity, RuleState;
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

Future<void> _with(
  ShowcaseDemo demo,
  Future<void> Function(DemoRun run) body,
) async {
  final DemoRun run = await DemoRun.start(cpuDevice(), demo);
  try {
    await body(run);
  } finally {
    run.dispose();
  }
}

/// [frames] frames stepped and drawn, each readback given its turn to land.
Future<void> _draw(DemoRun run, int frames) async {
  for (var i = 0; i < frames; i++) {
    run.update(1 / 60);
    run.render(96, 54);
    await Future<void>.delayed(Duration.zero);
  }
}

void _tick(DemoRun run, int frames) {
  for (var i = 0; i < frames; i++) {
    run.update(1 / 60);
  }
}

T _control<T extends DemoControl>(DemoRun run, String startsWith) => run.demo
    .controls(run.context)
    .whereType<T>()
    .firstWhere((T c) => c.label.startsWith(startsWith));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sparks land on what the camera saw and strike glints; with the '
      'collision off they fall through and strike none', () async {
    // Mutation: leave `ParticleSystem.sceneDepth` unset, and the depth
    // collision passes every spark through: no landing, no glint.
    final SubEmittersAndRibbonsDemo landing = SubEmittersAndRibbonsDemo();
    await _with(landing, (DemoRun run) async {
      await _draw(run, 150);
      expect(landing.glints, greaterThan(0));
    });
    final SubEmittersAndRibbonsDemo through = SubEmittersAndRibbonsDemo()
      ..collide = false;
    await _with(through, (DemoRun run) async {
      await _draw(run, 150);
      expect(through.glints, 0);
    });
    // Three hundred frames drawn in software: about 15 s on an M3 Pro on
    // 2026-10-28, inside the minute.
  });

  test('the held crate keeps its height on the run\'s backend, and let go '
      'it flies on and falls', () async {
    // Mutation: ignore the switch in `update`, and the released crate stays
    // kinematic, circling at its height for ever.
    final RapierDemo demo = RapierDemo();
    await _with(demo, (DemoRun run) async {
      expect(
        demo.backendName,
        RapierPhysics.isAvailable ? 'rapier' : 'dart',
        reason: 'Rapier wherever its library is built',
      );
      // A third of a second round, well clear of the stack.
      _tick(run, 20);
      expect(demo.held.position.y, closeTo(1.4, 1e-3));
      final Vector3 from = demo.held.position.clone();
      _control<ToggleControl>(run, 'Hold').onChanged(false);
      _tick(run, 30);
      expect(demo.held.isKinematic, isFalse);
      expect(demo.held.position.y, lessThan(1.2), reason: 'it falls');
      final Vector3 flown = demo.held.position - from;
      flown.y = 0.0;
      expect(flown.length, greaterThan(0.3), reason: 'it flies on');
    });
  });

  test('the ponytail hangs under gravity and trails the swaying head', () {
    // Mutation: stop writing `modelToScene` in `update`, and the tail
    // moves with the head as if nailed to it: no lag at any frame.
    final SpringBonesDemo demo = SpringBonesDemo()
      ..stiffness = 0.2
      ..gravity = 3.0;
    return _with(demo, (DemoRun run) async {
      var most = 0.0;
      for (var i = 0; i < 120; i++) {
        _tick(run, 1);
        final double lag = (demo.tip.x - demo.headX).abs();
        if (lag > most) most = lag;
      }
      expect(most, greaterThan(0.05), reason: 'it trails the head');
      expect(demo.tip.y, lessThan(1.5 - 0.2), reason: 'it hangs');
    });
  });

  test('the warning trips when the water passes 40 °C, is acknowledged, '
      'and clears once it cools; the questions count their attempts', () {
    // Mutation: feed the acknowledgement outside the step's input, and the
    // warning never leaves `active`.
    final LessonAssessmentDemo demo = LessonAssessmentDemo()..power = 1.0;
    return _with(demo, (DemoRun run) async {
      expect(demo.warning, RuleState.normal);
      for (var i = 0; i < 600 && demo.celsius < 41.0; i++) {
        _tick(run, 1);
      }
      _tick(run, 1);
      expect(demo.warning, RuleState.active);
      expect(demo.indicator!.color, RuleSeverity.warning.color);

      _control<ToggleControl>(run, 'Acknowledge').onChanged(true);
      _tick(run, 1);
      expect(demo.warning, RuleState.acknowledged);
      expect(demo.indicator!.flash, 0.5);

      demo.power = 0.0;
      for (var i = 0; i < 900 && demo.celsius > 37.0; i++) {
        _tick(run, 1);
      }
      _tick(run, 1);
      expect(demo.warning, RuleState.normal);

      _control<ChoiceControl>(run, 'When').onChanged(1);
      expect(demo.session.remaining('trip'), 1);
      expect(_control<ChoiceControl>(run, 'When').label, contains('last try'));
      _control<ChoiceControl>(run, 'When').onChanged(2);
      expect(demo.session.outcomeOf('trip'), CheckOutcome.correct);
      _control<ChoiceControl>(run, 'Acknowledged').onChanged(1);
      expect(demo.session.outcomeOf('acknowledged'), CheckOutcome.revealed);
      expect(demo.session.isComplete, isTrue);
    });
  });
}
