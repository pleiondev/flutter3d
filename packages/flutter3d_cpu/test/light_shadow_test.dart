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
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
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

/// The 3×3 lookup, leaving the cube atlas to the engine; records the lights
/// it was shown.
final class _WatchingCubes extends ShadowTechnique {
  final List<List<ShadowCubeLight>> shown = <List<ShadowCubeLight>>[];

  @override
  String get name => 'watching cubes';

  @override
  ShadowKernel kernelFor(ShadowTechniqueContext context) => ShadowKernel.box3x3;

  @override
  RenderNode? cubeAtlasProducer(ShadowProducerContext context) {
    shown.add(List<ShadowCubeLight>.of(context.cubeAtlas!.lights));
    return null;
  }
}

/// A floor, a box held three metres under a lamp, and the lamp six metres
/// over the floor.
({Scene scene, LightNode lamp}) _lampScene(GraphicsDevice device) {
  final lamp = LightNode(
    type: LightType.point,
    intensity: 60.0 * LightNode.legacyUnit,
    range: 20.0,
    castsShadow: true,
    name: 'lamp',
  )..setPosition(0.0, 6.0, 0.0);
  final scene = Scene()
    ..add(
      _block(device, Vector3(20.0, 0.2, 20.0), Vector3(0, -0.1, 0), 'floor'),
    )
    ..add(_block(device, Vector3(1.4, 0.3, 1.4), Vector3(0.6, 3.0, 0), 'box'))
    ..add(lamp);
  return (scene: scene, lamp: lamp);
}

final CameraNode _steep = CameraNode()
  ..setPosition(0.0, 9.0, -9.0)
  ..lookAt(Vector3(0.0, 0.0, 0.5));

/// The lamp scene drawn once on a renderer of its own, its lamp casting with
/// [shadow] or not casting at all.
Future<Uint8List> _lampFrame({
  bool castsShadow = true,
  LightShadow? shadow,
}) async {
  final device = _device();
  final renderer = Renderer.create(device: device);
  final it = _lampScene(device);
  it.lamp
    ..castsShadow = castsShadow
    ..shadow = shadow;
  return _draw(device, renderer, it.scene, camera: _steep);
}

/// The pixels of the lower two thirds — the floor — that the shadow took
/// light from, by green, comparing [lit] against [shadowed].
Set<int> _darkened(Uint8List lit, Uint8List shadowed) => <int>{
  for (var p = _width * _height ~/ 3; p < _width * _height; p++)
    if (lit[p * 4 + 1] - shadowed[p * 4 + 1] > 12) p,
};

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

  group('a lamp', () {
    test('a shadow with every field null draws what none draws', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _lampScene(device);
      final plain = await _draw(device, renderer, it.scene, camera: _steep);
      it.lamp.shadow = const LightShadow();
      expect(await _draw(device, renderer, it.scene, camera: _steep), plain);
    });

    test('drawn at a quarter of the tile it shadows the same floor', () async {
      final lit = await _lampFrame(castsShadow: false);
      final full = _darkened(lit, await _lampFrame());
      final quarter = _darkened(
        lit,
        await _lampFrame(shadow: const LightShadow(resolution: 128)),
      );
      expect(full.length, greaterThan(40), reason: 'the box casts nothing');
      // Mutation: read the row through the whole tile (`rows.x` left out of
      // `PointShadowDistance`) and the lookup lands in the blanked three
      // quarters: no shadow at all. Draw it into the whole tile instead and
      // the lookup reads a quarter of the picture: a shadow in the wrong
      // place.
      final shared = full.intersection(quarter).length;
      expect(shared, greaterThan(full.length * 0.8));
      expect(quarter.length, lessThan(full.length * 1.25));
    });

    test('two lamps hold rows of different resolutions', () async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _lampScene(device);
      final second =
          LightNode(
              type: LightType.point,
              intensity: 40.0 * LightNode.legacyUnit,
              range: 20.0,
              castsShadow: true,
              name: 'second lamp',
            )
            ..setPosition(2.0, 6.0, 0.0)
            ..shadow = const LightShadow(resolution: 128);
      it.scene.add(second);
      final technique = _WatchingCubes();
      await _draw(
        device,
        renderer,
        it.scene,
        camera: _steep,
        shadows: ShadowSettings(
          filter: ShadowFilter.custom(
            'watching cubes',
            base: ShadowFilter.pcf,
            technique: technique,
          ),
        ),
      );
      final lights = technique.shown.single;
      expect(lights.map((l) => l.resolution).toSet(), <int>{
        const ShadowSettings().cubeResolution,
        128,
      });
    });

    test('its distance is where its shadow ends', () async {
      final lit = await _lampFrame(castsShadow: false);
      // The floor is six metres below the lamp and the box three: a reach of
      // four takes the box in and leaves the floor out, so nothing on the
      // floor is in its shadow. Mutation: keep the light's range as the
      // row's reach.
      expect(
        _darkened(
          lit,
          await _lampFrame(shadow: const LightShadow(distance: 4.0)),
        ),
        isEmpty,
      );
    });

    test('its bias and softness are its own', () async {
      final lit = await _lampFrame(castsShadow: false);
      final plain = await _lampFrame();
      // A bias of ten metres puts every receiver in front of what it stores.
      expect(
        _darkened(lit, await _lampFrame(shadow: const LightShadow(bias: 10.0))),
        isEmpty,
      );
      expect(
        await _lampFrame(shadow: const LightShadow(softness: 0.6)),
        isNot(plain),
        reason: 'a wider bulb drew the same edge',
      );
    });
  });

  group('an area light', () {
    /// The lamp scene lit by a two-metre panel facing the floor instead.
    Future<Uint8List> panelFrame({
      bool castsShadow = true,
      LightShadow? shadow,
    }) async {
      final device = _device();
      final renderer = Renderer.create(device: device);
      final it = _lampScene(device);
      it.lamp
        ..type = LightType.area
        ..width = 2.0
        ..height = 2.0
        ..castsShadow = castsShadow
        ..shadow = shadow
        ..setLocalForward(Vector3(0.0, -1.0, 0.0));
      return _draw(device, renderer, it.scene, camera: _steep);
    }

    test('casts a shadow when asked, and only then', () async {
      // Mutation: leave `LightType.area` out of `_collectShadowCandidates`,
      // as it was, and the panel lights straight through the box.
      expect(LightNode(type: LightType.area).castsShadow, isFalse);
      final lit = await panelFrame(castsShadow: false);
      final dark = _darkened(lit, await panelFrame());
      expect(dark.length, greaterThan(40), reason: 'the panel casts nothing');
    });

    test('its size softens its shadow with nothing set', () async {
      // A softness of nought is the fixed kernel a point lamp has; left
      // null, the panel's own size runs the blocker search. Mutation: drop
      // the area branch of `_shadowRadiusOf` and the two are one picture.
      final sized = await panelFrame();
      final pinned = await panelFrame(shadow: const LightShadow(softness: 0.0));
      expect(sized, isNot(pinned));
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
