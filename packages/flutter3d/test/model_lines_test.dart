/// A glTF's lines and points are drawn with its model: `ModelAsset` uploads
/// `ModelDocument.lines` once and every instance draws them through a
/// `LineSetNode` under the node that carries them.
///
///     flutter test test/model_lines_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 48;

/// A `.gltf` whose one node, [translation] from the origin, draws a red
/// segment across x from -1.5 to 1.5 (glTF `LINES`, material base colour
/// red), or three points when [points].
Uint8List _gltf({
  bool points = false,
  List<double> translation = const <double>[0, 0, 0],
}) {
  final positions = Float32List.fromList(
    points
        ? <double>[-1, 0, 0, 0, 0, 0, 1, 0, 0]
        : <double>[-1.5, 0, 0, 1.5, 0, 0],
  );
  final count = positions.length ~/ 3;
  final data = base64Encode(positions.buffer.asUint8List());
  return utf8.encode(
    jsonEncode(<String, Object?>{
      'asset': <String, Object?>{'version': '2.0'},
      'buffers': <Object?>[
        <String, Object?>{
          'byteLength': positions.lengthInBytes,
          'uri': 'data:application/octet-stream;base64,$data',
        },
      ],
      'bufferViews': <Object?>[
        <String, Object?>{'buffer': 0, 'byteLength': positions.lengthInBytes},
      ],
      'accessors': <Object?>[
        <String, Object?>{
          'bufferView': 0,
          'componentType': 5126,
          'count': count,
          'type': 'VEC3',
          'min': <double>[positions[0], 0, 0],
          'max': <double>[positions[positions.length - 3], 0, 0],
        },
      ],
      'materials': <Object?>[
        <String, Object?>{
          'pbrMetallicRoughness': <String, Object?>{
            'baseColorFactor': <double>[1, 0, 0, 1],
          },
        },
      ],
      'meshes': <Object?>[
        <String, Object?>{
          'primitives': <Object?>[
            <String, Object?>{
              'attributes': <String, Object?>{'POSITION': 0},
              'material': 0,
              'mode': points ? 0 : 1,
            },
          ],
        },
      ],
      'nodes': <Object?>[
        <String, Object?>{
          'name': 'edges',
          'mesh': 0,
          'translation': translation,
        },
      ],
      'scenes': <Object?>[
        <String, Object?>{
          'nodes': <int>[0],
        },
      ],
    }),
  );
}

final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

CpuDevice _device() => CpuDevice(
  width: _size,
  height: _size,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// The scene's middle row, drawn from five metres in front.
Future<Float32List> _middleRow(CpuDevice device, Scene scene) async {
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 5.0)
    ..lookAt(Vector3.zero());
  scene.add(camera);
  final probe = _SceneProbe(device);
  Renderer.create(device: device)
    ..renderSteps.addNode(probe)
    ..render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        tonemap: false,
      ),
    );
  final frame = probe.last!;
  final row = _size ~/ 2;
  return Float32List.sublistView(frame, row * _size * 4, (row + 1) * _size * 4);
}

void main() {
  test('every instance draws the edges under the node that carries them, '
      'from one upload', () async {
    final device = _device();
    final document = await GltfLoader().load(
      _gltf(translation: <double>[0, 2, 0]),
    );
    final asset = await ModelAsset.fromDocument(document, device: device);
    final scene = Scene();
    // Mutation: build no line nodes in `instantiate` — `lines` is empty.
    final first = asset.instantiate(scene);
    final second = asset.instantiate(scene);
    expect(first.lines, hasLength(1));
    final edges = first.lines.single;
    expect(edges.count, 1);
    expect(edges.width, 1.0);
    expect(edges.parent, same(first.nodes[0]));
    expect(edges.sceneMatrix.getTranslation().y, closeTo(2.0, 1e-6));
    expect(second.lines.single.mesh, same(edges.mesh));
    expect(first.meshes, isEmpty, reason: 'lines are not surfaces');
  });

  test('they draw in their material\'s colour', () async {
    final device = _device();
    final asset = await ModelAsset.fromDocument(
      await GltfLoader().load(_gltf()),
      device: device,
    );
    final scene = Scene();
    asset.instantiate(scene).lines.single.width = 4.0;
    final row = await _middleRow(device, scene);
    final middle = _size ~/ 2;
    expect(row[middle * 4], greaterThan(0.5), reason: 'red is drawn');
    expect(row[middle * 4 + 1], lessThan(0.1), reason: 'and only red');
  });

  test('points draw as points', () async {
    final device = _device();
    final asset = await ModelAsset.fromDocument(
      await GltfLoader().load(_gltf(points: true)),
      device: device,
    );
    final scene = Scene();
    final instance = asset.instantiate(scene);
    expect(instance.lines.single.points, isTrue);
    expect(instance.lines.single.count, 3);
    instance.lines.single.width = 4.0;
    final row = await _middleRow(device, scene);
    final lit = <int>[
      for (var x = 0; x < _size; x++)
        if (row[x * 4] > 0.5) x,
    ];
    // Three squares four pixels across with gaps between: neither nothing
    // nor one band.
    expect(lit.length, inInclusiveRange(9, 15));
    expect(lit.last - lit.first, greaterThan(lit.length + 4));
  });
}
