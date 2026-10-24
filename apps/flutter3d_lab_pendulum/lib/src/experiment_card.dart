import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_education/flutter3d_education.dart';

import 'lab_theme.dart';

/// The experiment document's scenario, one step at a time: what the step
/// asks, the readings it expects, and what the lab's probes read beside
/// them.
///
/// **The expectations are the document's**, compared by
/// [ExpectedReading.agrees] with the reading the probe published, so the
/// card says "agrees" exactly when a server checking the run would.
class ExperimentCard extends StatelessWidget {
  /// The card for [experiment]'s step at [step], reading [published].
  const ExperimentCard({
    super.key,
    required this.experiment,
    required this.step,
    required this.published,
    required this.onSetUp,
  });

  /// The experiment whose scenario is shown.
  final ExperimentDocument experiment;

  /// Which of its steps is shown; the card's buttons move it.
  final ValueNotifier<int> step;

  /// What the simulation published, or null before the view has opened.
  final ValueListenable<PublishedState>? published;

  /// Sets up the step: its parameters, then the bob let go.
  final ValueChanged<ExperimentStep> onSetUp;

  static String _quantity(Quantity q, int digits) =>
      '${q.value.toStringAsFixed(digits)} ${q.unit.symbol}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = text.bodyMedium?.copyWith(color: LabTheme.onScrim);
    final steps = experiment.steps;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: LabTheme.scrim,
        borderRadius: BorderRadius.all(Radius.circular(12.0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: ValueListenableBuilder<int>(
          valueListenable: step,
          builder: (context, at, _) {
            final current = steps[at];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Step ${at + 1} of ${steps.length}',
                  style: text.labelLarge?.copyWith(color: LabTheme.onScrim),
                ),
                Semantics(
                  header: true,
                  child: Text(
                    current.title ?? current.name,
                    style: text.titleMedium?.copyWith(color: LabTheme.onScrim),
                  ),
                ),
                if (current.run case final run?)
                  Text('Run it for ${_quantity(run, 0)}', style: label),
                for (final expected in current.expect)
                  _Expectation(
                    expected: expected,
                    probe: experiment.probe(expected.probe)?.probe.id,
                    published: published,
                    style: label,
                  ),
                const SizedBox(height: 8.0),
                Wrap(
                  spacing: 8.0,
                  children: <Widget>[
                    TextButton(
                      onPressed: at == 0 ? null : () => step.value = at - 1,
                      style: _button,
                      child: const Text('Previous'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onSetUp(current),
                      child: const Text('Set up'),
                    ),
                    TextButton(
                      onPressed: at == steps.length - 1
                          ? null
                          : () => step.value = at + 1,
                      style: _button,
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static final ButtonStyle _button = TextButton.styleFrom(
    foregroundColor: LabTheme.onScrim,
    minimumSize: const Size(48.0, 48.0),
  );
}

class _Expectation extends StatelessWidget {
  const _Expectation({
    required this.expected,
    required this.probe,
    required this.published,
    required this.style,
  });

  final ExpectedReading expected;
  final String? probe;
  final ValueListenable<PublishedState>? published;
  final TextStyle? style;

  String _measured(ProbeReading? reading) {
    if (reading == null) return 'Measured: not yet';
    final measured = Quantity(reading.value.single, reading.unit);
    final verdict = expected.agrees(measured) ? 'agrees' : 'does not agree yet';
    return 'Measured: ${ExperimentCard._quantity(measured, 4)}, $verdict';
  }

  @override
  Widget build(BuildContext context) {
    final expectation =
        'Expected ${expected.probe}: '
        '${ExperimentCard._quantity(expected.value, 4)} '
        '± ${ExperimentCard._quantity(expected.tolerance, 4)}';
    final published = this.published;
    final probe = this.probe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(expectation, style: style),
        if (published != null && probe != null)
          ProbeBuilder(
            published: published,
            probe: probe,
            builder: (context, reading) =>
                Text(_measured(reading), style: style),
          ),
      ],
    );
  }
}
