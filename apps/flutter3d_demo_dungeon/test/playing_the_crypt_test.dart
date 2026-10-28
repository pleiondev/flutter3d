/// The crypt, mounted through its own entry point and left to play.
///
///     flutter test test/playing_the_crypt_test.dart
///
/// `run_cubit_test.dart` drives the run with no screen, and `frame_test.dart`
/// draws a level with no game around it. Neither mounts the screen, which
/// opened its own device and stepped its own loop off a ticker. On
/// `Flutter3dView` the device is the view's to open or to borrow, and this
/// hands it the software rasteriser: the first level is loaded on the view's
/// device, drawn in the view's scene and stepped by the view's loop.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_dungeon/main.dart';
import 'package:flutter3d_demo_dungeon/src/hud.dart';
import 'package:flutter3d_game_ui/settings.dart'
    show QualitySection, SettingsOverlay;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Small, because every pump draws a frame in software and nothing here
/// looks at the picture; the crypt's water is drawn unlit, the software
/// rasteriser having no stage of the water's own.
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

  setUp(() {
    // A `flutter test` calls itself Android, so the gamepad's and the
    // pointer capture's channels look present; they are answered with
    // silence rather than a `MissingPluginException`.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const <MethodChannel>[
      MethodChannel('dev.flutter3d/gamepad/events'),
      MethodChannel('dev.flutter3d/flutter3d_pointer_lock/events'),
      SystemChannels.platform,
    ]) {
      messenger.setMockMethodCallHandler(channel, (MethodCall _) async => null);
    }
  });

  testWidgets('the crypt is drawn by a Flutter3dView and its run steps', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(DungeonApp(device: _cpuDevice()));
    expect(find.byType(Flutter3dView), findsOneWidget);

    // The level, the weapons and the props arrive on the machine's clock,
    // not the test's: real milliseconds and a frame, alternately.
    final hud = find.byType(Hud);
    for (var round = 0; round < 300 && hud.evaluate().isEmpty; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(hud, findsOneWidget, reason: 'the crypt never opened');

    var steps = 0;
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      steps += tester.widget<Hud>(hud).steps;
    }
    expect(steps, greaterThan(0), reason: 'the crypt stood still');

    // What rc.3 gave every game: the view drawn at the player's quality
    // preset, the preset in the panel, and the backend on the debug line.
    // Mutation: leave any of the three out of `main.dart`.
    final view = tester.widget<Flutter3dView>(find.byType(Flutter3dView));
    expect(view.view.quality, isNotNull);
    expect(
      tester
          .widget<SettingsOverlay>(find.byType(SettingsOverlay))
          .sections
          .whereType<QualitySection>(),
      isNotEmpty,
    );
    expect(
      tester.widget<Hud>(hud).drawnWith,
      startsWith('the software rasteriser'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
