/// A registry knows a backend by its `BackendId` alone, and opens by id only
/// a device that answers that id.
///
///     dart test test/device_registry_by_id_test.dart
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Issue, Severity;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// The id a [FakeBackend] answers: its runtime type in lower case.
const BackendId _fake = BackendId('fakebackend');

void main() {
  test('a backend is listed and opened by its id', () async {
    // Mutation: key backends by display name again, deriving the id from
    // it, and the software rasteriser, added as `the software rasteriser`,
    // is not found as `cpu`.
    final preferred = FakeBackend();
    final registry = DeviceRegistry()
      ..addBackend(_fake, (_) async => FakeBackend(), asFallback: true)
      ..addBackend(_fake, (_) async => preferred)
      ..addBackend(const BackendId('somebody'), (_) async => FakeBackend());

    expect(registry.backendIds, <BackendId>[
      const BackendId('somebody'),
      _fake,
      _fake,
    ]);
    const request = DeviceRequest(width: 4, height: 4);
    expect(await registry.openById(_fake, request), same(preferred));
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

  test('a device that answers another id is refused by openById', () async {
    // Mutation: drop the id check in `_openHeld`, and a tool that asked for
    // `webgl` is handed a device of another backend added under the wrong
    // id.
    final impostor = FakeBackend();
    final told = <Issue>[];
    final registry = DeviceRegistry()
      ..addBackend(BackendId.webgl, (_) async => impostor);
    await expectLater(
      registry.openById(
        BackendId.webgl,
        const DeviceRequest(width: 4, height: 4),
        onIssue: told.add,
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (DeviceUnavailableException e) => e.refusals.single,
          'refusal',
          allOf(contains('added as webgl'), contains('fakebackend')),
        ),
      ),
    );
    expect(impostor.isDisposed, isTrue);
    expect(told.single.severity, Severity.warning);
    expect(told.single.message, contains('webgl would not start'));
  });

  test('a backend that will not start is not replaced by another id', () async {
    final registry = DeviceRegistry()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend(), asFallback: true)
      ..addBackend(
        BackendId.webgl,
        (_) async => throw StateError('no context'),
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
