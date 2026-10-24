/// A body switched between pushed and driven, the rules a contact combines
/// by, and a hinge turned by its motor, on the core through the backend's
/// own types.
///
///     dart test test/native_modes_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1.0 / 60.0;

/// A world on the core in next to no air, with a floor whose top is at
/// y = 0, and its dynamics.
NativeDynamics _ground(NativePhysics backend) {
  final world = CollisionWorld(backend: backend);
  world.properties = world.properties.copyWith(airDensity: 1e-30);
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  world.update();
  return backend.dynamics(DynamicsRequest(world)) as NativeDynamics;
}

RigidBody _box(
  RigidDynamics dynamics, {
  required Vector3 at,
  double half = 0.25,
  bool canRotate = false,
  bool kinematic = false,
  double friction = 0.6,
  CombineRule? frictionCombine,
}) => dynamics.add(
  RigidBody(
    world: dynamics.world,
    shape: CollisionBox(Vector3.all(half)),
    position: at,
    canRotate: canRotate,
    kinematic: kinematic,
    friction: friction,
    frictionCombine: frictionCombine,
  ),
);

void _run(RigidDynamics dynamics, int steps) {
  for (var i = 0; i < steps; i++) {
    dynamics.step(_dt);
    dynamics.world.update();
    dynamics.world.clearKinematicDeltas();
  }
}

void main() {
  late NativePhysics backend;
  setUpAll(() async {
    final start = await startPhysics(asked: 'native');
    backend = start.backend as NativePhysics;
  });

  group('the kinematic switch on the core', () {
    test('a falling body frozen stays where it was, and released falls', () {
      final dynamics = _ground(backend);
      final body = _box(dynamics, at: Vector3(0.0, 5.0, 0.0));
      _run(dynamics, 20);
      expect(body.velocity.y, lessThan(-1.0));

      body.isKinematic = true;
      final held = body.position;
      _run(dynamics, 60);
      final handle = dynamics.handleOf(body)!;
      expect(dynamics.native.typeOf(handle), NativeBodyType.kinematic);
      expect(body.position, held);
      expect(body.velocity, Vector3.zero());

      body.velocity.setValues(3.0, 0.0, 0.0);
      _run(dynamics, 30);
      expect(body.position.x - held.x, closeTo(1.5, 1e-4));
      expect(body.position.y, held.y);

      body.isKinematic = false;
      _run(dynamics, 1);
      expect(dynamics.native.typeOf(handle), NativeBodyType.dynamic);
      expect(body.velocity.x, closeTo(3.0, 1e-3));
      _run(dynamics, 180);
      expect(body.position.y, closeTo(0.25, 0.01));
    });

    test('a body made kinematic is made so in the core', () {
      final dynamics = _ground(backend);
      final body = _box(dynamics, at: Vector3(0.0, 2.0, 0.0), kinematic: true);
      _run(dynamics, 30);
      expect(
        dynamics.native.typeOf(dynamics.handleOf(body)!),
        NativeBodyType.kinematic,
      );
      expect(body.position.y, closeTo(2.0, 1e-6));
    });

    test('driven, it pushes a crate', () {
      final dynamics = _ground(backend);
      final crate = _box(dynamics, at: Vector3(1.0, 0.25, 0.0));
      final pusher = _box(
        dynamics,
        at: Vector3(0.0, 0.3, 0.0),
        kinematic: true,
      );
      _run(dynamics, 30);
      pusher.velocity.setValues(1.0, 0.0, 0.0);
      _run(dynamics, 60);
      expect(pusher.position.x, closeTo(1.0, 1e-4));
      expect(crate.position.x, greaterThan(1.45));
    });

    test('a rewind across the switch puts it back', () {
      final dynamics = _ground(backend);
      final body = _box(dynamics, at: Vector3(0.0, 3.0, 0.0));
      _run(dynamics, 10);
      body.isKinematic = true;
      _run(dynamics, 1);
      final bodySave = body.save();
      final saved = dynamics.saveState();
      body.isKinematic = false;
      _run(dynamics, 20);
      body.restore(bodySave);
      dynamics.restoreState(saved);
      expect(body.isKinematic, isTrue);
      expect(
        dynamics.native.typeOf(dynamics.handleOf(body)!),
        NativeBodyType.kinematic,
      );
      final held = body.position;
      _run(dynamics, 30);
      expect(body.position, held);
    });
  });

  group('the combine rules on the core', () {
    /// What a crate of friction 0.8 naming [rule] keeps of 4 m/s after half
    /// a second on the floor, on [dynamics].
    double slid(RigidDynamics dynamics, CombineRule? rule) {
      final crate = _box(
        dynamics,
        at: Vector3(0.0, 0.25, 0.0),
        friction: 0.8,
        frictionCombine: rule,
      );
      _run(dynamics, 20);
      crate.velocity.setValues(4.0, 0.0, 0.0);
      _run(dynamics, 30);
      return crate.velocity.x;
    }

    final g = 9.80665;

    test('a rule named slides as it says, and as the reference does', () {
      // The floor's μ is the default, 0.6: the core takes the geometric
      // mean with it unless told, the smaller when the crate says min —
      // which the reference, meeting the floor's default by the rule, does
      // too.
      final floor = MaterialCatalog.defaultFriction;
      final asEver = slid(_ground(backend), null);
      expect(asEver, closeTo(4.0 - math.sqrt(0.8 * floor) * g / 2, 0.08));
      final byMin = slid(_ground(backend), CombineRule.min);
      expect(byMin, closeTo(4.0 - floor * g / 2, 0.08));
      final reference = slid(
        Dynamics(world: _ground(backend).world),
        CombineRule.min,
      );
      expect(byMin, closeTo(reference, 0.08));
    });

    test('a rule named later is given to the core', () {
      final dynamics = _ground(backend);
      final crate = _box(dynamics, at: Vector3(0.0, 0.25, 0.0), friction: 0.8);
      _run(dynamics, 20);
      crate
        ..frictionCombine = CombineRule.multiply
        ..velocity.setValues(4.0, 0.0, 0.0);
      _run(dynamics, 30);
      final floor = MaterialCatalog.defaultFriction;
      expect(crate.velocity.x, closeTo(4.0 - 0.8 * floor * g / 2, 0.08));
    });
  });

  group('a motor', () {
    /// A wheel on a vertical hinge beside a kinematic post, and the hinge.
    (RigidBody, JointHandle, NativeDynamics) spinner({JointMotor? motor}) {
      final world = CollisionWorld(backend: backend);
      world.properties = world.properties.copyWith(airDensity: 1e-30);
      final dynamics =
          backend.dynamics(DynamicsRequest(world)) as NativeDynamics;
      final post = _box(dynamics, at: Vector3(0.0, 1.0, 0.0), kinematic: true);
      final wheel = _box(dynamics, at: Vector3(2.0, 1.0, 0.0), canRotate: true);
      final hinge = backend.join(
        JointRequest(
          JointType.hinge,
          post,
          wheel,
          dynamics: dynamics,
          anchor: Vector3(2.0, 1.0, 0.0),
          axis: Vector3(0.0, 1.0, 0.0),
          motor: motor,
        ),
      );
      return (wheel, hinge, dynamics);
    }

    test('turns a hinge from its request, at its speed', () {
      final (wheel, hinge, dynamics) = spinner(
        motor: const JointMotor(speed: 2.0, maxForce: 50.0),
      );
      _run(dynamics, 60);
      expect(wheel.angularVelocity.y, closeTo(2.0, 0.05));
      final turned = dynamics.native.jointValue(NativeJoint(hinge.id));
      expect(turned.abs(), closeTo(2.0, 0.15));
      // Held at the anchor all the while.
      expect((wheel.position - Vector3(2.0, 1.0, 0.0)).length, lessThan(0.02));
    });

    test('is put on, changed and taken off through setMotor', () {
      final (wheel, hinge, dynamics) = spinner();
      _run(dynamics, 30);
      expect(wheel.angularVelocity.y.abs(), lessThan(1e-3));
      backend.setMotor(
        JointMotorChange(
          hinge,
          const JointMotor(speed: -1.0, maxForce: 50.0),
          dynamics: dynamics,
        ),
      );
      _run(dynamics, 60);
      expect(wheel.angularVelocity.y, closeTo(-1.0, 0.05));
      // A motor of speed nought strong enough holds it still: a brake.
      backend.setMotor(
        JointMotorChange(
          hinge,
          const JointMotor(speed: 0.0, maxForce: 50.0),
          dynamics: dynamics,
        ),
      );
      _run(dynamics, 30);
      expect(wheel.angularVelocity.y.abs(), lessThan(0.01));
      backend.setMotor(JointMotorChange(hinge, null, dynamics: dynamics));
      _run(dynamics, 10);
      expect(wheel.angularVelocity.y.abs(), lessThan(0.01));
    });

    test('is refused on a joint that takes none', () {
      final world = CollisionWorld(backend: backend);
      final dynamics =
          backend.dynamics(DynamicsRequest(world)) as NativeDynamics;
      final a = _box(dynamics, at: Vector3(0.0, 1.0, 0.0), kinematic: true);
      final b = _box(dynamics, at: Vector3(1.0, 1.0, 0.0));
      expect(backend.motorTypes, {JointType.hinge, JointType.slider});
      expect(
        () => backend.join(
          JointRequest(
            JointType.ball,
            a,
            b,
            dynamics: dynamics,
            anchor: Vector3(0.5, 1.0, 0.0),
            motor: const JointMotor(speed: 1.0, maxForce: 1.0),
          ),
        ),
        throwsArgumentError,
      );
      final ball = backend.join(
        JointRequest(
          JointType.ball,
          a,
          b,
          dynamics: dynamics,
          anchor: Vector3(0.5, 1.0, 0.0),
        ),
      );
      expect(
        () => backend.setMotor(
          JointMotorChange(
            ball,
            const JointMotor(speed: 1.0, maxForce: 1.0),
            dynamics: dynamics,
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
