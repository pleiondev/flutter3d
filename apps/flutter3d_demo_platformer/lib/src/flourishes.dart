/// The looks rc.3 gave this game, and the one setting that turns them on.
///
/// Grass over the meadows, the signs over the checkpoints, the trail a dash
/// leaves, the coin bursts read from `assets/effects/pickups.f3dfx` and the
/// runner's scarf. **Each one reads the run and none writes it**: a run with
/// them on and the same run with them off step to the same bytes, which is
/// why they need no simulation version of their own.
///
/// **A row of the quality preset unless the player says.** They cost draws
/// and fill a handset has less of, so until the player chooses they come
/// with [flourishesEffect], a High row: on a desktop and in a browser, off
/// on a phone, and following the preset when the player picks one. The
/// switch is a row of the settings panel ([FlourishesSection]), applied the
/// moment it moves, and the player's answer there beats the preset.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';

/// The key the player's answer is kept under.
const SettingKey<bool> flourishesKey = SettingKey<bool>(
  'platformer.flourishes',
  fallback: true,
);

/// Whether the platform is a handset, where the looks start off.
bool isPhone(TargetPlatform platform) =>
    platform == TargetPlatform.android || platform == TargetPlatform.iOS;

/// The looks as a row of the game's quality table: drawn at High.
const GameEffect flourishesEffect = GameEffect(
  'platformer.flourishes',
  from: QualityLevel.high,
);

/// Whether [settings] has the looks on, on [platform]: the player's own
/// answer when they gave one, else as [quality] draws [flourishesEffect],
/// else on everywhere but a phone.
bool flourishesOn(
  GameSettings settings,
  TargetPlatform platform, {
  GameQuality? quality,
}) =>
    settings.chosenValueOf(flourishesKey) ??
    quality?.allows(flourishesEffect) ??
    !isPhone(platform);

/// The settings row that turns the looks on and off.
final class FlourishesSection extends SettingsSection {
  /// The row, reading its default from [quality], or from [platform]
  /// without one.
  const FlourishesSection({required this.platform, this.quality});

  /// Which platform's default the switch shows until the player chooses.
  final TargetPlatform platform;

  /// The preset whose default the switch shows until the player chooses.
  final GameQuality? quality;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final theme = GameUiTheme.of(context);
    // The panel's own heading and switch row, drawn here with its theme's
    // colours: the package keeps those two widgets to its own sections.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          GameStrings.textOf(context, 'Graphics'),
          style: TextStyle(
            color: theme.heading,
            letterSpacing: 2,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        MergeSemantics(
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  GameStrings.textOf(
                    context,
                    'Grass, trails, signs and the scarf',
                  ),
                  style: TextStyle(color: theme.label),
                ),
              ),
              Switch(
                value: flourishesOn(
                  section.settings.settings,
                  platform,
                  quality: quality,
                ),
                onChanged: (bool on) =>
                    section.settings.setValue(flourishesKey, on),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
