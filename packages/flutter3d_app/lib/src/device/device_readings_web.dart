import 'device_readings.dart';

/// The browser's readings: none. No browser reports heat, and the Battery
/// Status API says what charge is left, not whether the user asked to save it.
DeviceReadings platformDeviceReadings() => UnreadDevice();
