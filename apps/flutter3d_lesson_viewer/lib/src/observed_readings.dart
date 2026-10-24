import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart' show ProbeReading, PublishedState;

import 'lesson_theme.dart';

/// What the laboratory a lesson watches last published: its time and each
/// probe's reading, as plain text over the lesson.
///
/// **Not a live region.** The readings change at the laboratory's step
/// rate, and a screen reader that announced each would say nothing else; it
/// is one labelled container a student moves to and reads when they want.
class ObservedReadings extends StatelessWidget {
  /// The readings in [shown], the observer's last state.
  const ObservedReadings({super.key, required this.shown});

  /// The laboratory's last published state, or null before the first.
  final ValueListenable<PublishedState?> shown;

  /// One reading as the panel shows it, to four figures: `angle: 0.09980 rad`.
  static String line(ProbeReading reading) {
    final value = reading.value.length == 1
        ? reading.value.single.toStringAsPrecision(4)
        : reading.value.map((v) => v.toStringAsPrecision(4)).join(', ');
    final unit = reading.unit.symbol;
    return '${reading.probe}: $value${unit == '1' ? '' : ' $unit'}';
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: LessonTheme.text);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LessonTheme.scrim,
        borderRadius: BorderRadius.circular(6.0),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        child: ValueListenableBuilder<PublishedState?>(
          valueListenable: shown,
          builder: (context, state, _) => Semantics(
            container: true,
            label: 'Readings from the lab',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (state == null)
                  Text('Waiting for the lab…', style: style)
                else ...<Widget>[
                  Text(
                    'The lab, at ${state.seconds.toStringAsFixed(1)} s',
                    style: style?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  for (final reading in state.probes)
                    Text(line(reading), style: style),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
