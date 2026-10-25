/// The bench's screen on a device that draws nothing: where its eye is
/// before any frame has been ticked, and that its view is opened once.
///
///     flutter test test/bench_screen_test.dart
@TestOn('vm')
library;

import 'package:chemlab/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: there is no backend to present a fake's frame.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

void main() {
  testWidgets('the eye looks at the bench before any frame is ticked', (
    tester,
  ) async {
    // **What the site's bench showed: the sky and nothing on it.** The view
    // draws on request until a liquid moves, and a view drawing on request
    // runs no `onBeforeFrame`, which was where the orbit was first made and
    // the eye put in its place. So the camera stood at the bench's top,
    // its near plane a decimetre out, past most of the glass, until the
    // bench was dragged.
    //
    // Mutation: drop `initState`'s `syncProjectionDepth`. The camera stays
    // at the origin with the default lens, and both expectations fail.
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: BenchScreen(
          device: DeviceSettings(
            device: FakeBackend(),
            presenter: _noPresenter,
          ),
        ),
      ),
    );
    final opened = tester.state(find.byType(Flutter3dView));
    for (var i = 0; i < 50 && find.text('Pour').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('Pour'), findsOneWidget, reason: 'the bench is up');

    final camera = tester
        .widget<Flutter3dView>(find.byType(Flutter3dView))
        .camera!;
    final target = Vector3(0.01, 0.034, 0);
    expect(camera.readPosition().distanceTo(target), closeTo(0.27, 1e-6));
    final lens = camera.projection as PerspectiveProjection;
    expect(lens.near, closeTo(0.0027, 1e-9));

    // **And the view that opened is the one drawing.** The label printer
    // arrives in front of it with the bench; with the view's slot unkeyed,
    // Flutter mounted a second view, a second device and a second bench.
    //
    // Mutation: drop the view's key. The state differs from the first.
    expect(find.byType(Flutter3dView), findsOneWidget);
    expect(tester.state(find.byType(Flutter3dView)), same(opened));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
