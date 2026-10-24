import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'lab_theme.dart';

/// The lab's clock under the student's hand: how fast time runs while the
/// swing runs, and one step at a time while it is paused.
///
/// **The lab's time is a `TimeSource.manual()`.** Nothing moves unless the
/// lab hands the clock time, so a speed of a tenth slows the world without
/// changing its fixed step: a slowed run swings the same as a full one,
/// only later. "Step" hands it exactly one fixed step.
class LabClockControls extends StatelessWidget {
  /// The speed slider over [speed] and the step button, enabled while
  /// [running] is false.
  const LabClockControls({
    super.key,
    required this.speed,
    required this.running,
    required this.onStep,
  });

  /// The speeds the slider stops at, as fractions of real time.
  static const List<double> speeds = <double>[0.1, 0.25, 0.5, 1.0, 2.0, 4.0];

  /// How fast time runs while the swing runs, one of [speeds]; the
  /// controls write it, the lab reads it every frame.
  final ValueNotifier<double> speed;

  /// Whether the swing runs; read here to enable "Step" while it does not.
  final ValueListenable<bool> running;

  /// One fixed step handed to the clock.
  final VoidCallback onStep;

  /// The speed as the slider and a screen reader say it: `0.25×`.
  static String label(double speed) =>
      '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: LabTheme.scrim,
      borderRadius: BorderRadius.all(Radius.circular(12.0)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ValueListenableBuilder<bool>(
            valueListenable: running,
            builder: (context, running, _) => TextButton(
              onPressed: running ? null : onStep,
              style: TextButton.styleFrom(
                foregroundColor: LabTheme.onScrim,
                minimumSize: const Size(48.0, 48.0),
              ),
              child: const Text('Step'),
            ),
          ),
          const SizedBox(width: 8.0),
          Text(
            'Time',
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: LabTheme.onScrim),
          ),
          SizedBox(
            width: 200.0,
            child: ValueListenableBuilder<double>(
              valueListenable: speed,
              builder: (context, value, _) {
                final at = speeds.indexOf(value).clamp(0, speeds.length - 1);
                final up = math.min(at + 1, speeds.length - 1);
                final down = math.max(at - 1, 0);
                // Said as one slider with its name and the speeds it moves
                // between: a material slider's own node names its value
                // indicator, not what it changes.
                return Semantics(
                  container: true,
                  slider: true,
                  label: 'Time speed',
                  value: label(speeds[at]),
                  increasedValue: label(speeds[up]),
                  decreasedValue: label(speeds[down]),
                  onIncrease: () => speed.value = speeds[up],
                  onDecrease: () => speed.value = speeds[down],
                  child: ExcludeSemantics(
                    child: Slider(
                      value: at.toDouble(),
                      max: speeds.length - 1.0,
                      divisions: speeds.length - 1,
                      label: label(speeds[at]),
                      activeColor: LabTheme.onScrim,
                      onChanged: (index) => speed.value = speeds[index.round()],
                    ),
                  ),
                );
              },
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: speed,
            builder: (context, value, _) => ExcludeSemantics(
              child: Text(
                label(value),
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: LabTheme.onScrim),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
