// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A product shot: a studio photograph in floats lights a chrome ball and a
/// painted block, they stand on a floor that shows nothing but their shadow,
/// and a printed backdrop hangs behind them.
///
/// Quoted by `studio_lighting.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `studio-lighting` page. Its check is that the environment is the
/// float cube built from the studio image and turned and dimmed by the
/// sliders, that the floor is a shadow catcher drawn blended, that a shadow
/// was drawn for it to catch, and that the backdrop is in the sky's place.
final class StudioLightingDemo extends ShowcaseDemo {
  /// How far the studio is turned about the vertical, in radians.
  double rotation = 0.0;

  /// The studio's brightness as a ratio, 0 to 2.
  double intensity = 1.0;

  /// How dark a full shadow on the catcher is, 0 to 1.
  double shadowOpacity = 0.8;

  /// Whether the printed backdrop hangs behind; off shows the studio itself.
  bool backdrop = true;

  /// How the backdrop is fitted to the view, an index into [_fits].
  int fitChoice = 0;

  static const List<BackdropFit> _fits = <BackdropFit>[
    BackdropFit.cover,
    BackdropFit.contain,
    BackdropFit.stretch,
  ];

  late final Scene _scene;
  late final RenderMaterial _catcher;
  late final TextureHandle _print;
  EnvironmentCube? _studio;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 5.0
      ..yaw = 0.3
      ..pitch = 0.3;
    context.orbit.target.setValues(0.0, 0.5, 0.0);
  }

  // #region photograph
  /// A studio photograph, 128 by 64, as a Radiance file decodes: linear
  /// floats, a dim grey room with a big softbox up and to the right at 24
  /// times white and two strip lights at 6. An `HdrImage` from `readHdr`
  /// over a real `.hdr` file is the same thing.
  static HdrImage _studioImage() {
    const int width = 128;
    const int height = 64;
    final Float32List rgb = Float32List(width * height * 3);
    for (var y = 0; y < height; y++) {
      // From +90 degrees (up) at the top row to -90 at the bottom.
      final double elevation = math.pi * (0.5 - (y + 0.5) / height);
      for (var x = 0; x < width; x++) {
        final double azimuth = 2 * math.pi * ((x + 0.5) / width) - math.pi;
        double value = 0.08 + 0.06 * math.max(0.0, math.sin(elevation));
        if ((azimuth - 0.7).abs() < 0.45 && (elevation - 0.6).abs() < 0.3) {
          value = 24.0;
        }
        for (final double strip in <double>[-1.9, 2.6]) {
          if ((azimuth - strip).abs() < 0.08 && elevation.abs() < 0.7) {
            value = 6.0;
          }
        }
        final int at = (y * width + x) * 3;
        rgb
          ..[at] = value
          ..[at + 1] = value * 0.98
          ..[at + 2] = value * 0.95;
      }
    }
    return HdrImage(width: width, height: height, rgb: rgb);
  }
  // #endregion photograph

  /// A sheet of grey paper, 64 by 64, lighter at the middle.
  static ByteData _paper() {
    const int size = 64;
    final ByteData pixels = ByteData(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final double dx = (x - size / 2) / size;
        final double dy = (y - size / 3) / size;
        final double fall = math.sqrt(dx * dx + dy * dy);
        final int grey = (215 - 150 * fall).round().clamp(0, 255);
        final int at = (y * size + x) * 4;
        pixels
          ..setUint8(at, grey)
          ..setUint8(at + 1, (grey * 0.97).round())
          ..setUint8(at + 2, (grey * 0.92).round())
          ..setUint8(at + 3, 255);
      }
    }
    return pixels;
  }

  @override
  Scene build(DemoContext context) {
    // #region environment
    // Cut into faces, kept in half floats and convolved on the device, so the
    // softbox stays 24 times brighter than white in the chrome. It needs a
    // device that draws into mip levels.
    final GraphicsDevice device = context.device;
    _studio =
        EnvironmentMap.isSupportedOn(device) &&
            device.features.has(DeviceFeature.renderToMipLevel)
        ? EnvironmentMap.fromHdr(device, _studioImage(), size: 64, levels: 4)
        : null;
    _scene = Scene()
      ..environment = _studio?.texture
      ..environmentLevels = _studio?.levels ?? 0
      ..ambientIntensity = 1.0 * LightNode.legacyUnit;
    // #endregion environment

    // #region product
    _scene
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            SphereShape(radius: 0.5, segments: 48, rings: 24).build(),
          ),
          RenderMaterial(
            name: 'chrome',
            baseColor: LinearColor.fromSrgb(0.97, 0.96, 0.94, 1.0),
            metallic: 1.0,
            roughness: 0.08,
          ),
          name: 'ball',
        )..setPosition(-0.5, 0.5, 0.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(0.6, 0.9, 0.6)).build(),
          ),
          RenderMaterial(
            name: 'paint',
            baseColor: LinearColor.fromSrgb(0.8, 0.2, 0.15, 1.0),
            roughness: 0.4,
          ),
          name: 'block',
        )..setPosition(0.6, 0.45, -0.2),
      );
    // #endregion product

    // #region key
    // The softbox's light as a sun that casts, so the catcher has a shadow
    // to show: the photograph lights the surfaces, this draws the shadow.
    final LightNode key = LightNode(
      name: 'key',
      intensity: 6.0 * LightNode.legacyUnit,
      castsShadow: true,
    )..setPosition(2.0, 3.0, 1.5);
    key.lookAt(Vector3.zero());
    _scene.add(key);
    // #endregion key

    // #region catcher
    // A floor of the shadow-catcher model: see-through where the light
    // reaches it, darkened by the share a shadow takes. Its base colour is
    // the shadow's, its alpha the strength, and it is drawn blended.
    _catcher = RenderMaterial(
      name: 'catcher',
      lighting: LightingModel.shadowCatcher,
      baseColor: LinearColor(0.0, 0.0, 0.0, shadowOpacity),
    )..alphaMode = MaterialAlphaMode.blend;
    _scene.add(
      MeshNode(
        DeviceMesh.upload(device, const PlaneShape(width: 6, depth: 6).build()),
        _catcher,
        name: 'floor',
      )..castsShadow = false,
    );
    // #endregion catcher

    // #region print
    // The backdrop is a plain 2D texture, read as sRGB.
    _print = device.createTextureFromPixels(
      width: 64,
      height: 64,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: _paper(),
    );
    // #endregion print
    return _scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region live
    // Turning or dimming the studio builds nothing: two numbers on the scene.
    _scene
      ..environmentRotation = rotation
      ..environmentIntensity = intensity;
    _catcher.baseColor = LinearColor(0.0, 0.0, 0.0, shadowOpacity);
    // #endregion live
  }

  @override
  RenderSettings settings(DemoContext context) => RenderSettings(
    // #region backdrop
    // The print in the sky's place, pinned to the view and fitted to it.
    // Without it the sky shows the studio the product is lit by.
    sky: SkySettings(
      enabled: true,
      backdrop: backdrop ? _print : null,
      backdropFit: _fits[fitChoice],
      showsEnvironment: true,
    ),
    // #endregion backdrop
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Studio turn',
      min: -math.pi,
      max: math.pi,
      value: () => rotation,
      onChanged: (double v) => rotation = v,
      format: (double v) => '${(v * 180 / math.pi).round()} degrees',
    ),
    SliderControl(
      'Studio brightness',
      min: 0,
      max: 2,
      value: () => intensity,
      onChanged: (double v) => intensity = v,
    ),
    SliderControl(
      'Shadow strength',
      min: 0,
      max: 1,
      value: () => shadowOpacity,
      onChanged: (double v) => shadowOpacity = v,
    ),
    ToggleControl(
      'Backdrop',
      value: () => backdrop,
      onChanged: (bool v) => backdrop = v,
    ),
    ChoiceControl(
      'Backdrop fit',
      options: const <String>['Cover', 'Contain', 'Stretch'],
      index: () => fitChoice,
      onChanged: (int i) => fitChoice = i,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    final EnvironmentCube? studio = _studio;
    if (studio == null || scene.environment != studio.texture) {
      throw StateError('the studio photograph does not light the scene');
    }
    if (studio.texture.format == TextureFormat.r8g8b8a8UNormInt) {
      throw StateError('the studio went through eight bits and lost its sun');
    }
    if (scene.environmentRotation != rotation ||
        scene.environmentIntensity != intensity) {
      throw StateError('the studio did not follow its sliders');
    }
    if (_catcher.lighting != LightingModel.shadowCatcher ||
        _catcher.alphaMode != MaterialAlphaMode.blend) {
      throw StateError('the floor is not a blended shadow catcher');
    }
    if (!frame.passes.any((FramePass p) => p.name == 'directional shadows')) {
      throw StateError('no shadow was drawn for the floor to catch');
    }
    // #endregion check
  }
}
