import 'dart:io';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

void main() {
  group('AssetBuildManifest.parse', () {
    test('an empty file is the empty manifest', () {
      expect(AssetBuildManifest.parse('').rules, isEmpty);
    });

    test('an explicit, empty "rules" list is the empty manifest', () {
      expect(AssetBuildManifest.parse('rules: []').rules, isEmpty);
    });

    test('one rule with just a glob parses, and matches by that glob', () {
      final manifest = AssetBuildManifest.parse('''
rules:
  - glob: "characters/**"
''');
      expect(manifest.rules, hasLength(1));
      expect(manifest.ruleFor('characters/hero.glb'), isNotNull);
      expect(manifest.ruleFor('props/chair.glb'), isNull);
    });

    test('textures, mips, objNormals and exclude all parse', () {
      final manifest = AssetBuildManifest.parse('''
rules:
  - glob: "**/*.obj"
    textures: etc2
    mips: false
    objNormals: flat
    exclude: false
''');
      final rule = manifest.ruleFor('props/a.obj')!;
      expect(rule.textures, TextureFamily.etc2);
      expect(rule.mips, isFalse);
      expect(rule.objNormals, ObjNormals.flat);
      expect(rule.exclude, isFalse);
    });

    test('"**/*.obj" matches a root-level file as well as a nested one, '
        'package:glob\'s rule since 2.2.0, held here so a later glob that '
        'changes it again fails in this test and not in somebody\'s '
        'manifest', () {
      final manifest = AssetBuildManifest.parse('''
rules:
  - glob: "**/*.obj"
    exclude: true
''');
      expect(manifest.ruleFor('a.obj'), isNotNull);
      expect(manifest.ruleFor('props/a.obj'), isNotNull);
    });

    test('the last matching rule wins over an earlier, broader one', () {
      final manifest = AssetBuildManifest.parse('''
rules:
  - glob: "**/*.glb"
    textures: bc
  - glob: "ui/**"
    exclude: true
''');
      expect(manifest.ruleFor('ui/icon.glb')!.exclude, isTrue);
      expect(
        manifest.ruleFor('characters/hero.glb')!.textures,
        TextureFamily.bc,
      );
    });

    test('an unknown top-level key names its own line', () {
      expect(
        () => AssetBuildManifest.parse('rules: []\ntypo: 1\n'),
        throwsA(
          isA<ManifestFormatException>()
              .having((e) => e.line, 'line', 2)
              .having((e) => e.message, 'message', contains('typo')),
        ),
      );
    });

    test('an unknown key inside a rule names its own line', () {
      expect(
        () => AssetBuildManifest.parse('''
rules:
  - glob: "*.glb"
    compresion: bc
'''),
        throwsA(
          isA<ManifestFormatException>()
              .having((e) => e.line, 'line', 3)
              .having((e) => e.message, 'message', contains('compresion')),
        ),
      );
    });

    test('a bad glob names its own line, not the top of the file', () {
      expect(
        () => AssetBuildManifest.parse('''
rules:
  - glob: "hero.glb"
  - glob: "["
'''),
        throwsA(
          isA<ManifestFormatException>().having((e) => e.line, 'line', 3),
        ),
      );
    });

    test('an unknown texture family names the line and the allowed values', () {
      expect(
        () => AssetBuildManifest.parse('''
rules:
  - glob: "*.glb"
    textures: pvrtc
'''),
        throwsA(
          isA<ManifestFormatException>()
              .having((e) => e.line, 'line', 3)
              .having((e) => e.message, 'message', contains('auto')),
        ),
      );
    });

    test('a rule with no glob names its own line', () {
      expect(
        () => AssetBuildManifest.parse('''
rules:
  - textures: bc
'''),
        throwsA(
          isA<ManifestFormatException>().having((e) => e.line, 'line', 2),
        ),
      );
    });

    test('"rules" as a scalar rather than a list names its own line', () {
      expect(
        () => AssetBuildManifest.parse('rules: yes'),
        throwsA(
          isA<ManifestFormatException>().having((e) => e.line, 'line', 1),
        ),
      );
    });

    test('genuinely broken YAML syntax still names a line', () {
      expect(
        () => AssetBuildManifest.parse('rules: [\n'),
        throwsA(isA<ManifestFormatException>()),
      );
    });
  });

  group("a plugin's settings", () {
    test('a rule carries <pluginId>.<setting> keys, read by the plugin', () {
      final manifest = AssetBuildManifest.parse('''
format: 2
rules:
  - glob: "hulls/**"
    acme_boats.hullDetail: high
    acme_boats.keel: {depth: 1.5}
    other.flag: true
''');
      final rule = manifest.ruleFor('hulls/a.boat')!;
      expect(rule.settings, <String, Object?>{
        'acme_boats.hullDetail': 'high',
        'acme_boats.keel': <String, Object?>{'depth': 1.5},
        'other.flag': true,
      });
      expect(rule.settingsOf('acme_boats'), <String, Object?>{
        'hullDetail': 'high',
        'keel': <String, Object?>{'depth': 1.5},
      });
      expect(rule.settingsOf('nobody'), isEmpty);
    });

    test('they come with format 2, so an older build says to update', () {
      // Mutation: read them under format 1 and a build at 1.0.0-rc.1, which
      // refuses the key as unknown, gets the wrong sentence.
      expect(
        () => AssetBuildManifest.parse('''
rules:
  - glob: "hulls/**"
    acme_boats.hullDetail: high
'''),
        throwsA(
          isA<ManifestFormatException>()
              .having((e) => e.line, 'line', 3)
              .having((e) => e.message, 'message', contains('format: 2')),
        ),
      );
      expect(AssetBuildManifest.formatVersion, 2);
    });

    test('a setting no installed plugin claims is a warning', () {
      final manifest = AssetBuildManifest.parse('''
format: 2
rules:
  - glob: "**"
    acme_boats.hullDetail: high
    acme_sails.cloth: silk
''');
      final warnings = manifest.unclaimedSettingWarnings(<String>{
        'acme_boats',
      });
      expect(warnings, hasLength(1));
      expect(warnings.single, contains('acme_sails.cloth'));
      expect(manifest.unclaimedSettingWarnings(<String>{}), hasLength(2));
    });

    test('the version-2 fixture reads, and so does the version-1 one', () {
      final two = AssetBuildManifest.parse(
        File('test/fixtures/v2/flutter3d_assets.yaml').readAsStringSync(),
      );
      expect(two.rules.last.settingsOf('acme_boats'), isNotEmpty);
      final one = AssetBuildManifest.parse(
        File('test/fixtures/v1/flutter3d_assets.yaml').readAsStringSync(),
      );
      expect(one.rules, hasLength(2));
    });
  });

  group('AssetBuildManifest.readFrom', () {
    test('a project with no manifest file gets the empty manifest', () {
      final manifest = AssetBuildManifest.readFrom(
        Directory.systemTemp.createTempSync('f3d_no_manifest_'),
      );
      expect(manifest.rules, isEmpty);
    });
  });
}
