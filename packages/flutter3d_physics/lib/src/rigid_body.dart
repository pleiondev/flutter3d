/// Something the world pushes around.
///
/// ## No rotation unless asked for, and that is not a shortcut
///
/// Stage one of the specification's two was mass, gravity, impulses, being
/// pushed, and coming to rest, with no orientation at all. Its consequence is
/// what keeps it tractable: **a box that never rotates stays axis-aligned.**
/// Contact between two of them is then exact and cheap — the overlap on each
/// axis, and the normal is the axis of least overlap — where the general case
/// needs a separating-axis search and a manifold with several points.
///
/// Stage two starts here, and it starts switched off. Every body now has an
/// [RigidBody.orientation], an [RigidBody.angularVelocity] and an inertia
/// tensor, but only a body built with `canRotate: true` turns; the rest have
/// an inverse inertia of zero, which is what "cannot be turned" means to the
/// arithmetic, and step exactly as they did. **Off by default because every
/// crate in every shipped level was tuned against bodies that do not tip**,
/// and a platformer's crate tumbling off the ledge it was placed on is a
/// broken level rather than a better simulation.
///
/// **What a turning body does not do yet: collide as a turned shape.** Its
/// collider is still the axis-aligned one, and no contact turns it — torque
/// comes from [RigidBody.applyImpulse] at a point, [RigidBody.applyTorque]
/// and [RigidBody.applyTorqueImpulse], and nothing else. Contacts that tip a
/// crate are the next piece of the same work, and until they land a spinning
/// box is drawn turning inside a collision box that is not.
///
/// ## It lives in the collision world everything else lives in
///
/// A rigid body's collider is [ColliderKind.kinematic] as far as the collision
/// world is concerned, because from that world's point of view the only
/// questions are "does it move" and "does it block", and the answer to both is
/// yes. That is what makes the character controller ride a floating crate and a
/// door refuse to close on one without a line of new code anywhere.
library;

import 'dart:math' as math;

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:vector_math/vector_math.dart';

import 'collider.dart';
import 'collision_shape.dart';
import 'collision_world.dart';
import 'combine_rule.dart';
import 'inertia.dart';
import 'snapshot.dart';

/// A body with mass that a `RigidDynamics` pushes around, registered in
/// its [CollisionWorld] as a kinematic [collider].
final class RigidBody {
  /// A body of [shape] at [position] in [world], registered there as a
  /// kinematic collider on [layer] (bit zero by default).
  ///
  /// [mass] is in kilograms, one by default; zero or less makes it
  /// immovable. Restitution and friction come from [material] where not
  /// given, else nought and `MaterialCatalog.defaultFriction`. It does not
  /// turn unless [canRotate], and is driven rather than pushed while
  /// [isKinematic].
  RigidBody({
    required CollisionWorld world,
    required CollisionShape shape,
    required Vector3 position,
    this.mass = 1.0,
    double? restitution,
    double? friction,
    PhysicalMaterial? material,
    this.canRotate = false,
    Quaternion? orientation,
    this.angularDamping = 0.0,
    int layer = 1 << 0,
    int mask = Layers.all,
    Object? userData,
    bool kinematic = false,
    this.frictionCombine,
    this.restitutionCombine,
  }) : restitution =
           restitution ?? material?.mechanical?.restitution?.value ?? 0.0,
       friction =
           friction ??
           material?.mechanical?.friction?.value ??
           MaterialCatalog.defaultFriction,
       _inverseMass = mass <= 0.0 ? 0.0 : 1.0 / mass,
       // The parameter is public, the field behind a setter with a rule.
       // ignore: prefer_initializing_formals
       _kinematic = kinematic,
       inertiaLocal = inertiaFor(shape, mass),
       inverseInertiaLocal = _inverted(
         inertiaFor(shape, mass),
         canRotate && mass > 0.0,
       ) {
    if (orientation != null) _setUnit(orientation);
    refreshInertia();
    _collider = world.add(
      Collider(
        shape: shape,
        position: position,
        kind: ColliderKind.kinematic,
        layer: layer,
        mask: mask,
        userData: userData,
        material: material,
      ),
    );
  }

  late final Collider _collider;

  /// This body's entry in the collision world, which owns its position.
  ///
  /// One place a position lives, rather than a copy here kept in step with a
  /// copy there. Two copies of where something is are two answers to the
  /// question, and the disagreement shows up as a crate drawn beside the hole
  /// it is actually in.
  Collider get collider => _collider;

  /// Where the body's centre is, as a copy the caller owns.
  ///
  /// Writing into it moves nothing: the position lives on [collider], whose
  /// `position` field is the live one, and a body is moved through
  /// `collider.moveTo` (or written there directly by whoever owns the step),
  /// so the broadphase hears about it.
  Vector3 get position => collider.position.clone();

  /// The body's velocity, in metres per second. Zeroed by [sleep].
  final Vector3 velocity = Vector3.zero();

  /// Kilograms. Zero or less means immovable — infinite mass, which is what a
  /// crate bolted to the floor is.
  final double mass;

  /// 1/mass, or zero for immovable — and zero while [isKinematic], which is how
  /// a driven body's infinite mass reaches the solver. Kept because every
  /// line of the solver wants it and none of them wants the division.
  double get inverseMass => _kinematic ? 0.0 : _inverseMass;
  final double _inverseMass;

  /// Whether the body is driven rather than pushed: it moves at the
  /// [velocity] and turns at the [angularVelocity] a game gives it, and
  /// nothing else moves it — no gravity, force, impulse or contact — while it
  /// pushes what it meets as something of infinite mass does. A door, a
  /// lift, a ragdoll held in an animated pose.
  ///
  /// **Switched at any time, with a stated rule for the velocity.** Made
  /// kinematic, the body stops: both velocities are zeroed and any push
  /// gathered for the next step is dropped, so a ragdoll frozen stays where
  /// it was frozen until its game drives it. Released, it keeps the
  /// velocity it was being driven at — a body thrown from an animation flies
  /// on as it was moving — its spin too where it [canRotate]. Either way it
  /// is woken. A body of no [mass] is immovable whichever this is.
  ///
  /// Kept in [save] as an optional field, written only while true, so the
  /// save of a body that never switched is what it always was.
  bool get isKinematic => _kinematic;
  set isKinematic(bool value) {
    if (value == _kinematic) return;
    _kinematic = value;
    if (value) {
      velocity.setZero();
      angularVelocity.setZero();
      _force.setZero();
      _torque.setZero();
      _pending = false;
    } else if (!rotates) {
      angularVelocity.setZero();
    }
    wake();
  }

  bool _kinematic;

  /// How much of the approach speed comes back. Zero is a crate, which is what
  /// most things are; the material's (`Collider.material`) when the body was
  /// made with one and no number of its own.
  double restitution;

  /// Coulomb friction, roughly. One is grippy, zero is ice. A unitless
  /// coefficient: the tangential impulse it allows over the normal one. The
  /// engine's one μ, not a static and a kinetic (docs/CONTRACTS.md); the
  /// material's (`MechanicalProperties.friction`) when the body was made
  /// with one and no number of its own, [MaterialCatalog.defaultFriction]
  /// otherwise.
  double friction;

  /// How a contact of this body combines its [friction] with the other
  /// side's, or null for none of its own: the other side's rule then, and
  /// with neither the geometric mean against another body — the number
  /// alone against the level — as it always was. [CombineRule] says how two
  /// rules are decided between. Against a collider of no body the other
  /// side's number is its material's, else `MaterialCatalog.defaultFriction`.
  CombineRule? frictionCombine;

  /// How a contact of this body combines its [restitution] with the other
  /// side's, or null for none of its own: the larger against another body,
  /// the number alone against the level, as it always was, unless the other
  /// side names one. Against a collider of no body the other side's number
  /// is its material's, else nought.
  CombineRule? restitutionCombine;

  /// Whether anything may turn this body. Fixed at construction, because the
  /// inverse tensor below is.
  final bool canRotate;

  /// Whether it actually turns: allowed to, and movable at all.
  bool get rotates => canRotate && isMovable;

  /// How the body is turned, from its own axes into the world's.
  ///
  /// In the convention of `asRotationMatrix` and `Matrix4.compose`, which is
  /// what a renderer draws with. `Quaternion.rotated` applies the inverse
  /// turn, `q* v q`, and is the wrong way to carry a point out of this body.
  ///
  /// For a body that does not [rotates], whatever it was built or set with,
  /// and nothing a step does changes it. **A copy the caller owns; assign
  /// to turn the body:** the setter normalises and refreshes
  /// [inverseInertiaOriented], which an edit in place could not.
  Quaternion get orientation => _orientation.clone();
  set orientation(Quaternion value) {
    _setUnit(value);
    refreshInertia();
  }

  final Quaternion _orientation = Quaternion.identity();

  /// Radians per second about each world axis. Zero, always, for a body that
  /// does not [rotates].
  final Vector3 angularVelocity = Vector3.zero();

  /// Per second, the fraction of spin taken away, as `1 / (1 + dt · this)`.
  ///
  /// **Zero by default, because a free body keeping its spin is the right
  /// answer** and a damping that hides a solver bug is not one. It is here
  /// for the game that wants a thrown object to settle sooner than friction
  /// alone would make it. Rational rather than `exp(-dt · this)`, which is
  /// the same to first order and asks the machine nothing.
  double angularDamping;

  /// The principal moments of inertia in the body's own axes — see
  /// `inertia.dart` for why three numbers are the whole tensor.
  ///
  /// The shape's real answer whether or not the body may turn; it is
  /// [inverseInertiaLocal] that says whether it does.
  final Vector3 inertiaLocal;

  /// One over each of [inertiaLocal], or zero for a body that does not
  /// [rotates] — infinite inertia, which is the whole of how "does not turn"
  /// reaches the arithmetic.
  final Vector3 inverseInertiaLocal;

  /// The inverse tensor turned by the body's orientation, in the physics
  /// frame relative to the floating origin (not world space, which is
  /// doubles): `R · diag(inverseInertiaLocal) · Rᵀ`.
  ///
  /// What a solver multiplies a torque by. Refreshed whenever [orientation] is
  /// assigned, restored or stepped, rather than computed per use: a contact
  /// solver asks for it twenty times a step for every pair. Symmetric, so
  /// reading it by rows or by columns is the same.
  final Matrix3 inverseInertiaOriented = Matrix3.zero();

  /// [inverseInertiaOriented] at full precision, which is what the arithmetic
  /// reads. The matrix above is for a caller; `vector_math` stores it in
  /// single precision.
  _Symmetric _inverseWorld = _Symmetric.zero;

  /// Brings [inverseInertiaOriented] up to date with [orientation].
  ///
  /// Called by the setter, by [restore] and by the step. A caller that turned
  /// the quaternion in place rather than assigning it calls this.
  void refreshInertia() {
    _inverseWorld = _Symmetric.turned(_orientation, inverseInertiaLocal);
    final m = _inverseWorld;
    inverseInertiaOriented.setValues(
      m.xx,
      m.xy,
      m.xz,
      m.xy,
      m.yy,
      m.yz,
      m.xz,
      m.yz,
      m.zz,
    );
  }

  void _setUnit(Quaternion value) {
    final length = value.length;
    // A zero quaternion turns nothing into nothing; the identity is the only
    // honest reading of "no rotation was given".
    if (length == 0.0 || !length.isFinite) {
      _orientation.setValues(0.0, 0.0, 0.0, 1.0);
      return;
    }
    _orientation.setValues(
      value.x / length,
      value.y / length,
      value.z / length,
      value.w / length,
    );
  }

  static Vector3 _inverted(Vector3 inertia, bool turns) => turns
      ? Vector3(
          inertia.x > 0.0 ? 1.0 / inertia.x : 0.0,
          inertia.y > 0.0 ? 1.0 / inertia.y : 0.0,
          inertia.z > 0.0 ? 1.0 / inertia.z : 0.0,
        )
      : Vector3.zero();

  /// Whether the solver may skip this body.
  ///
  /// A stack of ten crates that has settled costs nothing to leave alone, and
  /// leaving it alone is also what stops the bottom one from being jittered
  /// out of the pile by the accumulated error of nine contacts being solved
  /// sixty times a second for ever.
  bool get isAsleep => _asleep;
  bool _asleep = false;

  /// Seconds spent below the sleep threshold.
  double _still = 0.0;

  /// Whether anything can move it: its mass is positive and it is not
  /// [isKinematic]. An immovable body ignores impulses and is never woken.
  bool get isMovable => inverseMass > 0.0;

  /// Wakes it, and resets the clock that would put it back to sleep.
  void wake() {
    _asleep = false;
    _still = 0.0;
  }

  /// Puts it to sleep now, stopping it dead: both velocities zeroed and
  /// the stillness clock reset.
  void sleep() {
    _asleep = true;
    _still = 0.0;
    velocity.setZero();
    angularVelocity.setZero();
  }

  /// Changes the velocity by an impulse, in newton-seconds.
  ///
  /// The one thing a game does to a body directly: an explosion, a jump pad,
  /// a bullet. Mass is applied here so a caller says how hard rather than how
  /// fast, which is the difference between a rocket that throws a crate and a
  /// rocket that throws a crate and a mountain equally.
  ///
  /// Delivered [at] a point in world space rather than through the centre,
  /// it changes the velocity the same — where it lands does not change how
  /// far the centre is thrown — and adds the spin of `r × impulse`, with `r`
  /// from the centre to the point. A body that does not [rotates] takes the
  /// first half only, which is what infinite inertia means. [at] is read,
  /// never kept.
  void applyImpulse(Vector3 impulse, {Vector3? at}) {
    if (!isMovable) return;
    wake();
    velocity.addScaled(impulse, inverseMass);
    if (at == null || !rotates) return;
    final centre = collider.position;
    final rx = at.x - centre.x;
    final ry = at.y - centre.y;
    final rz = at.z - centre.z;
    _spin(
      ry * impulse.z - rz * impulse.y,
      rz * impulse.x - rx * impulse.z,
      rx * impulse.y - ry * impulse.x,
    );
  }

  /// Pushes the body with [force], in newtons through its centre, for the
  /// next step: forces applied between two steps add up, and the step takes
  /// them as `force · dt` of impulse and forgets them, so a steady push is
  /// applied again before every step. Nothing, for an immovable body.
  ///
  /// The body's own laws, the ones that depend on where it is and how it
  /// moves (a spring, drag, a planet's pull), are a `BodyForce` on the
  /// dynamics instead, which the step asks every time it needs them. A
  /// push applied and then saved before a step is not in the save.
  void applyForce(Vector3 force) {
    if (!isMovable) return;
    wake();
    _force.add(force);
    _pending = true;
  }

  /// Turns the body with [torque], in newton-metres about world axes, for
  /// the next step, as [applyForce] pushes it. Nothing, for a body that does
  /// not [rotates].
  void applyTorque(Vector3 torque) {
    if (!rotates) return;
    wake();
    _torque.add(torque);
    _pending = true;
  }

  final Vector3 _force = Vector3.zero();
  final Vector3 _torque = Vector3.zero();
  bool _pending = false;

  /// Changes the spin by an angular impulse, in newton-metre-seconds about
  /// world axes. Nothing, for a body that does not [rotates].
  void applyTorqueImpulse(Vector3 impulse) {
    if (!rotates) return;
    wake();
    _spin(impulse.x, impulse.y, impulse.z);
  }

  void _spin(double x, double y, double z) {
    final _Triple(x: wx, y: wy, z: wz) = _inverseWorld.times(x, y, z);
    angularVelocity.setValues(
      angularVelocity.x + wx,
      angularVelocity.y + wy,
      angularVelocity.z + wz,
    );
  }

  /// Everything a snapshot has to carry.
  ///
  /// **The orientation and spin only for a body that can turn.** One that
  /// cannot has no spin and an orientation no step changes, and writing them
  /// anyway would change the digest of every saved level that holds a crate —
  /// the simulation's run digests fold these maps in — for no information.
  ///
  /// **[isKinematic] only while it is**, for the same reason: a save of a body
  /// that never switched is what it always was.
  Map<String, Object?> save() => <String, Object?>{
    'at': <double>[position.x, position.y, position.z],
    'velocity': <double>[velocity.x, velocity.y, velocity.z],
    'asleep': _asleep,
    'still': _still,
    if (_kinematic) 'kinematic': true,
    if (canRotate) ...<String, Object?>{
      'orientation': <double>[
        _orientation.x,
        _orientation.y,
        _orientation.z,
        _orientation.w,
      ],
      'spin': <double>[angularVelocity.x, angularVelocity.y, angularVelocity.z],
    },
  };

  /// Puts back what [save] wrote in [from], moving the collider with it.
  ///
  /// Throws nothing: a missing or malformed vector leaves that vector as it
  /// was, and a missing stillness clock starts at nought. For a body that
  /// [canRotate], a missing orientation and spin mean the identity and no
  /// spin, and an unreadable one leaves the body as it is. A missing
  /// `kinematic` means a body pushed as any other; it is put back as it was
  /// saved, without the rule the setter applies, since the save holds the
  /// velocities too.
  void restore(Map<String, Object?> from) {
    _kinematic = from['kinematic'] == true;
    if (_kinematic) {
      _force.setZero();
      _torque.setZero();
      _pending = false;
    }
    readVector(from['at'], collider.position);
    readVector(from['velocity'], velocity);
    collider.refreshBounds();
    collider.clearDelta();
    _asleep = from['asleep'] == true;
    _still = (from['still'] as num?)?.toDouble() ?? 0.0;

    // A body that cannot turn wrote neither key, and nothing a step does moves
    // its orientation, so there is nothing to put back.
    if (!canRotate) return;

    // **Absent is not the same as unreadable.** A snapshot without the keys
    // was written for a body that did not turn, and what it says is "the
    // identity and no spin" — so that is what is restored, rather than
    // whatever this body happens to be doing. A key that is there and cannot
    // be read leaves the body as it is, as `readVector` does.
    if (from.containsKey('orientation')) {
      readQuaternion(from['orientation'], _orientation);
    } else {
      _orientation.setValues(0.0, 0.0, 0.0, 1.0);
    }
    if (from.containsKey('spin')) {
      readVector(from['spin'], angularVelocity);
    } else {
      angularVelocity.setZero();
    }
    refreshInertia();
  }
}

/// A symmetric 3×3 matrix, in doubles: the six numbers that are not mirrors.
///
/// What an inertia tensor is once it has been turned into world axes. Doubles
/// rather than `vector_math`'s `Matrix3`, which stores single precision — a
/// tensor rounded to seven digits between every use is a body whose angular
/// momentum leaks out through the rounding.
final class _Symmetric {
  const _Symmetric(this.xx, this.yy, this.zz, this.xy, this.xz, this.yz);

  /// `R · diag(d) · Rᵀ`, with `R` the rotation of the unit quaternion [q].
  factory _Symmetric.turned(Quaternion q, Vector3 d) {
    final x = q.x, y = q.y, z = q.z, w = q.w;
    final r00 = 1.0 - 2.0 * (y * y + z * z);
    final r01 = 2.0 * (x * y - z * w);
    final r02 = 2.0 * (x * z + y * w);
    final r10 = 2.0 * (x * y + z * w);
    final r11 = 1.0 - 2.0 * (x * x + z * z);
    final r12 = 2.0 * (y * z - x * w);
    final r20 = 2.0 * (x * z - y * w);
    final r21 = 2.0 * (y * z + x * w);
    final r22 = 1.0 - 2.0 * (x * x + y * y);
    final dx = d.x, dy = d.y, dz = d.z;
    return _Symmetric(
      r00 * r00 * dx + r01 * r01 * dy + r02 * r02 * dz,
      r10 * r10 * dx + r11 * r11 * dy + r12 * r12 * dz,
      r20 * r20 * dx + r21 * r21 * dy + r22 * r22 * dz,
      r00 * r10 * dx + r01 * r11 * dy + r02 * r12 * dz,
      r00 * r20 * dx + r01 * r21 * dy + r02 * r22 * dz,
      r10 * r20 * dx + r11 * r21 * dy + r12 * r22 * dz,
    );
  }

  static const _Symmetric zero = _Symmetric(0.0, 0.0, 0.0, 0.0, 0.0, 0.0);

  final double xx, yy, zz, xy, xz, yz;

  _Triple times(double x, double y, double z) => _Triple(
    xx * x + xy * y + xz * z,
    xy * x + yy * y + yz * z,
    xz * x + yz * y + zz * z,
  );
}

/// What [_Symmetric.times] hands back: a vector in world axes, x y z in the
/// units of the product (radians per second, or newton-metre-seconds).
final class _Triple {
  const _Triple(this.x, this.y, this.z);

  final double x, y, z;
}

/// The pushes a game gathered on a [RigidBody], for a backend whose engine
/// steps the bodies itself (`package:flutter3d_physics/backend.dart`): it
/// takes them before it hands the engine the velocities, so a body pushed
/// with [RigidBody.applyForce] moves on every backend as on the reference.
extension RigidBodyPushes on RigidBody {
  /// The pushes [RigidBody.applyForce] and [RigidBody.applyTorque] gathered
  /// since the last step, taken into the velocities over a step of [dt]
  /// seconds and forgotten, as the reference's step takes them. Whether
  /// there were any. Called once a step, before the step, not by a game.
  bool drainPushes(double dt) => drainForces(dt);
}

/// The integrator's own steps on a [RigidBody], which the dynamics call
/// once a step and a game never does: the package's own, left out of
/// `flutter3d_physics.dart`. A frozen integrator step would freeze the
/// integrator, which CONTRACTS says is first order and may improve.
extension RigidBodyIntegration on RigidBody {
  /// Takes the pushes [applyForce] and [applyTorque] gathered since the last
  /// step into the velocities, over a step of [dt] seconds, and forgets them.
  /// Whether there were any. Called by the dynamics at the start of a step,
  /// not by a game.
  bool drainForces(double dt) {
    if (!_pending) return false;
    _pending = false;
    velocity.addScaled(_force, inverseMass * dt);
    if (rotates) _spin(_torque.x * dt, _torque.y * dt, _torque.z * dt);
    _force.setZero();
    _torque.setZero();
    return true;
  }

  /// Turns the body through one step of its spin. Called by `Dynamics`, not
  /// by a game.
  ///
  /// ## Angular momentum is what is kept, not angular velocity
  ///
  /// A free body's momentum `L = I·ω` is constant in the world; its velocity
  /// is not, because `I` turns with the body. A rod spun about a tilted axis
  /// wobbles, and that wobble is `ω` changing while `L` does not. So the step
  /// is: take `L` with the old orientation, turn the body by `ω`, and read `ω`
  /// back out of `L` with the new one. That *is* the gyroscopic term of
  /// Euler's equations, taken implicitly — written out explicitly as
  /// `ω × Iω` it is the part of a rigid body integrator that blows up first,
  /// and here there is nothing to blow up: `L` is carried through unchanged.
  ///
  /// The turn itself is `q += ½·dt·(ω ⊗ q)` and a normalisation — first
  /// order, and correct to that order for any `ω` because the
  /// normalisation is what keeps `q` a rotation. The cost of first order is
  /// a slow drift in rotational energy for a body spun off its principal
  /// axes; `rotation_test.dart` measures it, and a body spun about one of
  /// them keeps both exactly.
  void integrateOrientation(double dt) {
    if (!rotates) return;
    final wx = angularVelocity.x;
    final wy = angularVelocity.y;
    final wz = angularVelocity.z;
    if (wx == 0.0 && wy == 0.0 && wz == 0.0) return;

    final _Triple(x: lx, y: ly, z: lz) = _Symmetric.turned(
      _orientation,
      inertiaLocal,
    ).times(wx, wy, wz);

    _turnThrough(dt, wx, wy, wz);

    final keep = 1.0 / (1.0 + dt * angularDamping);
    final _Triple(x: ox, y: oy, z: oz) = _inverseWorld.times(lx, ly, lz);
    angularVelocity.setValues(ox * keep, oy * keep, oz * keep);
  }

  /// `q += ½·dt·(ω ⊗ q)` and a normalisation, for a spin of ([wx], [wy],
  /// [wz]) radians per second, with [inverseInertiaOriented] brought along.
  void _turnThrough(double dt, double wx, double wy, double wz) {
    final x = _orientation.x;
    final y = _orientation.y;
    final z = _orientation.z;
    final s = _orientation.w;
    final h = 0.5 * dt;
    final nx = x + h * (s * wx + wy * z - wz * y);
    final ny = y + h * (s * wy + wz * x - wx * z);
    final nz = z + h * (s * wz + wx * y - wy * x);
    final ns = s - h * (wx * x + wy * y + wz * z);
    final length = math.sqrt(nx * nx + ny * ny + nz * nz + ns * ns);
    _orientation.setValues(nx / length, ny / length, nz / length, ns / length);
    refreshInertia();
  }

  /// Carries a [isKinematic] body through one step at its velocity, and turns
  /// it at its spin where it [canRotate]: all that moves a driven body.
  /// Into [moved], how far it went. Called by `Dynamics`, not by a game.
  void carry(double dt, Vector3 moved) {
    moved
      ..setFrom(velocity)
      ..scale(dt);
    if (moved.x != 0.0 || moved.y != 0.0 || moved.z != 0.0) {
      collider.moveTo(collider.position + moved);
    }
    if (!canRotate) return;
    final wx = angularVelocity.x;
    final wy = angularVelocity.y;
    final wz = angularVelocity.z;
    if (wx == 0.0 && wy == 0.0 && wz == 0.0) return;
    _turnThrough(dt, wx, wy, wz);
  }

  /// Advances the sleep clock. Called by the world, not by a game.
  ///
  /// Spin counts as moving, in radians per second against the same number:
  /// a body turning on the spot is not at rest, and putting it to sleep would
  /// stop it dead.
  void updateSleep(double dt, double speedThreshold, double after) {
    if (_asleep) return;
    final threshold = speedThreshold * speedThreshold;
    if (velocity.length2 > threshold || angularVelocity.length2 > threshold) {
      _still = 0.0;
      return;
    }
    _still += dt;
    if (_still >= after) sleep();
  }
}
