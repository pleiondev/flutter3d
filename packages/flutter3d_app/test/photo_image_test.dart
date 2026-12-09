/// A still as a `ui.Image`, for a thumbnail grid or a sticker picker,
/// drawn on any device.
///
///     flutter test test/photo_image_test.dart
@TestOn('vm')
library;

import 'dart:ui' as ui;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a still drawn on the CPU device comes back as an image', () async {
    // Mutation: place each block of rows at row 0 in `capturePhotoImage` —
    // the rows of the second tile overwrite the first, and the bottom half
    // stays transparent black.
    final device = CpuDevice(
      width: 32,
      height: 16,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final camera = CameraNode(
      projection: const PerspectiveProjection(fieldOfView: 0.9),
    )..setPosition(0.0, 0.0, 3.0);
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(20.0, 20.0, 1.0)).build(),
          ),
          RenderMaterial(lighting: LightingModel.unlit)
            ..baseColor = const LinearColor(1.0, 0.0, 0.0, 1.0),
        ),
      )
      ..add(camera);

    // 64 × 32 in tiles of 32 × 16: two strips of rows, both read.
    final image = await capturePhotoImage(
      renderer: Renderer.create(device: device),
      scene: scene,
      camera: camera,
      width: 64,
      height: 32,
      tileWidth: 32,
      tileHeight: 16,
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        look: LookSettings(dither: 0.0),
      ),
    );
    addTearDown(image.dispose);
    expect((image.width, image.height), (64, 32));

    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    for (final (x, y) in <(int, int)>[(10, 10), (50, 28)]) {
      final at = (y * 64 + x) * 4;
      final pixel = rgba.sublist(at, at + 4);
      expect(pixel[0], greaterThan(200), reason: 'red at ($x, $y): $pixel');
      // The tone curve lifts a saturated red's other channels a little.
      expect(pixel[1], lessThan(128), reason: 'green at ($x, $y): $pixel');
      expect(pixel[2], lessThan(128), reason: 'blue at ($x, $y): $pixel');
      expect(pixel[3], 255, reason: 'opaque at ($x, $y): $pixel');
    }
  });
}
