/// A view says what it draws: `ext.flutter3d.render.parity` draws the
/// frame a `Flutter3dView` lays out again on the software reference, with
/// no `parityFrame` from the game.
///
///     flutter test test/view_parity_frame_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/diagnostics/drawn_frames.dart'
    show drawnFrameOf, gameRegisteredRenderExtensions;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

void main() {
  testWidgets('the frame a view lays out is the one parity draws', (
    tester,
  ) async {
    final device = FakeBackend();
    Flutter3dEngine? opened;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 32,
            height: 24,
            child: Flutter3dView(
              device: DeviceSettings(device: device, presenter: _noPresenter),
              view: const ViewSettings(
                warmUp: false,
                settings: RenderSettings(exposure: 0.5),
              ),
              onCreated: (engine) => opened = engine,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 17));
    final engine = opened!;

    // Mutation: drop the view's noteDrawnFrame, and a game that names no
    // parityFrame gets "nothing to compare" from a view that is drawing.
    final frame = drawnFrameOf(engine.renderer)!;
    expect(frame.scene, same(engine.scene));
    expect(frame.views.single.camera, same(engine.view.camera));
    final ratio = tester.view.devicePixelRatio;
    expect(
      (frame.width, frame.height),
      ((32 * ratio).round(), (24 * ratio).round()),
    );
    expect(frame.settings.exposure, 0.5);

    // And the software reference takes it as the game's own would be.
    final cpu = Renderer.create(
      device: CpuDevice(
        width: 32,
        height: 24,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      ),
    );
    addTearDown(cpu.dispose);
    final answer = await renderParity(cpu, frame, const <String, String>{});
    expect(answer['refused'], isNull);

    // A view that is gone answers nothing, not a disposed scene.
    await tester.pumpWidget(const SizedBox());
    expect(drawnFrameOf(engine.renderer), isNull);

    // The view's registration is not the game's: a game's own call is, and
    // from then on a view opening leaves the extensions where it put them.
    // Mutation: register from the view through registerRenderExtensions
    // alone, and the first view to open locks every later one out.
    expect(gameRegisteredRenderExtensions, isFalse);
    registerRenderExtensions(() => null);
    expect(gameRegisteredRenderExtensions, isTrue);
  });
}
