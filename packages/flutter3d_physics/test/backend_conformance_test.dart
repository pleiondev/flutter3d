/// The physics-backend conformance checks, held against the reference:
/// what every backend is held to, the Dart one passes, so a check that
/// fails on another backend is that backend's to answer.
library;

import 'package:flutter3d_physics/conformance.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A backend that drives nothing: its world's queries are the reference's,
/// its dynamics a body that never moves. The checks must catch it.
final class _Inert extends PhysicsBackend {
  const _Inert();

  @override
  String get name => 'inert';

  @override
  RigidDynamics dynamics(DynamicsRequest request) => _Still(request.world);
}

final class _Still extends RigidDynamics {
  _Still(this.world);

  @override
  final CollisionWorld world;

  @override
  Vector3 get gravity => world.properties.gravity;

  @override
  final List<RigidBody> bodies = <RigidBody>[];

  @override
  RigidBody add(RigidBody body) {
    bodies.add(body);
    return body;
  }

  @override
  void remove(RigidBody body) => bodies.remove(body);

  @override
  RigidBody? bodyOf(Collider collider) {
    for (final body in bodies) {
      if (identical(body.collider, collider)) return body;
    }
    return null;
  }

  @override
  void step(double dt) {}
}

void main() {
  group('on the reference', () {
    for (final check in physicsBackendChecks) {
      test(check.name, () {
        try {
          check.run(const DartPhysics());
        } on PhysicsCheckDeclinedException catch (declined) {
          markTestSkipped('$declined');
        }
      });
    }
  });

  test('the reference declines the joint checks, having no joints', () {
    for (final check in jointMotorChecks) {
      expect(
        () => check.run(const DartPhysics()),
        throwsA(isA<PhysicsCheckDeclinedException>()),
      );
    }
  });

  test('a backend whose bodies never move fails the body checks', () {
    for (final check in <PhysicsCheck>[
      ...bodyModeChecks,
      ...combineRuleChecks,
    ]) {
      expect(
        () => check.run(const _Inert()),
        throwsA(isA<PhysicsCheckFailedException>()),
        reason: check.name,
      );
    }
  });

  test('every list is in the whole, once', () {
    expect(physicsBackendChecks, <PhysicsCheck>[
      ...queryFilterChecks,
      ...bodyModeChecks,
      ...jointMotorChecks,
      ...combineRuleChecks,
    ]);
    expect(
      physicsBackendChecks.map((c) => c.name).toSet(),
      hasLength(physicsBackendChecks.length),
    );
  });
}
