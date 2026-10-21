/// A garment's skeleton moved onto the body it is worn over.
///
///     flutter test test/skeleton_rebound_test.dart
///
/// A garment exported with its own copy of the body's joints has to follow
/// the body's, not its copy's: `Skeleton.rebound` keeps the garment's inverse
/// binds and takes the body's nodes by name. Before it, every app wearing
/// clothes built that skeleton by hand.
///
/// Mutation: make `rebound` keep the skeleton's own joints and the elbow's
/// matrix stays the garment's rest pose while the body's turns; make it take
/// the first node of a name whether or not it is a joint, and the elbow is
/// the body's elbow-shaped part instead.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_core/src/engine/render/material.dart';
import 'package:flutter3d_core/src/engine/scene/mesh_node.dart';
import 'package:flutter3d_core/src/engine/scene/scene_node.dart';
import 'package:flutter3d_core/src/engine/scene/skeleton.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

/// Shoulder, elbow and wrist, a metre apart along x, named with [prefix].
({SceneNode root, List<SceneNode> joints}) _arm({
  String prefix = '',
  bool withWrist = true,
}) {
  final shoulder = SceneNode(name: '${prefix}shoulder');
  final elbow = SceneNode(name: '${prefix}elbow')..setPosition(1.0, 0.0, 0.0);
  final wrist = SceneNode(name: '${prefix}wrist')..setPosition(1.0, 0.0, 0.0);
  shoulder.add(elbow);
  if (withWrist) elbow.add(wrist);
  final root = SceneNode(name: '${prefix}armature')..add(shoulder);
  return (
    root: root,
    joints: <SceneNode>[shoulder, elbow, if (withWrist) wrist],
  );
}

/// The inverse binds of [_arm]'s three joints at rest.
List<Matrix4> _inverseBinds() => <Matrix4>[
  for (var i = 0; i < 3; i++) Matrix4.translationValues(-i.toDouble(), 0, 0),
];

/// Joint [index]'s skinning matrix in [skeleton]'s palette.
List<double> _palette(Skeleton skeleton, int index) =>
    skeleton.matrices.sublist(index * 16, index * 16 + 16);

void main() {
  test('a rebound garment follows the body when its elbow turns', () {
    final body = _arm();
    final bodySkeleton = Skeleton(
      joints: body.joints,
      inverseBindMatrices: _inverseBinds(),
    );
    final garment = _arm();
    final garmentSkeleton = Skeleton(
      joints: garment.joints,
      inverseBindMatrices: _inverseBinds(),
      name: 'shirt',
    );

    final rebound = garmentSkeleton.rebound(body.root);
    expect(rebound.joints, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(rebound.joints[i], same(body.joints[i]));
    }
    expect(rebound.name, 'shirt');

    body.joints[1].setRotation(
      Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2),
    );
    bodySkeleton.update(Matrix4.identity());
    rebound.update(Matrix4.identity());
    garmentSkeleton.update(Matrix4.identity());

    for (var e = 0; e < 16; e++) {
      expect(
        _palette(rebound, 1)[e],
        closeTo(_palette(bodySkeleton, 1)[e], 1e-6),
        reason: 'element $e of the elbow',
      );
    }
    expect(
      _palette(garmentSkeleton, 1)[0],
      closeTo(1.0, 1e-6),
      reason: 'the garment\'s own copy stays at rest',
    );
    expect(_palette(rebound, 1)[0], closeTo(0.0, 1e-6));
  });

  test('nameOf maps the garment\'s names to the body\'s', () {
    final body = _arm();
    final garment = _arm(prefix: 'shirt:');
    final rebound =
        Skeleton(
          joints: garment.joints,
          inverseBindMatrices: _inverseBinds(),
        ).rebound(
          body.root,
          nameOf: (joint) => joint.name?.replaceFirst('shirt:', ''),
        );
    expect(rebound.joints[2], same(body.joints[2]));
  });

  test('a joint the body lacks is named in the error', () {
    final body = _arm(withWrist: false);
    final garment = _arm();
    final skeleton = Skeleton(
      joints: garment.joints,
      inverseBindMatrices: _inverseBinds(),
    );
    expect(
      () => skeleton.rebound(body.root),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message.toString(),
          'message',
          allOf(contains('wrist'), isNot(contains('elbow'))),
        ),
      ),
    );
  });

  test('a joint wins over a part of the body named after it', () {
    // The body as Blender exports one: a part parented to the shoulder,
    // named after the elbow joint and before it in the tree, and a skin over
    // the joints themselves.
    final elbow = SceneNode(name: 'elbow')..setPosition(1.0, 0.0, 0.0);
    final shoulder = SceneNode(name: 'shoulder')
      ..add(SceneNode(name: 'elbow'))
      ..add(elbow..add(SceneNode(name: 'wrist')..setPosition(1, 0, 0)));
    final body = SceneNode(name: 'armature')
      ..add(shoulder)
      ..add(
        MeshNode(CpuMesh(CuboidShape().build()), RenderMaterial())
          ..skeleton = Skeleton(
            joints: <SceneNode>[shoulder, elbow, elbow.children.single],
            inverseBindMatrices: _inverseBinds(),
          ),
      );
    final garment = _arm();
    final rebound = Skeleton(
      joints: garment.joints,
      inverseBindMatrices: _inverseBinds(),
    ).rebound(body);
    expect(rebound.joints[1], same(elbow));
  });
}
