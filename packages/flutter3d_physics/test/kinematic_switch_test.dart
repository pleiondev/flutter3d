/// A body switched between pushed and driven, on the reference: the rule
/// for its velocity, what drives it, what it pushes, and what its save
/// carries.
library;

import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1.0 / 60.0;

/// A floor with its top face at y = 0.
CollisionWorld _ground() {
  final world = CollisionWorld();
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  world.update();
  return world;
}

RigidBody _box(
  Dynamics dynamics, {
  required Vector3 at,
  double half = 0.25,
  bool canRotate = false,
  bool kinematic = false,
}) => dynamics.add(
  RigidBody(
    world: dynamics.world,
    shape: CollisionBox(Vector3.all(half)),
    position: at,
    mass: 10.0,
    canRotate: canRotate,
    kinematic: kinematic,
  ),
);

void _run(Dynamics dynamics, int steps) {
  for (var i = 0; i < steps; i++) {
    dynamics.step(_dt);
    dynamics.world.update();
    dynamics.world.clearKinematicDeltas();
  }
}

void main() {
  group('the rule for the velocity', () {
    test('made kinematic, a falling body stops where it is', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 5.0, 0.0), canRotate: true);
      _run(dynamics, 20);
      body.angularVelocity.setValues(0.0, 2.0, 0.0);
      expect(body.velocity.y, lessThan(-1.0));

      body.isKinematic = true;
      expect(body.velocity, Vector3.zero());
      expect(body.angularVelocity, Vector3.zero());
      final frozenAt = body.position;
      _run(dynamics, 60);
      expect(body.position, frozenAt);
      expect(body.velocity, Vector3.zero());
    });

    test('a push gathered before it is frozen is dropped', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 5.0, 0.0));
      body
        ..applyForce(Vector3(1000.0, 0.0, 0.0))
        ..isKinematic = true;
      _run(dynamics, 10);
      expect(body.position, Vector3(0.0, 5.0, 0.0));
    });

    test('released, it keeps the velocity it was driven at, and falls', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 5.0, 0.0), kinematic: true);
      body.velocity.setValues(3.0, 0.0, 0.0);
      _run(dynamics, 30);
      expect(body.position.x, closeTo(1.5, 1e-5));
      expect(body.position.y, 5.0);

      body.isKinematic = false;
      expect(body.velocity, Vector3(3.0, 0.0, 0.0));
      expect(body.isAsleep, isFalse);
      _run(dynamics, 10);
      expect(body.position.x, greaterThan(1.9));
      expect(body.position.y, lessThan(5.0));
    });

    test('released, a body that cannot turn keeps no spin', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 5.0, 0.0), kinematic: true);
      body.angularVelocity.setValues(0.0, 1.0, 0.0);
      body.isKinematic = false;
      expect(body.angularVelocity, Vector3.zero());
    });
  });

  group('driven', () {
    test('it moves at its velocity and nothing else moves it', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 2.0, 0.0), kinematic: true);
      expect(body.inverseMass, 0.0);
      expect(body.isMovable, isFalse);
      body
        ..applyImpulse(Vector3(0.0, 100.0, 0.0))
        ..applyForce(Vector3(0.0, 1000.0, 0.0));
      expect(body.velocity, Vector3.zero());
      body.velocity.setValues(0.0, 0.0, -1.2);
      _run(dynamics, 60);
      expect(body.position.y, 2.0);
      expect(body.position.z, closeTo(-1.2, 1e-5));
    });

    test('one that can turn is turned at its spin', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(
        dynamics,
        at: Vector3(0.0, 2.0, 0.0),
        canRotate: true,
        kinematic: true,
      );
      body.angularVelocity.setValues(0.0, 1.0, 0.0);
      _run(dynamics, 60);
      // A radian about y, to the first order the step turns by.
      final turned = body.orientation;
      expect(2.0 * turned.y.abs(), closeTo(2.0 * 0.479, 0.01));
      expect(body.angularVelocity, Vector3(0.0, 1.0, 0.0));
    });

    test('it pushes a crate it drives into, and is not pushed back', () {
      final dynamics = Dynamics(world: _ground());
      final crate = _box(dynamics, at: Vector3(1.0, 0.25, 0.0));
      final pusher = _box(
        dynamics,
        at: Vector3(0.0, 0.3, 0.0),
        kinematic: true,
      );
      _run(dynamics, 30);
      pusher.velocity.setValues(1.0, 0.0, 0.0);
      _run(dynamics, 60);
      expect(pusher.position.x, closeTo(1.0, 1e-5));
      expect(pusher.position.y, closeTo(0.3, 1e-7));
      // The crate was ahead of it by a metre, less the two half-sizes.
      expect(crate.position.x, greaterThan(1.45));
    });

    test('it is never put to sleep', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 2.0, 0.0), kinematic: true);
      _run(dynamics, 120);
      expect(body.isAsleep, isFalse);
    });
  });

  test('a ragdoll frozen kinematic in mid-fall holds, and released falls', () {
    final dynamics = Dynamics(world: _ground());
    final limbs = <RigidBody>[
      for (var i = 0; i < 5; i++)
        _box(dynamics, at: Vector3(i * 0.6, 3.0 + i * 0.2, 0.0), half: 0.2),
    ];
    _run(dynamics, 15);
    for (final limb in limbs) {
      limb.isKinematic = true;
    }
    final held = [for (final limb in limbs) limb.position];
    _run(dynamics, 90);
    for (var i = 0; i < limbs.length; i++) {
      expect(limbs[i].position, held[i]);
    }
    for (final limb in limbs) {
      limb.isKinematic = false;
    }
    _run(dynamics, 180);
    for (final limb in limbs) {
      expect(limb.position.y, closeTo(0.2, dynamics.slop + 1e-3));
    }
  });

  group('the save', () {
    test('carries the switch only while it is on', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 2.0, 0.0));
      expect(body.save().containsKey('kinematic'), isFalse);
      body.isKinematic = true;
      expect(body.save()['kinematic'], isTrue);
      body.isKinematic = false;
      expect(body.save().containsKey('kinematic'), isFalse);
    });

    test('puts the switch back with the velocity it was saved with', () {
      final dynamics = Dynamics(world: _ground());
      final body = _box(dynamics, at: Vector3(0.0, 2.0, 0.0), kinematic: true);
      body.velocity.setValues(0.5, 0.0, 0.0);
      final saved = body.save();
      body
        ..isKinematic = false
        ..restore(saved);
      expect(body.isKinematic, isTrue);
      expect(body.velocity, Vector3(0.5, 0.0, 0.0));

      // A save from before the switch existed is a body pushed as any other.
      final older = Map<String, Object?>.of(saved)..remove('kinematic');
      body.restore(older);
      expect(body.isKinematic, isFalse);
      expect(body.isMovable, isTrue);
    });
  });
}
