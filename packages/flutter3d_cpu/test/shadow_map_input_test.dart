/// The sun's shadow map as a custom pass's input: `FullscreenEffect(
/// readsShadowMap: true)` binds the map this frame drew and its cascades,
/// and `shadowMapLit` answers whether a point is in the sun.
///
///     dart test test/shadow_map_input_test.dart
///
/// A box over a floor under a sun, seen from above. The effect paints each
/// pixel red where the map says the surface behind it is in shadow, green
/// where it is lit and black where nothing was drawn, and the frame is held
/// against the engine's own shading of the same scene.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 64;
const int _height = 48;

/// Red in shadow, green in the sun, black on the sky; blue when no map was
/// bound at all.
final class _ShowShadow extends CpuFragmentShader {
  const _ShowShadow();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    if (b.textures[FullscreenEffect.shadowMapSlot] == null) {
      return Vector4(0.0, 0.0, 1.0, 1.0);
    }
    final depth = b.textures['surface_texture']!.sample(v[0], v[1]).w;
    if (depth <= 0.0) return Vector4(0.0, 0.0, 0.0, 1.0);
    final world = shadowMapWorldAt(b, v[0], v[1], depth);
    final eye = b.vec4(
      FullscreenEffect.shadowMapBlock,
      'camera',
      Vector4.zero(),
    );
    final lit = shadowMapLit(
      b,
      world,
      (world - Vector3(eye.x, eye.y, eye.z)).length,
    );
    return Vector4(1.0 - lit, lit, 0.0, 1.0);
  }
}

final class _Rig {
  _Rig({required bool reads, bool effect = true, bool casts = true}) {
    device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'ShowShadow': const CpuStage.fragment(_ShowShadow()),
      }),
    );
    renderer = Renderer.create(device: device);
    if (effect) {
      renderer.renderSteps.addNode(
        FullscreenEffect.present(
          name: 'show shadow',
          shader: device.shaders['ShowShadow']!,
          readsSurface: true,
          readsShadowMap: reads,
        ),
      );
    }
    final sun = LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
      ..castsShadow = casts
      ..lookAt(Vector3(-0.85, -1.0, -0.2));
    scene
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(14.0, 0.2, 14.0)).build(),
          ),
          RenderMaterial(name: 'floor'),
        )..setPosition(0.0, -0.1, 0.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(1.2, 0.2, 1.2)).build(),
          ),
          RenderMaterial(name: 'box'),
        )..setPosition(0.0, 1.2, 0.0),
      )
      ..add(sun)
      ..add(camera);
  }

  late final CpuDevice device;
  late final Renderer renderer;
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()
    ..setPosition(0.0, 6.0, 0.01)
    ..lookAt(Vector3.zero());

  Future<Uint8List> render() async {
    final result = renderer.render(
      width: _width,
      height: _height,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        shadows: ShadowSettings(cascades: 2, viewDistance: 20.0),
      ),
    );
    return (await device.readback(result.frame)).buffer.asUint8List();
  }
}

void main() {
  test('the map says shadow where the engine shades shadow', () async {
    final shown = await _Rig(reads: true).render();
    final shaded = await _Rig(reads: false, effect: false).render();
    var inShadow = 0;
    var inSun = 0;
    var shadowLight = 0;
    var sunLight = 0;
    var westOfBox = 0;
    for (var y = 0; y < _height; y++) {
      for (var x = 0; x < _width; x++) {
        final at = (y * _width + x) * 4;
        final light = shaded[at] + shaded[at + 1] + shaded[at + 2];
        if (shown[at] > 200 && shown[at + 1] < 50) {
          inShadow++;
          shadowLight += light;
          // The sun stands to the east, so the shadow falls west of the box.
          if (x < _width ~/ 2) westOfBox++;
        } else if (shown[at + 1] > 200 && shown[at] < 50) {
          inSun++;
          sunLight += light;
        }
      }
    }
    expect(inShadow, greaterThan(20), reason: 'the box casts onto the floor');
    expect(inSun, greaterThan(inShadow));
    expect(westOfBox, greaterThan(inShadow * 0.9));
    // Where the custom pass reads shadow, the engine's own lighting is dark;
    // where it reads sun, lit.
    expect(shadowLight / inShadow, lessThan(0.7 * sunLight / inSun));
  });

  test('a frame that drew no map reads every point as lit', () async {
    final shown = await _Rig(reads: true, casts: false).render();
    for (var at = 0; at < shown.length; at += 4) {
      expect(shown[at], 0, reason: 'nothing is in shadow without a map');
    }
  });

  test('an effect that does not ask is bound no map', () async {
    final shown = await _Rig(reads: false).render();
    final middle = (_height ~/ 2 * _width + _width ~/ 2) * 4;
    expect(shown.sublist(middle, middle + 3), <int>[0, 0, 255]);
  });
}
