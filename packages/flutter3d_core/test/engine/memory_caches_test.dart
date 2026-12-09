/// The caches as a category of the memory report of their own — rc.4.
///
///     dart test test/engine/memory_caches_test.dart
///
/// **A cache is not a shader.** The pipelines a renderer linked sat on the
/// `shaders` line as a count, the sampler variants among the counters, and
/// what a backend kept for itself (its samplers, bind groups, staging
/// buffers) nowhere. Each test reads the answer from the report, as a tool
/// would.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// The lines [report] holds under [MemoryCategory.caches], by label.
Map<String, MemoryEntry> _caches(MemoryReport report) => <String, MemoryEntry>{
  for (final entry in report.entries)
    if (entry.category == MemoryCategory.caches) entry.label: entry,
};

void main() {
  test('caches is a category, last in the list, named in the JSON', () {
    // Mutation: leave `caches` out of `values`, and the JSON a tool reads
    // has no total for it and `byName` does not know the word.
    expect(MemoryCategory.values.last, MemoryCategory.caches);
    expect(MemoryCategory.byName('caches'), MemoryCategory.caches);
    final json = MemoryReport(const <MemoryEntry>[]).toJson();
    expect(json['categories'], containsPair('caches', isA<Map>()));
  });

  test('the renderer\'s pipelines are caches, not shaders', () {
    // Mutation: leave the pipelines line under `shaders`, and the shaders
    // count holds every pipeline the renderer linked.
    final report = Renderer.create(device: FakeBackend()).memoryReport();
    final caches = _caches(report);
    expect(caches.keys, containsAll(<String>[
      'pipelines',
      'anisotropic sampler variants',
    ]));
    expect(
      report.entries.where(
        (MemoryEntry e) =>
            e.category == MemoryCategory.shaders && e.label == 'pipelines',
      ),
      isEmpty,
    );
    // The variants are a line now; the counters keep what was let go.
    expect(report.counters.keys, isNot(contains('anisotropicSamplers')));
    expect(report.counters, containsPair('anisotropicSamplersReleased', 0));
  });

  test('what a device publishes as DeviceCaches is a line each, weighed', () {
    // Mutation: skip the device's extension, and a backend's samplers and
    // staging buffers are in no report at all.
    var staged = 2;
    final device = FakeBackend(
      extensions: <DeviceExtension>[
        DeviceCaches(
          () => <DeviceCacheLine>[
            const DeviceCacheLine(label: 'samplers', count: 3),
            DeviceCacheLine(
              label: 'staging buffers, free',
              count: staged,
              bytes: staged * 4096,
            ),
          ],
        ),
      ],
    );
    final renderer = Renderer.create(device: device);
    final name = device.backendName;

    final first = _caches(renderer.memoryReport());
    expect(first['$name samplers']?.count, 3);
    expect(first['$name samplers']?.bytes, isNull);
    expect(first['$name staging buffers, free']?.bytes, 8192);

    // Asked, not remembered: the next report reads the caches again.
    // Mutation: read the lines once at create, and this stays at two.
    staged = 5;
    final second = renderer.memoryReport();
    expect(_caches(second)['$name staging buffers, free']?.count, 5);
    expect(second.bytesOf(MemoryCategory.caches), 5 * 4096);
    expect(
      (second.toJson()['categories']! as Map<String, Object?>)['caches'],
      <String, Object?>{
        'bytes': 5 * 4096,
        'count': second.countOf(MemoryCategory.caches),
      },
    );
  });

  test('the caches answer through a wrapper', () {
    // Mutation: drop the forward in `ValidatingDevice.extensions`, and a
    // validated device reports none of its backend's caches.
    final inner = FakeBackend(
      extensions: <DeviceExtension>[
        DeviceCaches(
          () => const <DeviceCacheLine>[
            DeviceCacheLine(label: 'bind groups', count: 7),
          ],
        ),
      ],
    );
    final device = ValidatingDevice(inner);
    final report = Renderer.create(device: device).memoryReport();
    expect(_caches(report)['${device.backendName} bind groups']?.count, 7);
    expect(const DeviceCaches(_none).name, 'hardware.caches');
  });

  test('a device with no caches of its own adds no line', () {
    final report = Renderer.create(device: FakeBackend()).memoryReport();
    final name = FakeBackend().backendName;
    expect(
      _caches(report).keys.where((String label) => label.startsWith(name)),
      isEmpty,
    );
  });
}

List<DeviceCacheLine> _none() => const <DeviceCacheLine>[];
