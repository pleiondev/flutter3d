/// The frame the game hands `ext.flutter3d.render.parity`, and the
/// software reference taking it.
///
///     flutter test test/parity_frame_test.dart
library;

import 'dart:ui' show Size;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show renderParity;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_platformer/src/parity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nothing to compare before the view opens', () {
    expect(
      parityFrameOf(
        scene: null,
        view: null,
        pixels: const Size(64, 48),
        settings: const RenderSettings(),
      ),
      isNull,
    );
  });

  test('the scene through the view at the window size is compared', () async {
    final scene = Scene();
    final camera = CameraNode()..setPosition(0.0, 1.0, 4.0);
    scene.add(camera);
    final frame = parityFrameOf(
      scene: scene,
      view: CameraView(camera: camera),
      pixels: const Size(31.6, 0.2),
      settings: const RenderSettings(),
    )!;
    expect((frame.width, frame.height), (32, 1));
    expect(frame.views.single.camera, same(camera));

    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    addTearDown(renderer.dispose);
    final answer = await renderParity(
      renderer,
      parityFrameOf(
        scene: scene,
        view: CameraView(camera: camera),
        pixels: const Size(32, 24),
        settings: const RenderSettings(),
      ),
      const <String, String>{},
    );
    expect(answer['refused'], isNull);
    expect(answer['bundle'], isNotNull);
  });
}
