/// A cloth in a world: it falls by the world's gravity and its world's wind
/// blows it.
///
///     dart test test/cloth_world_test.dart
library;

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show SimulationProfile;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The mean z of a hanging sheet after ten seconds under [settings], long
/// enough for its swing to die out.
double _meanZ(ClothSettings settings) {
  final sheet = ClothMesh.grid(cols: 8, rows: 8, height: 1.0);
  for (var i = 0; i < 600; i++) {
    stepCloth(sheet, settings, 1 / 60);
  }
  final p = sheet.positions;
  var sum = 0.0;
  for (var i = 2; i < p.length; i += 3) {
    sum += p[i];
  }
  return sum / (p.length ~/ 3);
}

void main() {
  test("a sheet takes its world's gravity and wind", () {
    final storm = WorldProperties(
      gravity: Vector3(0.0, -1.62, 0.0),
      wind: Vector3(0.0, 0.0, 6.0),
    );
    final settings = ClothSettings.of(WorldProperties.standard).inWorld(storm);
    // The world keeps its gravity in a `Vector3`, an f32: 1.62 is
    // 1.6200000048 there, and the sheet takes the world's number exactly.
    expect(settings.gravity, storm.gravityMagnitude);
    expect(settings.gravity, closeTo(1.62, 1e-7));
    expect(settings.wind.velocityZ, 6.0);
    // The drag the sheet had is kept: the world says how the air moves, the
    // sheet how much it catches.
    expect(
      settings.wind.drag,
      WindSettings(airDensity: WorldProperties.standard.airDensity).drag,
    );
  });

  test("a sheet runs under its world's simulation profile", () {
    // Mutation: drop `profile: world.profile` from `inWorld`, and a sheet in
    // an accurate world is stepped by XPBD as if it were a deterministic one.
    final precise = WorldProperties(profile: SimulationProfile.accurate);
    expect(
      ClothSettings.of(WorldProperties.standard).inWorld(precise).profile,
      SimulationProfile.accurate,
    );
    expect(
      ClothSettings.of(WorldProperties.standard)
          .copyWith(profile: SimulationProfile.accurate)
          .inWorld(WorldProperties())
          .profile,
      SimulationProfile.deterministic,
    );
  });

  test("the world's wind blows the sheet", () {
    // Mutation: drop the wind from `inWorld` and the two sheets hang alike.
    final still = _meanZ(
      ClothSettings.of(
        WorldProperties.standard,
      ).inWorld(WorldProperties.standard),
    );
    final windy = _meanZ(
      ClothSettings.of(
        WorldProperties.standard,
      ).inWorld(WorldProperties(wind: Vector3(0.0, 0.0, 6.0))),
    );
    expect(still, closeTo(0.0, 1e-6));
    // At rest, a sheet under a uniform load across it and its weight down
    // hangs straight at tan θ = F / W, and its mean z is the mean depth
    // (0.35 m) times that. F = drag · 6 m/s · area, the area 0.49 m² less
    // half the top strip, whose pinned corners take their share; W is the
    // 56 free particles of 0.05 kg. It measures 0.0098 against 0.0104.
    const area = 0.49 - 0.035;
    final lean = 0.35 * (0.3 * 6.0 * area) / (56 * 0.05 * standardGravity);
    expect(windy, closeTo(lean, 0.1 * lean));
  });

  test('the standard world changes nothing, to the bit', () {
    final sheet = ClothMesh.grid(cols: 4, rows: 4, height: 1.0);
    final other = ClothMesh.grid(cols: 4, rows: 4, height: 1.0);
    for (var i = 0; i < 30; i++) {
      stepCloth(sheet, ClothSettings.of(WorldProperties.standard), 1 / 60);
      stepCloth(
        other,
        ClothSettings.of(
          WorldProperties.standard,
        ).inWorld(WorldProperties.standard),
        1 / 60,
      );
    }
    expect(other.positions, sheet.positions);
  });

  test("the wind's drag goes with the density of the world's air", () {
    // Mutation: leave the air density out of `inWorld`, or out of the
    // solver's drag, and the thin air leans the sheet as far as the
    // standard air does.
    final thin = WorldProperties(
      wind: Vector3(0.0, 0.0, 6.0),
      airDensity: 0.5 * standardAirDensity,
    );
    final settings = ClothSettings.of(WorldProperties.standard).inWorld(thin);
    expect(settings.wind.airDensity, thin.airDensity);
    expect(
      settings.wind.effectiveDrag,
      0.5 * WindSettings(airDensity: WorldProperties.standard.airDensity).drag,
    );
    expect(
      WindSettings(
        airDensity: WorldProperties.standard.airDensity,
      ).effectiveDrag,
      WindSettings(airDensity: WorldProperties.standard.airDensity).drag,
    );
    final standard = _meanZ(
      ClothSettings.of(
        WorldProperties.standard,
      ).inWorld(WorldProperties(wind: Vector3(0.0, 0.0, 6.0))),
    );
    // Small leans are linear in the load: half the air, half the lean.
    expect(_meanZ(settings), closeTo(0.5 * standard, 0.05 * standard));
  });

  test("a sheet of a material slides by the material's friction", () {
    final settings = ClothSettings.of(
      WorldProperties.standard,
    ).inWorld(WorldProperties.standard, material: Materials.cotton);
    expect(settings.friction, Materials.cotton.mechanical!.friction!.value);
    // A material that says none keeps the friction the settings had.
    expect(
      ClothSettings.of(WorldProperties.standard)
          .copyWith(friction: 0.25)
          .inWorld(WorldProperties.standard, material: Materials.air)
          .friction,
      0.25,
    );
    // And inWorld twice is the last world's, not both.
    final thin = WorldProperties(airDensity: 0.5);
    expect(
      ClothSettings.of(
        WorldProperties.standard,
      ).inWorld(thin).inWorld(WorldProperties.standard).wind.effectiveDrag,
      WindSettings(airDensity: WorldProperties.standard.airDensity).drag,
    );
  });

  test("a grid's particles weigh the material's density", () {
    final mass = ClothMesh.particleMassOf(
      Materials.cotton,
      thickness: 5e-4,
      spacing: 0.1,
    );
    expect(mass, closeTo(80.0 * 5e-4 * 0.01, 1e-15));
  });

  test('under the accurate profile the wind leans a sheet as it does on the '
      'fixed step', () {
    // The same statics either way: the profile changes how the swing is
    // followed, not where the sheet comes to rest.
    final windy = WorldProperties(wind: Vector3(0.0, 0.0, 6.0));
    final fixed = _meanZ(
      ClothSettings.of(WorldProperties.standard).inWorld(windy),
    );
    final accurate = _meanZ(
      ClothSettings.of(
        WorldProperties.standard,
      ).copyWith(profile: SimulationProfile.accurate).inWorld(windy),
    );
    expect(accurate, closeTo(fixed, 0.1 * fixed));
  });
}
