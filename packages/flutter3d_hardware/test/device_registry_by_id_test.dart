/// A registry matches a backend by its `BackendId`, beside the name a person
/// reads.
///
///     dart test test/device_registry_by_id_test.dart
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a backend is listed and opened by its id', () async {
    // Mutation: key backends by display name alone, as before, and an
    // application whose settings say `webgl` has no way to open that one.
    final webgl = FakeBackend();
    final cpu = FakeBackend();
    final registry = DeviceRegistry()
      ..addBackend(
        'the software rasteriser',
        (_) async => cpu,
        asFallback: true,
        id: BackendId.cpu,
      )
      ..addBackend('WebGL2', (_) async => webgl, id: BackendId.webgl)
      ..addBackend('Somebody', (_) async => FakeBackend());

    expect(registry.backendNames, <String>[
      'Somebody',
      'WebGL2',
      'the software rasteriser',
    ]);
    expect(registry.backendIds, <BackendId>[
      const BackendId('somebody'),
      BackendId.webgl,
      BackendId.cpu,
    ]);
    const request = DeviceRequest(width: 4, height: 4);
    expect(
      identical(await registry.openById(BackendId.webgl, request), webgl),
      isTrue,
    );
    expect(
      identical(await registry.openById(BackendId.cpu, request), cpu),
      isTrue,
    );
    await expectLater(
      registry.openById(BackendId.webgpu, request),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (DeviceUnavailableException e) => e.message,
          'message',
          contains('none was added as webgpu'),
        ),
      ),
    );
  });

  test('a backend that will not start is not replaced by another id', () async {
    final registry = DeviceRegistry()
      ..addBackend(
        'the software rasteriser',
        (_) async => FakeBackend(),
        asFallback: true,
        id: BackendId.cpu,
      )
      ..addBackend(
        'WebGL2',
        (_) async => throw StateError('no context'),
        id: BackendId.webgl,
      );
    await expectLater(
      registry.openById(
        BackendId.webgl,
        const DeviceRequest(width: 4, height: 4),
      ),
      throwsA(isA<DeviceUnavailableException>()),
    );
  });
}
