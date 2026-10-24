/// What is thrown into the valley weighs what it is made of: the stones,
/// the logs in the stream and the bonfire's, each as dense as the
/// catalogue's material and no hand's number.
///
///     flutter test test/bodies_test.dart
library;

import 'package:flutter3d/flutter3d.dart' show Materials, PhysicalMaterial;
import 'package:flutter3d_demo_water/src/fire.dart';
import 'package:flutter3d_demo_water/src/staging.dart';
import 'package:flutter_test/flutter_test.dart';

double _density(PhysicalMaterial material) =>
    material.mechanical!.density!.value;

void main() {
  test('a stone is granite, and as heavy as granite', () {
    // Mutation: the hand's 2600 kg/m³ the stone was given before.
    expect(valleyStone().density, closeTo(_density(Materials.granite), 1e-9));
  });

  test('a log in the stream is pine, and floats', () {
    // Mutation: the hand's 440 kg/m³.
    final log = streamLog();
    expect(log.density, closeTo(_density(Materials.pine), 1e-9));
    expect(log.density, lessThan(_density(Materials.water)));
  });

  test("the bonfire's logs are seasoned wood", () {
    // Mutation: the hand's 450 kg/m³.
    expect(bonfireLog().density, closeTo(_density(Materials.wood), 1e-9));
  });
}
