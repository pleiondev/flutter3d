/// The game, mounted through its own entry point and left to play.
///
///     flutter test test/playing_the_map_test.dart
///
/// **The crowd stood still in the shipped game, and nothing said so.** Every
/// test here stages a match and steps it by hand, so none of them saw that the
/// screen built a `StrategyPlugin` and never handed it the match: the loop ran
/// its phases, the camera eased and the fires flickered over a hillside where
/// nobody moved. This file mounts `StrategyDemo` itself, on a device with no
/// GPU, and asks the one thing a player would notice first: does the match
/// step while it is on screen.
///
/// And it is drawn by the one widget every demo is drawn by now, a
/// `Flutter3dView`, whose loop is the loop the match is stepped in.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_strategy/main.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_game_ui/settings.dart'
    show AccessibilitySection, QualitySection, SettingsOverlay;
import 'package:flutter_test/flutter_test.dart';

/// Small, because every pump draws a frame in software and nothing here
/// looks at the picture; the map's pond is drawn unlit, the software
/// rasteriser having no stage of the water's own.
GraphicsDevice _cpuDevice() => CpuDevice(
  width: 96,
  height: 54,
  shaders: CpuShaderLibrary(<String, CpuStage>{
    ...builtinCpuShaders(),
    'Liquid': cpuUnlitStage,
  }),
);

/// The match the view's loop is stepping, or null before one is staged.
StrategyMatch? _match(WidgetTester tester) {
  final views = find.byType(Flutter3dView);
  if (views.evaluate().isEmpty) return null;
  final view = tester.widget<Flutter3dView>(views);
  return view.plugins.plugins.whereType<StrategyPlugin>().single.simulation;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the map is drawn by a Flutter3dView and its match steps', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      StrategyDemo(device: _cpuDevice(), storage: MemoryStorage()),
    );
    expect(find.byType(Flutter3dView), findsOneWidget);

    // The map is read and staged on the machine's clock, not the test's:
    // real milliseconds and a frame, alternately, until a match is up.
    for (var round = 0; round < 200 && _match(tester) == null; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    final StrategyMatch? match = _match(tester);
    expect(match, isNotNull, reason: 'no match was handed to the loop');

    var steps = 0;
    match!.simulation.afterStep.add((double _) => steps++);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(steps, greaterThan(0), reason: 'the match did not step on screen');

    // A panel this game did not have: the looks a player needs and the
    // quality preset, and the view drawn at the preset. Mutation: leave the
    // overlay or `quality:` out of `main.dart`.
    final panel = tester.widget<SettingsOverlay>(find.byType(SettingsOverlay));
    expect(panel.sections.whereType<QualitySection>(), isNotEmpty);
    expect(panel.sections.whereType<AccessibilitySection>(), isNotEmpty);
    final view = tester.widget<Flutter3dView>(find.byType(Flutter3dView));
    expect(view.view.quality, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
