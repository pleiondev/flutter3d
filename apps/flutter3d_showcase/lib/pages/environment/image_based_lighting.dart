/// Light that comes from the surroundings: a cube map of the sky, blurred once
/// per roughness, is all that lights these spheres.
///
/// Quoted by `image_based_lighting.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `image-based-lighting` page: five spheres from roughness 0.05 to 1.0
/// with no direct light at all, lit only by an environment cube. Its check is
/// that the cube was built and bound.
final class ImageBasedLightingDemo extends ShowcaseDemo {
  /// Whether the environment cube lights the scene; off leaves the spheres
  /// with nothing but the ambient term.
  bool lit = true;

  /// Which cube lights the spheres: 0 for the one made from the procedural
  /// sky, 1 for the one made from the studio panorama.
  int source = 0;

  /// The scene's ambient intensity as a multiple of
  /// `LightNode.legacyUnit`, 0 to 2 on the "Strength" slider.
  double strength = 1.0;

  /// How metallic every sphere is, 0 to 1; a metal shows the environment in
  /// its reflection, a dielectric mostly in its diffuse colour.
  double metallic = 1.0;

  /// How far the environment is turned about the vertical, in radians, 0 to
  /// two pi.
  double turn = 0.8;

  EnvironmentCube? _fromSky;
  EnvironmentCube? _fromPanorama;
  late final List<RenderMaterial> _balls;
  late final Scene _scene;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 7.5
      ..pitch = 0.1
      ..yaw = 0.0;
    context.orbit.target.setValues(0.0, 0.0, 0.0);
  }

  @override
  Scene build(DemoContext context) {
    // #region environments
    final cubes = EnvironmentMap.isSupportedOn(context.device);
    _fromSky = cubes
        ? EnvironmentMap.fromSky(
            context.device,
            const SkySettings(
              enabled: true,
              glowStrength: 0.4,
              sunIntensity: 2.0,
            ),
          )
        : null;
    _fromPanorama = cubes
        ? EnvironmentMap.fromPanorama(
            context.device,
            _studioPanorama(),
            width: 64,
            height: 32,
          )
        : null;
    // #endregion environments

    // #region balls
    final DeviceMesh sphere = DeviceMesh.upload(
      context.device,
      SphereShape(radius: 0.8, segments: 32, rings: 16).build(),
    );
    final Scene scene = _scene = Scene();
    _balls = <RenderMaterial>[];
    for (var i = 0; i < 5; i++) {
      final RenderMaterial material = RenderMaterial(
        name: 'ball $i',
        lighting: LightingModel.pbr,
        baseColor: LinearColor.fromSrgb(0.95, 0.75, 0.45, 1.0),
        metallic: metallic,
        roughness: 0.05 + i * 0.24,
      );
      _balls.add(material);
      scene.add(
        MeshNode(sphere, material, name: 'ball $i')
          ..setPosition(i * 1.9 - 3.8, 0.0, 0.0),
      );
    }
    // #endregion balls
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region use
    final EnvironmentCube? chosen = source == 0 ? _fromSky : _fromPanorama;
    _scene
      ..environment = lit ? chosen?.texture : null
      ..environmentLevels = chosen?.levels ?? 0
      ..ambientIntensity = strength * LightNode.legacyUnit;
    // #endregion use
    // #region turn
    _scene.environmentRotation = turn;
    // #endregion turn
    for (final RenderMaterial ball in _balls) {
      ball.metallic = metallic;
    }
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Environment on',
      value: () => lit,
      onChanged: (bool v) => lit = v,
    ),
    ChoiceControl(
      'Environment',
      options: const <String>['Sky', 'Studio panorama'],
      index: () => source,
      onChanged: (int i) => source = i,
    ),
    SliderControl(
      'Strength',
      min: 0,
      max: 2,
      value: () => strength,
      onChanged: (double v) => strength = v,
    ),
    SliderControl(
      'Metallic',
      min: 0,
      max: 1,
      value: () => metallic,
      onChanged: (double v) => metallic = v,
    ),
    SliderControl(
      'Turn',
      min: 0,
      max: 2 * math.pi,
      value: () => turn,
      onChanged: (double v) => turn = v,
      format: (double v) => '${(v * 180 / math.pi).round()}°',
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (scene.lights.isNotEmpty) {
      throw StateError('this page has no direct light on purpose');
    }
    if (scene.environment == null || scene.environmentLevels < 1) {
      throw StateError('the environment cube was not built or not bound');
    }
    if (scene.environmentRotation != turn) {
      throw StateError('the environment is not turned as the slider says');
    }
  }
}

// A 64 by 32 equirectangular picture: a cool sky, a warm floor and one bright
// window to the side, so the two halves of the spheres differ.
ByteData _studioPanorama() {
  const int width = 64;
  const int height = 32;
  final ByteData pixels = ByteData(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final bool sky = y < height ~/ 2;
      final bool window = x > 40 && x < 52 && y > 8 && y < 16;
      final (int, int, int) rgb = window
          ? (255, 250, 235)
          : sky
          ? (70, 100, 150)
          : (110, 80, 60);
      final int at = (y * width + x) * 4;
      pixels
        ..setUint8(at, rgb.$1)
        ..setUint8(at + 1, rgb.$2)
        ..setUint8(at + 2, rgb.$3)
        ..setUint8(at + 3, 255);
    }
  }
  return pixels;
}
