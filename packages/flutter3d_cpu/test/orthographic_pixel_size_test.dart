/// An isometric scene keeps its pixel size across window sizes — `A4`,
/// `OrthographicProjection.pixelPerfect`.
///
///     dart test test/orthographic_pixel_size_test.dart
///
/// A four-unit square at eight pixels a unit drawn into three frames of
/// different sizes and shapes: it covers the same thirty-two pixels square
/// in each, where a lens holding its height scales it with the frame.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector4;

/// How many pixels of a [width] × [height] frame the square lights through
/// [lens], and the camera that drew it.
(int, CameraNode) _covered(Projection lens, int width, int height) {
  final device = CpuDevice(
    width: width,
    height: height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode(projection: lens)..setPosition(0.0, 0.0, 5.0);
  final square = MeshNode(
    DeviceMesh.upload(device, const PlaneShape(width: 4.0, depth: 4.0).build()),
    RenderMaterial(
      baseColor: LinearColor(0.0, 0.0, 0.0, 1.0),
      emissive: LinearColor(1.0, 1.0, 1.0),
    ),
  )..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
  final scene = Scene()
    ..add(square)
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: width,
    height: height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: const RenderSettings(
      tonemap: false,
      bloom: BloomSettings(enabled: false),
    ),
  );
  final Float32List hdr = device.readHdrPixels(result.frame);
  var lit = 0;
  for (var i = 0; i < hdr.length; i += 4) {
    if (hdr[i] > 0.5) lit++;
  }
  return (lit, camera);
}

void main() {
  const pixelPerfect = OrthographicProjection.pixelPerfect(
    pixelsPerUnit: 8.0,
    far: 10.0,
  );

  test('a unit is eight pixels in every frame', () {
    for (final (width, height) in const [(48, 48), (96, 64), (40, 72)]) {
      final (lit, _) = _covered(pixelPerfect, width, height);
      expect(lit, 32 * 32, reason: '$width x $height');
    }
  });

  test('a lens that holds its height scales the square with the frame', () {
    const held = OrthographicProjection(height: 6.0, far: 10.0);
    final (small, _) = _covered(held, 48, 48);
    final (large, _) = _covered(held, 96, 96);
    expect(large, greaterThan(small * 3));
  });

  test('the camera reads its matrices at the size it was drawn', () {
    final (_, camera) = _covered(pixelPerfect, 96, 64);
    // A unit to the right of the camera is eight of the frame's 96 pixels:
    // 16/96 of NDC's width of two.
    final clip = camera
        .viewProjection(96 / 64)
        .transform(Vector4(1.0, 0.0, 0.0, 1.0));
    expect(clip.x / clip.w, closeTo(16.0 / 96.0, 1e-5));
  });
}
