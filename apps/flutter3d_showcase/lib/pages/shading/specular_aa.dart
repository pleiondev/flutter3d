// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A polished metal plate machined into ridges finer than a pixel, sliding
/// slowly under a low sun: with specular anti-aliasing on, its highlight
/// holds still; off, it crawls and sparkles.
///
/// Quoted by `specular_aa.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `specular-aa` page: one ridged plate of polished steel, seen from
/// above as it slides. Its check is that the plate was drawn and that the
/// setting it switches is on by default.
final class SpecularAaDemo extends ShowcaseDemo {
  /// Whether the frame widens the highlight where the normal turns within a
  /// pixel; on by default, as `RenderSettings` has it.
  bool antiAliased = true;

  /// Whether the plate slides on its own.
  bool sliding = true;

  /// How far the plate is moved along x, in metres.
  double shift = 0.0;

  double _time = 0.0;
  late final MeshNode _plate;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 1.4
      ..yaw = 0.0
      ..pitch = 1.45;
  }

  // #region ridges
  /// A one-metre plate in [columns] strips whose vertex normals lean half a
  /// radian left and right in turn: the surface of a machined or knurled
  /// part, its grooves too fine for the mesh to need to model them.
  static MeshData ridges({int columns = 320}) {
    final MeshData flat = PlaneShape(widthSegments: columns).build();
    final VertexLayout layout = flat.layout;
    final int stride = layout.floatsPerVertex;
    final int position = layout.floatOffsetOf(VertexLayout.position.name);
    final int normal = layout.floatOffsetOf(VertexLayout.normal.name);
    final Float32List vertices = Float32List.fromList(flat.vertices);
    for (var v = 0; v < flat.vertexCount; v++) {
      final int base = v * stride;
      final int column = ((vertices[base + position] + 0.5) * columns).round();
      final double side = column.isEven ? 1.0 : -1.0;
      vertices[base + normal] = math.sin(0.5) * side;
      vertices[base + normal + 1] = math.cos(0.5);
      vertices[base + normal + 2] = 0.0;
    }
    return MeshData(layout: layout, vertices: vertices, indices: flat.indices);
  }
  // #endregion ridges

  @override
  Scene build(DemoContext context) {
    // #region steel
    _plate = MeshNode(
      DeviceMesh.upload(context.device, ridges()),
      RenderMaterial(
        name: 'polished steel',
        baseColor: LinearColor.fromSrgb(0.95, 0.93, 0.88, 1.0),
        metallic: 1.0,
        roughness: 0.08,
      ),
      name: 'plate',
    );
    // #endregion steel
    return Scene()
      ..ambientIntensity = 0.05 * LightNode.legacyUnit
      ..add(_plate)
      ..add(
        // A sun low from the side, where the leaning ridges catch it.
        LightNode(name: 'sun', intensity: 4.0 * LightNode.legacyUnit)
          ..setRotationYawPitchRoll(math.pi / 2, -1.2, 0.0),
      );
  }

  @override
  void update(DemoContext context, double dt) {
    // #region slide
    // A few millimetres either way, slowly: less than a pixel a frame, which
    // is exactly the move that makes a sub-pixel highlight jump.
    if (sliding) {
      _time += dt;
      shift = 0.004 * math.sin(_time * 0.8);
    }
    _plate.setPosition(shift, 0.0, 0.0);
    // #endregion slide
  }

  // #region setting
  @override
  RenderSettings settings(DemoContext context) =>
      RenderSettings(specularAntiAliasing: antiAliased);
  // #endregion setting

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Specular anti-aliasing',
      value: () => antiAliased,
      onChanged: (bool value) => antiAliased = value,
    ),
    ToggleControl(
      'Slide the plate',
      value: () => sliding,
      onChanged: (bool value) => sliding = value,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the plate was not drawn');
    }
    // The guide says the setting is on unless a frame turns it off.
    if (!const RenderSettings().specularAntiAliasing) {
      throw StateError('specular anti-aliasing is off by default');
    }
  }
}
