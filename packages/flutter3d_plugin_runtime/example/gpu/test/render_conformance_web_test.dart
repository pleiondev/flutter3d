/// The sample plugin's render checks on the two browser backends.
///
///     flutter test --platform chrome test/render_conformance_web_test.dart
///
/// After `dart run tool/build_bundle.dart`, which compiles the plugin's lit
/// model into the bundle each backend loads: GLSL ES 3.00 for WebGL2, WGSL
/// with its reflection for WebGPU. The WebGPU half needs a browser that
/// hands out an adapter, which headless Chrome on a CI runner does not.
///
/// **The bundle is fetched, not loaded from the asset bundle.** The browser
/// test server serves `test/` and no application assets, and
/// `rootBundle.load` waits for an answer that never comes; the tool writes a
/// copy beside this file for that reason.
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter3d_conformance_render/flutter3d_conformance_render.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeBackends;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart'
    show DataPlugin;
import 'package:flutter3d_plugin_runtime_example/acme_sample.dart';
import 'package:flutter3d_plugin_runtime_example_gpu/plugin_render_harness.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuFullscreenUvLocation, webGpuMaterialHost;
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

/// The file at [path] under `test/`, as `tool/build_bundle.dart` wrote it.
Future<ByteData> _fetch(String path) async {
  final response = await web.window.fetch('/$path'.toJS).toDart;
  if (!response.ok) {
    throw StateError(
      'no test/$path (${response.status}): run '
      'dart run tool/build_bundle.dart first',
    );
  }
  return ByteData.view((await response.arrayBuffer().toDart).toDart);
}

/// The bundle, fetched once for every device.
final Future<ByteData> _bundle = _fetch('acme_sample.f3dshaders');

Future<ShaderLibrary> _stages(GraphicsDevice device) async =>
    acmeSampleStages(device, await _bundle);

/// The Wasm render sample, loaded once from its files beside this one.
final Future<DataPlugin> _pulse = loadPulse(
  (String file) async =>
      (await _fetch('acme_pulse/$file')).buffer.asUint8List(),
);

/// The engine's GLSL headers WebGL2 translates the sample's stage against.
final Future<Map<String, String>> _headers = () async {
  final bytes = await _fetch('engine_glsl.json');
  return pulseHeaders(utf8.decode(bytes.buffer.asUint8List()));
}();

void main() {
  group('WebGL2', () {
    runPluginRenderConformance(
      AcmeSamplePlugin.new,
      backend: 'webgl',
      points: acmeSamplePoints,
      device: () => WebGlDevice.open(width: 32, height: 32),
      materials: _stages,
    );
  });

  group('WebGPU', () {
    runPluginRenderConformance(
      AcmeSamplePlugin.new,
      backend: 'webgpu',
      points: acmeSamplePoints,
      device: () => WebGpuDevice.open(width: 32, height: 32),
      materials: _stages,
    );
  });

  // `plugin/acme_pulse.f3dplugin`: a render step whose stage each backend
  // builds while the game runs and whose frame a Wasm render module drives
  // through the browser's own WebAssembly.
  group('the Wasm render sample, as data', () {
    late DataPlugin pulse;
    late Map<String, String> headers;
    setUpAll(() async {
      pulse = await _pulse;
      headers = await _headers;
    });

    group('WebGL2', () {
      runPluginRenderConformance(
        () => pulse,
        backend: 'webgl, data',
        points: pulsePoints,
        device: () => WebGlDevice.open(width: 32, height: 32),
        registries: (renderer, device) => pulseRegistries(
          RuntimeBackends.webgl,
          engineSources: headers,
        )(renderer, device),
        engineBackend: RuntimeBackends.webgl,
      );
    });

    group('WebGPU', () {
      runPluginRenderConformance(
        () => pulse,
        backend: 'webgpu, data',
        points: pulsePoints,
        device: () => WebGpuDevice.open(width: 32, height: 32),
        registries: pulseRegistries(
          RuntimeBackends.webgpu,
          webGpuHost: webGpuMaterialHost(),
          webGpuFullscreenUvLocation: webGpuFullscreenUvLocation(),
        ),
        engineBackend: RuntimeBackends.webgpu,
      );
    });
  });
}
