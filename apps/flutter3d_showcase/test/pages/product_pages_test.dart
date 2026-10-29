/// The product pages as a visitor sees them, the claims the page loop
/// cannot make because they live in widgets: `model-viewer` shows its
/// poster until the model lands and then turns on its turntable, reads the
/// robot over the network from beside the page when it is served from an
/// address, and `hotspots` flies the camera to the part a tapped label
/// names.
///
///     flutter test test/pages/product_pages_test.dart
@Tags(['golden', 'skip_very_good_optimization'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter3d/flutter3d.dart' show AssetProgress, Vector3;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/pages/view_input/hotspots.dart';
import 'package:flutter3d_showcase/pages/widgets_misc/model_viewer.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_stage.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/registry/registry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

Future<void> _visit(WidgetTester tester, DemoBuilder build) async {
  tester.view.physicalSize = const Size(800, 450);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final declined = ValueNotifier<List<String>>(const <String>[]);
  addTearDown(declined.dispose);
  await tester.pumpWidget(
    DeviceScope(
      holder: DeviceHolder(open: () async => cpuDevice()),
      child: MaterialApp(
        home: Scaffold(
          body: DemoStage(build: build, declined: declined),
        ),
      ),
    ),
  );
}

/// Pumps, letting real work run between frames, until [done] or [rounds]
/// rounds of it.
Future<void> _settle(
  WidgetTester tester,
  bool Function() done, {
  int rounds = 120,
}) async {
  for (var i = 0; i < rounds && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// How far the orbit's target is from the shade's label.
double _toShade(HotspotsDemo demo) {
  final target = demo.orbit.target;
  return Vector3(
    target.x,
    target.y,
    target.z,
  ).distanceTo(Vector3(0.0, 0.95, 0.42));
}

void main() {
  testWidgets('model-viewer shows its poster, then the model on a turntable', (
    tester,
  ) async {
    await _visit(tester, kDemos['model-viewer']!);
    await _settle(
      tester,
      () => find.byType(ModelViewer3D).evaluate().isNotEmpty,
    );
    final viewer = tester.widget<ModelViewer3D>(find.byType(ModelViewer3D));
    final controller = viewer.controller!;
    // Mutation: drop `placeholder:` from the page. The poster is then
    // never found while the model loads.
    if (!controller.progress.isDone) {
      expect(find.text('RobotExpressive'), findsOneWidget);
    }
    await _settle(tester, () => controller.progress.isDone, rounds: 400);
    expect(controller.progress.isDone, isTrue);
    expect(controller.progress.hasFailed, isFalse);
    expect(controller.instance, isNotNull);
    expect(find.text('RobotExpressive'), findsNothing);
    // Mutation: pass `autoRotate: false`. The orbit does not turn.
    expect(controller.orbit.isAutoRotating, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('model-viewer served from an address', () {
    HttpOverrides? overrides;

    setUp(() {
      // The test binding answers every request with 400; this group talks
      // to a server of its own on the loopback, standing in for the site.
      overrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() => HttpOverrides.global = overrides);

    testWidgets('reads the robot over HTTP from beside the page', (
      tester,
    ) async {
      const robot = 'packages/flutter3d_samples/assets/RobotExpressive.glb';
      final glb = (await rootBundle.load(robot)).buffer.asUint8List();
      final asked = <String>[];
      final server = (await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      addTearDown(() => tester.runAsync(() => server.close(force: true)));
      server.listen((HttpRequest request) async {
        asked.add(request.uri.path);
        if (request.uri.path == '/showcase/assets/$robot') {
          request.response
            ..contentLength = glb.length
            ..add(glb);
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      // What `Uri.base` is in a browser on the site: the showcase's page,
      // its route after the hash.
      final page = Uri.parse(
        'http://127.0.0.1:${server.port}/showcase/#/p/model-viewer',
      );
      final demo = ModelViewerDemo(base: page);
      expect(
        demo.source,
        'http://127.0.0.1:${server.port}/showcase/assets/$robot',
      );

      await _visit(tester, () => demo);
      await _settle(
        tester,
        () => find.byType(ModelViewer3D).evaluate().isNotEmpty,
      );
      final controller = tester
          .widget<ModelViewer3D>(find.byType(ModelViewer3D))
          .controller!;
      final heard = <ModelViewerProgress>[];
      void hear() => heard.add(controller.progress);
      controller.addListener(hear);
      addTearDown(() => controller.removeListener(hear));
      await _settle(
        tester,
        () => controller.progress.isDone || controller.progress.hasFailed,
        rounds: 400,
      );
      // Mutation: read the robot as the app's asset whatever `base` says.
      // The server is then never asked and the bytes are never counted.
      expect(asked, contains('/showcase/assets/$robot'));
      expect(controller.progress.hasFailed, isFalse);
      expect(controller.progress.isDone, isTrue);
      expect(controller.instance, isNotNull);
      final counted = heard
          .map((ModelViewerProgress p) => p.bytes)
          .whereType<AssetProgress>()
          .toList();
      expect(counted, isNotEmpty, reason: 'the bytes were counted');
      expect(counted.last.received, glb.length);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('hotspots flies to the part a tapped label names', (
    tester,
  ) async {
    final demo = HotspotsDemo();
    await _visit(tester, () => demo);
    await _settle(
      tester,
      () => demo.orbit.isAttached && find.text('Shade').evaluate().isNotEmpty,
    );
    expect(demo.orbit.isMoving, isFalse);
    // Mutation: hand the label no `onTap`, or make `look` frame the lamp
    // for every option. The orbit then never starts towards the shade.
    await tester.tap(find.text('Shade'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(demo.lookAt, 1);
    expect(demo.orbit.isMoving, isTrue);
    // A little way into the flight the camera is closer to the shade than
    // it started: the ease heads for the label's point.
    final before = _toShade(demo);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_toShade(demo), lessThan(before));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
