import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

/// Something about the loop that changed during a run, at a step boundary,
/// and was written down so a replay changes it at the same step.
///
/// Four kinds: the time scale, a [LoopVirtualTime] clock's speed and
/// pause, the world's step rate, and the plugins.
/// [affectsSimulation] separates what a replay must make to arrive where the
/// run did — a step rate, a simulation plugin switched — from what only
/// paces or decorates it — the time scale, a view plugin.
///
/// **Not sealed**: a later minor may journal a new kind of change, so a
/// `switch` over these needs a default. The constructor is private, so the
/// kinds are this library's.
abstract base class LoopChange {
  const LoopChange._();

  /// The boundary it was made at: after [step] steps had run.
  int get step;

  /// Whether a replay must make this change to arrive where the run did;
  /// false for one that only paces or decorates the run.
  bool get affectsSimulation;

  /// The same change at another step.
  LoopChange at(int step);

  /// This change as JSON, with its `kind` and `step`, as [fromJson] reads.
  Map<String, Object?> toJson();

  /// Reads a change back, or throws a [LoopChangeFormatException] saying why not.
  static LoopChange fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw LoopChangeFormatException('a loop change is not a document');
    }
    final step = json['step'];
    if (step is! int || step < 0) {
      throw LoopChangeFormatException('a loop change names no step');
    }
    return switch (json['kind']) {
      'timeScale' => switch (json['scale']) {
        final num scale when scale >= 0 => LoopTimeScale(
          step: step,
          scale: scale.toDouble(),
        ),
        _ => throw LoopChangeFormatException(
          'a time scale is a number, nought or more',
        ),
      },
      'virtualTime' => switch ((json['speed'], json['paused'])) {
        (final num speed, final bool paused) when speed >= 0 =>
          LoopVirtualTime(
            step: step,
            speed: speed.toDouble(),
            paused: paused,
          ),
        _ => throw LoopChangeFormatException(
          'a virtual time has a speed, nought or more, and whether it is '
          'paused',
        ),
      },
      'stepRate' => switch (json['rate']) {
        final num rate when rate > 0 => LoopStepRate(
          step: step,
          rate: rate.toDouble(),
        ),
        _ => throw LoopChangeFormatException(
          'a step rate is a positive number',
        ),
      },
      'plugin' => switch (json['change']) {
        final Map<String, Object?> change => LoopPluginChange(
          PluginChange.fromJson(change),
        ),
        _ => throw LoopChangeFormatException(
          'a plugin change has no change in it',
        ),
      },
      final kind => throw LoopChangeFormatException(
        'a loop change of kind "$kind" is not one this build knows',
      ),
    };
  }
}

/// The time scale became [scale] at [step].
///
/// **Paces the run and nothing else.** `dt` is the same at any scale — the
/// loop runs more or fewer steps a second — so a replay arrives at the same
/// state whatever it does with this, and a replay that wants to look the
/// same slows down where the run did.
final class LoopTimeScale extends LoopChange {
  /// A change to time scale [scale] after [step] steps.
  const LoopTimeScale({required this.step, required this.scale}) : super._();

  @override
  final int step;

  /// Simulated seconds per wall-clock second: a unitless multiplier.
  final double scale;

  @override
  bool get affectsSimulation => false;

  @override
  LoopTimeScale at(int step) => LoopTimeScale(step: step, scale: scale);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'timeScale',
    'step': step,
    'scale': scale,
  };

  @override
  bool operator ==(Object other) =>
      other is LoopTimeScale && other.step == step && other.scale == scale;

  @override
  int get hashCode => Object.hash(step, scale);

  @override
  String toString() => 'time scale $scale at step $step';
}

/// The loop's clock, a `VirtualTime`, came to run at [speed], [paused] or
/// not, at [step].
///
/// **Paces the run and nothing else**, as [LoopTimeScale] does: a replay
/// arrives at the same state whatever it does with this, and one that
/// reads a `VirtualTime` is set to it at the step, so it pauses and slows
/// where the run did.
final class LoopVirtualTime extends LoopChange {
  /// The clock at [speed], [paused] or not, after [step] steps.
  const LoopVirtualTime({
    required this.step,
    required this.speed,
    required this.paused,
  }) : super._();

  @override
  final int step;

  /// Simulated seconds per second of the clock's source: `VirtualTime.speed`.
  final double speed;

  /// Whether the clock held the world still: `VirtualTime.paused`.
  final bool paused;

  @override
  bool get affectsSimulation => false;

  @override
  LoopVirtualTime at(int step) =>
      LoopVirtualTime(step: step, speed: speed, paused: paused);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'virtualTime',
    'step': step,
    'speed': speed,
    'paused': paused,
  };

  @override
  bool operator ==(Object other) =>
      other is LoopVirtualTime &&
      other.step == step &&
      other.speed == speed &&
      other.paused == paused;

  @override
  int get hashCode => Object.hash(step, speed, paused);

  @override
  String toString() =>
      'virtual time at $speed${paused ? ', paused' : ''} at step $step';
}

/// The world's step rate became [rate] at [step].
final class LoopStepRate extends LoopChange {
  /// A change to step rate [rate] after [step] steps.
  const LoopStepRate({required this.step, required this.rate}) : super._();

  @override
  final int step;

  /// Steps per second of simulated time, in hertz, as
  /// `WorldTiming.stepRate`.
  final double rate;

  @override
  bool get affectsSimulation => true;

  @override
  LoopStepRate at(int step) => LoopStepRate(step: step, rate: rate);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'stepRate',
    'step': step,
    'rate': rate,
  };

  @override
  bool operator ==(Object other) =>
      other is LoopStepRate && other.step == step && other.rate == rate;

  @override
  int get hashCode => Object.hash(step, rate);

  @override
  String toString() => 'step rate ${rate}Hz at step $step';
}

/// A plugin was switched or the plugins reordered: [change].
final class LoopPluginChange extends LoopChange {
  /// The loop's record of [change].
  const LoopPluginChange(this.change) : super._();

  /// What was switched or reordered, and at which step; [step] and
  /// [affectsSimulation] are its.
  final PluginChange change;

  @override
  int get step => change.step;

  @override
  bool get affectsSimulation => change.affectsSimulation;

  @override
  LoopPluginChange at(int step) => LoopPluginChange(change.at(step));

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'plugin',
    'step': step,
    'change': change.toJson(),
  };

  @override
  String toString() => change.toString();
}

/// Thrown when a recorded loop change cannot be read.
final class LoopChangeFormatException extends Flutter3dFormatException {
  /// An exception saying, in [message], what was wrong with the change.
  const LoopChangeFormatException(this.message);

  @override
  final String message;

  @override
  String toString() => 'LoopChangeFormatException: $message';
}
