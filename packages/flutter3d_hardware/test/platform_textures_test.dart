/// `PlatformTextures` as a backend inherits it: the kinds it takes, the
/// question for one image, and the copy's options as a value — 1.0.0-rc.3.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// Mixes the capability in and overrides nothing, as a backend written
/// against 1.0.0-rc.2 does.
final class _Old extends GraphicsDevice with PlatformTextures<String> {
  @override
  String get backendName => 'old';

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} has no default body');
}

void main() {
  test('a backend that overrides nothing takes what its type takes and '
      'refuses the copy in the HAL\'s words', () {
    final device = _Old();
    expect(device.platformImageKinds, isEmpty);
    expect(device.takesPlatformImage('anything'), isTrue);
    final target =
        FakeBackend(extraFeatures: <DeviceFeature>[DeviceFeature.textureWrites])
            .createTexture(
              const TextureDescriptor(
                width: 2,
                height: 2,
                format: TextureFormat.r8g8b8a8UNormInt,
              ),
            );
    expect(
      () => device.overwriteFromPlatformImage(
        target,
        'video',
        copy: const PlatformImageCopy(x: 1),
      ),
      throwsA(isA<DeviceResourceException>()),
    );
  });

  test('a kind is its name, and the engine\'s kinds are listed', () {
    expect(
      PlatformImageKind.byName('HTMLVideoElement'),
      same(PlatformImageKind.htmlVideoElement),
    );
    expect(PlatformImageKind.byName('ImageBitmap'), isNull);
    // An outside backend's kind of the same name is the same kind.
    expect(
      // Not const: a kind an outside backend builds at run time.
      PlatformImageKind(<String>['HTMLVideo', 'Element'].join()),
      PlatformImageKind.htmlVideoElement,
    );
    expect(
      PlatformImageKind.values,
      contains(PlatformImageKind.htmlVideoElement),
    );
  });

  test('a copy is a value: equal field by field, and copyWith replaces '
      'only what it is given', () {
    const copy = PlatformImageCopy();
    expect(copy.mipLevel, 0);
    expect(copy.x, 0);
    expect(copy.y, 0);
    expect(copy.premultipliedAlpha, isFalse);
    final moved = copy.copyWith(x: 3, premultipliedAlpha: true);
    expect(moved, const PlatformImageCopy(x: 3, premultipliedAlpha: true));
    expect(
      moved.hashCode,
      const PlatformImageCopy(x: 3, premultipliedAlpha: true).hashCode,
    );
    expect(moved, isNot(copy));
    expect(moved.copyWith(), moved);
  });
}
