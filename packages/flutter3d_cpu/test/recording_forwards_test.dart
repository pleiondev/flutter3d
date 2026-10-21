/// A recorder over the software rasteriser answers for the software
/// rasteriser, not for `GraphicsDevice`'s defaults.
library;

import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/trace.dart';
import 'package:test/test.dart';

CpuDevice _cpu() => CpuDevice(
  width: 1,
  height: 1,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  test('a recorder says the device it wraps is software', () {
    // Mutation: drop RecordingDevice's isSoftware, and the recorder answers
    // the default false, so a workload with host code is placed as if a GPU
    // were underneath.
    final cpu = _cpu();
    final recorder = RecordingDevice(cpu);
    expect(cpu.isSoftware, isTrue);
    expect(recorder.isSoftware, isTrue);
    expect(recorder.shareableKinds, cpu.shareableKinds);
  });

  test('a fence call reaches the device and is named as unrecorded', () {
    // Mutation: let createFence fall to the default, and the recorder
    // refuses in its own name whatever the device below can do.
    final recorder = RecordingDevice(_cpu());
    expect(
      recorder.createFence,
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    expect(recorder.unrecorded, contains('createFence'));
  });
}
