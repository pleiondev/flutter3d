/// SMAA's corner rounding — `SmaaSettings.cornerRounding`, 1.0.0-rc.3: a
/// box's corners keep their blend where a hundred, the default, takes the
/// area table's.
///
///     dart test test/smaa_corner_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

const int _width = 96;
const int _height = 64;

/// A white card, turned a little so every edge is a staircase, on black,
/// through SMAA with [smaa].
Float32List _render(SmaaSettings smaa) {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final card =
      MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(
            lighting: LightingModel.unlit,
            baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
          ),
        )
        ..setPosition(0.0, 0.0, -3.0)
        ..setRotationYawPitchRoll(0.0, 0.0, 0.12)
        ..setScale(1.6, 1.0, 0.05);
  final camera = CameraNode();
  final result = Renderer.create(device: device).render(
    width: _width,
    height: _height,
    scene: Scene()
      ..add(card)
      ..add(camera),
    views: <CameraView>[
      CameraView(
        camera: camera,
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: RenderSettings(
      bloom: const BloomSettings(enabled: false),
      look: const LookSettings(dither: 0.0),
      antiAlias: AntiAliasSettings(
        enabled: true,
        method: EdgeSmoothing.smaa,
        smaa: smaa,
      ),
    ),
  );
  return device.readHdrPixels(result.frame);
}

double _distance(Float32List a, Float32List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i += 4) {
    sum += (a[i] - b[i]).abs();
  }
  return sum;
}

void main() {
  test('a hundred is the default, in every preset', () {
    expect(const SmaaSettings().cornerRounding, 100.0);
    for (final preset in <SmaaSettings>[
      SmaaSettings.low,
      SmaaSettings.medium,
      SmaaSettings.high,
      SmaaSettings.ultra,
    ]) {
      expect(preset.cornerRounding, 100.0);
    }
    expect(
      const SmaaSettings().copyWith(cornerRounding: 25.0).cornerRounding,
      25.0,
    );
  });

  test('a hundred leaves the picture as it was', () {
    final plain = _render(const SmaaSettings());
    final full = _render(const SmaaSettings(cornerRounding: 100.0));
    expect(_distance(plain, full), 0.0);
  });

  test('less than a hundred changes the corners and little else', () {
    final plain = _render(const SmaaSettings());
    final rounded = _render(const SmaaSettings(cornerRounding: 0.0));
    final moved = _distance(plain, rounded);
    expect(moved, greaterThan(0.0));
    // Four corners of a few pixels each: not a different picture.
    expect(moved, lessThan(20.0));
  });
}
