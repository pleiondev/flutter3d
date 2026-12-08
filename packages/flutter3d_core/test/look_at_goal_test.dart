// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A look shared down a neck and into the eyes, with limits each way.
///
///     dart test test/look_at_goal_test.dart
///
/// A spine of three joints straight up from the hips, a head on top and two
/// eyes in front of it. The chest takes a share of the look, the neck more,
/// the head the rest; each stops at its own limit to the side and up or
/// down; and the eyes turn in to something close.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _chest = 1, _neck = 2, _head = 3, _eyeL = 4, _eyeR = 5;

/// Hips at the origin, chest, neck and head a metre apart up +Y, and the
/// eyes 3 cm either side of the head's middle and 10 cm in front, to +Z.
AnimationPose _rig() => AnimationPose(
  parents: const <int>[-1, 0, 1, 2, 3, 3],
  restTranslations: Float32List.fromList(<double>[
    0, 0, 0, //
    0, 1, 0, // chest
    0, 1, 0, // neck
    0, 1, 0, // head
    0.03, 0, 0.1, // left eye, +X
    -0.03, 0, 0.1, // right eye
  ]),
  restRotations: Float32List.fromList(<double>[
    for (var i = 0; i < 6; i++) ...<double>[0, 0, 0, 1],
  ]),
  restScales: Float32List.fromList(<double>[
    for (var i = 0; i < 6; i++) ...<double>[1, 1, 1],
  ]),
);

/// Which way [joint] faces, as what faced +Z at rest.
Vector3 _facing(AnimationPose pose, int joint) {
  final q = Quaternion.identity();
  pose.modelMatrices()[joint].decompose(Vector3.zero(), q, Vector3.zero());
  return q.asRotationMatrix().transform(Vector3(0, 0, 1));
}

/// The turn about +Y from +Z to [v]'s level part: positive to the left.
double _yawOf(Vector3 v) => math.atan2(v.x, v.z);

double _pitchOf(Vector3 v) => math.atan2(v.y, math.sqrt(v.x * v.x + v.z * v.z));

LookAtGoal _neckLook(Vector3 target, {double limit = 1.5}) => LookAtGoal(
  chain: <LookJoint>[
    LookJoint(_chest, share: 0.25, left: limit, right: limit),
    LookJoint(_neck, share: 0.5, left: limit, right: limit),
    LookJoint(_head, left: limit, right: limit),
  ],
  forward: Vector3(0, 0, 1),
  target: target,
);

void main() {
  test('the chest takes its share, the neck its share, the head the rest', () {
    final pose = _rig();
    _neckLook(Vector3(1000, 3, 0)).apply(pose);
    expect(_yawOf(_facing(pose, _chest)), closeTo(math.pi / 8, 1e-4));
    expect(
      _yawOf(_facing(pose, _neck)),
      closeTo(math.pi / 8 + 3 * math.pi / 16, 1e-3),
      reason: 'half of the three eighths of a turn left to it',
    );
    final face = _facing(pose, _head);
    expect(_yawOf(face), closeTo(math.pi / 2, 1e-3));
    expect(_pitchOf(face), closeTo(0.0, 1e-4));
  });

  test('each stops at its own limit, so a look over the shoulder does', () {
    final pose = _rig();
    // Behind and to the left: more than the three joints may turn together.
    _neckLook(Vector3(1000, 3, -1000), limit: 0.2).apply(pose);
    expect(_yawOf(_facing(pose, _head)), closeTo(0.6, 1e-4));
  });

  test('a look to the right turns right, by its own limit that way', () {
    final pose = _rig();
    LookAtGoal(
      chain: <LookJoint>[const LookJoint(_head, left: 1.0, right: 0.3)],
      forward: Vector3(0, 0, 1),
      target: Vector3(-10, 3, 0),
    ).apply(pose);
    expect(_yawOf(_facing(pose, _head)), closeTo(-0.3, 1e-4));
  });

  test('up and down have limits of their own', () {
    double pitchTo(Vector3 target) {
      final pose = _rig();
      LookAtGoal(
        chain: <LookJoint>[const LookJoint(_head, up: 0.3, down: 0.1)],
        forward: Vector3(0, 0, 1),
        target: target,
      ).apply(pose);
      return _pitchOf(_facing(pose, _head));
    }

    expect(pitchTo(Vector3(0, 3.1, 10)), closeTo(math.atan(0.01), 1e-4));
    expect(pitchTo(Vector3(0, 13, 10)), closeTo(0.3, 1e-4));
    expect(pitchTo(Vector3(0, -7, 10)), closeTo(-0.1, 1e-4));
  });

  test('turning and tipping together face a point up and to the side', () {
    final pose = _rig();
    final target = Vector3(5, 6, 5);
    LookAtGoal(
      chain: <LookJoint>[const LookJoint(_head, up: 1.0)],
      forward: Vector3(0, 0, 1),
      target: target,
    ).apply(pose);
    final want = (target - Vector3(0, 3, 0))..normalize();
    final face = _facing(pose, _head);
    expect((face - want).length, lessThan(1e-4));
  });

  test('the eyes turn in to something close', () {
    final pose = _rig();
    final target = Vector3(0, 3, 0.4);
    LookAtGoal(
      eyes: const <LookJoint>[LookJoint(_eyeL), LookJoint(_eyeR)],
      forward: Vector3(0, 0, 1),
      target: target,
    ).apply(pose);
    final left = _facing(pose, _eyeL), right = _facing(pose, _eyeR);
    expect(left.x, lessThan(0.0), reason: 'the left eye turns right');
    expect(right.x, greaterThan(0.0), reason: 'the right eye turns left');
    final fromLeft = (target - Vector3(0.03, 3, 0.1))..normalize();
    expect((left - fromLeft).length, lessThan(1e-4));
  });

  test('the eyes finish what the neck could not', () {
    final pose = _rig();
    LookAtGoal(
      chain: <LookJoint>[const LookJoint(_head, left: 0.3, right: 0.3)],
      eyes: const <LookJoint>[
        LookJoint(_eyeL, left: 0.4, right: 0.4),
        LookJoint(_eyeR, left: 0.4, right: 0.4),
      ],
      forward: Vector3(0, 0, 1),
      target: Vector3(1000, 3, 1000),
    ).apply(pose);
    expect(_yawOf(_facing(pose, _head)), closeTo(0.3, 1e-4));
    expect(_yawOf(_facing(pose, _eyeL)), closeTo(0.7, 1e-3));
  });

  test('at half weight half the turn, and faded in on the steps', () {
    final pose = _rig();
    LookAtGoal(
      chain: <LookJoint>[const LookJoint(_head, left: 2.0)],
      forward: Vector3(0, 0, 1),
      target: Vector3(1000, 3, 0),
      weight: 0.5,
    ).apply(pose);
    expect(_yawOf(_facing(pose, _head)), closeTo(math.pi / 4, 1e-3));

    final faded = _rig();
    final look = LookAtGoal(
      chain: <LookJoint>[const LookJoint(_head, left: 2.0)],
      forward: Vector3(0, 0, 1),
      target: Vector3(1000, 3, 0),
      weight: 0.0,
    )..fadeTo(1.0, fade: const Duration(seconds: 1));
    look
      ..step(0.25)
      ..apply(faded);
    expect(_yawOf(_facing(faded, _head)), closeTo(math.pi / 8, 1e-3));
  });

  test('at weight nought it moves nothing', () {
    final pose = _rig();
    final before = pose.rotations.toList();
    (_neckLook(Vector3(1000, 3, 0))..weight = 0.0).apply(pose);
    expect(pose.rotations.toList(), before);
  });

  test('a snapshot keeps what it looks at', () {
    final look = _neckLook(Vector3(1, 2, 3));
    final saved = look.save();
    look.target.setValues(-4, -5, -6);
    look.restore(saved);
    expect(look.target, Vector3(1, 2, 3));
  });

  test('it turns something', () {
    expect(() => LookAtGoal(forward: Vector3(0, 0, 1)), throwsArgumentError);
  });
}
