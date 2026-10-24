/// SMAA tuned at run time: its threshold says what an edge is, and its
/// search says how far along a staircase it looks for the ends.
///
///     dart test test/smaa_settings_test.dart
library;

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
  test('the default is the ultra preset, and draws what it always drew', () {
    expect(const SmaaSettings(), SmaaSettings.ultra);
    expect(_render(_smaa(SmaaSettings.ultra)), _render(_smaa()));
  });

  test('a search too short for the staircase leaves it stepped', () {
    // A tilt of a degree and a half makes steps about forty pixels long. A
    // search of two pixels each way never finds their ends, so the middle of
    // each step is smoothed as though it were flat; thirty-two finds them.
    // Mutation: drop `search` from the weights pass, and both draw alike.
    final reference = _downsample(
      _render(const AntiAliasSettings(), factor: 8),
      8,
    );
    final hard = _error(_render(const AntiAliasSettings()), reference);
    final short = _error(
      _render(_smaa(const SmaaSettings(searchSteps: 2))),
      reference,
    );
    final long = _error(_render(_smaa()), reference);
    // ignore: avoid_print
    print('error: hard $hard, search 2 $short, search 32 $long');
    expect(long, lessThan(short * 0.85));
    expect(short, lessThan(hard));
  });

  test('a threshold above every step finds no edge', () {
    expect(
      _render(_smaa(const SmaaSettings(threshold: 1.0))),
      _render(const AntiAliasSettings()),
    );
  });

  test('the presets walk further as they go up', () {
    expect(
      SmaaSettings.low.searchSteps,
      lessThan(SmaaSettings.medium.searchSteps),
    );
    expect(
      SmaaSettings.medium.searchSteps,
      lessThan(SmaaSettings.high.searchSteps),
    );
    expect(
      SmaaSettings.high.searchSteps,
      lessThan(SmaaSettings.ultra.searchSteps),
    );
    expect(
      SmaaSettings.low.threshold,
      greaterThan(SmaaSettings.ultra.threshold),
    );
  });
}
