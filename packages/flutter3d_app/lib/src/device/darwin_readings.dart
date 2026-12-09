import 'dart:ffi';

import 'device_readings.dart';

typedef _GetClass = Pointer<Void> Function(Pointer<Uint8> name);
typedef _Register = Pointer<Void> Function(Pointer<Uint8> name);
typedef _SendId = Pointer<Void> Function(Pointer<Void>, Pointer<Void>);
typedef _SendIntNative = IntPtr Function(Pointer<Void>, Pointer<Void>);
typedef _SendInt = int Function(Pointer<Void>, Pointer<Void>);
// `BOOL` is a `bool` on arm64 and a `signed char` on x86_64: either way the
// answer is the low byte.
typedef _SendBoolNative = Uint8 Function(Pointer<Void>, Pointer<Void>);
typedef _SendBool = int Function(Pointer<Void>, Pointer<Void>);
typedef _RespondsNative = Uint8 Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
);
typedef _Responds = int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>);
typedef _MallocNative = Pointer<Uint8> Function(IntPtr);
typedef _Malloc = Pointer<Uint8> Function(int);
typedef _FreeNative = Void Function(Pointer<Uint8>);
typedef _Free = void Function(Pointer<Uint8>);

/// `NSProcessInfo.processInfo`'s `thermalState` and `lowPowerModeEnabled`,
/// asked through the Objective-C runtime the process already has.
///
/// iOS has both since 11; macOS has the thermal state since 10.10.3 and Low
/// Power Mode since 12, so an older Mac answers a null [DeviceReading.lowPower]
/// rather than a selector it does not know.
final class DarwinReadings extends DeviceReadings {
  DarwinReadings._(
    this._processInfo,
    this._thermalState,
    this._lowPower,
    this._sendInt,
    this._sendBool,
  );

  /// The readings, or null when the runtime cannot be reached.
  static DarwinReadings? open() {
    try {
      final process = DynamicLibrary.process();
      final malloc = process.lookupFunction<_MallocNative, _Malloc>('malloc');
      final free = process.lookupFunction<_FreeNative, _Free>('free');
      final getClass = process.lookupFunction<_GetClass, _GetClass>(
        'objc_getClass',
      );
      final register = process.lookupFunction<_Register, _Register>(
        'sel_registerName',
      );
      final send = process.lookup<NativeFunction<Void Function()>>(
        'objc_msgSend',
      );
      Pointer<Void> named(
        Pointer<Void> Function(Pointer<Uint8>) look,
        String s,
      ) {
        final units = s.codeUnits;
        final text = malloc(units.length + 1);
        for (var i = 0; i < units.length; i++) {
          text[i] = units[i];
        }
        text[units.length] = 0;
        final found = look(text);
        free(text);
        return found;
      }

      final sendId = send.cast<NativeFunction<_SendId>>().asFunction<_SendId>();
      final responds = send
          .cast<NativeFunction<_RespondsNative>>()
          .asFunction<_Responds>();
      final infoClass = named(getClass, 'NSProcessInfo');
      if (infoClass == nullptr) return null;
      final processInfo = sendId(infoClass, named(register, 'processInfo'));
      if (processInfo == nullptr) return null;
      final respondsTo = named(register, 'respondsToSelector:');
      Pointer<Void>? selector(String name) {
        final found = named(register, name);
        return responds(processInfo, respondsTo, found) != 0 ? found : null;
      }

      return DarwinReadings._(
        processInfo,
        selector('thermalState'),
        selector('isLowPowerModeEnabled'),
        send.cast<NativeFunction<_SendIntNative>>().asFunction<_SendInt>(),
        send.cast<NativeFunction<_SendBoolNative>>().asFunction<_SendBool>(),
      );
    } on Object {
      return null;
    }
  }

  final Pointer<Void> _processInfo;
  final Pointer<Void>? _thermalState;
  final Pointer<Void>? _lowPower;
  final _SendInt _sendInt;
  final _SendBool _sendBool;

  @override
  DeviceReading sample() {
    final thermal = _thermalState;
    final lowPower = _lowPower;
    return DeviceReading(
      thermal: thermal == null
          ? null
          : thermalStateOfDarwin(_sendInt(_processInfo, thermal)),
      lowPower: lowPower == null
          ? null
          : _sendBool(_processInfo, lowPower) != 0,
    );
  }
}

/// `NSProcessInfoThermalState`'s raw value as a [ThermalState]: nought to
/// three, nominal to critical, and null for one a later system adds.
ThermalState? thermalStateOfDarwin(int raw) => switch (raw) {
  0 => ThermalState.nominal,
  1 => ThermalState.fair,
  2 => ThermalState.serious,
  3 => ThermalState.critical,
  _ => null,
};
