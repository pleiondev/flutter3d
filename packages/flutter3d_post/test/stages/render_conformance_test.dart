/// The render checks of `flutter3d_conformance_render` for the two steps
/// with stages of this package's own, on the recording device, with the
/// `RuntimeShaders` a view hands its plugins.
///
///     dart test test/stages/render_conformance_test.dart
///
/// **Structure here, pictures in the goldens.** The recording device draws
/// no picture, so `render.nodes` holds each pass to running while its
/// plugin is on and not once it is off. The software rasteriser runs a
/// stage in the material language through `flutter3d_app`'s compiler, which
/// a plain-Dart package cannot depend on; the pictures on the four backends
/// are the goldens'.
library;

import 'package:flutter3d_conformance_render/flutter3d_conformance_render.dart';
import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeBackends, RuntimeShaders;
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show GraphicsDevice;
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginRegistry;
import 'package:flutter3d_post/accessibility.dart';
import 'package:flutter3d_post/distortion.dart';
import 'package:test/test.dart';

List<PluginRegistry> _shaders(Renderer renderer, GraphicsDevice device) =>
    <PluginRegistry>[
      RuntimeShaders(
        backend: RuntimeBackends.cpu,
        loadShaders: device.loadShaders,
        addMaterials: renderer.renderSteps.addMaterials,
      ),
    ];

void main() {
  group('shockwave', () {
    runPluginRenderConformance(
      () => ShockwaveAddon()..spawn(const Shockwave(x: 0.5, y: 0.5)),
      backend: 'fake',
      device: FakeBackend.new,
      registries: _shaders,
      points: const PluginRenderPoints(nodes: <String>[shockwaveStepName]),
    );
  });
  group('colour vision', () {
    runPluginRenderConformance(
      () => ColorVisionAddon(
        vision: const ColorVision.simulate(ColorVisionDeficiency.protan),
      ),
      backend: 'fake',
      device: FakeBackend.new,
      registries: _shaders,
      points: const PluginRenderPoints(nodes: <String>[colorVisionStepName]),
    );
  });
}
