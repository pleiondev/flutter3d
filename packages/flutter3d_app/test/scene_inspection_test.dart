/// `ext.flutter3d.scene.*`'s answers, asked of a scene built here: the tree
/// with paths, a node's properties, and a write that is all or nothing.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:convert';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Scene scene;
  late MeshNode chair;
  late LightNode lamp;

  setUp(() {
    final device = CpuDevice(
      width: 2,
      height: 2,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final box = SharedMeshes(device).box(Vector3.all(1.0));
    scene = Scene();
    final room = SceneNode(name: 'room');
    chair = MeshNode(box, RenderMaterial(name: 'oak'), name: 'chair')
      ..setPosition(1.0, 0.0, 2.0);
    lamp = LightNode(type: LightType.point, intensity: 40.0, name: 'lamp');
    room
      ..add(chair)
      ..add(lamp);
    scene
      ..add(SceneNode(name: 'floor'))
      ..add(room);
  });

  test('tree lists every node with the path that names it', () {
    final answer = sceneTree(scene, const <String, String>{});
    expect(answer['truncated'], isFalse);
    final root = answer['tree']! as Map<String, Object?>;
    expect(root['path'], '');
    final children = root['children']! as List<Object?>;
    final room = children[1]! as Map<String, Object?>;
    expect(room['name'], 'room');
    // Mutation: index paths from the node rather than from the root.
    final listed = room['children']! as List<Object?>;
    expect((listed[0]! as Map<String, Object?>)['path'], '1/0');
    expect((listed[0]! as Map<String, Object?>)['type'], 'MeshNode');
    expect((listed[1]! as Map<String, Object?>)['type'], 'LightNode');
    expect(answer['nodes'], 5);
    expect(() => jsonEncode(answer), returnsNormally);

    // Below the depth, a node is counted but not listed.
    final shallow = sceneTree(scene, const <String, String>{'depth': '1'});
    expect(shallow['truncated'], isTrue);
    final shallowRoom =
        ((shallow['tree']! as Map<String, Object?>)['children']!
                as List<Object?>)[1]!
            as Map<String, Object?>;
    expect(shallowRoom['childCount'], 2);
    expect(shallowRoom['children'], isEmpty);

    final under = sceneTree(scene, const <String, String>{'root': 'room'});
    expect((under['tree']! as Map<String, Object?>)['path'], '1');
    expect(isRefusal(sceneTree(scene, const {'root': 'attic'})), isTrue);
    expect(isRefusal(sceneTree(scene, const {'depth': 'deep'})), isTrue);
  });

  test('node reads a mesh and a light by path or by name', () {
    final byPath = sceneNode(scene, const <String, String>{'node': '1/0'});
    expect(byPath['name'], 'chair');
    expect(byPath['material'], 'oak');
    expect(byPath['position'], <double>[1.0, 0.0, 2.0]);
    expect(byPath['rotation'], <double>[0.0, 0.0, 0.0, 1.0]);
    expect(byPath['bounds'], isA<Map<String, Object?>>());

    final byName = sceneNode(scene, const <String, String>{'node': 'lamp'});
    expect(byName['path'], '1/1');
    expect(byName['lightType'], 'point');
    expect(byName['intensity'], 40.0);
    expect(byName.containsKey('material'), isFalse);
    expect(() => jsonEncode(byName), returnsNormally);

    expect(isRefusal(sceneNode(scene, const <String, String>{})), isTrue);
    expect(isRefusal(sceneNode(scene, const {'node': '9/9'})), isTrue);
  });

  test('set writes the values onto the live node and answers it after', () {
    final answer = sceneSet(scene, <String, String>{
      'node': 'chair',
      'values': jsonEncode(<String, Object?>{
        'position': <double>[0.0, 1.0, 0.0],
        'scale': 2,
        'visible': false,
        'tint': <double>[1.0, 0.0, 0.0],
        'rotation': <double>[0.0, 0.0, 0.0, 2.0],
      }),
    });
    expect(isRefusal(answer), isFalse, reason: '$answer');
    expect(chair.readPosition(), Vector3(0.0, 1.0, 0.0));
    expect(chair.readScale(), Vector3.all(2.0));
    expect(chair.isVisible, isFalse);
    expect(chair.tint, const LinearColor(1.0, 0.0, 0.0));
    // A quaternion is normalised on the way in.
    expect(answer['rotation'], <double>[0.0, 0.0, 0.0, 1.0]);
    expect(answer['visible'], isFalse);

    sceneSet(scene, <String, String>{
      'node': '1/1',
      'values': '{"intensity": 12.5, "color": [0.5, 0.5, 1]}',
    });
    expect(lamp.intensity, 12.5);
    expect(lamp.color, const LinearColor(0.5, 0.5, 1.0));
  });

  test('set with one bad value changes nothing and names the value', () {
    // Mutation: write each value as it is read.
    final refused = sceneSet(scene, <String, String>{
      'node': 'chair',
      'values': '{"position": [5, 5, 5], "scale": "big"}',
    });
    expect(isRefusal(refused), isTrue);
    expect(refused['refused'], contains('"scale"'));
    expect(chair.readPosition(), Vector3(1.0, 0.0, 2.0));

    // A light's property on a mesh is not one of its own.
    final foreign = sceneSet(scene, <String, String>{
      'node': 'chair',
      'values': '{"intensity": 3}',
    });
    expect(foreign['refused'], contains('MeshNode'));
    expect(
      isRefusal(sceneSet(scene, const {'node': 'chair', 'values': '[]'})),
      isTrue,
    );
    expect(
      isRefusal(
        sceneSet(scene, const {'node': 'lamp', 'values': '{"range": -1}'}),
      ),
      isTrue,
    );
    expect(lamp.range, 0.0);
  });
}
