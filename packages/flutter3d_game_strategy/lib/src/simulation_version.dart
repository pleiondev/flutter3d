import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

/// The strategy's simulation, by number: what a `.f3drun` and a network hello
/// carry so that a run or a peer on other rules is refused rather than
/// played wrong (ARCHITECTURE §9.4).
///
/// **A patch never changes it; a minor that changes the strategy's rules bumps
/// [SimulationVersion.genreVersion] here** — anything in [StrategySimulation] that moves
/// a body differently: the crowd's descent and shove, the fight, the economy. The engine's own number is
/// [SimulationVersion.engineVersion], bumped in `flutter3d_sim`, and both are
/// compared.
const SimulationVersion strategySimulationVersion = SimulationVersion(
  genre: 'strategy',
);

/// The strategy with `HoldObjectives` counted in its step: the genre's own
/// number, and the objectives as a part of the simulation of their own at
/// [StrategyObjectivesVersion.version].
///
/// **A part named beside the genre rather than a new genre number.** A match
/// without objectives is still on [strategySimulationVersion], so every tape
/// recorded before objectives existed replays as it did; one with them names
/// the part, so a build without it, or a match without it, refuses the tape
/// with a sentence naming what is missing.
const SimulationVersion strategyObjectivesSimulationVersion = SimulationVersion(
  genre: 'strategy',
  subsystems: <String, int>{
    StrategyObjectivesVersion.id: StrategyObjectivesVersion.version,
  },
);

/// The objectives' own number, as [strategyObjectivesSimulationVersion]
/// names it.
abstract final class StrategyObjectivesVersion {
  /// The id it is named by among a simulation's parts.
  static const String id = 'f3d.strategy.objectives';

  /// Bumped when what `HoldObjectives` counts changes.
  static const int version = 1;
}
