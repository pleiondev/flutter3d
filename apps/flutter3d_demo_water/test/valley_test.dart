/// The valley as a player opens it: the application in its
/// `Flutter3dView`, drawn through the software backend, the water laid and
/// running.
///
///     flutter test test/valley_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_water/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the valley opens in a Flutter3dView and its water runs', (
    WidgetTester tester,
  ) async {
    // Small, since every pump draws a frame in software.
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final device = CpuDevice(
      width: 96,
      height: 54,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
      // The water's own stage, from its material source.
      materialCompiler: materialLanguageCompiler,
    );
    await tester.pumpWidget(WaterApp(device: device));
    // Mutation: draw through a `SceneSurface` of the screen's own — no
    // engine is made, and the view is not found.
    expect(find.byType(Flutter3dView), findsOneWidget);

    // The water's look is read on the machine's clock, not the test's.
    String? pond() {
      final lines = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .whereType<String>()
          .toList();
      return lines.any((s) => s.startsWith('Spring '))
          ? lines.join('\n')
          : null;
    }

    for (var round = 0; round < 200 && pond() == null; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    final first = pond();
    expect(
      first,
      isNotNull,
      reason:
          'the valley was laid; on screen: '
          '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}',
    );

    // The spring keeps pouring: what the valley holds is read again as the
    // view's loop steps it.
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pond(), isNot(first), reason: 'the loop steps the valley');

    await tester.pumpWidget(const SizedBox());
  });
}
