/// A material of the language's version 5 drawn on the software backend:
/// it calls `atan2`, moves with `time` and counts rows by `fragCoord`, and a
/// frame drawn at the same `MaterialTime` is the same frame.
///
///     flutter test test/material_language_5_frame_test.dart
///
/// **The renderer, the binding and the evaluator together.** The language's
/// own tests hold what each half does; here the time goes in through the
/// frame's settings and comes out as pixels, so a replay that hands the same
/// time draws the same picture, and a later time a different one.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/software.dart' show MaterialProgramStage;
import 'package:flutter3d_core/flutter3d_core.dart'
    show
        MaterialTime,
        MaterialVariant,
        describeMaterial,
        parseMaterial,
        specializeMaterial;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 32;
const int _height = 16;

/// A wall that pulses round its normal with `time`, in bands two rows high
/// counted from the top of the target.
const String _source = '''
f3dmat 5
material LangClock {
  fragment {
    let turn = atan2(normal.z, normal.x);
    let pulse = 0.5 + 0.5 * sin(turn + time * 2.0);
    let band = step(0.5, fract(fragCoord.y * 0.25));
    return vec4(albedo * pulse * (0.5 + 0.5 * band), alpha);
  }
}
''';

/// A wall filling the view, drawn at [seconds] of the frame's time.
Future<Uint8List> _render(double seconds) async {
  final kit = cpuTestDevice(width: _width, height: _height);
  final device = kit.device;
  final program = specializeMaterial(
    parseMaterial(_source),
    const MaterialVariant('LangClock'),
  );
  final model = describeMaterial(
    program,
  ).lightingModel(label: 'Clock', shaderName: 'LangClock');
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(20.0, 20.0, 0.1)).build(),
        ),
        RenderMaterial(
          baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
          lighting: model,
          parameters: MaterialParameters(schema: program.schema),
        ),
      ),
    );
  final renderer = Renderer.create(
    device: device,
    fallbackAlbedo: kit.albedo,
    fallbackNormal: kit.normal,
    materials: CpuShaderLibrary(<String, CpuStage>{
      model.shaderName: CpuStage.fragment(MaterialProgramStage(program)),
    }),
  );
  final result = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: CameraNode(
          projection: const PerspectiveProjection(fieldOfView: 0.9),
        )..setPosition(0.0, 0.0, 3.0),
        clearColor: LinearColor.fromSrgb(0, 0, 0, 1),
      ),
    ],
    settings: const RenderSettings().withExtension(
      MaterialTime.slot,
      MaterialTime(seconds: seconds),
    ),
  );
  final pixels = await device.readback(result.frame);
  return pixels.buffer.asUint8List();
}

int _differing(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) {
      count++;
    }
  }
  return count;
}

void main() {
  test('the same time draws the same frame, a later one another', () async {
    final first = await _render(1.0);
    final replayed = await _render(1.0);
    final later = await _render(1.4);
    // Mutation: draw `time` from the renderer's clock whatever the settings
    // hand it, and the replay is a frame of its own.
    expect(_differing(first, replayed), 0);
    expect(_differing(first, later), greaterThan(_width * _height ~/ 2));
  });

  test('fragCoord counts rows from the top, at the pixel centres', () async {
    final frame = await _render(1.0);
    int red(int x, int y) => frame[(y * _width + x) * 4];
    const x = _width ~/ 2;
    // Rows 0 and 1 fall in the dim half of a band of four, rows 2 and 3 in
    // the bright one. Mutation: count from the bottom, and a height that is
    // not a multiple of four turns the bands over.
    // Within the output's dither of a step either way.
    expect(red(x, 1), closeTo(red(x, 0), 2));
    expect(red(x, 3), closeTo(red(x, 2), 2));
    expect(red(x, 2), greaterThan(red(x, 0) + 20));
    expect(red(x, 4), closeTo(red(x, 0), 2));
    expect(red(x, 6), closeTo(red(x, 2), 2));
  });
}
