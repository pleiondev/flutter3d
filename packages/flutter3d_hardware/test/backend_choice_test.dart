/// A device says why it is the one it is: the backends a registry passed
/// over before it, the compute devices that would not start beside it, and
/// the adapters its own backend skipped.
///
///     dart test test/backend_choice_test.dart
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  test('the backends passed over are kept on the device, with why', () async {
    // Mutation: stop recording in `_openFirst`, and a report says "drew in
    // software" with nothing about the GPU backend that refused.
    final registry = DeviceRegistry()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend(), asFallback: true)
      ..addBackend(
        BackendId.impeller,
        (_) async => throw const DeviceUnavailableException('no Metal device'),
      );
    final device = await registry.open(width: 4, height: 4);
    final choice = BackendChoice.of(device)!;
    expect(choice.device, same(device));
    expect(choice.passedOver.single.id, BackendId.impeller);
    expect(choice.passedOver.single.reason, contains('no Metal device'));
    expect(choice.isFallback, isTrue);
    expect(choice.describe(), contains('impeller'));
    expect(choice.describe(), contains('no Metal device'));
  });

  test('a first backend that starts passes nothing over', () async {
    // Mutation: record a refusal for the backend that started, and every
    // report reads as a fallback.
    final registry = DeviceRegistry()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend());
    final device = await registry.open(width: 4, height: 4);
    expect(BackendChoice.of(device)!.passedOver, isEmpty);
    expect(BackendChoice.of(device)!.isFallback, isFalse);
    expect(BackendChoice.of(FakeBackend()), isNull);
  });

  test('a compute device that would not start is added when asked', () async {
    // Mutation: drop the compute record, and "compute ran on the CPU" has
    // no reason beside it.
    final registry = DeviceRegistry()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend())
      ..addComputeDevice(
        ComputePlacement.sidecar,
        'the wgpu sidecar',
        (_) async => throw const DeviceUnavailableException('no adapter'),
      );
    final device = await registry.open(width: 4, height: 4);
    await registry.computeExecutors(device);
    final compute = BackendChoice.of(device)!.computePassedOver.single;
    expect(compute.name, 'the wgpu sidecar');
    expect(compute.placement, ComputePlacement.sidecar);
    expect(compute.reason, contains('no adapter'));
  });

  test('where the frames compute is kept too, in placement order', () async {
    // Mutation: drop `recordComputeExecutors` from `computeExecutors`, and a
    // report says what drew but never where the compute went.
    final cpu = FakeBackend(compute: true);
    final registry = DeviceRegistry()
      ..addBackend(BackendId.webgl, (_) async => FakeBackend())
      ..addComputeDevice(
        ComputePlacement.sidecar,
        'the wgpu sidecar',
        (_) async => throw const DeviceUnavailableException('no adapter'),
      )
      ..addComputeDevice(ComputePlacement.cpu, 'the CPU', (_) async => cpu);
    final device = await registry.open(width: 4, height: 4);
    final choice = BackendChoice.of(device)!;
    expect(choice.computeExecutors, isEmpty);
    await registry.computeExecutors(device);
    expect(choice.computeExecutors, <ComputeExecutor>[
      ComputeExecutor(ComputePlacement.cpu, cpu),
    ]);
    expect(choice.describe(), contains('computes on cpu (${cpu.backendName})'));
    expect(choice.describe(), contains('the wgpu sidecar'));
  });

  test('the adapters a backend skipped come from its extension', () async {
    // Mutation: read the adapters from anywhere but the device's own
    // extension, and a wrapped device loses them.
    const skipped = AdaptersPassedOver(<BackendPassedOver>[
      BackendPassedOver('dx12', 'no adapter'),
    ]);
    final registry = DeviceRegistry()
      ..addBackend(
        BackendId.wgpu,
        (_) async => FakeBackend(extensions: const <DeviceExtension>[skipped]),
      );
    final device = await registry.open(width: 4, height: 4);
    final choice = BackendChoice.of(device)!;
    expect(choice.adaptersPassedOver.single.name, 'dx12');
    expect(choice.isFallback, isTrue);
    expect(choice.describe(), contains('adapters passed over: dx12'));
  });
}
