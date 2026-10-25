/// A glTF primitive that is not triangles is read into `ModelDocument.lines`.
///
///     dart test test/formats/gltf_primitive_mode_test.dart
///
/// `MeshData` is a triangle list, so lines and points are not surfaces; a
/// CAD export carries its edges that way, and a scan its points, and a model
/// that loads with its edges gone looks like a bug in the model. They are
/// read beside the surfaces, strips and loops as the segments they draw.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A `.gltf` of one mesh whose primitives draw three points in [modes], with
/// a colour per point when [colored] and [indices] when given.
Uint8List _gltf(
  List<int> modes, {
  bool colored = false,
  List<int>? indices,
  List<double> translation = const <double>[0, 0, 0],
}) {
  final positions = Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]);
  final colors = Float32List.fromList(<double>[1, 0, 0, 0, 1, 0, 0, 0, 1]);
  final index = Uint16List.fromList(indices ?? const <int>[]);
  final bytes = BytesBuilder()
    ..add(positions.buffer.asUint8List())
    ..add(colors.buffer.asUint8List())
    ..add(index.buffer.asUint8List());
  final data = base64Encode(bytes.toBytes());
  return utf8.encode(
    jsonEncode(<String, Object?>{
      'asset': <String, Object?>{'version': '2.0'},
      'buffers': <Object?>[
        <String, Object?>{
          'byteLength': bytes.length,
          'uri': 'data:application/octet-stream;base64,$data',
        },
      ],
      'bufferViews': <Object?>[
        <String, Object?>{'buffer': 0, 'byteLength': 36},
        <String, Object?>{'buffer': 0, 'byteOffset': 36, 'byteLength': 36},
        if (indices != null)
          <String, Object?>{
            'buffer': 0,
            'byteOffset': 72,
            'byteLength': indices.length * 2,
          },
      ],
      'accessors': <Object?>[
        <String, Object?>{
          'bufferView': 0,
          'componentType': 5126,
          'count': 3,
          'type': 'VEC3',
          'min': <double>[0, 0, 0],
          'max': <double>[1, 1, 0],
        },
        <String, Object?>{
          'bufferView': 1,
          'componentType': 5126,
          'count': 3,
          'type': 'VEC3',
        },
        if (indices != null)
          <String, Object?>{
            'bufferView': 2,
            'componentType': 5123,
            'count': indices.length,
            'type': 'SCALAR',
          },
      ],
      'meshes': <Object?>[
        <String, Object?>{
          'primitives': <Object?>[
            for (final mode in modes)
              <String, Object?>{
                'attributes': <String, Object?>{
                  'POSITION': 0,
                  if (colored) 'COLOR_0': 1,
                },
                if (indices != null) 'indices': 2,
                'mode': mode,
              },
          ],
        },
      ],
      'nodes': <Object?>[
        <String, Object?>{'mesh': 0, 'translation': translation},
      ],
      'scenes': <Object?>[
        <String, Object?>{
          'nodes': <int>[0],
        },
      ],
    }),
  );
}

void main() {
  test('a lines primitive is read beside the triangles, and named by no '
      'warning', () async {
    // Mutation: skip a non-triangle primitive as before — `lines` is empty.
    final asset = await GltfLoader().load(_gltf(<int>[4, 1]));
    expect(asset.surfaces, hasLength(1));
    expect(asset.lines, hasLength(1));
    final lines = asset.lines.single;
    expect(lines.points, isFalse);
    expect(lines.node, 0);
    // Three points in order: one segment, the third point left over.
    expect(lines.indices, <int>[0, 1]);
    expect(lines.count, 1);
    expect(lines.positions, hasLength(9));
    expect(asset.warnings, isEmpty);
  });

  test('a strip and a loop become the segments they draw', () async {
    final asset = await GltfLoader().load(_gltf(<int>[3, 2]));
    expect(asset.surfaces, isEmpty);
    expect(asset.lines.map((l) => l.indices.toList()), <List<int>>[
      <int>[0, 1, 1, 2],
      <int>[0, 1, 1, 2, 2, 0],
    ]);
  });

  test('points are points, one index each', () async {
    final asset = await GltfLoader().load(_gltf(<int>[0]));
    final points = asset.lines.single;
    expect(points.points, isTrue);
    expect(points.indices, <int>[0, 1, 2]);
    expect(points.count, 3);
  });

  test('indices are read, and colours become four floats a point', () async {
    final asset = await GltfLoader().load(
      _gltf(<int>[1], colored: true, indices: <int>[2, 0]),
    );
    final lines = asset.lines.single;
    expect(lines.indices, <int>[2, 0]);
    expect(lines.colors, <double>[1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1]);
  });

  test('the node places them, and they take room in the bounds', () async {
    final asset = await GltfLoader().load(
      _gltf(<int>[1], translation: <double>[0, 5, 0]),
    );
    expect(asset.lines.single.transform.getTranslation().y, 5.0);
    // Mutation: leave lines out of `computeBounds` — a wireframe with no
    // surface frames as an empty box at the origin.
    final bounds = asset.computeBounds();
    expect(bounds.min.y, 5.0);
    expect(bounds.max.x, 1.0);
  });

  test(
    'an index past the points is named and the primitive left out',
    () async {
      final asset = await GltfLoader().load(
        _gltf(<int>[1], indices: <int>[0, 7]),
      );
      expect(asset.lines, isEmpty);
      expect(
        asset.warnings.where((w) => w.contains('lines') && w.contains('7')),
        hasLength(1),
        reason: '${asset.warnings}',
      );
    },
  );

  test('a file written from it names the lines it does not carry', () async {
    final asset = await GltfLoader().load(_gltf(<int>[1]));
    expect(
      F3dWriter(asset).warnings.where((w) => w.contains('line or point')),
      hasLength(1),
    );
  });

  group('a .glb written from it carries the lines back', () {
    Future<GltfAsset> again(GltfAsset asset) async {
      final writer = GltfWriter(asset);
      final bytes = writer.writeGlb();
      expect(writer.warnings, isEmpty);
      // Bounds on every position accessor, indices the validator accepts.
      expect(await validateGltfExport(bytes), isEmpty);
      return GltfLoader().load(bytes);
    }

    test('beside the triangles, with their colours and indices', () async {
      // Mutation: write no line primitives — the written file has no lines.
      final asset = await GltfLoader().load(_gltf(<int>[4, 1], colored: true));
      final written = await again(asset);
      expect(written.surfaces, hasLength(1));
      final lines = written.lines.single;
      expect(lines.points, isFalse);
      expect(lines.node, 0);
      expect(lines.indices, <int>[0, 1]);
      expect(lines.positions, asset.lines.single.positions);
      expect(lines.colors, asset.lines.single.colors);
    });

    test('indexed as they were', () async {
      final written = await again(
        await GltfLoader().load(_gltf(<int>[1], indices: <int>[2, 0, 1, 2])),
      );
      expect(written.lines.single.indices, <int>[2, 0, 1, 2]);
    });

    test('on a node that draws nothing else, strips and loops as the '
        'segments they draw', () async {
      // Mutation: give a node a mesh only for its surfaces — the lines of a
      // wireframe with no triangles are lost.
      final asset = await GltfLoader().load(_gltf(<int>[3, 2]));
      expect(asset.surfaces, isEmpty);
      final written = await again(asset);
      expect(written.lines.map((l) => l.indices.toList()), <List<int>>[
        <int>[0, 1, 1, 2],
        <int>[0, 1, 1, 2, 2, 0],
      ]);
      expect(written.lines.map((l) => l.node), <int>[0, 0]);
    });

    test('points as points', () async {
      // Mutation: write every set as LINES — the points come back as one
      // segment.
      final written = await again(await GltfLoader().load(_gltf(<int>[0])));
      final points = written.lines.single;
      expect(points.points, isTrue);
      expect(points.indices, <int>[0, 1, 2]);
    });

    test('where the node puts them', () async {
      final written = await again(
        await GltfLoader().load(
          _gltf(<int>[1], translation: <double>[0, 5, 0]),
        ),
      );
      expect(written.lines.single.transform.getTranslation().y, 5.0);
    });
  });

  test('a document with no lines says so by default', () {
    expect(_Plain().lines, isEmpty);
  });

  group('GltfPrimitiveMode.toLineList', () {
    Uint32List of(List<int> v) => Uint32List.fromList(v);

    test('drops a dangling index of a list', () {
      expect(GltfPrimitiveMode.lines.toLineList(of(<int>[0, 1, 2])), <int>[
        0,
        1,
      ]);
    });

    test('draws nothing for a strip of one, and a loop of two both ways', () {
      expect(GltfPrimitiveMode.lineStrip.toLineList(of(<int>[4])), isEmpty);
      expect(GltfPrimitiveMode.lineLoop.toLineList(of(<int>[4, 5])), <int>[
        4,
        5,
        5,
        4,
      ]);
    });

    test('makes no segments of triangles', () {
      expect(
        GltfPrimitiveMode.triangles.toLineList(of(<int>[0, 1, 2])),
        isEmpty,
      );
      expect(GltfPrimitiveMode.lines.isLines, isTrue);
      expect(GltfPrimitiveMode.points.isLines, isFalse);
    });
  });
}

final class _Plain extends ModelDocument {
  @override
  List<ModelSurface> get surfaces => const <ModelSurface>[];

  @override
  List<SurfaceMaterial> get materials => const <SurfaceMaterial>[];

  @override
  List<EncodedImage> get images => const <EncodedImage>[];

  @override
  List<String> get warnings => const <String>[];
}
