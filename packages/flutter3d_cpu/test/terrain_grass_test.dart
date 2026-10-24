/// The terrain's layers and the grass stage — D50: ground painted by height
/// and slope, and blades that the wind bends and distance thins, each
/// through the renderer, their numbers through the slot table (D21).
///
///     dart test test/terrain_grass_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show GraphicsDevice;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const int _size = 48;

/// The frame of [node] seen from [eye], lit by one directional light
/// travelling along [travel], with no ambient.
Float32List _render(
  MeshNode Function(GraphicsDevice device)? node, {
  required Vector3 travel,
  Vector3? eye,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final at = eye ?? Vector3(0.0, 0.0, 3.0);
  final camera = CameraNode()
    ..setPosition(at.x, at.y, at.z)
    ..lookAt(Vector3.zero());
  final light = LightNode(
    intensity: 3.0 * LightNode.legacyUnit,
    castsShadow: false,
  )..lookAt(travel);
  final scene = Scene()
    ..add(camera)
    ..add(light)
    ..ambientIntensity = 0.0;
  if (node != null) scene.add(node(device));
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      specular: 0.0,
    ),
  );
  return device.readHdrPixels(result.frame);
}

MaterialParameters _parameters(Map<String, List<double>> values) =>
    MaterialParameters.over(<String, Float32List>{
      for (final MapEntry(:key, :value) in values.entries)
        key: Float32List.fromList(value),
    });

/// The colour at pixel ([x], [y]).
Vector3 _at(Float32List hdr, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector3(hdr[i], hdr[i + 1], hdr[i + 2]);
}

/// The frame with nothing in it but the sky, for [_centroid] to tell the
/// blade from.
final Float32List _sky = _render(null, travel: Vector3(0.0, 0.0, -1.0));

/// The mean column of the pixels in rows [top] to [bottom] that differ from
/// the empty frame by more than [floor], and how many.
(double, int) _centroid(
  Float32List hdr, {
  double floor = 0.01,
  int top = 0,
  int bottom = _size,
}) {
  var sum = 0.0;
  var count = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = 0; x < _size; x++) {
      final difference = _at(hdr, x, y) - _at(_sky, x, y);
      if (difference.x.abs() + difference.y.abs() + difference.z.abs() <=
          floor) {
        continue;
      }
      sum += x;
      count++;
    }
  }
  return (count == 0 ? 0.0 : sum / count, count);
}

/// The brightest pixel of the frame, by the sum of its channels.
double _brightest(Float32List hdr) {
  var best = 0.0;
  for (var i = 0; i < hdr.length; i += 4) {
    final sum = hdr[i] + hdr[i + 1] + hdr[i + 2];
    if (sum > best) best = sum;
  }
  return best;
}

void main() {
  group('terrain layers', () {
    MeshNode Function(GraphicsDevice) sphere(
      Map<String, List<double>> values,
    ) =>
        (device) => MeshNode(
          DeviceMesh.upload(device, const SphereShape().build()),
          RenderMaterial(
            lighting: LightingModel.terrainLayers,
            parameters: _parameters(values),
          ),
        );

    // Seen from the front and lit from the front and above: the top of the
    // sphere is flat ground, its middle a wall.
    final eye = Vector3(0.0, 1.2, 3.0);
    final light = Vector3(0.0, -1.0, -1.0);

    test('rock on what is steep, the ground on what is flat', () {
      final hdr = _render(
        sphere(const <String, List<double>>{}),
        travel: light,
        eye: eye,
      );
      // The sphere's crown, near the top of its disc, and its flank.
      final crown = _at(hdr, 24, 15);
      final flank = _at(hdr, 24, 30);
      expect(crown.y, greaterThan(crown.x * 1.08));
      expect(crown.y, greaterThan(crown.z * 1.3));
      expect((flank.y - flank.x).abs(), lessThan(flank.x * 0.1));
    });

    test('a height offset brings the snow down onto it', () {
      final hdr = _render(
        sphere(<String, List<double>>{
          'heightOffset': <double>[100.0],
        }),
        travel: light,
        eye: eye,
      );
      final crown = _at(hdr, 24, 15);
      // Snow is near white: blue as bright as green.
      expect(crown.z, greaterThan(crown.y * 0.9));
    });

    test('a mask paints over the rules where its strength says', () {
      final hdr = _render(
        sphere(<String, List<double>>{
          'soften': <double>[2.0, 0.08, 1.0, 0.0],
        }),
        travel: light,
        eye: eye,
      );
      // No mask bound reads white: every layer painted, the last on top,
      // which out of the box is sand — red over blue.
      final crown = _at(hdr, 24, 15);
      expect(crown.x, greaterThan(crown.z * 1.1));
      expect(crown.x, greaterThan(crown.y));
    });
  });

  group('grass', () {
    // A blade half a metre either side of its node, its root at the mesh's
    // own y of nought: the lower half stands still, the upper half bends.
    MeshNode Function(GraphicsDevice) blade(Map<String, List<double>> values) =>
        (device) => MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(0.4, 1.0, 0.1)).build(),
          ),
          RenderMaterial(
            lighting: LightingModel.grass,
            parameters: _parameters(<String, List<double>>{
              'bladeHeight': <double>[0.5],
              ...values,
            }),
          ),
        );

    final light = Vector3(0.0, 0.0, -1.0);

    test('the wind bends a blade downwind', () {
      final still = _centroid(
        _render(
          blade(<String, List<double>>{
            'wind': <double>[1.0, 0.0, 0.0, 0.0],
          }),
          travel: light,
        ),
        bottom: _size ~/ 2,
      );
      final blown = _centroid(
        _render(
          blade(<String, List<double>>{
            'wind': <double>[1.0, 0.0, 0.8, 0.0],
            'gust': <double>[0.0, 0.0, 12.0, 0.0],
          }),
          travel: light,
        ),
        bottom: _size ~/ 2,
      );
      expect(still.$2, greaterThan(20));
      // Mutation: leave the vertex where the mesh put it, and the blade's
      // middle stays on the axis.
      expect(blown.$1, greaterThan(still.$1 + 1.0));
    });

    test('far from the eye a blade shrinks away', () {
      final near = _centroid(
        _render(
          blade(<String, List<double>>{
            'lod': <double>[5.0, 10.0, 0.0, 0.0],
            'eye': <double>[0.0, 0.0, 3.0],
          }),
          travel: light,
        ),
      );
      final far = _centroid(
        _render(
          blade(<String, List<double>>{
            'lod': <double>[5.0, 10.0, 0.0, 0.0],
            'eye': <double>[0.0, 0.0, 30.0],
          }),
          travel: light,
        ),
      );
      expect(near.$2, greaterThan(20));
      expect(far.$2, lessThan(near.$2 ~/ 2));
    });

    test('a light behind a blade comes through it', () {
      final through = _brightest(
        _render(blade(const <String, List<double>>{}), travel: -light),
      );
      final opaque = _brightest(
        _render(
          blade(<String, List<double>>{
            'translucency': <double>[0.0],
          }),
          travel: -light,
        ),
      );
      expect(through, greaterThan(opaque + 0.05));
    });

    test('its vertex stage casts the shadow of where it sways', () {
      expect(LightingModel.grass.vertexShaderName, 'GrassVertex');
      expect(LightingModel.grass.vertexStageInDepthPasses, isTrue);
      expect(
        LightingModel.grass.vertexVariants,
        contains(VertexStageVariant.instanced),
      );
    });
  });
}
