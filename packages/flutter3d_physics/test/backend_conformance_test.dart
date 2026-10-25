/// The physics-backend conformance checks, held against the reference:
/// what every backend is held to, the Dart one passes, so a check that
/// fails on another backend is that backend's to answer.
library;

import 'package:flutter3d_physics/backend.dart';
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

/// The reference with the pushes a game gathered taken and thrown away
/// before each step, as a backend that never read them would: the push
/// checks must catch it.
final class _Deaf extends PhysicsBackend {
  const _Deaf();

  @override
  String get name => 'deaf';

  @override
  RigidDynamics dynamics(DynamicsRequest request) =>
      _Unpushed(const DartPhysics().dynamics(request));
}

final class _Unpushed extends RigidDynamics {
  _Unpushed(this._inner);

  final RigidDynamics _inner;

  @override
  CollisionWorld get world => _inner.world;

  @override
  Vector3 get gravity => _inner.gravity;

  @override
  List<RigidBody> get bodies => _inner.bodies;

  @override
  RigidBody add(RigidBody body) => _inner.add(body);

  @override
  void remove(RigidBody body) => _inner.remove(body);

  @override
  RigidBody? bodyOf(Collider collider) => _inner.bodyOf(collider);

  @override
  void step(double dt) {
    for (final body in bodies) {
      final velocity = body.velocity.clone();
      final spin = body.angularVelocity.clone();
      body.drainPushes(dt);
      body.velocity.setFrom(velocity);
      body.angularVelocity.setFrom(spin);
    }
    _inner.step(dt);
  }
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

  test('a backend that steps its bodies but drops their pushes fails the '
      'push checks', () {
    for (final check in pushChecks) {
      expect(
        () => check.run(const _Deaf()),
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
      ...pushChecks,
    ]);
    expect(
      physicsBackendChecks.map((c) => c.name).toSet(),
      hasLength(physicsBackendChecks.length),
    );
  });
}
