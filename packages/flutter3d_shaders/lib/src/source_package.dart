/// Where the engine's GLSL is, and what the manifest says is in it.
///
/// One file rather than a block inside the generator, because the test that
/// runs every stage through glslang and naga has to read exactly the same list.
/// A test that walked the shader directory itself would pass on the day
/// somebody added a `.frag` and forgot to name it in the manifest — which is
/// the day the engine starts asking for a stage no backend has.
///
/// Reached through `package:flutter3d_shaders/compile.dart`, never the barrel:
/// it reads files, and `dart:io` compiles for the web to stubs that throw,
/// which is why a browser test importing it still loads.
///
/// **`from` is P8's.** A build hook runs with the working directory wherever
/// the Flutter tool left it, and has to find `flutter3d_shaders` through the
/// project it is building rather than through itself.
library;

import 'dart:convert';
import 'dart:io';

import 'map_entries.dart';

/// Every shader file, keyed the way an `#include <…>` spells it, beside the
/// manifest's entry points in the order it lists them, and the `shaders/`
/// directory both were read from — which `impellerc` needs as an include
/// root, and which has to be this one rather than one found again, or two
/// sections of one bundle could be built against two trees.
final class ShaderSet {
  /// The files [sources] and the entry points [stages], read from [root].
  const ShaderSet({
    required this.root,
    required this.sources,
    required this.stages,
  });

  /// The `shaders/` directory both were read from.
  final String root;

  /// Every shader file, keyed as an `#include <…>` spells it.
  final Map<String, String> sources;

  /// The manifest's entry points, by name, in the order it lists them.
  final Map<String, ManifestStage> stages;

  @override
  bool operator ==(Object other) =>
      other is ShaderSet &&
      other.root == root &&
      sameEntries(other.sources, sources) &&
      sameEntries(other.stages, stages);

  @override
  int get hashCode =>
      Object.hash(root, entriesHash(sources), entriesHash(stages));

  @override
  String toString() =>
      'ShaderSet(root: $root, sources: $sources, stages: $stages)';
}

/// One entry point of the shader manifest: the file it is in, and which
/// kind of stage it is.
final class ManifestStage {
  /// The stage in [file], a fragment stage when [fragment].
  const ManifestStage({required this.file, required this.fragment});

  /// The file, keyed as [ShaderSet.sources] keys it.
  final String file;

  /// Whether it is a fragment stage rather than a vertex one.
  final bool fragment;

  @override
  bool operator ==(Object other) =>
      other is ManifestStage &&
      other.file == file &&
      other.fragment == fragment;

  @override
  int get hashCode => Object.hash(file, fragment);

  @override
  String toString() => 'ManifestStage(file: $file, fragment: $fragment)';
}

/// The manifest's spelling of one shader file: its path under `shaders/`, with
/// forward slashes whatever separator the host uses for file paths.
///
/// `File.path` is `lighting\unlit.frag` on Windows while a manifest entry is
/// `lighting/unlit.frag` everywhere, so a map keyed by the raw path answers
/// nothing on Windows and every shader reads as missing.
String shaderName(String shadersRoot, String filePath) =>
    filePath.substring(shadersRoot.length + 1).replaceAll(r'\', '/');

/// Reads `flutter3d_shaders` out of the nearest package config.
///
/// Throws [StateError] with a message worth showing a person when the package
/// is not there or has no `shaders/` in it.
ShaderSet loadShaders({String? from}) {
  final root = packageRoot('flutter3d_shaders', from: from);
  final shaders = Directory('$root/shaders');
  if (!shaders.existsSync()) throw StateError('no shaders/ in $root');

  final sources = <String, String>{};
  for (final file in shaders.listSync(recursive: true).whereType<File>()) {
    final path = file.path;
    if (!path.endsWith('.glsl') &&
        !path.endsWith('.frag') &&
        !path.endsWith('.vert')) {
      continue;
    }
    sources[shaderName(shaders.path, path)] = file.readAsStringSync();
  }

  // The same manifest impellerc reads and the WebGL generator reads. One list
  // of entry points for every backend, so a shader added for one cannot be
  // quietly missing from another — the engine asks for a name and all of them
  // must answer to it.
  final manifestFile = File('${shaders.path}/flutter3d.shaderbundle.json');
  if (!manifestFile.existsSync()) {
    throw StateError('no manifest at ${manifestFile.path}');
  }
  final manifest =
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;

  final stages = <String, ManifestStage>{};
  manifest.forEach((name, spec) {
    final entry = spec as Map<String, dynamic>;
    final file = (entry['file'] as String).replaceFirst('shaders/', '');
    if (!sources.containsKey(file)) {
      throw StateError('$name names $file, which is not in shaders/');
    }
    stages[name] = ManifestStage(
      file: file,
      fragment: entry['type'] == 'fragment',
    );
  });

  return ShaderSet(root: shaders.path, sources: sources, stages: stages);
}

/// The root directory of [name], through `.dart_tool/package_config.json` at or
/// above [from], the working directory when it is null.
///
/// The one mapping pub guarantees for path, git and hosted dependencies alike.
/// A relative path would work here and break the day this package is consumed
/// from the cache.
///
/// `rootUri` is a URI and relative for a workspace member, resolved against
/// `.dart_tool/` — which is why this is `Uri.resolve` and not a string join.
String packageRoot(String name, {String? from}) {
  final start = Directory(from ?? Directory.current.path).absolute;
  var dir = start;
  while (true) {
    final config = File('${dir.path}/.dart_tool/package_config.json');
    if (config.existsSync()) {
      final json =
          jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in (json['packages'] as List<dynamic>)) {
        final package = entry as Map<String, dynamic>;
        if (package['name'] != name) continue;
        final base = Uri.directory('${dir.path}/.dart_tool/');
        return base
            .resolve(package['rootUri'] as String)
            .toFilePath()
            .replaceAll(RegExp(r'/$'), '');
      }
      throw StateError(
        '$name is not in ${config.path}. '
        'Is it a dependency, and has `flutter pub get` run?',
      );
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('no .dart_tool/package_config.json above ${start.path}');
    }
    dir = parent;
  }
}
