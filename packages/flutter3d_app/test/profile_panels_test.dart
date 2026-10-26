/// The inspector's GPU, memory and network panels, asked of frames and
/// samples recorded here: what each answers over the frames kept, and that
/// the oldest go once the ring is full.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:convert';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter_test/flutter_test.dart';

FramePass _pass(String name, int micros, {int? gpu, int draws = 1}) =>
    FramePass(
      name: name,
      active: true,
      micros: micros,
      gpuMicros: gpu,
      drawCalls: draws,
      triangles: draws * 12,
      pipelineSwitches: 0,
    );

MemoryReport _memory(int textures, int targets) => MemoryReport(<MemoryEntry>[
  MemoryEntry(
    category: MemoryCategory.textures,
    label: 'albedo',
    count: 1,
    bytes: textures,
  ),
  MemoryEntry(
    category: MemoryCategory.renderTargets,
    label: 'scene',
    count: 1,
    bytes: targets,
  ),
]);

Map<String, Object?> _of(Object? value) => value! as Map<String, Object?>;

void main() {
  test('gpu summarises each pass over the frames kept, costliest first', () {
    final panels = ProfilePanels(frames: 20);
    for (var i = 0; i < 20; i++) {
      panels.record(
        ProfileFrame(
          seconds: 1 / 60,
          passes: <FramePass>[
            _pass('shadows', 100, gpu: 300),
            // One frame in twenty the scene pass spikes.
            _pass('scene', 200, gpu: i == 7 ? 4000 : 1000, draws: 40),
          ],
        ),
      );
    }
    final gpu = panels.gpu();
    expect(gpu['frames'], 20);
    expect(gpu['measured'], isTrue);
    final passes = gpu['passes']! as List<Object?>;
    // Mutation: order by name, or by CPU time where GPU time is measured.
    expect(_of(passes.first)['name'], 'scene');
    final scene = _of(_of(passes.first)['gpuMicros']);
    expect(scene['mean'], closeTo((19 * 1000 + 4000) / 20, 1e-9));
    expect(scene['max'], 4000);
    // Mutation: a percentile that is the worst, which hides how rare the
    // spike is.
    expect(scene['p95'], 1000);
    expect(_of(passes.first)['drawCalls'], 40.0);
    expect(_of(gpu['gpuMicros'])['max'], 4300);
    expect(_of(gpu['frameMicros'])['mean'], closeTo(1e6 / 60, 1));
    expect(() => jsonEncode(gpu), returnsNormally);
  });

  test('a device that measures no GPU time says so, and passes go by CPU', () {
    final panels = ProfilePanels()
      ..record(
        ProfileFrame(
          seconds: 0.02,
          passes: <FramePass>[_pass('a', 50), _pass('b', 70)],
        ),
      );
    final gpu = panels.gpu();
    expect(gpu['measured'], isFalse);
    expect(gpu['gpuMicros'], isNull);
    final passes = gpu['passes']! as List<Object?>;
    expect(_of(passes.first)['name'], 'b');
    expect(_of(passes.first)['gpuMicros'], isNull);
  });

  test('the ring keeps the last frames and memory samples only', () {
    final panels = ProfilePanels(frames: 3);
    for (var i = 0; i < 5; i++) {
      panels.record(
        ProfileFrame(
          seconds: 0.01,
          passes: <FramePass>[_pass('scene', i)],
          memory: _memory(1000 * (i + 1), 500),
        ),
      );
    }
    // Mutation: keep everything.
    expect(panels.gpu()['frames'], 3);
    final memory = panels.memory();
    final samples = memory['samples']! as List<Object?>;
    expect(samples, hasLength(3));
    expect(_of(samples.first)['frame'], 2);
    expect(_of(samples.last)['totalBytes'], 5500);
    expect(_of(_of(samples.last)['categories'])['textures'], 5000);
    expect(memory['peakBytes'], 5500);
    expect(_of(memory['latest'])['totalBytes'], 5500);
    panels.clear();
    expect(panels.gpu()['frames'], 0);
    expect(panels.memory()['latest'], isNull);
  });

  test('network adds up both ways, by the second, with the round trip and '
      'the last counters', () {
    final panels = ProfilePanels();
    for (var i = 0; i < 4; i++) {
      panels.recordNetwork(
        NetworkSample(
          seconds: 0.5,
          bytesSent: 1000,
          bytesReceived: 3000,
          messagesSent: 10,
          messagesReceived: 30,
          roundTrip: i == 3 ? null : Duration(milliseconds: 40 + i * 10),
          counters: <String, Object?>{'rollbacks': i},
        ),
      );
    }
    final network = panels.network();
    expect(network['samples'], 4);
    expect(network['seconds'], 2.0);
    final sent = _of(network['sent']);
    expect(sent['bytes'], 4000);
    // Mutation: divide by the samples rather than the seconds they cover.
    expect(sent['bytesPerSecond'], 2000.0);
    expect(_of(network['received'])['messagesPerSecond'], 60.0);
    final trip = _of(network['roundTripMicros']);
    expect(trip['max'], 60000);
    expect(trip['mean'], 50000.0);
    expect(network['counters'], <String, Object?>{'rollbacks': 3});
    expect(() => jsonEncode(network), returnsNormally);
  });

  test('with nothing recorded every panel answers, empty', () {
    final panels = ProfilePanels();
    expect(panels.gpu()['passes'], isEmpty);
    expect(panels.memory()['samples'], isEmpty);
    expect(panels.network()['roundTripMicros'], isNull);
    expect(() => registerProfileExtensions(panels), returnsNormally);
    // Again, for panels made later: replaced, not registered twice.
    expect(() => registerProfileExtensions(ProfilePanels()), returnsNormally);
  });
}
