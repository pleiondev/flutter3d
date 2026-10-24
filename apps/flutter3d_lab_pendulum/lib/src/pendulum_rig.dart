import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_education/flutter3d_education.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, ProbeSampler;

/// The pendulum `assets/pendulum.f3d.experiment` describes, swinging in an
/// [EngineLoop]: its length, start angle and damping read from the
/// document's parameters, its angle and period published through the
/// document's probes.
///
/// **What the lab shows, it reads from the probes.** The rig registers a
/// sampler for each of the two quantities the document's probes name and
/// puts the probes on entities of the loop's world; the screen reads them
/// from what the simulation published, as a server replaying the run
/// would.
///
/// **On the accurate profile the swing is refined.** A loop whose profile
/// allows adaptive steps ([SimulationProfile.allowsAdaptiveSteps]) has each
/// fixed step cut into [refinedSubsteps]; the measured period then agrees
/// with the series to a few parts in a million. On the deterministic
/// profile it is one step of the fixed rate, and misses by about 1e-4.
final class PendulumRig {
  PendulumRig._(this.experiment, this._pendulum, this._substeps)
    : _startAngle = _pendulum.theta,
      minLength = lengthRangeOf(experiment).min,
      maxLength = lengthRangeOf(experiment).max;

  /// Builds the pendulum [experiment] describes and puts it into [loop]:
  /// the system that swings it, the samplers of its two quantities and the
  /// entities carrying its probes. Throws an [ArgumentError] for a
  /// document without a `length` parameter or without the `angle` and
  /// `period` probes.
  factory PendulumRig.install(EngineLoop loop, ExperimentDocument experiment) {
    double value(String id, Unit unit, double otherwise) =>
        experiment.parameter(id)?.value.valueIn(unit) ?? otherwise;
    if (experiment.parameter(lengthParameter) == null) {
      throw ArgumentError.value(
        experiment.name,
        'experiment',
        'declares no "$lengthParameter" parameter',
      );
    }
    final angle = _probe(experiment, angleProbe);
    final period = _probe(experiment, periodProbe);
    final rig = PendulumRig._(
      experiment,
      PendulumSimulation(
        gravity: WorldProperties.standard.gravityMagnitude,
        length: startLengthOf(experiment),
        startAngle: value(startAngleParameter, Unit.radian, 0.1),
        damping: value(dampingParameter, _perSecond, 0.0),
      ),
      loop.profile.allowsAdaptiveSteps ? refinedSubsteps : 1,
    );
    loop
      ..addSystem('lab.pendulum', LoopPhase.physics, rig._step)
      ..probeSamplers.add(
        angle.quantity,
        ProbeSampler.of((_) => Quantity(rig.angle, Unit.radian)),
      )
      ..probeSamplers.add(
        period.quantity,
        ProbeSampler.of(
          (_) => switch (rig.period) {
            null => null,
            final seconds => Quantity(seconds, Unit.second),
          },
        ),
      );
    loop.world
      ..set<Probe>(loop.world.spawn(), angle)
      ..set<Probe>(loop.world.spawn(), period);
    return rig;
  }

  /// The parameter a student changes, in metres.
  static const String lengthParameter = 'length';

  /// The parameter the bob is let go from, radians from the vertical.
  static const String startAngleParameter = 'startAngle';

  /// The parameter the swing loses its speed by, per second.
  static const String dampingParameter = 'damping';

  /// The probe on the angle from the vertical, in radians.
  static const String angleProbe = 'angle';

  /// The probe on the measured period, in seconds; no reading until the bob
  /// has crossed the vertical twice since it was let go.
  static const String periodProbe = 'period';

  /// How many steps one fixed step is cut into on a profile that allows
  /// adaptive steps.
  static const int refinedSubsteps = 16;

  static final Unit _perSecond = Unit('1/s', Dimension.time.pow(-1));

  static Probe _probe(ExperimentDocument experiment, String id) =>
      experiment.probe(id)?.probe ??
      (throw ArgumentError.value(
        experiment.name,
        'experiment',
        'has no "$id" probe',
      ));

  /// The lengths [experiment] lets a student set, in metres: its `length`
  /// parameter's bounds, 0.2 to 3 where it gives none.
  static ({double min, double max}) lengthRangeOf(
    ExperimentDocument experiment,
  ) {
    final parameter = experiment.parameter(lengthParameter);
    return (
      min: parameter?.min?.valueIn(Unit.meter) ?? 0.2,
      max: parameter?.max?.valueIn(Unit.meter) ?? 3.0,
    );
  }

  /// The length [experiment] starts the string at, in metres.
  static double startLengthOf(ExperimentDocument experiment) =>
      experiment.parameter(lengthParameter)?.value.valueIn(Unit.meter) ?? 1.0;

  /// The document the rig was built from.
  final ExperimentDocument experiment;

  /// The shortest length the document allows, in metres.
  final double minLength;

  /// The longest length the document allows, in metres.
  final double maxLength;

  final PendulumSimulation _pendulum;
  final int _substeps;
  final double _startAngle;

  double _time = 0.0;
  int _crossings = 0;
  double _first = 0.0;
  double _last = 0.0;

  /// The length of the string now, in metres.
  double get length => _pendulum.length;

  /// Sets the length, clamped to [minLength]..[maxLength], and starts the
  /// period's measurement again: crossings timed on another length would
  /// average two periods into one.
  set length(double value) {
    _pendulum.length = value.clamp(minLength, maxLength).toDouble();
    _crossings = 0;
  }

  /// The angle from the vertical now, radians: positive to +x.
  double get angle => _pendulum.theta;

  /// The period measured since the bob was let go or the length changed,
  /// seconds, or null before the second crossing of the vertical.
  double? get period =>
      _crossings < 2 ? null : 2.0 * (_last - _first) / (_crossings - 1);

  /// Sets up [step]: the parameters it sets, then the bob let go from the
  /// start angle at rest, with the measurement started again.
  void apply(ExperimentStep step) {
    if (step.set[lengthParameter] case final length?) {
      this.length = length.valueIn(Unit.meter);
    }
    release();
  }

  /// Lets the bob go again from the start angle, at rest.
  void release() {
    _pendulum
      ..theta = _startAngle
      ..omega = 0.0;
    _crossings = 0;
  }

  void _step(LoopContext context) {
    final before = _pendulum.theta;
    final h = context.dt / _substeps;
    for (var i = 0; i < _substeps; i++) {
      _pendulum.step(h);
    }
    _time += context.dt;
    final after = _pendulum.theta;
    if ((before > 0.0) != (after > 0.0)) {
      // The crossing between the two steps, by the line through them: at
      // the bottom the bob moves at its fastest and straightest.
      final at = _time - context.dt * after / (after - before);
      if (_crossings == 0) _first = at;
      _last = at;
      _crossings++;
    }
  }
}
