/// Device readings a test sets by hand.
library;

import 'device_readings.dart';

/// Readings a test sets by hand: [reading] is what every [read] answers.
///
/// Read at once, with no [interval] to wait out, so a change shows on the
/// next frame.
final class ScriptedDeviceReadings extends DeviceReadings {
  /// Readings that answer [reading] until it is set again.
  ScriptedDeviceReadings({this.reading = DeviceReading.unknown})
    : super(interval: Duration.zero);

  /// What is answered.
  DeviceReading reading;

  /// How many times the platform side was asked: what a test counts.
  int get samples => _samples;
  int _samples = 0;

  @override
  DeviceReading sample() {
    _samples++;
    return reading;
  }
}
