/// What a device inherits for a member it does not override: the refusal
/// names the feature that member is actually gated by.
library;

import 'dart:async';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/trace.dart';
import 'package:test/test.dart';

/// Overrides nothing: every abstract member answers with a `StateError`.
final class _BareDevice extends GraphicsDevice {
  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} has no default body');
}

/// Overrides only [gpuTimings], reporting whatever [timings] is handed.
final class _TimedDevice extends GraphicsDevice {
  final StreamController<GpuFrameTimings> timings =
      StreamController<GpuFrameTimings>.broadcast(sync: true);

  @override
  Stream<GpuFrameTimings> get gpuTimings => timings.stream;

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} has no default body');
}

Matcher _refuses(DeviceFeature feature) => throwsA(
  isA<UnsupportedCapabilityException>().having(
    (UnsupportedCapabilityException e) => e.feature,
    'feature',
    feature,
  ),
);

void main() {
  test('reading a timestamp set is refused as timestamps', () async {
    // Mutation: refuse `occlusionQuery` for every set, as the default did,
    // and a device without timestamps names the wrong feature.
    final device = _BareDevice();
    final timestamps = wrapQuerySet(
      backend: Object(),
      type: QueryType.timestamp,
      count: 2,
    );
    await expectLater(
      device.readQueryResults(timestamps),
      _refuses(DeviceFeature.timestampQuery),
    );
    final occlusion = wrapQuerySet(
      backend: Object(),
      type: QueryType.occlusion,
      count: 2,
    );
    await expectLater(
      device.readQueryResults(occlusion),
      _refuses(DeviceFeature.occlusionQuery),
    );
  });

  test('reading a buffer back is refused as buffers, not compute', () async {
    // Mutation: refuse `compute`, as the default did, and a device with
    // buffers but no compute (WebGL2) is told it lacks compute.
    await expectLater(
      _BareDevice().readBuffer(
        wrapStorageBuffer(backend: Object(), lengthInBytes: 16),
      ),
      _refuses(DeviceFeature.buffers),
    );
  });

  test('GPU timings are a stream: a second listener takes nothing', () async {
    // Mutation: make it a slot again (`onGpuTimings(listener)`), and the
    // profiler set second takes the renderer's timings from it.
    expect(await _BareDevice().gpuTimings.isEmpty, isTrue);
    final inner = _TimedDevice();
    final device = RecordingDevice(inner);
    final renderer = <int>[];
    final profiler = <int>[];
    final first = device.gpuTimings.listen((t) => renderer.add(t.frame));
    final second = device.gpuTimings.listen((t) => profiler.add(t.frame));
    inner.timings.add(const GpuFrameTimings(frame: 3, passes: []));
    await second.cancel();
    inner.timings.add(const GpuFrameTimings(frame: 4, passes: []));
    await first.cancel();
    expect(renderer, <int>[3, 4]);
    expect(profiler, <int>[3]);
  });

  test('a transfer pass is never refused; its copies are', () {
    // Mutation: refuse `bufferCopy` from `beginTransferPass`, as the default
    // did against its own doc, and a device with texture copies alone cannot
    // open the pass its copies go through.
    final transfer = _BareDevice().beginTransferPass();
    final buffer = wrapStorageBuffer(backend: Object(), lengthInBytes: 16);
    expect(
      () => transfer.copyBufferToBuffer(buffer, 0, buffer, 0, 4),
      _refuses(DeviceFeature.bufferCopy),
    );
    transfer.submit();
  });
}
