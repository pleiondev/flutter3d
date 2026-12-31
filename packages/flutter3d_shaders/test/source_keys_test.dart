/// [loadShaders] spells its keys as the manifest does, on any platform.
library;

import 'dart:io';

import 'package:flutter3d_shaders/compile.dart';
import 'package:test/test.dart';

void main() {
  late Directory project;

  setUp(() => project = Directory.systemTemp.createTempSync('f3d_keys'));
  tearDown(() => project.deleteSync(recursive: true));

  void write(String path, String content) => File('${project.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  // Windows lists a nested file with a backslash. On Windows the name below is
  // a file in a folder; elsewhere it is one file whose name holds the
  // backslash. Either way the listing hands `loadShaders` what Windows would.
  //
  // Mutation: drop the `replaceAll` in `loadShaders`; the manifest's
  // `lighting/unlit.frag` is no longer found and this throws a StateError.
  test('a listing with backslashes is keyed with slashes', () {
    write(
      '.dart_tool/package_config.json',
      '{"packages": [{"name": "flutter3d_shaders", "rootUri": "../"}]}',
    );
    Directory('${project.path}/shaders/lighting').createSync(recursive: true);
    write(r'shaders/lighting\unlit.frag', 'void main() {}');
    write(
      'shaders/flutter3d.shaderbundle.json',
      '{"Unlit": {"type": "fragment", '
          '"file": "shaders/lighting/unlit.frag"}}',
    );

    final shaders = loadShaders(from: project.path);

    expect(shaders.sources.keys, ['lighting/unlit.frag']);
    expect(shaders.stages['Unlit']!.file, 'lighting/unlit.frag');
  });
}
