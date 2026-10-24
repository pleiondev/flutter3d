import 'dart:ffi';

import 'device_readings.dart';

typedef _AcquireNative = Pointer<Void> Function();
typedef _StatusNative = Int32 Function(Pointer<Void>);
typedef _Status = int Function(Pointer<Void>);
typedef _HeadroomNative = Float Function(Pointer<Void>, Int32);
typedef _Headroom = double Function(Pointer<Void>, int);

/// The NDK's thermal manager in `libandroid.so`: the current status
/// (`AThermal_getCurrentThermalStatus`, Android 11) and the headroom ADPF
/// forecasts (`AThermal_getThermalHeadroom`, Android 12).
///
/// One manager for the process, acquired once and kept: the readings live
/// as long as the application does. A device before Android 11 has neither
/// call and gets no readings; one on 11 has a status and a null headroom.
/// Low Power Mode, Android's battery saver, is a Java `PowerManager` call
/// with no NDK twin, so [DeviceReading.lowPower] is null here.
final class AndroidReadings extends DeviceReadings {
  AndroidReadings._(this._manager, this._status, this._headroom);

  /// How far ahead the headroom is forecast: far enough for a policy to
  /// lower its tier before the system throttles, near enough to mean it.
  static const int forecastSeconds = 10;

  /// The readings, or null where the thermal manager is missing.
  static AndroidReadings? open() {
    try {
      final library = DynamicLibrary.open('libandroid.so');
      if (!library.providesSymbol('AThermal_acquireManager') ||
          !library.providesSymbol('AThermal_getCurrentThermalStatus')) {
        return null;
      }
      final manager = library
          .lookupFunction<_AcquireNative, _AcquireNative>(
            'AThermal_acquireManager',
          )
          .call();
      if (manager == nullptr) return null;
      return AndroidReadings._(
        manager,
        library.lookupFunction<_StatusNative, _Status>(
          'AThermal_getCurrentThermalStatus',
        ),
        library.providesSymbol('AThermal_getThermalHeadroom')
            ? library.lookupFunction<_HeadroomNative, _Headroom>(
                'AThermal_getThermalHeadroom',
              )
            : null,
      );
    } on Object {
      return null;
    }
  }

  final Pointer<Void> _manager;
  final _Status _status;
  final _Headroom? _headroom;

  @override
  DeviceReading sample() {
    final headroom = _headroom?.call(_manager, forecastSeconds);
    return DeviceReading(
      thermal: thermalStateOfAndroid(_status(_manager)),
      headroom: headroom != null && headroom.isFinite && headroom >= 0.0
          ? headroom
          : null,
    );
  }
}

/// `AThermalStatus` as a [ThermalState]: none is nominal, light and
/// moderate fair (the user notices nothing yet), severe serious, critical,
/// emergency and shutdown critical; an error or a status a later system adds
/// is null.
ThermalState? thermalStateOfAndroid(int status) => switch (status) {
  0 => ThermalState.nominal,
  1 || 2 => ThermalState.fair,
  3 => ThermalState.serious,
  4 || 5 || 6 => ThermalState.critical,
  _ => null,
};
