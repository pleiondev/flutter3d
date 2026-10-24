/// An error scope catches a validation error the browser reports late, whether
/// the call was one this device guards or not, and the error does not also
/// reach `errors` — since 1.0.0-rc.3.
///
///     flutter test --platform chrome test/error_scope_test.dart
///
/// The deliberate mistake is a buffer usage WebGPU forbids, `MAP_READ` with
/// `MAP_WRITE`, made on the browser's device itself: every call the HAL
/// takes is checked in Dart before it reaches the browser, so nothing a
/// caller of the HAL can write gets this far.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/src/webgpu_device.dart';
import 'package:flutter3d_webgpu/src/webgpu_interop.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quad_stages.dart';

Future<WebGpuDevice?> _open() async {
  try {
    return await WebGpuDevice.open(width: 8, height: 8, stages: quadStages);
  } on DeviceUnavailableException {
    return null;
  }
}

GPUBufferDescriptor get _forbidden => GPUBufferDescriptor(
  size: 16,
  usage: GpuBufferUsage.mapRead | GpuBufferUsage.mapWrite,
);

void main() {
  test('a scope catches an unguarded call\'s validation error', () async {
    final device = await _open();
    if (device == null) {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    final heard = <DeviceError>[];
    final listening = device.errors.listen(heard.add);
    device
      ..pushErrorScope(DeviceErrorFilter.validation)
      ..gpuDevice.createBuffer(_forbidden);
    final caught = await device.popErrorScope();
    expect(caught.single.kind, DeviceErrorKind.validation);
    device
      ..endFrame()
      ..beginFrame();
    await pumpEventQueue();
    expect(heard, isEmpty, reason: 'a caught error is not uncaptured');
    await listening.cancel();
    device.dispose();
  });

  test('a scope catches a guarded call\'s error, not the ledger', () async {
    // Mutation: file every guarded verdict in the ledger, and the scope
    // answers nothing while `errors` reports the refusal a frame later.
    final device = await _open();
    if (device == null) {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    final heard = <DeviceError>[];
    final listening = device.errors.listen(heard.add);
    device.pushErrorScope(DeviceErrorFilter.validation);
    device.guard('a forbidden buffer', () {
      device.gpuDevice.createBuffer(_forbidden);
    });
    final caught = await device.popErrorScope();
    expect(caught.single.operation, 'a forbidden buffer');
    device
      ..endFrame()
      ..beginFrame();
    await pumpEventQueue();
    expect(heard, isEmpty);
    await listening.cancel();
    device.dispose();
  });

  test('an out-of-memory scope lets a validation error through', () async {
    final device = await _open();
    if (device == null) {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    final heard = <DeviceError>[];
    final listening = device.errors.listen(heard.add);
    device
      ..pushErrorScope(DeviceErrorFilter.outOfMemory)
      ..gpuDevice.createBuffer(_forbidden);
    expect(await device.popErrorScope(), isEmpty);
    await device.debugDrainErrors();
    await listening.cancel();
    device.dispose();
  });
}
