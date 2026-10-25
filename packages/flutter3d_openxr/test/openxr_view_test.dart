/// `Flutter3dView(xr:)` driving an `OpenXrSession` over the scripted
/// runtime on a device with real pixels: the runtime paces the view, each
/// frame goes into the runtime's images and comes back as its projection
/// layer, and the view's end ends the session in OpenXR's order.
///
///     flutter test test/openxr_view_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_openxr/flutter3d_openxr.dart';
import 'package:flutter3d_openxr/testing.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: the headset shows the frame, not the phone's screen.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

void main() {
  testWidgets('a headset paces the view and gets every frame back', (
    tester,
  ) async {
    final runtime = FakeOpenXrRuntime();
    final session = OpenXrSession(
      runtime: runtime,
      settings: const OpenXrSettings(pollInterval: Duration.zero),
    );
    final device = CpuDevice(
      width: 16,
      height: 8,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final recorder = InputTapeRecorder(seed: 1);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 16,
          height: 8,
          child: Flutter3dView(
            xr: XrSettings(
              session: session,
              swapchain: const XrSwapchainRequest(width: 8, height: 8),
            ),
            device: DeviceSettings(device: device, presenter: _noPresenter),
            view: const ViewSettings(warmUp: false),
            onCreated: (engine) => engine.loop.recorders.add(recorder),
          ),
        ),
      ),
    );
    // Few frames: each is drawn by the software rasteriser.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(microseconds: 11111));
    }
    expect(session.state, XrSessionState.focused);
    final ended = runtime.ended;
    expect(ended, isNotEmpty);
    final chain = runtime.swapchains.single;
    // One image of two layers, an eye each, in the frame's sRGB twin.
    expect(chain.create.arraySize, 2);
    expect(chain.create.format, endsWith('SRGB'));
    for (final end in ended.where((e) => e.layers.isNotEmpty)) {
      final layer = end.layers.single as OpenXrProjectionSubmit;
      expect(layer.swapchain, chain.id);
      expect(layer.views, hasLength(2));
    }
    // Mutation: release without writing and the runtime shows nothing.
    expect(chain.writtenLayers.map((l) => l.layer).toSet(), <int>{0, 1});
    expect(chain.held, isNull);
    // The frames' display times are the runtime's, in order.
    final times = <int>[for (final end in ended) end.displayTimeNanos];
    expect(times, orderedEquals(List<int>.of(times)..sort()));
    expect(
      recorder.tape.frames.expand((f) => f.external).map((i) => i.source),
      contains(XrPoseSources.head),
    );

    await tester.pumpWidget(const SizedBox());
    // The exit is read from the runtime's events, a poll at a time.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(session.state, XrSessionState.ended);
    expect(
      runtime.calls,
      containsAllInOrder(<String>[
        'xrRequestExitSession',
        'xrEndSession',
        'xrDestroyInstance',
      ]),
    );
  });
}
