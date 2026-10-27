/// Every stage in the bundle is GLSL ES 1.00 where Impeller draws through
/// OpenGL ES.
///
///     flutter test test/gles_language_test.dart
///
/// **Impeller's OpenGL ES backend compiles the bundle's `#version 100`
/// text**, and `impellerc` writes it without asking whether GLSL ES 1.00 has
/// what the stage uses. Integer `clamp`, `min`, `max` and `abs`, `%`, the bit
/// operators and array constructors are all GLSL ES 3.00, and SPIRV-Cross
/// writes an array constructor for the zero every local array starts from.
/// The driver refused each such stage when the pipeline was built: on the
/// emulator's swangle the morph and probe stages drew nothing, and a phone on
/// the OpenGL ES path refuses the same text.
///
/// This compiles every stage the manifest names the way the bundle compiles
/// its OpenGL ES entry (`--opengl-es` with `IMPELLER_TARGET_OPENGLES`
/// defined; `--runtime-stage-gles` is near it and not the same text) with the
/// SDK's own `impellerc`, and hands each text to glslang as GLSL ES 1.00. A
/// second test compiles a few stages of every kind as a bundle and holds its
/// OpenGL ES texts to the ones compiled here, so what passes is what the
/// device is handed; the whole manifest as a bundle takes minutes, the few a
/// second or two. glslang is one of the tools `tool/ci.sh` needs; without it
/// this fails rather than skips.
///
/// Mutation: write `clamp(int(t), lo, hi)` back as the OpenGL ES spelling of
/// `F3D_CLAMP_TRUNC` in `flutter3d_shaders`' `lib/int_ops.glsl`, or take the
/// `#ifdef` out of `post/ssao_blur.frag`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_impeller/src/shader_bundle_build.dart';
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

/// The one extension in the text glslang has no table for. Impeller writes
/// it for a stage with more than one output and the drivers it runs on name
/// it; glslang refuses the line and would never reach the rest.
const String _drawBuffers = '#extension GL_EXT_draw_buffers : require';

void main() {
  final shaders = Directory('../flutter3d_shaders/shaders').absolute.path;
  final manifestText = File(
    '$shaders/flutter3d.shaderbundle.json',
  ).readAsStringSync();
  final manifest = jsonDecode(manifestText) as Map<String, Object?>;
  final compiler = impellercPath();
  final shaderLib = File(compiler).parent.uri.resolve('shader_lib').path;

  late Directory scratch;
  setUpAll(() {
    scratch = Directory.systemTemp.createTempSync('f3d_gles100_');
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

  test('every stage compiles as GLSL ES 1.00', () async {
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
      expect(text, startsWith('#version 100'), reason: stage.key);
      final file = File('${scratch.path}/${stage.key}.$kind')
        ..writeAsStringSync(
          const LineSplitter()
              .convert(text)
              .where((line) => line.trim() != _drawBuffers)
              .join('\n'),
        );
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
      '--shader-bundle=$sample',
      '--sl=$out',
      '--include=$shaders',
      '--include=$shaderLib',
    ], workingDirectory: Directory(shaders).parent.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    // A flatbuffer keeps a byte vector as its length and then its bytes, so
    // each `#version 100` text is read whole from the four bytes before it.
    final bytes = File(out).readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    final marker = ascii.encode('#version 100');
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
}
