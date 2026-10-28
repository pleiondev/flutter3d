/// The game played for the ridge, mounted through its own entry point.
///
///     flutter test test/playing_for_the_ridge_test.dart
///
/// `objectives_test.dart` stages a match for the ridge and replays one;
/// what neither touches is the screen's half — the match staged with
/// objectives because the options said so, the ridge's rules running in the
/// view's loop, the stakes in its scene, and the readout naming who holds
/// it. `playing_the_map_test.dart` mounts the game the same way without
/// them.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_strategy/main.dart';
import 'package:flutter3d_demo_strategy/src/options.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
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

  testWidgets('a match chosen for the ridge is staged for it, its rules run '
      'in the view\'s loop and the readout names who holds it', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      StrategyDemo(
        device: _cpuDevice(),
        storage: MemoryStorage(),
        options: const StrategyOptions(objectives: true),
      ),
    );
    for (var round = 0; round < 200 && _match(tester) == null; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    final StrategyMatch? match = _match(tester);
    expect(match, isNotNull, reason: 'no match was handed to the loop');
    // Mutation: the options not handed to the run stages a match for the
    // pile alone.
    expect(HoldObjectives.of(match!.simulation), isNotNull);
    await tester.pump(const Duration(milliseconds: 100));

    final Flutter3dView view = tester.widget(find.byType(Flutter3dView));
    expect(
      view.scene!.meshes.where((MeshNode it) => it.name == 'ridge'),
      hasLength(1),
      reason: 'the stakes round the ridge are in the scene',
    );
    expect(find.text('ridge'), findsOneWidget);
    expect(find.text('nobody · 60 s to hold'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    // The view's warm-up hands its last step to a zero timer as the tree
    // goes; one more frame lets it run.
    await tester.pump();
  });
}
