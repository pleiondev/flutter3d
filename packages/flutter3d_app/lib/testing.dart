/// Stand-ins for a test of an application, with nothing of the platform
/// behind them.
///
///     import 'package:flutter3d_app/testing.dart';
///
/// A second entry point, as `xr_testing.dart` is one: a stand-in is for a
/// test, and an application that imports the main barrel should not find it
/// there. [ScriptedDeviceReadings] answers the thermal state and the power
/// mode a test sets, through `DeviceReadings.instance`.
library;

export 'src/device/scripted_device_readings.dart';
