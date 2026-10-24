/// A cut-out still that keeps its light — `A3`, `PhotoAlpha.glow`.
///
///     dart test test/photo_glow_test.dart
///
/// A product shot with bloom over a page: the glow round a lamp lies over
/// the transparent background, where the coverage is nought. `keep` holds
/// the colour premultiplied by that coverage, so the glow is clipped to
/// nothing; `glow` raises the alpha to the light instead, so the halo comes
/// along in the still and in a PNG, which keeps its colour straight.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 48;
const int _height = 36;

/// A small bright lamp in the middle of nothing, with bloom on.
Future<Uint8List> _capture(PhotoAlpha alpha, {double grain = 0.0}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode(
    projection: const PerspectiveProjection(fieldOfView: 0.9),
  )..setPosition(0.0, 0.0, 4.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(0.4)).build()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          emissive: Vector3.all(40.0).toLinearColor(),
        ),
      ),
    )
    ..add(camera);
  final pixels = Uint8List(_width * _height * 4);
  await capturePhoto(
    renderer: Renderer.create(device: device),
    scene: scene,
    camera: camera,
    width: _width,
    height: _height,
    settings: RenderSettings(
      bloom: const BloomSettings(intensity: 0.6),
      look: LookSettings(dither: 0.0, grain: grain),
    ),
    alpha: alpha,
    onRows: (PhotoRows rows) =>
        pixels.setAll(rows.top * rows.width * 4, rows.bytes),
  );
  return pixels;
}

/// Pixels over the background — nought coverage when kept — that carry
/// light when the glow is kept.
int _haloPixels(Uint8List kept, Uint8List glowing) {
  var count = 0;
  for (var i = 0; i < kept.length; i += 4) {
    if (kept[i + 3] == 0 && glowing[i + 3] > 0) count++;
  }
  return count;
}

void main() {
  test('glow keeps the bloom over a transparent background', () async {
    // Mutation: treat `glow` as `keep` in `capturePhoto` — the halo's
    // pixels keep nought coverage and the light is clipped to nothing.
    final kept = await _capture(PhotoAlpha.keep);
    final glowing = await _capture(PhotoAlpha.glow);
    expect(_haloPixels(kept, glowing), greaterThan(20));
    // The corner is far from the lamp and stays clear either way.
    expect(glowing.sublist(0, 4), <int>[0, 0, 0, 0]);
    // The lamp itself is covered in both.
    final middle = (_height ~/ 2 * _width + _width ~/ 2) * 4;
    expect(kept[middle + 3], 255);
    expect(glowing[middle + 3], 255);
  });

  test('glowing rows stay premultiplied', () async {
    final glowing = await _capture(PhotoAlpha.glow);
    for (var i = 0; i < glowing.length; i += 4) {
      final a = glowing[i + 3];
      expect(glowing[i], lessThanOrEqualTo(a));
      expect(glowing[i + 1], lessThanOrEqualTo(a));
      expect(glowing[i + 2], lessThanOrEqualTo(a));
    }
  });

  test('grain lands on the light and raises no coverage of its own', () async {
    // Mutation: raise the alpha after the finish rather than before — the
    // grain's speckles become coverage over the whole page.
    final plain = await _capture(PhotoAlpha.glow);
    final grainy = await _capture(PhotoAlpha.glow, grain: 0.2);
    for (var i = 3; i < plain.length; i += 4) {
      expect(grainy[i], plain[i]);
    }
  });

  test('PhotoAlpha names glow, after the two before it', () {
    expect(PhotoAlpha.values.last, same(PhotoAlpha.glow));
    expect(PhotoAlpha.byName('glow'), same(PhotoAlpha.glow));
  });
}
