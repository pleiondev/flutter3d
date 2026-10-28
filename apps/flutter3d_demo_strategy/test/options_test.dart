/// What a player chooses before a match, and what the readout says about the
/// ridge once it is chosen.
///
///     flutter test test/options_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_demo_strategy/src/hud.dart';
import 'package:flutter3d_demo_strategy/src/hud_readout.dart';
import 'package:flutter3d_demo_strategy/src/options.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show GameSettings;
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nothing chosen is a match for the pile, every look on a desktop and '
      'none on a phone', () {
    final desktop = StrategyOptions.from(
      const GameSettings(),
      platform: TargetPlatform.macOS,
    );
    expect(desktop.objectives, isFalse);
    expect(desktop.saveSlot, 'main');
    expect(desktop.looks.terrainLayers, isTrue);
    expect(desktop.looks.grass, isTrue);
    expect(desktop.looks.mist, isTrue);
    for (final TargetPlatform phone in <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]) {
      expect(
        StrategyOptions.from(const GameSettings(), platform: phone).looks.any,
        isFalse,
      );
    }
  });

  test('the settings file chooses the ridge, and the looks either way', () {
    final GameSettings chosen = const GameSettings()
        .withValue(StrategySettingKeys.objectives, true)
        .withValue(StrategySettingKeys.looks, 'on');
    final options = StrategyOptions.from(
      chosen,
      platform: TargetPlatform.android,
    );
    expect(options.objectives, isTrue);
    // A match for the ridge is never resumed as one without it.
    expect(options.saveSlot, 'ridge');
    expect(options.looks.any, isTrue);
    expect(
      StrategyOptions.from(
        const GameSettings().withValue(StrategySettingKeys.looks, 'off'),
        platform: TargetPlatform.macOS,
      ).looks.any,
      isFalse,
    );
  });

  testWidgets('the readout names who holds the ridge and what its rules say', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StrategyHud(
            readout: StrategyReadout(
              side: 0,
              stock: 0.0,
              deliveredBySide: <double>[0.0, 0.0],
              goal: 2400.0,
              selected: 0,
              standing: Standing.running(),
              objective: 'side 1 · 47 / 60 s',
              notice: 'Side 1 is 15 seconds from taking the ridge.',
            ),
          ),
        ),
      ),
    );
    expect(find.text('ridge'), findsOneWidget);
    expect(find.text('side 1 · 47 / 60 s'), findsOneWidget);
    expect(
      find.text('Side 1 is 15 seconds from taking the ridge.'),
      findsOneWidget,
    );
  });
}
