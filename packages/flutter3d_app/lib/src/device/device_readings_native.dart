import 'dart:io' show Platform;

import 'android_readings.dart';
import 'darwin_readings.dart';
import 'device_readings.dart';

/// The platform's readings: `ProcessInfo` on iOS and macOS, the NDK's
/// thermal manager on Android, and none on Windows and Linux.
///
/// Read through `dart:ffi` from what the process already has loaded
/// (Foundation, `libandroid.so`), so no plugin registers and an application
/// that never asks loads nothing. A platform too old for the calls answers
/// [DeviceReading.unknown] rather than failing.
DeviceReadings platformDeviceReadings() {
  if (Platform.isIOS || Platform.isMacOS) {
    return DarwinReadings.open() ?? UnreadDevice();
  }
  if (Platform.isAndroid) return AndroidReadings.open() ?? UnreadDevice();
  return UnreadDevice();
}
