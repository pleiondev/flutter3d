/// The shipped bundle leaves an application whose own selected bundle
/// replaces it, and stays in every other: the transformer `pubspec.yaml`
/// names on the asset, and the loader reading the empty file as absent.
///
///     flutter test test/shipped_bundle_selection_test.dart
///
/// Mutation: drop the transformer from `pubspec.yaml`, or have
/// `selectShippedBundle` copy whatever it is asked, and an application with
/// a selection ships the full bundle beside it again.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_impeller/src/gpu_loaded_shaders.dart';
import 'package:flutter3d_impeller/src/shipped_bundle_selection.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp;
import 'package:flutter_test/flutter_test.dart';

/// A bundle of one stage with [sections], as the project's hook writes it.
Uint8List _bundle(Iterable<String> sections) {
  final bytes = ShaderBundle(
    name: 'flutter3d',
    sdk: '3.12.0',
    stages: const <ShaderBundleStage>[ShaderBundleStage('Pbr', fragment: true)],
    sections: <String, ByteData>{
      for (final id in sections) id: ByteData.sublistView(Uint8List(4)),
    },
  ).encode();
  return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
}

const String _pubspecWithSelection = '''
name: app
flutter:
  assets:
    - flutter3d_generated/
    - flutter3d_generated/shaders/
''';

const String _pubspecWithout = '''
name: app
flutter:
  assets:
    - flutter3d_generated/
''';

void main() {
  late Directory scratch;
  late Directory project;
  late File shipped;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('shipped_bundle');
    project = Directory('${scratch.path}/my app')..createSync();
    shipped = File('${scratch.path}/flutter3d.shaderbundle')
      ..writeAsBytesSync(List<int>.filled(64, 7));
  });

  tearDown(() => scratch.deleteSync(recursive: true));

  void writeProject({required String pubspec, Uint8List? bundle}) {
    File('${project.path}/pubspec.yaml').writeAsStringSync(pubspec);
    if (bundle != null) {
      File('${project.path}/${EngineBundleStamp.projectAsset}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bundle);
    }
  }

  File select() {
    final output = File('${scratch.path}/out/flutter3d.shaderbundle')
      ..parent.createSync(recursive: true);
    selectShippedBundle(input: shipped, output: output, project: project);
    return output;
  }

  test('an application with a selection ships the shipped bundle empty', () {
    writeProject(
      pubspec: _pubspecWithSelection,
      bundle: _bundle(<String>[ShaderBundle.impellerSection]),
    );
    final output = select();
    expect(output.lengthSync(), 0);
    // The depfile names what the answer read, spaces escaped, so turning
    // the selection off transforms again.
    final depfile = File('${output.path}.d').readAsStringSync();
    expect(depfile, contains(r'my\ app/pubspec.yaml'));
    expect(depfile, contains('my\\ app/${EngineBundleStamp.projectAsset}'));
  });

  test('an application without the hook ships the shipped bundle whole', () {
    writeProject(pubspec: _pubspecWithout);
    expect(select().readAsBytesSync(), shipped.readAsBytesSync());
  });

  test('a bundle the pubspec does not list does not replace it', () {
    writeProject(
      pubspec: _pubspecWithout,
      bundle: _bundle(<String>[ShaderBundle.impellerSection]),
    );
    expect(select().lengthSync(), 64);
  });

  test('a bundle written for the web alone does not replace it', () {
    writeProject(
      pubspec: _pubspecWithSelection,
      bundle: _bundle(<String>[ShaderBundle.webglSection]),
    );
    expect(select().lengthSync(), 64);
  });

  test('bytes that are not a bundle do not replace it', () {
    writeProject(
      pubspec: _pubspecWithSelection,
      bundle: Uint8List.fromList(<int>[1, 2, 3]),
    );
    expect(select().lengthSync(), 64);
  });

  test('the shipped asset names the transformer, and it runs', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec,
      contains(
        '    - path: assets/shaders/flutter3d.shaderbundle\n'
        '      transformers:\n'
        '        - package: flutter3d_impeller:shipped_bundle\n',
      ),
    );
    // Flutter's own call, in the application's directory.
    writeProject(
      pubspec: _pubspecWithSelection,
      bundle: _bundle(<String>[ShaderBundle.impellerSection]),
    );
    final output = '${scratch.path}/run.shaderbundle';
    // The test runs in flutter_tester; the transformer runs on the VM.
    final dart = switch (Platform.environment['FLUTTER_ROOT']) {
      final String root
          when File('$root/bin/cache/dart-sdk/bin/dart').existsSync() =>
        '$root/bin/cache/dart-sdk/bin/dart',
      _ => 'dart',
    };
    final result = Process.runSync(dart, <String>[
      '--packages=${File('../../.dart_tool/package_config.json').absolute.path}',
      File('bin/shipped_bundle.dart').absolute.path,
      '--input=${shipped.path}',
      '--output=$output',
    ], workingDirectory: project.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(File(output).lengthSync(), 0);
  }, skip: !File('../../.dart_tool/package_config.json').existsSync());

  test('the loader reads an empty shipped bundle as absent', () async {
    await expectLater(
      loadEngineShaderLibrary(
        'packages/flutter3d_impeller/assets/shaders/flutter3d.shaderbundle',
        load: (String key) async =>
            key == EngineBundleStamp.projectAsset ? null : ByteData(0),
        running: '3.12.0',
      ),
      throwsA(
        isA<ShaderBundleException>().having(
          (ShaderBundleException e) => e.reason,
          'reason',
          contains("is in the application's assets"),
        ),
      ),
    );
  });
}
