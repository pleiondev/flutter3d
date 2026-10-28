/// A glTF extension of a vendor's own: every object keeps its raw blocks as
/// `extensionData`, a writer puts them back, and a registered
/// `GltfExtensionReader` makes a file that requires the extension load and
/// is handed each block.
///
///     dart test test/formats/gltf_extension_data_test.dart
///
/// The fixture carries `ACME_wind` on every kind of object, its block
/// saying which (`{"on": "node"}`), and requires it. Each test was written
/// by breaking what it covers; the mutation is named.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

Uint8List _wind() =>
    File('test/formats/fixtures/vendor/acme_wind.gltf').readAsBytesSync();

/// What one call of a reader was handed.
typedef _Read = ({String target, int index, int? mesh, Object? block});

/// A reader of `ACME_wind` that writes down every block it is handed.
final class _WindReader extends GltfExtensionReader {
  _WindReader();

  final List<_Read> reads = <_Read>[];
  final List<GltfAsset> assets = <GltfAsset>[];

  /// The animation's keyframe times, read through the context.
  List<double>? gustTimes;

  @override
  String get extension => 'ACME_wind';

  @override
  void read(GltfExtensionReadContext context) {
    reads.add((
      target: context.target.name,
      index: context.index,
      mesh: context.meshIndex,
      block: context.block,
    ));
    assets.add(context.asset);
    if (context.target == GltfExtensionTarget.camera) {
      context.warn('ACME_wind on a camera blows nothing');
    }
    if (context.target == GltfExtensionTarget.animation) {
      gustTimes = context.readFloats(1);
    }
  }
}

final class _Throws extends GltfExtensionReader {
  const _Throws();

  @override
  String get extension => 'ACME_wind';

  @override
  void read(GltfExtensionReadContext context) =>
      throw StateError('no gusts today');
}

final class _Named extends GltfExtensionReader {
  const _Named(this.extension);

  @override
  final String extension;
}

final class _Source extends AssetSource {
  const _Source(this.bytes);

  final Uint8List bytes;

  @override
  String get key => 'memory:acme_wind.gltf';

  @override
  Future<Uint8List> read(AssetRead request) async => bytes;

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => Uint8List(0);
}

/// [document]'s raw `ACME_wind` blocks, by object, in a fixed order.
Map<String, Object?> _blocksOf(ModelDocument document) => <String, Object?>{
  'root': document.rootExtensions['ACME_wind'],
  'scene': document.sceneExtensionData['ACME_wind'],
  'node': document.nodes[0].extensionData['ACME_wind'],
  'mesh': document.surfaces[0].meshExtensionData['ACME_wind'],
  'primitive': document.surfaces[0].extensionData['ACME_wind'],
  'material': document.materials[0].extensionData['ACME_wind'],
  'texture': document.materials[0].baseColorTexture!.extensionData['ACME_wind'],
  'image': document.images[0].extensionData['ACME_wind'],
  'animation': document.animations[0].extensionData['ACME_wind'],
  'skin': document.skins[0].extensionData['ACME_wind'],
  'camera': document.cameras[0].extensionData['ACME_wind'],
};

const Map<String, Object?> _expected = <String, Object?>{
  'root': <String, Object?>{'on': 'root'},
  'scene': <String, Object?>{'on': 'scene'},
  'node': <String, Object?>{'on': 'node'},
  'mesh': <String, Object?>{'on': 'mesh'},
  'primitive': <String, Object?>{'on': 'primitive'},
  'material': <String, Object?>{'on': 'material'},
  'texture': <String, Object?>{'on': 'texture'},
  'image': <String, Object?>{'on': 'image'},
  'animation': <String, Object?>{'on': 'animation'},
  'skin': <String, Object?>{'on': 'skin'},
  'camera': <String, Object?>{'on': 'camera'},
};

void main() {
  test('a file requiring an extension nobody reads is refused', () async {
    await expectLater(
      GltfLoader().load(_wind()),
      throwsA(
        isA<GltfFormatException>().having(
          (e) => e.message,
          'message',
          contains('ACME_wind'),
        ),
      ),
    );
  });

  test('every object keeps its raw blocks as extensionData', () async {
    // Mutation: dropping `extensions` on any object, as the loader did for
    // all but the root.
    final asset = await GltfLoader(
      extensionReaders: <GltfExtensionReader>[_WindReader()],
    ).load(_wind());
    expect(_blocksOf(asset), _expected);
    // The loader's own blocks are there too, unread: the light the node
    // names is out of range, so the field is null and the block kept.
    expect(asset.nodes[0].lightIndex, isNull);
    expect(
      asset.nodes[0].extensionData['KHR_lights_punctual'],
      <String, Object?>{'light': 7},
    );
    // An object with no `extensions` has an empty map, never null.
    expect(asset.nodes[2].extensionData, isEmpty);
  });

  test('a registered reader is handed each block, in target order, with '
      'the decoded file', () async {
    final reader = _WindReader();
    final asset = await GltfLoader(
      extensionReaders: <GltfExtensionReader>[reader],
    ).load(_wind());
    // Mutation: calling the reader on the root alone.
    expect(reader.reads.map((r) => r.target), <String>[
      'root',
      'scenes',
      'nodes',
      'nodes',
      'meshes',
      'primitives',
      'materials',
      'textures',
      'images',
      'animations',
      'skins',
      'cameras',
    ]);
    // The second node is the mast, index 1; a primitive names its mesh.
    expect(reader.reads[3].index, 1);
    expect(reader.reads[5].mesh, 0);
    expect(reader.reads[2].block, <String, Object?>{'on': 'node'});
    expect(reader.assets.every((a) => identical(a, asset)), isTrue);
    // The file's accessors, through the context.
    expect(reader.gustTimes, <double>[0, 1]);
    expect(asset.warnings, contains('ACME_wind on a camera blows nothing'));
  });

  test('a reader that throws costs a warning, not the file', () async {
    final asset = await GltfLoader(
      extensionReaders: const <GltfExtensionReader>[_Throws()],
    ).load(_wind());
    expect(
      asset.warnings,
      contains(
        'the ACME_wind reader failed on nodes[1]: '
        'Bad state: no gusts today',
      ),
    );
    expect(asset.nodes, hasLength(3));
  });

  test('the writer puts every block back, and the fields win over the '
      'loader\'s own blocks', () async {
    final reader = _WindReader();
    final loader = GltfLoader(extensionReaders: <GltfExtensionReader>[reader]);
    final asset = await loader.load(_wind());
    final written = GltfWriter(asset).writeGlb();
    final json = GlbContainer.parse(written).json;
    // Mutation: a writer that writes `extensionData` nowhere.
    expect(json['extensionsUsed'], contains('ACME_wind'));
    final nodes = json['nodes']! as List<Object?>;
    final sail =
        (nodes[0]! as Map<String, Object?>)['extensions']!
            as Map<String, Object?>;
    expect(sail['ACME_wind'], <String, Object?>{'on': 'node'});
    // Mutation: writing the loader's own blocks back raw. The node has no
    // light, so the file says none.
    expect(sail.containsKey('KHR_lights_punctual'), isFalse);
    expect(json['extensionsUsed'], isNot(contains('KHR_lights_punctual')));

    // Read back, every object has its block again.
    final back = await loader.load(written);
    expect(_blocksOf(back), _expected);
  });

  test(
    'a load through the registry carries its readers to the loader',
    () async {
      final decoders = ModelDecoders();
      final reader = _WindReader();
      decoders.gltfExtensions.add(reader);
      final request = decoders.withDecoders(
        ModelLoadRequest(source: _Source(_wind())),
      );
      expect(request.gltfExtensions, <GltfExtensionReader>[reader]);
      final document = await decodeModel(request);
      expect(_blocksOf(document), _expected);
      expect(reader.reads, hasLength(12));
    },
  );

  test('a reader of an extension the loader reads, or of one taken, is '
      'refused', () {
    final readers = GltfExtensionReaders();
    // Mutation: letting a plugin claim a block the writer writes from the
    // document's own fields.
    expect(
      () => readers.add(const _Named('KHR_lights_punctual')),
      throwsA(isA<PluginException>()),
    );
    final registration = readers.add(const _Named('ACME_wind'));
    expect(
      () => readers.add(const _Named('ACME_wind')),
      throwsA(isA<NameTakenException>()),
    );
    registration.cancel();
    expect(readers.readers, isEmpty);
  });

  test('targets are an open set of the file\'s own words', () {
    expect(
      GltfExtensionTarget.byName('primitives'),
      GltfExtensionTarget.primitive,
    );
    expect(GltfExtensionTarget.byName('samplers'), isNull);
    expect(
      GltfExtensionTarget.camera.index,
      GltfExtensionTarget.values.length - 1,
    );
  });
}
