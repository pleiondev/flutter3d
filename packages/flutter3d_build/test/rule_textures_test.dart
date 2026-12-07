/// A manifest rule's `textures:` reaches the asset build, and the build's
/// report says which family each file's images were written in.
///
///     dart test test/rule_textures_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

/// A quad with an opaque 16x16 texture: OBJ, its material and the image.
void _writeTexturedQuad(Directory into, String name) {
  into.createSync(recursive: true);
  File('${into.path}/$name.obj').writeAsStringSync(
    'mtllib $name.mtl\nusemtl skin\n'
    'v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\n'
    'vt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\n'
    'f 1/1 2/2 3/3\nf 1/1 3/3 4/4\n',
  );
  File(
    '${into.path}/$name.mtl',
  ).writeAsStringSync('newmtl skin\nKd 1 1 1\nmap_Kd $name.png\n');
  final texture = img.Image(width: 16, height: 16);
  for (final pixel in texture) {
    pixel
      ..r = pixel.x * 16
      ..g = pixel.y * 16
      ..b = 128
      ..a = 255;
  }
  File('${into.path}/$name.png').writeAsBytesSync(img.encodePng(texture));
}

IOSink _quiet() {
  final controller = StreamController<List<int>>();
  controller.stream.listen((_) {});
  return IOSink(controller);
}

/// The KTX2 format of each image in the `.f3d` at [path]; null for an image
/// that is not KTX2.
List<int?> _formats(String path) => <int?>[
  for (final image in F3dDocument.parse(File(path).readAsBytesSync()).images)
    isKtx2File(image.bytes) ? Ktx2Container.parse(image.bytes).vkFormat : null,
];

void main() {
  late Directory project;
  late String generated;

  setUp(() {
    project = Directory.systemTemp.createTempSync('f3d_rule_textures_');
    _writeTexturedQuad(Directory('${project.path}/assets_src/phone'), 'tile');
    _writeTexturedQuad(Directory('${project.path}/assets_src/plain'), 'card');
    generated = '${project.path}/flutter3d_generated';
  });
  tearDown(() => project.deleteSync(recursive: true));

  test('a rule naming astc writes ASTC, the rest the build\'s own family, and '
      'the report says which', () async {
    // Mutation: convert every file with the build's family, as the build did
    // before rc.3, and the phone tile's image stays a PNG.
    File('${project.path}/flutter3d_assets.yaml').writeAsStringSync('''
rules:
  - glob: "phone/**"
    textures: astc
''');
    final report = await runAssetBuild(
      project,
      textures: TextureFamily.none,
      log: _quiet(),
    );
    expect(report.converted, hasLength(2));

    expect(_formats('$generated/phone/tile.f3d'), <int?>[
      VkFormat.astc4x4UNormBlock,
    ]);
    expect(_formats('$generated/plain/card.f3d'), <int?>[null]);

    final bySource = {
      for (final size in report.sizes) size.source.split('/').last: size,
    };
    expect(bySource['tile.obj']!.textureFamily, TextureFamily.astc);
    expect(bySource['card.obj']!.textureFamily, TextureFamily.none);
    expect(bySource['tile.obj']!.toJson()['textureFamily'], 'astc');
    expect(bySource['tile.obj']!.toString(), contains('astc'));
    expect(jsonEncode(bySource['card.obj']!.toJson()), contains('"none"'));
  });

  test(
    'a rule\'s family is part of the cache: changing it converts again',
    () async {
      // Mutation: stamp the cache with the build's family rather than the
      // rule's, and the second build keeps the ASTC file the rule no longer
      // asks for.
      final manifest = File('${project.path}/flutter3d_assets.yaml');
      manifest.writeAsStringSync(
        'rules:\n  - glob: "phone/**"\n    textures: astc\n',
      );
      await runAssetBuild(project, textures: TextureFamily.none, log: _quiet());
      manifest.writeAsStringSync(
        'rules:\n  - glob: "phone/**"\n    textures: auto\n',
      );
      final again = await runAssetBuild(
        project,
        textures: TextureFamily.none,
        log: _quiet(),
      );
      expect(again.converted, hasLength(1));
      expect(_formats('$generated/phone/tile.f3d'), <int?>[null]);
    },
  );

  test(
    'the report is written beside the cache, with the bytes by family',
    () async {
      // Mutation: write no sizes file, or leave the families out of it, and
      // the web size check has nothing to read.
      File(
        '${project.path}/flutter3d_assets.yaml',
      ).writeAsStringSync('rules:\n  - glob: "phone/**"\n    textures: astc\n');
      final report = await runAssetBuild(
        project,
        textures: TextureFamily.none,
        log: _quiet(),
      );
      final written =
          jsonDecode(File('$generated/$assetSizesFileName').readAsStringSync())
              as Map<String, Object?>;
      expect(written['totalBytes'], report.totalBytes);
      final families = written['textureBytesByFamily']! as Map<String, Object?>;
      expect(families.keys, unorderedEquals(<String>['astc', 'none']));
      expect((written['files']! as List<Object?>), hasLength(2));
      expect(report.toTable(), contains('astc'));
      expect(report.toTable().split('\n').last, startsWith('| all |'));
    },
  );
}
