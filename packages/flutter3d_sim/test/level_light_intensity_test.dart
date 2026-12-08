// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A level light's intensity when nothing names it: in code, by type, as a
/// `LightNode`'s; in a file, the format's own constant.
///
///     dart test test/level_light_intensity_test.dart
///
/// The constructor used to default every light to one pre-1.0 unit, about
/// 5 790.6 — lux for a sun, candela for a lamp — so a point light made in
/// code was some ninety bulbs bright, and a sun a fortieth of daylight.
library;

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

void main() {
  test('made in code, a light is as bright as its type says', () {
    // Mutation: default the constructor to `absentIntensity` again.
    expect(LevelLight().intensity, closeTo(800.0 / (4.0 * math.pi), 1e-9));
    expect(LevelLight().intensity, LevelLight.lampIntensity);
    expect(LevelLight(type: LightType.directional).intensity, 15000.0);
    expect(
      LevelLight(type: LightType.spot).intensity,
      closeTo(800.0 / (2.0 * math.pi * (1.0 - math.cos(math.pi / 4.0))), 1e-9),
    );
    expect(LevelLight(intensity: 2.0).intensity, 2.0);
  });

  test('read from a file without one, it is the format\'s constant', () {
    // Mutation: read an absent `intensity` as `defaultIntensityFor` the
    // type, and every saved light that left it out goes dark.
    final light = LevelLight.fromJson(<String, Object?>{'type': 'point'});
    expect(light.intensity, LevelLight.absentIntensity);
    expect(LevelLight.absentIntensity, closeTo(5790.583578, 1e-6));
    expect(light.toJson().containsKey('intensity'), isFalse);
  });

  test(
    'a light made in code writes its intensity, and reads back the same',
    () {
      // Mutation: write `intensity` only when it differs from the type's
      // default, and the file reads it back as the format's constant.
      final made = LevelLight(type: LightType.directional);
      final json = made.toJson();
      expect(json['intensity'], 15000.0);
      expect(LevelLight.fromJson(json).intensity, 15000.0);
    },
  );
}
