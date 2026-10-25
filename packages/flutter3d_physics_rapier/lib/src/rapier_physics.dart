import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:vector_math/vector_math.dart';

import 'rapier_bindings.dart';
import 'rapier_dynamics.dart';

/// The library surface this Dart side was written against
/// (`f3dr_version`): a library of another answers nothing here.
const int _surface = 3;

/// Rapier as a world's [PhysicsBackend]: its bodies stepped by rapier3d,
/// its rays and sweeps cast there, and its four standard joints solved
/// there, hinges and sliders driven by a [JointMotor].
///
/// Chosen per world, as every backend is: `CollisionWorld(backend:
/// const RapierPhysics())`, after asking [isAvailable]. Cloth and liquids stay
/// the reference's (`DartCloth`, `DartFluid`): Rapier has neither.
///
/// **Not the reference's bits, nor the C core's.** A run recorded on
/// Rapier replays bit for bit on Rapier, on every platform (it is built
/// with its enhanced determinism), and a recording says which backend it
/// was by [name].
final class RapierPhysics extends PhysicsBackend with JointPhysics {
  /// The backend; it holds nothing, so one is as good as another.
  const RapierPhysics();

  /// Whether the Rapier library is there for this platform: built by the
  /// package's hook (prebuilt, or by cargo where Rust is installed) and of
  /// the surface this side speaks. False in the browser for now, and where
  /// the hook found neither a prebuilt library nor a toolchain, which it
  /// said while building.
  static bool get isAvailable => _available ??= _probe();
  static bool? _available;

  static bool _probe() {
    try {
      return f3drVersion() == _surface;
    } on ArgumentError {
      return false;
    } on UnsupportedError {
      return false;
    }
  }

  @override
  String get name => 'rapier';

  /// The request's world's bodies in a Rapier world, its rays and sweeps
  /// cast there too. Throws a [StateError] where Rapier is not [isAvailable].
  @override
  RigidDynamics dynamics(DynamicsRequest request) {
    if (!isAvailable) {
      throw StateError(
        'the Rapier library is not built for this platform: '
        'RapierPhysics.isAvailable is false',
      );
    }
    final world = request.world;
    _attached[world]?.dispose();
    _attached[world] = null;
    return RapierDynamics(world: world, gravity: request.gravity);
  }

  /// A [RapierDynamics] with no bodies, for its rays and sweeps: the world's
  /// level and movers stand in Rapier, brought up to date at the end of
  /// every `CollisionWorld.update`, and nothing is stepped. Nothing for a
  /// world whose rays are cast elsewhere already, or where Rapier is not
  /// [isAvailable].
  @override
  void attach(CollisionWorld world) {
    if (!isAvailable || _attached[world] != null || world.rays != null) return;
    _attached[world] = RapierDynamics(world: world);
  }

  /// Lets go of what [attach] or [dynamics] gave [world]: its rays and
  /// sweeps are its own walk again.
  @override
  void release(CollisionWorld world) {
    _attached[world]?.dispose();
    _attached[world] = null;
    for (final mirror in world.mirrors.toList()) {
      if (mirror is RapierDynamics) mirror.dispose();
    }
  }

  /// What [attach] gave each world, held as long as the world is.
  static final Expando<RapierDynamics> _attached = Expando<RapierDynamics>(
    'RapierPhysics.attach',
  );

  @override
  Set<JointType> get jointTypes => _joints;
  static final Set<JointType> _joints = Set<JointType>.unmodifiable(
    JointType.standard,
  );

  @override
  Set<JointType> get motorTypes => _motors;
  static final Set<JointType> _motors = Set<JointType>.unmodifiable(<JointType>[
    JointType.hinge,
    JointType.slider,
  ]);

  @override
  JointHandle join(JointRequest request) {
    final kind = JointType.standard.indexOf(request.type);
    if (kind < 0 || !jointTypes.contains(request.type)) {
      throw ArgumentError.value(
        request.type,
        'request.type',
        'Rapier solves ${jointTypes.map((t) => t.name).join(', ')}',
      );
    }
    final motor = request.motor;
    if (motor != null && !motorTypes.contains(request.type)) {
      throw ArgumentError.value(
        request.type,
        'request.type',
        'Rapier drives only a hinge or a slider with a motor',
      );
    }
    final dynamics = _rapierOf(request.dynamics);
    final a = dynamics.slotOf(request.a);
    final b = dynamics.slotOf(request.b);
    if (a == null || b == null) {
      throw ArgumentError('both bodies must be added to request.dynamics');
    }
    final axis = request.axis;
    if ((request.type == JointType.hinge || request.type == JointType.slider) &&
        (axis == null || axis.length2 == 0.0)) {
      throw ArgumentError.value(
        axis,
        'request.axis',
        'a ${request.type.name} needs an axis',
      );
    }
    final id = _withVectors(
      request.anchor,
      axis ?? Vector3(1.0, 0.0, 0.0),
      (anchor, along) => f3drJointAdd(
        dynamics.native,
        kind,
        a,
        b,
        anchor,
        along,
        motor == null ? 0 : 1,
        motor?.speed ?? 0.0,
        motor?.maxForce ?? 0.0,
      ),
    );
    if (id < 0) throw StateError('Rapier could not make the joint');
    return JointHandle(request.type, id);
  }

  @override
  void unjoin(JointRelease request) {
    f3drJointRemove(_rapierOf(request.dynamics).native, request.joint.id);
  }

  @override
  void setMotor(JointMotorChange request) {
    final type = request.joint.type;
    if (!motorTypes.contains(type)) {
      throw ArgumentError.value(
        type,
        'request.joint.type',
        'Rapier drives only a hinge or a slider with a motor',
      );
    }
    final motor = request.motor;
    final done = f3drJointSetMotor(
      _rapierOf(request.dynamics).native,
      request.joint.id,
      motor == null ? 0 : 1,
      motor?.speed ?? 0.0,
      motor?.maxForce ?? 0.0,
    );
    if (done == 0) {
      throw ArgumentError.value(
        request.joint,
        'request.joint',
        'no such joint in these dynamics',
      );
    }
  }

  static RapierDynamics _rapierOf(RigidDynamics dynamics) {
    if (dynamics is RapierDynamics) return dynamics;
    throw ArgumentError.value(
      dynamics,
      'dynamics',
      'not the dynamics of a world on RapierPhysics',
    );
  }
}

int _withVectors(
  Vector3 a,
  Vector3 b,
  int Function(Pointer<Double>, Pointer<Double>) call,
) {
  final scratch = _jointScratch;
  scratch[0] = a.x;
  scratch[1] = a.y;
  scratch[2] = a.z;
  scratch[3] = b.x;
  scratch[4] = b.y;
  scratch[5] = b.z;
  return call(scratch, scratch + 3);
}

/// Six doubles every joint call reuses, kept for the isolate's life.
final Pointer<Double> _jointScratch = calloc<Double>(6);
