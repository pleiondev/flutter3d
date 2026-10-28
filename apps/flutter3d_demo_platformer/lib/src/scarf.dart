/// The runner's scarf: a strip of cloth from the neck that swings after the
/// body, on spring bones.
///
/// The penguin carries no skeleton, so the scarf brings its own: a small
/// pose of a root, a knot at the neck and a tail of [RunnerScarf.links]
/// bones running back from it, with a `SpringBoneGoal` laid on it — the same
/// goal a VRM file's `VRMC_springBone` reads into. The goal is carried in the
/// world through the runner node's matrix, so a runner who dashes, stops or
/// turns leaves the tail behind and it swings after, falls over the back
/// under its own weight, and is kept off the body by a ball.
///
/// Each link is drawn as a flat strip in the cloth look
/// (`LightingModel.cloth`), placed along its bone every frame.
///
/// **On fixed steps, at the display's rate.** The goal swings by the step it
/// is handed and is made for a fixed one, so [advance] spends the frame's
/// time in sixtieths; a paused frame hands it nothing and the scarf hangs
/// where it was. It reads where the runner was drawn and never the run.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show SharedMeshes;

/// The scarf: its pose, the spring that swings it and the strips drawn.
final class RunnerScarf {
  /// A scarf knotted [neck] above the runner node's origin and [forward]
  /// metres ahead of it, its tail [links] bones of [linkLength] metres.
  RunnerScarf({
    double neck = 0.75,
    double forward = 0.05,
    this.links = 5,
    this.linkLength = 0.13,
    double bodyRadius = 0.32,
  }) : pose = _pose(neck, forward, links, linkLength) {
    _goal = SpringBoneGoal(
      name: 'scarf',
      joints: <SpringJoint>[
        for (var j = 2; j <= links + 2; j++)
          SpringJoint(
            j,
            stiffness: 0.35,
            drag: 0.25,
            gravityPower: 1.6,
            hitRadius: 0.03,
          ),
      ],
      colliders: <SpringCollider>[
        // The body, under the knot and behind it: the tail falls over the
        // back rather than through it.
        SpringCollider.sphere(
          joint: 0,
          offset: Vector3(0.0, neck - bodyRadius * 0.9, -0.05),
          radius: bodyRadius,
        ),
      ],
    );
    _graph = AnimationGraph(
      machine: AnimationStateMachine(
        parameters: AnimationParameterSchema(const <AnimationParameter>[]),
        entry: 'hang',
        states: const <AnimationState>[
          AnimationState(name: 'hang', clip: 'hang'),
        ],
        transitions: const <AnimationTransition>[],
      ),
      // One still clip: the pose stays as it is built, and whatever moves
      // is the spring's.
      clips: <AnimationClip>[
        AnimationClip(
          name: 'hang',
          tracks: <AnimationTrack>[
            AnimationTrack(
              nodeIndex: 0,
              path: AnimationPath.translation,
              interpolation: AnimationInterpolation.linear,
              times: Float32List.fromList(<double>[0.0, 1.0]),
              values: Float32List(6),
              componentCount: 3,
            ),
          ],
        ),
      ],
      pose: pose,
    )..goals.add(_goal);
  }

  /// How many bones the tail has.
  final int links;

  /// Each bone's length, m.
  final double linkLength;

  /// The scarf's own skeleton: root, knot, then the tail's joints.
  final AnimationPose pose;

  late final SpringBoneGoal _goal;
  late final AnimationGraph _graph;

  /// The step the spring is handed, s.
  static const double step = 1.0 / 60.0;

  double _owed = 0.0;

  final List<MeshNode> _strips = <MeshNode>[];

  /// The joints' places in the world after the last [advance], knot first.
  List<Vector3> get points {
    final matrices = pose.modelMatrices();
    return <Vector3>[
      for (var j = 1; j <= links + 2; j++)
        _goal.modelToScene.transform3(matrices[j].getTranslation()),
    ];
  }

  /// The strips, made on [device] the first time: add them to the scene's
  /// root.
  List<MeshNode> stripsOn(GraphicsDevice device) {
    if (_strips.isEmpty) {
      final material = RenderMaterial(
        name: 'scarf',
        lighting: LightingModel.cloth,
        baseColor: LinearColor.fromSrgb(0.78, 0.12, 0.10, 1.0),
        roughness: 0.85,
        doubleSided: true,
      );
      final mesh = SharedMeshes(device).box(Vector3(0.16, 0.025, 1.0));
      for (var i = 0; i <= links; i++) {
        _strips.add(
          MeshNode(mesh, material, name: 'scarf $i')..castsShadow = true,
        );
      }
    }
    return _strips;
  }

  /// Moves the scarf on by [dt] seconds with the runner drawn at
  /// [runnerWorld], and lays the strips along it.
  void advance(double dt, Matrix4 runnerWorld) {
    _goal.modelToScene.setFrom(runnerWorld);
    _owed = math.min(_owed + dt, 4 * step);
    while (_owed >= step) {
      _graph.evaluate(step);
      _owed -= step;
    }
    _layStrips();
  }

  /// Forgets the swing: the runner was put down somewhere new.
  void reset() {
    _goal.reset();
    _owed = 0.0;
  }

  void _layStrips() {
    if (_strips.isEmpty) return;
    final at = points;
    for (var i = 0; i < _strips.length && i + 1 < at.length; i++) {
      final a = at[i], b = at[i + 1];
      final along = b - a;
      final length = along.length;
      final strip = _strips[i];
      if (length < 1e-6) continue;
      strip
        ..setPosition((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5)
        ..setRotation(
          Quaternion.fromTwoVectors(Vector3(0.0, 0.0, 1.0), along / length),
        )
        ..setScale(1.0, 1.0, length);
    }
  }

  /// Root at the origin, the knot at ([forward], [neck]), the tail running
  /// back along -Z and a little down from it.
  static AnimationPose _pose(
    double neck,
    double forward,
    int links,
    double length,
  ) {
    final count = links + 3;
    return AnimationPose(
      parents: <int>[for (var j = 0; j < count; j++) j - 1],
      restTranslations: Float32List.fromList(<double>[
        0, 0, 0, //
        0, neck, forward, // the knot
        0, -0.04, -0.14, // round the back of the neck
        for (var j = 3; j < count; j++) ...<double>[0, -0.02, -length],
      ]),
      restRotations: Float32List.fromList(<double>[
        for (var j = 0; j < count; j++) ...<double>[0, 0, 0, 1],
      ]),
      restScales: Float32List.fromList(<double>[
        for (var j = 0; j < count; j++) ...<double>[1, 1, 1],
      ]),
    );
  }
}
