/// The open document in a `ModelViewer3D` — what the view-only build, and
/// so the share page, draws.
///
///     flutter test test/document_viewer_test.dart
library;

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:flutter3d_model_core/flutter3d_model_core.dart';
import 'package:flutter3d_modeler/src/ui/document_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

/// A project of [count] cubes, each a metre to the right of the last.
ModelProject _cubes(int count) {
  var project = const ModelProject();
  for (var i = 0; i < count; i++) {
    project = project.added(
      (int id) => ModelObject(
        id: id,
        name: 'cube $id',
        geometry: EditedGeometry(EditMesh.cuboid()),
        transform: Matrix4.translationValues(i * 1.5, 0.0, 0.0),
      ),
    );
  }
  return project;
}

CpuDevice _device() => CpuDevice(
  width: 64,
  height: 48,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: Center(child: SizedBox(width: 320, height: 240, child: child)),
  ),
);

/// Pumps, letting the decode run between frames, until [done] or two
/// seconds of it.
Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 80 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('the document is what the viewer loads, part for part', (
    tester,
  ) async {
    // Mutation: hand the viewer a path its decoders do not read — it fails
    // to load; write an empty project — it loads no meshes.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final device = _device();
    await tester.pumpWidget(
      _app(
        DocumentViewer(
          project: _cubes(2),
          name: 'two cubes',
          controller: controller,
          device: DeviceSettings(device: device, presenter: _noPresenter),
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    expect(controller.progress.hasFailed, isFalse);
    expect(controller.instance?.meshes, hasLength(2));
    expect(find.byType(ModelViewer3D), findsOneWidget);
    expect(
      tester.widget<ModelViewer3D>(find.byType(ModelViewer3D)).semanticsLabel,
      'two cubes',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('another project is loaded in place of the last', (tester) async {
    // Mutation: keep the bytes of the first project — the viewer keeps two
    // meshes; keep the path — it never loads again.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final device = _device();
    Widget viewer(ModelProject project) => _app(
      DocumentViewer(
        project: project,
        name: 'cubes',
        controller: controller,
        device: DeviceSettings(device: device, presenter: _noPresenter),
      ),
    );
    await tester.pumpWidget(viewer(_cubes(2)));
    await _settle(tester, () => controller.progress.isDone);
    final first = controller.instance;
    expect(first?.meshes, hasLength(2));

    await tester.pumpWidget(viewer(_cubes(3)));
    await _settle(
      tester,
      () =>
          controller.progress.isDone &&
          !identical(controller.instance, first) &&
          controller.instance != null,
    );
    expect(controller.instance?.meshes, hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the same project is not written again on a rebuild', (
    tester,
  ) async {
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final device = _device();
    final project = _cubes(1);
    Widget viewer(RenderSettings settings) => _app(
      DocumentViewer(
        project: project,
        name: 'cube',
        controller: controller,
        settings: settings,
        device: DeviceSettings(device: device, presenter: _noPresenter),
      ),
    );
    await tester.pumpWidget(viewer(const RenderSettings()));
    await _settle(tester, () => controller.progress.isDone);
    final source = tester
        .widget<ModelViewer3D>(find.byType(ModelViewer3D))
        .source;
    final instance = controller.instance;
    // A new shading mode is new settings on the same document.
    await tester.pumpWidget(viewer(const RenderSettings(wireframe: true)));
    await tester.pump();
    expect(
      tester.widget<ModelViewer3D>(find.byType(ModelViewer3D)).source,
      source,
    );
    expect(
      tester
          .widget<ModelViewer3D>(find.byType(ModelViewer3D))
          .view
          .settings
          .wireframe,
      isTrue,
    );
    expect(identical(controller.instance, instance), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
