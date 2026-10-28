/// A wrapped device is shown by its backend's presenter: the registry asks
/// about the device and then about `presented`, the device a wrapper passes
/// its calls to — 1.0.0-rc.3.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_hardware/trace.dart' show RecordingDevice;
import 'package:test/test.dart';

/// An extension a backend lists, to key a presenter on.
final class _Draws extends DeviceExtension {
  const _Draws();

  @override
  String get name => 'test.draws';
}

void main() {
  test('every wrapper answers the device it wraps, through any depth', () {
    final fake = FakeBackend();
    expect(fake.presented, same(fake));
    expect(ValidatingDevice(fake).presented, same(fake));
    expect(
      MaskedDevice(fake, disabledFeatures: const <DeviceFeature>[]).presented,
      same(fake),
    );
    expect(RecordingDevice(ValidatingDevice(fake)).presented, same(fake));
  });

  test('a validator an opener returned is shown as the backend it wraps', () {
    // Mutation: match presenters on the device alone, and a validated
    // device opens and cannot be shown.
    final registry = DeviceRegistry<String>()
      ..addPresenter<FakeBackend>('fake presenter');
    final fake = FakeBackend();
    expect(registry.presenterFor(ValidatingDevice(fake)), 'fake presenter');
    expect(
      registry.presenterFor(RecordingDevice(ValidatingDevice(fake))),
      'fake presenter',
    );
    expect(
      registry.presenterFor(
        MaskedDevice(fake, disabledFeatures: const <DeviceFeature>[]),
      ),
      'fake presenter',
    );
  });

  test('a presenter keyed on an extension finds the device through a '
      'wrapper, and the latest addition still wins', () {
    final registry = DeviceRegistry<String>();
    final keyed = registry.addPresenterWhere(
      (GraphicsDevice d) => d.extension<_Draws>() != null,
      'by extension',
    );
    final drawing = FakeBackend(extensions: const <DeviceExtension>[_Draws()]);
    expect(registry.presenterFor(drawing), 'by extension');
    expect(registry.presenterFor(ValidatingDevice(drawing)), 'by extension');
    expect(registry.presenterFor(FakeBackend()), isNull);
    final typed = registry.addPresenter<FakeBackend>('by type');
    expect(registry.presenterFor(drawing), 'by type');
    typed.cancel();
    expect(registry.presenterFor(drawing), 'by extension');
    keyed.cancel();
    expect(registry.presenterFor(drawing), isNull);
  });
}
