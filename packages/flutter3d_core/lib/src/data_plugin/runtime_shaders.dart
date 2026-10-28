import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show BackendId, UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show
        LoadedShaderLibrary,
        ShaderBundle,
        ShaderBundleStage,
        DeviceFeature,
        ShaderLibrary,
        encodeMaterialSection;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_shaders/backend.dart'
    show
        MaterialCompileException,
        MaterialCompileRequest,
        MaterialCompilerRegistry,
        MaterialStageBudget,
        MaterialStageSource;
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp, MissingShaderStageException;
import 'package:flutter3d_shaders/kernel.dart' show ComputeKernel, kernelBundle;
import 'package:flutter3d_shaders/translate.dart'
    show
        GlslTranslateException,
        PackedStage,
        WgslSectionException,
        encodeWebGlSection,
        resolveIncludes,
        translateGlsl,
        wgslSectionDocument;

import '../formats/engine_words.dart';
import 'material_wgsl.dart';

/// A shader a plugin brought at run time that this engine cannot compile,
/// with the sentence that says why and what to do instead.
///
/// **The refusal decision 15 asks for, not a failure.** A material in a data
/// plugin is source; whether it can become a shader while the game runs is a
/// property of the backend. Impeller runs what `impellerc` compiled ahead of
/// time, and `impellerc` ships with the Flutter SDK rather than with a game,
/// so it never can. The registry that meets this records it as the reason
/// the material or the step is off, and the rest of the plugin installs.
final class RuntimeShadersException extends CapabilityException {
  /// A refusal that says, in [message], why and what to do instead.
  const RuntimeShadersException(this.message);

  @override
  final String message;

  @override
  String toString() => 'RuntimeShadersException: $message';
}

/// The backends a shader can be built for at run time, by the names a
/// plugin manifest and [RuntimeShaders] use for them.
///
/// **Aliases of [BackendId], since 1.0.0-rc.2.** These were strings of
/// their own beside the device's id, the manifest's names and a compiler's
/// target, with their own table of spellings; each constant here is now the
/// [BackendId] of the same name, and [normalize] is [BackendId.normalize].
/// New code names [BackendId] directly.
abstract final class RuntimeBackends {
  /// The software rasteriser: a material runs as its own source, evaluated
  /// in Dart, so it needs nothing compiled.
  static const BackendId cpu = BackendId.cpu;

  /// WebGL2: the browser compiles GLSL ES 3.00 when the program links, and
  /// the translation to it is text in, text out.
  static const BackendId webgl = BackendId.webgl;

  /// WebGPU: reads WGSL. The build makes it with glslang and naga; at run
  /// time a material is spliced into the engine's own compiled stage — see
  /// [spliceMaterialWgsl].
  static const BackendId webgpu = BackendId.webgpu;

  /// Impeller: runs what `impellerc` compiled ahead of time.
  static const BackendId impeller = BackendId.impeller;

  /// The native wgpu drawing device, since 1.0.0-rc.3: it compiles the same
  /// WGSL WebGPU does (wgpu-native is webgpu.h), so a material is spliced
  /// into the same host stage and carried in the same `webgpu` section.
  static const BackendId wgpu = BackendId.wgpu;

  /// The backends whose material is written as WGSL into a `webgpu`
  /// section: [webgpu] in a browser and [wgpu] natively.
  static bool readsWgsl(BackendId? backend) =>
      backend == webgpu || backend == wgpu;

  /// [backend] as a backend id, by [BackendId.normalize]: one of the
  /// engine's own by its id or its device's name in any case (`WebGL2`,
  /// `webgl2` and `webgl` are one backend), and any other name exactly as
  /// written. Null stays null.
  ///
  /// **Exact, not by prefix.** A backend from outside is matched by its own
  /// id (`GraphicsDevice.backendId`), the one its `MaterialCompiler` gives:
  /// `webgpu-dawn` is not the engine's WebGPU, and `Vulkan` finds the
  /// compiler registered as `Vulkan`.
  static BackendId? normalize(String? backend) =>
      backend == null ? null : BackendId.normalize(backend);
}

/// The text a [ShaderBundle] built at run time carries in its `sdk` field.
///
/// No backend that loads a run-time bundle compares it — the software
/// rasteriser and WebGL2 compile nothing ahead of time — and the one that
/// does, Impeller, never gets one: [runtimeMaterialBundle] refuses it first.
const String runtimeShaderSdk = 'flutter3d run time';

/// The asset the engine's GLSL headers are read from for WebGL2: one JSON
/// object from each header's path under `flutter3d_shaders/shaders/`
/// (`lib/surface.glsl`) to its text, the map [RuntimeShaders] takes as
/// `engineSources`.
///
/// **What a `Flutter3dView` drawing with WebGL2 reads**, since a browser has
/// no disk to read the headers from. Where the application's build wrote
/// none, the view's run-time shaders have no headers, and a material is off
/// with the sentence that says so.
const String runtimeShaderHeadersAsset =
    'flutter3d_generated/shaders/engine_glsl.json';

/// One material written in the material language, as a bundle [backend] can
/// load with `GraphicsDevice.loadShaders` — decision 4: shaders compiled at
/// run time work where the backend compiles at run time.
///
/// * **cpu**: the bundle carries the source alone, in its material section,
///   which the software device evaluates through its `materialCompiler`.
/// * **webgl**: the source is emitted as GLSL, translated to GLSL ES 3.00
///   against [engineSources] — the engine's own GLSL headers, which a
///   browser has no disk to read them from — and carried beside the source.
/// * **webgpu**: the material's body is written as WGSL and spliced into
///   [webGpuHost] — the engine's own compiled `Unlit` stage, which
///   `flutter3d_webgpu`'s `webGpuMaterialHost()` hands over — and carried
///   with its reflection in a `webgpu` section ([spliceMaterialWgsl]). No
///   compiler runs: glslang and naga, which make the engine's WGSL in the
///   build, do not ship with a game. A material with a `light` block, one
///   reading `instance`, or one sampling a map other than the base colour is
///   refused, with the reason, and is built from `assets_src/` instead.
/// * **wgpu** (since 1.0.0-rc.3): as **webgpu**, against the same host —
///   the native device compiles the same WGSL — so a material a plugin
///   brings draws on Linux and Windows, where wgpu is the default GPU.
/// * **impeller**: refused, for good: its shaders are compiled ahead of time.
///
/// **A backend's own compiler first** (D26): when [compilers] has one for
/// [backend] that compiles while a game runs, the material is handed to it
/// — the stages as GLSL, the engine's headers, and the WebGPU host and
/// full-screen location among its options — and its section goes into the
/// bundle beside the source. One that compiles only in the build refuses,
/// naming the backend, as Impeller does. Without one, the three above.
///
/// Throws a [RuntimeShadersException] for a backend that cannot, for a WebGL2
/// build with no [engineSources], a WebGPU build with no [webGpuHost], and
/// for a source that does not parse — with its line and column. [from]
/// names the source in every message.
///
/// **Version 2 of the language.** A material's `vertex` block becomes its two
/// vertex stages beside the fragment stage on the software backend and
/// WebGL2, and is refused on WebGPU at run time (the build compiles it). A
/// `fullscreen` stage is built for all three: as its source, as GLSL ES, and
/// on WebGPU as WGSL written whole ([fullscreenMaterialWgsl]) at
/// [webGpuFullscreenUvLocation]. A `compute` stage is lowered to the kernel
/// language and carried as a bundle of its kernel for a backend that
/// computes; Impeller and WebGL2 refuse it with an
/// `UnsupportedCapabilityException` naming `DeviceFeature.compute`.
ShaderBundle runtimeMaterialBundle(
  String source, {
  required String? backend,
  required String from,
  Map<String, String>? engineSources,
  PackedStage? webGpuHost,
  int? webGpuFullscreenUvLocation,
  MaterialCompilerRegistry? compilers,
}) {
  final MaterialProgram program;
  try {
    program = parseMaterial(source);
  } on MaterialSyntaxException catch (error, stack) {
    Error.throwWithStackTrace(
      RuntimeShadersException(
        '$from:${error.line}:${error.column}: ${error.message}',
      ),
      stack,
    );
  }
  final name = program.name;
  final kind = RuntimeBackends.normalize(backend);
  if (program.kind == MaterialStageKind.compute) {
    // Lowered to the kernel language, for any backend that computes; the
    // two that do not are refused by naming what they lack.
    if (kind == RuntimeBackends.impeller || kind == RuntimeBackends.webgl) {
      throw UnsupportedCapabilityException(
        DeviceFeature.compute,
        backend: backend!,
        reason:
            '$from: compute stage "$name" runs only where a device '
            'computes; compute its texture on the CPU at load with '
            'MaterialComputeKernel.bake and upload that instead',
      );
    }
    try {
      return kernelBundle(name, <ComputeKernel>[
        lowerMaterialCompute(program).kernel,
      ]);
    } on MaterialSyntaxException catch (error, stack) {
      Error.throwWithStackTrace(
        RuntimeShadersException('$from: ${error.message}'),
        stack,
      );
    }
  }
  final fullscreen = program.kind == MaterialStageKind.fullscreen;
  final vertexStages = emitMaterialVertexStages(
    specializeMaterial(program, MaterialVariant(name)),
  );
  final vertexNames = vertexStages.keys.toList();
  // The debug twin of a material lit by the standard model — the stage the
  // renderer draws while a debug view is on, as the build compiles it.
  final debugStages = emitMaterialDebugStages(
    specializeMaterial(program, MaterialVariant(name)),
  );
  final material = encodeMaterialSection(<String, String>{
    name: source,
    for (final vertex in vertexNames) vertex: source,
    for (final debug in debugStages.keys) debug: source,
  });
  ShaderBundle bundle(Map<String, ByteData> sections) => ShaderBundle(
    name: name,
    sdk: runtimeShaderSdk,
    stages: <ShaderBundleStage>[
      ShaderBundleStage(name, fragment: true),
      for (final debug in debugStages.keys)
        ShaderBundleStage(debug, fragment: true),
      for (final vertex in vertexNames)
        ShaderBundleStage(vertex, fragment: false),
    ],
    sections: sections,
  );
  // The material's WGSL, written from its tree: a full-screen stage written
  // whole, or the body spliced into the engine's compiled `Unlit` stage. Null
  // when this engine was given nothing to write it against.
  PackedStage? webGpuStage() {
    final specialised = specializeMaterial(program, MaterialVariant(name));
    if (fullscreen) {
      final uvLocation = webGpuFullscreenUvLocation;
      return uvLocation == null
          ? null
          : fullscreenMaterialWgsl(
              specialised,
              uvLocation: uvLocation,
              from: from,
            );
    }
    final host = webGpuHost;
    return host == null
        ? null
        : spliceMaterialWgsl(specialised, host, from: from);
  }

  // The binding budget, on every backend that can be handed the engine's
  // headers, counted from the GLSL the emitter writes: the WebGPU section
  // counted it alone before, so a stage over WebGL2's sixteen units was
  // made here and failed to link at its first draw.
  if (engineSources != null && !fullscreen) {
    final specialised = specializeMaterial(program, MaterialVariant(name));
    final glsl = <String, String>{
      name: emitMaterialFragment(specialised),
      ...debugStages,
      ...vertexStages,
    };
    for (final MapEntry(key: stage, value: text) in glsl.entries) {
      final String resolved;
      try {
        resolved = resolveIncludes(text, engineSources, from: from);
      } on GlslTranslateException catch (error, stack) {
        Error.throwWithStackTrace(
          RuntimeShadersException('$from: ${error.message}'),
          stack,
        );
      }
      if (MaterialStageBudget.problemOfGlsl(stage, resolved)
          case final problem?) {
        throw RuntimeShadersException('$from: $problem');
      }
    }
  }
  final compiler = kind == null ? null : compilers?.forBackend(kind);
  if (compiler != null) {
    if (!compiler.compilesAtRunTime) {
      throw RuntimeShadersException(
        '$from: the $kind compiler runs in the build only, so no shader is '
        'compiled on $kind while the game runs. Put the material in '
        'assets_src/ and let flutter3d_build compile it into the bundle',
      );
    }
    final specialised = specializeMaterial(program, MaterialVariant(name));
    try {
      final result = compiler.compile(
        MaterialCompileRequest(
          name: name,
          from: from,
          source: source,
          atRunTime: true,
          engineSources: engineSources ?? const <String, String>{},
          stages: <MaterialStageSource>[
            MaterialStageSource(
              name: name,
              fragment: true,
              glsl: emitMaterialFragment(specialised),
            ),
            for (final MapEntry(key: stage, value: glsl) in debugStages.entries)
              MaterialStageSource(name: stage, fragment: true, glsl: glsl),
            for (final MapEntry(key: stage, value: glsl)
                in vertexStages.entries)
              MaterialStageSource(name: stage, fragment: false, glsl: glsl),
          ],
          options: <String, Object?>{
            'webGpuHost': ?webGpuHost,
            'webGpuFullscreenUvLocation': ?webGpuFullscreenUvLocation,
            // What `WebGpuSectionCompiler` packs: the stages written as WGSL,
            // which only the language's own tree can write.
            if (RuntimeBackends.readsWgsl(kind))
              if (webGpuStage() case final stage?)
                MaterialCompileRequest.webGpuStagesOption:
                    <String, PackedStage>{name: stage},
          },
        ),
      );
      return bundle(<String, ByteData>{
        compiler.bundleSection: result.section,
        ShaderBundle.materialSection: material,
      });
    } on MaterialCompileException catch (refused, stack) {
      Error.throwWithStackTrace(
        RuntimeShadersException('$from: ${refused.message}'),
        stack,
      );
    }
  }
  switch (kind) {
    case RuntimeBackends.cpu:
      return bundle(<String, ByteData>{ShaderBundle.materialSection: material});
    case RuntimeBackends.webgl:
      if (engineSources == null) {
        throw RuntimeShadersException(
          '$from: a material is translated to GLSL ES against the engine\'s '
          'own GLSL headers, and this engine was given none. Hand '
          'RuntimeShaders the headers (flutter3d_shaders\' sources, shipped '
          'as assets) as engineSources; a Flutter3dView reads them from '
          '$runtimeShaderHeadersAsset',
        );
      }
      final specialised = specializeMaterial(program, MaterialVariant(name));
      final glsl = emitMaterialFragment(specialised);
      final Map<String, String> fragment;
      final Map<String, String> vertex;
      try {
        fragment = <String, String>{
          for (final MapEntry(key: stage, value: glsl) in <String, String>{
            name: glsl,
            ...debugStages,
          }.entries)
            stage: translateGlsl(
              glsl,
              engineSources,
              from: from,
              fragment: true,
            ),
        };
        vertex = <String, String>{
          for (final MapEntry(key: stage, value: glsl) in vertexStages.entries)
            stage: translateGlsl(
              glsl,
              engineSources,
              from: from,
              fragment: false,
            ),
        };
      } on GlslTranslateException catch (error, stack) {
        Error.throwWithStackTrace(
          RuntimeShadersException('$from: ${error.message}'),
          stack,
        );
      }
      return bundle(<String, ByteData>{
        ShaderBundle.webglSection: encodeWebGlSection(
          vertex: vertex,
          fragment: fragment,
        ),
        ShaderBundle.materialSection: material,
      });
    case final BackendId wgsl
        when RuntimeBackends.readsWgsl(wgsl) && fullscreen:
      if (webGpuFullscreenUvLocation == null) {
        throw RuntimeShadersException(
          '$from: a full-screen stage is written as WGSL at run time to meet '
          'the engine\'s full-screen vertex stage, and this engine was not '
          'told where it hands over the coordinates. Hand RuntimeShaders '
          'flutter3d_webgpu\'s webGpuFullscreenUvLocation() as '
          'webGpuFullscreenUvLocation',
        );
      }
      final String document;
      try {
        document = wgslSectionDocument(
          vertex: const <String, PackedStage>{},
          fragment: <String, PackedStage>{name: webGpuStage()!},
        );
      } on WgslSectionException catch (error, stack) {
        Error.throwWithStackTrace(
          RuntimeShadersException('$from: ${error.message}'),
          stack,
        );
      }
      return bundle(<String, ByteData>{
        ShaderBundle.webgpuSection: Uint8List.fromList(
          utf8.encode(document),
        ).buffer.asByteData(),
        ShaderBundle.materialSection: material,
      });
    case final BackendId wgsl when RuntimeBackends.readsWgsl(wgsl):
      if (webGpuHost == null) {
        throw RuntimeShadersException(
          '$from: a material is built for WebGPU at run time inside the '
          'engine\'s own compiled stage, and this engine was given none. Hand '
          'RuntimeShaders flutter3d_webgpu\'s webGpuMaterialHost() as '
          'webGpuHost',
        );
      }
      final spliced = webGpuStage()!;
      final String document;
      try {
        document = wgslSectionDocument(
          vertex: const <String, PackedStage>{},
          fragment: <String, PackedStage>{name: spliced},
        );
      } on WgslSectionException catch (error, stack) {
        Error.throwWithStackTrace(
          RuntimeShadersException('$from: ${error.message}'),
          stack,
        );
      }
      return bundle(<String, ByteData>{
        ShaderBundle.webgpuSection: Uint8List.fromList(
          utf8.encode(document),
        ).buffer.asByteData(),
        ShaderBundle.materialSection: material,
      });
    case RuntimeBackends.impeller:
      throw RuntimeShadersException(
        '$from: Impeller runs shaders compiled ahead of time by impellerc, '
        'which ships with the Flutter SDK and not with a game, so no shader '
        'is compiled on it while the game runs. Put the material in '
        'assets_src/ and let flutter3d_build compile it into the bundle',
      );
    case null:
      throw RuntimeShadersException(
        '$from: this engine draws nothing, so there is no backend to compile '
        'the material for',
      );
    default:
      throw RuntimeShadersException(
        '$from: "$backend" is not a backend this engine can compile a shader '
        'for at run time; ${RuntimeBackends.webgl}, ${RuntimeBackends.webgpu}, '
        '${RuntimeBackends.wgpu} and ${RuntimeBackends.cpu} can',
      );
  }
}

/// A render step a plugin brought as data: a full-screen fragment stage at
/// an anchor, switched like the engine's own steps.
final class RuntimeRenderStep {
  /// A step named [name] at [anchor], drawn by [shaders]; by default over
  /// the scene's light every frame, with no needs and no ordering.
  const RuntimeRenderStep({
    required this.name,
    required this.anchor,
    required this.shaders,
    this.present = false,
    this.needs = const <String>[],
    this.after = const <String>[],
    this.before = const <String>[],
    this.program,
    this.lightTypes,
    this.history = false,
  });

  /// The step's name and its pass's name: `<plugin id>.<step>`.
  final String name;

  /// Whether a stage in the material language reads what the step drew the
  /// frame before, as the texture it binds to
  /// `FullscreenEffect.defaultHistorySlot` (`texture past =
  /// history_texture;`) — since 1.0.0-rc.3. What `FullscreenEffect`'s own
  /// `history` is, for a step whose stage is built while the game runs: a
  /// trail, an afterimage, light that drifts and settles. Off by default; a
  /// raw stage per backend has no history to read.
  final bool history;

  /// What drives the step frame by frame — a Wasm render module of the
  /// plugin's — or null for a step drawn every frame with its uniforms at
  /// their defaults. A driven step draws a frame only when the program
  /// says so, with the uniforms it set; it is written in the material
  /// language, since a raw stage has no uniforms the program could name.
  final RenderProgram? program;

  /// The renderer's light types, which a [program] asks the codes of; null
  /// where it asks none.
  final LightTypes? lightTypes;

  /// Where the pass goes.
  final RenderAnchor anchor;

  /// The fragment stage, by backend, as source that backend compiles at run
  /// time — GLSL ES 3.00 for [RuntimeBackends.webgl]. Decision 15 allows a
  /// raw stage per backend; a backend missing here switches the step off
  /// and says so.
  ///
  /// **Or one stage for all of them** (1.0): under [materialStage], a
  /// `fullscreen` source in the material language, built for whichever
  /// backend the engine draws with — the software rasteriser, WebGL2 and
  /// WebGPU while the game runs; Impeller from the build.
  final Map<String, String> shaders;

  /// The key of [shaders] a stage written in the material language goes
  /// under, in place of a backend's name — `"shaders": {"material":
  /// "vignette.f3dmat"}` in a `.f3dplugin`.
  static const String materialStage = 'material';

  /// Whether it draws over the finished picture (`frame`, after tone
  /// mapping) rather than over the scene's light (`hdr_color`).
  final bool present;

  /// Built-in steps it cannot run without, by name: `bloom`.
  final List<String> needs;

  /// Other nodes at [anchor] it goes after, by name.
  final List<String> after;

  /// Other nodes at [anchor] it goes before, by name.
  final List<String> before;
}

/// Materials and render steps compiled while the game runs.
///
/// **A registry the application hands the engine beside the renderer's**:
/// it holds the doors a run-time shader needs — the device's `loadShaders`,
/// the renderer's `renderSteps.addMaterials`, for WebGL2 the
/// engine's GLSL headers, and for WebGPU the engine's compiled stage a
/// material is spliced into (`webGpuMaterialHost()` from
/// `flutter3d_webgpu`) — so a plugin brings source and nothing else.
///
/// **A `Flutter3dView` builds one of its own** for the device it opened,
/// with each of those doors, when the application hands it none; one the
/// application hands it is used instead. What is built here by hand is for
/// an engine put together without the view.
///
/// A raw render step is compiled on WebGL2 alone: its stage is a whole
/// fragment shader in one backend's language, and on WebGPU it would come
/// with no reflection to bind it by.
///
/// ```dart
/// final shaders = RuntimeShaders(
///   backend: RuntimeBackends.cpu,
///   loadShaders: device.loadShaders,
///   addMaterials: renderer.renderSteps.addMaterials,
/// );
/// EngineLoop(
///   input: input,
///   backend: RuntimeBackends.cpu,
///   registries: [renderer.renderSteps, shaders],
///   plugins: [glow],
/// );
/// ```
///
/// **A material or a step the backend cannot compile is off, not an
/// error.** Decision 15: a missing backend switches the step off and reports
/// why. [statuses] holds the reason for each, by name, and the rest of the
/// plugin installs. Compiling and loading are asynchronous; a material is
/// in the renderer, and a step draws, from the frame after its library
/// arrives. [settled] completes when nothing is pending.
///
/// **On Impeller a material is found, not compiled** (D19). `impellerc`
/// ships with the Flutter SDK and not with a game, so `flutter3d_build`'s
/// hook compiles every installed plugin's materials into the project for the
/// SDK that builds it; [prebuilt] hands back that bundle for a material's
/// name (`EngineBundleStamp.projectMaterialAsset`). A material it has no
/// bundle for is off with a [MissingShaderStageException] in [refusals]
/// naming the stage and the plugin. A render step's stage in the material
/// language is found the same way, by its stage's name in the plugin's
/// namespace (`acme__Pulse`, the name the hook compiled it under), and a
/// step with none is off under the step's name.
final class RuntimeShaders extends PluginRegistry {
  /// A registry building shaders for [backend] (normalised, see
  /// [RuntimeBackends.normalize]), loading each with [loadShaders] and
  /// adding the materials to the renderer with [addMaterials].
  ///
  /// [engineSources], [webGpuHost], [webGpuFullscreenUvLocation] and
  /// [compilers] are what [runtimeMaterialBundle] takes for WebGL2, WebGPU
  /// and a backend's own compiler; a build that needs one and lacks it
  /// switches the material off with the reason. [prebuilt] finds the
  /// bundle the build compiled for a material, or for a render step's
  /// stage, on Impeller by the stage's name, null where the build made none.
  RuntimeShaders({
    required String? backend,
    required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
    required Registration Function(ShaderLibrary library) addMaterials,
    Map<String, String>? engineSources,
    PackedStage? webGpuHost,
    int? webGpuFullscreenUvLocation,
    MaterialCompilerRegistry? compilers,
    Future<ByteData?> Function(String material)? prebuilt,
  }) : _store = _ShaderStore(
         RuntimeBackends.normalize(backend),
         loadShaders,
         addMaterials,
         engineSources,
         webGpuHost,
         webGpuFullscreenUvLocation,
         compilers,
         prebuilt,
       ),
       _scope = null;

  RuntimeShaders._scoped(this._store, this._scope);

  final _ShaderStore _store;
  final PluginScope? _scope;

  /// The backend shaders are built for, normalised — see
  /// [BackendId.normalize].
  BackendId? get backend => _store.backend;

  /// Every material and step added, by name, and why each is off — null for
  /// one that is on or still loading.
  Map<String, String?> get statuses =>
      Map<String, String?>.unmodifiable(_store.statuses);

  /// The typed reason a material or a step is off, by name, where there is
  /// one to throw: a stage the build did not compile for Impeller is a
  /// [MissingShaderStageException]. Its message is the one in [statuses].
  Map<String, Flutter3dException> get refusals =>
      Map<String, Flutter3dException>.unmodifiable(_store.refusals);

  /// The lighting model a material added here is drawn with, once it is
  /// loaded: `RenderMaterial(lighting: shaders.lighting('RimGlow'))`. Null before
  /// then, and for a material that is off.
  LightingModel? lighting(String material) => _store.lighting[material];

  /// Completes once every load asked for so far has arrived or failed.
  Future<void> get settled => Future.wait(_store.pending.toList());

  /// Compiles [source] for this engine's backend and adds it to the
  /// renderer's materials once loaded. [from] names it in every message.
  ///
  /// The registration takes it out of the renderer again.
  ///
  /// **In the plugin's namespace.** Through the view of a plugin from
  /// outside the engine, the bare name the source writes (`material Ink`)
  /// is compiled as `<namespace>__Ink` (`materialStageIn`), the source
  /// renamed to match, so its lighting model is `<namespace>.Ink` whatever
  /// the file wrote; a name in another plugin's namespace is a
  /// [PluginException].
  Registration addMaterial(String source, {required String from}) {
    final String name;
    // [source], in the plugin's namespace.
    final String named;
    final ShaderBundle bundle;
    try {
      final parsed = parseMaterial(source);
      final manifest = _scope?.manifest;
      final stage = manifest == null || manifest.isEngine
          ? parsed.name
          : materialStageIn(manifest.namespace, parsed.name);
      if (stage == null) {
        throw PluginException(
          '${_owner()} brought the material "${parsed.name}", which is named '
          'in another plugin\'s namespace: a plugin writes the bare name, '
          'which it compiles as "${manifest!.namespace}__<Name>"',
        );
      }
      named = stage == parsed.name
          ? source
          : renameMaterialSource(source, stage);
      final program = stage == parsed.name ? parsed : parseMaterial(named);
      name = program.name;
      if (program.kind != MaterialStageKind.surface) {
        throw PluginException(
          '${_owner()} brought "$name", a ${program.kind} stage, as a '
          'material: a full-screen stage is a render step\'s, under its '
          '"shaders" as "material"',
        );
      }
    } on MaterialSyntaxException catch (error, stack) {
      // A source that does not parse is the author's mistake on every
      // backend, so it fails the install rather than switching anything off.
      Error.throwWithStackTrace(
        PluginException(
          '${_owner()} brought a material that does not parse: '
          '$from:${error.line}:${error.column}: ${error.message}',
        ),
        stack,
      );
    }
    if (_store.backend == RuntimeBackends.impeller) {
      return _prebuiltMaterial(named, name);
    }
    try {
      bundle = runtimeMaterialBundle(
        named,
        backend: _store.backend,
        from: from,
        engineSources: _store.engineSources,
        webGpuHost: _store.webGpuHost,
        webGpuFullscreenUvLocation: _store.webGpuFullscreenUvLocation,
        compilers: _store.compilers,
      );
    } on RuntimeShadersException catch (refused) {
      _store.statuses[name] = refused.message;
      return _tracked(Registration(() => _store.statuses.remove(name)));
    }
    _store.statuses[name] = null;
    Registration? added;
    var cancelled = false;
    _store.load(bundle, name, (library) {
      if (cancelled) return;
      added = _store.addMaterials(library);
      _store.lighting[name] = describeMaterial(
        parseMaterial(named),
      ).lightingModel(label: name, shaderName: name);
    });
    return _tracked(
      Registration(() {
        cancelled = true;
        added?.cancel();
        _store.lighting.remove(name);
        _store.statuses.remove(name);
      }),
    );
  }

  /// [name] on Impeller: the project's compiled bundle of it, from
  /// [_ShaderStore.prebuilt], added once loaded, or the typed refusal when
  /// there is none.
  Registration _prebuiltMaterial(String source, String name) {
    final missing = MissingShaderStageException(
      name,
      need: _scope?.manifest.id,
      backend: 'Impeller',
      detail:
          'Impeller runs what impellerc compiled ahead of time, and '
          'flutter3d_build\'s hook compiles every installed plugin\'s '
          'materials into ${EngineBundleStamp.projectMaterialAsset(name)} '
          'for the SDK the application is built with; '
          '${_store.prebuilt == null ? 'this engine was given no way to read it' : 'the build did not write it'}.',
    );
    Registration? added;
    var cancelled = false;
    void refuse(Flutter3dException refusal) {
      _store.statuses[name] = refusal.message;
      _store.refusals[name] = refusal;
    }

    final find = _store.prebuilt;
    if (find == null) {
      refuse(missing);
    } else {
      _store.statuses[name] = null;
      late final Future<void> done;
      done = find(name)
          .then((bytes) async {
            if (cancelled) return;
            if (bytes == null) return refuse(missing);
            final library = await _store.loadShaders(bytes);
            if (cancelled) return;
            if (library[name] == null) return refuse(missing);
            added = _store.addMaterials(library);
            _store.lighting[name] = describeMaterial(
              parseMaterial(source),
            ).lightingModel(label: name, shaderName: name);
          })
          .catchError((Object error) {
            _store.statuses[name] = 'the device refused it: $error';
            if (error is Flutter3dException) _store.refusals[name] = error;
          })
          .whenComplete(() => _store.pending.remove(done));
      _store.pending.add(done);
    }
    return _tracked(
      Registration(() {
        cancelled = true;
        added?.cancel();
        _store.lighting.remove(name);
        _store.statuses.remove(name);
        _store.refusals.remove(name);
      }),
    );
  }

  /// Adds [step] to [into] — the renderer's steps as the same plugin sees
  /// them — with a pass that draws once its stage for this backend is
  /// loaded.
  ///
  /// A backend [step] has no stage for adds the step anyway, switched off,
  /// with the reason in [statuses]: `FrameResult.skipped` names it, and a
  /// plugin list can say why.
  Registration addRenderStep(RuntimeRenderStep step, RendererSteps into) {
    final needs = <RenderStep>{
      for (final name in step.needs) _builtInStep(name, step.name),
    };
    final renderStep = RenderStep(step.name, needs: needs);
    final node = _RuntimeEffectNode(
      step.name,
      present: step.present,
      program: step.program,
      lightTypes: step.lightTypes,
    );
    final registrations = <Registration>[
      into.addStep(renderStep),
      into.addNode(
        node,
        at: step.anchor,
        step: renderStep,
        after: step.after,
        before: step.before,
      ),
    ];
    final backend = _store.backend;
    final source = backend == null ? null : step.shaders[backend];
    final material = step.shaders[RuntimeRenderStep.materialStage];
    if (material != null && backend != null) {
      _materialStep(step, material, node);
    } else if (step.program != null && backend != null) {
      _store.statuses[step.name] =
          'render step "${step.name}" is driven by a render program, which '
          'sets the uniforms of a stage written in the material language: '
          'give it "shaders": {"material": …}';
    } else if (source == null) {
      _store.statuses[step.name] = backend == null
          ? 'this engine draws nothing'
          : 'it has a stage for ${step.shaders.keys.join(', ')} and this '
                'engine draws with $backend';
    } else if (backend != RuntimeBackends.webgl) {
      _store.statuses[step.name] =
          'a raw stage is compiled at run time on '
          '${RuntimeBackends.webgl} only; this engine draws with $backend';
    } else {
      _store.statuses[step.name] = null;
      final bundle = ShaderBundle(
        name: step.name,
        sdk: runtimeShaderSdk,
        stages: <ShaderBundleStage>[
          ShaderBundleStage(step.name, fragment: true),
        ],
        sections: <String, ByteData>{
          ShaderBundle.webglSection: encodeWebGlSection(
            vertex: const <String, String>{},
            fragment: <String, String>{step.name: source},
          ),
        },
      );
      _store.load(bundle, step.name, (library) {
        final shader = library[step.name];
        if (shader == null) {
          _store.statuses[step.name] =
              'the loaded library has no stage named '
              '"${step.name}"';
          return;
        }
        node.effect = step.present
            ? FullscreenEffect.present(name: step.name, shader: shader)
            : FullscreenEffect.overlay(name: step.name, shader: shader);
      });
    }
    return _tracked(
      Registration(() {
        node.effect = null;
        for (final registration in registrations.reversed) {
          registration.cancel();
        }
        _store.statuses.remove(step.name);
        _store.refusals.remove(step.name);
      }),
    );
  }

  /// A render step whose stage is written in the material language — a
  /// `fullscreen` source, version 2 — built for this engine's backend as a
  /// material is, and drawn with its uniforms at their defaults.
  void _materialStep(
    RuntimeRenderStep step,
    String source,
    _RuntimeEffectNode node,
  ) {
    final MaterialProgram program;
    try {
      program = parseMaterial(source);
    } on MaterialSyntaxException catch (error, stack) {
      Error.throwWithStackTrace(
        PluginException(
          'render step "${step.name}" is written in the material language and '
          'does not parse: ${error.line}:${error.column}: ${error.message}',
        ),
        stack,
      );
    }
    if (program.kind != MaterialStageKind.fullscreen) {
      throw PluginException(
        'render step "${step.name}" is a ${program.kind} source; a render '
        'step\'s stage is a "fullscreen" one',
      );
    }
    // A data step has no way yet to say what a texture of the stage's own
    // is bound to (a `reads:` key is for a later version), and drawn as it
    // was, it drew with the sampler unbound: refused, saying so.
    final own = <String>[
      for (final slot in program.textures)
        if (slot.bindingName != 'scene_texture' &&
            !(step.history &&
                slot.bindingName == FullscreenEffect.defaultHistorySlot))
          slot.name,
    ];
    if (own.isNotEmpty) {
      _store.statuses[step.name] =
          'render step "${step.name}" samples ${own.join(', ')}, and a step '
          'from data has no way to name a texture for it: sample only '
          '`scene`, or add the stage from Dart with FullscreenEffect.material';
      return;
    }
    final bindings = describeMaterial(program);
    // What a driving program names must be the stage's: a parameter it
    // sets and the stage does not read would be a number nothing draws.
    final unknown = <String>[
      for (final name in step.program?.parameters ?? const <String>[])
        if (!bindings.uniforms.containsKey(name)) name,
    ];
    if (unknown.isNotEmpty) {
      _store.statuses[step.name] =
          'render step "${step.name}" is driven by a program that sets '
          '${unknown.join(', ')}, which its stage "${program.name}" has no '
          'uniform of; its uniforms are '
          '${bindings.uniforms.keys.isEmpty ? 'none' : bindings.uniforms.keys.join(', ')}';
      return;
    }
    void arrived(LoadedShaderLibrary library, String stage) {
      final shader = library[stage];
      if (shader == null) {
        _store.statuses[step.name] =
            'the loaded library has no stage named "$stage"';
        return;
      }
      final parameters = <String, Float32List>{
        for (final MapEntry(:key, :value) in bindings.uniforms.entries)
          key: Float32List.fromList(value),
      };
      final uniforms = <String, Map<String, Float32List>>{
        if (bindings.uniforms.isNotEmpty) 'MaterialParams': parameters,
      };
      // The lists the effect binds, which a program writes in place.
      node.parameters = parameters;
      node.effect = step.present
          ? FullscreenEffect.present(
              name: step.name,
              shader: shader,
              uniforms: uniforms,
              readsSurface: bindings.readsSurfaceBuffer,
              history: step.history,
            )
          : FullscreenEffect.overlay(
              name: step.name,
              shader: shader,
              uniforms: uniforms,
              readsSurface: bindings.readsSurfaceBuffer,
              history: step.history,
            );
    }

    if (_store.backend == RuntimeBackends.impeller) {
      // The name the build hook compiled the source under: a plugin from
      // outside the engine has its stages in its namespace, as its
      // materials do (`materialStageIn`).
      final manifest = _scope?.manifest;
      final stage = manifest == null || manifest.isEngine
          ? program.name
          : materialStageIn(manifest.namespace, program.name) ?? program.name;
      return _prebuiltStep(
        step.name,
        stage,
        (library) => arrived(library, stage),
      );
    }
    final ShaderBundle bundle;
    try {
      bundle = runtimeMaterialBundle(
        source,
        backend: _store.backend,
        from: step.name,
        engineSources: _store.engineSources,
        webGpuHost: _store.webGpuHost,
        webGpuFullscreenUvLocation: _store.webGpuFullscreenUvLocation,
        compilers: _store.compilers,
      );
    } on RuntimeShadersException catch (refused) {
      _store.statuses[step.name] = refused.message;
      return;
    }
    _store.statuses[step.name] = null;
    _store.load(bundle, step.name, (library) => arrived(library, program.name));
  }

  /// The render step [name] on Impeller, whose stage [stage] is found as a
  /// material's is (D19): the bundle the build compiled of it, from
  /// [_ShaderStore.prebuilt], handed to [arrived] once loaded, or the typed
  /// refusal when there is none.
  void _prebuiltStep(
    String name,
    String stage,
    void Function(LoadedShaderLibrary library) arrived,
  ) {
    final missing = MissingShaderStageException(
      stage,
      need: _scope?.manifest.id,
      backend: 'Impeller',
      detail:
          'Impeller runs what impellerc compiled ahead of time, and render '
          'step "$name" draws there with the bundle the build compiled of '
          'its stage; '
          '${_store.prebuilt == null ? 'this engine was given no way to read it' : 'the build did not write it'}.',
    );
    void refuse(Flutter3dException refusal) {
      _store.statuses[name] = refusal.message;
      _store.refusals[name] = refusal;
    }

    final find = _store.prebuilt;
    if (find == null) return refuse(missing);
    _store.statuses[name] = null;
    late final Future<void> done;
    done = find(stage)
        .then((bytes) async {
          if (bytes == null) return refuse(missing);
          final library = await _store.loadShaders(bytes);
          if (library[stage] == null) return refuse(missing);
          arrived(library);
        })
        .catchError((Object error) {
          _store.statuses[name] = 'the device refused it: $error';
          if (error is Flutter3dException) _store.refusals[name] = error;
        })
        .whenComplete(() => _store.pending.remove(done));
    _store.pending.add(done);
  }

  RenderStep _builtInStep(String name, String wanted) {
    final word = engineWordFor(name);
    for (final step in RenderStep.values) {
      if (step.name == name || step.name == word) return step;
    }
    throw PluginException(
      'render step "$wanted" needs "$name", which is not one of the '
      'renderer\'s own steps (${RenderStep.values.map((s) => s.name).join(', ')})',
    );
  }

  Registration _tracked(Registration registration) {
    _scope?.track(registration);
    return registration;
  }

  String _owner() =>
      _scope == null ? 'the application' : 'plugin "${_scope.manifest.id}"';

  @override
  RuntimeShaders forPlugin(PluginScope scope) =>
      RuntimeShaders._scoped(_store, scope);
}

final class _ShaderStore {
  _ShaderStore(
    this.backend,
    this.loadShaders,
    this.addMaterials,
    this.engineSources,
    this.webGpuHost,
    this.webGpuFullscreenUvLocation,
    this.compilers,
    this.prebuilt,
  );

  final BackendId? backend;
  final Future<ByteData?> Function(String material)? prebuilt;
  final Map<String, Flutter3dException> refusals =
      <String, Flutter3dException>{};
  final Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders;
  final Registration Function(ShaderLibrary library) addMaterials;
  final Map<String, String>? engineSources;
  final PackedStage? webGpuHost;
  final int? webGpuFullscreenUvLocation;
  final MaterialCompilerRegistry? compilers;

  // Insertion order throughout: a list of statuses reads in the order the
  // plugins asked, never by hash.
  final Map<String, String?> statuses = <String, String?>{};
  final Map<String, LightingModel> lighting = <String, LightingModel>{};
  final Set<Future<void>> pending = <Future<void>>{};

  void load(
    ShaderBundle bundle,
    String name,
    void Function(LoadedShaderLibrary library) arrived,
  ) {
    late final Future<void> done;
    done = loadShaders(bundle.encode())
        .then(arrived)
        .catchError((Object error) {
          statuses[name] = 'the device refused it: $error';
        })
        .whenComplete(() => pending.remove(done));
    pending.add(done);
  }
}

/// The pass a [RuntimeRenderStep] draws: a full-screen effect that waits for
/// its stage.
///
/// Registered when the plugin installs, which is synchronous, and drawing
/// from the frame after the device hands its library back, which is not.
/// Until then it is inactive, which the frame reports the way it reports any
/// pass that is switched off.
final class _RuntimeEffectNode extends RenderNode {
  _RuntimeEffectNode(
    this.name, {
    required this.present,
    this.program,
    this.lightTypes,
  });

  @override
  final String name;

  final bool present;

  /// What drives the step, or null for one drawn every frame.
  final RenderProgram? program;

  /// The renderer's light types, for the codes [program] asks.
  final LightTypes? lightTypes;

  /// The effect once its stage is loaded.
  FullscreenEffect? effect;

  /// The stage's uniforms the effect binds, by name, which [program]
  /// writes in place; set with [effect].
  Map<String, Float32List> parameters = const <String, Float32List>{};

  /// What [program] is handed, made once and reused frame to frame.
  late final _ProgramFrame _driven = _ProgramFrame(this);

  ResourceId get _target =>
      present ? FrameResourceIds.frame : FrameResourceIds.hdrColor;

  @override
  List<ResourceId> get reads => <ResourceId>[_target];

  @override
  List<ResourceId> get writes => <ResourceId>[_target];

  @override
  bool get isActive => effect != null;

  @override
  RenderAnchor get defaultAnchor =>
      present ? RenderAnchor.beforePresent : RenderAnchor.afterScene;

  /// Once a frame: it is a full-screen pass over the whole picture.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  @override
  void execute(RenderFrame frame) {
    final effect = this.effect;
    if (effect == null) return;
    final program = this.program;
    if (program == null) return effect.execute(frame);
    // The program runs first and says whether the step draws: a program
    // that throws takes the node off with what it threw, as any node.
    program.run(_driven..begin(frame));
    if (_driven.drew) effect.execute(frame);
  }
}

/// A frame as a [RenderProgram] sees it: the node's parameters to set, and
/// whether to draw.
final class _ProgramFrame extends RenderProgramFrame {
  _ProgramFrame(this._node);

  final _RuntimeEffectNode _node;
  late RenderFrame _frame;
  bool drew = false;

  void begin(RenderFrame frame) {
    _frame = frame;
    drew = false;
  }

  @override
  int get frame => _frame.frameIndex;

  @override
  int get view => _frame.viewIndex;

  /// The frame's time, in seconds.
  @override
  double get time => _frame.timeSeconds;

  @override
  int get width => _frame.width;

  @override
  int get height => _frame.height;

  Float32List _parameter(int index) {
    final names = _node.program!.parameters;
    if (index < 0 || index >= names.length) {
      throw PluginException(
        'render step "${_node.name}": its program set parameter $index of '
        '${names.length}',
      );
    }
    return _node.parameters[names[index]] ??
        (throw PluginException(
          'render step "${_node.name}": its stage has no uniform '
          '"${names[index]}"',
        ));
  }

  @override
  void setParameter(RenderParameterWrite write) {
    final RenderParameterWrite(:parameter, :component, :values) = write;
    final into = _parameter(parameter);
    final end = component + values.length;
    if (component < 0 || end > into.length) {
      final name = _node.program!.parameters[parameter];
      throw PluginException(
        values.length == 1
            ? 'render step "${_node.name}": its program set component '
                  '$component of "$name", which has ${into.length}'
            : 'render step "${_node.name}": its program handed '
                  '${values.length} floats from component $component to '
                  '"$name", which has ${into.length}',
      );
    }
    into.setRange(component, end, values);
  }

  @override
  void draw() => drew = true;

  /// Into the frame's own list, `FrameResult.overflows`.
  @override
  void reportOverflow(RenderProgramOverflow overflow) =>
      _frame.services.reportOverflow(
        ResourceOverflow(
          resource: overflow.resource,
          capacity: overflow.capacity,
          dropped: overflow.dropped,
        ),
      );

  @override
  int? lightCode(String name) => _node.lightTypes?.codeNamed(name);
}
