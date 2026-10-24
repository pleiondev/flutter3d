/// The meteors' stones, as the core has them: how hot they come down.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/meteors.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(preparePhysics);

  test('a stone comes down at the melting point the catalogue gives stone', () {
    // A stone falling through air fast enough to glow melts its skin, and
    // lands with that skin setting: as hot as the catalogue's basalt melts,
    // not a number the game picked.
    //
    // Mutation: put `setTemperature(body, 1400.0)` back in `_rock`.
    final melts = Materials.basalt.thermal!.meltingPoint!.value;
    expect(MeteorShower.landingTemperature, melts);

    final it = cpuTestDevice(width: 32, height: 24);
    final shower = MeteorShower(
      device: it.device,
      scene: Scene(),
      halfWidth: 13.0,
      halfDepth: 9.0,
      every: 0.5,
    );
    addTearDown(shower.dispose);
    // Announced at half a second, launched once its shadow has grown for
    // all but the fall.
    final launch = 0.5 + MeteorShower.warning - 0.7;
    final steps = (launch * 60).ceil() + 1;
    for (var k = 0; k < steps; k++) {
      shower.step(1 / 60);
    }

    expect(shower.stones, isNotEmpty);
    for (final stone in shower.stones) {
      // A step in the air takes a little off its skin, nothing like the
      // 50 K between the picked number and the catalogue's.
      expect(shower.world.temperatureOf(stone), closeTo(melts, 5.0));
    }
  });
}
