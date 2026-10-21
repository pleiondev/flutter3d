/// A glTF primitive that is not triangles is named when it is left out.
///
///     dart test test/formats/gltf_primitive_mode_test.dart
///
/// `MeshData` is a triangle list, so lines and points have nowhere to go yet;
/// a CAD export carries its edges that way, and a model that loads with its
/// edges gone and nothing said looks like a bug in the model.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A `.gltf` of one mesh whose primitives draw three points in [modes].
Uint8List _gltf(List<int> modes) {
  final positions = Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]);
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
          'count': 3,
          'type': 'VEC3',
          'min': <double>[0, 0, 0],
          'max': <double>[1, 1, 0],
        },
      ],
      'meshes': <Object?>[
        <String, Object?>{
          'primitives': <Object?>[
            for (final mode in modes)
              <String, Object?>{
                'attributes': <String, Object?>{'POSITION': 0},
                'mode': mode,
              },
          ],
        },
      ],
      'nodes': <Object?>[
        <String, Object?>{'mesh': 0},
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
  test('a lines primitive loads, and an issue names it', () async {
    // Mutation: skip a non-triangle primitive without a word — the surface
    // list is still the triangle alone, and nothing names `lines`.
    final asset = await GltfLoader().load(_gltf(<int>[4, 1]));
    expect(asset.surfaces, hasLength(1));
    expect(
      asset.warnings.where((String w) => w.contains('lines')),
      hasLength(1),
      reason: '${asset.warnings}',
    );
  });

  test(
    'each topology that makes no triangles is named by its own name',
    () async {
      final asset = await GltfLoader().load(_gltf(<int>[0, 2, 3]));
      expect(asset.surfaces, isEmpty);
      for (final name in <String>['points', 'lineLoop', 'lineStrip']) {
        expect(
          asset.warnings.where((String w) => w.contains(' $name;')),
          hasLength(1),
          reason: '$name in ${asset.warnings}',
        );
      }
    },
  );
}
