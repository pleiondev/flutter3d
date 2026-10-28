/// An effect of your own that reads what it drew the frame before: a
/// picture that arrives with fresh noise every frame settles into a clean
/// one as the effect blends each frame into its own history.
///
/// Quoted by `effect_history.md` and shown whole in the Source tab.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `effect-history` page: a screen showing a soft picture under heavy
/// noise that changes every frame, and a full-screen effect that keeps its
/// last output and blends the new frame into it. Its check is that the
/// effect ran and kept a history.
final class EffectHistoryDemo extends ShowcaseDemo {
  /// Whether the effect runs.
  bool accumulate = true;

  /// How much of each pixel comes from the effect's last frame.
  double weight = 0.85;

  /// The noisy picture's size, in texels.
  static const int side = 96;

  late final TextureHandle _noisy;
  late final FullscreenEffect _effect;
  final Uint8List _pixels = Uint8List(side * side * 4);
  final math.Random _random = math.Random(7);

  // #region params
  /// `AccumulateInfo.params`: the history's weight, whether there is one,
  /// and one texel of the picture, written in place every frame.
  final Float32List _params = Float32List(4);
  // #endregion params

  /// The effect's pass, for the tests.
  FullscreenEffect get effect => _effect;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 1.25
      ..yaw = 0.0
      ..pitch = 0.0;
  }

  @override
  Scene build(DemoContext context) {
    final GraphicsDevice device = context.device;
    _noisy = device.createTextureFromPixels(
      width: side,
      height: side,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(_pixels),
    );
    // #region effect
    // The engine's own accumulation stage, which every backend carries: it
    // blends the picture (`current_texture`) with its history along a
    // velocity, here none, and clamps the history to what this frame shows
    // around each pixel so an edge that moved cannot leave a ghost.
    _effect = FullscreenEffect.present(
      name: 'accumulate',
      shader: context.renderer.shaders['TemporalAccumulate']!,
      history: true,
      sourceSlot: 'current_texture',
      textures: <String, TextureHandle>{
        'velocity_texture': device.createTextureFromPixels(
          width: 1,
          height: 1,
          format: TextureFormat.r8g8b8a8UNormInt,
          pixels: ByteData(4),
        ),
      },
      uniforms: <String, Map<String, Float32List>>{
        'AccumulateInfo': <String, Float32List>{'params': _params},
      },
    );
    context.renderer.renderSteps.addNode(_effect);
    // #endregion effect
    final Quaternion upright = Quaternion.axisAngle(
      Vector3(1.0, 0.0, 0.0),
      math.pi / 2,
    );
    return Scene()..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          const PlaneShape(width: 1.6, depth: 0.9).build(),
        ),
        RenderMaterial(
          name: 'noisy picture',
          lighting: LightingModel.unlit,
          albedo: _noisy,
          doubleSided: true,
        ),
        name: 'screen',
      )..setRotation(upright),
    );
  }

  @override
  void update(DemoContext context, double dt) {
    // #region noise
    // A soft picture, a disc on a gradient, under noise as strong as the
    // picture itself, drawn again every frame: what a renderer that takes
    // one sample a frame hands over.
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final double dx = x - side * 0.5, dy = y - side * 0.5;
        final double disc = dx * dx + dy * dy < side * side * 0.09 ? 0.5 : 0.0;
        final double base = 0.2 + 0.3 * x / side + disc;
        final int at = (y * side + x) * 4;
        for (var c = 0; c < 3; c++) {
          final double noisy = base + (_random.nextDouble() - 0.5) * 0.7;
          _pixels[at + c] = (noisy.clamp(0.0, 1.0) * 255).round();
        }
        _pixels[at + 3] = 255;
      }
    }
    unawaited(
      context.device.overwriteTexture(_noisy, ByteData.sublistView(_pixels)),
    );
    // #endregion noise
  }

  @override
  void resize(DemoContext context, int width, int height) {
    // #region switch
    if (accumulate && !_effect.enabled) _effect.resetHistory();
    _effect.enabled = accumulate;
    _params
      ..[0] = weight
      ..[1] = 1.0
      ..[2] = 1.0 / width
      ..[3] = 1.0 / height;
    // #endregion switch
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Blend into history',
      value: () => accumulate,
      onChanged: (bool value) => accumulate = value,
    ),
    SliderControl(
      'History weight',
      min: 0.0,
      max: 0.95,
      value: () => weight,
      onChanged: (double value) => weight = value,
      format: (double value) => value.toStringAsFixed(2),
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the screen was not drawn');
    }
    if (!accumulate) return;
    // #region check
    if (!frame.passes.any((FramePass pass) => pass.name == 'accumulate')) {
      throw StateError('the effect did not run');
    }
    if (_effect.historyFrames < 1) {
      throw StateError('the effect kept no history');
    }
    // #endregion check
  }
}
