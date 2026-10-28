/// The track effects as a player turns them on: the marks and the streaks
/// hung in the scene the view draws, four for every car.
///
///     flutter test test/view_effects_test.dart
///
/// A file of its own rather than a second test in `view_test.dart`: each
/// opens the season on the software backend, which takes most of the
/// minute a test is allowed.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_racing/main.dart';
import 'package:flutter3d_demo_racing/src/hud.dart' show RaceHud;
import 'package:flutter3d_demo_racing/src/race_options.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show GameSettings;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show RibbonTrailNode;
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    // A `flutter test` calls itself Android, so the pad's and the mouse
    // capture's channels look present; they are answered with silence.
    for (final channel in <String>[
      'dev.flutter3d/gamepad/events',
      'dev.flutter3d/flutter3d_pointer_lock/events',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel(channel),
            (MethodCall call) async => null,
          );
    }
  });

  /// The trails drawn in the scene the view shows.
  int trailsIn(WidgetTester tester) {
    var trails = 0;
    tester
        .widget<Flutter3dView>(find.byType(Flutter3dView))
        .scene!
        .root
        .traverse((node) {
          if (node is RibbonTrailNode) trails++;
        });
    return trails;
  }

  testWidgets('with the track effects on, every car leaves four trails', (
    WidgetTester tester,
  ) async {
    await _openSeason(
      tester,
      config: const GameSettings().withValue(RaceSettingKeys.effects, true),
    );
    // Mutation: the effects never put in the scene — the setting is saved
    // and nothing is drawn.
    expect(trailsIn(tester), 4 * 4);
    // And the screen over the start line, wearing its video texture.
    expect(
      tester
          .widget<Flutter3dView>(find.byType(Flutter3dView))
          .scene!
          .root
          .findByName('start screen'),
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
    // The last frame the start screen sent to the device lands after the
    // screen is gone; let it.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(seconds: 1));
  });
}

/// The app opened on the software backend with [config], the title card
/// taken down and the first circuit's HUD up.
Future<void> _openSeason(WidgetTester tester, {GameSettings? config}) async {
  // Few pixels, since every pump draws a frame in software, over a window
  // as large as a desktop's for the HUD.
  tester.view.physicalSize = const Size(96, 54);
  tester.view.devicePixelRatio = 0.12;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    RacingApp(
      config: config,
      device: CpuDevice(
        width: 96,
        height: 54,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
        // The water's own stage, from its material source.
        materialCompiler: materialLanguageCompiler,
      ),
    ),
  );
  // Mutation: draw through a `SceneSurface` of the screen's own — no
  // engine is made, and the view is not found.
  expect(find.byType(Flutter3dView), findsOneWidget);

  Future<void> realTime(bool Function() until) async {
    for (var round = 0; round < 300 && !until(); round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // Any key takes the title card down; the circuit is read meanwhile, on
  // the machine's clock, onto the view's device.
  await realTime(
    () => find.textContaining('start the season').evaluate().isNotEmpty,
  );
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await realTime(() => find.byType(RaceHud).evaluate().isNotEmpty);
  // Mutation: build the circuit on a device of the screen's own — the
  // view's engine never gets a race, and the HUD never shows.
  expect(find.byType(RaceHud), findsOneWidget);
}
