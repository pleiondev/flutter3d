/// A compositor's target, refused where there is none to draw into: the
/// sidecar, a device that is not wgpu's, a build that cannot wrap a Metal
/// texture, arguments that name no texture or no depth range.
///
/// A compositor that is really there is drawn into by
/// `examples/visionos_immersive`, in the Vision Pro simulator.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_shaders/translate.dart' show WebGpuSectionStages;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:test/test.dart';

void main() {
  test('only the drawing device makes a compositor target', () async {
    // Mutation: let the extension answer for the sidecar, and a compute
    // device is asked to draw a frame into a compositor's texture.
    final GraphicsDevice sidecar;
    try {
      sidecar = await WgpuSidecar.open();
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    addTearDown(sidecar.dispose);
    expect(
      () => WgpuDrawing.createCompositorTarget(sidecar),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('draws nothing'),
        ),
      ),
    );
    expect(
      () => WgpuDrawing.createCompositorTarget(FakeBackend()),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('not the wgpu drawing device'),
        ),
      ),
    );
  });

  test('a draw is refused before wgpu sees a texture it cannot take', () async {
    // Mutation: drop the address check, and a null texture reaches wgpu;
    // drop the planes' check, and a depth is written from a range the
    // compositor would read backwards.
    final GraphicsDevice device;
    try {
      device = await WgpuDrawing.open(
        request: const DeviceRequest(width: 4, height: 4),
        stages: const WebGpuSectionStages(),
      );
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    addTearDown(device.dispose);
    final target = WgpuDrawing.createCompositorTarget(device);
    addTearDown(target.dispose);
    final frame = device.createTexture(
      const RenderTargetDescriptor(
        width: 4,
        height: 4,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    addTearDown(() => device.releaseTexture(frame));
    WgpuMetalTexture color(int address) => WgpuMetalTexture(
      address: address,
      format: TextureFormat.b8g8r8a8UNormIntSRGB,
      width: 4,
      height: 4,
    );
    expect(
      () => target.draw(frame, color: color(0)),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('no Metal texture'),
        ),
      ),
    );
    expect(
      () => target.draw(frame, color: color(1), near: 2.0, far: 1.0),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => target.draw(frame, color: color(1), viewDepth: frame),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('none was given'),
        ),
      ),
    );
    // Only the visionOS build of wgpu-native wraps a texture it did not
    // make; this one says so, rather than reading the address.
    expect(
      () => target.draw(frame, color: color(1)),
      throwsA(
        isA<DeviceResourceException>().having(
          (e) => e.toString(),
          'refusal',
          anyOf(contains('cannot wrap'), contains('not on Metal')),
        ),
      ),
    );
    target.dispose();
    expect(() => target.draw(frame, color: color(1)), throwsStateError);
  });
}
