/// A render step built while the game runs reads what it drew the frame
/// before, as `FullscreenEffect(history: true)` does.
///
///     flutter test test/runtime_step_history_test.dart
///
/// The stage adds a quarter to its history's green, so a pixel that climbs
/// frame after frame is a history that was kept, and one that stays put is
/// the picture read again. Drawn on the software rasteriser through the
/// `RuntimeShaders` a view hands its plugins and its application.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_core/data_plugins.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 8;

const String _climb = '''
f3dmat 2
fullscreen Climb {
  texture past = history_texture;
  fragment {
    let picture = sample(scene, uv);
    let green = sample(past, uv).g + 0.25 + picture.g * 0.0;
    return vec4(1.0, min(green, 1.0), 0.0, 1.0);
  }
}
''';

final class _Rig {
  _Rig({required bool history}) {
    renderer = Renderer.create(device: device);
    shaders = RuntimeShaders(
      backend: 'cpu',
      loadShaders: device.loadShaders,
      addMaterials: renderer.renderSteps.addMaterials,
    );
    shaders.addRenderStep(
      RuntimeRenderStep(
        name: 'test.climb',
        anchor: RenderAnchor.beforePresent,
        present: true,
        history: history,
        shaders: const <String, String>{
          RuntimeRenderStep.materialStage: _climb,
        },
      ),
      renderer.renderSteps,
    );
    scene.add(camera);
  }

  final CpuDevice device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
    materialCompiler: materialLanguageCompiler,
  );
  late final Renderer renderer;
  late final RuntimeShaders shaders;
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()..setPosition(0.0, 0.0, 3.0);

  /// The green of the top-left pixel of the next frame.
  Future<int> green() async {
    final result = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[
        CameraView(
          camera: camera,
          clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
        ),
      ],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        tonemap: false,
        look: LookSettings(dither: 0.0),
      ),
    );
    final bytes = await device.readback(result.frame);
    return bytes.getUint8(1);
  }
}

void main() {
  test(
    'a step with history reads its own output from the frame before',
    () async {
      // Mutation: build the step's effect without `history: step.history` —
      // the stage reads the picture each frame and the green stays put.
      final rig = _Rig(history: true);
      await rig.shaders.settled;
      expect(rig.shaders.statuses['test.climb'], isNull);
      final greens = <int>[for (var i = 0; i < 3; i++) await rig.green()];
      expect(greens[1], greaterThan(greens[0]), reason: '$greens');
      expect(greens[2], greaterThan(greens[1]), reason: '$greens');
    },
  );

  test(
    'without history the history texture is a texture nothing binds',
    () async {
      // Mutation: let any step bind `history_texture` — it draws with the
      // sampler unbound.
      final rig = _Rig(history: false);
      await rig.shaders.settled;
      expect(rig.shaders.statuses['test.climb'], contains('past'));
    },
  );
}
