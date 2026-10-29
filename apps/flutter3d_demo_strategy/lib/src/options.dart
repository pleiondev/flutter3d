/// What a player can choose about the game before a match is staged: the
/// ridge to hold, and the looks a phone is spared.
///
/// **Two kinds of choice, and the line between them is the simulation.**
/// [StrategyOptions.objectives] changes what a step computes, so it is read
/// once, before the match is staged, and a match played with it is a
/// simulation of its own number (`strategyObjectivesSimulationVersion`),
/// saved in a slot of its own. [StrategyLooks] changes only the picture: the
/// ground drawn in layers, grass on it, mist in the valley. Nothing in it
/// reaches the match, so a match drawn with every look and one drawn with
/// none are the same match step for step.
///
/// **Written as settings** under the game's own namespace
/// ([StrategySettingKeys]) in the settings file every game here keeps, so a
/// settings screen sets them as it sets a volume, and a person can set them
/// by hand meanwhile.
library;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        GameEffect,
        GameQuality,
        GameQualityTable,
        GameSettings,
        QualityLevel,
        SettingKey;

/// The settings this game reads, under `strategy.`.
abstract final class StrategySettingKeys {
  /// Whether a match is played for the ridge as well as for the pile: off
  /// unless chosen.
  static const SettingKey<bool> objectives = SettingKey<bool>(
    'strategy.objectives',
    fallback: false,
  );

  /// Which looks are drawn: `auto` (as the quality preset draws them, or
  /// every look but none on a phone), `on` or `off`.
  static const SettingKey<String> looks = SettingKey<String>(
    'strategy.looks',
    fallback: 'auto',
  );
}

/// The layered ground as a row of the game's quality table: drawn at High,
/// and never given up for room, its cost not measured.
const GameEffect strategyGroundRow = GameEffect(
  'strategy.ground',
  from: QualityLevel.high,
);

/// The game's quality table: one row for each look the map draws — the
/// grass (from High here, where the crowd already spends a phone's frame),
/// the valley's mist and the layered ground — so auto gives up the mist,
/// then the grass, before the view lowers its row.
final GameQualityTable strategyQualityTable = GameQualityTable(
  rows: GameQualityTable.standard.rows,
  effects: const <GameEffect>[
    GameEffect.fogVolumes,
    GameEffect.grass,
    strategyGroundRow,
  ],
  from: <GameEffect, QualityLevel>{GameEffect.grass: QualityLevel.high},
);

/// The looks the map is drawn with, each on or off. None of them reads or
/// writes the match.
final class StrategyLooks {
  /// Each look as given; none by default.
  const StrategyLooks({
    this.terrainLayers = false,
    this.grass = false,
    this.mist = false,
  });

  /// Every look.
  const StrategyLooks.all() : terrainLayers = true, grass = true, mist = true;

  /// The looks for [choice] — `on`, `off`, or anything else for `auto` — on
  /// [platform]: `auto` draws what [quality] allows, the ground and grass
  /// as [strategyGroundRow], the grass as [GameEffect.grass] and the mist
  /// as [GameEffect.fogVolumes], all High in [strategyQualityTable];
  /// without a quality, every look except on a phone, whose frame budget
  /// the crowd already spends.
  factory StrategyLooks.forPlatform(
    TargetPlatform platform, {
    String choice = 'auto',
    GameQuality? quality,
  }) => switch (choice) {
    'on' => const StrategyLooks.all(),
    'off' => const StrategyLooks(),
    _ when quality != null => StrategyLooks(
      terrainLayers: quality.allows(strategyGroundRow),
      grass: quality.allows(GameEffect.grass),
      mist: quality.allows(GameEffect.fogVolumes),
    ),
    _ => switch (platform) {
      TargetPlatform.android || TargetPlatform.iOS => const StrategyLooks(),
      TargetPlatform.fuchsia ||
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => const StrategyLooks.all(),
    },
  };

  /// The ground drawn in the terrain-layers material, from a splat map
  /// painted off the map: grass, worn earth, rock and shore, each a tile.
  final bool terrainLayers;

  /// Blades of grass over the ground the splat map leaves green.
  final bool grass;

  /// Fog volumes lying in the river's valley, and the volumetric fog that
  /// draws them.
  final bool mist;

  /// Whether any look is on.
  bool get any => terrainLayers || grass || mist;
}

/// What is chosen for the next match.
final class StrategyOptions {
  /// A match for the pile alone, drawn with [looks].
  const StrategyOptions({
    this.objectives = false,
    this.looks = const StrategyLooks(),
  });

  /// The options [settings] holds, with the looks [quality] allows, or
  /// [platform] is given without one, for `auto`.
  factory StrategyOptions.from(
    GameSettings settings, {
    required TargetPlatform platform,
    GameQuality? quality,
  }) => StrategyOptions(
    objectives: settings.valueOf(StrategySettingKeys.objectives),
    looks: StrategyLooks.forPlatform(
      platform,
      choice: settings.valueOf(StrategySettingKeys.looks),
      quality: quality,
    ),
  );

  /// Whether the match is played for the ridge too: `HoldObjectives` on
  /// the map, a simulation of its own number.
  final bool objectives;

  /// What the map is drawn with.
  final StrategyLooks looks;

  /// The save slot a match of these options is kept in: a match for the
  /// ridge and one without it are different simulations, and one is never
  /// resumed as the other.
  String get saveSlot => objectives ? 'ridge' : 'main';
}
