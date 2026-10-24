/// The depth gauge reaches the panel as a probe: read by the loop at the end
/// of a step and published, not read off the dive's world by the window.
///
///     flutter test test/gauge_test.dart
library;

import 'package:flutter3d_demo_reef/src/gauge.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show Unit;
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, InputState;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the gauge publishes the pressure where the diver is', () {
    final loop = EngineLoop(input: InputState());
    var pascals = 101325.0;
    installDepthGauge(loop, () => pascals);
    loop.frame(1.0 / 30.0);
    // Mutation: register the sampler and spawn no probe — nothing is read,
    // and nothing published.
    final first = loop.probeReadings.singleWhere(
      (r) => r.probe == depthGaugeProbe,
    );
    expect(first.value.single, 101325.0);
    expect(first.unit, Unit.pascal);

    // Ten metres down, the next step reads the new depth.
    pascals = 101325.0 + 10.0 * 1025.0 * 9.80665;
    loop.frame(1.0 / 30.0);
    expect(
      loop.probeReadings.singleWhere((r) => r.probe == depthGaugeProbe).value,
      <double>[pascals],
    );
  });
}
