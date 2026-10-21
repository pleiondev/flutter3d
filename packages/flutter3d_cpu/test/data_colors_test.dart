/// `RenderSettings.dataColors()`: the colour a material wrote reaches the
/// frame as that colour, and the edges stay smoothed.
///
///     dart test test/data_colors_test.dart
///
/// `forMeasurement()` gives the first and drops the second, which is right
/// for a frame read back as numbers and wrong for a picture a person reads a
/// colour scale off.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 64;

/// The red channel of a [_size]² frame of a flat unlit square of linear
/// 0.25, turned so its edges run diagonally, over black, under [settings].
Future<Uint8List> _square(RenderSettings settings) async {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
  final camera = CameraNode()
    ..setPosition(0, 0, 4)
    ..lookAt(Vector3.zero());
  final square = MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(1.6, 1.6, 0.01)).build(),
    ),
    RenderMaterial(
      lighting: LightingModel.unlit,
      baseColor: const LinearColor(0.25, 0.25, 0.25),
    ),
  )..setRotation(Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 6));
  final scene = Scene()
    ..add(square)
    ..add(camera);
  final frame = renderer.render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[
      CameraView(camera: camera, clearColor: LinearColor.fromSrgb(0, 0, 0, 1)),
    ],
    settings: settings,
  );
  final bytes = Uint8List.sublistView(await device.readback(frame.frame));
  return Uint8List.fromList(<int>[
    for (var i = 0; i < bytes.length; i += 4) bytes[i],
  ]);
}

/// Pixels well between the black around the square and its own colour: the
/// blend of an edge smoothed.
int _between(Uint8List red, int inside) =>
    red.where((v) => v > 24 && v < inside - 24).length;

void main() {
  // Edge smoothing switched on, and bloom on by default: the settings an
  // app draws with, before either method.
  const smoothed = RenderSettings(antiAlias: AntiAliasSettings(enabled: true));
  // 0.25 through the sRGB curve, in eight bits.
  const encoded = 137;

  test('the colour a material wrote is the colour read back', () async {
    final red = await _square(smoothed.dataColors());
    expect(red[(_size ~/ 2) * _size + _size ~/ 2], closeTo(encoded, 1));
  });

  test('the edges stay smoothed, where forMeasurement drops them', () async {
    final data = await _square(smoothed.dataColors());
    final measured = await _square(smoothed.forMeasurement());
    expect(_between(measured, encoded), 0);
    expect(_between(data, encoded), greaterThan(8));
  });

  test('bloom, the meter, the grade and the tone curve are off', () {
    final settings = const RenderSettings(
      exposure: 2,
      autoExposure: AutoExposureSettings(enabled: true),
      look: LookSettings(contrast: 1.4, vignette: 0.5),
      antiAlias: AntiAliasSettings(enabled: true),
    ).dataColors();
    expect(settings.tonemap, isFalse);
    expect(settings.exposure, 1.0);
    expect(settings.autoExposure.enabled, isFalse);
    expect(settings.bloom.enabled, isFalse);
    expect(settings.look.contrast, 1.0);
    expect(settings.look.vignette, 0.0);
    expect(settings.antiAlias.enabled, isTrue);
  });
}
