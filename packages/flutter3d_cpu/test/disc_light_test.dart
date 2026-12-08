// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `AreaLightShape.disc` — `F18`: a round softbox, integrated as the octagon
/// of its own area.
///
///     dart test test/disc_light_test.dart
///
/// Held two ways: the octagon's form factor against a quadrature of the
/// disc itself, from receivers near and far and tilted; and a frame, where
/// a disc and the panel of the same area light a floor beneath them alike,
/// but a mirror shows the disc round.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/src/cpu_shaders_lighting.dart'
    show discOctagonScale, rectangleFormFactor;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

/// The irradiance a disc of unit radiance, centred at [center] with
/// half-axes [halfWidth] and [halfHeight] (emitting along their cross
/// product), delivers to the origin with normal [n], by quadrature over
/// polar patches.
double _disc(
  Vector3 n, {
  required Vector3 center,
  required Vector3 halfWidth,
  required Vector3 halfHeight,
  int rings = 300,
  int sectors = 600,
}) {
  final panelNormal = halfWidth.cross(halfHeight)..normalize();
  final scale = halfWidth.length * halfHeight.length;
  var total = 0.0;
  for (var i = 0; i < rings; i++) {
    final r0 = i / rings;
    final r1 = (i + 1) / rings;
    final r = (r0 + r1) * 0.5;
    final ringArea = math.pi * (r1 * r1 - r0 * r0) / sectors * scale;
    for (var j = 0; j < sectors; j++) {
      final a = (j + 0.5) / sectors * 2.0 * math.pi;
      final point =
          center +
          halfWidth.normalized() * (halfWidth.length * r * math.cos(a)) +
          halfHeight.normalized() * (halfHeight.length * r * math.sin(a));
      final distance2 = point.length2;
      final direction = point.normalized();
      final cosSurface = n.dot(direction);
      final cosPanel = -panelNormal.dot(direction);
      if (cosSurface <= 0.0 || cosPanel <= 0.0) continue;
      total += cosSurface * cosPanel / distance2 * ringArea;
    }
  }
  return total;
}

/// The octagon `SampleLight` builds for the same disc, seen from the origin.
List<Vector3> _octagon(Vector3 center, Vector3 halfWidth, Vector3 halfHeight) =>
    <Vector3>[
      for (var k = 0; k < 8; k++)
        center +
            (halfWidth * math.cos(k * math.pi / 4) +
                    halfHeight * math.sin(k * math.pi / 4))
                .scaled(discOctagonScale),
    ];

void main() {
  group('the octagon stands in for the disc', () {
    // A disc of radius 0.5 facing down, and receivers below it.
    final halfWidth = Vector3(0.5, 0.0, 0.0);
    final halfHeight = Vector3(0.0, 0.0, 0.5);
    for (final (name, center, n) in <(String, Vector3, Vector3)>[
      ('two metres below, facing up', Vector3(0, 2, 0), Vector3(0, 1, 0)),
      ('half a metre below', Vector3(0, 0.5, 0), Vector3(0, 1, 0)),
      ('off to one side', Vector3(1.2, 1.0, 0.3), Vector3(0, 1, 0)),
      ('tilted towards it', Vector3(1.0, 1.0, 0.0), Vector3(0.6, 0.8, 0.0)),
    ]) {
      test(name, () {
        // Emitting down: `cross(halfWidth, halfHeight)` is −Y.
        final truth = _disc(
          n,
          center: center,
          halfWidth: halfWidth,
          halfHeight: halfHeight,
        );
        final octagon = rectangleFormFactor(
          _octagon(center, halfWidth, halfHeight),
          n,
        );
        // Unit radiance: the form factor over π is the irradiance over π.
        expect(
          octagon / math.pi,
          closeTo(truth / math.pi, truth / math.pi * 0.01),
        );
      });
    }
  });

  test('a disc lights the floor beneath it as the panel of its area does', () {
    double floorUnder(AreaLightShape shape, double size) {
      final device = CpuDevice(
        width: 24,
        height: 24,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      final floor = MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(8.0, 0.1, 8.0)).build(),
        ),
        RenderMaterial(baseColor: LinearColor.white, roughness: 1.0),
      )..setPosition(0.0, -0.05, 0.0);
      final light =
          LightNode(type: LightType.area, intensity: 20 * LightNode.legacyUnit)
            ..width = size
            ..height = size
            ..areaShape = shape
            ..setPosition(0.0, 2.0, 0.0)
            ..setRotationYawPitchRoll(0.0, -math.pi / 2.0, 0.0);
      final camera = CameraNode()
        ..setPosition(0.0, 1.0, 0.01)
        ..lookAt(Vector3.zero());
      final scene = Scene()
        ..ambientIntensity = 0.0
        ..add(floor)
        ..add(light)
        ..add(camera);
      final result = Renderer.create(device: device).render(
        width: 24,
        height: 24,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
        settings: const RenderSettings(
          tonemap: false,
          bloom: BloomSettings(enabled: false),
          shadows: ShadowSettings(enabled: false),
        ),
      );
      final hdr = device.readHdrPixels(result.frame);
      return hdr[(12 * 24 + 12) * 4 + 1];
    }

    // A disc one metre across, and the square of its area.
    final disc = floorUnder(AreaLightShape.disc, 1.0);
    final panel = floorUnder(AreaLightShape.rectangle, math.sqrt(math.pi / 4));
    expect(disc, greaterThan(0.01));
    // Mutation: leave the disc to the panel's path (its corners a square
    // of side one, area 1 rather than π/4): the floor is a quarter brighter
    // per watt spread thinner, and the two part by far more than this.
    expect(disc, closeTo(panel, panel * 0.02));
  });

  test('the disc is an area light shape read by name', () {
    expect(AreaLightShape.byName('disc'), AreaLightShape.disc);
    expect(AreaLightShape.values, hasLength(3));
  });
}
