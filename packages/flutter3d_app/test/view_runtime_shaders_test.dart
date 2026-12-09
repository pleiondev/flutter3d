/// A data plugin draws under a bare `Flutter3dView`: the view builds the
/// run-time shaders its materials and render steps compile through from the
/// device it opened, and an application's own still wins.
///
/// The plugin is the runtime example's Wasm render sample,
/// `flutter3d_plugin_runtime/example/plugin/acme_pulse.f3dplugin`: a render
/// step written in the material language, driven by a render module.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_app/src/view/runtime_shaders_native.dart' as native;
import 'package:flutter3d_app/src/view/runtime_shaders_web.dart' as web;
import 'package:flutter3d_app/src/view/view_runtime_shaders.dart';
import 'package:flutter3d_core/data_plugins.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart';
import 'package:flutter_test/flutter_test.dart';

const String _example = '../flutter3d_plugin_runtime/example/plugin';

/// The sample's render step, under its plugin's id.
const String _step = 'acme_sample.pulse.beat';

Uint8List _file(String name) => File('$_example/$name').readAsBytesSync();

/// The runtime example's render sample, read as an application reads it.
Future<DataPlugin> _pulse() =>
    DataPluginLoader(sections: DataSections(renderDataSections)).load(
      utf8.decode(_file('acme_pulse.f3dplugin')),
      MemoryPluginSource(<String, Uint8List>{
        'pulse.wasm': _file('pulse.wasm'),
        'pulse.f3dmat': _file('pulse.f3dmat'),
      }),
    );

/// The engine's GLSL headers off this checkout's disk, as the asset a
/// build writes them to holds them.
ByteData _headers() {
  final root = Directory('../flutter3d_shaders/shaders');
  final headers = <String, String>{
    for (final file in root.listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.glsl'))
        file.path.substring(root.path.length + 1).replaceAll(r'\', '/'): file
            .readAsStringSync(),
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(headers))).buffer
      .asByteData();
}

/// Shows nothing: the test reads the renderer, not the screen.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Widget _view(
  GraphicsDevice device,
  DataPlugin plugin, {
  Renderer? renderer,
  List<PluginRegistry> registries = const <PluginRegistry>[],
  required void Function(Flutter3dEngine engine) onCreated,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(
    width: 32,
    height: 24,
    child: Flutter3dView(
      device: DeviceSettings(
        device: device,
        renderer: renderer,
        presenter: _noPresenter,
      ),
      view: const ViewSettings(frames: FrameDemand.onRequest),
      plugins: PluginSettings(
        plugins: <Flutter3dPlugin>[plugin],
        registries: registries,
      ),
      onCreated: onCreated,
    ),
  ),
);

/// What the view's run-time shaders for [backend] made of the sample: the
/// registry, the bundles it loaded, the assets it asked for and what it
/// warned of.
final class _Built {
  _Built(this.shaders, this.loaded, this.asked, this.warnings);

  final RuntimeShaders shaders;
  final List<ShaderBundle> loaded;
  final List<String> asked;
  final List<String> warnings;
}

/// The sample installed in a loop over the run-time shaders the view builds
/// for [backend], made by [build], with [assets] as the application's.
Future<_Built> _built(
  BackendId backend, {
  required RuntimeShadersBuild build,
  Map<String, ByteData> assets = const <String, ByteData>{},
  WebGpuSectionStages? webGpuStages,
}) async {
  // A device that offers the stages it was opened over, as WebGPU's does.
  final device = FakeBackend(
    extensions: <DeviceExtension>[
      if (webGpuStages != null) WebGpuEngineStages(webGpuStages),
    ],
  );
  final renderer = Renderer.create(device: device);
  final loaded = <ShaderBundle>[];
  final asked = <String>[];
  final warnings = <String>[];
  final shaders = await viewRuntimeShaders(
    backend: backend,
    loadShaders: (ByteData bytes) {
      loaded.add(ShaderBundle.decode(bytes));
      return device.loadShaders(bytes);
    },
    addMaterials: renderer.renderSteps.addMaterials,
    read: (String asset) async {
      asked.add(asset);
      return assets[asset];
    },
    warn: (String message, Object error) => warnings.add(message),
    device: device,
    build: build,
  );
  EngineLoop(
    input: InputState(),
    backend: backend,
    registries: <PluginRegistry>[renderer.renderSteps, shaders],
    plugins: <Flutter3dPlugin>[await _pulse()],
  );
  await shaders.settled;
  return _Built(shaders, loaded, asked, warnings);
}

void main() {
  testWidgets('the runtime example\'s data plugin draws under a bare view on '
      'the software rasteriser', (tester) async {
    // Mutation: build the loop without run-time shaders of the view's own.
    // The plugin's render steps are refused for want of a RuntimeShaders,
    // and the view does not start.
    final plugin = (await tester.runAsync(_pulse))!;
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
      materialCompiler: materialLanguageCompiler,
    );
    addTearDown(device.dispose);
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      _view(device, plugin, onCreated: (created) => engine = created),
    );
    await tester.pump();
    final shaders = engine!.runtimeShaders;
    await tester.runAsync(() => shaders.settled);
    expect(shaders.backend, BackendId.cpu);
    expect(shaders.statuses, <String, String?>{_step: null});

    final camera = engine!.camera;
    final result = engine!.renderer.render(
      width: 32,
      height: 24,
      scene: engine!.scene,
      views: <CameraView>[CameraView(camera: camera)],
    );
    expect(result.passes.map((p) => p.name), contains(_step));
    expect(result.nodeFailures, isEmpty);
    expect(plugin.renderNodes['beat']!.fuelUsed, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the run-time shaders the application hands the view are the '
      'ones it uses', (tester) async {
    // Mutation: build the view's own beside the application's. The
    // plugin's step would compile through the view's, which the
    // application never sees.
    final plugin = (await tester.runAsync(_pulse))!;
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final given = RuntimeShaders(
      backend: RuntimeBackends.cpu,
      loadShaders: device.loadShaders,
      addMaterials: renderer.renderSteps.addMaterials,
    );
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      _view(
        device,
        plugin,
        renderer: renderer,
        registries: <PluginRegistry>[given],
        onCreated: (created) => engine = created,
      ),
    );
    await tester.pump();
    expect(engine!.runtimeShaders, same(given));
    await tester.runAsync(() => given.settled);
    expect(given.statuses, <String, String?>{_step: null});
    await tester.pumpWidget(const SizedBox());
  });

  group('the view\'s run-time shaders', () {
    test('on WebGL2 translate against the headers the build shipped', () async {
      // Mutation: hand RuntimeShaders no engineSources. The step is off,
      // saying the engine was given no headers.
      final built = await _built(
        BackendId.webgl,
        build: native.platformRuntimeShaders,
        assets: <String, ByteData>{runtimeShaderHeadersAsset: _headers()},
      );
      expect(built.shaders.statuses, <String, String?>{_step: null});
      expect(
        built.loaded.single.sections.keys,
        contains(ShaderBundle.webglSection),
      );
      expect(built.asked, <String>[runtimeShaderHeadersAsset]);
    });

    test('on WebGL2 without the headers switch the step off, naming the '
        'asset', () async {
      // Mutation: read the headers by another key. A build that shipped
      // them would never be found.
      final missing = await _built(
        BackendId.webgl,
        build: native.platformRuntimeShaders,
      );
      expect(missing.shaders.statuses[_step], contains('GLSL headers'));
      expect(
        missing.shaders.statuses[_step],
        contains(runtimeShaderHeadersAsset),
      );
      expect(missing.warnings, isEmpty);
      expect(missing.loaded, isEmpty);

      final garbled = await _built(
        BackendId.webgl,
        build: native.platformRuntimeShaders,
        assets: <String, ByteData>{
          runtimeShaderHeadersAsset: Uint8List.fromList(utf8.encode('[1, 2]'))
              .buffer
              .asByteData(),
        },
      );
      expect(garbled.warnings.single, contains(runtimeShaderHeadersAsset));
      expect(garbled.shaders.statuses[_step], contains('GLSL headers'));
    });

    test(
      'on WebGPU in a browser splice the stage into the engine\'s own',
      () async {
        // Mutation: leave the web build's host out. The step is off, saying
        // the engine was given no stage to splice into.
        final built = await _built(
          BackendId.webgpu,
          build: web.platformRuntimeShaders,
          webGpuStages: webGpuEngineShaders,
        );
        expect(built.shaders.statuses, <String, String?>{_step: null});
        expect(
          built.loaded.single.sections.keys,
          contains(ShaderBundle.webgpuSection),
        );
        // Nothing to read: the host is the engine's own.
        expect(built.asked, isEmpty);
      },
    );

    test('on WebGPU splice into the stages the device was opened over, '
        'never the table the package was compiled with', () async {
      // Mutation: call webGpuMaterialHost() with no stages in
      // runtime_shaders_web.dart. The host is the compiled table's Unlit
      // stage whatever the device offers, nothing is refused here, and
      // every WebGPU page ships that table in main.dart.js.
      const opened = WebGpuSectionStages(
        vertex: <Never, Never>{},
        fragment: <Never, Never>{},
      );
      await expectLater(
        _built(
          BackendId.webgpu,
          build: web.platformRuntimeShaders,
          webGpuStages: opened,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            contains('no Unlit fragment stage'),
          ),
        ),
      );

      // A device that offers no stages leaves the step off with
      // RuntimeShaders' reason rather than spliced into the table.
      final none = await _built(
        BackendId.webgpu,
        build: web.platformRuntimeShaders,
      );
      expect(none.shaders.statuses[_step], isNotNull);
      expect(none.loaded, isEmpty);
    });

    test('on the wgpu drawing device splice into the engine\'s WGSL, as on '
        'WebGPU', () async {
      // Mutation: leave wgpu out of `RuntimeBackends.readsWgsl`, or hand
      // the native factory no host, and the material step is off on the
      // default GPU of Linux and Windows.
      final built = await _built(
        BackendId.wgpu,
        build: native.platformRuntimeShaders,
      );
      expect(built.shaders.statuses, <String, String?>{_step: null});
      expect(
        built.loaded.single.sections.keys,
        contains(ShaderBundle.webgpuSection),
      );
    });

    test('on Impeller look for the stage the build compiled, and decline '
        'with the bundle refusal where it compiled none', () async {
      // Mutation: hand RuntimeShaders no prebuilt. The refusal says the
      // engine was given no way to read the build's bundle, though the
      // application has one.
      final built = await _built(
        BackendId.impeller,
        build: native.platformRuntimeShaders,
      );
      expect(built.asked, <String>[
        pluginMaterialAssetFor('acme_sample__Pulse'),
      ]);
      expect(built.loaded, isEmpty);
      final refusal = built.shaders.refusals[_step]!;
      expect(refusal.message, contains('acme_sample__Pulse'));
      expect(refusal.message, contains('the build did not write it'));
      expect(built.shaders.statuses[_step], refusal.message);
    });
  });
}
