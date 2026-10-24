/// Grain that moves from frame to frame, pinned by the renderer's frame
/// number so a frame is the same frame on every run.
///
///     dart test test/animated_grain_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

const int _size = 24;

/// A renderer drawing a flat grey frame with [look], and a function that
/// draws its next frame and reads it back.
Float32List Function() _frames(LookSettings look, {double renderScale = 1.0}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
  final camera = CameraNode();
  final scene = Scene()..add(camera);
  return () {
    final result = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[
        CameraView(
          camera: camera,
          clearColor: LinearColor.fromSrgb(0.5, 0.5, 0.5, 1.0),
        ),
      ],
      settings: RenderSettings(
        bloom: const BloomSettings(enabled: false),
        look: look,
        renderScale: renderScale,
        spatialUpscale: SpatialUpscaleSettings(enabled: renderScale < 1.0),
      ),
    );
    return device.readHdrPixels(result.frame);
  };
}

const LookSettings _grain = LookSettings(grain: 0.08, dither: 0.0);

void main() {
  test('static grain is the same on every frame', () {
    final next = _frames(_grain);
    final first = next();
    expect(next(), first);
    expect(next(), first);
  });

  test('animated grain moves from one frame to the next', () {
    final next = _frames(_grain.copyWith(animatedGrain: true));
    final first = next();
    final second = next();
    var moved = 0;
    for (var i = 0; i < first.length; i += 4) {
      if (first[i] != second[i]) moved++;
    }
    expect(moved, greaterThan(_size * _size ~/ 2));
  });

  test('a frame of animated grain is the same frame on every run', () {
    final one = _frames(_grain.copyWith(animatedGrain: true));
    final two = _frames(_grain.copyWith(animatedGrain: true));
    one();
    two();
    expect(one(), two());
  });

  test('the pattern comes round every sixty-one frames', () {
    final next = _frames(_grain.copyWith(animatedGrain: true));
    final first = next();
    for (var i = 1; i < 61; i++) {
      expect(next(), isNot(first), reason: 'frame $i');
    }
    expect(next(), first);
  });

  test('upscaled, the grain after the upscale moves too', () {
    final next = _frames(
      _grain.copyWith(animatedGrain: true),
      renderScale: 0.5,
    );
    final first = next();
    expect(next(), isNot(first));
  });

  test('upscaled and static, it stays', () {
    final next = _frames(_grain, renderScale: 0.5);
    final first = next();
    expect(next(), first);
  });
}
