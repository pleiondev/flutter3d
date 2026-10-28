/// The levels' names in Russian, from the game's own `GameStrings`.
///
///     flutter test test/level_names_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d_demo_platformer/src/hud.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Level _level(String name) => Level.fromJson(
  jsonDecode(File('assets/levels/$name.json').readAsStringSync())
      as Map<String, Object?>,
);

GameStrings _strings() => GameStrings.fromJson(
  jsonDecode(File('assets/strings.json').readAsStringSync())
      as Map<String, Object?>,
);

void main() {
  group('the level names', () {
    test('every shipped level is named in Russian', () {
      // Mutation: delete a row of `assets/strings.json`.
      final strings = _strings();
      for (final name in <String>[
        'first_steps',
        'ascent',
        'cisterns',
        'foundry',
        'spire',
      ]) {
        final english = _level(name).name;
        expect(
          strings.resolve(english, const Locale('ru')),
          isNot(english),
          reason: '$name has no Russian name',
        );
        expect(strings.resolve(english, const Locale('en')), english);
      }
    });

    testWidgets('the results say the level\'s name in Russian', (
      WidgetTester tester,
    ) async {
      // Mutation: put `levelName` back as the title and the Russian results
      // say "Ascent".
      await tester.pumpWidget(
        GameStringsScope(
          strings: _strings(),
          child: const MaterialApp(
            locale: Locale('ru'),
            supportedLocales: <Locale>[Locale('en'), Locale('ru')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Hud(
              coins: 3,
              deaths: 0,
              lives: 3,
              elapsed: 10.0,
              state: RunState.finished,
              captured: true,
              levelName: 'Ascent',
              keys: <String>{},
            ),
          ),
        ),
      );
      expect(find.text('Восхождение'), findsOneWidget);
    });
  });
}
