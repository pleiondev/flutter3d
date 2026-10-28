/// The knobs that decide how good the sun's shadow looks: the size of its map,
/// the bias that keeps it clean, how dark it is and how far it is fitted for.
///
/// Quoted by `shadow_settings.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `shadow-settings` page: a column and a ball on the ground under the
/// sun. Its check is that the sun drew a map holding both.
final class ShadowSettingsDemo extends ShowcaseDemo {
  /// The size of the sun's map: 0 for 256, up to 3 for 2048 texels.
  int resolutionChoice = 0;

  /// The depth bias that keeps a surface from shadowing itself, 0 to 0.02.
  double bias = 0.0015;

  /// How dark the shadow is, 0 to 1.
  double strength = 1.0;

  /// How far from the eye the map is fitted for, in metres, 3 to 40.
  double viewDistance = 40.0;

  /// Whether the sun carries a shadow of its own instead of the frame's.
  bool ownShadow = true;

  /// The sun's apparent radius in radians, 0 to 0.05: how wide its penumbra
  /// grows away from a contact.
  double softness = 0.02;

  static const List<int> _resolutions = <int>[256, 512, 1024, 2048];

  late final LightNode _sun;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 9.0
      ..pitch = 0.6
      ..yaw = 0.6;
  }

  @override
  Scene build(DemoContext context) {
    // #region ground
    final RenderMaterial stone = RenderMaterial(
      name: 'stone',
      baseColor: LinearColor.fromSrgb(0.75, 0.73, 0.68, 1.0),
      roughness: 0.9,
      doubleSided: true,
    );
    final Scene scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const PlaneShape(width: 14, depth: 14).build(),
          ),
          stone,
          name: 'ground',
        ),
      );
    // #endregion ground

    // #region casters
    final RenderMaterial clay = RenderMaterial(
      name: 'clay',
      baseColor: LinearColor.fromSrgb(0.85, 0.45, 0.3, 1.0),
      roughness: 0.7,
    );
    scene
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(1.2, 2.4, 1.2)).build(),
          ),
          clay,
          name: 'column',
        )..setPosition(-1.5, 1.2, 0.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            SphereShape(radius: 0.8, segments: 32, rings: 16).build(),
          ),
          clay,
          name: 'ball',
        )..setPosition(1.5, 0.8, 0.5),
      );
    // #endregion casters

    // #region sun
    _sun = LightNode(
      name: 'sun',
      intensity: 3.0 * LightNode.legacyUnit,
      castsShadow: true,
    )..setLocalForward(Vector3(-0.5, -0.9, -0.4));
    scene.add(_sun);
    // #endregion sun
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region own
    _sun.shadow = ownShadow
        ? LightShadow(softness: softness, resolution: 2048)
        : null;
    // #endregion own
  }

  @override
  RenderSettings settings(DemoContext context) => RenderSettings(
    // #region settings
    shadows: ShadowSettings(
      cascades: 2,
      resolution: _resolutions[resolutionChoice],
      bias: bias,
      strength: strength,
      viewDistance: viewDistance,
    ),
    // #endregion settings
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Map size',
      options: <String>[for (final int r in _resolutions) '$r'],
      index: () => resolutionChoice,
      onChanged: (int i) => resolutionChoice = i,
    ),
    SliderControl(
      'Bias',
      min: 0,
      max: 0.02,
      value: () => bias,
      onChanged: (double v) => bias = v,
      format: (double v) => v.toStringAsFixed(4),
    ),
    SliderControl(
      'Strength',
      min: 0,
      max: 1,
      value: () => strength,
      onChanged: (double v) => strength = v,
    ),
    SliderControl(
      'Distance',
      min: 3,
      max: 40,
      value: () => viewDistance,
      onChanged: (double v) => viewDistance = v,
      format: (double v) => '${v.round()} m',
    ),
    ToggleControl(
      'The sun\'s own shadow',
      value: () => ownShadow,
      onChanged: (bool v) => ownShadow = v,
    ),
    SliderControl(
      'Softness',
      min: 0,
      max: 0.05,
      value: () => softness,
      onChanged: (double v) => softness = v,
      format: (double v) => '${v.toStringAsFixed(3)} rad',
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (!frame.passes.any((FramePass p) => p.name == 'directional shadows')) {
      throw StateError('the sun drew no shadow map');
    }
    if (frame.shadowCasters < 2) {
      throw StateError(
        'expected the column and the ball in the map, '
        'got ${frame.shadowCasters}',
      );
    }
    final LightShadow? own = _sun.shadow;
    if (ownShadow && (own == null || own.softness != softness)) {
      throw StateError('the sun does not carry the shadow the panel set');
    }
  }
}
