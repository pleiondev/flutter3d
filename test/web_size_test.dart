// A tool, not a fixed step: nothing it computes is part of a run a
// replay repeats.
// ignore_for_file: flutter3d_lints/step_prefixes_dart_math

/// `tool/web_size.py` counts what a page of the example fetches, gzipped,
/// and fails over the limit: P5's web check, held here on builds made of
/// a few files so the rule is proved without a `flutter build web`.
///
///     dart test test/web_size_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

/// [length] bytes no compressor can shrink, the same every run.
List<int> _noise(int length, int seed) {
  final random = Random(seed);
  return List<int>.generate(length, (_) => random.nextInt(256));
}

const String _shaders = 'assets/flutter3d_generated/shaders';

const List<String> _both = <String>['webgl', 'webgpu'];

/// A build directory with `main.dart.js` of [script] bytes, the bundle of
/// every section, a deferred part, and the file of each section in [own]
/// alone, as the hook writes them.
void _build(
  Directory root,
  String name, {
  required int script,
  List<String> own = const <String>[],
  int part = 300000,
}) {
  final build = Directory('${root.path}/$name')..createSync(recursive: true);
  File('${build.path}/main.dart.js').writeAsBytesSync(_noise(script, 1));
  File(
    '${build.path}/main.dart.js_1.part.js',
  ).writeAsBytesSync(_noise(part, 2));
  Directory('${build.path}/$_shaders').createSync(recursive: true);
  File(
    '${build.path}/$_shaders/flutter3d.f3dshaders',
  ).writeAsBytesSync(_noise(200000, 3));
  for (final section in own) {
    File(
      '${build.path}/$_shaders/flutter3d.$section.f3dshaders',
    ).writeAsBytesSync(_noise(50000, 4));
  }
  // CanvasKit is Flutter's and never counted.
  Directory('${build.path}/canvaskit').createSync();
  File(
    '${build.path}/canvaskit/canvaskit.wasm',
  ).writeAsBytesSync(_noise(100000, 5));
}

Future<ProcessResult> _measure(Directory builds, {int? limit}) =>
    Process.run('python3', <String>[
      'tool/web_size.py',
      '--builds',
      builds.path,
      '--json',
      if (limit != null) ...<String>['--limit', '$limit'],
    ]);

Map<String, Object?> _page(ProcessResult result, String name) =>
    ((jsonDecode(result.stdout as String) as Map<String, Object?>)['pages']!
            as List<Object?>)
        .cast<Map<String, Object?>>()
        .singleWhere((Map<String, Object?> page) => page['page'] == name);

List<String> _files(Map<String, Object?> page) => <String>[
  for (final file in (page['files']! as List<Object?>).cast<Map>())
    file['file'] as String,
];

void main() {
  late Directory builds;
  setUp(() {
    builds = Directory.systemTemp.createTempSync('web_size_');
  });
  tearDown(() => builds.deleteSync(recursive: true));

  test('a page is main.dart.js, its backend\'s own bundle and the physics '
      'wasm, and never a deferred part or CanvasKit', () async {
    // Mutation: count the parts dart2js splits off, or the bundle of every
    // section where the backend's own file is there. The pages grow by the
    // tables a device loads only without a bundle, or by sections it never
    // reads.
    _build(builds, 'webgpu', script: 400000, own: _both);
    _build(builds, 'webgl', script: 300000, own: _both);
    final result = await _measure(builds);
    expect(result.exitCode, 0, reason: '${result.stderr}');

    final webGpu = _page(result, 'WebGPU');
    expect(_files(webGpu), <String>[
      'main.dart.js',
      '$_shaders/flutter3d.webgpu.f3dshaders',
      'packages/flutter3d_physics_native/web/f3d_physics.wasm',
    ]);
    final gzip = webGpu['gzip']! as int;
    // Noise does not compress: the page is its three files' bytes, give or
    // take gzip's framing, and the 300,000-byte part is not among them.
    final wasm = File(
      'packages/flutter3d_physics_native/web/f3d_physics.wasm',
    ).lengthSync();
    expect(gzip, greaterThan(400000 + 50000));
    expect(gzip, lessThan(400000 + 50000 + wasm + 300000));

    // The shipping build in a browser without WebGPU reads WebGL2's file.
    expect(
      _files(_page(result, 'WebGL2 fallback')),
      contains('$_shaders/flutter3d.webgl.f3dshaders'),
    );
  });

  test('a build with no file of its backend\'s own counts the bundle of '
      'every section, which is what the device reads then', () async {
    _build(builds, 'webgpu', script: 1000);
    _build(builds, 'webgl', script: 1000);
    final result = await _measure(builds);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      _files(_page(result, 'WebGL2 only')),
      contains('$_shaders/flutter3d.f3dshaders'),
    );
  });

  test('a page over the limit fails, naming it', () async {
    // Mutation: exit 0 whatever the pages weigh. The check in tool/ci.sh
    // passes a page of any size.
    _build(builds, 'webgpu', script: 400000, own: _both);
    _build(builds, 'webgl', script: 100, own: _both);
    final result = await _measure(builds, limit: 300000);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('the WebGPU page is'));
    expect(result.stderr, contains('over the limit of 300,000'));
  });

  test('no builds is a usage failure, not a pass', () async {
    final result = await _measure(builds);
    expect(result.exitCode, 2);
    expect(result.stderr, contains('no main.dart.js'));
  });
}
