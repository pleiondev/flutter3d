/// Hair, tails and cloth strips that swing after the body that carries
/// them: spring chains laid on a graph's pose as goals.
///
///     dart test test/spring_bone_goal_test.dart
///
/// A head with a ponytail of three bones sticking straight back from it.
/// Still and weightless the tail stays where the clip has it; gravity bends
/// it down without stretching a bone; a head that moves leaves it behind
/// and it swings back and settles; a ball under it keeps it out; and a run
/// saved and restored halfway swings on exactly as the one that never
/// stopped.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1.0 / 60.0;
const int _head = 1, _tip = 5;

/// A root, a head 1.5 m up, and a ponytail from the back of it: a hair root
/// 0.1 m behind the head, then three bones of 0.2 m straight back along -Z.
AnimationPose _rig() => AnimationPose(
  parents: const <int>[-1, 0, 1, 2, 3, 4],
  restTranslations: Float32List.fromList(<double>[
    0, 0, 0, //
    0, 1.5, 0, // head
    0, 0, -0.1, // hair root
    0, 0, -0.2, //
    0, 0, -0.2, //
    0, 0, -0.2, // tip
  ]),
  restRotations: Float32List.fromList(<double>[
    for (var i = 0; i < 6; i++) ...<double>[0, 0, 0, 1],
  ]),
  restScales: Float32List.fromList(<double>[
    for (var i = 0; i < 6; i++) ...<double>[1, 1, 1],
  ]),
);

SpringBoneGoal _tail({
  double stiffness = 1.0,
  double gravity = 0.0,
  double drag = 0.4,
  double hitRadius = 0.0,
  List<SpringCollider> colliders = const <SpringCollider>[],
}) => SpringBoneGoal(
  joints: <SpringJoint>[
    for (final joint in <int>[2, 3, 4, _tip])
      SpringJoint(
        joint,
        stiffness: stiffness,
        gravityPower: gravity,
        drag: drag,
        hitRadius: hitRadius,
      ),
  ],
  colliders: colliders,
);

/// A graph that holds the rig still, so whatever moves is the goal's.
AnimationGraph _still(AnimationPose pose) => AnimationGraph(
  machine: AnimationStateMachine(
    parameters: AnimationParameterSchema(const <AnimationParameter>[]),
    entry: 'still',
    states: const <AnimationState>[
      AnimationState(name: 'still', clip: 'still'),
    ],
    transitions: const <AnimationTransition>[],
  ),
  clips: <AnimationClip>[
    AnimationClip(
      name: 'still',
      tracks: <AnimationTrack>[
        AnimationTrack(
          nodeIndex: 0,
          path: AnimationPath.translation,
          interpolation: AnimationInterpolation.linear,
          times: Float32List.fromList(<double>[0.0, 1.0]),
          values: Float32List.fromList(<double>[0, 0, 0, 0, 0, 0]),
          componentCount: 3,
        ),
      ],
    ),
  ],
  pose: pose,
);

Vector3 _at(AnimationPose pose, int joint) =>
    pose.modelMatrices()[joint].getTranslation();

/// Each bone's length, hair root to tip.
List<double> _lengths(AnimationPose pose) => <double>[
  for (var j = 2; j < _tip; j++) (_at(pose, j + 1) - _at(pose, j)).length,
];

void main() {
  test('still and weightless, the tail stays where the clip has it', () {
    final graph = _still(_rig());
    graph.goals.add(_tail());
    final before = _at(graph.pose, _tip);
    for (var i = 0; i < 120; i++) {
      graph.evaluate(_dt);
    }
    final after = _at(graph.pose, _tip);
    expect((after - before).length, lessThan(1e-5));
  });

  test('gravity bends the tail down and stretches no bone', () {
    final graph = _still(_rig());
    graph.goals.add(_tail(stiffness: 0.5, gravity: 2.0));
    final lengths = _lengths(graph.pose);
    for (var i = 0; i < 180; i++) {
      graph.evaluate(_dt);
    }
    final tip = _at(graph.pose, _tip);
    expect(tip.y, lessThan(1.5 - 0.1), reason: 'hanging below the head');
    expect(tip.z, lessThan(0.0), reason: 'still behind the head');
    final now = _lengths(graph.pose);
    for (var i = 0; i < lengths.length; i++) {
      expect(now[i], closeTo(lengths[i], 1e-4));
    }
  });

  test('a head that moves leaves the tail behind, which swings back', () {
    final graph = _still(_rig());
    final tail = _tail(drag: 0.2);
    graph.goals.add(tail);
    // Across the room to +X in a fifth of a second, then stopped.
    final lags = <double>[];
    for (var i = 0; i < 300; i++) {
      final x = (i < 12 ? i / 12.0 : 1.0) * 1.0;
      tail.modelToScene.setTranslationRaw(x, 0.0, 0.0);
      graph.evaluate(_dt);
      lags.add(_at(graph.pose, _tip).x);
    }
    final most = lags.take(20).reduce((a, b) => a < b ? a : b);
    expect(most, lessThan(-0.02), reason: 'dragged behind, to -X');
    expect(
      lags.skip(12).any((x) => x > 0.0),
      isTrue,
      reason: 'and swung past where it hangs once the head stopped',
    );
    expect(lags.last.abs(), lessThan(1e-3), reason: 'then settled');
  });

  test('a turning world swings the tail the other way', () {
    final graph = _still(_rig());
    final tail = _tail(drag: 0.2);
    graph.goals.add(tail);
    for (var i = 0; i < 6; i++) {
      tail.modelToScene.setRotationY(i * 0.1);
      graph.evaluate(_dt);
    }
    // The head turned to its left, towards +X for a face to +Z. The tail
    // stays where it was in the world a moment longer, so in the head's
    // own space, behind it at -Z, it has swung round to +X.
    expect(_at(graph.pose, _tip).x, greaterThan(0.005));
  });

  test('a ball under the tail keeps it out', () {
    final ball = SpringCollider.sphere(
      joint: _head,
      offset: Vector3(0, -0.25, -0.45),
      radius: 0.2,
    );
    final centre = Vector3(0, 1.5 - 0.25, -0.45);
    double closest(SpringBoneGoal goal) {
      final graph = _still(_rig());
      graph.goals.add(goal);
      var least = double.infinity;
      for (var i = 0; i < 240; i++) {
        graph.evaluate(_dt);
        for (var j = 3; j <= _tip; j++) {
          final d = (_at(graph.pose, j) - centre).length;
          if (d < least) least = d;
        }
      }
      return least;
    }

    expect(
      closest(_tail(stiffness: 0.2, gravity: 3.0)),
      lessThan(0.2),
      reason: 'without the ball the tail falls through where it stands',
    );
    expect(
      closest(
        _tail(
          stiffness: 0.2,
          gravity: 3.0,
          hitRadius: 0.02,
          colliders: <SpringCollider>[ball],
        ),
      ),
      greaterThan(0.2 + 0.02 - 1e-3),
    );
  });

  test('a capsule along the back keeps it out too', () {
    final back = SpringCollider.capsule(
      joint: _head,
      offset: Vector3(-0.3, -0.25, -0.45),
      tail: Vector3(0.3, -0.25, -0.45),
      radius: 0.2,
    );
    final graph = _still(_rig());
    graph.goals.add(
      _tail(stiffness: 0.2, gravity: 3.0, colliders: <SpringCollider>[back]),
    );
    for (var i = 0; i < 240; i++) {
      graph.evaluate(_dt);
      for (var j = 3; j <= _tip; j++) {
        final p = _at(graph.pose, j);
        final off = Vector2(p.y - (1.5 - 0.25), p.z + 0.45).length;
        expect(off, greaterThan(0.2 - 1e-3), reason: 'joint $j, step $i');
      }
    }
  });

  test('at weight nought it moves nothing, and keeps swinging unseen', () {
    final graph = _still(_rig());
    final tail = _tail(stiffness: 0.5, gravity: 2.0)..weight = 0.0;
    graph.goals.add(tail);
    final rest = graph.pose.rotations.toList();
    for (var i = 0; i < 60; i++) {
      graph.evaluate(_dt);
    }
    expect(graph.pose.rotations.toList(), rest);
    tail.weight = 1.0;
    graph.evaluate(_dt);
    expect(
      _at(graph.pose, _tip).y,
      lessThan(1.5 - 0.1),
      reason: 'already hanging when it fades in, not dropping from straight',
    );
  });

  test('restored halfway, a run swings on exactly as one never stopped', () {
    AnimationGraph busy() =>
        _still(_rig())..goals.add(_tail(stiffness: 0.6, gravity: 1.0));

    List<String> play(AnimationGraph graph, int from, int to) => <String>[
      for (var i = from; i < to; i++)
        (() {
          final goal = graph.goals.single as SpringBoneGoal;
          goal.modelToScene.setTranslationRaw((i % 40) / 20.0, 0.0, 0.0);
          graph.evaluate(_dt);
          return '${graph.pose.rotations.toList()}';
        })(),
    ];

    final live = busy();
    play(live, 0, 70);
    final saved = jsonDecode(jsonEncode(live.save())) as Map<String, Object?>;
    final ahead = play(live, 70, 160);

    final again = busy();
    play(again, 0, 5); // somewhere else entirely
    again.restore(saved);
    expect(play(again, 70, 160), ahead);
  });

  test('reset puts the tail back where the clip has it', () {
    final graph = _still(_rig());
    final tail = _tail(stiffness: 0.5, gravity: 2.0);
    graph.goals.add(tail);
    for (var i = 0; i < 60; i++) {
      graph.evaluate(_dt);
    }
    expect(_at(graph.pose, _tip).y, lessThan(1.5 - 0.1));
    tail.reset();
    graph.evaluate(_dt);
    final fresh = _still(_rig())
      ..goals.add(_tail(stiffness: 0.5, gravity: 2.0))
      ..evaluate(_dt);
    expect(
      _at(graph.pose, _tip).y,
      _at(fresh.pose, _tip).y,
      reason: 'one step from where the clip has it, as a new tail takes',
    );
  });

  test('a chain must run parent to child and hold a bone', () {
    expect(
      () => SpringBoneGoal(joints: <SpringJoint>[SpringJoint(2)]),
      throwsArgumentError,
    );
    final skipping = SpringBoneGoal(
      joints: <SpringJoint>[SpringJoint(2), SpringJoint(4)],
    );
    expect(() => skipping.apply(_rig()), throwsArgumentError);
  });

  group('read from a VRM file', () {
    final extension = <String, Object?>{
      'specVersion': '1.0',
      'colliders': <Object?>[
        <String, Object?>{
          'node': 1,
          'shape': <String, Object?>{
            'sphere': <String, Object?>{
              'offset': <Object?>[0, -0.25, -0.45],
              'radius': 0.2,
            },
          },
        },
        <String, Object?>{
          'node': 0,
          'shape': <String, Object?>{
            'capsule': <String, Object?>{
              'offset': <Object?>[0, 0, 0],
              'tail': <Object?>[0, 1, 0],
              'radius': 0.1,
            },
          },
        },
      ],
      'colliderGroups': <Object?>[
        <String, Object?>{
          'name': 'head',
          'colliders': <Object?>[0],
        },
        <String, Object?>{
          'name': 'body',
          'colliders': <Object?>[1, 0],
        },
      ],
      'springs': <Object?>[
        <String, Object?>{
          'name': 'ponytail',
          'joints': <Object?>[
            <String, Object?>{
              'node': 2,
              'stiffness': 0.5,
              'gravityPower': 2,
              'gravityDir': <Object?>[0, -1, 0],
              'dragForce': 0.3,
              'hitRadius': 0.02,
            },
            <String, Object?>{'node': 3},
            <String, Object?>{'node': 4},
            <String, Object?>{'node': 5},
          ],
          'colliderGroups': <Object?>[0, 1],
        },
        <String, Object?>{
          'name': 'lone',
          'joints': <Object?>[
            <String, Object?>{'node': 7},
          ],
        },
      ],
    };

    test('each spring a goal, its joints and colliders as written', () {
      final goals = SpringBoneGoal.fromVrm(extension);
      expect(goals, hasLength(1), reason: 'a spring of one joint has no bone');
      final ponytail = goals.single;
      expect(ponytail.name, 'ponytail');
      expect(
        <int>[for (final j in ponytail.joints) j.joint],
        <int>[2, 3, 4, 5],
      );
      final first = ponytail.joints.first;
      expect(first.stiffness, 0.5);
      expect(first.gravityPower, 2.0);
      expect(first.drag, 0.3);
      expect(first.hitRadius, 0.02);
      final second = ponytail.joints[1];
      expect(
        (second.stiffness, second.gravityPower, second.drag, second.hitRadius),
        (1.0, 0.0, 0.5, 0.0),
        reason: "the format's defaults",
      );
      expect(second.gravityDir, Vector3(0, -1, 0));
      expect(ponytail.colliders, hasLength(2), reason: 'each collider once');
      expect(ponytail.colliders[0].tail, isNull);
      expect(ponytail.colliders[0].radius, 0.2);
      expect(ponytail.colliders[1].tail, Vector3(0, 1, 0));
    });

    test('nodes are mapped to joints by the caller', () {
      final goals = SpringBoneGoal.fromVrm(
        extension,
        jointOf: (node) => node + 10,
      );
      expect(
        <int>[for (final j in goals.single.joints) j.joint],
        <int>[12, 13, 14, 15],
      );
      expect(goals.single.colliders.first.joint, 11);
    });

    test('a ponytail read from the file swings on the rig', () {
      final graph = _still(_rig());
      graph.goals.addAll(SpringBoneGoal.fromVrm(extension));
      for (var i = 0; i < 120; i++) {
        graph.evaluate(_dt);
      }
      // Gravity pulls the first bone only; the rest hold to it.
      expect(_at(graph.pose, 3).y, lessThan(1.5 - 0.02));
    });
  });
}
