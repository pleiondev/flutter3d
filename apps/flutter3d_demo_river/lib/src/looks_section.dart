/// The row of the settings panel that chooses the river's heavier looks,
/// and what the river draws from it.
///
/// **Auto unless the player says.** On `auto` the contrails, the rings and
/// the mist each follow the quality preset's row for them
/// ([RiverLooks.forQuality]), so they come down with the picture when the
/// preset does, and on auto with what the frames cost. `on` and `off` beat
/// the preset. None of it reaches the run.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';

import 'river_game.dart';

/// The settings row that sets [RiverSettingKeys.looks]: auto, on or off.
final class RiverLooksSection extends SettingsSection {
  /// The row; it takes nothing.
  const RiverLooksSection();

  /// What each of [RiverSettingKeys.looksChoices] reads as on its chip.
  static const List<String> labels = <String>['Auto', 'On', 'Off'];

  @override
  Widget build(SettingsSectionContext section) {
    final settings = section.settings;
    final label = TextStyle(color: GameUiTheme.of(section.context).label);
    final chosen = settings.settings.valueOf(RiverSettingKeys.looks);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Trails, shockwaves and mist', style: label),
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final (i, choice) in RiverSettingKeys.looksChoices.indexed)
              ChoiceChip(
                key: Key('river-looks-$choice'),
                label: Text(labels[i]),
                // A word this version does not know draws as auto.
                selected:
                    choice == chosen ||
                    (choice == 'auto' &&
                        !RiverSettingKeys.looksChoices.contains(chosen)),
                onSelected: (_) =>
                    settings.setValue(RiverSettingKeys.looks, choice),
              ),
          ],
        ),
      ],
    );
  }
}
