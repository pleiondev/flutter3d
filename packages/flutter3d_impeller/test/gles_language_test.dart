/// Every stage in the bundle is GLSL ES 3.00 where Impeller draws through
/// OpenGL ES, and asks for no extension to name a level.
///
///     flutter test test/gles_language_test.dart
///
/// **Impeller's OpenGL ES backend compiles the bundle's own text**, and what
/// `impellerc` writes by default is GLSL ES 1.00, where sampling a named level
/// in a fragment stage is `GL_EXT_shader_texture_lod`. Mesa does not have it,
/// so on Linux every stage that names a level, the lit surfaces and the
/// composite among them, was refused when its pipeline was built and drew
/// nothing. The bundle is built at 3.00 (`impellercGlesVersionFlag`).
///
/// This compiles every stage the manifest names the way the bundle compiles
/// its OpenGL ES entry (`--opengl-es` with `IMPELLER_TARGET_OPENGLES`
/// defined; `--runtime-stage-gles` is near it and not the same text) with the
/// SDK's own `impellerc`, and hands each text to glslang. A second test
/// compiles a few stages of every kind as a bundle and holds its OpenGL ES
/// texts to the ones compiled here, so what passes is what the device is
/// handed; the whole manifest as a bundle takes minutes, the few a second or
/// two. glslang is one of the tools `tool/ci.sh` needs; without it this fails
/// rather than skips.
///
/// Mutation: drop `impellercGlesVersionFlag` from the arguments of either
/// compile here, or from `tool/build_shaders.sh`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_impeller/src/shader_bundle_build.dart';
import 'package:flutter3d_shaders/compile.dart' show impellercGlesVersionFlag;
import 'package:flutter_test/flutter_test.dart';

/// Stages of every kind the bundle check compiles: a vertex stage that
/// morphs, a lit surface with area lights, a post pass with local arrays and
/// one with integer clamps, and the stage that writes its own depth.
const List<String> _bundleSample = <String>[
  'MeshVertex',
  'Pbr',
  'TemporalResolve',
  'Ssao',
  'ShadowCopy',
];

void main() {
  final shaders = Directory('../flutter3d_shaders/shaders').absolute.path;
  final manifestText = File('$shaders/flutter3d.shaderbundle.json')
      .readAsStringSync();
  final manifest = jsonDecode(manifestText) as Map<String, Object?>;
  final compiler = impellercPath();
  final shaderLib = File(compiler).parent.uri.resolve('shader_lib').path;

  late Directory scratch;
  setUpAll(() {
    scratch = Directory.systemTemp.createTempSync('f3d_gles300_');
  });
  tearDownAll(() => scratch.deleteSync(recursive: true));

  /// [run] over [items], as many at once as the machine has processors.
  Future<List<R>> pooled<T, R>(
    List<T> items,
    Future<R> Function(T item) run,
  ) async {
    final results = List<R?>.filled(items.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final index = next++;
        results[index] = await run(items[index]);
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < Platform.numberOfProcessors; i++) worker(),
    ]);
    return results.cast<R>();
  }

  /// Every stage's OpenGL ES text, by name, compiled once for both tests.
  late final Future<Map<String, String>> glesTexts = () async {
    final stages = manifest.entries.toList();
    final texts = await pooled(stages, (stage) async {
      final entry = stage.value! as Map<String, Object?>;
      final kind = entry['type'] == 'vertex' ? 'vert' : 'frag';
      final file = (entry['file']! as String).replaceFirst('shaders/', '');
      final out = '${scratch.path}/${stage.key}.gles';
      final result = await Process.run(compiler, <String>[
        '--opengl-es',
        impellercGlesVersionFlag,
        '--define=IMPELLER_TARGET_OPENGLES',
        '--input=$shaders/$file',
        '--sl=$out',
        '--spirv=${scratch.path}/${stage.key}.spv',
        '--include=$shaderLib',
        '--include=$shaders',
        '--input-type=$kind',
      ]);
      expect(result.exitCode, 0, reason: '${stage.key}: ${result.stderr}');
      return File(out).readAsStringSync();
    });
    return <String, String>{
      for (var i = 0; i < stages.length; i++) stages[i].key: texts[i],
    };
  }();

  test('every stage compiles as GLSL ES 3.00', () async {
    final glslang = Process.runSync('glslangValidator', <String>['--version']);
    expect(
      glslang.exitCode,
      0,
      reason: 'glslangValidator is not on PATH; tool/ci.sh needs it too',
    );
    final texts = await glesTexts;
    expect(texts, hasLength(manifest.length));
    final refusals = await pooled(texts.entries.toList(), (stage) async {
      final entry = manifest[stage.key]! as Map<String, Object?>;
      final kind = entry['type'] == 'vertex' ? 'vert' : 'frag';
      final text = stage.value;
      expect(text, startsWith('#version 300 es'), reason: stage.key);
      expect(
        text,
        isNot(contains('GL_EXT_shader_texture_lod')),
        reason: stage.key,
      );
      final file = File('${scratch.path}/${stage.key}.$kind')
        ..writeAsStringSync(text);
      final result = await Process.run('glslangValidator', <String>[
        '-S',
        kind,
        file.path,
      ]);
      if (result.exitCode == 0) return null;
      final errors = const LineSplitter()
          .convert('${result.stdout}')
          .where((line) => line.startsWith('ERROR'))
          .take(3)
          .join(' / ');
      return '${stage.key} (${entry['file']}): $errors';
    });
    expect(refusals.whereType<String>(), isEmpty);
  });

  test('the bundle hands OpenGL ES the texts checked above', () async {
    final out = '${scratch.path}/sample.shaderbundle';
    final sample = jsonEncode(<String, Object?>{
      for (final name in _bundleSample) name: manifest[name],
    });
    final result = await Process.run(compiler, <String>[
      impellercGlesVersionFlag,
      '--shader-bundle=$sample',
      '--sl=$out',
      '--include=$shaders',
      '--include=$shaderLib',
    ], workingDirectory: Directory(shaders).parent.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    // A flatbuffer keeps a byte vector as its length and then its bytes, so
    // each `#version 300 es` text is read whole from the four bytes before it.
    final bytes = File(out).readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    final marker = ascii.encode('#version 300 es');
    final inBundle = <String>[];
    for (var i = 4; i + marker.length <= bytes.length; i++) {
      var match = true;
      for (var j = 0; j < marker.length && match; j++) {
        match = bytes[i + j] == marker[j];
      }
      if (!match) continue;
      final length = data.getUint32(i - 4, Endian.little);
      inBundle.add(latin1.decode(bytes.sublist(i, i + length)));
      i += length - 1;
    }
    final texts = await glesTexts;
    expect(inBundle, hasLength(_bundleSample.length));
    expect(inBundle.toSet(), <String>{
      for (final name in _bundleSample) texts[name]!,
    });
  });

  // The shell script cannot read the constant, so it is held to it.
  test('tool/build_shaders.sh builds at the same version', () {
    expect(
      File('tool/build_shaders.sh').readAsStringSync(),
      contains(impellercGlesVersionFlag),
    );
  });
}
