/// The rc.3 rows of the settings panel: the quality preset, the captions
/// switch and the pad's rumble.
///
///     flutter test test/settings/quality_section_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter_test/flutter_test.dart';

GameSettingsController _controller() => GameSettingsController(
  settings: const GameSettings(),
  file: SettingsFile(appName: 'quality', storage: MemoryStorage()),
  apply: (_) {},
);

Widget _panel(
  GameSettingsController settings,
  List<SettingsSection> sections,
) => MaterialApp(
  home: Scaffold(
    body: SettingsPanel(settings: settings, sections: sections),
  ),
);

bool _lit(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

void main() {
  testWidgets('the preset row shows the device\'s default until a choice', (
    tester,
  ) async {
    // Mutation: light the stored value alone and a phone's panel lights no
    // chip, or "high", while the game draws medium.
    final settings = _controller();
    await tester.pumpWidget(
      _panel(settings, const <SettingsSection>[QualitySection(phone: true)]),
    );
    expect(find.text('Quality'), findsOneWidget);
    expect(_lit(tester, 'Medium'), isTrue);
    expect(_lit(tester, 'High'), isFalse);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Auto'));
    await tester.pump();

    expect(
      settings.settings.valueOf(GameSettingKeys.qualityPreset),
      'auto',
      reason: 'the preset is written by name',
    );
    expect(_lit(tester, 'Auto'), isTrue);
    expect(
      GameQuality.presetOf(settings.settings, phone: true),
      QualityPreset.auto,
    );
  });

  testWidgets('a desktop shows high until a choice', (tester) async {
    await tester.pumpWidget(
      _panel(_controller(), const <SettingsSection>[
        QualitySection(phone: false),
      ]),
    );
    expect(_lit(tester, 'High'), isTrue);
  });

  testWidgets('captions are off until the player turns them on', (
    tester,
  ) async {
    final settings = _controller();
    await tester.pumpWidget(
      _panel(settings, const <SettingsSection>[AccessibilitySection()]),
    );
    final toggle = find.descendant(
      of: find.widgetWithText(Row, 'Captions'),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pump();

    expect(settings.settings.valueOf(GameSettingKeys.captions), isTrue);
  });

  testWidgets('the gamepad section sets the rumble', (tester) async {
    final settings = _controller();
    await tester.pumpWidget(
      _panel(settings, const <SettingsSection>[
        GamepadSection(isConnected: true),
      ]),
    );
    final slider = find.descendant(
      of: find.ancestor(
        of: find.text('Rumble'),
        matching: find.byType(MergeSemantics),
      ),
      matching: find.byType(Slider),
    );
    expect(slider, findsOneWidget);
    tester.widget<Slider>(slider).onChanged!(0.25);
    await tester.pump();

    expect(settings.settings.valueOf(GameSettingKeys.padRumble), 0.25);
  });

  test('the rows speak Russian, one choice per preset', () {
    final russian = Flutter3dGameLocalizations.forLocale(const Locale('ru'));
    expect(russian.quality, 'Качество');
    expect(russian.captions, 'Субтитры');
    expect(russian.rumble, 'Вибрация');
    expect(russian.qualityChoices, hasLength(QualityPreset.values.length));
    expect(
      Flutter3dGameLocalizations.english.qualityChoices,
      hasLength(QualityPreset.values.length),
      reason: 'a chip per preset, in the presets\' order',
    );
  });
}
