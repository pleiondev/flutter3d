/// How hot the device is and whether it saves its battery, as the platform
/// says: what a quality policy and a view's cadence read.
///
///     flutter test test/device_readings_test.dart
library;

import 'dart:io' show Platform;

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/device/android_readings.dart';
import 'package:flutter3d_app/src/device/darwin_readings.dart';
import 'package:flutter3d_app/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Counting extends DeviceReadings {
  int samples = 0;

  @override
  DeviceReading sample() {
    samples++;
    return DeviceReading(headroom: samples.toDouble());
  }
}

void main() {
  test('this Mac reports its heat and its power mode', () {
    // The one platform reading a headless run can prove: `flutter test` runs
    // on the host, and the host is a Mac with Foundation loaded. Mutation:
    // answer `DeviceReading.unknown` from the native default — both are null.
    final reading = DarwinReadings.open()!.read();
    expect(reading.thermal, isNotNull);
    expect(reading.thermalPressure, isNotNull);
    // Low Power Mode is macOS 12's; every Mac this repository builds on has it.
    expect(reading.lowPower, isNotNull);
    expect(reading.headroom, isNull, reason: 'a forecast is Android\'s');
  }, skip: Platform.isMacOS ? false : 'reads the macOS host');

  test('the process\'s readings are the platform\'s', () {
    final readings = DeviceReadings.instance;
    expect(
      readings,
      Platform.isMacOS ? isA<DarwinReadings>() : isA<UnreadDevice>(),
    );
  });

  test('a reading stands for its interval, then is asked again', () {
    // Android's headroom has nothing new to say asked more than once a
    // second, and a view asks on every frame.
    fakeAsync((FakeAsync async) {
      withClock(async.getClock(DateTime(2026)), () {
        final readings = _Counting();
        expect(readings.read().headroom, 1.0);
        async.elapse(const Duration(milliseconds: 500));
        expect(readings.read().headroom, 1.0);
        expect(readings.samples, 1);
        async.elapse(const Duration(milliseconds: 600));
        expect(readings.read().headroom, 2.0);
        expect(readings.samples, 2);
      });
    });
  });

  test('pressure is the headroom, or the state on the same scale', () {
    expect(const DeviceReading(headroom: 0.8).thermalPressure, 0.8);
    expect(
      const DeviceReading(
        thermal: ThermalState.serious,
        headroom: 0.4,
      ).thermalPressure,
      0.4,
      reason: 'a forecast says more than a state',
    );
    expect(
      const DeviceReading(thermal: ThermalState.serious).thermalPressure,
      1.0,
    );
    expect(DeviceReading.unknown.thermalPressure, isNull);
    for (var i = 1; i < ThermalState.values.length; i++) {
      final cooler = ThermalState.values[i - 1];
      final hotter = ThermalState.values[i];
      expect(hotter.level, greaterThan(cooler.level));
      expect(hotter.headroom, greaterThan(cooler.headroom));
    }
    expect(ThermalState.byName('fair'), same(ThermalState.fair));
    expect(ThermalState.byName('melting'), isNull);
  });

  test('Android\'s seven statuses fold into the four states', () {
    expect(thermalStateOfAndroid(0), ThermalState.nominal);
    expect(thermalStateOfAndroid(1), ThermalState.fair);
    expect(thermalStateOfAndroid(2), ThermalState.fair);
    expect(thermalStateOfAndroid(3), ThermalState.serious);
    for (final status in <int>[4, 5, 6]) {
      expect(thermalStateOfAndroid(status), ThermalState.critical);
    }
    expect(thermalStateOfAndroid(-1), isNull, reason: 'the NDK\'s error');
    expect(thermalStateOfAndroid(7), isNull);
  });

  test('Apple\'s four states are the four', () {
    expect(<ThermalState?>[
      for (var i = 0; i < 4; i++) thermalStateOfDarwin(i),
    ], ThermalState.values);
    expect(thermalStateOfDarwin(4), isNull);
  });

  test('scripted readings answer at once', () {
    final readings = ScriptedDeviceReadings();
    expect(readings.read(), DeviceReading.unknown);
    readings.reading = const DeviceReading(lowPower: true);
    expect(readings.read().lowPower, isTrue);
    expect(readings.samples, 2);
  });
}
