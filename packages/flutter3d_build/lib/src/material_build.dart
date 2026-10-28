/// P8: a project's materials, written in the material language, compiled
/// ahead of time into shader bundles every GPU backend loads.
///
/// `assets_src/**/*.f3dmat` in, `flutter3d_generated/**/*.f3dshaders` out —
/// [AssetLayout.materialPlan] says which and where. Each source is parsed,
/// emitted as GLSL by `flutter3d_core`'s emitter, resolved against the
/// engine's own headers in `flutter3d_shaders`, and packed into one
/// [ShaderBundle] with three sections: `impellerc`'s output for Impeller,
/// GLSL ES 3.00 for WebGL2, and WGSL with its reflection for WebGPU. The
/// software backend needs no section; it evaluates the same source on the
/// CPU. `GraphicsDevice.loadShaders` takes the result on any of the four.
///
/// **Ahead of time, and only ahead of time.** No backend gains a compiler at
/// run time (decision in §2 of the 0.9 roadmap): a material that does not
/// compile fails the build, on the author's machine, naming the file and the
/// line, rather than a draw on a player's.
///
/// **The WebGPU section is the one allowed to be missing**, for the reason
/// `flutter3d_webgpu/tool/pack_wgsl_section.dart` gives: it needs
/// glslangValidator and naga, which a machine may not have, and a backend's
/// tooling must not become a requirement for everybody else's build. Without
/// them the bundle carries two sections, the log says so, and the WebGPU
/// backend refuses that bundle by name. `impellerc` is never missing in a
/// real build — it ships in the Flutter SDK that runs the hook — so its
/// absence is an error.
///
/// **The compiler of one material is `flutter3d_build_hooks`'**
/// ([compileMaterial], [MaterialCompilers], [MaterialBuildException], and
/// [generateMaterialAccessors] for the typed accessors), exported here: a package's own build hook compiles its materials through
/// that light package, without this one's converters and servers.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_shaders/backend.dart' show MaterialCompilerRegistry;
import 'package:flutter3d_shaders/compile.dart';

import 'layout.dart';
import 'pipeline_version.dart';
import 'uniform_blocks.dart';

/// What one call to [runMaterialBuild] did.
final class MaterialBuildReport {
  /// The materials [built] and [skipped], and the [dependencies] the hook
  /// declares.
  const MaterialBuildReport({
    required this.built,
    required this.skipped,
    required this.dependencies,
  });

  /// RenderMaterial sources this run compiled.
  final List<String> built;

  /// RenderMaterial sources whose bundle was already current.
  final List<String> skipped;

  /// Every file the bundles were made from — each material source, and every
  /// engine header they can include — for a hook to declare, so an edit to
  /// any of them runs the hook again.
  final List<String> dependencies;
}

/// Compiles every material [AssetLayout.materialPlan] finds under
/// [projectRoot].
///
/// [compilers] defaults to [MaterialCompilers.locate] and [engine] to the
/// `flutter3d_shaders` the project resolves; both are looked up only when
/// there is a material to build, so a project without one needs neither a
/// Flutter SDK nor the engine's sources.
///
/// A bundle whose inputs have not changed — the source, every engine shader,
/// the SDK stamp and which sections the compilers can make — is left alone.
/// A bundle whose source is gone is deleted, because `flutter3d_generated/`
/// is bundled whole and would otherwise ship it.
///
/// Throws [MaterialBuildException] on the first material that does not build,
/// having written nothing for it.
///
/// [registry] is the compilers of the backends from outside the engine the
/// project depends on (`discoveredCompilers`), asked for their sections of
/// each material when [compilers] is not given; the build hook hands the
/// ones discovery found.
MaterialBuildReport runMaterialBuild(
  Directory projectRoot, {
  IOSink? log,
  MaterialCompilers? compilers,
  ShaderSet? engine,
  MaterialCompilerRegistry? registry,
}) {
  final layout = AssetLayout(projectRoot: projectRoot);
  final plan = layout.materialPlan();
  // `flutter3d_generated/shaders/` is the engine's: its bundle, the one
  // before it and every installed plugin's materials. A project material
  // under `assets_src/shaders/` would land there, and
  // `assets_src/shaders/flutter3d.f3dmat` on the engine's bundle itself.
  for (final job in plan) {
    if (job.destination.startsWith('${layout.reservedShaderDir.path}/')) {
      throw MaterialBuildException(
        'flutter3d_generated/shaders/ is the engine\'s shader bundle and the '
        'plugins\' materials, and a material under assets_src/shaders/ would '
        'be written among them: move it to another directory under '
        'assets_src/',
        source: job.source,
      );
    }
  }
  final cachePath = '${layout.generatedDir.path}/.flutter3d_materials.json';
  final previous = _readCache(cachePath);
  final sink = log ?? stdout;

  // Bundles a previous build wrote for sources that are no longer planned.
  for (final stale in previous.keys) {
    if (plan.any((job) => job.destination == stale)) continue;
    final file = File(stale);
    if (file.existsSync()) file.deleteSync();
  }
  if (plan.isEmpty) {
    if (previous.isNotEmpty) File(cachePath).deleteSync();
    return const MaterialBuildReport(
      built: <String>[],
      skipped: <String>[],
      dependencies: <String>[],
    );
  }

  final ShaderSet shaders;
  try {
    shaders = engine ?? loadShaders(from: projectRoot.path);
  } on StateError catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'the engine\'s shaders are not reachable from ${projectRoot.path}: '
        '${error.message}',
        source: plan.first.source,
      ),
      stackTrace,
    );
  }
  final tools = compilers ?? MaterialCompilers.locate(registry: registry);
  if (tools.wgsl == null) {
    sink.writeln(
      'flutter3d_build: $glslangExecutable or $nagaExecutable is not on PATH, so material '
      'bundles get no "webgpu" section and the WebGPU backend will refuse '
      'them by name. glslangValidator comes with the Vulkan SDK or `brew '
      'install glslang`; naga from `cargo install naga-cli`.',
    );
  }

  final engineHash = sha256
      .convert(
        utf8.encode(
          (shaders.sources.keys.toList()..sort())
              .map((key) => '$key\n${shaders.sources[key]}')
              .join('\n'),
        ),
      )
      .toString();
  // **Every version a bundle's reader checks is in the stamp**, so a flutter3d
  // update that moves the container, the WebGPU section or the material
  // section rebuilds every bundle here instead of shipping one the runtime
  // refuses as stale (decision 8 of `tasks/1.0-stability.md`). Mutation: drop
  // `ShaderBundle.formatVersion` and a bumped container ships the old bytes.
  final stamp =
      '$engineHash ${tools.sdk} $assetPipelineVersion '
      'f3sb${ShaderBundle.formatVersion} wgsl$webGpuSectionVersion '
      'mat$materialSectionVersion lang$materialLanguageVersion '
      '${tools.wgsl == null ? 'no-webgpu' : 'webgpu'}';

  final next = <String, String>{};
  final built = <String>[];
  final skipped = <String>[];
  for (final job in plan) {
    final text = File(job.source).readAsStringSync();
    final key = '${sha256.convert(utf8.encode(text))} $stamp';
    next[job.destination] = key;
    if (previous[job.destination] == key &&
        File(job.destination).existsSync()) {
      skipped.add(job.source);
      continue;
    }

    final bundle = compileMaterial(
      text,
      source: job.source,
      engine: shaders,
      compilers: tools,
      scratch: Directory(
        '${projectRoot.path}/.dart_tool/flutter3d_build/materials',
      ),
    );
    final bytes = bundle.encode();
    File(job.destination)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    sink.writeln(
      'flutter3d_build: ${job.destination} — "${bundle.name}", sections '
      '${bundle.sections.keys.join(', ')}',
    );
    built.add(job.source);
  }

  _writeCache(cachePath, next);
  _writeAccessors(projectRoot, plan, sink);
  _writeUniformBlocks(
    projectRoot,
    plan,
    sink,
    compilers: tools,
    engine: shaders,
    changed: built.isNotEmpty,
  );
  return MaterialBuildReport(
    built: built,
    skipped: skipped,
    dependencies: <String>[
      for (final job in plan) job.source,
      for (final file in shaders.sources.keys) '${shaders.root}/$file',
    ],
  );
}

/// Item 22: the project's typed accessors, `lib/materials.g.dart` — a class
/// per material with a `uniform` ([generateMaterialAccessors]) — written
/// beside `lib/plugins.g.dart` the way that file is, and only when it
/// changed, so an editor watching `lib/` does not reanalyse on every build.
///
/// Only in a package whose pubspec names `vector_math`, which the accessors
/// import for their vector members; elsewhere the log says why there is
/// none. Removed again when no material has a uniform left.
void _writeAccessors(Directory projectRoot, List<AssetPlan> plan, IOSink sink) {
  final pubspec = File('${projectRoot.path}/pubspec.yaml');
  if (!pubspec.existsSync()) return;
  final file = File('${projectRoot.path}/lib/materials.g.dart');
  final programs = <MaterialProgram>[];
  final from = <String, String>{};
  for (final job in plan) {
    final MaterialProgram program;
    try {
      program = parseMaterial(File(job.source).readAsStringSync());
    } on MaterialSyntaxException {
      // The bundle build above already refused it, naming the line.
      continue;
    }
    programs.add(program);
    from[program.name] = job.source.substring(projectRoot.path.length + 1);
  }
  final anyUniform = programs.any((p) => p.parameters.any((q) => q.uniform));
  if (!anyUniform) {
    if (file.existsSync()) file.deleteSync();
    return;
  }
  if (!RegExp(
    r'^\s+vector_math:',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync())) {
    sink.writeln(
      'flutter3d_build: no lib/materials.g.dart — the typed material '
      'accessors import vector_math, which pubspec.yaml does not name',
    );
    return;
  }
  final text = generateMaterialAccessors(programs, from: from);
  if (file.existsSync() && file.readAsStringSync() == text) return;
  file
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
}

/// The project's typed uniform blocks, `lib/uniform_blocks.g.dart`: a
/// `UniformBlock` class per block of each material's fragment stage, from
/// `impellerc`'s reflection of it ([generateUniformBlocks]).
///
/// **And the check, which fails the build.** Each material's own blocks,
/// as the material language lays them out and the engine fills them, are
/// held to the reflection ([uniformBlockProblems]); so is the file already
/// there, read back ([uniformBlocksInSource]), whose classes a project's
/// code is compiled against: a member it names that the stage no longer
/// has is named with the stage's closest one, and the build stops rather
/// than writing over the file and leaving the code that used the old name
/// to fail somewhere else. Delete the file to have it written afresh.
///
/// Run when a material was built or the file is missing, in a package
/// whose pubspec names `flutter3d`, which the classes import. A compiler
/// that writes no reflection (a test's stub) skips it, saying so.
void _writeUniformBlocks(
  Directory projectRoot,
  List<AssetPlan> plan,
  IOSink sink, {
  required MaterialCompilers compilers,
  required ShaderSet engine,
  required bool changed,
}) {
  final pubspec = File('${projectRoot.path}/pubspec.yaml');
  if (!pubspec.existsSync()) return;
  final file = File('${projectRoot.path}/lib/uniform_blocks.g.dart');
  if (!changed && file.existsSync()) return;
  if (!RegExp(
    r'^\s+flutter3d:',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync())) {
    return;
  }
  final scratch = Directory(
    '${projectRoot.path}/.dart_tool/flutter3d_build/materials',
  );
  final stages = <String, UniformBlockLayouts>{};
  final from = <String, String>{};
  for (final job in plan) {
    final MaterialProgram program;
    try {
      program = parseMaterial(File(job.source).readAsStringSync());
    } on MaterialSyntaxException {
      continue;
    }
    if (program.kind == MaterialStageKind.compute) continue;
    final declared = declaredMaterialBlocks(program);
    if (declared.isEmpty) continue;
    final reflected = reflectStageBlocks(
      emitMaterialFragment(
        specializeMaterial(program, MaterialVariant(program.name)),
      ),
      name: program.name,
      fragment: true,
      source: job.source,
      compilers: compilers,
      engine: engine,
      scratch: scratch,
    );
    if (reflected == null) {
      sink.writeln(
        'flutter3d_build: no lib/uniform_blocks.g.dart — impellerc wrote no '
        'reflection for "${program.name}"',
      );
      return;
    }
    final problems = uniformBlockProblems(
      declared,
      reflected,
      stage: program.name,
      against: 'the material source',
    );
    if (problems.isNotEmpty) {
      throw MaterialBuildException(problems.join('\n'), source: job.source);
    }
    stages[program.name] = {
      for (final block in declared.keys) block: reflected[block]!,
    };
    from[program.name] = job.source.substring(projectRoot.path.length + 1);
  }
  if (file.existsSync()) {
    final committed = uniformBlocksInSource(file.readAsStringSync());
    final problems = <String>[
      for (final MapEntry(key: stage, value: blocks) in committed.entries)
        if (stages[stage] case final reflected?)
          ...uniformBlockProblems(
            blocks,
            reflected,
            stage: stage,
            against: 'lib/uniform_blocks.g.dart',
          ),
    ];
    if (problems.isNotEmpty) {
      throw MaterialBuildException(
        '${problems.join('\n')}\nThe code compiled against '
        'lib/uniform_blocks.g.dart names what the stage no longer has: '
        'change the shader or the code, and delete the file to have it '
        'written afresh.',
        source: file.path,
      );
    }
  }
  if (stages.isEmpty) {
    if (file.existsSync()) file.deleteSync();
    return;
  }
  final text = generateUniformBlocks(stages, from: from);
  if (file.existsSync() && file.readAsStringSync() == text) return;
  file
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
}

/// The material cache's envelope. A cache written by another layout — the
/// bare map before 1.0, or a later build's — reads as empty and every
/// material builds again once: for a stamp, the conservative answer, which
/// is why the layout is matched exactly.
const String _cacheFormat = 'f3d.materialCache';
const int _cacheLayout = 1;

Map<String, String> _readCache(String path) {
  final file = File(path);
  if (!file.existsSync()) return const <String, String>{};
  try {
    return switch (jsonDecode(file.readAsStringSync())) {
      {
        'format': _cacheFormat,
        'version': _cacheLayout,
        'entries': final Map<String, Object?> entries,
      } =>
        entries.map((key, value) => MapEntry(key, value! as String)),
      _ => const <String, String>{},
    };
  } on FormatException {
    return const <String, String>{};
  } on TypeError {
    return const <String, String>{};
  }
}

void _writeCache(String path, Map<String, String> cache) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode(<String, Object?>{
        'format': _cacheFormat,
        'version': _cacheLayout,
        'requires': const <String>[],
        'generator': 'flutter3d',
        'entries': cache,
      }),
    );
}
