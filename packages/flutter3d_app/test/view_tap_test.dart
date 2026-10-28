/// An imperative view answers a tap: `Flutter3dView(onTap:)` and
/// `Flutter3dEngine.hitTest`.
///
///     flutter test test/view_tap_test.dart
///
/// A scene built with `onCreated` rather than as widgets had no way to ask
/// what a finger landed on: `Mesh3D.onTap` is `Scene3D`'s, and the view
/// under it took no tap at all.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const double _width = 160;
const double _height = 120;

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Offset get _middle => const Offset(400.0, 300.0);

/// A view of one box at the origin, the camera on the z axis looking at it.
Widget _view({
  required void Function(Flutter3dEngine engine) onCreated,
  void Function(Tap3D tap)? onTap,
  RenderSettings settings = const RenderSettings(),
  List<CameraView>? views,
}) {
  final device = CpuDevice(
    width: _width.toInt(),
    height: _height.toInt(),
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(
        width: _width,
        height: _height,
        child: Flutter3dView(
          camera: CameraNode()
            ..setPosition(0.0, 0.0, 5.0)
            ..lookAt(Vector3.zero()),
          device: DeviceSettings(device: device, presenter: _noPresenter),
          view: ViewSettings(
            settings: settings,
            views: views,
            frames: FrameDemand.onRequest,
            warmUp: false,
          ),
          onTap: onTap,
          onCreated: (Flutter3dEngine engine) {
            engine.scene.add(
              MeshNode(
                DeviceMesh.upload(engine.device, CuboidShape().build()),
                RenderMaterial(baseColor: LinearColor(0.6, 0.6, 0.6, 1.0)),
                name: 'box',
              ),
            );
            onCreated(engine);
          },
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(800.0, 600.0);
    addTearDown(view.reset);
  });

  testWidgets('a tap on the box reaches onTap with what it hit', (
    tester,
  ) async {
    // Mutation: leave the view without a GestureDetector, or cast through
    // the wrong size — no tap, or one that misses the box.
    final taps = <Tap3D>[];
    await tester.pumpWidget(_view(onCreated: (_) {}, onTap: taps.add));
    await tester.pump();
    await tester.pump();
    await tester.tapAt(_middle, kind: PointerDeviceKind.mouse);
    expect(taps, hasLength(1));
    expect(taps.single.hit.node?.name, 'box');
    expect(taps.single.localPosition, const Offset(_width / 2, _height / 2));
    expect(taps.single.kind, PointerDeviceKind.mouse);
    // The front face, half a unit towards the camera.
    expect(taps.single.hit.point.z, closeTo(0.5, 1e-3));

    // A corner of the view sees past the box: nothing is called.
    await tester.tapAt(_middle + const Offset(_width / 2 - 2, _height / 2 - 2));
    expect(taps, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hitTest answers what is under a point of the view', (
    tester,
  ) async {
    Flutter3dEngine? engine;
    await tester.pumpWidget(_view(onCreated: (e) => engine = e));
    await tester.pump();
    await tester.pump();
    final hit = engine!.hitTest(
      const Offset(_width / 2, _height / 2),
      kind: PointerDeviceKind.stylus,
    );
    expect(hit, isNotNull);
    expect(hit!.hit.node?.name, 'box');
    expect(hit.kind, PointerDeviceKind.stylus);
    expect(engine!.hitTest(const Offset(1, 1)), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cast passes through what the view\'s section cut takes '
      'away', (tester) async {
    // Mutation: cast without the view's clipping, and the front face, which
    // the cut took away, still answers.
    Flutter3dEngine? engine;
    final taps = <Tap3D>[];
    await tester.pumpWidget(
      _view(
        onCreated: (e) => engine = e,
        onTap: taps.add,
        // Keeps z ≤ 0: the front half of the box, towards the camera, goes.
        settings: RenderSettings(
          clipping: ClippingSettings(
            planes: <ClipPlane>[ClipPlane(normal: Vector3(0, 0, -1))],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // The far face, which the cut opened to view, answers in place of the
    // near one.
    final hit = engine!.hitTest(const Offset(_width / 2, _height / 2));
    expect(hit!.hit.point.z, closeTo(-0.5, 1e-3));
    await tester.tapAt(_middle);
    expect(taps, hasLength(1));
    expect(taps.single.hit.point.z, closeTo(-0.5, 1e-3));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('with several views a tap casts through the pane under it', (
    tester,
  ) async {
    // Mutation: cast through the engine's camera across the whole view, as
    // the view did, and a tap in the middle of the right pane misses the
    // box that pane shows; drop the pane's offset, and the ray leaves from
    // the wrong side of its camera.
    final west = CameraView(
      camera: CameraNode()
        ..setPosition(0.0, 0.0, 5.0)
        ..lookAt(Vector3.zero()),
      viewportFraction: const ViewportRect(0.0, 0.0, 0.5, 1.0),
    );
    final east = CameraView(
      camera: CameraNode()
        ..setPosition(10.0, 0.0, 5.0)
        ..lookAt(Vector3(10.0, 0.0, 0.0)),
      viewportFraction: const ViewportRect(0.5, 0.0, 0.5, 1.0),
    );
    Flutter3dEngine? engine;
    final taps = <Tap3D>[];
    await tester.pumpWidget(
      _view(
        onCreated: (Flutter3dEngine e) {
          engine = e;
          e.scene.add(
            MeshNode(
              DeviceMesh.upload(e.device, CuboidShape().build()),
              RenderMaterial(baseColor: LinearColor(0.6, 0.6, 0.6, 1.0)),
              name: 'far box',
            )..setPosition(10.0, 0.0, 0.0),
          );
        },
        onTap: taps.add,
        views: <CameraView>[west, east],
      ),
    );
    await tester.pump();
    await tester.pump();
    final left = engine!.hitTest(const Offset(_width / 4, _height / 2));
    expect(left?.hit.node?.name, 'box');
    final right = engine!.hitTest(const Offset(_width * 3 / 4, _height / 2));
    expect(right?.hit.node?.name, 'far box');
    expect(right!.hit.point.z, closeTo(0.5, 1e-3), reason: 'its front face');
    await tester.tapAt(_middle + const Offset(_width / 4, 0.0));
    expect(taps.single.hit.node?.name, 'far box');
    await tester.pumpWidget(const SizedBox());
  });
}
