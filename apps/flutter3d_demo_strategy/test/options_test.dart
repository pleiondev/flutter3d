/// What a player chooses before a match, and what the readout says about the
/// ridge once it is chosen.
///
///     flutter test test/options_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_demo_strategy/src/hud.dart';
import 'package:flutter3d_demo_strategy/src/hud_readout.dart';
import 'package:flutter3d_demo_strategy/src/options.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        Accommodations,
        GameEffect,
        GameQuality,
        GameSettingKeys,
        GameSettings;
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

  test('on auto the looks are what the quality preset draws', () {
    // Mutation: ignore the quality on auto — Low on a desktop still lays
    // the mist, and High on a phone draws no grass.
    const none = GameSettings();
    const system = Accommodations();
    GameQuality at(String preset, {required bool phone}) => GameQuality.of(
      none.withValue(GameSettingKeys.qualityPreset, preset),
      system,
      phone: phone,
      table: strategyQualityTable,
    );
    final low = StrategyOptions.from(
      none,
      platform: TargetPlatform.macOS,
      quality: at('low', phone: false),
    );
    expect(low.looks.any, isFalse);
    final high = StrategyOptions.from(
      none,
      platform: TargetPlatform.android,
      quality: at('high', phone: true),
    );
    expect(high.looks.terrainLayers, isTrue);
    expect(high.looks.grass, isTrue);
    expect(high.looks.mist, isTrue);
    final phoneDefault = StrategyOptions.from(
      none,
      platform: TargetPlatform.android,
      quality: GameQuality.of(
        none,
        system,
        phone: true,
        table: strategyQualityTable,
      ),
    );
    expect(phoneDefault.looks.any, isFalse);
    // The player's word beats the preset.
    expect(
      StrategyOptions.from(
        none.withValue(StrategySettingKeys.looks, 'on'),
        platform: TargetPlatform.macOS,
        quality: at('low', phone: false),
      ).looks.any,
      isTrue,
    );
  });

  test('each look is a row of its own, the costliest given up first', () {
    // Mutation: put the looks back under one row, and a warm device gives
    // up all three at once or none of them.
    expect(strategyQualityTable.effects, <GameEffect>[
      GameEffect.fogVolumes,
      GameEffect.grass,
      strategyGroundRow,
    ]);
    final quality = GameQuality(table: strategyQualityTable)
      ..adaptive.recordFrame(12000, thermalPressure: 0.0)
      ..adaptive.recordFrame(12000, thermalPressure: 1.0);
    final looks = StrategyOptions.from(
      const GameSettings(),
      platform: TargetPlatform.macOS,
      quality: quality,
    ).looks;
    expect(looks.mist, isFalse, reason: 'the mist is the costliest');
    expect(looks.grass, isTrue);
    expect(looks.terrainLayers, isTrue);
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
