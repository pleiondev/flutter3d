/// What a small game owes a player, in one place: the file, the panel, the
/// quality preset, the looks and the captions.
///
///     flutter test test/settings/player_settings_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('what the player chose last time is read back and applied', () async {
    // Mutation: drop `load` and a player's preset is forgotten every launch.
    final storage = MemoryStorage();
    final first = PlayerSettings(
      appName: 'valley',
      storage: storage,
      phone: false,
    );
    first.panel.setValue(GameSettingKeys.qualityPreset, 'low');
    await first.panel.saved;
    first.dispose();

    var changed = 0;
    final second = PlayerSettings(
      appName: 'valley',
      storage: storage,
      phone: false,
      onChanged: () => changed++,
    );
    expect(second.quality.preset, QualityPreset.high);
    await second.load();
    expect(second.quality.preset, QualityPreset.low);
    expect(changed, 1, reason: 'the game is told, so it builds again');
    second.dispose();
  });

  test('an effect given up for room is a change the game is told of', () {
    // Mutation: leave `onEffectsChanged` unset, and a game that read
    // `allows` when it built keeps drawing the effect auto gave up.
    var changed = 0;
    final player = PlayerSettings(
      appName: 'valley',
      storage: MemoryStorage(),
      phone: false,
      onChanged: () => changed++,
    );
    addTearDown(player.dispose);
    player.panel.setValue(GameSettingKeys.qualityPreset, 'auto');
    final told = changed;
    player.quality.adaptive
      ..recordFrame(12000, thermalPressure: 0.0)
      ..recordFrame(12000, thermalPressure: 1.0);
    expect(player.quality.effectsShed, isNotEmpty);
    expect(changed, told + player.quality.effectsShed.length);
  });

  testWidgets('an effect given up inside a frame is told after it', (
    WidgetTester tester,
  ) async {
    // A host times its frame and builds inside layout, so auto gives an
    // effect up in the middle of a frame; the game's `onChanged` asks for a
    // build. Mutation: call `onChanged` at once again, and this throws
    // "setState() or markNeedsBuild() called during build", as the river's
    // screen did on a slow device.
    void Function()? rebuild;
    final player = PlayerSettings(
      appName: 'valley',
      storage: MemoryStorage(),
      phone: false,
      onChanged: () => rebuild?.call(),
    );
    addTearDown(player.dispose);
    player.panel.setValue(GameSettingKeys.qualityPreset, 'auto');
    var builds = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = () => setState(() {});
          builds++;
          return LayoutBuilder(
            builder: (context, constraints) {
              if (builds == 1) {
                player.quality.adaptive
                  ..recordFrame(12000, thermalPressure: 0.0)
                  ..recordFrame(12000, thermalPressure: 1.0);
              }
              return const SizedBox();
            },
          );
        },
      ),
    );
    expect(tester.takeException(), isNull);
    expect(player.quality.effectsShed, isNotEmpty);
    await tester.pump();
    expect(builds, greaterThan(1), reason: 'the game built again after');
  });

  test('a frame gets the high contrast the system asked for, before a '
      'device and after', () {
    final player = PlayerSettings(
      appName: 'valley',
      storage: MemoryStorage(),
      phone: true,
    )..useSystem(const Accommodations(highContrast: true));
    expect(player.drawn(const RenderSettings()).highContrast.enabled, isTrue);

    player
      ..useDevice(
        CpuDevice(
          width: 8,
          height: 8,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
        ),
      )
      ..panel.setValue(GameSettingKeys.colorVision, 2);
    final drawn = player.drawn(const RenderSettings());
    expect(drawn.highContrast.enabled, isTrue);
    expect(drawn.look.lut, isNotNull, reason: 'the deutan correction');
    player.dispose();
  });

  testWidgets('the overlays are the gear, and the captions once they are on', (
    WidgetTester tester,
  ) async {
    final player = PlayerSettings(
      appName: 'valley',
      storage: MemoryStorage(),
      phone: true,
    );
    addTearDown(player.dispose);
    Future<void> pump() => tester.pumpWidget(
      MaterialApp(home: Stack(children: player.overlays())),
    );
    await pump();
    expect(find.byType(SettingsOverlay), findsOneWidget);
    expect(find.byType(GameplayCaptions), findsNothing);
    final sections = tester
        .widget<SettingsOverlay>(find.byType(SettingsOverlay))
        .sections;
    expect(sections.whereType<AccessibilitySection>(), isNotEmpty);
    expect(sections.whereType<QualitySection>().single.phone, isTrue);

    player.panel.setValue(GameSettingKeys.captions, true);
    await pump();
    expect(find.byType(GameplayCaptions), findsOneWidget);
  });
}
