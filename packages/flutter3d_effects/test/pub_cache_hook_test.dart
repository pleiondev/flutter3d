/// The build hook as an application from pub.dev runs it: on a copy of the
/// package outside the repository, with no `.dart_tool/package_config.json`
/// above it — the pub cache's shape. 1.0.0-rc.3 failed every consumer's
/// `flutter build` there with "no .dart_tool/package_config.json above
/// `<pub cache>`", before a frame; this holds the hook to keeping the bundles
/// the archive carries.
///
///     dart test test/pub_cache_hook_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:hooks/hooks.dart';
import 'package:test/test.dart';

import '../tool/hook/material_bundles.dart';

/// Bytes no compiler writes, so a bundle the hook rebuilt or truncated shows.
final List<int> _shipped = List<int>.filled(64, 7);

/// The package's archive as pub unpacks it, in a temporary directory: its
/// materials, and their bundles when [bundles].
Directory _installed({required bool bundles}) {
  final root = Directory.systemTemp.createTempSync('flutter3d_effects-');
  File('pubspec.yaml').copySync('${root.path}/pubspec.yaml');
  Directory('${root.path}/assets_src').createSync();
  Directory('${root.path}/assets').createSync();
  for (final source in Directory('assets_src').listSync().whereType<File>()) {
    final name = source.uri.pathSegments.last;
    source.copySync('${root.path}/assets_src/$name');
    if (bundles) {
      File('${root.path}/assets/${name.replaceAll('.f3dmat', '.f3dshaders')}')
          .writeAsBytesSync(_shipped);
    }
  }
  return root;
}

/// Runs `hook/build.dart` in its own process, as the Flutter tool does: the
/// hook compiled against the repository's package config, handed [package]
/// as its root and a build input whose output directories are its own.
Future<(ProcessResult, BuildOutput?)> _runHook(Directory package) async {
  final work = Directory.systemTemp.createTempSync('f3d_hook_');
  addTearDown(() => work.deleteSync(recursive: true));
  final shared = Directory('${work.path}/shared')..createSync();
  final builder = BuildInputBuilder()
    ..setupShared(
      packageRoot: package.uri,
      packageName: 'flutter3d_effects',
      outputDirectoryShared: shared.uri,
      outputFile: work.uri.resolve('output.json'),
    )
    ..setupBuildInput()
    ..config.setupBuild(linkingEnabled: false);
  final input = File('${work.path}/input.json')
    ..writeAsStringSync(jsonEncode(builder.build().json));
  final packages = (await Isolate.packageConfig)!.toFilePath();
  final result = await Process.run(Platform.resolvedExecutable, <String>[
    '--packages=$packages',
    File('hook/build.dart').absolute.path,
    '--config=${input.path}',
  ]);
  final output = File('${work.path}/output.json');
  return (
    result,
    output.existsSync()
        ? BuildOutput(
            jsonDecode(output.readAsStringSync()) as Map<String, Object?>,
          )
        : null,
  );
}

void main() {
  late Directory package;
  tearDown(() => package.deleteSync(recursive: true));

  test('the hook keeps the bundles an installed package carries', () async {
    package = _installed(bundles: true);

    final (result, output) = await _runHook(package);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect('${result.stdout}', contains('keeping the bundles already in'));
    // Nothing was read, so nothing is depended on.
    expect(output!.dependencies, isEmpty);
    for (final bundle in Directory('${package.path}/assets').listSync()) {
      expect((bundle as File).readAsBytesSync(), _shipped, reason: bundle.path);
    }
  });

  test('the hook fails naming the bundle when one is missing too', () async {
    package = _installed(bundles: false);

    final (result, _) = await _runHook(package);

    expect(result.exitCode, isNot(0));
    expect(
      '${result.stderr}',
      allOf(
        contains('no compiled bundle at ${package.path}/assets/liquid'),
        contains('no .dart_tool/package_config.json above'),
      ),
    );
  });

  test('buildMaterialBundles says why it compiled nothing', () {
    package = _installed(bundles: true);
    final log = StringBuffer();

    expect(buildMaterialBundles(package, log: log), isEmpty);
    expect(log.toString(), contains('no .dart_tool/package_config.json'));
  });

  test('buildMaterialBundles refuses an install with no bundles', () {
    package = _installed(bundles: false);

    expect(
      () => buildMaterialBundles(package, log: StringBuffer()),
      throwsA(isA<MaterialBuildException>()),
    );
  });

  // A git dependency: the sources without the gitignored bundles, compiled
  // through the application's package config — this repository's here.
  test('buildMaterialBundles compiles through the application\'s config', () {
    package = _installed(bundles: false);

    final sources = buildMaterialBundles(
      package,
      application: Directory.current,
      log: StringBuffer(),
    );

    expect(sources, hasLength(Directory('assets_src').listSync().length));
    for (final bundle in Directory('${package.path}/assets').listSync()) {
      expect((bundle as File).lengthSync(), greaterThan(_shipped.length));
    }
  });
}
