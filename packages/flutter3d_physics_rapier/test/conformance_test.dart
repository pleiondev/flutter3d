/// The physics-backend conformance checks, held against Rapier: the query
/// filter, the kinematic switch, the motors and the combine rules behave
/// on it as `flutter3d_physics` says they do.
@TestOn('vm')
library;

import 'package:flutter3d_physics/conformance.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:test/test.dart';

void main() {
  test('the library is built for this machine', () {
    expect(RapierPhysics.isAvailable, isTrue);
  });

  for (final check in physicsBackendChecks) {
    test(check.name, () {
      try {
        check.run(const RapierPhysics());
      } on PhysicsCheckDeclinedException catch (declined) {
        markTestSkipped('$declined');
      }
    });
  }
}
