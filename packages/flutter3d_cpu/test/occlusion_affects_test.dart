/// `RenderMaterial.occlusionAffects`: an occlusion map that darkens the
/// lights, the sky, or both, under every lighting model the engine ships.
///
///     dart test test/occlusion_affects_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';

const int _size = 32;

/// The mean red of the HDR frame of a sphere drawn by [lighting], lit by a
/// light from behind the camera when [sun] and by a white ambient from
/// everywhere when [sky], with an occlusion map of black over all of it when
/// [affects] is not null.
double _render(
  LightingModel lighting, {
  required bool sun,
  required bool sky,
  OcclusionAffects? affects,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final occlusion = affects == null
      ? null
      : device.createTextureFromPixels(
          width: 1,
          height: 1,
          format: TextureFormat.r8g8b8a8UNormInt,
          pixels: ByteData.sublistView(Uint8List.fromList(<int>[0, 0, 0, 255])),
        );
  final camera = CameraNode()..setPosition(0.0, 0.0, 2.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, const SphereShape().build()),
        RenderMaterial(
          lighting: lighting,
          baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
          roughness: 0.8,
          occlusion: occlusion,
          occlusionAffects: affects ?? OcclusionAffects.both,
        ),
      ),
    )
    ..add(camera)
    ..ambientIntensity = sky ? LightNode.defaultIntensity : 0.0;
  // A scene with no light is given the renderer's default one, which is
  // direct light the sky-only frame would not expect.
  scene.defaultLightWhenUnlit = false;
  if (sun) scene.add(LightNode(intensity: 3.0 * LightNode.defaultIntensity));
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      // No highlight and no toon rim: what is left is the diffuse, which
      // the sun and the sky add to linearly.
      specular: 0.0,
    ),
  );
  final hdr = device.readHdrPixels(result.frame);
  // The middle of the sphere, inside its silhouette: the background is the
  // sky's, which no material darkens.
  final inside = <int>[
    for (var y = _size ~/ 2 - 4; y < _size ~/ 2 + 4; y++)
      for (var x = _size ~/ 2 - 4; x < _size ~/ 2 + 4; x++) (y * _size + x) * 4,
  ];
  return inside.fold(0.0, (sum, i) => sum + hdr[i]) / inside.length;
}

void main() {
  test('both is the default, on a render material and a surface', () {
    expect(RenderMaterial().occlusionAffects, OcclusionAffects.both);
    expect(SurfaceMaterial().occlusionAffects, OcclusionAffects.both);
    expect(
      RenderMaterial(
        occlusionAffects: OcclusionAffects.direct,
      ).copy().occlusionAffects,
      OcclusionAffects.direct,
    );
    expect(OcclusionAffects.byName('indirect'), OcclusionAffects.indirect);
    expect(OcclusionAffects.byName('sideways'), isNull);
  });

  for (final lighting in <LightingModel>[
    LightingModel.lambert,
    LightingModel.blinnPhong,
    LightingModel.toon,
    LightingModel.pbr,
    LightingModel.pbrLayered,
  ]) {
    test('${lighting.shaderName}: an occlusion of nought takes the light '
        'it is told to', () {
      final sunOnly = _render(lighting, sun: true, sky: false);
      final skyOnly = _render(lighting, sun: false, sky: true);
      expect(sunOnly, greaterThan(0.01));
      expect(skyOnly, greaterThan(0.01));

      double occluded(OcclusionAffects affects) =>
          _render(lighting, sun: true, sky: true, affects: affects);

      // Mutation: leave a model's ambient multiplied by the plain occlusion
      // and `direct` goes black with `both`.
      expect(occluded(OcclusionAffects.direct), closeTo(skyOnly, 1e-3));
      // Mutation: leave its light loop multiplied by it and `indirect` does.
      expect(occluded(OcclusionAffects.indirect), closeTo(sunOnly, 1e-3));
      // Mutation: read the packed strength unpacked and `both` is lit.
      expect(occluded(OcclusionAffects.both), closeTo(0.0, 1e-4));
    });
  }
}
