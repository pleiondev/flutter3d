/// What two live views may share: a renderer, a scene, and on the web not a
/// device.
///
///     flutter test test/view_sharing_test.dart
///
/// Two views borrowing one `Renderer` each draw their own scene, through
/// their own `CameraView`: the frame the renderer answers is the view's until
/// that view's next frame. One `Scene` under two views is drawn by both,
/// each through its own camera. On the web a device is one canvas, shown in
/// one place, and a second live view on it is refused by name
/// (`ShownDevices`).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/view/shown_devices.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 16;

CpuDevice _device() => CpuDevice(
  width: _size,
  height: _size,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// A presenter that keeps the first pixel of every frame it is handed, read
/// when it is handed it, as a presenter shows it.
FramePresenter _keeping(List<List<double>> into) =>
    (
      GraphicsDevice device,
      TextureHandle frame, {
      BoxFit fit = BoxFit.fill,
      FilterQuality quality = FilterQuality.none,
    }) {
      final pixels = (frame.backend as CpuTexture).pixels;
      into.add(<double>[pixels[0], pixels[1], pixels[2]]);
      return const SizedBox.expand();
    };

Widget _pair(Widget a, Widget b) => Directionality(
  textDirection: TextDirection.ltr,
  child: Row(
    children: <Widget>[
      SizedBox(width: _size.toDouble(), height: _size.toDouble(), child: a),
      SizedBox(width: _size.toDouble(), height: _size.toDouble(), child: b),
    ],
  ),
);

void main() {
  setUp(() {
    TestWidgetsFlutterBinding
            .instance
            .platformDispatcher
            .views
            .first
            .devicePixelRatio =
        1.0;
  });

  testWidgets('two views borrowing one renderer each draw their own scene', (
    tester,
  ) async {
    // Mutation: draw every view through the first view's `CameraView`, or
    // hand the presenter the renderer's last frame rather than this one's —
    // both views show one colour.
    final device = _device();
    final renderer = Renderer.create(device: device);
    addTearDown(renderer.dispose);
    final red = <List<double>>[];
    final blue = <List<double>>[];
    Widget scene(LinearColor clear, List<List<double>> into) => Scene3D(
      clearColor: clear,
      device: DeviceSettings(
        device: device,
        renderer: renderer,
        presenter: _keeping(into),
      ),
      view: const ViewSettings(frames: FrameDemand.continuous, warmUp: false),
    );
    await tester.pumpWidget(
      _pair(
        scene(LinearColor(1.0, 0.0, 0.0, 1.0), red),
        scene(LinearColor(0.0, 0.0, 1.0, 1.0), blue),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(red, isNotEmpty);
    expect(blue, isNotEmpty);
    // The curve lifts the other channels a little; which one leads is the
    // scene's.
    for (final pixel in red) {
      expect(pixel[0], greaterThan(pixel[2] + 0.5));
    }
    for (final pixel in blue) {
      expect(pixel[2], greaterThan(pixel[0] + 0.5));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one scene under two views is drawn by both, each through its '
      'own camera', (tester) async {
    final device = _device();
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(baseColor: LinearColor(0.8, 0.8, 0.8, 1.0)),
        ),
      );
    final left = <List<double>>[];
    final right = <List<double>>[];
    final front = CameraNode()
      ..setPosition(0.0, 0.0, 4.0)
      ..lookAt(Vector3.zero());
    final side = CameraNode()
      ..setPosition(4.0, 0.0, 0.0)
      ..lookAt(Vector3.zero());
    Widget view(CameraNode camera, List<List<double>> into) => Flutter3dView(
      scene: scene,
      camera: camera,
      device: DeviceSettings(device: device, presenter: _keeping(into)),
      view: const ViewSettings(frames: FrameDemand.continuous, warmUp: false),
    );
    await tester.pumpWidget(_pair(view(front, left), view(side, right)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(left, isNotEmpty);
    expect(right, isNotEmpty);
    expect(front.scene, same(scene));
    expect(side.scene, same(scene));
    await tester.pumpWidget(const SizedBox());
  });

  test('where a device shows in one widget, a second live view on it is '
      'refused by name, and one let go may be shown again', () {
    // Mutation: claim without checking the holder — on the web the second
    // view takes the canvas from the first, which then shows nothing.
    final device = _device();
    final first = Object();
    final second = Object();
    final web = ShownDevices(oneWidgetPerDevice: true)..claim(device, first);
    expect(
      () => web.claim(device, second),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (DeviceUnavailableException e) => e.message,
          'message',
          contains('one canvas'),
        ),
      ),
    );
    web
      ..release(device, first)
      ..claim(device, second);

    final native = ShownDevices(oneWidgetPerDevice: false)
      ..claim(device, first)
      ..claim(device, second);
    expect(native.oneWidgetPerDevice, isFalse);
  });
}
