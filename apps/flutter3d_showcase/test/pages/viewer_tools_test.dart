/// The transform gizmo page answers a real pointer: a drag that starts on a
/// handle moves the lamp, one that starts off it turns the camera, and a tap
/// on the painted navigation cube swings the camera to that region.
///
///     flutter test test/pages/viewer_tools_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/pages/view_input/transform_gizmo.dart';
import 'package:flutter3d_showcase/src/demo/demo_stage.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

Future<void> _visit(WidgetTester tester) async {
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
          body: DemoStage(build: TransformGizmoDemo.new, declined: declined),
        ),
      ),
    ),
  );
  await _frames(tester, 10);
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The page's orbit, read off the cube that turns it.
OrbitController _orbit(WidgetTester tester) =>
    tester.widget<NavCubeButton>(find.byType(NavCubeButton)).orbit;

void main() {
  testWidgets('a drag from the X arrow moves the lamp in whole steps, and a '
      'drag from empty floor turns the camera instead', (tester) async {
    // Mutation: drop the stage's pointerDown call, and the drag turns the
    // camera while the lamp stays put.
    await _visit(tester);
    final orbit = _orbit(tester);
    final camera = orbit.node as CameraNode;
    final lamp = camera.scene!.root.findByName('lamp')!;
    final picture = tester.getRect(find.byType(DemoStage)).topLeft;
    // The stage lays the panel beside the viewport; the viewport is what is
    // left of the 800 pixels.
    final stage = tester.getSize(find.byType(DemoStage));
    final viewport = Size(stage.width - 280, stage.height);
    Offset onScreen(Vector3 p) {
      final at = projectPoint(
        camera.viewProjection(viewport.width / viewport.height),
        p,
        width: viewport.width,
        height: viewport.height,
      )!;
      return picture + Offset(at.x, at.y);
    }

    final pivot = lamp.readScenePosition();
    // Most of the way along the X arrow, which is 96 pixels long whatever
    // the distance; then 0.6 m further along X, as the screen shows it.
    final start = onScreen(pivot);
    final along = onScreen(pivot + Vector3(1, 0, 0)) - start;
    final grab = start + along / along.distance * 80;
    final yaw = orbit.yaw;
    await tester.dragFrom(grab, along * 0.6);
    await _frames(tester, 2);
    final moved = lamp.readPosition().x;
    expect(moved, greaterThan(0.2), reason: 'the lamp follows the arrow');
    expect((moved / 0.25 - (moved / 0.25).round()).abs(), lessThan(1e-6));
    expect(orbit.yaw, yaw, reason: 'a claimed drag leaves the camera');

    // A drag across the floor's far corner is nobody's handle.
    await tester.dragFrom(picture + const Offset(40, 400), const Offset(60, 0));
    await _frames(tester, 2);
    expect(lamp.readPosition().x, moved);
    expect(orbit.yaw, isNot(yaw));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a tap on the painted cube swings the camera to the region '
      'under it', (tester) async {
    // Mutation: hit-test the cube with y pointing down, and the tap on its
    // upper part looks from below.
    await _visit(tester);
    final orbit = _orbit(tester);
    final cube = tester.getRect(find.byType(NavCubeButton));
    // A little above the middle, on the top face the camera sees from its
    // default height.
    final local = Offset(cube.width / 2, cube.height * 0.3);
    final region = NavCubeButton.regionAt(local, cube.size, orbit)!;
    expect(region.y, 1, reason: 'the upper part of the cube is its top');
    final view = region.view(currentYaw: orbit.yaw);
    await tester.tapAt(cube.topLeft + local);
    await _frames(tester, 40);
    // Straight down, as far as the orbit's own limit lets it look.
    expect(
      orbit.pitch,
      closeTo(view.pitch.clamp(orbit.minPitch, orbit.maxPitch), 1e-3),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
