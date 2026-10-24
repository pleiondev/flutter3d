/// A joint's motor through a backend's own types: carried by the request,
/// changed through `setMotor`, refused by a backend whose joints have none.
library;

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A backend with hinges and no motors, written before motors existed: it
/// overrides neither `motorTypes` nor `setMotor`.
final class _HingesOnly extends PhysicsBackend with JointPhysics {
  final List<JointRequest> joined = <JointRequest>[];

  @override
  String get name => 'hinges';

  @override
  Set<JointType> get jointTypes => <JointType>{JointType.hinge};

  @override
  JointHandle join(JointRequest request) {
    joined.add(request);
    return JointHandle(request.type, joined.length);
  }

  @override
  void unjoin(JointRelease request) {}
}

void main() {
  final world = CollisionWorld();
  final dynamics = Dynamics(world: world);
  RigidBody body(double x) => dynamics.add(
    RigidBody(
      world: world,
      shape: CollisionBox(Vector3.all(0.25)),
      position: Vector3(x, 0.0, 0.0),
    ),
  );

  test('a request carries its motor, none by default', () {
    final a = body(0.0), b = body(1.0);
    const motor = JointMotor(speed: 2.0, maxForce: 10.0);
    final request = JointRequest(
      JointType.hinge,
      a,
      b,
      dynamics: dynamics,
      anchor: Vector3(0.5, 0.0, 0.0),
      axis: Vector3(0.0, 1.0, 0.0),
      motor: motor,
    );
    expect(request.motor, motor);
    expect(
      JointRequest(
        JointType.hinge,
        a,
        b,
        dynamics: dynamics,
        anchor: Vector3.zero(),
      ).motor,
      isNull,
    );
  });

  test('a backend whose joints have no motors says so, and refuses one', () {
    final backend = _HingesOnly();
    expect(backend.motorTypes, isEmpty);
    final hinge = backend.join(
      JointRequest(
        JointType.hinge,
        body(0.0),
        body(1.0),
        dynamics: dynamics,
        anchor: Vector3(0.5, 0.0, 0.0),
        axis: Vector3(0.0, 1.0, 0.0),
      ),
    );
    expect(
      () => backend.setMotor(
        JointMotorChange(
          hinge,
          const JointMotor(speed: 1.0, maxForce: 1.0),
          dynamics: dynamics,
        ),
      ),
      throwsUnsupportedError,
    );
    expect(
      () => backend.setMotor(JointMotorChange(hinge, null, dynamics: dynamics)),
      throwsUnsupportedError,
    );
  });

  test('a motor is a value', () {
    expect(
      const JointMotor(speed: 1.0, maxForce: 2.0),
      const JointMotor(speed: 1.0, maxForce: 2.0),
    );
    expect(
      const JointMotor(speed: 1.0, maxForce: 2.0).hashCode,
      const JointMotor(speed: 1.0, maxForce: 2.0).hashCode,
    );
    expect(
      const JointMotor(speed: 1.0, maxForce: 2.0),
      isNot(const JointMotor(speed: 1.0, maxForce: 3.0)),
    );
  });
}
