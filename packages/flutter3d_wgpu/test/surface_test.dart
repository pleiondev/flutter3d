/// A window's surface, refused where there is none to make: a null handle,
/// the sidecar, a device that is not wgpu's.
///
/// A window that is really there is shown in by `flutter3d_window`, whose
/// tests open one.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_shaders/translate.dart' show WebGpuSectionStages;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:test/test.dart';

void main() {
  test('a null window is refused, saying why', () async {
    // Mutation: hand wgpu the null handle, and wgpu-native ends the process
    // rather than the call answering.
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
    expect(
      () => WgpuDrawing.createSurface(
        device,
        const WgpuWindowHandle.metalLayer(0),
        width: 4,
        height: 4,
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('cannot show frames in this window'),
            isNot(endsWith(': ')),
          ),
        ),
      ),
    );
  });

  test('only the drawing device makes a surface', () async {
    // Mutation: let the extension answer for the sidecar, and a compute
    // device is asked to present a frame it has no way to draw.
    final GraphicsDevice sidecar;
    try {
      sidecar = await WgpuSidecar.open();
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    addTearDown(sidecar.dispose);
    expect(
      () => WgpuDrawing.createSurface(
        sidecar,
        const WgpuWindowHandle.metalLayer(1),
        width: 4,
        height: 4,
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('draws nothing'),
        ),
      ),
    );
    final fake = FakeBackend();
    expect(
      () => WgpuDrawing.createSurface(
        fake,
        const WgpuWindowHandle.metalLayer(1),
        width: 4,
        height: 4,
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('not the wgpu drawing device'),
        ),
      ),
    );
  });
}
