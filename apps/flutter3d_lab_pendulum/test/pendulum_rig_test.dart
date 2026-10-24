/// The lab's pendulum as its experiment document describes it, without a
/// window: built from `assets/pendulum.f3d.experiment`, on the profile the
/// document names, and measuring the period each step of its scenario
/// expects.
///
///     flutter test test/pendulum_rig_test.dart
@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_education/flutter3d_education.dart';
import 'package:flutter3d_lab_pendulum/src/pendulum_rig.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, InputState;
import 'package:flutter_test/flutter_test.dart';

ExperimentDocument _experiment() => ExperimentDocument.parse(
  File('assets/pendulum.f3d.experiment').readAsStringSync(),
);

EngineLoop _loop(SimulationProfile profile) =>
    EngineLoop(input: InputState(), profile: profile);

/// 2π√(L/g)·(1 + θ²/16 + 11θ⁴/3072 + 173θ⁶/737280).
double _series(double length, double angle) {
  final t2 = angle * angle;
  return 2.0 *
      math.pi *
      math.sqrt(length / WorldProperties.standard.gravityMagnitude) *
      (1.0 +
          t2 / 16.0 +
          11.0 * t2 * t2 / 3072.0 +
          173.0 * t2 * t2 * t2 / 737280.0);
}

void main() {
  test('the document asks for the accurate profile and bounds the length', () {
    final experiment = _experiment();
    expect(
      SimulationProfile.parse(experiment.profile),
      SimulationProfile.accurate,
    );
    final rig = PendulumRig.install(
      _loop(SimulationProfile.accurate),
      experiment,
    );
    expect(rig.length, 1.0);
    expect(rig.minLength, 0.2);
    expect(rig.maxLength, 2.0);
    rig.length = 5.0;
    expect(rig.length, 2.0, reason: 'clamped to the parameter\'s max');
  });

  test('every step of the scenario reads what it expects through the '
      'probes', () {
    final experiment = _experiment();
    final loop = _loop(SimulationProfile.accurate);
    final rig = PendulumRig.install(loop, experiment);
    for (final step in experiment.steps) {
      rig.apply(step);
      loop.runSteps((step.run!.valueIn(Unit.second) / loop.stepSeconds).ceil());
      for (final expected in step.expect) {
        final reading = loop.published.probe(
          experiment.probe(expected.probe)!.probe.id,
        )!;
        final measured = Quantity(reading.value.single, reading.unit);
        expect(
          expected.agrees(measured),
          isTrue,
          reason:
              '${step.name}: ${expected.probe} read $measured, '
              'expected ${expected.value} ± ${expected.tolerance}',
        );
      }
    }
  });

  test('on the accurate profile the period agrees with the series to 2e-5', () {
    final loop = _loop(SimulationProfile.accurate);
    final rig = PendulumRig.install(loop, _experiment());
    loop.runSteps((20.0 / loop.stepSeconds).ceil());
    final series = _series(1.0, 0.1);
    final period = loop.published.probe(PendulumRig.periodProbe)!;
    expect(period.unit, Unit.second);
    expect(
      (rig.period! - series).abs() / series,
      lessThan(2e-5),
      reason: 'measured ${rig.period} s against $series s',
    );
    // Mutation: one step per fixed step on the accurate profile as well,
    // and the measured period misses the series by about 1.1e-4.
  });

  test('changing the length starts the measurement again', () {
    final loop = _loop(SimulationProfile.accurate);
    final rig = PendulumRig.install(loop, _experiment());
    loop.runSteps(300);
    expect(rig.period, isNotNull);
    rig.length = 0.5;
    expect(rig.period, isNull);
    loop.runSteps(1);
    expect(loop.published.probe(PendulumRig.periodProbe), isNull);
  });
}
