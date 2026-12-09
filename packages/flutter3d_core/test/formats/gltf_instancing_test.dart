/// `EXT_mesh_gpu_instancing`: a node's copies read into
/// [ModelNode.instances], written back by the glTF writer, and taken from an
/// `InstancedMeshNode` by `sceneToModelDocument`.
///
/// The fixture, `fixtures/instancing/instanced_triangles.gltf`, is one
/// triangle drawn by node `field` (at x = 10) as three copies: at the node,
/// two along x at twice the size, and three up y turned a quarter about z,
/// the rotation as normalized shorts; an `_ID` attribute of the file's own
/// beside them. Node `single` draws the same mesh once.
///
///     dart test test/formats/gltf_instancing_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

Uint8List _fixture() =>
    File('test/formats/fixtures/instancing/instanced_triangles.gltf')
        .readAsBytesSync();

/// The fixture's JSON, to be bent into a malformed file.
Map<String, Object?> _json() =>
    jsonDecode(utf8.decode(_fixture())) as Map<String, Object?>;

Uint8List _bytes(Map<String, Object?> json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

/// The JSON chunk of [glb]: the first chunk, after the twelve-byte header.
Map<String, Object?> _glbJson(Uint8List glb) {
  final view = ByteData.sublistView(glb);
  final length = view.getUint32(12, Endian.little);
  return jsonDecode(utf8.decode(glb.sublist(20, 20 + length)))
      as Map<String, Object?>;
}

/// Where [m] takes the point [p].
Vector3 _at(Matrix4 m, Vector3 p) => m.transformed3(p);

void _expectNear(Vector3 actual, Vector3 expected) {
  for (var i = 0; i < 3; i++) {
    expect(actual[i], closeTo(expected[i], 1e-4), reason: '$actual');
  }
}

void main() {
  group('EXT_mesh_gpu_instancing', () {
    test('reads each copy into the node\'s instances', () async {
      // Mutation: skip the block, and `field` loads as one copy.
      final asset = await GltfLoader().load(_fixture());
      final field = asset.nodes.firstWhere((n) => n.name == 'field');
      final single = asset.nodes.firstWhere((n) => n.name == 'single');

      expect(field.instances, hasLength(3));
      expect(single.instances, isEmpty);
      final x = Vector3(1, 0, 0);
      _expectNear(_at(field.instances[0], x), Vector3(1, 0, 0));
      // Twice the size, two along.
      _expectNear(_at(field.instances[1], x), Vector3(4, 0, 0));
      // A quarter turn about z, as normalized shorts, takes x to y; then
      // three up.
      _expectNear(_at(field.instances[2], x), Vector3(0, 4, 0));
    });

    test(
      'names the attribute it does not read, and not the extension',
      () async {
        // Mutation: count the extension as unread, as it was before.
        final asset = await GltfLoader().load(_fixture());
        expect(asset.warnings, hasLength(1));
        expect(asset.warnings.single, contains('_ID'));
      },
    );

    test('loads one copy, said, when the accessors disagree', () async {
      final json = _json();
      // SCALE pointed at the three-float `_ID`: one value for three copies.
      ((json['nodes']! as List).first as Map)['extensions'] = <String, Object?>{
        'EXT_mesh_gpu_instancing': <String, Object?>{
          'attributes': <String, Object?>{'TRANSLATION': 1, 'SCALE': 4},
        },
      };
      final asset = await GltfLoader().load(_bytes(json));
      expect(asset.nodes.first.instances, isEmpty);
      expect(asset.warnings.single, contains('one copy drawn'));
    });

    test('survives a glTF round trip', () async {
      // Mutation: drop the block in the writer, and the copies come back as
      // one.
      final asset = await GltfLoader().load(_fixture());
      final readBack = await GltfLoader().load(GltfWriter(asset).writeGlb());
      final before = asset.nodes.firstWhere((n) => n.name == 'field');
      final after = readBack.nodes.firstWhere((n) => n.name == 'field');
      expect(after.instances, hasLength(before.instances.length));
      for (var i = 0; i < before.instances.length; i++) {
        for (final p in <Vector3>[Vector3(1, 0, 0), Vector3(0, 1, 0)]) {
          _expectNear(_at(after.instances[i], p), _at(before.instances[i], p));
        }
      }
      expect(
        readBack.nodes.firstWhere((n) => n.name == 'single').instances,
        isEmpty,
      );
    });

    test('writes only the attributes that move a copy', () {
      // Every copy only translated: no ROTATION or SCALE accessor.
      final document = PlainModelDocument(
        surfaces: <ModelSurface>[_surface()],
        nodes: <ModelNode>[
          ModelNode(
            surfaces: <int>[0],
            instances: <Matrix4>[
              Matrix4.identity(),
              Matrix4.translationValues(1, 2, 3),
            ],
          ),
        ],
      );
      final json = _glbJson(GltfWriter(document).writeGlb());
      final block =
          (((json['nodes']! as List).first as Map)['extensions']
                  as Map)['EXT_mesh_gpu_instancing']
              as Map;
      expect((block['attributes'] as Map).keys, <String>['TRANSLATION']);
      expect(json['extensionsUsed'], contains('EXT_mesh_gpu_instancing'));
      expect(
        json['extensionsRequired'] ?? const <Object?>[],
        isNot(contains('EXT_mesh_gpu_instancing')),
      );
    });

    test('comes out of an instanced mesh in a scene', () async {
      // Mutation: leave an InstancedMeshNode out, as it was before.
      final mesh = DeviceMesh.upload(FakeBackend(), _surface().mesh);
      final batch =
          InstancedMeshNode(mesh, RenderMaterial(), capacity: 4, name: 'rocks')
            ..addInstance(Matrix4.translationValues(5, 0, 0))
            ..addInstance(Matrix4.rotationZ(math.pi / 2));
      final root = SceneNode()..add(batch);

      final document = sceneToModelDocument(root);
      final node = document.nodes.single;
      expect(node.surfaces, hasLength(1));
      expect(node.instances, hasLength(2));
      expect(document.warnings, isEmpty);

      final readBack = await GltfLoader().load(GltfWriter(document).writeGlb());
      final copies = readBack.nodes.single.instances;
      expect(copies, hasLength(2));
      _expectNear(_at(copies[0], Vector3.zero()), Vector3(5, 0, 0));
      _expectNear(_at(copies[1], Vector3(1, 0, 0)), Vector3(0, 1, 0));
    });
  });
}

ModelSurface _surface() => ModelSurface(
  mesh: MeshData(
    layout: VertexLayout.positionOnly,
    vertices: Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]),
    indices: Uint32List.fromList(<int>[0, 1, 2]),
  ),
  transform: Matrix4.identity(),
);
