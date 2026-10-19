/// What the GPU harnesses share: the sample plugin's points in the frame,
/// and its stages as a device loads them from the bundle; and the Wasm
/// render sample, `acme_pulse.f3dplugin`, loaded as data with the runtime
/// shaders each backend builds its step's stage through.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_conformance_render/flutter3d_conformance_render.dart';
import 'package:flutter3d_core/data_plugins.dart';
import 'package:flutter3d_core/flutter3d_core.dart' show Renderer;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginRegistry;
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:flutter3d_plugin_runtime_example/acme_sample.dart';
import 'package:flutter3d_shaders/translate.dart' show PackedStage;

/// Where `tool/build_bundle.dart` writes the plugin's stages.
const String acmeSampleBundleAsset = 'assets/acme_sample.f3dshaders';

/// The points the sample plugin adds to the frame, as the software
/// rasteriser's suite names them.
final PluginRenderPoints acmeSamplePoints = PluginRenderPoints(
  nodes: const <String>[
    'acme_sample.smear',
    'acme_sample.sparks',
    'acme_sample.sparks shown',
    'acme_sample.glow streak',
  ],
  computeStep: 'acme_sample.sparks',
  litModel: hairModel,
  lightType: tubeLight,
  decal: decalStage,
  velocityReader: 'acme_sample.smear',
  shadows: const SoftSun(),
);

/// The plugin's stages on [device]: its lit model from [bundle], which
/// `tool/build_bundle.dart` compiled for this backend, and its decal stage,
/// which has the engine's decal interface and so is the device's own `Decal`
/// under the plugin's name, as on the software rasteriser.
Future<ShaderLibrary> acmeSampleStages(
  GraphicsDevice device,
  ByteData bundle,
) async => _PluginStages(await device.loadShaders(bundle), device.shaders);

/// Where `tool/build_bundle.dart` copies the Wasm render sample's files.
const String pulseDirectory = 'assets/acme_pulse';

/// The Wasm render sample's files, by the names its document gives them.
const List<String> pulseFiles = <String>[
  'acme_pulse.f3dplugin',
  'pulse.wasm',
  'pulse.f3dmat',
];

/// Where `tool/build_bundle.dart` writes the sample step's stage compiled
/// for Impeller, which finds it by the stage's name in the plugin's
/// namespace, `acme_sample__Pulse`, as a game's build hook compiles a
/// plugin's `assets_src/` sources into the project.
const String pulseBundleAsset = 'assets/pulse.f3dshaders';

/// Where `tool/build_bundle.dart` writes the engine's GLSL headers, as
/// JSON, which WebGL2 translates the step's stage against: a browser has no
/// disk to read them from.
const String pulseHeadersAsset = 'assets/engine_glsl.json';

/// The step's node, which the module tints: on a device that draws, the
/// frame with it is not the frame without it.
const PluginRenderPoints pulsePoints = PluginRenderPoints(
  nodes: <String>['acme_sample.pulse.beat'],
  drawn: <String>['acme_sample.pulse.beat'],
);

/// The Wasm render sample, loaded from the files [read] hands over by name.
Future<DataPlugin> loadPulse(
  Future<Uint8List> Function(String file) read,
) async => DataPluginLoader(sections: DataSections(renderDataSections)).load(
  utf8.decode(await read('acme_pulse.f3dplugin')),
  MemoryPluginSource(<String, Uint8List>{
    for (final name in pulseFiles.skip(1)) name: await read(name),
  }),
);

/// The engine's GLSL headers from [json], as `tool/build_bundle.dart`
/// wrote them.
Map<String, String> pulseHeaders(String json) =>
    (jsonDecode(json) as Map<String, Object?>).cast<String, String>();

/// The runtime shaders the sample's step is built through on [backend],
/// one over each fresh renderer: the WebGL2 headers, the WebGPU host and
/// full-screen location, and Impeller's compiled [prebuilt] bundle are
/// each that backend's.
RenderCheckRegistries pulseRegistries(
  String backend, {
  Map<String, String>? engineSources,
  PackedStage? webGpuHost,
  int? webGpuFullscreenUvLocation,
  ByteData? prebuilt,
}) =>
    (Renderer renderer, GraphicsDevice device) => <PluginRegistry>[
      RuntimeShaders(
        backend: backend,
        loadShaders: device.loadShaders,
        addMaterials: renderer.renderSteps.addMaterials,
        engineSources: engineSources,
        webGpuHost: webGpuHost,
        webGpuFullscreenUvLocation: webGpuFullscreenUvLocation,
        prebuilt: prebuilt == null
            ? null
            : (String stage) async =>
                  stage == 'acme_sample__Pulse' ? prebuilt : null,
      ),
    ];

final class _PluginStages with ShaderLibrary {
  _PluginStages(this.loaded, this.engine);

  final ShaderLibrary loaded;
  final ShaderLibrary engine;

  @override
  ShaderHandle? operator [](String name) =>
      name == decalStage.shaderName ? engine['Decal'] : loaded[name];
}
