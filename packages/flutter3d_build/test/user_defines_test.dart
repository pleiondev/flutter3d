import 'dart:io';

import 'package:flutter3d_build/convert.dart' show TextureFamily;
import 'package:flutter3d_build/src/user_defines.dart';
import 'package:flutter3d_core/flutter3d_core.dart' show DeviceClass;
import 'package:test/test.dart';

/// The hook's `user_defines` are read strictly: a value that is not one of
/// the choices fails the build naming them, and a key the hook does not
/// read is warned about.
///
/// `textures: bx` used to fall back to the platform's family and
/// `fullShader: true` was never read, both in silence, while the manifest
/// beside them refused an unknown key with its line.
void main() {
  test('a texture family is read, and anything else names the choices', () {
    expect(texturesDefine(null), isNull);
    expect(texturesDefine('bc'), TextureFamily.bc);
    expect(texturesDefine('astc'), TextureFamily.astc);
    // Mutation: fall back to the platform's family again.
    for (final wrong in <Object>['bx', 3, true]) {
      expect(
        () => texturesDefine(wrong),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            allOf(
              contains('$wrong'),
              contains('auto, bc, etc2, astc, universal, basis, none'),
            ),
          ),
        ),
        reason: '$wrong',
      );
    }
  });

  test('device classes are read, and a class there is not names them', () {
    expect(deviceClassesDefine(null), isNull);
    expect(deviceClassesDefine(<Object?>['web']), <DeviceClass>[
      DeviceClass.web,
    ]);
    expect(deviceClassesDefine('phone,desktop'), <DeviceClass>[
      DeviceClass.phone,
      DeviceClass.desktop,
    ]);
    expect(
      () => deviceClassesDefine('phone,tablet'),
      throwsA(
        isA<FormatException>().having(
          (FormatException e) => e.message,
          'message',
          contains('phone, web, desktop'),
        ),
      ),
    );
  });

  test('impellerCompute is a bool or absent, and nothing else', () {
    // Mutation: read anything but true as false, and `impellerCompute: yes`
    // builds without compute and says nothing.
    expect(impellerComputeDefine(null), isFalse);
    expect(impellerComputeDefine(false), isFalse);
    expect(impellerComputeDefine(true), isTrue);
    for (final Object wrong in <Object>['true', 'yes', 1]) {
      expect(
        () => impellerComputeDefine(wrong),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            allOf(contains('$wrong'), contains('impellerCompute: true')),
          ),
        ),
        reason: '$wrong',
      );
    }
  });

  test('a key the hook does not read is a warning naming it', () {
    // Mutation: read only the keys asked for, and `fullShader: true` is a
    // setting nobody is told changes nothing.
    final warnings = unknownUserDefineWarnings('''
name: game
hooks:
  user_defines:
    game:
      textures: bc
      fullShader: true
    other_package:
      anything: 1
''', package: 'game');
    expect(warnings, hasLength(1));
    expect(warnings.single, contains('"fullShader"'));
    expect(warnings.single, contains('fullShaders'));
    expect(unknownUserDefineWarnings('name: game\n', package: 'game'), isEmpty);
    expect(unknownUserDefineWarnings(': not yaml [', package: 'game'), isEmpty);
  });

  test('the keys the hook reads are the ones its warning knows and the '
      'snapshot lists', () {
    // Mutation: read `input.userDefines['textureFamily']` in
    // build_assets.dart and leave `hookUserDefineKeys` alone, and a project
    // still setting `textures:` is told nothing while the setting is
    // ignored; leave the snapshot alone, and the structure rule says so too.
    final read = <String>{
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in RegExp(
            r"userDefines\[\s*'(\w+)'\s*\]",
          ).allMatches(file.readAsStringSync()))
            match[1]!,
    };
    expect(read, hookUserDefineKeys);
    final snapshot = File('api/flutter3d_build.build').readAsLinesSync();
    expect(<String>{
      for (final line in snapshot)
        if (line.startsWith('define ')) line.split(' ')[1],
    }, hookUserDefineKeys);
  });

  test('a key renamed away is warned about, not ignored', () {
    // Mutation: warn only about keys that look like none of the known ones,
    // and `texture: bc`, a project's spelling from before a rename, builds
    // with the platform's family in silence.
    for (final key in hookUserDefineKeys) {
      for (final renamed in <String>[
        key.substring(0, key.length - 1),
        '${key}Old',
        key.toLowerCase() == key ? key.toUpperCase() : key.toLowerCase(),
      ]) {
        final warnings = unknownUserDefineWarnings(
          'name: game\nhooks:\n  user_defines:\n    game:\n'
          '      $renamed: true\n',
          package: 'game',
        );
        expect(warnings, hasLength(1), reason: renamed);
        expect(warnings.single, contains('"$renamed"'));
        expect(warnings.single, contains(key));
      }
    }
  });
}
