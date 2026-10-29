// The dive's tape (`dive.f3drun`, under `reefSimulation`) played back on
// the core through the loop the application installs its run in, on the
// software rasteriser, as `test/replay_test.dart` plays it (the application
// opened as `test/support/sample.dart` opens it). Copied into
// `apps/flutter3d_demo_reef/test/tape_parity/` for its run by
// `tool/digest_platforms.sh versioned`, which compares the lines across
// targets.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_reef/main.dart';
import 'package:flutter3d_demo_reef/src/showcase.dart';
import 'package:flutter3d_demo_reef/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show replayDemoOnLoop;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

import 'digests.dart';
import 'staged_io.dart' if (dart.library.js_interop) 'staged_web.dart';

void main() {
  testWidgets('dive on the core', (WidgetTester tester) async {
    final text = await tester.runAsync(() async {
      await loadPhysicsCore(url: stagedCoreUrl);
      await startPhysics(asked: 'native');
      return readStaged('dive.f3drun');
    });
    final demo = Demo.fromJson(jsonDecode(text!) as Map<String, Object?>);
    print('parity physics ${usePhysics().name}');
    serveStagedAssets();
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 0.12;
    addTearDown(tester.view.reset);
    ({ReefRun run, EngineLoop loop})? opened;
    // The first errors, kept whole: a browser run reports only their count.
    final firstErrors = <String>[];
    final reported = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (firstErrors.length < 2) {
        firstErrors.add(
          '${details.exceptionAsString()}\n'
          '${details.stack.toString().split('\n').take(12).join('\n')}',
        );
      }
      reported?.call(details);
    };
    await tester.pumpWidget(
      ReefApp(
        device: CpuDevice(
          width: 96,
          height: 54,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
          materialCompiler: materialLanguageCompiler,
        ),
        showcase: ReefShowcase.off,
        onRun: (run, loop) => opened = (run: run, loop: loop),
      ),
    );
    // Real time, not the test clock, is what laying the reef waits on: the
    // looks and the elements load and compile on the software rasteriser,
    // which under a browser's debug compiler takes far longer than on the
    // VM. Up to two and a half minutes of it, then the reason is printed.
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
      print('parity dive never opened: ${tester.takeException()}; $shown');
    }
    FlutterError.onError = reported;
    for (final error in firstErrors) {
      print('parity dive error: $error');
    }
    expect(opened, isNotNull, reason: 'the reef was never laid');
    final (:run, :loop) = opened!;

    final lines = DigestLines('dive')..start(demo.start.toJson());
    var steps = 0;
    final observing = loop.onStepEnd((StepEventSummary summary) {
      if (summary.resimulated) return;
      steps++;
      lines.after(steps, () => run.save().toJson());
    });
    final kept = replayDemoOnLoop(
      demo: demo,
      loop: loop,
      part: 'reef.run',
      simulation: reefSimulation,
      actions: ReefActions.set,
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
