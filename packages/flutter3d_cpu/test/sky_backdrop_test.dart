/// `SkySettings.backdrop`: a picture behind the scene, fitted to the view.
///
///     dart test test/sky_backdrop_test.dart
///
/// **A picture red on its left half and blue on its right, twice as wide as
/// it is tall, behind a view a third wider than tall.** Covering, the view's
/// left edge is red and its right blue from top to bottom; contained, the
/// picture's height leaves bars of the clear colour above and below it;
/// stretched, it reaches every edge. A mesh in front hides it.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 64;
const int _height = 48;

const LinearColor _clear = LinearColor(0.0, 1.0, 0.0, 1.0);

Future<Uint8List> _frame(BackdropFit fit, {bool block = false}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final picture = device.createTextureFromPixels(
    width: 4,
    height: 2,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData.sublistView(
      Uint8List.fromList(<int>[
        for (var y = 0; y < 2; y++)
          for (var x = 0; x < 4; x++)
            ...(x < 2 ? <int>[255, 0, 0, 255] : <int>[0, 0, 255, 255]),
      ]),
    ),
  );
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 5.0)
    ..lookAt(Vector3.zero());
  final scene = Scene()..add(camera);
  if (block) {
    scene.add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: const LinearColor(1.0, 1.0, 1.0, 1.0),
        ),
      ),
    );
  }
  final frame = Renderer.create(device: device).render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera, clearColor: _clear)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      look: const LookSettings(dither: 0.0),
      sky: SkySettings(enabled: true, backdrop: picture, backdropFit: fit),
    ),
  );
  return (await device.readback(frame.frame)).buffer.asUint8List();
}

/// Red, green, blue of the pixel at ([x], [y]).
List<int> _at(Uint8List frame, int x, int y) {
  final at = (y * _width + x) * 4;
  return <int>[frame[at], frame[at + 1], frame[at + 2]];
}

void main() {
  test(
    'covering, it reaches every edge, red on the left, blue on the right',
    () async {
      // Mutation: draw the cube sky's ray in `_encodeBackdrop` instead of the
      // picture's coordinates. The picture is then read off the edge.
      final frame = await _frame(BackdropFit.cover);
      for (final y in <int>[0, _height ~/ 2, _height - 1]) {
        expect(_at(frame, 2, y), <int>[255, 0, 0], reason: 'left, row $y');
        expect(_at(frame, _width - 3, y), <int>[
          0,
          0,
          255,
        ], reason: 'right, row $y');
      }
    },
  );

  test('contained, the clear colour stands above and below it', () async {
    final frame = await _frame(BackdropFit.contain);
    // The picture is 64 by 32 in a 64 by 48 view: eight rows of bars.
    expect(_at(frame, _width ~/ 4, 1), <int>[0, 255, 0]);
    expect(_at(frame, _width ~/ 4, _height - 2), <int>[0, 255, 0]);
    expect(_at(frame, _width ~/ 4, _height ~/ 2), <int>[255, 0, 0]);
    expect(_at(frame, _width * 3 ~/ 4, _height ~/ 2), <int>[0, 0, 255]);
  });

  test('stretched, it reaches every edge too', () async {
    final frame = await _frame(BackdropFit.stretch);
    expect(_at(frame, 1, 1), <int>[255, 0, 0]);
    expect(_at(frame, _width - 2, _height - 2), <int>[0, 0, 255]);
  });

  test('the scene stands in front of it', () async {
    final frame = await _frame(BackdropFit.cover, block: true);
    expect(_at(frame, _width ~/ 2, _height ~/ 2), <int>[255, 255, 255]);
    expect(_at(frame, 2, _height ~/ 2), <int>[255, 0, 0]);
  });
}
