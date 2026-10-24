/// The device is told where each frame starts and ends: `beginFrameWith`
/// with the frame's number before anything is encoded, `endFrame` after the
/// last pass, and after a frame that threw.
///
///     dart test test/engine/device_frame_ends_test.dart
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  ({FakeBackend device, Renderer renderer, Scene scene, CameraNode camera})
  stage() {
    final device = FakeBackend();
    final camera = CameraNode();
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(),
        )..setPosition(0.0, 0.0, -5.0),
      )
      ..add(camera);
    return (
      device: device,
      renderer: Renderer.create(device: device),
      scene: scene,
      camera: camera,
    );
  }

  test('each frame begins with its number and ends after its passes', () {
    // Mutation: call `beginFrame` as before, and `frameInfos` stays empty;
    // drop the `endFrame` call, and `endedFrames` stays at zero.
    final it = stage();
    final endedWhenPassOpened = <int>[];
    it.device.onBeginRenderPass = (RenderPassDescriptor _) =>
        endedWhenPassOpened.add(it.device.endedFrames);
    for (var i = 0; i < 3; i++) {
      it.renderer.render(
        width: 32,
        height: 24,
        scene: it.scene,
        views: <CameraView>[CameraView(camera: it.camera)],
      );
      expect(it.device.endedFrames, i + 1);
    }
    expect(it.device.frames, 3);
    // No pass of the first frame opened after its end.
    expect(endedWhenPassOpened.first, 0);
    final ids = it.device.frameInfos.map((DeviceFrameInfo f) => f.frameId);
    expect(ids, hasLength(3));
    expect(ids.toList(), orderedEquals(<int>[...ids]..sort()));
    expect(ids.toSet(), hasLength(3));
  });

  test('a frame that throws still ends', () {
    // Mutation: call `endFrame` only on the frame that returns, and a
    // backend that flushes there never hears the end of a failed frame.
    final it = stage();
    it.device.onBeginRenderPass = (RenderPassDescriptor _) =>
        throw StateError('the device went away');
    expect(
      () => it.renderer.render(
        width: 32,
        height: 24,
        scene: it.scene,
        views: <CameraView>[CameraView(camera: it.camera)],
      ),
      throwsStateError,
    );
    expect(it.device.frames, 1);
    expect(it.device.endedFrames, 1);
  });
}
