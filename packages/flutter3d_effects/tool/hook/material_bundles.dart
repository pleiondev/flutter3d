/// Compiling the package's materials, `assets_src/*.f3dmat`, into the
/// bundles it ships, `assets/*.f3dshaders`: what the build hook runs on
/// every build of an application that depends on the package, and what
/// `tool/build_materials.dart` runs by hand.
library;

import 'dart:io';

import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_shaders/compile.dart';

/// Compiles every material under [package]`/assets_src` into
/// [package]`/assets`; returns the sources, which the hook names as what it
/// depends on.
///
/// **Built rather than committed**, as the engine's own bundle is: a bundle
/// carries an `impellerc` section tied to the Flutter SDK that built it, so
/// one committed goes stale on the next upgrade with nothing to say so.
///
/// **Returns an empty list, having compiled nothing, when the engine's GLSL
/// is not reachable from [package] but every bundle is already there** —
/// which is what this package looks like installed from pub.dev: the archive
/// carries `assets/*.f3dshaders` (the `.pubignore` negation, built before
/// publishing), and it sits in the pub cache, with no
/// `.dart_tool/package_config.json` above it. 1.0.0-rc.3 shipped without this
/// branch and failed every consumer's build with "no
/// .dart_tool/package_config.json above `<pub cache>`". Reaching sideways into
/// the application's own config, which lies above the hook's
/// `outputDirectory`, would find the GLSL, and then compile into the pub
/// cache, which is not the hook's to write (it may be read-only, and pub
/// treats its contents as the archive's); the bundle the archive carries is
/// the one this version was published and checked with, as
/// `flutter3d_impeller`'s `buildShaderBundle` keeps its own. [log] says so.
///
/// **[application] is where the hook's input puts its output**
/// (`BuildInput.outputDirectory`, under the application's `.dart_tool/`),
/// and the application's package config above it is asked only when the
/// package carries no bundles: a git dependency, whose checkout in the pub
/// cache has the sources and not the gitignored bundles. Only then does the
/// hook compile, into the package's own `assets/`, since `flutter.assets`
/// is read from there.
///
/// The check is "can I see the GLSL", not "do bundles exist", so a checkout
/// that can see it still recompiles on every material edit.
List<File> buildMaterialBundles(
  Directory package, {
  Directory? application,
  StringSink? log,
}) {
  final sources = <File>[
    for (final entity in Directory('${package.path}/assets_src').listSync())
      if (entity is File && entity.path.endsWith('.f3dmat')) entity,
  ]..sort((a, b) => a.path.compareTo(b.path));
  // Installed, the archive's bundles when it carries them, and only without
  // them (a git dependency, whose checkout has none) the application's
  // config, through which the GLSL is reachable too.
  final missing = _missing(package, sources);
  final why = <String>[];
  final engine =
      _engineAt(package, why) ??
      (missing.isEmpty || application == null
          ? null
          : _engineAt(application, why));
  if (engine == null) {
    return _keepShipped(package, missing, why.join('; '), log ?? stdout);
  }
  final compilers = MaterialCompilers.locate();
  final scratch = Directory.systemTemp.createTempSync('f3dmat');
  try {
    Directory('${package.path}/assets').createSync(recursive: true);
    for (final file in sources) {
      final bundle = compileMaterial(
        file.readAsStringSync(),
        source: file.path,
        engine: engine,
        compilers: compilers,
        scratch: scratch,
      );
      // Written beside it under a name of this run's own and renamed over, so
      // a reader never meets half a bundle: the test files that build these
      // first run side by side, and one may read while another writes.
      final target = _bundleOf(package, file);
      final run = scratch.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      (File('$target.$run.part')
            ..writeAsBytesSync(bundle.encode().buffer.asUint8List()))
          .renameSync(target);
    }
  } finally {
    scratch.deleteSync(recursive: true);
  }
  return sources;
}

/// Where the bundle compiled from [source] lives in [package].
String _bundleOf(Directory package, File source) {
  final name = source.uri.pathSegments.last.replaceAll('.f3dmat', '');
  return '${package.path}/assets/$name.f3dshaders';
}

/// The engine's shaders through the package config at or above [from]; null,
/// with the reason added to [why], when it does not reach them.
ShaderSet? _engineAt(Directory from, List<String> why) {
  try {
    return loadShaders(from: from.path);
  } on StateError catch (error) {
    why.add(error.message);
    return null;
  }
}

/// Which of [sources]' bundles [package] is missing.
List<String> _missing(Directory package, List<File> sources) => <String>[
  for (final file in sources)
    if (_bundleOf(package, file) case final bundle
        when !File(bundle).existsSync())
      bundle,
];

/// What an installed package's hook does when it compiles nothing, for the
/// reason [why]: keeps the bundles its archive carries, saying so to [log],
/// so depends on nothing. Throws [MaterialBuildException] naming the bundles
/// [missing] when there are any.
List<File> _keepShipped(
  Directory package,
  List<String> missing,
  String why,
  StringSink log,
) {
  if (missing.isNotEmpty) {
    throw MaterialBuildException(
      'no compiled bundle at ${missing.join(', ')}, and the engine\'s '
      'GLSL to compile it from is not reachable from ${package.path}: $why',
      source: '',
    );
  }
  log.writeln(
    'flutter3d_effects: keeping the bundles already in ${package.path}/assets '
    '— the engine\'s GLSL is not reachable from here ($why), which is what '
    'an installed package looks like from inside the pub cache.',
  );
  return const <File>[];
}
