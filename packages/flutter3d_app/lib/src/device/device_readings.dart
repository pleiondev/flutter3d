/// How hot the device is and whether it is saving its battery, read from the
/// platform: what a quality policy lowers its tier on before the operating
/// system throttles the frame, and what a view's cadence slows on.
library;

import 'package:clock/clock.dart';

import 'device_readings_native.dart'
    if (dart.library.js_interop) 'device_readings_web.dart';

/// How hot the device says it is, coarsely: the four steps both phone
/// platforms report.
///
/// iOS and macOS report these four as `ProcessInfo.thermalState`; Android's
/// seven statuses fold into them (none is nominal, light and moderate fair,
/// severe serious, critical and past it critical).
///
/// A set a later version may add to, so a `final class` with const values
/// rather than an enum: compare with [level], not with a `switch` that names
/// every case.
final class ThermalState {
  const ThermalState._(this.name, this.level, this.headroom);

  /// Cool: nothing is held back.
  static const ThermalState nominal = ThermalState._('nominal', 0, 0.0);

  /// Warm, with nothing throttled yet: the step where a policy that waits
  /// for [serious] has waited too long.
  static const ThermalState fair = ThermalState._('fair', 1, 0.5);

  /// Hot: the system is slowing the processors, and frames are late.
  static const ThermalState serious = ThermalState._('serious', 2, 1.0);

  /// Hotter still: the system is cutting the device back hard.
  static const ThermalState critical = ThermalState._('critical', 3, 1.5);

  /// Every state, coolest first.
  static const List<ThermalState> values = <ThermalState>[
    nominal,
    fair,
    serious,
    critical,
  ];

  /// The state called [name], or null for a name this version does not know.
  static ThermalState? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The state's name, as its constant is called.
  final String name;

  /// Its place from nought, [nominal], upwards: hotter is greater.
  final int level;

  /// Where this state sits on [DeviceReading.headroom]'s scale, for a
  /// platform that reports a state and no headroom: one is where the system
  /// throttles hard, as Android's headroom puts it.
  final double headroom;

  @override
  String toString() => 'ThermalState.$name';
}

/// One reading of the device: its heat and its power mode, each null where
/// the platform does not say.
final class DeviceReading {
  /// A reading of [thermal], [headroom] and [lowPower].
  const DeviceReading({this.thermal, this.headroom, this.lowPower});

  /// A reading that says nothing: the web, the desktops but macOS, and a
  /// phone too old to report.
  static const DeviceReading unknown = DeviceReading();

  /// The coarse thermal state, where the platform reports one.
  final ThermalState? thermal;

  /// Android's thermal headroom (ADPF), forecast ten seconds ahead: nought
  /// cool, one where the system throttles hard, and above one past it. Null
  /// on a platform or a version (before Android 12) that does not forecast.
  final double? headroom;

  /// Whether the user asked the device to save its battery: Low Power Mode
  /// on iOS and macOS. Null where it cannot be read, Android among them.
  final bool? lowPower;

  /// One number a quality policy reads on every platform: [headroom] where
  /// there is one, otherwise the [thermal] state on the same scale
  /// ([ThermalState.headroom]), and null when neither is known.
  double? get thermalPressure => headroom ?? thermal?.headroom;

  @override
  bool operator ==(Object other) =>
      other is DeviceReading &&
      other.thermal == thermal &&
      other.headroom == headroom &&
      other.lowPower == lowPower;

  @override
  int get hashCode => Object.hash(thermal, headroom, lowPower);

  @override
  String toString() =>
      'DeviceReading(thermal: $thermal, headroom: $headroom, '
      'lowPower: $lowPower)';
}

/// Where a [DeviceReading] comes from: the platform's own, or a test's.
///
/// **Read, and kept for a second.** [read] asks the platform at most once an
/// [interval] and answers what it last heard in between, so a view may ask
/// on every frame. Android's headroom asks for that itself: asked more
/// often, it has nothing new to say.
///
/// Extendable outside this package: a test, or a platform this package does
/// not read, answers [sample].
abstract base class DeviceReadings {
  /// A source that asks [sample] at most once an [interval].
  DeviceReadings({this.interval = const Duration(seconds: 1)});

  /// How long a reading stands before [read] asks again.
  final Duration interval;

  /// The process's: the platform's readings, chosen on first use. A test
  /// sets one of its own, and sets it back.
  static DeviceReadings get instance => _instance ??= platformDeviceReadings();
  static set instance(DeviceReadings readings) => _instance = readings;
  static DeviceReadings? _instance;

  /// Asks the platform now. Called by [read], never more than once an
  /// [interval]; a platform that cannot answer returns
  /// [DeviceReading.unknown] rather than throwing.
  DeviceReading sample();

  DeviceReading? _last;
  DateTime? _at;

  /// The reading, sampled again when the last is older than [interval].
  DeviceReading read() {
    final now = clock.now();
    final at = _at;
    final last = _last;
    if (last != null && at != null && now.difference(at) < interval) {
      return last;
    }
    _at = now;
    return _last = sample();
  }
}

/// Readings for a platform this package does not read: every one
/// [DeviceReading.unknown]. What the web, Windows and Linux are handed.
final class UnreadDevice extends DeviceReadings {
  /// Readings that never say anything.
  UnreadDevice();

  @override
  DeviceReading sample() => DeviceReading.unknown;
}

/// Readings a test sets by hand: [reading] is what every [read] answers.
///
/// Read at once, with no [interval] to wait out, so a change shows on the
/// next frame.
final class ScriptedDeviceReadings extends DeviceReadings {
  /// Readings that answer [reading] until it is set again.
  ScriptedDeviceReadings([this.reading = DeviceReading.unknown])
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
