// The valley's tape (`valley.f3drun`, under `hollowSimulation`) played
// back on the core through the loop the application installs its run in,
// on the software rasteriser, as `test/replay_test.dart` plays it (the
// application opened as `test/support/sample.dart` opens it). Copied into
// `apps/flutter3d_demo_hollow/test/tape_parity/` for its run by
// `tool/digest_platforms.sh versioned`, which compares the lines across
// targets.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_hollow/main.dart';
import 'package:flutter3d_demo_hollow/src/show.dart';
import 'package:flutter3d_demo_hollow/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show replayDemoOnLoop;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

import 'digests.dart';
import 'staged_io.dart' if (dart.library.js_interop) 'staged_web.dart';

void main() {
  testWidgets('valley on the core', (WidgetTester tester) async {
    final text = await tester.runAsync(() async {
      await loadPhysicsCore(url: stagedCoreUrl);
      await startPhysics(asked: 'native');
      return readStaged('valley.f3drun');
    });
    final demo = Demo.fromJson(jsonDecode(text!) as Map<String, Object?>);
    print('parity physics ${usePhysics().name}');
    serveStagedAssets();
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ({HollowRun run, EngineLoop loop})? opened;
    await tester.pumpWidget(
      HollowApp(
        device: CpuDevice(
          width: 96,
          height: 54,
          shaders: CpuShaderLibrary(<String, CpuStage>{
            ...builtinCpuShaders(),
            'Liquid': cpuUnlitStage,
          }),
          materialCompiler: materialLanguageCompiler,
        ),
        show: HollowShowSettings.off,
        onRun: (run, loop) => opened = (run: run, loop: loop),
      ),
    );
    // Real time, not the test clock, is what laying the valley waits on: see
    // dive_test.dart. Up to two and a half minutes of it.
    for (var round = 0; round < 600 && opened == null; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (opened == null) {
      // Printed rather than only failed with: a browser's test runner shows
      // a widget test's exception in the page's console, not here. The
      // application writes why it did not open on the screen.
      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | ');
      print('parity valley never opened: ${tester.takeException()}; $shown');
    }
    expect(opened, isNotNull, reason: 'the valley never opened');
    final (:run, :loop) = opened!;

    final lines = DigestLines('valley')..start(demo.start.toJson());
    var steps = 0;
    final observing = loop.onStepEnd((StepEventSummary summary) {
      if (summary.resimulated) return;
      steps++;
      lines.after(steps, () => run.save().toJson());
    });
    final kept = replayDemoOnLoop(
      demo: demo,
      loop: loop,
      part: 'hollow.run',
      simulation: hollowSimulation,
      actions: HollowActions.set,
    );
    observing.cancel();
    lines
      ..end(steps, run.save().toJson())
      ..printAll();
    expect(kept.steps, demo.tape.steps);
    expect(steps, kept.steps);
    expect(kept.divergence, isNull);
    expect(kept.eventDivergence, isNull);
    await tester.pumpWidget(const SizedBox());
    await letSpeakersSettle(tester);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
