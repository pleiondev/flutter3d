/// Springs from a file: a loaded VRM's `VRMC_springBone` reaching
/// `SpringBoneGoal`, and a graph's goals kept in a document's `extras`.
///
///     dart test test/spring_bone_file_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A ponytail of three joints on nodes 1 to 3 with a sphere on node 0.
const Map<String, Object?> _springBone = <String, Object?>{
  'specVersion': '1.0',
  'colliders': <Object?>[
    <String, Object?>{
      'node': 0,
      'shape': <String, Object?>{
        'sphere': <String, Object?>{
          'offset': <Object?>[0, 0.1, 0],
          'radius': 0.2,
        },
      },
    },
  ],
  'colliderGroups': <Object?>[
    <String, Object?>{
      'colliders': <Object?>[0],
    },
  ],
  'springs': <Object?>[
    <String, Object?>{
      'name': 'ponytail',
      'joints': <Object?>[
        <String, Object?>{'node': 1, 'stiffness': 0.5, 'gravityPower': 2.0},
        <String, Object?>{'node': 2},
        <String, Object?>{'node': 3},
      ],
      'colliderGroups': <Object?>[0],
    },
  ],
};

Uint8List _vrm() => Uint8List.fromList(
  utf8.encode(
    jsonEncode(<String, Object?>{
      'asset': <String, Object?>{'version': '2.0'},
      'extensionsUsed': <Object?>['VRMC_springBone'],
      'extensions': <String, Object?>{'VRMC_springBone': _springBone},
      'nodes': <Object?>[
        <String, Object?>{
          'children': <Object?>[1],
        },
        <String, Object?>{
          'translation': <Object?>[0, 1, 0],
          'children': <Object?>[2],
        },
        <String, Object?>{
          'translation': <Object?>[0, -0.2, 0],
          'children': <Object?>[3],
        },
        <String, Object?>{
          'translation': <Object?>[0, -0.2, 0],
        },
      ],
      'scenes': <Object?>[
        <String, Object?>{
          'nodes': <Object?>[0],
        },
      ],
      'scene': 0,
    }),
  ),
);

void main() {
  test('a loaded VRM hands its springs to the animation layer', () async {
    // Mutation: leave `rootExtensions` out of the loader's GltfAsset, and
    // the document has no springs to give.
    final document = await GltfLoader().load(_vrm());
    expect(document.rootExtensions.keys, contains('VRMC_springBone'));
    final goals = SpringBoneGoal.fromDocument(document);
    expect(goals, hasLength(1));
    expect(goals.single.name, 'ponytail');
    expect(<int>[for (final j in goals.single.joints) j.joint], <int>[1, 2, 3]);
    expect(goals.single.colliders.single.radius, 0.2);
    expect(
      SpringBoneGoal.fromDocument(
        document,
        jointOf: (n) => n + 5,
      ).single.joints.first.joint,
      6,
    );
  });

  test('a document without the extension gives none', () {
    final document = GltfAsset(
      surfaces: const <ModelSurface>[],
      materials: const <SurfaceMaterial>[],
      images: const <EncodedImage>[],
      warnings: const <String>[],
      nodes: const <ModelNode>[],
      roots: const <int>[],
    );
    expect(document.rootExtensions, isEmpty);
    expect(SpringBoneGoal.fromDocument(document), isEmpty);
  });

  test('toVrm writes what fromVrm reads back', () {
    final goals = SpringBoneGoal.fromVrm(_springBone);
    final again = SpringBoneGoal.fromVrm(SpringBoneGoal.toVrm(goals));
    expect(again, hasLength(1));
    final (a, b) = (goals.single, again.single);
    expect(b.name, a.name);
    for (var i = 0; i < a.joints.length; i++) {
      expect(b.joints[i].joint, a.joints[i].joint);
      expect(b.joints[i].stiffness, a.joints[i].stiffness);
      expect(b.joints[i].drag, a.joints[i].drag);
      expect(b.joints[i].gravityPower, a.joints[i].gravityPower);
      expect(b.joints[i].gravityDir, a.joints[i].gravityDir);
      expect(b.joints[i].hitRadius, a.joints[i].hitRadius);
    }
    expect(b.colliders.single.joint, a.colliders.single.joint);
    expect(b.colliders.single.offset, a.colliders.single.offset);
    expect(b.colliders.single.radius, a.colliders.single.radius);
    expect(b.colliders.single.tail, isNull);
  });

  test('a graph keeps its springs in extras and reads them back', () {
    final goals = SpringBoneGoal.fromVrm(_springBone);
    final extras = AnimationGraphJson.keepGoals(
      <String, Object?>{'other': 1},
      <String, List<AnimationGoal>>{'hair': goals},
    );
    expect(extras['other'], 1);
    // Through JSON text, as a file keeps it.
    final read = AnimationGraphJson.goalsIn(
      DocumentAsset(
        extras: jsonDecode(jsonEncode(extras)) as Map<String, Object?>,
      ),
    );
    expect(read.keys, <String>['hair']);
    final spring = read['hair']!.single as SpringBoneGoal;
    expect(<int>[for (final j in spring.joints) j.joint], <int>[1, 2, 3]);
    expect(spring.joints.first.stiffness, 0.5);
    expect(AnimationGraphJson.goalsIn(null), isEmpty);
  });

  test('a goal aimed at a target is refused, a wrong shape named', () {
    expect(
      () => AnimationGraphJson.encodeGoals(<AnimationGoal>[
        ReachGoal(root: 0, mid: 1, tip: 2, target: Vector3.zero()),
      ]),
      throwsArgumentError,
    );
    expect(
      () => AnimationGraphJson.goalsIn(
        const DocumentAsset(
          extras: <String, Object?>{
            'animationGoals': <String, Object?>{
              'hair': <String, Object?>{'springs': 3},
            },
          },
        ),
      ),
      throwsA(
        isA<AnimationGraphFormatException>().having(
          (e) => e.message,
          'message',
          allOf(contains('hair'), contains('springs')),
        ),
      ),
    );
  });
}
