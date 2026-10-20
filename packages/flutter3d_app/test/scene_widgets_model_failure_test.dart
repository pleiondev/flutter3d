/// A `Model3D` that will not load says so in the widget tree, not in the
/// zone: `onError`, `errorBuilder`, and the view's log when neither is set.
///
///     flutter test test/scene_widgets_model_failure_test.dart
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 32,
  height: 24,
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

Mesh3D _marker(String name) =>
    Mesh3D(shape: CuboidShape(), material: _grey, name: name);

Future<Scene3DController> _pump(
  WidgetTester tester,
  List<Widget> children, {
  EngineLog? log,
}) async {
  Scene3DController? controller;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Scene3D(
        device: DeviceSettings(device: _device(), presenter: _noPresenter),
        view: const ViewSettings(frames: FrameDemand.onRequest, warmUp: false),
        log: log,
        onCreated: (c) => controller = c,
        children: children,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return controller!;
}

Iterable<String?> _names(Scene3DController controller) =>
    controller.scene.meshes.map((MeshNode m) => m.name);

void main() {
  testWidgets('a model that will not load is handed to onError, and '
      'errorBuilder stands in for it', (tester) async {
    // Mutation: leave `_loadInto` with `try/finally` and no `catch`, and the
    // error goes to the zone, the test fails on it, and the placeholder
    // stays for ever.
    final failed = Completer<ModelAsset>();
    final failures = <Model3DFailure>[];
    final controller = await _pump(tester, <Widget>[
      Model3D(
        load: (GraphicsDevice device) => failed.future,
        placeholder: _marker('placeholder'),
        errorBuilder: (BuildContext context, Model3DFailure failure) =>
            _marker('broken'),
        onError: failures.add,
      ),
    ]);
    expect(_names(controller), <String?>['placeholder']);

    final trace = StackTrace.current;
    failed.completeError(const FormatException('not a model'), trace);
    await tester.pump();
    await tester.pump();
    expect(failures, hasLength(1));
    expect(failures.single.error, isA<FormatException>());
    // The load's own trace, not one taken where the failure was caught.
    expect(failures.single.stackTrace, same(trace));
    expect(_names(controller), <String?>['broken']);
  });

  testWidgets('with neither set, the failure goes to the view\'s log and '
      'the placeholder goes', (tester) async {
    // Mutation: report nothing when neither is set, and a model that never
    // appears leaves no word anywhere.
    final log = EngineLog();
    final records = <LogRecord>[];
    log.listen(records.add);
    final controller = await _pump(tester, <Widget>[
      Model3D(
        load: (GraphicsDevice device) async =>
            throw const FormatException('not a model'),
        placeholder: _marker('placeholder'),
      ),
    ], log: log);
    await tester.pump();
    await tester.pump();
    final errors = records.where((LogRecord r) => r.level == LogLevel.error);
    expect(errors, hasLength(1));
    expect(errors.single.error, isA<FormatException>());
    expect(_names(controller), isEmpty);
  });

  testWidgets('what a load gave up reaches the view\'s log as a warning', (
    tester,
  ) async {
    // Mutation: drop `_warn` from `_place` — a glTF whose lines were left
    // out loads and looks whole, and nobody hears why its edges are gone.
    const dropped =
        'meshes[0].primitives[0] uses lines; only triangle topologies are '
        'drawn.';
    final log = EngineLog();
    final records = <LogRecord>[];
    log.listen(records.add);
    await _pump(tester, <Widget>[
      Model3D(
        load: (GraphicsDevice device) => ModelAsset.fromDocument(
          const PlainModelDocument(warnings: <String>[dropped]),
          device: device,
        ),
      ),
    ], log: log);
    await tester.pump();
    await tester.pump();
    final warnings = records.where((r) => r.level == LogLevel.warning);
    expect(warnings.map((r) => r.message), <String>['Model3D: $dropped']);
  });

  testWidgets('a model gone while it loads says nothing when its load '
      'fails after', (tester) async {
    final failed = Completer<ModelAsset>();
    var told = 0;
    await _pump(tester, <Widget>[
      Model3D(
        load: (GraphicsDevice device) => failed.future,
        onError: (Model3DFailure failure) => told++,
      ),
    ]);
    await tester.pumpWidget(const SizedBox());
    failed.completeError(StateError('too late'), StackTrace.current);
    await tester.pump();
    expect(told, 0);
  });
}
