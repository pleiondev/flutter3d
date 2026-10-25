import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:flutter3d_sim/flutter3d_sim.dart' show EntityDef;

import 'check_question.dart';
import 'experiment_document.dart';

/// Where one question of a [CheckSession] stands.
///
/// **An open set**, a class with constants, so a state a later minor adds
/// (skipped, timed out) breaks no `switch`.
final class CheckOutcome {
  const CheckOutcome._(this.name);

  /// Waiting for a right answer, with attempts left.
  static const CheckOutcome asking = CheckOutcome._('asking');

  /// Answered with one of the accepted answers.
  static const CheckOutcome correct = CheckOutcome._('correct');

  /// Every attempt answered wrong: an accepted answer is shown.
  static const CheckOutcome revealed = CheckOutcome._('revealed');

  /// Every outcome this build knows.
  static const List<CheckOutcome> values = <CheckOutcome>[
    asking,
    correct,
    revealed,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static CheckOutcome? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name.
  final String name;

  /// Whether the question is settled: [correct] or [revealed].
  bool get isSettled => this != asking;

  @override
  String toString() => 'CheckOutcome.$name';
}

/// One answer a student gave in a [CheckSession]: what a viewer shows next
/// and what a learning platform is told.
///
/// Its fields are the ones `flutter3d_education_lti`'s `CheckAnswer` takes,
/// so the wire to a gradebook is one constructor call:
/// `CheckAnswer(id: a.id, question: a.question, response: a.response,
/// attempt: a.attempt)`.
final class CheckAttempt {
  /// The [attempt]th answer, [response], to [question], asked as [id].
  const CheckAttempt({
    required this.id,
    required this.question,
    required this.response,
    required this.attempt,
    required this.outcome,
  });

  /// The question's name: the step that asks it.
  final String id;

  /// The question answered.
  final CheckQuestion question;

  /// What the student wrote.
  final String response;

  /// Which try this was, from 1.
  final int attempt;

  /// Where the question stands after it.
  final CheckOutcome outcome;

  /// Whether [question] accepts [response].
  bool get isCorrect => outcome == CheckOutcome.correct;

  /// Whether this answer settled the question, right or out of attempts.
  bool get settles => outcome.isSettled;

  @override
  String toString() => 'CheckAttempt($id #$attempt: ${outcome.name})';
}

/// The questions a lesson or an experiment asks, as one student answers
/// them (D53): how many attempts each has had, which are settled, and every
/// answer handed to whoever listens, a gradebook's wire among them.
///
/// **Held by the lesson, not by the step on screen.** A student who steps
/// back to a question finds it as they left it, attempts spent and answer
/// shown; a viewer that kept the count in the step's widget would hand out
/// fresh attempts on every visit.
///
/// **Plain Dart**, so a viewer, a test and a server replaying a lesson ask
/// the same questions the same way.
final class CheckSession {
  /// A session over [questions], by id, in the order a lesson asks them.
  CheckSession(Map<String, CheckQuestion> questions)
    : questions = Map<String, CheckQuestion>.unmodifiable(questions);

  /// The questions of [experiment]: every step that asks one, by the step's
  /// name.
  factory CheckSession.forExperiment(ExperimentDocument experiment) =>
      CheckSession(<String, CheckQuestion>{
        for (final step in experiment.steps)
          if (step.check case final CheckQuestion question) step.name: question,
      });

  /// The questions of a lesson level's [steps], as `orderedSteps` gives
  /// them: every named `edu_step` whose `check` reads as one
  /// ([CheckQuestion.fromStepProperties]), by the step's name.
  factory CheckSession.forLesson(List<EntityDef> steps) =>
      CheckSession(<String, CheckQuestion>{
        for (final step in steps)
          if ((step.name, CheckQuestion.fromStepProperties(step.properties))
              case (final String name, final CheckQuestion question))
            name: question,
      });

  /// Every question, by id, in the order asked.
  final Map<String, CheckQuestion> questions;

  final Map<String, int> _attempts = <String, int>{};
  final Map<String, CheckOutcome> _outcomes = <String, CheckOutcome>{};
  final List<void Function(CheckAttempt attempt)> _listeners =
      <void Function(CheckAttempt attempt)>[];

  /// The question asked as [id], or null for a step that asks none.
  CheckQuestion? question(String id) => questions[id];

  /// Where the question [id] stands.
  CheckOutcome outcomeOf(String id) => _outcomes[id] ?? CheckOutcome.asking;

  /// How many attempts the question [id] has left: none once settled.
  int remaining(String id) => switch (questions[id]) {
    null => 0,
    _ when outcomeOf(id).isSettled => 0,
    final question => question.attempts - (_attempts[id] ?? 0),
  };

  /// How many questions are settled, right or not.
  int get settled => _outcomes.length;

  /// How many were answered right.
  int get correct =>
      _outcomes.values.where((o) => o == CheckOutcome.correct).length;

  /// Whether every question is settled.
  bool get isComplete => settled == questions.length;

  /// Hands every answer from now on to [listener], until cancelled.
  Registration onAnswer(void Function(CheckAttempt attempt) listener) {
    _listeners.add(listener);
    return Registration(() => _listeners.remove(listener));
  }

  /// Takes [response] as the next answer to [id], tells every listener,
  /// and returns it. Throws an [ArgumentError] for a question this session
  /// does not ask, and a [StateError] for one already settled.
  CheckAttempt answer(String id, String response) {
    final question = questions[id];
    if (question == null) {
      throw ArgumentError.value(id, 'id', 'not a question here');
    }
    if (outcomeOf(id).isSettled) {
      throw StateError('"$id" is settled: ${outcomeOf(id).name}');
    }
    final attempt = (_attempts[id] ?? 0) + 1;
    _attempts[id] = attempt;
    final outcome = question.accepts(response)
        ? CheckOutcome.correct
        : attempt >= question.attempts
        ? CheckOutcome.revealed
        : CheckOutcome.asking;
    if (outcome.isSettled) _outcomes[id] = outcome;
    final answered = CheckAttempt(
      id: id,
      question: question,
      response: response,
      attempt: attempt,
      outcome: outcome,
    );
    for (final listener in List.of(_listeners)) {
      listener(answered);
    }
    return answered;
  }
}
