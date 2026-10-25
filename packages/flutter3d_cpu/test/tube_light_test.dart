/// `AreaLightShape.tube` — `F18`: a strip light that lights all round, drawn
/// as the lit stages draw it.
///
///     dart test test/tube_light_test.dart
///
/// **A light between a floor and a ceiling.** Two metres below and two
/// above, both rough and white; the camera looks at the gap from the side,
/// so the ceiling fills the top of the frame and the floor the bottom. A
/// rectangle aimed down lights the floor and leaves the ceiling dark; a tube
/// of the same length lights both alike.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const int _size = 40;

/// The brightest green of the top quarter of the frame and of the bottom one,
/// with [light] between the slabs.
(double, double) _ceilingAndFloor(LightNode light) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  MeshNode slab(double y) => MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(12.0, 0.1, 12.0)).build(),
    ),
    RenderMaterial(baseColor: LinearColor.white, roughness: 1.0),
  )..setPosition(0.0, y, 0.0);
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 5.0)
    ..lookAt(Vector3.zero());
  final scene = Scene()
    ..ambientIntensity = 0.0
    ..add(slab(-2.05))
    ..add(slab(2.05))
    ..add(light)
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: const RenderSettings(
      tonemap: false,
      bloom: BloomSettings(enabled: false),
      shadows: ShadowSettings(enabled: false),
    ),
  );
  final hdr = device.readHdrPixels(result.frame);
  var top = 0.0;
  var bottom = 0.0;
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final green = hdr[(y * _size + x) * 4 + 1];
      // The outer quarters: the middle of the frame is the background
      // seen through the gap.
      if (y < _size ~/ 4) {
        top = math.max(top, green);
      } else if (y >= _size * 3 ~/ 4) {
        bottom = math.max(bottom, green);
      }
    }
  }
  return (top, bottom);
}

/// Two metres long along x and a fifth across, aimed down as a panel.
LightNode _light(AreaLightShape shape) =>
    LightNode(type: LightType.area, intensity: 20.0 * LightNode.legacyUnit)
      ..width = 2.0
      ..height = 0.2
      ..areaShape = shape
      ..setRotationYawPitchRoll(0.0, -math.pi / 2.0, 0.0);

void main() {
  test('a panel aimed down lights the floor and not the ceiling', () {
    final (ceiling, floor) = _ceilingAndFloor(_light(AreaLightShape.rectangle));
    expect(floor, greaterThan(0.01));
    expect(ceiling, lessThan(floor * 0.01));
  });

  test('a tube lights the ceiling as it lights the floor', () {
    // Mutation: leave the tube to the rectangle's path in `SampleLight`
    // (`sampleLight` here): it is a sliver aimed at nothing in particular
    // and lights one side, or neither.
    final (ceiling, floor) = _ceilingAndFloor(_light(AreaLightShape.tube));
    expect(floor, greaterThan(0.01));
    expect(ceiling, closeTo(floor, floor * 0.1));
  });

  test('the tube is the panel its length by its diameter beneath it', () {
    // Straight below, the rectangle the tube turns to show the floor is the
    // panel aimed down, so the floor's brightest point is the same.
    final (_, panel) = _ceilingAndFloor(_light(AreaLightShape.rectangle));
    final (_, tube) = _ceilingAndFloor(_light(AreaLightShape.tube));
    expect(tube, closeTo(panel, panel * 0.1));
  });

  test('the shape is an open set read by name', () {
    expect(AreaLightShape.byName('tube'), AreaLightShape.tube);
    expect(AreaLightShape.byName('sphere'), isNull);
    expect(LightNode(type: LightType.area).areaShape, AreaLightShape.rectangle);
  });
}
