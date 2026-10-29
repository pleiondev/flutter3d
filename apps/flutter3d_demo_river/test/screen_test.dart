/// The river's screen as a player opens it, on a device with no GPU: the
/// looks the game draws are the ones the player's preset and choice give,
/// and the host times its frames for that preset, on the river's table.
///
///     flutter test test/screen_test.dart
library;

import 'package:flame_flutter3d/flame_flutter3d.dart'
    show BorrowedRenderer, Flutter3dFlameWidget;
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart' show AdaptiveQuality, Renderer;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, builtinCpuShaders;
import 'package:flutter3d_demo_river/main.dart';
import 'package:flutter3d_demo_river/src/river_game.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        Accommodations,
        GameQuality,
        GameQualityTable,
        GameSettingKeys,
        GameSettings,
        MemoryStorage,
        SettingsFile;
import 'package:flutter_test/flutter_test.dart';

/// The settings a player left: their preset, and the looks switch when
/// [looks] is given.
GameSettings _left(String preset, {String? looks}) {
  final settings = const GameSettings().withValue(
    GameSettingKeys.qualityPreset,
    preset,
  );
  return looks == null
      ? settings
      : settings.withValue(RiverSettingKeys.looks, looks);
}

/// The screen over [settings] on the software rasteriser, once the
/// settings are read; its game, asked for its looks once, and the host.
///
/// In a box of no size, where the host draws no frame: the software
/// rasteriser's are slow enough to step auto down by themselves, and the
/// frames a test times are to be the only ones the preset hears. On a
/// desktop, since a phone's stick cannot be laid out in no room.
Future<(RiverGame, Flutter3dFlameWidget)> _open(
  WidgetTester tester,
  GameSettings settings,
) async {
  final storage = MemoryStorage();
  await tester.runAsync(
    () => SettingsFile(appName: 'river', storage: storage).write(settings),
  );
  final device = CpuDevice(
    width: 64,
    height: 36,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
    materialCompiler: materialLanguageCompiler,
  );
  final renderer = Renderer.create(device: device);
  addTearDown(renderer.dispose);
  await tester.pumpWidget(
    Center(
      child: SizedBox.shrink(
        child: MaterialApp(
          home: RiverScreen(
            existing: BorrowedRenderer(device: device, renderer: renderer),
            storage: storage,
          ),
        ),
      ),
    ),
  );
  // The settings are read on the machine's clock.
  for (var round = 0; round < 4; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  final host = tester.widget<Flutter3dFlameWidget>(
    find.byType(Flutter3dFlameWidget),
  );
  final game = host.game as RiverGame..update(0.0);
  return (game, host);
}

/// How many frames four times over the budget, on a warm device, it takes
/// [quality] to give up every one of the river's looks, read off [looks]
/// after each.
int _framesToNoLooks(AdaptiveQuality quality, RiverLooks Function() looks) {
  var frames = 0;
  while (looks() != RiverLooks.none && frames < 400) {
    quality.recordFrame(66000, thermalPressure: 0.9);
    frames++;
  }
  return frames;
}

void main() {
  testWidgets('on auto the looks are the preset\'s, and the host gives '
      'them up for the frames on the river\'s table', (tester) async {
    // Mutation: drop `chooseLooks` from `main.dart`, and the game draws
    // none of the looks the preset gives; drop `quality:`, and the host
    // has no controller to time; drop `table:`, and the preset gives up
    // effects the river never draws between its own.
    GameQuality player(GameQualityTable table) => GameQuality.of(
      _left('auto'),
      const Accommodations(),
      phone: false,
      table: table,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final (game, host) = await _open(tester, _left('auto'));
    expect(game.looks, isNot(RiverLooks.none));
    expect(game.looks, RiverLooks.forQuality(player(RiverLooks.qualityTable)));
    expect(host.quality, isNotNull);

    final river = player(RiverLooks.qualityTable);
    final standard = player(GameQualityTable.standard);
    final expected = _framesToNoLooks(
      river.adaptive,
      () => RiverLooks.forQuality(river),
    );
    expect(
      _framesToNoLooks(
        standard.adaptive,
        () => RiverLooks.forQuality(standard),
      ),
      greaterThan(expected),
    );
    final shed = _framesToNoLooks(host.quality!, () {
      game.update(0.0);
      return game.looks;
    });
    expect(shed, expected);

    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a held preset gives its own looks, and the switch wins over '
      'it', (tester) async {
    // Mutation: drop `chooseLooks` from `main.dart`, and neither the medium
    // preset's looks nor the switch's reach the game.
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final (medium, _) = await _open(tester, _left('medium'));
    expect(medium.looks, const RiverLooks(trails: true, shockwaves: true));
    await tester.pumpWidget(const SizedBox.shrink());

    final (on, _) = await _open(tester, _left('low', looks: 'on'));
    expect(on.looks, RiverLooks.full);
    await tester.pumpWidget(const SizedBox.shrink());

    final (off, _) = await _open(tester, _left('high', looks: 'off'));
    expect(off.looks, RiverLooks.none);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}
