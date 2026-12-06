/// The depth of field's quality tiers and its lens, held without a frame.
///
///     dart test test/depth_of_field_tiers_test.dart
///
/// A tier says how much the gather may spend, not what the lens is, and an
/// orthographic camera, which has no angle to derive a lens from, takes the
/// numbers it is given.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

void main() {
  group('the quality tiers', () {
    test('spend more taps and reach further, tier by tier', () {
      final tiers = DepthOfFieldQuality.values;
      for (var i = 1; i < tiers.length; i++) {
        expect(tiers[i].samples, greaterThan(tiers[i - 1].samples));
        expect(tiers[i].maxRadius, greaterThan(tiers[i - 1].maxRadius));
      }
      expect(DepthOfFieldQuality.byName('high'), DepthOfFieldQuality.high);
      expect(DepthOfFieldQuality.byName('nothing'), isNull);
    });

    test('change the gather and leave the lens and the iris as they were', () {
      const lens = DepthOfFieldSettings(
        enabled: true,
        focusDistance: 3.0,
        aperture: 1.8,
        blades: 6,
        bladeRotation: 0.3,
        bladeCurvature: 0.4,
      );
      final high = lens.withQuality(DepthOfFieldQuality.high);
      expect(high.samples, DepthOfFieldQuality.high.samples);
      expect(high.maxRadius, DepthOfFieldQuality.high.maxRadius);
      expect(high.focusDistance, 3.0);
      expect(high.aperture, 1.8);
      expect(high.blades, 6);
      expect(high.bladeRotation, 0.3);
      expect(high.bladeCurvature, 0.4);
    });
  });

  test('an orthographic camera takes the lens numbers as given', () {
    const given = DepthOfFieldSettings(focalLength: 0.085, sensorWidth: 0.024);
    final lens = given.lensFor(verticalFieldOfView: null, aspect: 1.5);
    expect(lens.focalLength, 0.085);
    expect(lens.sensorWidth, 0.024);
    const unset = DepthOfFieldSettings();
    expect(
      unset.lensFor(verticalFieldOfView: null, aspect: 1.5).focalLength,
      0.05,
    );
  });
}
