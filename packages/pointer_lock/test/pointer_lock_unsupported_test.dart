/// The backend a platform with no pointer gets, and the pubspec that puts it
/// there.
///
/// Two questions, because they fail separately. The class has to answer `false`
/// and do nothing, which is what the method channel already did off macOS — and
/// the pubspec has to declare it, which is the half that was missing and the
/// reason pub.dev listed this package for macOS alone.
///
/// Each test names the mutation it was written against.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointer_lock/pointer_lock.dart';
import 'package:pointer_lock/src/pointer_lock_unsupported.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('it says it cannot capture', () {
    // Mutation: `isSupported => true`. A phone would then be told to wait for a
    // pointer that does not exist, and the touch controls a game draws in the
    // other branch would never appear.
    expect(PointerLockUnsupported().isSupported, isFalse);
  });

  test('its calls are no-ops, and none of them throws', () async {
    // Mutation: make `capture` invoke a method channel. Every `PointerLock` on
    // Android builds one in its constructor and subscribes, so this is the
    // `MissingPluginException` that declaring a platform without a native side
    // would otherwise cause.
    final platform = PointerLockUnsupported();
    final states = <CaptureState>[];
    final subscription = platform.stateChanges.listen(states.add);
    addTearDown(subscription.cancel);

    await platform.capture();
    await platform.release();
    await platform.reset();
    await Future<void>.delayed(Duration.zero);

    expect(states, isEmpty);
    expect(await platform.deltas.isEmpty, isTrue);
  });

  test('registering installs it as the platform', () {
    // Mutation: drop `registerWith`, or leave its body empty. The registrant
    // calls exactly this and nothing else, so the pubspec's declaration would
    // then be a platform listed as supported whose backend is still the method
    // channel — the listing fixed and the behaviour not.
    final previous = PointerLockPlatform.instance;
    addTearDown(() => PointerLockPlatform.instance = previous);

    PointerLockUnsupported.registerWith();

    expect(PointerLockPlatform.instance, isA<PointerLockUnsupported>());
    expect(PointerLockPlatform.instance.isSupported, isFalse);
  });

  test('the pubspec declares it for android and ios, and macOS keeps its own', () {
    // Mutation: remove either platform block from `pubspec.yaml`, which is the
    // whole of the bug — the class is right and pub.dev still lists the package
    // for macOS alone.
    final pubspec = File('pubspec.yaml').readAsStringSync();

    for (final platform in <String>['android', 'ios']) {
      expect(
        pubspec,
        contains('$platform:\n        dartPluginClass: PointerLockUnsupported'),
        reason: 'the pubspec has to name $platform for pub.dev to list it',
      );
    }
    expect(
      pubspec,
      contains('macos:\n        pluginClass: PointerLockPlugin'),
      reason: 'the one platform with a native side keeps it',
    );
  });

  test('and a PointerLock built on it is unsupported and silent', () async {
    // Mutation: the same `isSupported => true`, seen from the public API rather
    // than the backend — the shape a game actually asks.
    final lock = PointerLock(platform: PointerLockUnsupported());
    addTearDown(lock.dispose);

    expect(lock.isSupported, isFalse);
    await lock.capture();
    expect(lock.isCaptured, isFalse);
    expect(lock.takeDelta(), Offset.zero);
  });
}
