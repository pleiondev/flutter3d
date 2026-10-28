/// The looks rc.3 gave this game, and the one setting that turns them on.
///
/// Grass over the meadows, the signs over the checkpoints, the trail a dash
/// leaves, the coin bursts read from `assets/effects/pickups.f3dfx` and the
/// runner's scarf. **Each one reads the run and none writes it**: a run with
/// them on and the same run with them off step to the same bytes, which is
/// why they need no simulation version of their own.
///
/// **Off on a phone unless the player turns them on.** They cost draws and
/// fill a handset has less of; a desktop and a browser get them unless the
/// player turns them off. The switch is a row of the settings panel
/// ([FlourishesSection]), applied the moment it moves.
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

/// Whether [settings] has the looks on, on [platform]: the player's own
/// answer when they gave one, else on everywhere but a phone.
bool flourishesOn(GameSettings settings, TargetPlatform platform) =>
    settings.chosenValueOf(flourishesKey) ?? !isPhone(platform);

/// The settings row that turns the looks on and off.
final class FlourishesSection extends SettingsSection {
  /// The row, reading its default from [platform].
  const FlourishesSection({required this.platform});

  /// Which platform's default the switch shows until the player chooses.
  final TargetPlatform platform;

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
                value: flourishesOn(section.settings.settings, platform),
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
