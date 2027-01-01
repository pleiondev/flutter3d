/// `ap-06`'s real logic — compiling this package's own shader bundle
/// through `impellerc` — kept apart from `hook/build.dart`'s
/// `BuildInput`/`BuildOutputBuilder` and from `bin/build_shader_bundle.dart`'s
/// argument parsing, for the same reason `ap-05`'s `runAssetBuild` sits
/// apart from `buildAssets`: a plain `Directory` is what a test can hand it
/// directly, and what both real callers actually have once they have found
/// their own package root.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show BackendId, ShaderCompileException, ShaderDiagnostic;
import 'package:flutter3d_shaders/compile.dart'
    show engineRevisionAt, impellercGlesVersionFlag;
import 'package:flutter3d_shaders/kernel.dart'
    show ComputeKernel, engineKernels;
import 'package:meta/meta.dart';

import 'engine_bundle_writer.dart';
import 'shader_bundle_build_exception.dart';

export 'shader_bundle_build_exception.dart';

/// Where the compiled bundle lives inside this package, relative to its own
/// root — the path `pubspec.yaml` lists under `flutter.assets` and the path
/// `loadEngineShaderLibrary` falls back to at run time. One spelling, because
/// the three have to agree.
const String bundlePath = 'assets/shaders/flutter3d.shaderbundle';

/// Compiles `flutter3d_shaders`'s own manifest into
/// `<packageRoot>/assets/shaders/flutter3d.shaderbundle` through
/// `impellerc`, in the engine's container with the SDK it was compiled on
/// ([stampedEngineBundle]), and returns the sources it read — the manifest
/// and every GLSL file under `flutter3d_shaders/shaders/` — so a caller with a build
/// hook's own dependency list can declare them.
///
/// **Returns an empty list, having compiled nothing, when the GLSL sources
/// are not reachable from [packageRoot] but a bundle is already sitting
/// there.** That is not a fallback for a broken checkout, it is the normal
/// case for everybody who is not working on this engine: a package
/// installed from pub.dev carries [bundlePath] inside its own archive
/// (`flutter.assets` lists it), and it sits in the pub cache, where there
/// is no `.dart_tool/package_config.json` above it and never will be. 0.7.0
/// shipped without this branch and failed every consumer's `flutter test`,
/// `flutter run` and `flutter build` alike, before a single frame — the
/// hook tried to compile a bundle the archive already contained, and could
/// not find the sources to compile it from.
///
/// The check is "can I see the GLSL", not "does a bundle exist", so a
/// checkout that *can* see it still recompiles on every shader edit.
///
/// **[compute] compiles the engine's compute stages in as well** — the
/// `impellerCompute` user define, 1.0.0-rc.4 — each kernel of
/// `engineKernels` translated to GLSL (`ComputeKernel.toGlsl`) and handed
/// to `impellerc` beside the drawing stages, but only where the SDK's
/// flutter_gpu has the compute pass to run them ([sdkHasComputePass]).
/// Elsewhere the bundle is built without them and the log says why, so the
/// same pubspec builds on Flutter stable and the device there refuses
/// compute by name.
Future<List<Uri>> buildShaderBundle({
  required Directory packageRoot,
  IOSink? log,
  bool compute = false,
}) async {
  final sink = log ?? stdout;
  final outFile = File('${packageRoot.path}/$bundlePath');

  final File manifest;
  final Directory shadersRoot;
  try {
    shadersRoot = resolvePackageRoot('flutter3d_shaders', packageRoot);
    manifest = File('${shadersRoot.path}/shaders/flutter3d.shaderbundle.json');
    if (!manifest.existsSync()) {
      throw ShaderBundleBuildException('no manifest at ${manifest.path}');
    }
  } on ShaderBundleBuildException catch (error) {
    if (!outFile.existsSync()) rethrow;
    sink.writeln(
      'flutter3d_impeller: keeping the bundle already at ${outFile.path} — '
      'the GLSL sources are not reachable from here (${error.message}), '
      'which is what an installed package looks like from inside the pub '
      'cache.',
    );
    return const <Uri>[];
  }

  final sdkRoot = _flutterSdkRoot();
  final platform = _hostArtifactPlatform(sdkRoot);
  final impellerc = File(
    '$sdkRoot/bin/cache/artifacts/engine/$platform/$impellercName',
  );
  if (!impellerc.existsSync()) {
    throw ShaderBundleBuildException(
      'impellerc not found at ${impellerc.path} — run "flutter precache" '
      'for this platform',
    );
  }
  final shaderLib = '$sdkRoot/bin/cache/artifacts/engine/$platform/shader_lib';

  outFile.parent.createSync(recursive: true);

  final compiled = File('${outFile.path}.impellerc');
  final drawing = manifest.readAsStringSync();
  final withCompute = compute && sdkHasComputePass(sdkRoot);
  if (compute && !withCompute) {
    sink.writeln(
      'flutter3d_impeller: impellerCompute is set, and this Flutter\'s '
      'flutter_gpu has no compute pass (flutter/flutter#193805; Flutter beta '
      'from 3.51), so the bundle is built without its compute stages and '
      'the device refuses compute by name.',
    );
  }
  final manifestText = withCompute
      ? withComputeStages(
          drawing,
          Directory(
            '${packageRoot.path}/.dart_tool/flutter3d_impeller/compute',
          ),
        )
      : drawing;
  final result = await Process.run(impellerc.path, <String>[
    impellercGlesVersionFlag,
    '--shader-bundle=$manifestText',
    '--sl=${compiled.path}',
    '--include=${shadersRoot.path}/shaders',
    '--include=$shaderLib',
  ], workingDirectory: shadersRoot.path);

  if (result.exitCode != 0) {
    throw ShaderBundleBuildException(
      'impellerc failed (${result.exitCode}):\n${result.stderr}',
      cause: impellercRefusal('${result.stderr}', bundle: manifest.path),
    );
  }

  // Amendment 4: the output goes into the engine's own container with the
  // SDK it was compiled on, so the copy this package ships is a fallback a
  // device can check rather than bytes it has to trust.
  final bytes = stampedEngineBundle(
    compiled.readAsBytesSync(),
    manifest: manifestText,
    dart: runningDart,
    engine: engineRevisionAt(sdkRoot),
  );
  compiled.deleteSync();
  outFile.writeAsBytesSync(
    bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
  );

  sink.writeln(
    'flutter3d_impeller: shader bundle written to ${outFile.path} '
    '(${outFile.lengthSync()} bytes)',
  );

  return <Uri>[
    manifest.uri,
    for (final entity in Directory(
      '${shadersRoot.path}/shaders',
    ).listSync(recursive: true))
      if (entity is File) entity.uri,
    // The kernels' one source, which the compute stages are translated from.
    if (withCompute)
      File('${shadersRoot.path}/lib/src/engine_kernels.dart').absolute.uri,
  ];
}

/// The `impellerCompute` user define's value: false when it is not set.
/// Throws a [ShaderBundleBuildException] naming the choices for a value that
/// is not a bool, so a `yes` or a `"true"` is said rather than read as no.
bool impellerComputeOf(Object? value) => switch (value) {
  null => false,
  final bool on => on,
  _ => throw ShaderBundleBuildException(
    'the user define "impellerCompute: $value" is not a bool; write '
    'impellerCompute: true or leave it out',
  ),
};

/// Whether the Flutter SDK at [sdkRoot] carries flutter_gpu's compute pass
/// (flutter/flutter#193805): its `ComputePass` source is in the SDK's copy
/// of the package. The build asks the SDK it compiles with, as the device
/// asks the context it runs on.
bool sdkHasComputePass(String sdkRoot) =>
    File('$sdkRoot/bin/cache/pkg/flutter_gpu/lib/src/compute_pass.dart')
        .existsSync();

/// [drawing], the engine's bundle manifest, with one `compute` entry for
/// each of [kernels] (`engineKernels` when not given), whose GLSL is
/// written into [into] as `<name>.comp`: what `impellerc` compiles when
/// the `impellerCompute` user define is set.
@visibleForTesting
String withComputeStages(
  String drawing,
  Directory into, {
  Iterable<ComputeKernel>? kernels,
}) {
  into.createSync(recursive: true);
  final entries = Map<String, Object?>.of(
    jsonDecode(drawing) as Map<String, Object?>,
  );
  for (final kernel in kernels ?? engineKernels.values) {
    final source = File('${into.path}/${kernel.name}.comp')
      ..writeAsStringSync(kernel.toGlsl());
    entries[kernel.name] = <String, Object?>{
      'type': 'compute',
      'file': source.absolute.path,
    };
  }
  return jsonEncode(entries);
}

/// The Dart this build runs on, as a bundle's header carries it: the token
/// `runningSdk` reads on the device that loads the bundle.
String get runningDart => Platform.version.split(' ').first;

/// What `impellerc` said when it refused [bundle], as a
/// [ShaderCompileException]: its log whole, and each error it placed as a
/// [ShaderDiagnostic] — `impellerc` writes glslang's
/// `file:line:column: error: message` — with the stage taken from the
/// file's extension when every error names the same kind.
ShaderCompileException impellercRefusal(String log, {required String bundle}) {
  final diagnostics = ShaderDiagnostic.parseLog(log);
  final stages = <String?>{
    for (final line in log.split('\n'))
      if (RegExp(r'\.(vert|frag|comp)(?:\.glsl)?:\d+').firstMatch(line)
          case final m?)
        switch (m[1]) {
          'vert' => 'vertex',
          'frag' => 'fragment',
          _ => 'compute',
        },
  };
  return ShaderCompileException(
    shader: bundle,
    backend: 'Impeller',
    log: log.trim(),
    target: BackendId.impeller,
    stage: stages.length == 1 ? stages.single : null,
    diagnostics: diagnostics,
  );
}

/// Resolves another workspace package's own root directory by reading
/// `.dart_tool/package_config.json` directly — the same file, read the
/// same way, as `tool/package_root.dart` already reads it for
/// `build_shaders.sh`'s own `-P`/`sources.txt` resolution, ported here
/// rather than shared, because a `tool/` script is not a package this one
/// can depend on.
///
/// **Not `Isolate.resolvePackageUri`, and that was a real finding, not a
/// style choice.** It works from `hook/build.dart` and from
/// `bin/build_shader_bundle.dart` alike, but throws `Unsupported operation:
/// Isolate.resolvePackageUriSync` inside `flutter_test`'s own test
/// environment — found by writing the test this function's own suite
/// needed and watching it fail there specifically, not in either real
/// caller. Reading the JSON directly has no such gap: it is the same file
/// pub already writes for every consumer of this package, workspace member
/// or not.
///
/// **[from] decides what this can see, and it is not always a project.**
/// `flutter3d_impeller` names `flutter3d_shaders` as a real dependency (see
/// its pubspec), so a consumer's own `package_config.json` does list it —
/// but a build hook is handed *this package's* root, and for an installed
/// package that root is in the pub cache, with nothing but `hosted/pub.dev/`
/// above it. This finds no config there, by design: reaching sideways into
/// the consuming project's config would find the GLSL and then compile into
/// somebody's read-only pub cache, when the archive already carries the
/// compiled bundle. [buildShaderBundle] treats the failure as the answer.
Directory resolvePackageRoot(String packageName, Directory from) {
  final configFile = _findPackageConfig(from);
  if (configFile == null) {
    throw ShaderBundleBuildException(
      'no .dart_tool/package_config.json at or above ${from.path} — has '
      '"flutter pub get" run?',
    );
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(configFile.readAsStringSync());
  } on FormatException catch (error, stack) {
    Error.throwWithStackTrace(
      ShaderBundleBuildException('${configFile.path}: ${error.message}'),
      stack,
    );
  }
  if (decoded is! Map<String, Object?> || decoded['packages'] is! List) {
    throw ShaderBundleBuildException(
      '${configFile.path} is not a package config',
    );
  }

  for (final entry in decoded['packages']! as List<Object?>) {
    if (entry is! Map<String, Object?> || entry['name'] != packageName) {
      continue;
    }
    final rootUri = entry['rootUri'];
    if (rootUri is! String) {
      throw ShaderBundleBuildException(
        'package "$packageName" has no string "rootUri" in '
        '${configFile.path}',
      );
    }
    // A relative rootUri resolves against package_config.json's own
    // location — workspace members read as `../../packages/foo` — while
    // an absolute `file:` URI (the pub cache) resolves to itself.
    final resolved = Uri.file(configFile.absolute.path).resolve(rootUri);
    var path = resolved.toFilePath();
    if (path.length > 1 && path.endsWith(Platform.pathSeparator)) {
      path = path.substring(0, path.length - 1);
    }
    return Directory(path);
  }

  throw ShaderBundleBuildException(
    'package "$packageName" is not in ${configFile.path} — is it a '
    'dependency, and has "flutter pub get" run since it was added?',
  );
}

/// Walks up from [start] looking for `.dart_tool/package_config.json` — a
/// workspace has exactly one, at the workspace root, not one per member.
File? _findPackageConfig(Directory start) {
  var directory = start.absolute;
  if (directory.existsSync()) {
    directory = Directory(directory.resolveSymbolicLinksSync());
  }
  while (true) {
    final candidate = File(
      '${directory.path}${Platform.pathSeparator}.dart_tool'
      '${Platform.pathSeparator}package_config.json',
    );
    if (candidate.existsSync()) return candidate;

    final parent = directory.parent;
    if (parent.path == directory.path) return null;
    directory = parent;
  }
}

/// The Flutter SDK root, derived from the executable actually running this
/// process rather than from `flutter` on PATH or `$FLUTTER_ROOT`.
///
/// **Proven empirically, not assumed — twice.** A real `flutter build
/// macos -v` on a throwaway project showed `Platform.resolvedExecutable`
/// pointing at `<flutter_root>/bin/cache/dart-sdk/bin/dart` and
/// `$FLUTTER_ROOT` unset — hooks do not inherit it, so `tool/
/// build_shaders.sh`'s own `flutter --version --machine` fallback has
/// nothing to read from a hook. Writing this function's own test then
/// found the second shape: `flutter test` does not run under that Dart VM
/// at all — it runs under `flutter_tester`, the engine's own headless
/// embedder, under the same SDK's `bin/cache/artifacts/engine/` as
/// `impellerc` itself. Both are real, both are checked.
String _flutterSdkRoot() => flutterSdkRootFrom(Platform.resolvedExecutable);

/// Where this SDK's `impellerc` is, for tools and tests that compile a stage
/// on their own: the same path [buildShaderBundle] runs.
String impellercPath() {
  final sdkRoot = _flutterSdkRoot();
  return '$sdkRoot/bin/cache/artifacts/engine/'
      '${_hostArtifactPlatform(sdkRoot)}/$impellercName';
}

/// The parsing half of [_flutterSdkRoot], taking the executable path rather
/// than reading [Platform.resolvedExecutable] itself — the only way a test
/// hands this the Windows shape without running on Windows to get one.
///
/// **A third empirical shape, not assumed either.** GitHub's own
/// `windows-latest` runner exposes a path with backslashes and a `.exe`
/// suffix on both names — `dart.exe`, `flutter_tester.exe` — that the two
/// forward-slash markers below never matched, which is a hook that throws on
/// every Windows build rather than one that occasionally gets the root
/// wrong. Matched against a slash-normalised copy so one pair of markers
/// covers every platform this package builds on; the root itself is sliced
/// out of [executable] unchanged, backslashes and all, since that is the
/// path this process actually has to join against later.
@visibleForTesting
String flutterSdkRootFrom(String executable) {
  final normalized = executable.replaceAll(r'\', '/');

  const dartSuffix = '/bin/cache/dart-sdk/bin/dart';
  for (final suffix in <String>[dartSuffix, '$dartSuffix.exe']) {
    if (normalized.endsWith(suffix)) {
      return executable.substring(0, executable.length - suffix.length);
    }
  }

  const artifactsMarker = '/bin/cache/artifacts/engine/';
  final markerIndex = normalized.indexOf(artifactsMarker);
  if (markerIndex >= 0 &&
      (normalized.endsWith('/flutter_tester') ||
          normalized.endsWith('/flutter_tester.exe'))) {
    return executable.substring(0, markerIndex);
  }

  throw ShaderBundleBuildException(
    'cannot find the Flutter SDK root from $executable — this only '
    'understands running under a Flutter-bundled Dart SDK or under '
    'flutter_tester',
  );
}

/// What the compiler is called on this host.
///
/// **Windows ships it as `impellerc.exe`**, which is the whole of the
/// difference and was enough to make the search below find nothing at all:
/// the artifact directory was right, the platform candidates were right, and
/// the file being asked for did not exist under either of them. The error
/// read "no impellerc under ... — run flutter precache", so it pointed at a
/// missing download rather than at a missing four letters.
@visibleForTesting
String get impellercName => Platform.isWindows ? 'impellerc.exe' : 'impellerc';

/// The artifact directory name for this host, tried in the same order
/// `tool/build_shaders.sh` does — macOS ships one universal `darwin-x64`
/// bundle even on Apple silicon, so the candidate that actually exists on
/// disk wins rather than a guess from `Platform.operatingSystem`.
String _hostArtifactPlatform(String sdkRoot) {
  final artifacts = Directory('$sdkRoot/bin/cache/artifacts/engine');
  final candidates = switch (Platform.operatingSystem) {
    'macos' => const <String>['darwin-x64', 'darwin-arm64'],
    'linux' => const <String>['linux-x64', 'linux-arm64'],
    'windows' => const <String>['windows-x64', 'windows-arm64'],
    _ => const <String>['darwin-x64', 'linux-x64', 'windows-x64'],
  };
  for (final candidate in candidates) {
    if (File('${artifacts.path}/$candidate/$impellercName').existsSync()) {
      return candidate;
    }
  }
  throw ShaderBundleBuildException(
    'no $impellercName under ${artifacts.path} for any of $candidates — run '
    '"flutter precache"',
  );
}
