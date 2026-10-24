/// An older exporter's `KHR_materials_pbrSpecularGlossiness` material read as
/// metal-rough: a dielectric keeps its diffuse colour, a metal takes its
/// specular colour as its base, glossiness becomes roughness, the diffuse
/// texture becomes the base colour texture, and a file that requires the
/// extension loads.
///
///     dart test test/formats/gltf_spec_gloss_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A one-triangle glTF wearing [material], requiring [required].
Uint8List _gltf(
  Map<String, Object?> material, {
  List<String> required = const <String>[],
}) {
  final positions = Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]);
  final buffer = base64Encode(positions.buffer.asUint8List());
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object?>{
        'asset': <String, Object?>{'version': '2.0'},
        'extensionsUsed': <String>['KHR_materials_pbrSpecularGlossiness'],
        if (required.isNotEmpty) 'extensionsRequired': required,
        'scene': 0,
        'scenes': <Object?>[
          <String, Object?>{
            'nodes': <Object?>[0],
          },
        ],
        'nodes': <Object?>[
          <String, Object?>{'mesh': 0},
        ],
        'meshes': <Object?>[
          <String, Object?>{
            'primitives': <Object?>[
              <String, Object?>{
                'attributes': <String, Object?>{'POSITION': 0},
                'material': 0,
              },
            ],
          },
        ],
        'materials': <Object?>[material],
        'textures': <Object?>[
          <String, Object?>{'source': 0},
          <String, Object?>{'source': 1},
        ],
        'images': <Object?>[
          <String, Object?>{'uri': 'diffuse.png'},
          <String, Object?>{'uri': 'specgloss.png'},
        ],
        'accessors': <Object?>[
          <String, Object?>{
            'bufferView': 0,
            'componentType': 5126,
            'count': 3,
            'type': 'VEC3',
            'min': <Object?>[0, 0, 0],
            'max': <Object?>[1, 1, 0],
          },
        ],
        'bufferViews': <Object?>[
          <String, Object?>{'buffer': 0, 'byteLength': positions.lengthInBytes},
        ],
        'buffers': <Object?>[
          <String, Object?>{
            'byteLength': positions.lengthInBytes,
            'uri': 'data:application/octet-stream;base64,$buffer',
          },
        ],
      }),
    ),
  );
}

Map<String, Object?> _specGloss(Map<String, Object?> fields) =>
    <String, Object?>{
      'extensions': <String, Object?>{
        'KHR_materials_pbrSpecularGlossiness': fields,
      },
    };

void main() {
  test('a dielectric keeps its diffuse colour and its glossiness becomes '
      'roughness', () async {
    // Mutation: read the material as metal-rough defaults, and the chair is
    // white metal.
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseFactor': <double>[0.8, 0.2, 0.1, 0.5],
          'specularFactor': <double>[0.04, 0.04, 0.04],
          'glossinessFactor': 0.75,
        }),
      ),
    );
    final material = asset.materials.single;
    expect(material.metallic, 0.0);
    expect(material.roughness, closeTo(0.25, 1e-9));
    expect(material.baseColor.r, closeTo(0.8, 1e-6));
    expect(material.baseColor.g, closeTo(0.2, 1e-6));
    expect(material.baseColor.b, closeTo(0.1, 1e-6));
    expect(material.baseColor.a, 0.5);
  });

  test('a metal takes its specular colour as its base', () async {
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseFactor': <double>[0.0, 0.0, 0.0, 1.0],
          'specularFactor': <double>[0.95, 0.64, 0.54],
          'glossinessFactor': 0.9,
        }),
      ),
    );
    final material = asset.materials.single;
    expect(material.metallic, greaterThan(0.95));
    expect(material.baseColor.r, closeTo(0.95, 0.03));
    expect(material.baseColor.g, closeTo(0.64, 0.03));
    expect(material.baseColor.b, closeTo(0.54, 0.03));
    expect(material.roughness, closeTo(0.1, 1e-9));
  });

  test('the diffuse texture is the base colour texture, and the '
      'specular-glossiness texture is named as not converted', () async {
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseTexture': <String, Object?>{'index': 0},
          'specularGlossinessTexture': <String, Object?>{'index': 1},
        }),
      ),
    );
    expect(asset.materials.single.baseColorTexture?.imageIndex, 0);
    expect(
      asset.warnings,
      contains(contains('specularGlossinessTexture is not converted')),
    );
  });

  test('a file that requires the extension loads', () async {
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{'glossinessFactor': 0.5}),
        required: <String>['KHR_materials_pbrSpecularGlossiness'],
      ),
    );
    expect(asset.materials.single.roughness, closeTo(0.5, 1e-9));
  });

  test('a metal-rough material beside it wins', () async {
    final asset = await GltfLoader().load(
      _gltf(<String, Object?>{
        'pbrMetallicRoughness': <String, Object?>{
          'metallicFactor': 0.3,
          'roughnessFactor': 0.6,
        },
        ...(_specGloss(<String, Object?>{'glossinessFactor': 1.0})),
      }),
    );
    final material = asset.materials.single;
    expect(material.metallic, 0.3);
    expect(material.roughness, 0.6);
  });
}
