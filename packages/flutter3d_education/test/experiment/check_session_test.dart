import 'dart:io';

import 'package:flutter3d_education/experiment.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EntityDef;
import 'package:test/test.dart';

ExperimentDocument _pendulum() => ExperimentDocument.parse(
  File('test/fixtures/v1/pendulum.f3d.experiment').readAsStringSync(),
);

void main() {
  test('an experiment asks the question of every step that carries one', () {
    final session = CheckSession.forExperiment(_pendulum());
    expect(session.questions.keys, <String>['shorten']);
    expect(session.question('shorten')!.attempts, 2);
    expect(session.question('release'), isNull);
    expect(session.remaining('shorten'), 2);
  });

  test('a wrong answer spends an attempt; the last one reveals', () {
    final session = CheckSession.forExperiment(_pendulum());
    final first = session.answer('shorten', 'doubled');
    expect(first.attempt, 1);
    expect(first.outcome, CheckOutcome.asking);
    expect(first.settles, isFalse);
    expect(session.remaining('shorten'), 1);
    final second = session.answer('shorten', 'tripled');
    expect(second.attempt, 2);
    expect(second.outcome, CheckOutcome.revealed);
    expect(second.settles, isTrue);
    expect(session.remaining('shorten'), 0);
    expect(session.isComplete, isTrue);
    expect(session.correct, 0);
    // A settled question takes no more answers: the attempts do not come
    // back when the student steps away and returns.
    expect(() => session.answer('shorten', 'halved'), throwsStateError);
  });

  test('an accepted answer settles it, ignoring case and white space', () {
    final session = CheckSession.forExperiment(_pendulum());
    final attempt = session.answer('shorten', '  Halved ');
    expect(attempt.isCorrect, isTrue);
    expect(session.outcomeOf('shorten'), CheckOutcome.correct);
    expect(session.correct, 1);
  });

  test('every answer reaches each listener, with what a gradebook needs', () {
    final session = CheckSession.forExperiment(_pendulum());
    final heard = <CheckAttempt>[];
    final registration = session.onAnswer(heard.add);
    session.answer('shorten', 'doubled');
    registration.cancel();
    session.answer('shorten', 'half');
    expect(heard, hasLength(1));
    expect(heard.single.id, 'shorten');
    expect(heard.single.response, 'doubled');
    expect(heard.single.question, same(session.question('shorten')));
  });

  test('a question this session does not ask is refused', () {
    expect(
      () => CheckSession.forExperiment(_pendulum()).answer('release', 'x'),
      throwsArgumentError,
    );
  });

  test('a lesson level asks the named steps whose check reads', () {
    EntityDef step(String? name, Object? check) => EntityDef(
      type: 'edu_step',
      name: name,
      properties: <String, Object?>{'check': ?check},
    );
    final session = CheckSession.forLesson(<EntityDef>[
      step('intro', null),
      step('torque', <String, Object?>{
        'question': 'What torque?',
        'answers': <Object?>['80 Nm'],
      }),
      step(null, <String, Object?>{
        'question': 'Unnamed?',
        'answers': <Object?>['yes'],
      }),
      step('broken', <String, Object?>{'question': 'No answers'}),
    ]);
    expect(session.questions.keys, <String>['torque']);
  });
}
