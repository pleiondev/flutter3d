// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Sixty-four coloured copies stored in one `InstancedMeshNode`.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `instancing` page: a field of coloured capsules in one
/// `InstancedMeshNode`, turning. Its check is that all of them were drawn
/// from it.
final class InstancingDemo extends ShowcaseDemo {
  /// How many capsules the field holds, and its capacity.
  static const int instanceCount = 64;

  /// How fast the field turns, in radians a second, 0 to 1.5.
  double rotationSpeed = 0.25;
  double _angle = 0.0;

  /// The copy outlined as selected, 0 to 63.
  int selected = 27;

  late final InstancedMeshNode _field;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 16.0
      ..pitch = 0.52
      ..yaw = 0.55;
  }

  @override
  Scene build(DemoContext context) {
    // #region batch
    _field = InstancedMeshNode(
      DeviceMesh.upload(
        context.device,
        const CapsuleShape(
          radius: 0.28,
          height: 0.55,
          segments: 20,
          rings: 6,
        ).build(),
      ),
      RenderMaterial(
        name: 'instance material',
        baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
        roughness: 0.48,
      ),
      capacity: instanceCount,
      name: 'capsule field',
    );
    // #endregion batch

    // #region instances
    const int side = 8;
    for (var i = 0; i < instanceCount; i++) {
      final int x = i % side;
      final int z = i ~/ side;
      final double height = 0.7 + 0.3 * math.sin(x * 0.9 + z * 0.65);
      final Matrix4 transform = Matrix4.identity()
        ..setTranslationRaw((x - 3.5) * 1.35, height, (z - 3.5) * 1.35)
        ..rotateY((x + z) * 0.24)
        ..scaleByDouble(1.0, 0.85 + height * 0.2, 1.0, 1.0);
      _field.addInstance(
        transform,
        color: LinearColor(
          0.3 + x / 12.0,
          0.32 + z / 13.0,
          0.78 - (x + z) / 36.0,
          1.0,
        ),
      );
    }
    // #endregion instances

    // #region scene
    final Scene scene = Scene()
      ..ambientColor = LinearColor(0.45, 0.52, 0.68)
      ..ambientIntensity = 0.13 * LightNode.legacyUnit
      ..add(_field)
      ..add(
        LightNode(name: 'sun', intensity: 3.2 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.5, -0.8, -0.32)),
      );
    // #endregion scene
    return scene;
  }

  @override
  void update(DemoContext context, double dt) {
    // #region motion
    _angle = (_angle + dt * rotationSpeed) % (math.pi * 2.0);
    _field.setRotationYawPitchRoll(_angle, 0.0, 0.0);
    // #endregion motion
  }

  @override
  RenderSettings settings(DemoContext context) => RenderSettings(
    // #region select
    highlightedInstances: <InstanceRef>[InstanceRef(_field, selected)],
    // #endregion select
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Selected copy',
      min: 0,
      max: instanceCount - 1.0,
      divisions: instanceCount - 1,
      value: () => selected.toDouble(),
      onChanged: (double value) => selected = value.round(),
      format: (double value) => '${value.round()}',
    ),
    SliderControl(
      'Field rotation',
      min: 0.0,
      max: 1.5,
      value: () => rotationSpeed,
      onChanged: (double value) => rotationSpeed = value,
      format: (double value) => value.toStringAsFixed(2),
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    if (_field.count != instanceCount ||
        _field.capacity < instanceCount ||
        frame.instances < instanceCount ||
        frame.drawCalls < 1) {
      throw StateError('the instanced field was not drawn');
    }
    if (InstanceRef(_field, selected).sceneBounds == null ||
        frame.debugLines < 12) {
      throw StateError('the selected copy was not outlined');
    }
    // #endregion check
  }
}
