/// `FieldPass` links a pipeline per kernel, and keeps no more than its
/// ceiling of them — rc.4.
///
///     dart test test/engine/field_pass_pipelines_test.dart
///
/// A tool that recompiles its kernel on every edit hands the field a new stage
/// each time; the map behind `step` would otherwise keep a pipeline for every
/// one of them. The fake device lists every handle nobody has given back,
/// which is what a leak looks like where there is no memory to watch.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show PipelineHandle, RenderTargetDescriptor, TextureFormat;
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

const RenderTargetDescriptor _spec = RenderTargetDescriptor(
  width: 4,
  height: 4,
  format: TextureFormat.r32g32b32a32Float,
);

int _livePipelines(FakeBackend device) =>
    device.liveHandles.whereType<PipelineHandle>().length;

void main() {
  test('forty kernels through a ceiling of four keep four pipelines', () {
    // Mutation: drop the eviction, and forty pipelines stay live.
    final device = FakeBackend();
    final field = FieldPass(device, _spec, maxPipelines: 4);
    for (var i = 0; i < 40; i++) {
      field.step(device.shaders['kernel $i']!);
      expect(field.pipelineCount, lessThanOrEqualTo(4));
    }
    expect(field.evictedPipelines, 36);
    expect(_livePipelines(device), 4);

    // Mutation: dispose without the pipelines, and four are left behind.
    field.dispose();
    expect(_livePipelines(device), 0);
  });

  test('the kernel stepped least recently is the one that goes', () {
    // Mutation: evict in the order the kernels were first linked, and the
    // kernel stepped again just now is relinked on its next step.
    final device = FakeBackend();
    final field = FieldPass(device, _spec, maxPipelines: 2);
    final a = device.shaders['a']!;
    final b = device.shaders['b']!;
    final c = device.shaders['c']!;
    field
      ..step(a)
      ..step(b)
      ..step(a)
      ..step(c);
    expect(field.evictedPipelines, 1);
    final linked = _livePipelines(device);
    field.step(a);
    expect(field.evictedPipelines, 1, reason: 'a was kept: b went');
    expect(_livePipelines(device), linked);
    field.dispose();
  });

  test('the ordinary field never relinks', () {
    final device = FakeBackend();
    final field = FieldPass(device, _spec);
    final kernel = device.shaders['decay']!;
    for (var i = 0; i < 100; i++) {
      field.step(kernel);
    }
    expect(field.pipelineCount, 1);
    expect(field.evictedPipelines, 0);
    field.dispose();
  });
}
