/// `LightNode.radius` on the software rasteriser: a sphere's highlight.
///
///     dart test test/sphere_light_test.dart
///
/// **A polished floor under one lamp, seen at an angle.** A point lamp makes
/// a small hot spot where the floor mirrors it. Given a radius, the spot
/// spreads, because the specular reads the light from the point of the
/// sphere nearest each pixel's mirror direction, and its peak drops, because
/// the lobe widened by the sphere's angle is normalised to carry the same
/// light. The diffuse is a point's either way.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LightType, LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 64;
const int _height = 48;

/// The frame of the floor under a lamp of [radius] metres, and a [type] of
/// light other than a point when asked.
Future<Uint8List> _frame({
  double radius = 0.0,
  LightType type = LightType.point,
}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final lamp =
      LightNode(
          type: type,
          intensity: 0.08 * LightNode.legacyUnit,
          radius: radius,
          outerConeAngle: 1.2,
          castsShadow: false,
        )
        ..setPosition(0.0, 1.5, 0.0)
        ..lookAt(Vector3(0.0, 0.0, 0.0));
  final floor = MeshNode(
    DeviceMesh.upload(device, const PlaneShape(width: 8, depth: 8).build()),
    RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0),
      metallic: 1.0,
      roughness: 0.12,
    ),
  );
  final camera = CameraNode()
    ..setPosition(0.0, 2.5, -3.0)
    ..lookAt(Vector3(0.0, 0.0, 0.5));
  final scene = Scene()
    ..ambientIntensity = 0.0
    ..add(floor)
    ..add(lamp)
    ..add(camera);
  final frame = Renderer.create(device: device).render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: camera,
        clearColor: const LinearColor(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: const RenderSettings(
      bloom: BloomSettings(enabled: false),
      look: LookSettings(dither: 0.0),
    ),
  );
  return (await device.readback(frame.frame)).buffer.asUint8List();
}

/// The green of every pixel, which a white lamp on a grey metal lights.
List<int> _greens(Uint8List frame) => <int>[
  for (var p = 0; p < _width * _height; p++) frame[p * 4 + 1],
];

/// How many pixels are lit past [level].
int _lit(List<int> greens, int level) => greens.where((g) => g > level).length;

void main() {
  test(
    'a bulb with a radius spreads its highlight and lowers its peak',
    () async {
      final point = _greens(await _frame());
      final bulb = _greens(await _frame(radius: 0.35));
      final peak = point.reduce((a, b) => a > b ? a : b);
      final bulbPeak = bulb.reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(60), reason: 'the point lamp lit no highlight');
      // Mutation: read the specular from the sphere's centre in
      // `sampleLight` (and `SampleLight`). The spot stays a point's size.
      expect(
        _lit(bulb, 20),
        greaterThan(_lit(point, 20) * 2),
        reason: 'the highlight did not spread',
      );
      // Mutation: drop `sphereNorm` from the metal-rough lobe. The spread spot
      // keeps the point's peak, adding light the bulb does not have.
      expect(bulbPeak, lessThan(peak), reason: 'the peak did not drop');
    },
  );

  test('a radius of nought, or on a spot, draws what a point drew', () async {
    // Mutation: pack the radius into a spot's cone too. Its inner cosine is
    // then the radius, and the cone changes.
    final point = await _frame();
    expect(await _frame(radius: 0.0), point);
    final spot = await _frame(type: LightType.spot);
    expect(await _frame(type: LightType.spot, radius: 0.35), spot);
  });
}
