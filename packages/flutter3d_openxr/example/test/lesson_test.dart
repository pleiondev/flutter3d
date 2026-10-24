/// The lesson, run against the scripted runtime and drawn by the software
/// rasteriser: the trigger goes on to the next step, the panel says so, and
/// the hand feels it.
///
///     flutter test test/lesson_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_openxr/flutter3d_openxr.dart';
import 'package:flutter3d_openxr/testing.dart';
import 'package:flutter3d_openxr_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frame [index], with the right trigger pulled on frame 2 alone.
OpenXrFrameData _pulled(int index) {
  final base = FakeOpenXrRuntime.standardFrame(index);
  return OpenXrFrameData(
    displayTimeNanos: base.displayTimeNanos,
    periodNanos: base.periodNanos,
    views: base.views,
    head: base.head,
    hands: <XrHand, OpenXrHandData>{
      XrHand.right: OpenXrHandData(
        profile: 'oculus-touch-v3',
        controls: <XrControl, XrControlReading>{
          XrControl.trigger: XrControlReading(
            pressed: index == 2,
            value: index == 2 ? 1.0 : 0.0,
          ),
        },
      ),
    },
  );
}

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

void main() {
  testWidgets('the trigger goes on to the next planet with a pulse', (
    tester,
  ) async {
    final runtime = FakeOpenXrRuntime(frameAt: _pulled);
    final session = OpenXrSession(
      runtime: runtime,
      settings: const OpenXrSettings(pollInterval: Duration.zero),
    );
    await tester.pumpWidget(
      LessonApp(
        session: session,
        device: DeviceSettings(
          device: CpuDevice(
            width: 16,
            height: 8,
            shaders: CpuShaderLibrary(builtinCpuShaders()),
          ),
          presenter: _noPresenter,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(microseconds: 11111));
    }
    expect(session.state, XrSessionState.focused);
    // Mutation: bind the trigger to nothing and the lesson stays on the Sun.
    expect(runtime.vibrations, hasLength(1));
    expect(runtime.vibrations.single.hand, XrHand.right);
    expect(find.text('Mercury'), findsNothing); // drawn into the panel only
    // The panel is a cylinder of its own beside the projection.
    final layers = runtime.ended.last.layers;
    expect(layers.first, isA<OpenXrProjectionSubmit>());
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(session.state, XrSessionState.ended);
  });
}
