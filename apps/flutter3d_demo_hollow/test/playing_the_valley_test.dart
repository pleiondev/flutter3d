/// The valley, mounted through its own entry point on a device with no GPU.
///
///     flutter test test/playing_the_valley_test.dart
///
/// **The first test this demo has.** Its screen opened a device on the first
/// frame and stepped its own loop off a ticker, so nothing could mount it
/// without a GPU. On `Flutter3dView` the device is the view's to open or to
/// borrow, and this hands it the software rasteriser: the valley is built on
/// the view's device, in the view's scene, and stepped by the view's loop.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_hollow/main.dart';
import 'package:flutter3d_game_ui/settings.dart'
    show QualitySection, SettingsOverlay;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Small, because every pump draws a frame in software and nothing here
/// looks at the picture; the river and the lava are drawn unlit, the
/// software rasteriser having no stage of the water's own.
GraphicsDevice _cpuDevice() => CpuDevice(
  width: 96,
  height: 54,
  shaders: CpuShaderLibrary(<String, CpuStage>{
    ...builtinCpuShaders(),
    'Liquid': cpuUnlitStage,
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => startPhysics(asked: 'native'));

  testWidgets('the valley is drawn by a Flutter3dView and its run steps', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var steps = 0;
    await tester.pumpWidget(
      HollowApp(
        device: _cpuDevice(),
        onEngine: (Flutter3dEngine engine) =>
            engine.loop.onStepEnd((_) => steps++),
      ),
    );
    expect(find.byType(Flutter3dView), findsOneWidget);

    // The textures and the models arrive on the machine's clock, not the
    // test's: real milliseconds and a frame, alternately.
    final panel = find.text('Cobble Hollow');
    for (var round = 0; round < 200 && panel.evaluate().isEmpty; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(panel, findsOneWidget, reason: 'the valley never opened');

    final int before = steps;
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(steps, greaterThan(before), reason: 'the valley stood still');

    // The player's settings this game did not have: the gear with the
    // accessibility rows and the quality preset, and the view drawn at the
    // preset. Mutation: leave the overlays or `quality:` out of `main.dart`.
    final gear = tester.widget<SettingsOverlay>(find.byType(SettingsOverlay));
    expect(gear.sections.whereType<QualitySection>(), isNotEmpty);
    final view = tester.widget<Flutter3dView>(find.byType(Flutter3dView));
    expect(view.view.quality, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
