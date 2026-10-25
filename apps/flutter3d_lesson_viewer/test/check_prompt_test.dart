/// The lesson asks its `check` questions: from a level's steps or from an
/// `f3d.experiment` opened beside it, with the attempts kept by the
/// lesson's `CheckSession` and every answer heard by the screen's host.
///
///     flutter test test/check_prompt_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_education/experiment.dart';
import 'package:flutter3d_lesson_viewer/main.dart';
import 'package:flutter3d_lesson_viewer/src/check_prompt.dart';
import 'package:flutter3d_lesson_viewer/src/lesson_view.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EntityDef;
import 'package:flutter3d_stereo/flutter3d_stereo.dart' show LessonPlayer;
import 'package:flutter_test/flutter_test.dart';

CheckSession _session({int attempts = 3}) =>
    CheckSession(<String, CheckQuestion>{
      'step-1': CheckQuestion(
        question: 'Q',
        answers: <String>['80'],
        attempts: attempts,
      ),
    });

Widget _host(CheckSession session, {Key? key}) => MaterialApp(
  home: Scaffold(
    body: CheckPrompt(key: key, session: session, id: 'step-1'),
  ),
);

Future<void> _answer(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byTooltip('Submit answer'));
  await tester.pump();
}

EntityDef _step(String name) => EntityDef(
  type: 'edu_step',
  name: name,
  position: WorldPosition(0.0, 1.6, 3.0),
  properties: <String, Object?>{'caption': name},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CheckPrompt', () {
    testWidgets('a correct answer says so and stops taking input', (
      tester,
    ) async {
      final session = _session();
      await tester.pumpWidget(_host(session));
      await _answer(tester, '80');

      expect(find.text('Верно.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(session.outcomeOf('step-1'), CheckOutcome.correct);
    });

    testWidgets('a wrong answer counts down, and reveals the answer at zero', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_session(attempts: 2)));
      await _answer(tester, 'nope');
      expect(find.textContaining('1'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await _answer(tester, 'still nope');
      expect(find.text('Попытки кончились. Ответ: 80'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a prompt made again keeps the attempts the student spent', (
      tester,
    ) async {
      final session = _session(attempts: 1);
      await tester.pumpWidget(_host(session, key: const ValueKey('a')));
      await _answer(tester, 'nope');
      expect(find.byType(TextField), findsNothing);

      // A new key is a new `State`, as when a student steps away and back.
      // Mutation: count attempts in the widget's state, and they come back.
      await tester.pumpWidget(_host(session, key: const ValueKey('b')));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Попытки кончились. Ответ: 80'), findsOneWidget);
    });
  });

  testWidgets("a lesson asks an experiment's question on the step of its "
      'name, and the session hears the answers', (tester) async {
    final experiment = ExperimentDocument.fromJson(<String, Object?>{
      'format': 'f3d.experiment',
      'version': 1,
      'name': 'tour',
      'level': 'tour.json',
      'scenario': <String, Object?>{
        'steps': <Object?>[
          <String, Object?>{'name': 'first'},
          <String, Object?>{
            'name': 'second',
            'check': <String, Object?>{
              'question': 'Which side?',
              'answers': <Object?>['top'],
              'attempts': 2,
            },
          },
        ],
      },
    });
    final checks = CheckSession.forExperiment(experiment);
    final heard = <CheckAttempt>[];
    checks.onAnswer(heard.add);
    await tester.pumpWidget(
      MaterialApp(
        home: LessonView(
          camera: CameraNode(name: 'eye'),
          player: LessonPlayer(<EntityDef>[_step('first'), _step('second')]),
          checks: checks,
          child: const SizedBox.expand(),
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byTooltip('Next step'));
    await tester.pump();
    expect(find.text('Which side?'), findsOneWidget);
    await _answer(tester, 'bottom');

    // Back and forth: the question is where the student left it.
    await tester.tap(find.byTooltip('Previous step'));
    await tester.pump();
    await tester.tap(find.byTooltip('Next step'));
    await tester.pump();
    expect(find.textContaining('1 попытка'), findsOneWidget);
    await _answer(tester, 'Top');

    expect(find.text('Верно.'), findsOneWidget);
    expect(heard.map((a) => (a.id, a.attempt, a.isCorrect)), <Object>[
      ('second', 1, false),
      ('second', 2, true),
    ]);
  });

  test('the viewer opens an experiment beside the level and asks its '
      'questions', () async {
    final cubit = LessonCubit();
    await cubit.open(
      CpuDevice(
        width: 16,
        height: 9,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      ),
      camera: CameraNode(),
      experiment: 'assets/levels/tour.f3d.experiment',
    );
    final ready = cubit.state as LessonReady;
    expect(ready.checks!.questions.keys, <String>['view-top', 'quiz-steps']);
    expect(ready.checks!.question('view-top')!.accepts('сверху'), isTrue);
  });
}
