// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Ground painted in layers by its height and slope, and a field of grass
/// grown over it, streamed in chunks round the eye and bent by the wind.
///
/// Quoted by `grass_and_terrain.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game_kit/world.dart'
    show GrassField, GrassGround, GrassSettings, grassBladeMesh;
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `grass-and-terrain` page: a hill whose flanks are rock and whose
/// crown is snow, in a meadow of blades that grow only where the ground is
/// flat enough. Its check is that the field grew blades on the flat and none
/// on the flanks, and drew them as instances.
final class GrassAndTerrainDemo extends ShowcaseDemo {
  late final CameraNode _camera;
  late final RenderMaterial _ground;
  late final RenderMaterial _blades;
  late final GrassField _field;
  double _time = 0.0;

  /// Where the snow starts, in metres above the meadow.
  double snowLine = 3.2;

  /// How far the wind pushes a blade's tip, in metres.
  double windStrength = 0.12;

  /// Where grass may grow: the same height, its slope and its height band.
  static const GrassGround _meadow = GrassGround(
    height: heightAt,
    maxSlope: 0.5,
    maxHeight: 3.0,
  );

  /// The ground's height at [x], [z]: a hill with a crown four and a half
  /// metres up, and a slow roll over the rest.
  static double heightAt(double x, double z) {
    final double r2 = x * x + (z + 3.0) * (z + 3.0);
    return 4.5 * math.exp(-r2 / 5.0) + 0.25 * math.sin(x * 0.7) * math.cos(z);
  }

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..target.setValues(0.0, 1.0, -1.5)
      ..distance = 11.0
      ..yaw = 0.25
      ..pitch = 0.32;
  }

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    // #region ground
    // Grass everywhere, rock where it is steep and snow above the snow line;
    // the rock's rule is the model's own, the snow's is moved down to the
    // hill. Each rule is heights from x to y and slopes from z to w.
    _ground = RenderMaterial(
      name: 'ground',
      lighting: LightingModel.terrainLayers,
      parameters: MaterialParameters()
        ..['rule2'] = <double>[snowLine, 1.0e6, 0.0, 0.5]
        ..['soften'] = <double>[0.4, 0.08, 0.0, 0.0],
    );
    // #endregion ground
    final MeshNode terrain = MeshNode(
      DeviceMesh.upload(context.device, _heightfield(48, 28.0)),
      _ground,
      name: 'terrain',
    );

    // #region blades
    // The grass stage bends each blade in the wind in its own vertex stage,
    // so the depth and shadow passes see the blade where it sways.
    _blades = RenderMaterial(
      name: 'blades',
      lighting: LightingModel.grass,
      baseColor: LinearColor.fromSrgb(0.4, 0.65, 0.25, 1.0),
      roughness: 0.7,
      doubleSided: true,
      parameters: MaterialParameters()
        ..['bladeHeight'] = <double>[1.0]
        ..['wind'] = <double>[1.0, 0.3, windStrength, 1.5]
        ..['eye'] = <double>[0.0, 0.0, 0.0]
        ..['time'] = <double>[0.0],
    );
    // #endregion blades

    // #region field
    // The field grows blades where its ground allows: no steeper than half a
    // radian and below three metres, where the snow may start. It streams
    // chunks of six metres round the eye and thins them past six.
    _field = GrassField(
      ground: _meadow,
      blade: DeviceMesh.upload(context.device, grassBladeMesh(width: 0.12)),
      material: _blades,
      settings: const GrassSettings(
        density: 10.0,
        chunkSize: 6.0,
        viewDistance: 18.0,
        fullDensityDistance: 6.0,
        chunksPerUpdate: 64,
      ),
      seed: 7,
    );
    // #endregion field

    return Scene()
      ..ambientIntensity = 0.2 * LightNode.legacyUnit
      ..add(terrain)
      ..add(_field.node)
      ..add(
        LightNode(name: 'sun', intensity: 2.6 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(0.3, -0.55, 1.0)),
      );
  }

  // #region every-frame
  /// The field streams its chunks round the eye, and the blades are told
  /// where the eye is and what time it is, for the wind and the thinning.
  @override
  void update(DemoContext context, double dt) {
    context.orbit.update(dt);
    _time += dt;
    final Vector3 eye = _camera.sceneMatrix.getTranslation();
    _field.update(eye);
    _blades.parameters
      ..['eye'] = <double>[eye.x, eye.y, eye.z]
      ..['time'] = <double>[_time];
  }
  // #endregion every-frame

  /// A square of [size] metres in [n] by [n] cells, raised to [heightAt],
  /// with normals from its slope and its texture coordinates across it.
  static MeshData _heightfield(int n, double size) {
    final Float32List vertices = Float32List((n + 1) * (n + 1) * 16);
    var v = 0;
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final double x = (i / n - 0.5) * size, z = (j / n - 0.5) * size;
        const double e = 0.01;
        final Vector3 normal = Vector3(
          heightAt(x - e, z) - heightAt(x + e, z),
          2.0 * e,
          heightAt(x, z - e) - heightAt(x, z + e),
        )..normalize();
        vertices.setAll(v, <double>[
          x, heightAt(x, z), z, //
          normal.x, normal.y, normal.z,
          i / n, j / n,
          1, 0, 0, 1,
          1, 1, 1, 1,
        ]);
        v += 16;
      }
    }
    return MeshData(
      layout: VertexLayout.standard,
      vertices: vertices,
      indices: Uint32List.fromList(<int>[
        for (var j = 0; j < n; j++)
          for (var i = 0; i < n; i++) ...<int>[
            j * (n + 1) + i,
            (j + 1) * (n + 1) + i,
            j * (n + 1) + i + 1,
            j * (n + 1) + i + 1,
            (j + 1) * (n + 1) + i,
            (j + 1) * (n + 1) + i + 1,
          ],
      ]),
    );
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    // #region controls
    SliderControl(
      'Snow line',
      min: 1.0,
      max: 5.0,
      value: () => snowLine,
      format: (double value) => '${value.toStringAsFixed(1)} m',
      onChanged: (double value) {
        snowLine = value;
        _ground.parameters['rule2'] = <double>[value, 1.0e6, 0.0, 0.5];
      },
    ),
    SliderControl(
      'Wind',
      min: 0.0,
      max: 0.4,
      value: () => windStrength,
      format: (double value) => '${value.toStringAsFixed(2)} m',
      onChanged: (double value) {
        windStrength = value;
        _blades.parameters['wind'] = <double>[1.0, 0.3, value, 1.5];
      },
    ),
    // #endregion controls
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    // The blades are the only instances here: those of the chunks in view.
    if (_field.drawn == 0 ||
        frame.instances == 0 ||
        frame.instances > _field.drawn) {
      throw StateError(
        'the field drew ${frame.instances} of ${_field.drawn} blades',
      );
    }
    // The hill's flanks are steeper than the field allows and its crown is
    // above the band: every blade drawn stands on the meadow, at the ground's
    // own height.
    final Matrix4 placed = Matrix4.identity();
    for (final chunk in _field.chunks) {
      final InstancedMeshNode? blades = chunk.instances;
      for (var i = 0; i < (blades?.count ?? 0); i++) {
        blades!.readTransform(i, placed);
        final Vector3 root = blades.sceneMatrix
            .multiplied(placed)
            .getTranslation();
        if (_meadow.slopeAt(root.x, root.z) > 0.5 ||
            root.y > 3.0 ||
            (root.y - heightAt(root.x, root.z)).abs() > 1e-3) {
          throw StateError('a blade stands off the meadow at $root');
        }
      }
    }
  }
}
