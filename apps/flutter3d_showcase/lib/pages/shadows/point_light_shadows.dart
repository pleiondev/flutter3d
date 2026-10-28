/// Shadows from a lamp and from a spotlight, drawn into a cube map.
///
/// Quoted by `point_light_shadows.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `point-light-shadows` page: a column and a ball between a lamp and a
/// spot, both casting into cube maps. Its check is that a cube shadow pass
/// ran and no light was refused its shadow.
final class PointLightShadowsDemo extends ShowcaseDemo {
  /// How soft the cube shadows' edges are, in texels, 0 to 16.
  double softness = 4.0;

  /// How far the cube shadows are pushed back, in metres, 0 to 0.5.
  double bias = 0.08;

  /// The size of each cube face: 0 for 128, 1 for 256, 2 for 512 texels.
  int sizeChoice = 1;

  /// Which faces of a caster draw into the cube: 0 front, 1 back, 2 both.
  int facesChoice = 1;

  /// The lamp's bulb radius in metres, 0 to 0.3: its own shadow's softness,
  /// which the spot does not share.
  double bulb = 0.1;

  late final LightNode _lamp;

  static const List<int> _sizes = <int>[128, 256, 512];
  static const List<ShadowCasterFaces> _faces = <ShadowCasterFaces>[
    ShadowCasterFaces.front,
    ShadowCasterFaces.back,
    ShadowCasterFaces.both,
  ];

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 9.0
      ..pitch = 0.55
      ..yaw = 0.7;
  }

  @override
  Scene build(DemoContext context) {
    final RenderMaterial stone = RenderMaterial(
      name: 'stone',
      baseColor: LinearColor.fromSrgb(0.78, 0.76, 0.72, 1.0),
      roughness: 0.9,
    );
    final RenderMaterial floorStone = stone.copy()..doubleSided = true;
    final RenderMaterial clay = RenderMaterial(
      name: 'clay',
      baseColor: LinearColor.fromSrgb(0.85, 0.45, 0.3, 1.0),
      roughness: 0.7,
    );
    final Scene scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const PlaneShape(width: 12, depth: 12).build(),
          ),
          floorStone,
          name: 'floor',
        ),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(12.0, 4.0, 0.3)).build(),
          ),
          stone,
          name: 'wall',
        )..setPosition(0.0, 2.0, -5.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(1.0, 2.0, 1.0)).build(),
          ),
          clay,
          name: 'column',
        )..setPosition(-1.0, 1.0, -1.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            SphereShape(radius: 0.7, segments: 24, rings: 12).build(),
          ),
          clay,
          name: 'ball',
        )..setPosition(1.8, 0.7, -2.0),
      );

    // #region lamp
    _lamp = LightNode(
      name: 'lamp',
      type: LightType.point,
      intensity: 50.0 * LightNode.legacyUnit,
      range: 16.0,
      castsShadow: true,
    )..setPosition(1.5, 3.2, 1.0);
    scene.add(_lamp);
    // #endregion lamp

    // #region spot
    scene.add(
      LightNode(
          name: 'spot',
          type: LightType.spot,
          intensity: 90.0 * LightNode.legacyUnit,
          range: 16.0,
          innerConeAngle: 0.2,
          outerConeAngle: 0.5,
          castsShadow: true,
        )
        ..setPosition(-4.0, 3.5, 3.5)
        ..lookAt(Vector3(-1.0, 0.5, -1.5)),
    );
    // #endregion spot
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region bulb
    _lamp.shadow = LightShadow(softness: bulb);
    // #endregion bulb
  }

  @override
  RenderSettings settings(DemoContext context) => RenderSettings(
    // #region settings
    shadows: ShadowSettings(
      cubeResolution: _sizes[sizeChoice],
      pointBias: bias,
      pointSoftness: softness,
      casterFaces: _faces[facesChoice],
    ),
    // #endregion settings
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Softness',
      min: 0,
      max: 16,
      value: () => softness,
      onChanged: (double v) => softness = v,
      format: (double v) => '${v.toStringAsFixed(1)} texels',
    ),
    SliderControl(
      'Bias',
      min: 0,
      max: 0.5,
      value: () => bias,
      onChanged: (double v) => bias = v,
      format: (double v) => '${v.toStringAsFixed(2)} m',
    ),
    ChoiceControl(
      'Face size',
      options: <String>[for (final int s in _sizes) '$s'],
      index: () => sizeChoice,
      onChanged: (int i) => sizeChoice = i,
    ),
    ChoiceControl(
      'Casters draw',
      options: const <String>['Front', 'Back', 'Both'],
      index: () => facesChoice,
      onChanged: (int i) => facesChoice = i,
    ),
    SliderControl(
      'Lamp bulb',
      min: 0,
      max: 0.3,
      value: () => bulb,
      onChanged: (double v) => bulb = v,
      format: (double v) => '${v.toStringAsFixed(2)} m',
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (!frame.passes.any((FramePass p) => p.name == 'point shadows')) {
      throw StateError('no cube shadow pass ran');
    }
    if (frame.shadowsDenied > 0) {
      throw StateError(
        '${frame.shadowsDenied} light(s) asked for a shadow and were refused',
      );
    }
    if (_lamp.shadow?.softness != bulb) {
      throw StateError('the lamp does not carry its own shadow');
    }
  }
}
