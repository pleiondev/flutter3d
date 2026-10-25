/// The viewer tools' pages: the transform gizmo page answers a real pointer
/// (a drag that starts on a handle moves the lamp, one that starts off it
/// turns the camera, and a tap on the painted navigation cube swings the
/// camera to that region), and the viewer kit page cuts its gearbox by the
/// sections it chose or a bookmark brought.
///
///     flutter test test/pages/viewer_tools_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/pages/view_input/transform_gizmo.dart';
import 'package:flutter3d_showcase/pages/view_input/viewer_kit.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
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

Future<void> _frames(
  WidgetTester tester,
  int count, {
  Duration step = const Duration(milliseconds: 16),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(step);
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
    // The same 640 ms of the swing in a quarter of the frames: each frame
    // is drawn in software, about a second apiece on a busy machine.
    await _frames(tester, 10, step: const Duration(milliseconds: 64));
    // Straight down, as far as the orbit's own limit lets it look.
    expect(
      orbit.pitch,
      closeTo(view.pitch.clamp(orbit.minPitch, orbit.maxPitch), 1e-3),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('the viewer kit page cuts by the section chosen, and by the one a '
      'bookmark brings', () async {
    // Mutation: return the default settings from the page, and nothing is
    // cut whatever is chosen.
    final run = await DemoRun.start(cpuDevice(), ViewerKitDemo());
    try {
      ClippingSettings clipping() => run.demo.settings(run.context).clipping;
      T control<T extends DemoControl>(String label) => run.demo
          .controls(run.context)
          .whereType<T>()
          .firstWhere((c) => c.label == label);

      expect(clipping().enabled, isFalse, reason: 'nothing is cut at first');
      control<ChoiceControl>('Section').onChanged(1);
      expect(clipping().planes, hasLength(1));
      expect(clipping().box, isNull);
      // The front of the housing is cut away, its back stays.
      expect(clipping().clips(const WorldPosition(0, 0, 0.5)), isTrue);
      expect(clipping().clips(const WorldPosition(0, 0, -0.5)), isFalse);

      control<ChoiceControl>('Section').onChanged(0);
      control<ChoiceControl>('View').onChanged(1);
      expect(clipping().box, isNotNull, reason: 'the bookmark\'s box');
      expect(control<ChoiceControl>('Section').index(), 2);
      expect(run.render(160, 90).drawCalls, greaterThan(0));
    } finally {
      run.dispose();
    }
  });
}
