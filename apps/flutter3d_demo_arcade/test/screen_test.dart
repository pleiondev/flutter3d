/// The yard's screen as a player opens it, on a device with no GPU: the
/// host times its frames for the player's own preset, on the yard's table.
///
///     flutter test test/screen_test.dart
library;

import 'package:flame_flutter3d/flame_flutter3d.dart'
    show BorrowedRenderer, Flutter3dFlameWidget;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart' show AdaptiveQuality, Renderer;
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, CpuStage, builtinCpuShaders;
import 'package:flutter3d_cpu/testing.dart' show cpuUnlitStage;
import 'package:flutter3d_demo_arcade/main.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        Accommodations,
        GameQuality,
        GameQualityTable,
        GameSettingKeys,
        GameSettings,
        MemoryStorage,
        SettingsFile;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show preparePhysics;
import 'package:flutter_test/flutter_test.dart';

/// How many frames four times over the budget, on a warm device, it takes
/// [quality] to draw a smaller picture than the one it started on.
int _framesToShrink(AdaptiveQuality quality) {
  final start = quality.row.setting;
  var frames = 0;
  while (quality.row.setting == start && frames < 400) {
    quality.recordFrame(66000, thermalPressure: 0.9);
    frames++;
  }
  return frames;
}

void main() {
  setUpAll(preparePhysics);

  testWidgets('the host times its frames for the player\'s preset, on the '
      'yard\'s table', (tester) async {
    // Mutation: drop `quality:` from `main.dart`, and the host has no
    // controller; drop `table:`, and the player's preset gives up effects
    // the yard never draws before it shrinks the picture.
    final settings = const GameSettings().withValue(
      GameSettingKeys.qualityPreset,
      'auto',
    );
    final storage = MemoryStorage();
    await tester.runAsync(
      () => SettingsFile(appName: 'arcade', storage: storage).write(settings),
    );
    final device = CpuDevice(
      width: 64,
      height: 36,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'Liquid': cpuUnlitStage,
      }),
    );
    final renderer = Renderer.create(device: device);
    addTearDown(renderer.dispose);
    // In a box of no size, where the host draws no frame: the software
    // rasteriser's are slow enough to step auto down by themselves, and the
    // frames this test times are to be the only ones the preset hears.
    await tester.pumpWidget(
      Center(
        child: SizedBox.shrink(
          child: ArcadeApp(
            existing: BorrowedRenderer(device: device, renderer: renderer),
            storage: storage,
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
    final timed = tester
        .widget<Flutter3dFlameWidget>(find.byType(Flutter3dFlameWidget))
        .quality;
    expect(timed, isNotNull);

    // A test runs as a phone. The yard's table shrinks the picture on the
    // first slow frames; the standard one, which this must not be, gives up
    // its effects first, and a held preset never shrinks at all.
    GameQuality player(GameQualityTable table) => GameQuality.of(
      settings,
      const Accommodations(),
      phone: true,
      table: table,
    );
    final yard = _framesToShrink(player(arcadeQualityTable).adaptive);
    final standard = _framesToShrink(
      player(GameQualityTable.standard).adaptive,
    );
    expect(yard, lessThan(standard));
    expect(_framesToShrink(timed!), yard);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
