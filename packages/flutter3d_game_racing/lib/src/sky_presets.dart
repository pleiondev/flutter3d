import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';

import 'sky.dart';

/// The times of day the generator can write, and the one an application falls
/// back to.
///
/// Kept here rather than only in the Python so that a test, a fixture and an
/// application that loads a track with no `"sky"` block all agree about what
/// morning looks like. The generator holds the same five and is where the choice
/// is made.
abstract final class SkyPresets {
  /// First light: a low red sun, a cold sky, and haze thick enough to hide the
  /// far side of the circuit.
  static final SkyPreset dawn = SkyPreset(
    name: 'dawn',
    sunElevation: 4.0 * (math.pi / 180.0),
    sunAzimuth: 95.0 * (math.pi / 180.0),
    sunColor: LinearColor(1.0, 0.62, 0.38),
    sunIlluminance: 2.1 * trackLightUnit,
    zenith: LinearColor(0.16, 0.24, 0.42),
    horizon: LinearColor(0.72, 0.52, 0.44),
    belowHorizon: LinearColor(0.16, 0.15, 0.17),
    glowWide: 5.0,
    glowStrength: 0.55,
    fogDensity: 0.0060,
    fogBacklitExponent: 5.0,
    fogBacklitStrength: 0.45,
    ambientIlluminance: 0.08 * trackLightUnit,
    exposure: 1.85,
    sunDisc: 26.0,
  );

  /// The default: a clear morning, sun a third of the way up, air you can see
  /// the whole lap through.
  static final SkyPreset morning = SkyPreset(
    name: 'morning',
    sunElevation: 34.0 * (math.pi / 180.0),
    sunAzimuth: 112.0 * (math.pi / 180.0),
    sunColor: LinearColor(1.0, 0.95, 0.86),
    sunIlluminance: 3.1 * trackLightUnit,
    zenith: LinearColor(0.26, 0.42, 0.72),
    horizon: LinearColor(0.66, 0.75, 0.85),
    belowHorizon: LinearColor(0.20, 0.21, 0.22),
    glowWide: 6.0,
    glowStrength: 0.30,
    fogDensity: 0.0042,
    fogBacklitExponent: 6.0,
    fogBacklitStrength: 0.35,
    ambientIlluminance: 0.10 * trackLightUnit,
    // The engine's default, `RenderSettings.defaultExposure`: the default
    // morning is the default frame. Written out because this half of the
    // package does not reach the renderer; `sky_test.dart` holds it there.
    exposure: 1.6,
    sunDisc: 14.0,
  );

  /// Overhead and flat: the least interesting light there is, and the one that
  /// shows whether the track reads without any help from the sky.
  static final SkyPreset noon = SkyPreset(
    name: 'noon',
    sunElevation: 78.0 * (math.pi / 180.0),
    sunAzimuth: 150.0 * (math.pi / 180.0),
    sunColor: LinearColor(1.0, 0.99, 0.96),
    sunIlluminance: 3.6 * trackLightUnit,
    zenith: LinearColor(0.20, 0.38, 0.76),
    horizon: LinearColor(0.62, 0.72, 0.86),
    belowHorizon: LinearColor(0.22, 0.23, 0.24),
    glowWide: 8.0,
    glowStrength: 0.18,
    fogDensity: 0.0030,
    fogBacklitExponent: 8.0,
    fogBacklitStrength: 0.22,
    ambientIlluminance: 0.12 * trackLightUnit,
    exposure: 1.45,
    sunDisc: 9.0,
  );

  /// Late, low and warm — the hour every racing game photographs itself in, and
  /// the one where looking into the sun and away from it are most obviously
  /// different places.
  static final SkyPreset golden = SkyPreset(
    name: 'golden',
    sunElevation: 11.0 * (math.pi / 180.0),
    sunAzimuth: 285.0 * (math.pi / 180.0),
    sunColor: LinearColor(1.0, 0.78, 0.52),
    sunIlluminance: 2.6 * trackLightUnit,
    zenith: LinearColor(0.22, 0.34, 0.60),
    horizon: LinearColor(0.86, 0.62, 0.40),
    belowHorizon: LinearColor(0.20, 0.17, 0.15),
    glowWide: 4.5,
    glowStrength: 0.70,
    fogDensity: 0.0050,
    fogBacklitExponent: 4.5,
    fogBacklitStrength: 0.60,
    ambientIlluminance: 0.09 * trackLightUnit,
    exposure: 1.75,
    sunDisc: 34.0,
  );

  /// After the sun has gone: no direction left in the light, and the haze goes
  /// blue instead of warm.
  static final SkyPreset dusk = SkyPreset(
    name: 'dusk',
    sunElevation: -2.0 * (math.pi / 180.0),
    sunAzimuth: 292.0 * (math.pi / 180.0),
    sunColor: LinearColor(0.72, 0.60, 0.66),
    sunIlluminance: 1.2 * trackLightUnit,
    zenith: LinearColor(0.10, 0.14, 0.30),
    horizon: LinearColor(0.44, 0.38, 0.48),
    belowHorizon: LinearColor(0.09, 0.09, 0.12),
    glowWide: 4.0,
    glowStrength: 0.40,
    fogDensity: 0.0075,
    fogBacklitExponent: 4.0,
    fogBacklitStrength: 0.30,
    ambientIlluminance: 0.14 * trackLightUnit,
    exposure: 2.05,
    sunDisc: 0.0,
  );

  /// Every preset, in the order of the day from dawn to dusk; what [byName]
  /// searches.
  static final List<SkyPreset> all = <SkyPreset>[
    dawn,
    morning,
    noon,
    golden,
    dusk,
  ];

  /// The preset of that name, or null. Used by a debug key and by tests; an
  /// application reads its sky from the track file, not from a name.
  static SkyPreset? byName(String name) {
    for (final preset in all) {
      if (preset.name == name) return preset;
    }
    return null;
  }
}
