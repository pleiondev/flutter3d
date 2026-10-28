/// A mirror finish that shows the room it stands in, not the sky: a cube
/// captured from one point and convolved into a roughness chain on the
/// device.
///
/// Quoted by `reflection_probes.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `reflection-probes` page: a mirror ball before a red wall, reflecting the room through a probe's captured cube. Its check is
/// that the probe finished capturing and its pass drew into the cube.
final class ReflectionProbesDemo extends ShowcaseDemo {
  /// How strongly the probe's cube contributes, 0 to 2; written into the
  /// probe each frame.
  double intensity = 1.0;

  /// The mirror ball's roughness, 0.02 to 1: the higher, the blurrier the
  /// level of the probe's roughness chain it reads.
  double roughness = 0.06;

  /// Whether the probe knows the room's box, so a reflection lands on the
  /// wall it came from rather than on a sphere around the probe.
  bool boxed = true;

  late final ReflectionProbeNode _probe;
  late final RenderMaterial _ball;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 6.0
      ..pitch = 0.18
      ..yaw = 0.7;
    context.orbit.target.setValues(0.0, 0.7, 0.0);
  }

  @override
  Scene build(DemoContext context) {
    final RenderMaterial floor = RenderMaterial(
      name: 'floor',
      baseColor: LinearColor.fromSrgb(0.5, 0.5, 0.53, 1.0),
      roughness: 0.9,
      doubleSided: true,
    );
    final RenderMaterial wall = RenderMaterial(
      name: 'wall',
      baseColor: LinearColor.fromSrgb(0.82, 0.18, 0.14, 1.0),
      roughness: 0.9,
      doubleSided: true,
    );
    // #region ball
    final RenderMaterial ball = _ball = RenderMaterial(
      name: 'mirror ball',
      baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.92, 1.0),
      metallic: 1.0,
      roughness: roughness,
    );
    // #endregion ball

    // #region probe
    _probe = ReflectionProbeNode(name: 'probe', intensity: intensity)
      ..setPosition(0.0, 0.9, 0.0);
    // #endregion probe

    final MeshNode wallNode =
        MeshNode(
            DeviceMesh.upload(
              context.device,
              const PlaneShape(width: 3, depth: 4).build(),
            ),
            wall,
            name: 'wall',
          )
          ..setPosition(-2.0, 1.5, 0.0)
          ..setRotation(
            Quaternion.axisAngle(Vector3(0.0, 0.0, 1.0), -math.pi / 2),
          );

    return Scene()
      ..ambientIntensity = 0.15 * LightNode.legacyUnit
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const PlaneShape(width: 8, depth: 8).build(),
          ),
          floor,
          name: 'floor',
        ),
      )
      ..add(wallNode)
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            SphereShape(radius: 0.9, segments: 32, rings: 16).build(),
          ),
          ball,
          name: 'ball',
        )..setPosition(0.0, 0.9, 0.0),
      )
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.5, -0.7, -0.35)),
      )
      ..add(_probe);
  }

  // #region live
  @override
  void update(DemoContext context, double dt) {
    _probe.intensity = intensity;
    _ball.roughness = roughness;
    _probe.box = boxed ? _room : null;
  }
  // #endregion live

  // #region box
  // The room runs from the red wall at x = -2 to x = 2, from the floor to
  // four metres up, and eight metres deep. The probe hangs at 0.9 m, so the
  // box's centre sits 1.1 m above it.
  final ProbeBox _room = ProbeBox(
    size: Vector3(4.0, 4.0, 8.0),
    center: Vector3(0.0, 1.1, 0.0),
    blendDistance: 0.5,
  );
  // #endregion box

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Probe intensity',
      min: 0,
      max: 2,
      value: () => intensity,
      onChanged: (double v) => intensity = v,
    ),
    SliderControl(
      'Ball roughness',
      min: 0.02,
      max: 1,
      value: () => roughness,
      onChanged: (double v) => roughness = v,
    ),
    ToggleControl(
      'Box the room',
      value: () => boxed,
      onChanged: (bool v) => boxed = v,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (!_probe.isCaptured) {
      throw StateError('the probe never finished capturing its cube');
    }
    final FramePass capture = frame.passes.firstWhere(
      (FramePass p) => p.name == 'reflection probe 0',
      orElse: () => throw StateError('no reflection probe pass ran this frame'),
    );
    if (capture.drawCalls == 0) {
      throw StateError('the probe pass ran and drew nothing into its cube');
    }
    if (boxed && _probe.boxWeightAt(Vector3(0.0, 0.9, 0.0)) != 1.0) {
      throw StateError('the ball is not deep inside the probe\'s box');
    }
  }
}
