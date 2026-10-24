/// A light's own shadow settings — `LightNode.shadow`, 41 R4 — drawn on the
/// software rasteriser.
///
///     dart test test/light_shadow_test.dart
///
/// Null is the frame's `ShadowSettings`, so a scene that never sets one draws
/// the bytes it drew; a field that is set replaces the setting for that light
/// alone. The sun's half is the frame's settings with five fields replaced,
/// which a producer is handed as the cascades' tile; the lamps' half is a row
/// of the cube atlas drawn at its own resolution and read with its own bias,
/// offset, reach and softness.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 72;

/// The 3×3 lookup, handing the map to the engine's own casters; records the
/// cascades it was shown.
final class _Watching extends ShadowTechnique {
  final List<ShadowCascades> shown = <ShadowCascades>[];

  @override
  String get name => 'watching';

  @override
  ShadowKernel kernelFor(ShadowTechniqueContext context) => ShadowKernel.box3x3;

  @override
  RenderNode? shadowMapProducer(ShadowProducerContext context) {
    shown.add(context.cascades!);
    return null;
  }
}

CpuDevice _device() => CpuDevice(
  width: _width,
  height: _height,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

MeshNode _block(GraphicsDevice device, Vector3 size, Vector3 at, String name) =>
    MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: size).build()),
      RenderMaterial(name: name),
      name: name,
    )..setPosition(at.x, at.y, at.z);

/// A floor, a box held over it and a sun.
({Scene scene, LightNode sun}) _sunScene(GraphicsDevice device) {
  final sun = LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit);
  sun.lookAt(Vector3(-0.85, -1.0, -0.2));
  final scene = Scene()
    ..add(
      _block(device, Vector3(14.0, 0.2, 14.0), Vector3(0, -0.1, 0), 'floor'),
    )
    ..add(_block(device, Vector3(1.6, 0.2, 1.6), Vector3(0, 0.6, 0), 'box'))
    ..add(sun);
  return (scene: scene, sun: sun);
}

final CameraNode _overhead = CameraNode()
  ..setPosition(0.0, 12.0, 0.01)
  ..lookAt(Vector3.zero());

Future<Uint8List> _draw(
  CpuDevice device,
  Renderer renderer,
  Scene scene, {
  CameraNode? camera,
  ShadowSettings shadows = const ShadowSettings(),
}) async {
  final frame = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera ?? _overhead)],
    settings: RenderSettings(shadows: shadows),
  );
  return (await device.readback(frame.frame)).buffer.asUint8List();
}

void main() {
  group('the sun', () {
    test('a shadow with every field null draws what none draws', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _sunScene(device);
      final plain = await _draw(device, renderer, it.scene);
      it.sun.shadow = const LightShadow();
      expect(await _draw(device, renderer, it.scene), plain);
    });

    test('its resolution is the cascades\' tile', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _sunScene(device);
      final technique = _Watching();
      final shadows = ShadowSettings(
        filter: ShadowFilter.custom(
          'watching',
          base: ShadowFilter.pcf,
          technique: technique,
        ),
      );
      await _draw(device, renderer, it.scene, shadows: shadows);
      it.sun.shadow = const LightShadow(resolution: 512);
      await _draw(device, renderer, it.scene, shadows: shadows);
      // Mutation: leave `_withCasterShadow` out of the frame and both
      // frames are drawn at the settings' 1024.
      expect(technique.shown.map((c) => c.resolution), <int>[
        const ShadowSettings().resolution,
        512,
      ]);
    });

    test('its softness and bias reach the picture', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _sunScene(device);
      final plain = await _draw(device, renderer, it.scene);
      it.sun.shadow = const LightShadow(softness: 0.08);
      final soft = await _draw(device, renderer, it.scene);
      expect(soft, isNot(plain), reason: 'a wider sun drew the same edge');
      // A bias as deep as the scene leaves nothing in shadow.
      it.sun.shadow = const LightShadow(bias: 0.9);
      final lifted = await _draw(device, renderer, it.scene);
      int sum(Uint8List pixels) => pixels.fold(0, (a, b) => a + b);
      expect(sum(lifted), greaterThan(sum(plain)));
    });

    test('a sun that does not cast lends the frame nothing', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _sunScene(device);
      it.sun.castsShadow = false;
      final plain = await _draw(device, renderer, it.scene);
      it.sun.shadow = const LightShadow(bias: 0.9, resolution: 256);
      expect(await _draw(device, renderer, it.scene), plain);
    });
  });

  test('LightShadow compares by value', () {
    expect(
      const LightShadow(bias: 0.1, resolution: 256),
      LightShadow(bias: 0.1, resolution: 128 * 2),
    );
    expect(
      const LightShadow(bias: 0.1).copyWith(softness: 0.2),
      const LightShadow(bias: 0.1, softness: 0.2),
    );
    expect(const LightShadow(), isNot(const LightShadow(distance: 3.0)));
  });
}
