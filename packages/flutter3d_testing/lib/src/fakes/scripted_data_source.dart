import 'package:flutter3d_sim/flutter3d_sim.dart';

/// An [EduDataSource] that answers from a table of steps and keeps every
/// step it was sampled at.
///
/// **A sensor with a script.** A level bound to a broker reads a reading per
/// step; a test of that level wants the reading it chose, at the step it
/// chose, and wants to know the level asked. [readings] is the script: a
/// step not in it answers the latest reading before it, as a sensor that
/// has not sent anything new still holds its last value, and a step before
/// the first answers [before].
///
/// It keeps the source's one promise: the same step answers the same value,
/// however many times and in whatever order it is asked, so a run branched
/// at step 50 reads what the first run read there.
///
/// ```dart
/// final spindle = ScriptedDataSource(
///   readings: {0: {'rpm': 0}, 50: {'rpm': 1200}},
/// );
/// final sources = DataSourceRegistry({'spindle': spindle});
/// // ... step the level
/// expect(spindle.sampled, contains(50));
/// ```
final class ScriptedDataSource extends EduDataSource {
  /// A source answering [readings] by step, and [before] ahead of the first
  /// one.
  ScriptedDataSource({required Map<int, Object?> readings, this.before})
    : _steps = (readings.keys.toList()..sort()),
      _readings = Map<int, Object?>.of(readings);

  /// What a step before the first scripted one answers.
  final Object? before;

  final List<int> _steps;
  final Map<int, Object?> _readings;
  final List<int> _sampled = <int>[];

  /// Every step [sample] was asked for, in the order it was asked, repeats
  /// included.
  List<int> get sampled => List<int>.unmodifiable(_sampled);

  @override
  Object? sample(int step) {
    _sampled.add(step);
    // The latest scripted step at or before [step].
    final at = _steps.where((int s) => s <= step).lastOrNull;
    return at == null ? before : _readings[at];
  }
}
