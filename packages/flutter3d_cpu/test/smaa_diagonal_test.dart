/// SMAA's diagonal search — `SmaaSettings.diagonalSteps`, 1.0.0-rc.3: an
/// edge near 45° comes out as one line, where the orthogonal search read
/// its one-pixel steps as runs between crossings.
///
///     dart test test/smaa_diagonal_test.dart
///
/// The card of `smaa_settings_test.dart`, tipped either way to near 45°,
/// held against the coverage an eight-times supersampled frame gives each
/// pixel. Measured when written: 27.8 for the orthogonal search at 42.4°,
/// 8.2 with the diagonal one, either slant; 25.6 against 9.5 at 40.1°.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

const int _width = 128;
const int _height = 64;

/// A white card tipped by [roll] on black, [factor] times the size, through
/// [antiAlias]. Unlit, so the only thing to smooth is the silhouette.
Float32List _render(
  AntiAliasSettings antiAlias, {
  double roll = 0.025,
  int factor = 1,
}) {
  final width = _width * factor;
  final height = _height * factor;
  final device = CpuDevice(
    width: width,
    height: height,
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
        ..setPosition(0.0, -0.3, -3.0)
        ..setRotationYawPitchRoll(0.0, 0.0, roll)
        ..setScale(8.0, 1.4, 0.05);
  final camera = CameraNode();
  final result = Renderer.create(device: device).render(
    width: width,
    height: height,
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
      antiAlias: antiAlias,
    ),
  );
  return device.readHdrPixels(result.frame);
}

/// [big] box-filtered down by [factor]: the coverage each pixel should have.
Float32List _downsample(Float32List big, int factor) {
  final out = Float32List(_width * _height);
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      var sum = 0.0;
      for (var dy = 0; dy < factor; dy++) {
        for (var dx = 0; dx < factor; dx++) {
          sum +=
              big[((y * factor + dy) * _width * factor + x * factor + dx) * 4];
        }
      }
      out[y * _width + x] = sum / (factor * factor);
    }
  }
  return out;
}

/// The summed distance of [frame]'s red from [reference].
double _error(Float32List frame, Float32List reference) {
  var sum = 0.0;
  for (var i = 0; i < reference.length; i++) {
    sum += (frame[i * 4] - reference[i]).abs();
  }
  return sum;
}

AntiAliasSettings _smaa([SmaaSettings smaa = const SmaaSettings()]) =>
    AntiAliasSettings(enabled: true, method: EdgeSmoothing.smaa, smaa: smaa);

void main() {
  test('off by default, in every preset', () {
    for (final preset in <SmaaSettings>[
      SmaaSettings.low,
      SmaaSettings.medium,
      SmaaSettings.high,
      SmaaSettings.ultra,
    ]) {
      expect(preset.diagonalSteps, 0);
    }
  });

  for (final roll in <double>[0.74, -0.74, 0.7]) {
    test('an edge at ${(roll * 180 / math.pi).toStringAsFixed(1)}° comes out '
        'nearer its coverage with the search', () {
      // Mutation: leave `search.y` unread in the weights pass, and the two
      // frames are one; give every stair edge an eighth whatever its run
      // says, and the error stays where the orthogonal search left it.
      final reference = _downsample(
        _render(const AntiAliasSettings(), roll: roll, factor: 8),
        8,
      );
      final orthogonal = _error(_render(_smaa(), roll: roll), reference);
      final searched = _error(
        _render(_smaa(const SmaaSettings(diagonalSteps: 16)), roll: roll),
        reference,
      );
      expect(searched, lessThan(orthogonal * 0.5));
    });
  }

  test('exactly 45° is a line the steps already say', () {
    // Every step a pixel, so the orthogonal table and the stair agree on
    // an eighth each side: the search changes nothing there.
    const roll = math.pi / 4;
    final reference = _downsample(
      _render(const AntiAliasSettings(), roll: roll, factor: 8),
      8,
    );
    final orthogonal = _error(_render(_smaa(), roll: roll), reference);
    final searched = _error(
      _render(_smaa(const SmaaSettings(diagonalSteps: 16)), roll: roll),
      reference,
    );
    expect(searched, lessThanOrEqualTo(orthogonal));
  });

  test('a shallow edge is the orthogonal search\'s, as before', () {
    expect(
      _render(_smaa(const SmaaSettings(diagonalSteps: 16))),
      _render(_smaa()),
    );
  });
}
