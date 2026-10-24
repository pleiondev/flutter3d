/// What lies on the bottom weighs what it is made of: each find from the
/// catalogue's materials, held up by the water its whole outside displaces,
/// and each one heavy enough to stay down and light enough to raise.
///
///     flutter test test/finds_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart' show Materials;
import 'package:flutter3d_demo_reef/src/diver.dart' show reefSea;
import 'package:flutter3d_demo_reef/src/finds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final finds = <String, FindMakeup>{
    'bronze head': bronzeHead(),
    "ship's bell": shipsBell(),
    'chest': coinChest(),
    'amphora': sandedAmphora(),
  };

  test('the bronze is weighed as hollow-cast bronze', () {
    // Mutation: the hand's 55 kg — the head weighs what nobody measured.
    final head = bronzeHead();
    final bronze = Materials.phosphorBronze.mechanical!.density!.value;
    // Its bronze, a ball 0.4 m across less the ball inside its wall.
    double ball(double r) => 4 / 3 * math.pi * r * r * r;
    expect(head.mass, closeTo(bronze * (ball(0.2) - ball(0.188)), 1e-9));
    expect(head.solid.volume, closeTo(ball(0.2), 1e-12));
  });

  test('every find lies on the bottom, and three full bags raise it', () {
    // Mutation: weigh the chest as solid oak and no coins — it floats off
    // the wreck before a bag is tied to it.
    for (final MapEntry(key: name, value: find) in finds.entries) {
      final inWater = find.mass - reefSea.density * find.solid.volume;
      expect(inWater, greaterThan(5.0), reason: '$name sinks');
      // A litre of air at the surface lifts a kilogram of sea.
      const bags = 3 * LiftBag.most * 1.025;
      expect(inWater, lessThan(bags), reason: '$name can be raised');
    }
  });

  test('a vessel weighs its shell and what it holds', () {
    // Mutation: drop the sand — the amphora weighs its clay alone.
    final amphora = sandedAmphora();
    expect(amphora.mass, greaterThan(amphora.solid.mass * 2));
    final chest = coinChest();
    expect(chest.mass, greaterThan(chest.solid.mass * 2));
  });
}
