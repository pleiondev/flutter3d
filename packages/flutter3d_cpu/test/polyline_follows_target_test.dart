/// A `RenderMaterial.polyline` given no size follows the target it is drawn
/// into, so a line keeps its width in pixels through a resize with nobody
/// writing the new size anywhere.
///
///     dart test test/polyline_follows_target_test.dart
///
/// Measured in rendered pixels on the software device, the way
/// `polyline_test.dart` measures the band: the vertices say what was asked
/// for, the picture what the vertex stage made of it.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const double _lineWidth = 8;

/// How many pixels of the middle column a horizontal line through the centre
/// of a [width] × [height] frame covers, drawn with [material].
Future<int> _bandAcross(
  RenderMaterial material, {
  required int width,
  required int height,
}) async {
  final device = CpuDevice(
    width: width,
    height: height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
  final camera = CameraNode()
    ..setPosition(0, 0, 4)
    ..lookAt(Vector3.zero());
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          buildPolyline(<Vector3>[
            Vector3(-3, 0, 0),
            Vector3(3, 0, 0),
          ], width: _lineWidth),
        ),
        material,
      ),
    )
    ..add(camera);
  final frame = renderer.render(
    width: width,
    height: height,
    scene: scene,
    views: <CameraView>[
      CameraView(camera: camera, clearColor: LinearColor.fromSrgb(0, 0, 0, 1)),
    ],
    settings: const RenderSettings(),
  );
  final bytes = Uint8List.sublistView(await device.readback(frame.frame));
  final x = width ~/ 2;
  var covered = 0;
  for (var y = 0; y < height; y++) {
    final i = (y * width + x) * 4;
    if (bytes[i] > 64 || bytes[i + 1] > 64 || bytes[i + 2] > 64) covered++;
  }
  return covered;
}

void main() {
  test('a polyline given no size keeps its width through a resize', () async {
    // One material across both frames, as a view that resizes keeps it.
    final material = RenderMaterial.polyline();
    final small = await _bandAcross(material, width: 200, height: 100);
    final large = await _bandAcross(material, width: 400, height: 200);
    expect(small, inInclusiveRange(_lineWidth - 1, _lineWidth + 1));
    expect(large, inInclusiveRange(_lineWidth - 1, _lineWidth + 1));
    // Still following: nothing was written into it that would pin it to the
    // first frame's size.
    expect(material.polylineViewport, everyElement(0));
  });

  test('a polyline given its size draws against that size', () async {
    // The sizes win, as they always did: told 200 × 100 and drawn into
    // 400 × 200, the band is twice as wide in pixels.
    final material = RenderMaterial.polyline(
      viewportWidth: 200,
      viewportHeight: 100,
    );
    expect(
      await _bandAcross(material, width: 200, height: 100),
      inInclusiveRange(_lineWidth - 1, _lineWidth + 1),
    );
    expect(
      await _bandAcross(material, width: 400, height: 200),
      inInclusiveRange(2 * _lineWidth - 1, 2 * _lineWidth + 1),
    );
  });
}
