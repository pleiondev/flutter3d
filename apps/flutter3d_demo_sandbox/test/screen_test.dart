/// The sandbox as a player opens it: the application in its
/// `Flutter3dView`, drawn through the software backend, the run recorded as
/// the view's loop steps it.
///
///     flutter test test/screen_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show Flutter3dView, MemoryStorage;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_sandbox/main.dart';
import 'package:flutter3d_game_ui/settings.dart'
    show QualitySection, SettingsOverlay;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the sandbox opens in a Flutter3dView and records its steps', (
    WidgetTester tester,
  ) async {
    // Few pixels, since every pump draws a frame in software, over a
    // window as wide as a desktop's for the hotbar.
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 0.12;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SandboxApp(
        storage: MemoryStorage(),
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

    // The blocks' pictures and the water's look are read on the machine's
    // clock, not the test's.
    bool laid() => find.textContaining('blocks changed').evaluate().isNotEmpty;
    for (var round = 0; round < 200 && !laid(); round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(laid(), isTrue, reason: 'the world was laid');

    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // F5 keeps the run so far: steps the view's loop ran, on the tape.
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pump();
    final kept = RegExp(r'Kept a run of (\d+) steps');
    final said = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .map(kept.firstMatch)
        .nonNulls
        .firstOrNull;
    expect(said, isNotNull, reason: 'F5 reached the screen through the view');
    expect(int.parse(said!.group(1)!), greaterThan(0));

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
