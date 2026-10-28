/// The dive as a player opens it: the application in its `Flutter3dView`,
/// drawn through the software backend, and the depth gauge on the panel
/// read from what the simulation published.
///
///     flutter test test/dive_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_reef/main.dart';
import 'package:flutter3d_game_ui/settings.dart'
    show QualitySection, SettingsOverlay;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the dive opens in a Flutter3dView with its gauge published', (
    WidgetTester tester,
  ) async {
    // Few pixels, since every pump draws a frame in software, over a window
    // as large as a desktop's for the panel.
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 0.12;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ReefApp(
        device: CpuDevice(
          width: 96,
          height: 54,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
          // The sea's and the floor's own stages, from their material source.
          materialCompiler: materialLanguageCompiler,
        ),
      ),
    );
    // Mutation: draw through a `SceneSurface` of the screen's own — no
    // engine is made, and the view is not found.
    expect(find.byType(Flutter3dView), findsOneWidget);

    // The looks and the models are read on the machine's clock.
    String? depth() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .where((s) => s.startsWith('Depth '))
        .firstOrNull;
    for (var round = 0; round < 300 && depth() == null; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      depth(),
      isNotNull,
      reason:
          'the reef was laid; on screen: '
          '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}',
    );
    await tester.pump(const Duration(milliseconds: 100));
    // Mutation: install no gauge on the loop — nothing is published and the
    // panel says '—'.
    expect(depth(), matches(RegExp(r'· \d+\.\d\d atm$')));

    // The player's settings: the gear with the accessibility rows and the
    // quality preset, and the view drawn at the preset. Mutation: leave the
    // overlays or `quality:` out of `main.dart`.
    final gear = tester.widget<SettingsOverlay>(find.byType(SettingsOverlay));
    expect(gear.sections.whereType<QualitySection>(), isNotEmpty);
    final view = tester.widget<Flutter3dView>(find.byType(Flutter3dView));
    expect(view.view.quality, isNotNull);

    await tester.pumpWidget(const SizedBox());
  });
}
