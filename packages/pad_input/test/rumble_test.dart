/// A controller's motors, asked for through the pad a game already holds.
///
///     flutter test test/rumble_test.dart
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pad_input/pad_input.dart';
import 'package:pad_input/src/gamepad_method_channel.dart';
import 'package:pad_input/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the pad a game holds', () {
    test('rumbles the controller in its own slot', () async {
      // Mutation: hand the platform slot nought whatever the pad's index —
      // the first player's controller shakes for the second's crash.
      final pads = ScriptedGamepad()
        ..plug()
        ..plug(slot: 1);
      final second = Gamepad(platform: pads, index: 1);

      const crash = PadRumble(
        strong: 0.9,
        weak: 0.3,
        duration: Duration(milliseconds: 400),
      );
      expect(await second.rumble(crash), isTrue);
      expect(pads.rumbles.single.index, 1);
      expect(pads.rumbles.single.rumble, crash);
    });

    test('holds the strengths between nought and one', () async {
      // Mutation: hand the rumble down unclamped.
      final pads = ScriptedGamepad()..plug();
      await Gamepad(platform: pads).rumble(
        const PadRumble(
          strong: 3.0,
          weak: double.nan,
          duration: Duration(milliseconds: -5),
        ),
      );
      expect(
        pads.rumbles.single.rumble,
        const PadRumble(strong: 1.0, duration: Duration.zero),
      );
      expect(pads.rumbles.single.rumble.isStop, isTrue);
    });

    test('an empty slot and a platform without motors answer false', () async {
      expect(
        await Gamepad(platform: ScriptedGamepad()).rumble(PadRumble.stop),
        isFalse,
      );
      expect(
        await Gamepad(
          platform: UnsupportedGamepad(),
        ).rumble(const PadRumble(strong: 1.0)),
        isFalse,
      );
    });
  });

  group('the channel on Android', () {
    late MethodChannelGamepad pad;
    late List<MethodCall> calls;
    Object? answer;

    setUp(() {
      expect(defaultTargetPlatform, TargetPlatform.android);
      calls = <MethodCall>[];
      answer = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger
        ..setMockMethodCallHandler(
          const MethodChannel('dev.flutter3d/gamepad/events'),
          (MethodCall call) async => null,
        )
        ..setMockMethodCallHandler(
          const MethodChannel('dev.flutter3d/gamepad/rumble'),
          (MethodCall call) async {
            calls.add(call);
            final reply = answer;
            if (reply is Exception) throw reply;
            return reply;
          },
        );
      pad = MethodChannelGamepad();
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dev.flutter3d/gamepad/rumble'),
            null,
          );
      await pad.close();
    });

    test(
      'names the device the slot holds, since the slots are Dart\'s',
      () async {
        // Mutation: send the slot alone — the plugin cannot tell which of two
        // controllers to shake, because Android numbers devices, not players.
        pad
          ..handleEvent(<String, Object?>{
            'event': 'connected',
            'device': 11,
            'axes': <int>[],
          })
          ..handleEvent(<String, Object?>{
            'event': 'connected',
            'device': 42,
            'axes': <int>[],
          });
        final ok = await pad.rumble(
          const PadRumbleContext(
            index: 1,
            rumble: PadRumble(
              strong: 0.5,
              weak: 0.25,
              duration: Duration(milliseconds: 300),
            ),
          ),
        );
        expect(ok, isTrue);
        expect(calls.single.method, 'rumble');
        expect(calls.single.arguments, <String, Object?>{
          'slot': 1,
          'device': 42,
          'strong': 0.5,
          'weak': 0.25,
          'millis': 300,
        });
      },
    );

    test('a stop asks for no time at all', () async {
      pad.handleEvent(<String, Object?>{
        'event': 'connected',
        'device': 5,
        'axes': <int>[],
      });
      await pad.rumble(
        const PadRumbleContext(index: 0, rumble: PadRumble.stop),
      );
      expect((calls.single.arguments as Map)['millis'], 0);
    });

    test('an empty slot is not asked', () async {
      expect(
        await pad.rumble(
          const PadRumbleContext(index: 0, rumble: PadRumble(strong: 1.0)),
        ),
        isFalse,
      );
      expect(calls, isEmpty);
    });

    test('a refusal or a missing plugin answers false, never throws', () async {
      pad.handleEvent(<String, Object?>{
        'event': 'connected',
        'device': 5,
        'axes': <int>[],
      });
      const request = PadRumbleContext(
        index: 0,
        rumble: PadRumble(strong: 1.0),
      );
      answer = PlatformException(code: 'no-vibrator');
      expect(await pad.rumble(request), isFalse);
      answer = MissingPluginException();
      expect(await pad.rumble(request), isFalse);
      answer = null;
      expect(await pad.rumble(request), isFalse);
    });

    test('Windows and Linux are not asked yet', () async {
      for (final platform in <TargetPlatform>[
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        try {
          expect(
            await MethodChannelGamepad().rumble(
              const PadRumbleContext(index: 0, rumble: PadRumble(strong: 1.0)),
            ),
            isFalse,
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
      expect(calls, isEmpty);
    });
  });

  group('the wire', () {
    // The native halves build and read the map by hand; a key spelled
    // differently on one reads as absent. Mutation: spell `"millis"` as
    // `"ms"` in `GamepadPlugin.kt`.
    const words = <String>['rumble', 'strong', 'weak', 'millis'];
    for (final (path, address) in <(String, String)>[
      (
        'android/src/main/kotlin/dev/flutter3d/gamepad/GamepadPlugin.kt',
        'device',
      ),
      ('darwin/pad_input/Sources/pad_input/GamepadPlugin.swift', 'slot'),
    ]) {
      test('$path answers the rumble channel', () {
        final source = File(path).readAsStringSync();
        expect(source, contains('"dev.flutter3d/gamepad/rumble"'));
        for (final word in <String>[...words, address]) {
          expect(source, contains('"$word"'), reason: '$path misses "$word"');
        }
      });
    }
  });
}
