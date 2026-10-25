/// The C core held to the physics-backend checks every backend answers:
/// one query filter on every query, a body's mode, joint motors and the
/// combine rules.
///
///     dart test test/backend_conformance_test.dart
library;

import 'package:flutter3d_physics/conformance.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';

void main() {
  for (final check in physicsBackendChecks) {
    test(check.name, () {
      try {
        check.run(NativePhysics());
      } on PhysicsCheckDeclinedException catch (declined) {
        markTestSkipped('$declined');
      }
    });
  }
}
