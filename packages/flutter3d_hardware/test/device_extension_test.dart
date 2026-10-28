import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_hardware/trace.dart';
import 'package:test/test.dart';

final class _Adapter extends DeviceExtension {
  const _Adapter(this.adapter);
  final String adapter;

  @override
  String get name => 'fake.adapter';
}

final class _Handles extends DeviceExtension {
  const _Handles();

  @override
  String get name => 'fake.handles';
}

final class _Missing extends DeviceExtension {
  const _Missing();

  @override
  String get name => 'fake.missing';
}

void main() {
  test('a device offers nothing beyond the HAL by default', () {
    // Mutation: give `extensions` a non-empty default, and every backend
    // claims a facility it never wrote.
    final device = FakeBackend();
    expect(device.extensions, isEmpty);
    expect(device.extension<_Adapter>(), isNull);
  });

  test('extension<T> answers the first extension of that type', () {
    // Mutation: answer the first extension whatever its type, and a caller
    // asking for the handles gets the adapter.
    final device = FakeBackend(
      extensions: const <DeviceExtension>[_Adapter('gpu 0'), _Handles()],
    );
    expect(device.extension<_Adapter>()?.adapter, 'gpu 0');
    expect(device.extension<_Handles>(), isA<_Handles>());
    expect(device.extension<_Missing>(), isNull);
  });

  test('the mask and the recorder hand the inner device\'s on', () {
    // Mutation: drop either forward, and wrapping a device for a test or a
    // trace hides what the backend offers — the cast this replaces failed
    // the same way.
    final device = FakeBackend(
      extensions: const <DeviceExtension>[_Adapter('gpu 1')],
    );
    final masked = MaskedDevice(
      device,
      disabledFeatures: const <DeviceFeature>[DeviceFeature.wireframe],
    );
    final recorded = RecordingDevice(masked);
    expect(masked.extension<_Adapter>()?.adapter, 'gpu 1');
    expect(recorded.extension<_Adapter>()?.adapter, 'gpu 1');
    expect(recorded.extensions.map((e) => e.name), <String>['fake.adapter']);
  });

  test('the HAL\'s own extensions are named under `hardware.`, and a '
      'validator adds its checks ahead of what it hands on', () {
    final validated = ValidatingDevice(
      FakeBackend(extensions: const <DeviceExtension>[_Adapter('gpu 1')]),
    );
    expect(validated.extensions.map((e) => e.name), <String>[
      'hardware.declaredUse',
      'fake.adapter',
    ]);
    expect(
      const AdaptersPassedOver(<BackendPassedOver>[]).name,
      startsWith('hardware.'),
    );
    expect(
      RecordingDevice(validated).extension<DeclaredUseChecks>(),
      same(validated.extension<DeclaredUseChecks>()),
    );
  });
}
