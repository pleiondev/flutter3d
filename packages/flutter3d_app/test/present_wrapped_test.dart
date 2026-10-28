/// A device run under `ValidatingDevice` draws a frame and is shown, through
/// the platform's registry, by its backend's own presenter.
///
///     flutter test test/present_wrapped_test.dart
///
/// The registry used to match presenters on the device alone, so a
/// validator an opener handed back opened, drew, and could not be shown:
/// "run it under ValidatingDevice" could not be watched in a real view.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/cpu_frame_presenter.dart' show CpuFrame;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show ValidatingDevice;
import 'package:flutter3d_hardware/trace.dart' show RecordingDevice;
import 'package:flutter_test/flutter_test.dart';

CpuDevice _cpu() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// One frame of an empty scene drawn on [device], shown through the
/// platform's presenters.
Future<void> _drawAndShow(WidgetTester tester, GraphicsDevice device) async {
  final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
  final renderer = Renderer.create(device: device);
  final frame = renderer.render(
    width: 16,
    height: 9,
    scene: Scene()..add(camera),
    views: <CameraView>[CameraView(camera: camera)],
  );
  final shown = presentFrame(device, frame.frame, registry: platformDevices());
  expect(shown, isA<CpuFrame>());
  await tester.pumpWidget(
    Directionality(textDirection: TextDirection.ltr, child: shown),
  );
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('a validated device is shown as the backend it wraps', (
    WidgetTester tester,
  ) async {
    // Mutation: drop the `presented` question from `presenterFor`, and
    // presentFrame throws "no presenter added for ValidatingDevice".
    final violations = <Object>[];
    await _drawAndShow(
      tester,
      ValidatingDevice(_cpu(), onViolation: violations.add),
    );
    expect(violations, isEmpty);
  });

  testWidgets('a recorder around the validator is shown the same way', (
    WidgetTester tester,
  ) async {
    await _drawAndShow(tester, RecordingDevice(ValidatingDevice(_cpu())));
  });
}
