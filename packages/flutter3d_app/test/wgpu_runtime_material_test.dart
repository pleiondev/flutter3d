/// A plugin's material and render step built while the game runs, drawn by
/// the wgpu drawing device: spliced into the stages it was opened over, as
/// on WebGPU, and compiled by wgpu-native's naga.
///
///     flutter test test/wgpu_runtime_material_test.dart
///
/// Run on whatever wgpu finds (Metal on a Mac, lavapipe on a Linux runner);
/// a machine with no adapter skips each test with the reason.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show EngineLoop, InputState;
import 'package:flutter3d_app/src/view/runtime_shaders_native.dart' as native;
import 'package:flutter3d_app/src/view/view_runtime_shaders.dart';
import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_core/data_plugins.dart';
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuFullscreenUvLocationOf, webGpuMaterialHostOf;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter_test/flutter_test.dart';

const String _example = '../flutter3d_plugin_runtime/example/plugin';

/// The sample's render step, under its plugin's id.
const String _step = 'acme_sample.pulse.beat';

Uint8List _file(String name) => File('$_example/$name').readAsBytesSync();

Future<DataPlugin> _pulse() =>
    DataPluginLoader(sections: DataSections(renderDataSections)).load(
      utf8.decode(_file('acme_pulse.f3dplugin')),
      MemoryPluginSource(<String, Uint8List>{
        'pulse.wasm': _file('pulse.wasm'),
        'pulse.f3dmat': _file('pulse.f3dmat'),
      }),
    );

/// The device, or null with the test marked skipped.
Future<GraphicsDevice?> _open() async {
  try {
    return await WgpuDrawing.open(
      request: const DeviceRequest(width: 32, height: 24),
      stages: wgpuEngineStages,
    );
  } on DeviceUnavailableException catch (refused) {
    markTestSkipped('no wgpu adapter here: ${refused.message}');
    return null;
  }
}

void main() {
  test('a plugin\'s render step builds and draws on wgpu', () async {
    // Mutation: leave RuntimeShaders without wgpu's case, or the native
    // build without the device's host. The step is off with the refusal,
    // and no pass of it is drawn.
    final device = await _open();
    if (device == null) return;
    addTearDown(device.dispose);
    final renderer = Renderer.create(device: device);
    final shaders = await viewRuntimeShaders(
      backend: device.backendId,
      loadShaders: device.loadShaders,
      addMaterials: renderer.renderSteps.addMaterials,
      read: (String asset) async => null,
      warn: (String message, Object error) => fail(message),
      device: device,
      build: native.platformRuntimeShaders,
    );
    final plugin = await _pulse();
    EngineLoop(
      input: InputState(),
      backend: device.backendId,
      registries: <PluginRegistry>[renderer.renderSteps, shaders],
      plugins: <Flutter3dPlugin>[plugin],
    );
    await Future.wait(<Future<void>>[
      renderer.renderSteps.whenPlaced(),
      shaders.settled,
    ]);
    expect(shaders.statuses, <String, String?>{_step: null});

    final result = renderer.render(
      width: 32,
      height: 24,
      scene: Scene(),
      views: <CameraView>[CameraView(camera: CameraNode())],
    );
    expect(result.passes.map((p) => p.name), contains(_step));
    expect(result.pipelineRefusals, isEmpty);
    expect(result.nodeFailures, isEmpty);
  });

  test('the host and the full-screen location are read off the device\'s '
      'stages as WebGPU reads its own', () async {
    // Mutation: read a sampler's dimension by the section's spelling, or
    // the location off another stage. The splice is made against a
    // reflection that is not the stage's, and naga refuses the module.
    final host = wgslMaterialHostOf(wgpuEngineStages);
    final webGpu = webGpuMaterialHostOf(webGpuEngineShaders);
    expect(host.wgsl, webGpu.wgsl);
    expect(host.prepared.attributes, webGpu.prepared.attributes);
    expect(host.prepared.blocks, webGpu.prepared.blocks);
    expect(host.prepared.samplers, webGpu.prepared.samplers);
    expect(host.prepared.samplers, isNotEmpty);
    expect(
      wgslFullscreenUvLocationOf(wgpuEngineStages),
      webGpuFullscreenUvLocationOf(webGpuEngineShaders),
    );
    final device = await _open();
    if (device == null) return;
    addTearDown(device.dispose);
    expect(WgpuDrawing.stagesOf(device), same(wgpuEngineStages));
  });
}
