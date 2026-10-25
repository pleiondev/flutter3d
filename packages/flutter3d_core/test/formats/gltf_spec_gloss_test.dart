/// An older exporter's `KHR_materials_pbrSpecularGlossiness` material read as
/// metal-rough: a dielectric keeps its diffuse colour, a metal takes its
/// specular colour as its base, glossiness becomes roughness, the two
/// textures are baked into a base colour and a metal-rough image, and a file
/// that requires the extension loads.
///
///     dart test test/formats/gltf_spec_gloss_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A one-triangle glTF wearing [material] (and [more] materials after it),
/// requiring [required], whose two images are [images] when given.
Uint8List _gltf(
  Map<String, Object?> material, {
  List<String> required = const <String>[],
  List<Uint8List>? images,
  List<Map<String, Object?>> more = const <Map<String, Object?>>[],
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
        'materials': <Object?>[material, ...more],
        'textures': <Object?>[
          <String, Object?>{'source': 0},
          <String, Object?>{'source': 1},
        ],
        'images': <Object?>[
          if (images == null) ...<Object?>[
            <String, Object?>{'uri': 'diffuse.png'},
            <String, Object?>{'uri': 'specgloss.png'},
          ] else
            for (final image in images)
              <String, Object?>{
                'uri': 'data:image/png;base64,${base64Encode(image)}',
              },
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

  test('the diffuse texture alone is the base colour texture', () async {
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseTexture': <String, Object?>{'index': 0},
        }),
      ),
    );
    expect(asset.materials.single.baseColorTexture?.imageIndex, 0);
    expect(asset.materials.single.metallicRoughnessTexture, isNull);
  });

  test('a specular-glossiness texture is converted texel by texel', () async {
    // Mutation: drop the texture with a warning, as the reader once did, and
    // the gold half of the strip reads as red plastic.
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseTexture': <String, Object?>{'index': 0},
          'specularGlossinessTexture': <String, Object?>{'index': 1},
          'glossinessFactor': 0.5,
        }),
        images: <Uint8List>[_diffusePng, _specGlossPng],
      ),
    );
    final material = asset.materials.single;
    expect(asset.warnings, isNot(contains(contains('not converted'))));
    // The factors are baked in.
    expect(material.metallic, 1.0);
    expect(material.roughness, 1.0);
    expect(
      <double>[
        material.baseColor.r,
        material.baseColor.g,
        material.baseColor.b,
        material.baseColor.a,
      ],
      <double>[1, 1, 1, 1],
    );
    final base = decodePng(
      asset.images[material.baseColorTexture!.imageIndex].bytes,
    );
    final metalRough = decodePng(
      asset.images[material.metallicRoughnessTexture!.imageIndex].bytes,
    );
    expect(asset.images, hasLength(4));
    expect((base.width, base.height), (2, 1));
    // Left: red plastic. Its diffuse stays its base colour, it is not metal,
    // and its glossiness (0.8 × 0.5) becomes roughness 0.6.
    expect(base.rgba.sublist(0, 4), _near(<int>[200, 30, 20, 255]));
    expect(metalRough.rgba[2], 0);
    expect(metalRough.rgba[1], closeTo(0.6 * 255, 1.5));
    // Right: gold. Black diffuse, gold specular: a metal whose base is the
    // specular colour, roughness 1 − 1.0 × 0.5.
    expect(metalRough.rgba[6], greaterThan(240));
    expect(metalRough.rgba[5], closeTo(0.5 * 255, 1.5));
    expect(base.rgba.sublist(4, 7), _near(<int>[250, 210, 140], within: 6));
  });

  test(
    'two materials of one pair and one set of factors share one bake',
    () async {
      final material = _specGloss(<String, Object?>{
        'diffuseTexture': <String, Object?>{'index': 0},
        'specularGlossinessTexture': <String, Object?>{'index': 1},
      });
      final asset = await GltfLoader().load(
        _gltf(
          material,
          more: <Map<String, Object?>>[material],
          images: <Uint8List>[_diffusePng, _specGlossPng],
        ),
      );
      expect(asset.images, hasLength(4));
      expect(
        asset.materials.map((m) => m.baseColorTexture!.imageIndex).toSet(),
        <int>{2},
      );
    },
  );

  test('a specular-glossiness texture that does not decode is named as not '
      'converted, and the factors stand', () async {
    final asset = await GltfLoader().load(
      _gltf(
        _specGloss(<String, Object?>{
          'diffuseTexture': <String, Object?>{'index': 0},
          'specularGlossinessTexture': <String, Object?>{'index': 1},
          'glossinessFactor': 0.25,
        }),
      ),
    );
    final material = asset.materials.single;
    expect(material.baseColorTexture?.imageIndex, 0);
    expect(material.metallicRoughnessTexture, isNull);
    expect(material.roughness, closeTo(0.75, 1e-9));
    expect(asset.images, hasLength(2));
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

/// Two texels, sRGB: red plastic, then black (under gold).
final Uint8List _diffusePng = encodeCompressedPng(
  2,
  1,
  Uint8List.fromList(<int>[200, 30, 20, 255, 0, 0, 0, 255]),
);

/// Two texels: a dielectric's 4 % specular (sRGB 56) at glossiness 0.8, then
/// gold's specular at full glossiness.
final Uint8List _specGlossPng = encodeCompressedPng(
  2,
  1,
  Uint8List.fromList(<int>[56, 56, 56, 204, 250, 210, 140, 255]),
);

/// Within [within] levels of [want] in every channel.
Matcher _near(List<int> want, {int within = 3}) => pairwiseCompare(
  want,
  (int w, int got) => (w - got).abs() <= within,
  'within $within levels of',
);
