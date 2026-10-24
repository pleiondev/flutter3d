part of 'animation_goals.dart';

/// One joint a [LookAtGoal] turns, the share of the look it takes and how
/// far it may turn each way, radians from where the graph had it.
///
/// Left and right are the character's own, for a face to `forward` with
/// its head to `up`: for a face to +Z and up +Y, left is +X.
final class LookJoint {
  /// [joint], taking [share] of what is left of the look when its turn
  /// comes, at most [left], [right], [up] and [down].
  const LookJoint(
    this.joint, {
    this.share = 1.0,
    this.left = 1.0,
    this.right = 1.0,
    this.up = 0.5,
    this.down = 0.5,
  }) : assert(left >= 0.0 && right >= 0.0 && up >= 0.0 && down >= 0.0);

  /// Index of the joint, in the skeleton's joint list.
  final int joint;

  /// How much of the yaw and pitch still wanted this joint takes, nought to
  /// one; the last of a chain usually takes the rest.
  final double share;

  /// The most it turns to its left, and to its right, radians.
  final double left, right;

  /// The most it tips up, and down, radians.
  final double up, down;
}

/// A look shared down a neck and into the eyes: the chest turning a little,
/// the neck more, the head the rest, and the eyes finding what the head
/// could not reach — a look-at constraint, laid on the graph's pose as one
/// of its goals.
///
/// **Yaw and pitch, each with its own limits.** The turn the head still
/// needs is taken apart into a turn about [up] and a tip up or down, and
/// each joint of [chain] in order takes its [LookJoint.share] of both,
/// clamped to its own limits each way — so a neck turns further to the side
/// than it nods, and a look over the shoulder stops where a neck would. The
/// head is the chain's last joint, the one whose face [forward] says.
///
/// **Then the eyes**, each turned from where it stands to face [target]
/// within its own limits, as far as the chain left to do; a pair looking at
/// something near turns in.
///
/// [LookGoal] turns one joint by the shortest arc and one limit; this one
/// spreads the look and limits it by direction. On the graph's steps, with
/// [AnimationGoal.fadeTo] moving its weight, and by the same portable
/// arithmetic, so a look is the same on every replay.
final class LookAtGoal extends AnimationGoal {
  /// A look turning [chain] in order, then [eyes], so that what faced
  /// [forward] at rest, normalised here, faces [target] (the origin when
  /// null), with yaw about [up] (+Y when null).
  ///
  /// Throws an [ArgumentError] when both [chain] and [eyes] are empty.
  LookAtGoal({
    List<LookJoint> chain = const <LookJoint>[],
    List<LookJoint> eyes = const <LookJoint>[],
    required Vector3 forward,
    Vector3? up,
    Vector3? target,
    super.weight,
  }) : chain = List<LookJoint>.unmodifiable(chain),
       eyes = List<LookJoint>.unmodifiable(eyes),
       forward = forward.normalized(),
       up = (up ?? Vector3(0.0, 1.0, 0.0)).normalized(),
       target = target ?? Vector3.zero() {
    if (chain.isEmpty && eyes.isEmpty) {
      throw ArgumentError('A look-at turns a chain, eyes or both: none given.');
    }
  }

  /// The joints that share the look, in order: chest, neck, head.
  final List<LookJoint> chain;

  /// The joints turned last, each on its own to face [target].
  final List<LookJoint> eyes;

  /// The way the head and the eyes face at rest, in the pose's space.
  final Vector3 forward;

  /// What yaw turns about, in the pose's space.
  final Vector3 up;

  /// What it looks at, in the pose's space; moved by the game in place.
  final Vector3 target;

  /// [forward] in each facing joint's own frame, from the pose's rest.
  final Map<int, Vector3> _facings = <int, Vector3>{};
  List<Matrix4>? _rest;
  final Matrix4 _world = Matrix4.identity();

  @override
  Map<String, Object?> _saveInputs() => <String, Object?>{
    'lookAt': _xyz(target),
  };

  @override
  void _restoreInputs(Map<String, Object?> from) {
    _readXyz(from['lookAt'], target);
  }

  @override
  void apply(AnimationPose pose) {
    if (weight <= 0.0) return;
    if (chain.isNotEmpty) {
      final head = chain.last.joint;
      for (final link in chain) {
        _share(pose, link, head);
      }
    }
    for (final eye in eyes) {
      _share(pose, eye, eye.joint);
    }
  }

  /// Turns [link]'s joint by its share of what [facer] still needs to face
  /// [target], within its limits.
  void _share(AnimationPose pose, LookJoint link, int facer) {
    final facing = _facings[facer] ??= _turn(
      _rotationOf(
        (_rest ??= pose.restCopy().modelMatrices())[facer],
      ).conjugated(),
      forward,
    );
    final world = pose.modelMatrixOf(facer, _world);
    final f = _turn(_rotationOf(world), facing);
    final wanted = target - world.getTranslation();
    if (wanted.length2 < 1e-12) return;
    final flat = f - up * f.dot(up);
    final flatWanted = wanted - up * wanted.dot(up);
    final yaw = flat.length2 < 1e-12 || flatWanted.length2 < 1e-12
        ? 0.0
        : Portable.atan2(flat.cross(flatWanted).dot(up), flat.dot(flatWanted));
    final pitch =
        Portable.atan2(wanted.dot(up), flatWanted.length) -
        Portable.atan2(f.dot(up), flat.length);
    final y = (yaw * link.share).clamp(-link.right, link.left) * weight;
    final p = (pitch * link.share).clamp(-link.down, link.up) * weight;
    if (y == 0.0 && p == 0.0) return;
    var delta = _axisAngle(up, y);
    if (p != 0.0 && flat.length2 >= 1e-12) {
      // Tipped about the level axis square to the face once it has turned:
      // a positive turn about face × up lifts the face.
      final axis = _turn(delta, flat).cross(up)..normalize();
      delta = (_axisAngle(axis, p) * delta)..normalize();
    }
    _turnJointWorld(pose, link.joint, delta, _world);
  }
}

/// A turn of [radians] about unit [axis], by the portable sine and cosine.
Quaternion _axisAngle(Vector3 axis, double radians) {
  final s = Portable.sin(radians * 0.5);
  return Quaternion(
    axis.x * s,
    axis.y * s,
    axis.z * s,
    Portable.cos(radians * 0.5),
  );
}

