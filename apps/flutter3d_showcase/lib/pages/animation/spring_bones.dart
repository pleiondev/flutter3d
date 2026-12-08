// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A ponytail that swings after the head carrying it: a chain of spring
/// bones laid on an animation graph's pose as one of its goals, pulled back
/// to the clip by its stiffness, down by its gravity, and kept out of the
/// head by a collider.
///
/// Quoted by `spring_bones.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The joints of the rig: the root, the head, then the ponytail from the
/// back of the head to its tip.
const int _head = 1;
const int _hairRoot = 2;
const int _tip = 8;

// #region rig
/// A head 1.5 m up and a ponytail from the back of it: the hair's root just
/// outside the head, then six bones of 0.1 m straight back along -z. The
/// clip holds it there; whatever bends it is the spring.
AnimationPose springRig() => AnimationPose(
  parents: const <int>[-1, 0, 1, 2, 3, 4, 5, 6, 7],
  restTranslations: Float32List.fromList(<double>[
    0, 0, 0, // root
    0, 1.5, 0, // head
    0, 0.05, -0.22, // hair root, at the back of the head
    for (var i = 0; i < 6; i++) ...<double>[0, 0, -0.1],
  ]),
  restRotations: Float32List.fromList(<double>[
    for (var i = 0; i < 9; i++) ...<double>[0, 0, 0, 1],
  ]),
  restScales: Float32List.fromList(<double>[
    for (var i = 0; i < 9; i++) ...<double>[1, 1, 1],
  ]),
);
// #endregion rig

/// A graph that holds the rig as it is, so what moves is the spring's.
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

// #region goal
/// The ponytail's spring: every joint of the chain with the same settings,
/// the last one its tip, kept out of a ball the size of the head.
SpringBoneGoal ponytail({double stiffness = 0.6, double gravity = 1.5}) =>
    SpringBoneGoal(
      name: 'ponytail',
      joints: <SpringJoint>[
        for (var joint = _hairRoot; joint <= _tip; joint++)
          SpringJoint(
            joint,
            stiffness: stiffness,
            drag: 0.25,
            gravityPower: gravity,
            hitRadius: 0.03,
          ),
      ],
      colliders: <SpringCollider>[
        SpringCollider.sphere(joint: _head, radius: 0.2),
      ],
    );
// #endregion goal

/// The `spring-bones` page: a head that sways from side to side and the
/// ponytail behind it, drawn as beads at the chain's joints. Its check moves
/// a head of its own across and back, and asks that the tail lag, swing
/// past, settle and stretch no bone.
final class SpringBonesDemo extends ShowcaseDemo {
  late final AnimationGraph _graph;
  late SpringBoneGoal _tail;
  late final MeshNode _headNode;
  final List<MeshNode> _beads = <MeshNode>[];

  /// How hard each bone is pulled back to where the clip has it, per
  /// second. The "Stiffness" slider writes it.
  double stiffness = 0.6;

  /// How hard gravity pulls each bone's end. The "Gravity" slider writes it.
  double gravity = 1.5;

  /// Whether the head sways from side to side.
  bool swaying = true;

  double _clock = 0.0;
  double _x = 0.0;

  /// Where the head is on x, for a test.
  @visibleForTesting
  double get headX => _x;

  /// Where the tip of the tail is in the scene, for a test.
  @visibleForTesting
  Vector3 get tip => _jointInScene(_tip);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 3.6
      ..pitch = 0.15
      ..yaw = 1.1;
    context.orbit.target.setValues(0.0, 1.35, 0.0);
  }

  @override
  Scene build(DemoContext context) {
    _graph = _still(springRig());
    _tail = ponytail(stiffness: stiffness, gravity: gravity);
    _graph.goals.add(_tail);

    final DeviceMesh ball = DeviceMesh.upload(
      context.device,
      const SphereShape(radius: 1.0, segments: 20, rings: 10).build(),
    );
    _headNode = MeshNode(
      ball,
      RenderMaterial(
        name: 'head',
        baseColor: LinearColor.fromSrgb(0.85, 0.7, 0.6, 1.0),
      ),
      name: 'head',
    )..setScale(0.2, 0.2, 0.2);
    final Scene scene = Scene()
      ..ambientIntensity = 0.3 * LightNode.legacyUnit
      ..add(_headNode)
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(6.0, 0.1, 6.0)).build(),
          ),
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.4, 0.42, 0.45, 1.0),
          ),
          name: 'floor',
        )..setPosition(0.0, -0.05, 0.0),
      )
      ..add(
        LightNode(name: 'sun', intensity: 2.5 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.3, -0.7, -0.4)),
      );
    final RenderMaterial hair = RenderMaterial(
      name: 'hair',
      baseColor: LinearColor.fromSrgb(0.35, 0.2, 0.1, 1.0),
    );
    for (var joint = _hairRoot; joint <= _tip; joint++) {
      final double r = 0.045 - 0.003 * (joint - _hairRoot);
      final MeshNode bead = MeshNode(ball, hair, name: 'hair $joint')
        ..setScale(r, r, r);
      _beads.add(bead);
      scene.add(bead);
    }
    _place();
    return scene;
  }

  Vector3 _jointInScene(int joint) => _tail.modelToScene.transformed3(
    _graph.pose.modelMatrices()[joint].getTranslation(),
  );

  void _place() {
    _headNode.setPositionFrom(_jointInScene(_head));
    for (var i = 0; i < _beads.length; i++) {
      _beads[i].setPositionFrom(_jointInScene(_hairRoot + i));
    }
  }

  void _retune() {
    // A joint's settings are fixed when the chain is made, so a slider
    // makes a new chain, carried where the old one was.
    final SpringBoneGoal next = ponytail(stiffness: stiffness, gravity: gravity)
      ..modelToScene.setFrom(_tail.modelToScene);
    _graph.goals
      ..remove(_tail)
      ..add(next);
    _tail = next;
  }

  @override
  void update(DemoContext context, double dt) {
    if (swaying) _clock += dt;
    // #region move
    // The game writes where the model is before each step, as it writes a
    // goal's target. The ends of the bones are carried in that space, so a
    // head that moves leaves the tail behind.
    _x = 0.7 * math.sin(_clock * 2.4);
    _tail.modelToScene.setTranslationRaw(_x, 0.0, 0.0);
    _graph.evaluate(dt);
    // #endregion move
    _place();
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Stiffness',
      min: 0.0,
      max: 4.0,
      value: () => stiffness,
      onChanged: (double v) {
        stiffness = v;
        _retune();
      },
    ),
    SliderControl(
      'Gravity',
      min: 0.0,
      max: 4.0,
      value: () => gravity,
      onChanged: (double v) {
        gravity = v;
        _retune();
      },
    ),
    ToggleControl(
      'Head sways',
      value: () => swaying,
      onChanged: (bool v) => swaying = v,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('nothing reached the frame');
    // #region check
    // A rig and a chain of its own, so the one on screen is left alone. The
    // head is carried a metre to +x in a fifth of a second, then stopped.
    const double step = 1 / 60;
    final AnimationGraph graph = _still(springRig());
    final SpringBoneGoal tail = ponytail(stiffness: 1.0, gravity: 0.0);
    graph.goals.add(tail);
    List<double> lengths() {
      final List<Matrix4> m = graph.pose.modelMatrices();
      return <double>[
        for (var j = _hairRoot; j < _tip; j++)
          (m[j + 1].getTranslation() - m[j].getTranslation()).length,
      ];
    }

    final List<double> rest = lengths();
    // The tip's x in the scene, less the head's: how far it trails.
    final List<double> trail = <double>[];
    for (var i = 0; i < 300; i++) {
      final double head = i < 12 ? i / 12.0 : 1.0;
      tail.modelToScene.setTranslationRaw(head, 0.0, 0.0);
      graph.evaluate(step);
      final Vector3 at = graph.pose.modelMatrices()[_tip].getTranslation();
      trail.add(tail.modelToScene.transformed3(at).x - head);
    }
    // Left behind while the head moved, past it on the swing back, and
    // settled where the clip has it once the head stood still.
    if (trail.take(20).reduce(math.min) > -0.02) {
      throw StateError('the tail kept up with the head');
    }
    if (!trail.skip(12).any((double x) => x > 0.0)) {
      throw StateError('the tail never swung past the head');
    }
    if (trail.last.abs() > 5e-3) {
      throw StateError('the tail did not settle: ${trail.last}');
    }
    final List<double> now = lengths();
    for (var i = 0; i < rest.length; i++) {
      if ((now[i] - rest[i]).abs() > 1e-3) {
        throw StateError('bone $i stretched from ${rest[i]} to ${now[i]}');
      }
    }
    // #endregion check
  }
}
