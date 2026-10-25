/// `edu-00` §10's `check`: a question and a short list of accepted answers,
/// asked on a step, from a lesson level's `edu_step` or an `f3d.experiment`
/// step alike.
///
/// **The widget asks; the session counts.** What a question accepts is
/// `flutter3d_education`'s `CheckQuestion`, and how many attempts it has had
/// and whether it is settled is the lesson's `CheckSession`, so a student
/// who steps back to a question finds the attempts they spent, and every
/// answer reaches whoever listens to the session: a teacher's panel, or the
/// wire to a learning platform's gradebook (`flutter3d_education_lti`'s
/// `CheckReporter`).
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_education/experiment.dart'
    show CheckOutcome, CheckSession;

import 'lesson_theme.dart';

/// A `check` widget: the question [id] of [session], a text field, and the
/// attempts it allows before an accepted answer is revealed.
///
/// Keyed by the caller with the question's id, so the text typed for one
/// step is not carried into the next; the attempts are the session's, and
/// stay.
class CheckPrompt extends StatefulWidget {
  /// A prompt asking [session]'s question [id], which must be one of its
  /// questions.
  const CheckPrompt({super.key, required this.session, required this.id});

  /// The lesson's questions and the answers given so far.
  final CheckSession session;

  /// The question asked: the step's name.
  final String id;

  @override
  State<CheckPrompt> createState() => _CheckPromptState();
}

class _CheckPromptState extends State<CheckPrompt> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.session.outcomeOf(widget.id).isSettled) return;
    setState(() => widget.session.answer(widget.id, _controller.text));
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.session.question(widget.id)!;
    final remaining = widget.session.remaining(widget.id);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LessonTheme.scrim,
        borderRadius: BorderRadius.circular(6.0),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              question.question,
              style: const TextStyle(
                color: LessonTheme.text,
                fontSize: 16.0,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8.0),
            switch (widget.session.outcomeOf(widget.id)) {
              // Live regions: the field a screen reader was in has gone, and
              // what took its place is the answer to what was just typed.
              CheckOutcome.correct => Semantics(
                liveRegion: true,
                child: const Text(
                  'Верно.',
                  style: TextStyle(
                    color: LessonTheme.correct,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              CheckOutcome.revealed => Semantics(
                liveRegion: true,
                child: Text(
                  'Попытки кончились. Ответ: ${question.answers.first}',
                  style: const TextStyle(color: LessonTheme.revealed),
                ),
              ),
              _ => Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      style: const TextStyle(color: LessonTheme.text),
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText:
                            'Ответ ($remaining ${_attemptsWord(remaining)})',
                        hintStyle: const TextStyle(color: LessonTheme.hint),
                        enabledBorder: const UnderlineInputBorder(
                          borderSide: BorderSide(color: LessonTheme.hint),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  IconButton(
                    icon: const Icon(Icons.check, color: LessonTheme.text),
                    tooltip: 'Submit answer',
                    onPressed: _submit,
                  ),
                ],
              ),
            },
          ],
        ),
      ),
    );
  }

  static String _attemptsWord(int n) {
    // Only the shipped tour's own language needs a plural rule, and Russian
    // has three — few (2-4), many (0, 5+), and one — matched by the same
    // remainder test the language actually uses.
    if (n % 10 == 1 && n % 100 != 11) return 'попытка';
    if (<int>[2, 3, 4].contains(n % 10) &&
        !<int>[12, 13, 14].contains(n % 100)) {
      return 'попытки';
    }
    return 'попыток';
  }
}
