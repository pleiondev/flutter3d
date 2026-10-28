/// The six lighting models the engine ships, one sphere each, and the three
/// surfaces 1.0.0-rc.3 names beside them: skin, cloth and hair.
///
/// Quoted by `lighting_models.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `lighting-models` page: one sphere per lighting model the engine
/// ships, and a row for the three named beyond them. Its check is one draw
/// per sphere, each model a pipeline of its own.
final class LightingModelsDemo extends ShowcaseDemo {
  /// Every sphere's roughness, 0.05 to 1.
  double roughness = 0.4;

  /// The sun's intensity as a multiple of `LightNode.legacyUnit`, 0 to
  /// 6.
  double sunIntensity = 3.0;

  late final List<RenderMaterial> _materials;
  late final LightNode _sun;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 7.2
      ..pitch = 0.2
      ..yaw = 0.0
      ..apply();
  }

  @override
  Scene build(DemoContext context) {
    // #region models
    _materials = <RenderMaterial>[
      for (final LightingModel model in LightingModel.builtIn)
        RenderMaterial(
          name: model.label,
          lighting: model,
          baseColor: LinearColor.fromSrgb(0.85, 0.45, 0.3, 1.0),
          roughness: roughness,
        ),
    ];
    // #endregion models

    // #region surfaces
    _materials.addAll(<RenderMaterial>[
      for (final LightingModel model in <LightingModel>[
        LightingModel.subsurface,
        LightingModel.cloth,
        LightingModel.hair,
      ])
        RenderMaterial(
          name: model.label,
          lighting: model,
          baseColor: LinearColor.fromSrgb(0.85, 0.45, 0.3, 1.0),
          roughness: roughness,
        ),
    ]);
    // #endregion surfaces

    // #region row
    final DeviceMesh sphere = DeviceMesh.upload(
      context.device,
      const SphereShape(segments: 40, rings: 20).build(),
    );
    final Scene scene = Scene();
    for (var i = 0; i < _materials.length; i++) {
      scene.add(
        MeshNode(sphere, _materials[i], name: _materials[i].name)
          ..setPosition((i % 3 - 1) * 1.35, (1 - i ~/ 3) * 1.4, 0.0),
      );
    }
    // #endregion row

    // #region light
    _sun = LightNode(
      name: 'sun',
      intensity: sunIntensity * LightNode.legacyUnit,
    )..setLocalForward(Vector3(-0.4, -0.6, -0.7));
    scene.add(_sun);
    // #endregion light
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region live
    for (final RenderMaterial material in _materials) {
      material.roughness = roughness;
    }
    _sun.intensity = sunIntensity * LightNode.legacyUnit;
    // #endregion live
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Roughness',
      min: 0.05,
      max: 1,
      value: () => roughness,
      onChanged: (double v) => roughness = v,
    ),
    SliderControl(
      'Sun',
      min: 0,
      max: 6,
      value: () => sunIntensity,
      onChanged: (double v) => sunIntensity = v,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    final int models = LightingModel.builtIn.length + 3;
    final FramePass drawn = frame.passes.firstWhere(
      (FramePass pass) => pass.name == 'scene',
    );
    if (drawn.drawCalls != models) {
      throw StateError('${drawn.drawCalls} draws for $models spheres');
    }
    if (drawn.pipelineSwitches != models) {
      throw StateError(
        'the $models models used ${drawn.pipelineSwitches} pipelines; '
        'each model is a shader of its own',
      );
    }
  }
}
