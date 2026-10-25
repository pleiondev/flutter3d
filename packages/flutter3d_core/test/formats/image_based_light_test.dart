/// `EXT_lights_image_based`, read into `ModelDocument.imageLights` and
/// `sceneImageLight`.
///
///     dart test test/formats/image_based_light_test.dart
///
/// A handwritten glTF with twelve images, one light of two levels turned a
/// quarter about +Y, and a scene that names it: every field is one this
/// test chose. The images are not decoded by the reader, so their bytes are
/// anything.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

Uint8List _gltf({List<Object?>? secondLevel, bool required = true}) {
  final positions = Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]);
  final buffer = base64Encode(positions.buffer.asUint8List());
  final half = math.sqrt(0.5);
  final document = <String, Object?>{
    'asset': <String, Object?>{'version': '2.0'},
    'extensionsUsed': <Object?>['EXT_lights_image_based'],
    if (required) 'extensionsRequired': <Object?>['EXT_lights_image_based'],
    'extensions': <String, Object?>{
      'EXT_lights_image_based': <String, Object?>{
        'lights': <Object?>[
          <String, Object?>{
            'name': 'Studio',
            // A quarter turn about +Y.
            'rotation': <Object?>[0.0, half, 0.0, half],
            'intensity': 2.0,
            'irradianceCoefficients': <Object?>[
              for (var i = 0; i < 9; i++) <Object?>[0.1 * i, 0.2, 0.3],
            ],
            'specularImageSize': 4,
            'specularImages': <Object?>[
              <Object?>[0, 1, 2, 3, 4, 5],
              secondLevel ?? <Object?>[6, 7, 8, 9, 10, 11],
            ],
          },
        ],
      },
    },
    'images': <Object?>[
      for (var i = 0; i < 12; i++)
        <String, Object?>{
          'uri': 'data:image/png;base64,${base64Encode(<int>[i])}',
        },
    ],
    'buffers': <Object?>[
      <String, Object?>{
        'byteLength': 36,
        'uri': 'data:application/octet-stream;base64,$buffer',
      },
    ],
    'bufferViews': <Object?>[
      <String, Object?>{'buffer': 0, 'byteLength': 36},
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
    'meshes': <Object?>[
      <String, Object?>{
        'primitives': <Object?>[
          <String, Object?>{
            'attributes': <String, Object?>{'POSITION': 0},
          },
        ],
      },
    ],
    'nodes': <Object?>[
      <String, Object?>{'mesh': 0},
    ],
    'scenes': <Object?>[
      <String, Object?>{
        'nodes': <Object?>[0],
        'extensions': <String, Object?>{
          'EXT_lights_image_based': <String, Object?>{'light': 0},
        },
      },
    ],
    'scene': 0,
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(document)));
}

void main() {
  test('a file that requires the extension is read, light and scene', () async {
    // Mutation: leave `EXT_lights_image_based` out of the supported set.
    // The file is then refused for requiring it.
    final document = await GltfLoader().load(_gltf());
    expect(document.imageLights, hasLength(1));
    expect(document.sceneImageLight, 0);
    final light = document.imageLights.single;
    expect(light.name, 'Studio');
    expect(light.specularImageSize, 4);
    expect(light.specularImages, <List<int>>[
      <int>[0, 1, 2, 3, 4, 5],
      <int>[6, 7, 8, 9, 10, 11],
    ]);
    expect(light.intensity, 2.0);
    expect(light.irradianceCoefficients, hasLength(9));
    expect(light.irradianceCoefficients[3][0], closeTo(0.3, 1e-9));
    expect(light.irradianceCoefficients[3].sublist(1), <double>[0.2, 0.3]);
    // A quarter turn about +Y carries +Z to +X: the scene's turn.
    expect(light.yaw, closeTo(math.pi / 2, 1e-6));
  });

  test(
    'a level that is not six images ends the chain, with a warning',
    () async {
      final document = await GltfLoader().load(
        _gltf(secondLevel: <Object?>[6, 7, 8], required: false),
      );
      final light = document.imageLights.single;
      expect(light.specularImages, hasLength(1));
      expect(
        document.warnings.where((w) => w.contains('EXT_lights_image_based')),
        isNotEmpty,
      );
    },
  );

  test('the writer carries the light and the scene back out', () async {
    // Mutation: drop `_writeImageLights` from `writeGlb`, and the file
    // written reads back with no light.
    final read = await GltfLoader().load(_gltf());
    final writer = GltfWriter(read);
    final again = await GltfLoader().load(writer.writeGlb());
    expect(again.imageLights, hasLength(1));
    expect(again.sceneImageLight, 0);
    final before = read.imageLights.single;
    final after = again.imageLights.single;
    expect(after.name, before.name);
    expect(after.specularImageSize, before.specularImageSize);
    expect(after.specularImages, before.specularImages);
    expect(after.intensity, before.intensity);
    expect(after.irradianceCoefficients, before.irradianceCoefficients);
    expect(after.yaw, closeTo(before.yaw, 1e-6));
    // The images its levels index travel with it.
    expect(again.images, hasLength(read.images.length));
  });

  test('every other document holds none', () {
    final document = _Plain();
    expect(document.imageLights, isEmpty);
    expect(document.sceneImageLight, isNull);
  });
}

/// A document that says nothing of image-based light.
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
