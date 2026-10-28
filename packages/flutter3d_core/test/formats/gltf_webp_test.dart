/// A GLB whose only images are WebP (`EXT_texture_webp`, required, as
/// glTF-Transform's `webp` command writes it) loads, keeps its texture,
/// writes back the same way, and a decoder that does not read WebP refuses
/// the texture with a sentence that says why. Beside it, the warning an
/// unread extension gets.
///
///     dart test test/formats/gltf_webp_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

const String _fixtures = 'test/formats/fixtures/webp';

Uint8List _fixture(String name) => File('$_fixtures/$name').readAsBytesSync();

final class _Named extends GltfExtensionReader {
  const _Named(this.extension);

  @override
  final String extension;
}

/// The smallest file that names [used] in `extensionsUsed` and nothing else.
Uint8List _using(List<String> used) => GlbContainer.encode(<String, Object?>{
  'asset': <String, Object?>{'version': '2.0'},
  'extensionsUsed': used,
});

void main() {
  group('EXT_texture_webp', () {
    test(
      'a file that requires it loads, and the texture is the WebP',
      () async {
        // Mutation: drop the name from the loader's supported set, and the
        // file is refused whole, as it was.
        final asset = await GltfLoader().load(_fixture('webp_only.glb'));

        expect(asset.warnings, isEmpty);
        final binding = asset.materials.single.baseColorTexture;
        // Mutation: stop falling back to the extension's `source`, and the
        // material loses its texture with a warning.
        expect(binding, isNotNull);
        final bytes = asset.images[binding!.imageIndex].bytes;
        expect(sniffImageMimeType(bytes), 'image/webp');
        expect(bytes, orderedEquals(_fixture('red_4x4.webp')));
      },
    );

    test('a core image beside it still wins', () async {
      // Both are unpacked to RGBA8, so the PNG costs nothing more and is
      // the lossless one. Mutation: ask the extension first.
      final asset = await GltfLoader().load(
        GlbContainer.encode(<String, Object?>{
          'asset': <String, Object?>{'version': '2.0'},
          'extensionsUsed': <Object?>['EXT_texture_webp'],
          'images': <Object?>[
            <String, Object?>{'uri': 'data:image/png;base64,'},
            <String, Object?>{'uri': 'data:image/webp;base64,'},
          ],
          'textures': <Object?>[
            <String, Object?>{
              'source': 0,
              'extensions': <String, Object?>{
                'EXT_texture_webp': <String, Object?>{'source': 1},
              },
            },
          ],
          'materials': <Object?>[
            <String, Object?>{
              'pbrMetallicRoughness': <String, Object?>{
                'baseColorTexture': <String, Object?>{'index': 0},
              },
            },
          ],
        }),
      );
      expect(asset.materials.single.baseColorTexture!.imageIndex, 0);
    });

    test(
      'the writer carries a WebP the way it came, and requires it',
      () async {
        // Core glTF has no room for a WebP `source`. Mutation: write it as
        // the core image, and the extension is gone from the written file.
        final asset = await GltfLoader().load(_fixture('webp_only.glb'));
        final written = GltfWriter(asset).writeGlb();
        final json = GlbContainer.parse(written).json;

        expect(json['extensionsRequired'], contains('EXT_texture_webp'));
        expect(json['extensionsUsed'], contains('EXT_texture_webp'));
        final texture = (json['textures']! as List).single as Map;
        expect(texture.containsKey('source'), isFalse);
        expect(texture['extensions'], <String, Object?>{
          'EXT_texture_webp': <String, Object?>{'source': 0},
        });

        final again = await GltfLoader().load(written);
        expect(again.warnings, isEmpty);
        expect(
          again
              .images[again.materials.single.baseColorTexture!.imageIndex]
              .bytes,
          orderedEquals(_fixture('red_4x4.webp')),
        );
      },
    );

    test('a decoder that does not read WebP refuses it in a sentence', () {
      // Mutation: drop the WebP branch, and the refusal is the generic
      // "the decoder read no image", which names neither the format nor
      // the extension.
      expect(
        uploadEncodedImage(
          FakeBackend(),
          _fixture('red_4x4.webp'),
          decodeImage: (_) async => null,
        ),
        throwsA(
          isA<ImageFormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('WebP'),
              contains('EXT_texture_webp'),
              contains('does not read WebP'),
            ),
          ),
        ),
      );
    });

    test('a decoder that reads WebP uploads it', () async {
      final device = FakeBackend();
      await uploadEncodedImage(
        device,
        _fixture('red_4x4.webp'),
        decodeImage: (_) async => Rgba8Image(
          width: 4,
          height: 4,
          pixels: Uint8List.fromList(<int>[
            for (var i = 0; i < 16; i++) ...<int>[255, 0, 0, 255],
          ]),
        ),
      );
      expect(device.uploadedTextures.single.width, 4);
    });
  });

  group('an extension the loader does not read', () {
    test('is named in one warning each', () async {
      // Mutation: warn about nothing, and a file's structural metadata is
      // dropped in silence.
      final asset = await GltfLoader().load(
        _using(<String>[
          'EXT_structural_metadata',
          'KHR_materials_unlit',
          'ACME_wind',
          'EXT_structural_metadata',
        ]),
      );
      expect(asset.warnings, hasLength(2));
      expect(asset.warnings[0], contains('EXT_structural_metadata'));
      expect(asset.warnings[1], contains('ACME_wind'));
      expect(asset.warnings, everyElement(contains('not read')));
    });

    test('says nothing when a reader reads it', () async {
      // Mutation: count only the loader's own names as read.
      final asset = await GltfLoader(
        extensionReaders: const <GltfExtensionReader>[_Named('ACME_wind')],
      ).load(_using(<String>['ACME_wind']));
      expect(asset.warnings, isEmpty);
    });

    test('says nothing about an extension the loader reads', () async {
      final asset = await GltfLoader().load(
        _using(<String>[...builtInGltfExtensions]),
      );
      expect(asset.warnings, isEmpty);
    });
  });
}
