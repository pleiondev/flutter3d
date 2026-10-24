/// The depth gauge as an instrument in the dive: a probe the loop reads at
/// the end of every step and publishes, so the panel reads what the
/// simulation published rather than reaching into its world.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Quantity, Unit;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show EngineLoop, Probe, ProbeSampler;

/// The probe's id: what the panel asks the published state for.
const String depthGaugeProbe = 'reef.depth_gauge';

/// The quantity it reads: the water's pressure where the diver is.
const String depthPressure = 'reef.pressure';

/// The gauge on [loop]: a sampler reading [pascals] — the pressure where the
/// diver is, in pascals — as [depthPressure], and a probe on it in the
/// loop's world, published every step as [depthGaugeProbe].
void installDepthGauge(EngineLoop loop, double Function() pascals) {
  loop.probeSamplers.add(
    depthPressure,
    ProbeSampler.of((_) => Quantity(pascals(), Unit.pascal)),
  );
  loop.world.set<Probe>(
    loop.world.spawn(),
    Probe(id: depthGaugeProbe, quantity: depthPressure, unit: Unit.pascal),
  );
}
