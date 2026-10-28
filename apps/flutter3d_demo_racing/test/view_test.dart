/// The season as a player opens it: the application in its
/// `Flutter3dView`, drawn through the software backend, the first circuit
/// built on the view's device and raced through the view's loop.
///
///     flutter test test/view_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_racing/main.dart';
import 'package:flutter3d_demo_racing/src/hud.dart' show RaceHud;
import 'package:flutter3d_game/flutter3d_game.dart' show GameSettings;
import 'package:flutter3d_game_ui/settings.dart'
    show QualitySection, SettingsOverlay;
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

  testWidgets('the season opens in a Flutter3dView and its race runs', (
    WidgetTester tester,
  ) async {
    await _openSeason(tester);
    // A `flutter test` calls itself Android, and on a phone the track
    // effects start off.
    expect(trailsIn(tester), 0);

    // The lights count down through the view's loop: the HUD is read again
    // as it steps.
    final first = tester.widget<RaceHud>(find.byType(RaceHud)).readout;
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final later = tester.widget<RaceHud>(find.byType(RaceHud)).readout;
    expect((
      later.countdown,
      later.lapTime,
    ), isNot((first.countdown, first.lapTime)));

    // The race drawn at the player's quality preset, offered in the panel.
    // Mutation: leave `quality:` off the flat view's settings, or the preset
    // row out of the panel, in `main.dart`.
    final view = tester.widget<Flutter3dView>(find.byType(Flutter3dView));
    expect(view.view.quality, isNotNull);
    expect(
      tester
          .widget<SettingsOverlay>(find.byType(SettingsOverlay))
          .sections
          .whereType<QualitySection>(),
      isNotEmpty,
    );

    await tester.pumpWidget(const SizedBox());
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
