/// D15 and D19: the engine's shader stages a project needs, and every
/// installed plugin's materials, compiled into the project's own bundles for
/// the SDK the build runs on.
///
/// **One bundle for everybody was 8.5 MB in every binary**, two thirds of it
/// lighting models most games never draw with. This step writes
/// [EngineBundleStamp.projectAsset] with the stages the project's needs
/// bring and nothing else: [ShaderStageNeed.base], always; what the
/// manifest's `shaders:` lists, for what its code chooses; the lighting the
/// models it converted name; impostors when a rule bakes them; what each
/// installed plugin's pubspec declares. `shaders: full`, or `fullShaders:
/// true` among the hook's user defines, writes every stage. A stage left out
/// and asked for at run time is a `MissingShaderStageException` that names
/// the need, so what to add is never a guess.
///
/// **Compiled here, with the application's own `impellerc`**, so the bundle
/// is for the SDK that builds the application (amendment 4 of the field
/// review): the header carries its Dart and the [EngineBundleStamp] its
/// engine revision, and the bundle written before stays beside it as
/// [EngineBundleStamp.previousProjectAsset] for an application hot-reloading
/// across the rebuild. Anything older is removed.
///
/// **The browser's two sections each in a file of their own**
/// ([EngineBundleStamp.projectSectionAsset]), with the same stages and
/// stamp, since 1.0.0-rc.3: a page fetches a whole asset, and the WebGPU
/// page of `flutter3d_app`'s example fetched 2.56 MB gzipped of one bundle
/// holding Impeller's compiled stages and WebGL2's sources to read its own
/// 0.39 MB. A build that leaves a section out removes its file, so a
/// native application never carries them.
///
/// **Every registered backend's compiler too** (D26). A backend from
/// outside the engine registers its `MaterialCompiler` in the
/// [MaterialCompilerRegistry] a build is handed, and the build asks it for
/// its section of the engine's bundle and of every plugin material's, as it
/// asks `impellerc`, the WebGL2 translator and naga for the engine's three.
/// A project whose only GPU backend is such a one gets its bundle.
///
/// **Found among the project's dependencies.** A backend package names its
/// compiler under `flutter3d_backend:` in its pubspec ([backendMarkerKey]);
/// discovery reads it ([PluginDiscovery.backendCompilers]) and this runs it
/// as a process ([ProcessMaterialCompiler]), so the build hook, `flutter3d
/// shaders` and the project's materials compile for every backend the
/// project depends on with nothing registered by hand. A registry handed in
/// is used instead.
///
/// **A plugin's materials too** (D19). A package that marks plugins and keeps
/// `.f3dmat` sources under its own `assets_src/` has each compiled into
/// [EngineBundleStamp.projectMaterialAsset], so a plugin's material reaches
/// Impeller for this SDK whatever SDK the plugin's author built with. A
/// bundle the plugin ships itself stays a documented option; the device
/// refuses it by name when its SDK is another.
///
/// **In the plugin's namespace.** A package from outside the engine writes
/// `material Hair`, and its material compiles as `<package>__Hair`, the
/// stage of its lighting model `<package>.Hair` (`materialStageIn`): the
/// namespace comes from the package shipping the source, never from the
/// source. A shader need a package or the manifest names after a plugin
/// (`acme.hair`) is the stage `acme__hair` one of those materials compiled
/// to, and a need no installed package compiles is refused, naming who
/// declared it.
///
/// **The engine's compute stages, with `impellerCompute: true`** (since
/// 1.0.0-rc.4). Each kernel of `engineKernels` is translated to GLSL
/// (`ComputeKernel.toGlsl`) and compiled by `impellerc` beside the drawing
/// stages into the Impeller section, as `flutter3d_impeller`'s own hook does
/// into the bundle it ships, but only where the SDK's flutter_gpu has the
/// compute pass (flutter/flutter#193805, Flutter beta from 3.51). The
/// project's bundle replaces the shipped one on the device, so without this
/// a project on that beta loaded a bundle with no compute stages and the
/// device refused compute.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_core/flutter3d_core.dart' show F3dDocument;
import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginManifest;
import 'package:flutter3d_shaders/backend.dart'
    show
        MaterialCompileException,
        MaterialCompileRequest,
        MaterialCompiler,
        MaterialCompilerRegistry,
        MaterialStageSource;
import 'package:flutter3d_shaders/compile.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp, ShaderStageNeed;
import 'package:flutter3d_shaders/kernel.dart' show engineKernels;

import 'backend_compilers.dart';
import 'layout.dart';
import 'plugin_discovery.dart';

/// The packages whose presence means the application loads the engine's
/// bundle: the engine's GPU backends. A backend from outside is known by the
/// compiler it registers instead.
const Set<String> _backendPackages = <String>{
  'flutter3d_impeller',
  'flutter3d_webgl',
  'flutter3d_webgpu',
};

/// The sections the engine writes itself, with tools of its own or none at
/// all, or keeps for a writer of its own (`d3d12`): a registered compiler
/// for one of them is not asked here. The stamp among them, which holds the
/// revision a device checks the bundle by.
final Set<String> _engineSections = MaterialCompilerRegistry
    .reservedSections
    .keys
    .toSet();

/// The compilers [registry] holds for backends outside the engine, by
/// backend id in order: each writes a section of its own.
List<MaterialCompiler> _outsideCompilers(MaterialCompilerRegistry? registry) =>
    <MaterialCompiler>[
      for (final backend in registry?.backends.toList() ?? const <String>[])
        if (registry!.forBackend(backend) case final compiler?
            when !_engineSections.contains(compiler.bundleSection))
          compiler,
    ]..sort((a, b) => a.backend.compareTo(b.backend));

/// What one call to [runShaderBuild] did.
final class ShaderBuildReport {
  /// The report of a run; with only [ran] given, it is one that wrote
  /// nothing.
  const ShaderBuildReport({
    required this.ran,
    this.stages = const <String>[],
    this.totalStages = 0,
    this.bytes = 0,
    this.written = false,
    this.needs = const <String>[],
    this.full = false,
    this.materials = const <String>[],
    this.dependencies = const <String>[],
    this.computeStages = const <String>[],
  });

  /// Whether the application loads the engine's bundle at all: false for a
  /// project with no GPU backend, neither one of the engine's among its
  /// dependencies nor one from outside with a compiler registered, which
  /// this step leaves alone.
  final bool ran;

  /// The stages the project's engine bundle holds, in the manifest's order.
  final List<String> stages;

  /// How many the engine has.
  final int totalStages;

  /// The engine bundle's size on disk.
  final int bytes;

  /// Whether this run wrote it, rather than finding it current.
  final bool written;

  /// The needs it was written for, by name, the base aside.
  final List<String> needs;

  /// Whether it holds every stage.
  final bool full;

  /// The plugin materials compiled into the project, by stage name.
  final List<String> materials;

  /// The files the bundles were made from, for the hook to declare.
  final List<String> dependencies;

  /// The engine's compute stages the bundle carries for Impeller: every one
  /// of `engineKernels` with `impellerCompute: true` on a Flutter whose
  /// flutter_gpu has the compute pass, and none otherwise. Since 1.0.0-rc.4.
  final List<String> computeStages;

  /// The line a build log prints.
  String get summary => !ran
      ? 'no GPU backend among the dependencies, so no shader bundle'
      : 'shader bundle ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB, '
            '${stages.length} of $totalStages stages'
            '${full
                ? ' (every one)'
                : needs.isEmpty
                ? ''
                : ' for ${needs.join(', ')}'}'
            '${computeStages.isEmpty ? '' : ', ${computeStages.length} compute stage${computeStages.length == 1 ? '' : 's'}'}'
            '${materials.isEmpty ? '' : ', ${materials.length} plugin material${materials.length == 1 ? '' : 's'}'}';
}

/// Which of the engine's backends' sections a build writes: Impeller's for a
/// native target, the web's two for a browser, all three when the build
/// cannot tell. A registered backend from outside gets its section for
/// every target.
///
/// An open set like every other: a minor may add a target.
final class ShaderBuildTarget {
  const ShaderBuildTarget._(
    this.name, {
    required this.impeller,
    required this.webGl,
    required this.webGpu,
  });

  /// A native target: `impellerc`'s output.
  static const ShaderBuildTarget native = ShaderBuildTarget._(
    'native',
    impeller: true,
    webGl: false,
    webGpu: false,
  );

  /// A browser: the WebGL2 sources and the WebGPU stages.
  static const ShaderBuildTarget web = ShaderBuildTarget._(
    'web',
    impeller: false,
    webGl: true,
    webGpu: true,
  );

  /// A build that names no target.
  static const ShaderBuildTarget any = ShaderBuildTarget._(
    'any',
    impeller: true,
    webGl: true,
    webGpu: true,
  );

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<ShaderBuildTarget> values = <ShaderBuildTarget>[
    native,
    web,
    any,
  ];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static ShaderBuildTarget? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The target's name, as a log says it.
  final String name;

  /// Whether the bundle carries `impellerc`'s section.
  final bool impeller;

  /// Whether the build writes the WebGL2 section, in a file of its own
  /// (`EngineBundleStamp.projectSectionAsset('webgl')`).
  final bool webGl;

  /// Whether the build writes the WebGPU section, in a file of its own
  /// (`EngineBundleStamp.projectSectionAsset('webgpu')`): the stages in
  /// WGSL with their reflection, made by glslang and naga. A machine
  /// without either writes no such file, and the WebGPU device falls back
  /// to the stages it was compiled with.
  final bool webGpu;

  @override
  String toString() => 'ShaderBuildTarget.$name';
}

/// The needs [projectRoot] declares, the base aside: its manifest's, its
/// models', its rules', and [plugins]'.
List<String> declaredShaderNeeds(
  Directory projectRoot, {
  PluginDiscovery? plugins,
}) {
  final layout = AssetLayout(projectRoot: projectRoot);
  final manifest = layout.manifest;
  return <String>{
    ...manifest.shaders.needs,
    // A rule that bakes impostors draws them.
    if (manifest.rules.any((rule) => rule.impostor))
      ShaderStageNeed.impostor.name,
    ..._modelNeeds(layout),
    for (final package in plugins?.packages ?? const <PluginPackage>[])
      ...package.shaderNeeds,
  }.toList()..sort();
}

/// The lighting the converted models name, as needs: what a material
/// declares by the model it lights. A file this build cannot read declares
/// nothing; the converter that wrote it has said why.
Iterable<String> _modelNeeds(AssetLayout layout) sync* {
  final generated = layout.generatedDir;
  if (!generated.existsSync()) return;
  for (final file in generated.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.f3d')) continue;
    final F3dDocument document;
    try {
      document = F3dDocument.parse(file.readAsBytesSync());
    } on Exception {
      continue;
    }
    for (final material in document.materials) {
      final model = material.lightingModel;
      if (model == null) continue;
      for (final stage in <String?>[model.shaderName, model.vertexShaderName]) {
        if (stage == null) continue;
        final need = ShaderStageNeed.bringing(stage);
        if (need != null && need != ShaderStageNeed.base) yield need.name;
      }
    }
  }
}

/// Writes the project's engine bundle and its plugins' material bundles
/// under `flutter3d_generated/shaders/`, when a GPU backend is among
/// [plugins]' dependencies or [registry] holds a compiler for one from
/// outside the engine.
///
/// [full] writes every stage whatever is declared, as `--full-shaders` asks;
/// the manifest's `shaders: full` does the same. [compilers] defaults to the
/// Flutter SDK running the build, [engine] to the `flutter3d_shaders` the
/// project resolves; both are looked up only when there is something to
/// write. [engineRevision] defaults to the SDK's own.
///
/// [registry] is the backends' compilers (D26): [compilers]' own when it
/// has one, and otherwise the compilers [plugins] found among the project's
/// dependencies ([discoveredCompilers]). Each compiler of a backend outside
/// the engine is handed the
/// engine's stages as GLSL, with the engine's sources to resolve their
/// includes and an empty `.f3dmat` source, and writes its section of the
/// engine's bundle; and it is asked for its section of every plugin
/// material, as the engine's are.
///
/// [compute] adds the engine's compute stages to the Impeller section, the
/// `impellerCompute` user define, where the Flutter SDK at [flutterRoot]
/// (the one running the build when not given) has flutter_gpu's compute
/// pass; elsewhere the log says why and the bundle is
/// built without them.
///
/// Throws [MaterialBuildException] when a stage or a material does not
/// compile, or a registered compiler refuses one, having replaced nothing.
ShaderBuildReport runShaderBuild(
  Directory projectRoot, {
  required PluginDiscovery plugins,
  IOSink? log,
  bool full = false,
  ShaderBuildTarget target = ShaderBuildTarget.any,
  MaterialCompilers? compilers,
  ShaderSet? engine,
  String? engineRevision,
  MaterialCompilerRegistry? registry,
  bool compute = false,
  String? flutterRoot,
}) {
  final compilerRegistry =
      registry ?? compilers?.registry ?? discoveredCompilers(plugins);
  final outside = _outsideCompilers(compilerRegistry);
  // The engine's own sections only for an application that has one of the
  // engine's GPU backends; one whose only backend is from outside gets that
  // backend's section and nothing it cannot load.
  final engineBackends = plugins.dependencies.any(_backendPackages.contains);
  if (!engineBackends && outside.isEmpty) {
    return const ShaderBuildReport(ran: false);
  }
  final impeller = engineBackends && target.impeller;
  final webGl = engineBackends && target.webGl;
  final sink = log ?? stdout;
  final layout = AssetLayout(projectRoot: projectRoot);
  final ShaderSet shaders;
  try {
    shaders = engine ?? loadShaders(from: projectRoot.path);
  } on StateError catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'the engine\'s shaders are not reachable from ${projectRoot.path}: '
        '${error.message}',
        source: '',
      ),
      stackTrace,
    );
  }
  final tools = switch (compilers) {
    null => MaterialCompilers.locate(registry: compilerRegistry),
    final given when given.registry == compilerRegistry => given,
    final given => MaterialCompilers(
      impellerc: given.impellerc,
      sdk: given.sdk,
      impellerIncludes: given.impellerIncludes,
      wgsl: given.wgsl,
      registry: compilerRegistry,
    ),
  };
  final revision =
      engineRevision ??
      engineRevisionAt(flutterSdkRootFrom(Platform.resolvedExecutable));

  final everything = full || layout.manifest.shaders.full;
  final needs = everything
      ? const <String>[]
      : declaredShaderNeeds(projectRoot, plugins: plugins);
  final brought = <String>{
    ...ShaderStageNeed.base.stages,
    for (final name in needs) ...?ShaderStageNeed.byName(name)?.stages,
  };
  final wanted = everything
      ? shaders.stages.keys.toSet()
      // Every stage the needs bring, the base's always among them, and the
      // debug twin of each that has one: a lit model's views are drawn
      // through it, and the stage itself carries none.
      : <String>{
          ...brought,
          for (final stage in brought)
            if (shaders.stages.containsKey('${stage}Debug')) '${stage}Debug',
        };
  final stages = <String>[
    for (final name in shaders.stages.keys)
      if (wanted.contains(name)) name,
  ];

  final directory = layout.reservedShaderDir..createSync(recursive: true);
  final out = File('${directory.path}/flutter3d.f3dshaders');
  final previous = File('${directory.path}/flutter3d.previous.f3dshaders');
  final cachePath = '${directory.path}/.flutter3d_shaders.json';
  final cache = _readCache(cachePath);

  final engineHash = _hashOf(shaders.sources);
  // **The compute stages**, Impeller's alone: the web sections compile
  // kernels at run time from their own source, and a backend from outside
  // is handed the drawing stages it always was.
  final computePass =
      impeller &&
      compute &&
      _sdkHasComputePass(
        flutterRoot ?? flutterSdkRootFrom(Platform.resolvedExecutable),
      );
  if (impeller && compute && !computePass) {
    sink.writeln(
      'flutter3d_build: impellerCompute is set, and this Flutter\'s '
      'flutter_gpu has no compute pass (flutter/flutter#193805; Flutter beta '
      'from 3.51), so the bundle is built without its compute stages and '
      'the device refuses compute by name',
    );
  }
  final computeGlsl = <String, String>{
    if (computePass)
      for (final kernel in engineKernels.values) kernel.name: kernel.toGlsl(),
  };
  final webGpu = engineBackends && target.webGpu;
  final wgsl = webGpu ? tools.wgsl : null;
  if (webGpu && wgsl == null) {
    sink.writeln(
      'flutter3d_build: no glslangValidator or naga on PATH, so the shader '
      'bundle carries no WebGPU section; a WebGPU device draws with the '
      'stages it was compiled with',
    );
  }
  final stamp = <String>[
    engineHash,
    tools.sdk,
    revision,
    'f3sb${ShaderBundle.formatVersion}',
    if (impeller) 'impeller',
    if (webGl) 'webgl',
    // The WGSL document's own version, which `compile.dart` names.
    if (wgsl != null) 'webgpu$sectionVersion',
    for (final compiler in outside)
      '${compiler.backend}:${compiler.bundleSection}',
    ...stages,
    // The kernels are Dart compiled into the hook, not files it reads, so
    // their GLSL is in the stamp: a kernel edited is a bundle rewritten.
    if (computeGlsl.isNotEmpty)
      'compute:${_hashOf(computeGlsl)}:${computeGlsl.keys.join(',')}',
  ].join(' ');

  // **The browser's sections each in a file of their own** (since
  // 1.0.0-rc.3), beside the bundle holding Impeller's and the outside
  // backends': a page fetches a whole asset, and one bundle with every
  // section made a WebGPU page download Impeller's compiled stages and
  // WebGL2's sources it can never use.
  File sectionFile(String section) => File(
    '${directory.path}/'
    '${EngineBundleStamp.projectSectionAsset(section).split('/').last}',
  );
  final webFiles = <String, File>{
    if (webGl)
      ShaderBundle.webglSection: sectionFile(ShaderBundle.webglSection),
    if (wgsl != null)
      ShaderBundle.webgpuSection: sectionFile(ShaderBundle.webgpuSection),
  };

  var written = false;
  if (cache['engine'] != stamp ||
      !out.existsSync() ||
      webFiles.values.any((File file) => !file.existsSync())) {
    final engineStamp = EngineBundleStamp(
      dart: tools.sdk,
      engine: revision,
      needs: needs,
      full: everything,
      stages: stages.length + computeGlsl.length,
    );
    final bundleStages = <ShaderBundleStage>[
      for (final name in stages)
        ShaderBundleStage(name, fragment: shaders.stages[name]!.fragment),
    ];
    // The compute stages are listed only in the bundle that holds
    // Impeller's section; the browser's files carry the drawing stages.
    final withCompute = <ShaderBundleStage>[
      ...bundleStages,
      for (final name in computeGlsl.keys)
        ShaderBundleStage(name, kind: ShaderStageKind.compute),
    ];
    void write(
      File file,
      Map<String, ByteData> sections, {
      List<ShaderBundleStage>? listed,
    }) {
      final bytes = engineStamp
          .bundle(stages: listed ?? bundleStages, sections: sections)
          .encode();
      file.writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    }

    final bundle = <String, ByteData>{
      if (impeller)
        ShaderBundle.impellerSection: _impeller(
          stages,
          shaders,
          tools,
          Directory('${projectRoot.path}/.dart_tool/flutter3d_build/shaders'),
          compute: computeGlsl,
        ),
      for (final compiler in outside)
        compiler.bundleSection: _outside(compiler, stages, shaders),
    };
    final web = <String, ByteData>{
      if (webGl) ShaderBundle.webglSection: _webgl(stages, shaders),
      if (wgsl != null)
        ShaderBundle.webgpuSection: _webgpu(stages, shaders, wgsl),
    };
    // One previous bundle stays, for an application that reloads across the
    // rebuild; anything older goes. A browser reloads the page, so the web
    // files keep no previous.
    if (out.existsSync()) {
      if (previous.existsSync()) previous.deleteSync();
      out.renameSync(previous.path);
    }
    write(out, bundle, listed: withCompute);
    for (final MapEntry(key: section, value: file) in webFiles.entries) {
      write(file, <String, ByteData>{section: web[section]!});
    }
    written = true;
  }
  final kept = <String>{
    out.path,
    previous.path,
    for (final file in webFiles.values) file.path,
  };
  for (final stale in directory.listSync().whereType<File>()) {
    final name = stale.path.split('/').last;
    if (name.startsWith('flutter3d.') &&
        name.endsWith('.f3dshaders') &&
        !kept.contains(stale.path)) {
      stale.deleteSync();
    }
  }

  final materials = _pluginMaterials(
    plugins,
    directory,
    shaders,
    tools,
    cache,
    projectRoot,
    sink,
  );
  _resolvePluginNeeds(
    plugins,
    layout.manifest.shaders.needs,
    materials.names,
    projectRoot,
  );

  _writeCache(cachePath, <String, Object?>{
    'engine': stamp,
    'materials': materials.cache,
  });

  final report = ShaderBuildReport(
    ran: true,
    stages: stages,
    totalStages: shaders.stages.length,
    bytes: out.lengthSync(),
    written: written,
    needs: needs,
    full: everything,
    materials: materials.names,
    computeStages: computeGlsl.keys.toList(),
    dependencies: <String>[
      for (final file in shaders.sources.keys) '${shaders.root}/$file',
      '${shaders.root}/flutter3d.shaderbundle.json',
      ...materials.sources,
    ],
  );
  sink.writeln('flutter3d_build: ${report.summary}');
  return report;
}

/// [compiler]'s section of the engine's bundle of [stages]: the stages as
/// the engine's GLSL, their includes left for the engine's sources to
/// resolve, as a material's stages are handed to it.
ByteData _outside(
  MaterialCompiler compiler,
  List<String> stages,
  ShaderSet shaders,
) {
  try {
    return compiler
        .compile(
          MaterialCompileRequest(
            name: 'flutter3d',
            from: '${shaders.root}/flutter3d.shaderbundle.json',
            source: '',
            stages: <MaterialStageSource>[
              for (final name in stages)
                MaterialStageSource(
                  name: name,
                  fragment: shaders.stages[name]!.fragment,
                  glsl: shaders.sources[shaders.stages[name]!.file]!,
                ),
            ],
            engineSources: shaders.sources,
          ),
        )
        .section;
  } on MaterialCompileException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'the ${compiler.backend} compiler refused the engine\'s stages: '
        '${error.message}',
        source: '${shaders.root}/flutter3d.shaderbundle.json',
      ),
      stackTrace,
    );
  }
}

/// `impellerc`'s bundle of [stages], and of the compute stages [compute]
/// holds the GLSL of by name, written into [scratch] for it to read.
ByteData _impeller(
  List<String> stages,
  ShaderSet shaders,
  MaterialCompilers tools,
  Directory scratch, {
  Map<String, String> compute = const <String, String>{},
}) {
  scratch.createSync(recursive: true);
  final out = File('${scratch.path}/flutter3d.shaderbundle');
  final kernels = Directory('${scratch.path}/compute');
  if (compute.isNotEmpty) kernels.createSync(recursive: true);
  final manifest = <String, Object>{
    for (final name in stages)
      name: <String, String>{
        'type': shaders.stages[name]!.fragment ? 'fragment' : 'vertex',
        'file': '${shaders.root}/${shaders.stages[name]!.file}',
      },
    for (final MapEntry(key: name, value: glsl) in compute.entries)
      name: <String, String>{
        'type': 'compute',
        'file': (File(
          '${kernels.absolute.path}/$name.comp',
        )..writeAsStringSync(glsl)).path,
      },
  };
  final ProcessResult result;
  try {
    result = Process.runSync(tools.impellerc, <String>[
      impellercGlesVersionFlag,
      '--shader-bundle=${jsonEncode(manifest)}',
      '--sl=${out.path}',
      '--include=${shaders.root}',
      for (final include in tools.impellerIncludes) '--include=$include',
    ], workingDirectory: shaders.root);
  } on ProcessException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'could not run ${tools.impellerc}: ${error.message}',
        source: '',
      ),
      stackTrace,
    );
  }
  if (result.exitCode != 0 || !out.existsSync()) {
    throw MaterialBuildException(
      'impellerc refused the engine\'s stages (exit ${result.exitCode}):\n'
      '${result.stdout}${result.stderr}',
      source: '${shaders.root}/flutter3d.shaderbundle.json',
    );
  }
  final bytes = out.readAsBytesSync();
  out.deleteSync();
  return bytes.buffer.asByteData();
}

/// Whether the Flutter SDK at [sdkRoot] carries flutter_gpu's compute pass
/// (flutter/flutter#193805): its `ComputePass` source is in the SDK's copy
/// of the package. The check `flutter3d_impeller`'s hook makes, ported
/// rather than shared, as [flutterSdkRootFrom] is: that package names
/// Flutter, and a hook cannot resolve one that does.
bool _sdkHasComputePass(String sdkRoot) =>
    File('$sdkRoot/bin/cache/pkg/flutter_gpu/lib/src/compute_pass.dart')
        .existsSync();

/// The WebGL2 sources of [stages], translated as the WebGL backend's own
/// table is.
ByteData _webgl(List<String> stages, ShaderSet shaders) {
  final vertex = <String, String>{};
  final fragment = <String, String>{};
  for (final name in stages) {
    final stage = shaders.stages[name]!;
    try {
      (stage.fragment ? fragment : vertex)[name] = translateGlsl(
        shaders.sources[stage.file]!,
        shaders.sources,
        from: stage.file,
        fragment: stage.fragment,
      );
    } on GlslTranslateException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        MaterialBuildException(error.message, source: stage.file),
        stackTrace,
      );
    }
  }
  try {
    return encodeWebGlSection(vertex: vertex, fragment: fragment);
  } on StageAgreementException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(error.message, source: ''),
      stackTrace,
    );
  }
}

/// The WebGPU section of [stages]: each in WGSL with the reflection a
/// `GPUShaderModule` cannot be asked for, made as `flutter3d_webgpu`'s own
/// table is.
///
/// **The varyings are numbered over the engine's whole manifest**, not over
/// the stages this project keeps, because that is how the table the device
/// was compiled with numbers them: a stage of this section is paired with
/// whichever of the others the frame asks for, and WebGPU joins two modules
/// by `@location` alone. So a stage here is the table's stage, byte for byte
/// on the same glslang and naga, and a project's section is the table cut to
/// what the project draws.
ByteData _webgpu(
  List<String> stages,
  ShaderSet shaders,
  WgslStageCompiler compile,
) {
  var current = '';
  try {
    final locations = bundleVaryingLocations(
      shaders,
      const <BundleStageSource>[],
    );
    final vertex = <String, PackedStage>{};
    final fragment = <String, PackedStage>{};
    for (final name in stages) {
      current = name;
      final stage = shaders.stages[name]!;
      final prepared = prepareStage(
        resolveIncludes(
          shaders.sources[stage.file]!,
          shaders.sources,
          from: stage.file,
        ),
        from: stage.file,
        fragment: stage.fragment,
        varyingLocations: locations,
      );
      final compiled = compile(prepared, name: name, fragment: stage.fragment);
      checkStd140Offsets(name, prepared, compiled.offsets);
      (stage.fragment ? fragment : vertex)[name] = PackedStage(
        wgsl: compiled.wgsl,
        prepared: prepared,
      );
    }
    return Uint8List.fromList(
      utf8.encode(wgslSectionDocument(vertex: vertex, fragment: fragment)),
    ).buffer.asByteData();
  } on GlslTranslateException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(error.message, source: current),
      stackTrace,
    );
  } on WgslPrepareException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'the WebGPU preparation of $current: ${error.message}',
        source: current,
      ),
      stackTrace,
    );
  } on WgslCompileException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(
        'the WebGPU compile of $current: ${error.message}',
        source: current,
      ),
      stackTrace,
    );
  } on WgslSectionException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MaterialBuildException(error.message, source: current),
      stackTrace,
    );
  }
}

/// Every installed plugin package's `assets_src/**/*.f3dmat`, compiled into
/// [directory] under the material's own stage name: what was compiled, the
/// cache entries, and the sources read.
({List<String> names, Map<String, String> cache, List<String> sources})
_pluginMaterials(
  PluginDiscovery plugins,
  Directory directory,
  ShaderSet shaders,
  MaterialCompilers tools,
  Map<String, Object?> previous,
  Directory projectRoot,
  IOSink sink,
) {
  final before = switch (previous['materials']) {
    final Map<String, Object?> map => <String, String>{
      for (final MapEntry(:key, :value) in map.entries)
        if (value is String) key: value,
    },
    _ => const <String, String>{},
  };
  final stamp =
      '${_hashOf(shaders.sources)} ${tools.sdk} f3sb${ShaderBundle.formatVersion}';
  final next = <String, String>{};
  final names = <String>[];
  final sources = <String>[];
  for (final package in plugins.packages) {
    final root = Directory('${package.root}/assets_src');
    if (!root.existsSync()) continue;
    final files =
        root
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.f3dmat'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    // The plugin's namespace, from the package that ships the source: the
    // engine's own packages name their stages as the engine does.
    final namespace = PluginManifest.engineNamespaces.contains(package.name)
        ? null
        : package.name;
    for (final file in files) {
      final text = file.readAsStringSync();
      sources.add(file.path);
      final key =
          '${sha256.convert(utf8.encode(text))} $stamp ${namespace ?? ''}';
      final known = before.entries
          .where((entry) => entry.value == key)
          .map((entry) => entry.key)
          .firstOrNull;
      if (known != null &&
          File('${directory.path}/${known.split('/').last}').existsSync()) {
        next[known] = key;
        names.add(known.split('/').last.replaceAll('.f3dshaders', ''));
        continue;
      }
      final bundle = compileMaterial(
        text,
        source: file.path,
        engine: shaders,
        compilers: tools,
        scratch: Directory(
          '${projectRoot.path}/.dart_tool/flutter3d_build/plugin_materials',
        ),
        namespace: namespace,
      );
      if (bundle.name == 'flutter3d' || bundle.name.startsWith('flutter3d.')) {
        throw MaterialBuildException(
          '"${bundle.name}" is the name of the engine\'s own bundle; a '
          'material needs another',
          source: file.path,
        );
      }
      final target = EngineBundleStamp.projectMaterialAsset(bundle.name);
      final bytes = bundle.encode();
      File('${projectRoot.path}/$target').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      sink.writeln(
        'flutter3d_build: ${package.name}\'s "${bundle.name}" compiled into '
        '$target',
      );
      next[target] = key;
      names.add(bundle.name);
    }
  }
  // A material whose plugin is gone, or whose source is: `flutter3d_generated`
  // is bundled whole and would carry it.
  for (final stale in before.keys) {
    if (next.containsKey(stale)) continue;
    final file = File('${projectRoot.path}/$stale');
    if (file.existsSync()) file.deleteSync();
  }
  return (names: names, cache: next, sources: sources);
}

/// Resolves every shader need named after a plugin (`acme.hair`), that a
/// package of [plugins] declares under `flutter3d_plugins: shaders:` or the
/// project's [manifestNeeds] lists, to the plugin material compiled as its
/// stage (`acme__hair`, matched in any case, among [compiled]); a need none
/// of them compiled is a [MaterialBuildException] naming who declared it
/// and what the installed plugins do compile.
///
/// **Refused rather than dropped.** A need the engine does not know used to
/// bring nothing, and a stage left out was then missing at run time with no
/// plugin to name; now the build says which package asked for what.
void _resolvePluginNeeds(
  PluginDiscovery plugins,
  List<String> manifestNeeds,
  List<String> compiled,
  Directory projectRoot,
) {
  final stages = <String>{for (final name in compiled) name.toLowerCase()};
  final declared = <(String, String, String)>[
    for (final package in plugins.packages)
      for (final need in package.shaderNeeds)
        (need, package.name, '${package.root}/pubspec.yaml'),
    for (final need in manifestNeeds)
      (need, 'the project', '${projectRoot.path}/flutter3d_assets.yaml'),
  ];
  for (final (need, owner, source) in declared) {
    if (!need.contains('.') || ShaderStageNeed.byName(need) != null) continue;
    final stage = need.replaceAll('.', '__');
    if (stages.contains(stage.toLowerCase())) continue;
    throw MaterialBuildException(
      '$owner needs the shader stages "$need", the plugin material compiled '
      'as "$stage", and no installed plugin package compiles one'
      '${compiled.isEmpty ? '' : ' (they compile ${compiled.join(', ')})'}: '
      'add the package that ships it, or take the need out',
      source: source,
    );
  }
}

String _hashOf(Map<String, String> sources) => sha256
    .convert(
      utf8.encode(
        (sources.keys.toList()..sort())
            .map((key) => '$key\n${sources[key]}')
            .join('\n'),
      ),
    )
    .toString();

/// The shader cache's envelope. A cache written by another layout reads as
/// empty, and everything is compiled once more.
const String _cacheFormat = 'f3d.shaderCache';
const int _cacheLayout = 1;

Map<String, Object?> _readCache(String path) {
  final file = File(path);
  if (!file.existsSync()) return const <String, Object?>{};
  try {
    return switch (jsonDecode(file.readAsStringSync())) {
      {
        'format': _cacheFormat,
        'version': _cacheLayout,
        'entries': final Map<String, Object?> entries,
      } =>
        entries,
      _ => const <String, Object?>{},
    };
  } on FormatException {
    return const <String, Object?>{};
  }
}

void _writeCache(String path, Map<String, Object?> entries) {
  File(path).writeAsStringSync(
    jsonEncode(<String, Object?>{
      'format': _cacheFormat,
      'version': _cacheLayout,
      'requires': const <String>[],
      'generator': 'flutter3d',
      'entries': entries,
    }),
  );
}
