/// `Scene3D(semantics: true)` announces its children by their
/// `semanticsLabel`, at the rectangle each covers, refreshed as the camera
/// moves.
///
///     flutter test test/scene3d_semantics_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 160,
  height: 120,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

final engine.RenderMaterial _grey = engine.RenderMaterial(
  baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0),
);

Future<void> _pump(
  WidgetTester tester,
  List<Widget> children, {
  bool semantics = true,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 160,
          height: 120,
          child: Scene3D(
            semantics: semantics,
            device: DeviceSettings(device: _device(), presenter: _noPresenter),
            view: const ViewSettings(
              frames: FrameDemand.onRequest,
              warmUp: false,
              settings: RenderSettings(bloom: BloomSettings(enabled: false)),
            ),
            children: children,
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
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

  testWidgets('a labelled mesh is announced where it stands', (tester) async {
    // Mutation: leave `announce` out of `_applyAll`, and the screen reader
    // finds nothing in the scene.
    final handle = tester.ensureSemantics();
    await _pump(tester, <Widget>[
      Mesh3D(shape: CuboidShape(), material: _grey, semanticsLabel: 'crate'),
      Mesh3D(
        shape: CuboidShape(),
        material: _grey,
        position: Vector3(30.0, 0.0, 0.0),
      ),
    ]);
    final crate = find.bySemanticsLabel('crate');
    expect(crate, findsOneWidget);
    expect(tester.getRect(crate).center.dx, closeTo(400.0, 1.0));
    expect(tester.getRect(crate).center.dy, closeTo(300.0, 1.0));
    handle.dispose();
  });

  testWidgets('follows the camera when it moves', (tester) async {
    // Mutation: project once, when the announcement is made, and the focus
    // ring stays where the crate was before the orbit turned.
    final handle = tester.ensureSemantics();
    final orbit = OrbitCamera3DController();
    addTearDown(orbit.dispose);
    await _pump(tester, <Widget>[
      OrbitCamera3D(distance: 5.0, pitch: 0.0, controller: orbit),
      Mesh3D(shape: CuboidShape(), material: _grey, semanticsLabel: 'crate'),
    ]);
    final crate = find.bySemanticsLabel('crate');
    final before = tester.getRect(crate).center;
    orbit.flyTo(
      target: const WorldPosition(1.0, 0.0, 0.0),
      duration: Duration.zero,
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(tester.getRect(crate).center.dx, lessThan(before.dx - 5.0));
    handle.dispose();
  });

  testWidgets('a label taken away is no longer announced', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, <Widget>[
      Mesh3D(
        key: const ValueKey<String>('m'),
        shape: CuboidShape(),
        material: _grey,
        semanticsLabel: 'crate',
      ),
    ]);
    expect(find.bySemanticsLabel('crate'), findsOneWidget);
    await _pump(tester, <Widget>[
      Mesh3D(
        key: const ValueKey<String>('m'),
        shape: CuboidShape(),
        material: _grey,
      ),
    ]);
    expect(find.bySemanticsLabel('crate'), findsNothing);
    handle.dispose();
  });

  testWidgets('off by default: nothing is announced', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, <Widget>[
      Mesh3D(shape: CuboidShape(), material: _grey, semanticsLabel: 'crate'),
    ], semantics: false);
    expect(find.bySemanticsLabel('crate'), findsNothing);
    handle.dispose();
  });

  testWidgets('a model is announced once it is in, by its bounds', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, <Widget>[
      Model3D(
        load: (GraphicsDevice device) async =>
            ModelAsset.fromMesh(device, CuboidShape().build(), name: 'hull'),
        semanticsLabel: 'boat',
      ),
    ]);
    expect(find.bySemanticsLabel('boat'), findsOneWidget);
    handle.dispose();
  });
}
