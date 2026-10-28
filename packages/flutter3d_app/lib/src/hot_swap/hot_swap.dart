/// What a hot reload does to a running 3D world, in debug builds.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeShadersException, runtimeMaterialBundle;
import 'package:flutter3d_core/flutter3d_core.dart' show parseMaterial;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show decodeMaterialSection;
import 'package:flutter3d_plugin_api/internal.dart'
    show registerFlutter3dExtension;
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop;

export 'file_changes_native.dart'
    if (dart.library.js_interop) 'file_changes_web.dart';

part 'hot_swap_documents.dart';

/// Reads the current bytes of a shader bundle an application loaded itself,
/// or null when they cannot be read now.
typedef ShaderBundleSource = Future<ByteData?> Function();

/// Reads the current bytes of a model file, or null when they cannot be read
/// now.
typedef ModelBytesSource = Future<Uint8List?> Function();

/// Builds a model from a file's bytes, on the device the game draws with.
typedef ModelBuild = Future<ModelAsset> Function(Uint8List bytes);

/// Reads the current bytes of an image file, or null when they cannot be
/// read now.
typedef TextureBytesSource = Future<Uint8List?> Function();

/// Uploads an image file's bytes as a texture, or null when they do not
/// decode into one.
typedef TextureBuild = Future<TextureHandle?> Function(Uint8List bytes);

/// A prefiltered environment cube and how many levels it has below its base,
/// the two things `Scene.environment` and `Scene.environmentLevels` take.
typedef BuiltEnvironment = EnvironmentCube;

/// Builds an environment from a panorama file's bytes, or null when they do
/// not decode into one.
typedef EnvironmentBuild = Future<BuiltEnvironment?> Function(Uint8List bytes);

/// The renderers and shader libraries a running application has, and what to
/// do with them when its code or its shaders change under it.
///
/// **Flutter already swaps the bundle; nothing redrew with it.** The engine's
/// own bundle is loaded from an asset, and Flutter 3.47 reinitializes a
/// library loaded that way on every hot reload whose shaders changed. A
/// library keeps its handles through that, but a pipeline linked from the old
/// code keeps drawing it until it is linked again, so the new shaders reached
/// the library and never the picture. [swap] relinks every renderer this
/// knows of, which is the engine's half of the reload, and refreshes the
/// bundles an application loaded from bytes, which Flutter's half never
/// reaches.
///
/// **Relinked every time, not only when a bundle changed.** Whether Flutter
/// reinitialized the engine's bundle is not observable from here, and a
/// relink costs one link per pipeline on the next frame — the cost of the
/// first frame — once per hot reload, in a debug build.
///
/// **A bundle that does not load keeps the last one that did.** A refused
/// refresh leaves its library as it was (`LoadedShaderLibrary.refresh`
/// promises that), so a shader with a mistake in it costs a message in the
/// report, not the picture.
///
/// Debug builds only: in a profile or release build every method returns at
/// once and holds nothing. What reaches it: `SceneSurface` and the Flame
/// bridge's widget register their renderer and call [swap] from
/// `reassemble`, which is what a hot reload runs; an application registers
/// the bundles it loads itself with [registerLibrary]; and a tool reaches the
/// same thing through the VM service as `ext.flutter3d.assets.swap`, or,
/// with `last=true`, the report of the swap running or the last one that
/// ran ([lastReport]): what an editor reads after a hot reload, whose
/// `reassemble` already swapped, to say what was refused.
///
/// A swap and not a reload in its names because `reload` is a weapon's here:
/// CONTRIBUTING.md keeps that word out of the packages, and the structure
/// check holds them to it.
final class HotSwap {
  /// A coordinator of its own, apart from [instance]: what a test makes, and
  /// what an application that runs two engines and swaps their assets apart
  /// gives each. [enabled] is off in profile and release builds unless said.
  HotSwap({this.enabled = kDebugMode});

  /// The one every widget and application registers with: process-wide,
  /// because hot reload is, and what it reloads with it. A replay reads it
  /// through `replayAfterHotSwap(hotSwap:)`, and a test or a second engine
  /// makes its own with the constructor.
  static final HotSwap instance = HotSwap();

  /// False in profile and release builds, where nothing reloads.
  final bool enabled;

  final List<WeakReference<Renderer>> _renderers = <WeakReference<Renderer>>[];
  final List<_Library> _libraries = <_Library>[];
  final List<SwappableModel> _models = <SwappableModel>[];
  final List<SwappableTexture> _textures = <SwappableTexture>[];
  final List<SwappableEnvironment> _environments = <SwappableEnvironment>[];
  final List<WeakReference<Scene>> _scenes = <WeakReference<Scene>>[];
  final List<_MaterialSource> _sources = <_MaterialSource>[];
  final List<SwappablePipeline> _pipelines = <SwappablePipeline>[];
  final List<SwappableLevel> _levels = <SwappableLevel>[];
  final Map<String, Map<String, Object?>> _overrides =
      <String, Map<String, Object?>>{};

  /// Counts the reloads that finished, for a host that draws only on demand
  /// and has to draw once more to show the new shaders.
  final ValueNotifier<int> swaps = ValueNotifier<int>(0);

  Future<HotSwapReport>? _running;

  /// The report of the last [swap] that finished, or null before the first:
  /// what a hot reload's own swap, run from `reassemble`, said.
  HotSwapReport? get lastReport => _last;
  HotSwapReport? _last;
  static bool _extensionRegistered = false;

  /// Remembers [renderer] until it is garbage, to relink it on [swap].
  void registerRenderer(Renderer renderer) {
    if (!enabled) return;
    _renderers.removeWhere((WeakReference<Renderer> r) => r.target == null);
    if (_renderers.any((WeakReference<Renderer> r) => r.target == renderer)) {
      return;
    }
    _renderers.add(WeakReference<Renderer>(renderer));
    _registerExtension();
  }

  /// Remembers [library], loaded from bytes by the application, to refresh
  /// it on [swap] from whatever [read] returns then.
  ///
  /// A bundle loaded from an asset by `flutter_gpu` itself needs no
  /// registration: Flutter reinitializes those. One loaded through
  /// `GraphicsDevice.loadShaders` from bytes the application read does,
  /// because nothing else knows where the bytes came from.
  void registerLibrary(
    LoadedShaderLibrary library, {
    required ShaderBundleSource read,
    ByteData? loadedFrom,
    void Function(ByteData bytes)? onRefreshed,
  }) {
    if (!enabled) return;
    _libraries.removeWhere((_Library l) => l.library.target == null);
    _libraries.add(
      _Library(
        WeakReference<LoadedShaderLibrary>(library),
        read,
        loadedFrom == null ? null : _fingerprint(loadedFrom),
        onRefreshed,
      ),
    );
    _registerExtension();
  }

  /// Loads the material the build hook compiled [sourcePath] — a `.f3dmat`
  /// under `assets_src/` — into, onto [device], and watches it — `P8`.
  ///
  /// **The one call a game makes for a material it writes in the language.**
  /// Hand [HotMaterials.library] to the renderer — as its `materials`, or
  /// through `renderer.renderSteps.addMaterials`, once for every `.f3dmat` — and
  /// bind each `RenderMaterial` drawn with one of its stages through
  /// [HotMaterials.bind]. A hot reload after the source was edited and the
  /// hook compiled it again refreshes the library and relinks every
  /// registered renderer, so the next frame draws the edit — on the software
  /// backend too, which compiles the new source the bundle carries — and
  /// gives every bound material the lighting model the new source describes,
  /// so an edit that starts sampling a map or declares a new uniform binds
  /// as the new program does.
  ///
  /// [read] stands in for the asset bundle in a test. Throws a [StateError]
  /// naming the file when there is nothing compiled to read — the hook has
  /// not run, or the path is not under `assets_src/`.
  ///
  /// **[readSource], the `.f3dmat` itself, is seen without a rebuild.**
  /// Given it (a debug build reading the file from the project on disk),
  /// a swap after the source changed compiles it while the game runs, on a
  /// backend that compiles at run time, and refreshes the library from
  /// that; see [registerMaterialSource], which [compileSource] is handed
  /// to (WebGL2 and WebGPU compile with the inputs `RuntimeShaders` takes).
  /// Without it, an edit is seen once the hook has compiled it into the
  /// bundle and a hot reload ran.
  Future<HotMaterials> loadMaterial(
    String sourcePath, {
    required GraphicsDevice device,
    ShaderBundleSource? read,
    MaterialSourceRead? readSource,
    MaterialSourceCompile? compileSource,
  }) async {
    final generated = generatedMaterialPathFor(sourcePath);
    final source =
        read ??
        () async {
          try {
            // Revalidated on the web, so a bundle cached from an older
            // deploy is not paired with this code — `A4.18`.
            return await loadRevalidatedAsset(generated);
          } on FlutterError {
            return null;
          }
        };
    final bytes =
        await source() ??
        (throw StateError(
          'no compiled material at $generated for $sourcePath: the build '
          'hook compiles assets_src/**/*.f3dmat when the app is built',
        ));
    final library = await loadShaderBundleBytes(
      device,
      bytes,
      asset: generated,
    );
    final materials = HotMaterials(library, BundledMaterials.read(bytes));
    registerLibrary(
      library,
      read: source,
      loadedFrom: bytes,
      onRefreshed: materials._adopt,
    );
    if (readSource != null) {
      registerMaterialSource(
        sourcePath,
        library,
        backend: device.backendId,
        readSource: readSource,
        compile: compileSource,
        loadedFrom: await readSource(),
        onRefreshed: materials._adopt,
      );
    }
    return materials;
  }

  /// Watches the `.f3dmat` source [path] that [library] was compiled from,
  /// so that a [swap] after the source changed compiles it for [backend]
  /// and refreshes [library] from the result, then tells [onRefreshed] the
  /// bytes (how [HotMaterials] rebinds what it bound).
  ///
  /// **Where the backend compiles at run time**: the software rasteriser,
  /// WebGL2 and WebGPU, through [compile], which is `runtimeMaterialBundle`
  /// for [backend] unless given (WebGL2 and WebGPU need the inputs
  /// `RuntimeShaders` takes, and refuse without them, saying which).
  /// **Impeller runs only what `impellerc` compiled ahead of time**, so
  /// there a changed source is refused in the report with the sentence
  /// that says the build hook compiles it into the bundle, which the bundle
  /// path of [loadMaterial] refreshes on the hot reload after the build.
  ///
  /// A source that does not compile keeps the last program that did, and
  /// the report names the file, the line and the column. [loadedFrom] is
  /// the source [library] was compiled from; without it the first swap
  /// takes the file as it finds it. The registration stops watching.
  Registration registerMaterialSource(
    String path,
    LoadedShaderLibrary library, {
    required BackendId? backend,
    required MaterialSourceRead readSource,
    MaterialSourceCompile? compile,
    String? loadedFrom,
    void Function(ByteData bytes)? onRefreshed,
  }) {
    if (!enabled) return Registration(() {});
    final watched = _MaterialSource(
      path,
      WeakReference<LoadedShaderLibrary>(library),
      readSource,
      compile ??
          (MaterialSourceCompileRequest request) => runtimeMaterialBundle(
            request.source,
            backend: request.backend,
            from: request.from,
          ),
      backend,
      loadedFrom == null ? null : _textFingerprint(loadedFrom),
      onRefreshed,
    );
    _sources
      ..removeWhere((_MaterialSource m) => m.path == path)
      ..add(watched);
    _registerExtension();
    return Registration(
      () => _sources.removeWhere((_MaterialSource m) => identical(m, watched)),
    );
  }

  /// Reads the `f3d.pipeline` document at [path] (an asset unless [read]
  /// says otherwise), applies it to [renderer] as
  /// `RendererSteps.fromDocument` does, and hands it back ready to be
  /// swapped when the file changes — see [SwappablePipeline].
  ///
  /// Throws an [AssetNotFoundException] when there is nothing at [path], a
  /// [DocumentFormatException] when it is not a pipeline, and the
  /// [ArgumentError] `fromDocument` throws for one that names what
  /// [renderer] does not have. Outside a debug build the document is
  /// applied and nothing is watched.
  Future<SwappablePipeline> loadPipeline(
    String path, {
    required Renderer renderer,
    PipelineBytesSource? read,
  }) async {
    final source = read ?? () => _readAsset(path);
    final bytes = await source() ?? (throw AssetNotFoundException(path));
    final document = PipelineDocument.parse(utf8.decode(bytes));
    final pipeline = SwappablePipeline._(
      path,
      renderer,
      document,
      renderer.renderSteps.fromDocument(document),
      source,
      _fingerprint(ByteData.sublistView(bytes)),
    );
    if (!enabled) return pipeline;
    _pipelines
      ..removeWhere((SwappablePipeline p) => p.path == path)
      ..add(pipeline);
    _registerExtension();
    return pipeline;
  }

  /// Stops watching [pipeline]; it stays in the frame until
  /// [SwappablePipeline.cancel].
  void forgetPipeline(SwappablePipeline pipeline) =>
      _pipelines.removeWhere((SwappablePipeline p) => identical(p, pipeline));

  /// Watches the level file [path], so that a [swap] after it changed
  /// builds the level again with [rebuild] while the run goes on, [loop]'s
  /// state captured before and put back after — see [SwappableLevel].
  ///
  /// [rebuild] is the game's: what it did to load the level, from the new
  /// bytes, leaving the old level standing when it throws (the report then
  /// names the file and the error). [loadedFrom] are the bytes the running
  /// level was built from; without them the first swap takes the file as
  /// it finds it.
  SwappableLevel registerLevel(
    String path, {
    required LevelBytesSource read,
    required LevelRebuild rebuild,
    EngineLoop? loop,
    Uint8List? loadedFrom,
  }) {
    final level = SwappableLevel._(
      path,
      read,
      rebuild,
      loop,
      loadedFrom == null
          ? null
          : _fingerprint(ByteData.sublistView(loadedFrom)),
    );
    if (!enabled) return level;
    _levels
      ..removeWhere((SwappableLevel l) => l.path == path)
      ..add(level);
    _registerExtension();
    return level;
  }

  /// Stops watching [level]: for a game that leaves a level for another,
  /// whose swap would otherwise rebuild a level no longer played, as
  /// [forgetPipeline] is for a pipeline put away.
  void forgetLevel(SwappableLevel level) =>
      _levels.removeWhere((SwappableLevel l) => identical(l, level));

  /// Runs a [swap] once [changes] has been quiet for [settle] after an
  /// event, and hands the report to [onSwapped]: a reload on a file change,
  /// with no hot reload asked for.
  ///
  /// [changes] is whatever says a file changed: [fileChanges] over the
  /// project's `assets_src/` on a desktop, a tool's own notice, a test's
  /// controller. A burst (an editor saving three files, the hook writing a
  /// bundle in pieces) runs one swap, after the last event. The
  /// registration stops listening. Outside a debug build nothing is
  /// listened to.
  Registration watch(
    Stream<Object?> changes, {
    Duration settle = const Duration(milliseconds: 100),
    void Function(HotSwapReport report)? onSwapped,
  }) {
    if (!enabled) return Registration(() {});
    Timer? pending;
    final subscription = changes.listen((Object? _) {
      pending?.cancel();
      pending = Timer(settle, () async {
        final report = await swap();
        onSwapped?.call(report);
      });
    });
    return Registration(() {
      pending?.cancel();
      unawaited(subscription.cancel());
    });
  }

  /// The device class [loadModel] reads a model's file for — `N7`; null
  /// reads the single file a build without classes writes.
  ///
  /// **Process-wide on [instance]**, as hot reload is: the application sets
  /// it once, at start, from the class it loads everything else as, and
  /// every widget that loads through [instance] reads that one (it was the
  /// process-wide `assetDeviceClass` before 1.0). A test or a second engine
  /// sets it on a [HotSwap] of its own instead.
  DeviceClass? deviceClass;

  /// Loads the model the build hook converted [sourcePath] into, as
  /// `loadModelAsset` does, and hands it back ready to be swapped when the
  /// file changes.
  ///
  /// **The one call a game makes.** Instantiate through the result, and a
  /// hot reload after the model was edited draws the edit in the nodes the
  /// game already holds; see [ModelInstance.adopt] for what follows and what
  /// needs the model instantiated again. Outside a debug build this is
  /// `loadModelAsset` and nothing is watched.
  ///
  /// [decoders] and [lightingModels] are what the engine's plugins brought,
  /// as `loadModelAsset` takes them: the formats and the image codecs the
  /// model is read with, and the lit models its materials may name.
  Future<SwappableModel> loadModel(
    String sourcePath, {
    required GraphicsDevice device,
    ModelDecoders? decoders,
    LightingModels? lightingModels,
  }) async {
    final generated = generatedAssetPathFor(sourcePath);

    // The file `loadModelAsset` would read: this device class's own first,
    // then the one every class shares.
    Future<Uint8List?> read() async => switch (deviceClass) {
      final DeviceClass reading =>
        await _readAsset(deviceClassPath(generated, reading)) ??
            await _readAsset(generated),
      null => await _readAsset(generated),
    };

    Future<ModelAsset> build(Uint8List bytes) async {
      final plain = ModelLoadRequest(
        source: _MemorySource(generated, bytes),
        lightingModels: lightingModels,
      );
      return ModelAsset.fromDocument(
        await decodeModelInIsolate(decoders?.withDecoders(plain) ?? plain),
        device: device,
        codecs: decoders?.textureCodecs,
      );
    }

    // Read once and built from what was read, so the bytes the swap compares
    // against are the ones on screen. A project with no converted file yet
    // goes through `loadModelAsset`, which decodes the source, and its first
    // swap takes the converted file as it finds it as the starting point.
    final bytes = enabled ? await read() : null;
    final asset = bytes != null
        ? await build(bytes)
        : await ModelAsset.fromDocument(
            await loadModelAsset(
              sourcePath,
              decoders: decoders,
              lightingModels: lightingModels,
            ),
            device: device,
            codecs: decoders?.textureCodecs,
          );
    return registerModel(
      sourcePath,
      asset,
      read: read,
      build: build,
      device: device,
      loadedFrom: bytes,
    );
  }

  /// Wraps [asset], loaded from the file [read] reads, so that a [swap] after
  /// the file changed rebuilds it with [build] and every instance made
  /// through the result adopts it.
  ///
  /// [path] names it for `ext.flutter3d.assets.put` and in the report.
  /// [loadedFrom] are the bytes [asset] was built from, when the caller has
  /// them; without them the first swap reads the file and takes it as the
  /// starting point rather than as a change. [device] is what an old asset is
  /// released from once nothing draws it.
  SwappableModel registerModel(
    String path,
    ModelAsset asset, {
    required ModelBytesSource read,
    required ModelBuild build,
    GraphicsDevice? device,
    Uint8List? loadedFrom,
  }) {
    final model = SwappableModel._(
      path,
      asset,
      read,
      build,
      device,
      loadedFrom == null
          ? null
          : _fingerprint(ByteData.sublistView(loadedFrom)),
    );
    if (!enabled) return model;
    _models
      ..removeWhere((SwappableModel m) => m.path == path)
      ..add(model);
    _registerExtension();
    return model;
  }

  /// Draws [bytes] as the model registered at [path] in every instance of it,
  /// without the file on disk changing: what `ext.flutter3d.assets.put`
  /// does for a tool on another machine, a phone that has no disk the
  /// editor can write.
  ///
  /// The file's own bytes win again the next time they change. Null when no
  /// model is registered at [path].
  Future<ModelSwapReport?> put(String path, Uint8List bytes) async {
    if (!enabled) return null;
    for (final model in _models) {
      if (model.path == path) {
        final report = await model._adopt(bytes);
        _applyOverrides();
        return report;
      }
    }
    return null;
  }

  /// Uploads the image asset at [path], as a level or a material file does,
  /// and hands it back ready to be swapped when the file changes.
  ///
  /// Throws an [AssetNotFoundException] when the bundle has no [path], and
  /// an [ImageFormatException] when its bytes do not decode into an image
  /// (since 1.0; both answered null before).
  ///
  /// **A texture of any new size.** A swap uploads the new file as a texture
  /// of its own and puts it in every slot of every material in the
  /// registered scenes that held the old one, and in a scene's environment;
  /// then the old one goes back to the device once no frame in flight can
  /// still sample it. So a texture may change size, format or mip count
  /// under a running game. What holds the texture anywhere else — a
  /// post-process look-up table, a billboard atlas — reads
  /// [SwappableTexture.texture] or listens to it.
  ///
  /// **For a game's own images**, the ones no loader reads for it: a decal,
  /// a sign, a picture on a wall set up in code. A level's maps are
  /// `LevelLoader`'s, which registers them itself through [registerTexture].
  ///
  /// [codecs] is the image formats the engine's plugins brought
  /// (`ModelDecoders.textureCodecs`), asked before the engine's own.
  Future<SwappableTexture> loadTexture(
    String path, {
    required GraphicsDevice device,
    TextureSampling sampling = const TextureSampling(),
    TextureCodecs? codecs,
  }) async {
    Future<Uint8List?> read() => _readAsset(path);

    Future<TextureHandle?> build(Uint8List bytes) => uploadEncodedImage(
      device,
      bytes,
      decodeImage: defaultImageDecoder,
      sampling: sampling,
      codecs: codecs,
    );

    final bytes = await read() ?? (throw AssetNotFoundException(path));
    final texture =
        await build(bytes) ??
        (throw ImageFormatException('"$path" does not decode into an image'));
    return registerTexture(
      path,
      texture,
      read: read,
      build: build,
      loadedFrom: bytes,
    );
  }

  /// Wraps [texture], uploaded from the file [read] reads, so that a [swap]
  /// after the file changed uploads it again with [build] and puts the new
  /// texture where the old one was — see [loadTexture].
  ///
  /// [loadedFrom] are the bytes [texture] was made from, when the caller has
  /// them; without them the first swap takes the file as it finds it as the
  /// starting point rather than as a change.
  SwappableTexture registerTexture(
    String path,
    TextureHandle texture, {
    required TextureBytesSource read,
    required TextureBuild build,
    Uint8List? loadedFrom,
  }) {
    final swappable = SwappableTexture._(
      path,
      texture,
      read,
      build,
      loadedFrom == null
          ? null
          : _fingerprint(ByteData.sublistView(loadedFrom)),
    );
    if (!enabled) return swappable;
    _textures
      ..removeWhere((SwappableTexture t) => t.path == path)
      ..add(swappable);
    _registerExtension();
    return swappable;
  }

  /// Puts [bytes] in place of the texture registered at [path], as a changed
  /// file would: what `ext.flutter3d.assets.put` does for an image. Why it
  /// did not take when it did not, or null when it did or nothing is
  /// registered there — [hasTexture] tells those two apart.
  Future<String?> putTexture(String path, Uint8List bytes) async {
    if (!enabled) return null;
    for (final texture in _textures) {
      if (texture.path == path) return _adoptTexture(texture, bytes);
    }
    return null;
  }

  /// Stops watching [texture], for its owner letting it go: a swap after
  /// that would upload a texture for nothing and release one already
  /// released.
  void forgetTexture(SwappableTexture texture) =>
      _textures.removeWhere((SwappableTexture t) => identical(t, texture));

  /// Whether a texture is registered at [path].
  bool hasTexture(String path) =>
      _textures.any((SwappableTexture t) => t.path == path);

  /// Uploads [bytes] for [texture] and puts the result everywhere the old
  /// one was. Why not, when it did not.
  Future<String?> _adoptTexture(
    SwappableTexture texture,
    Uint8List bytes,
  ) async {
    final TextureHandle? next;
    try {
      next = await texture._build(bytes);
    } on Object catch (error) {
      return '$error';
    }
    if (next == null) return 'the new bytes do not decode into an image';
    final previous = texture.texture;
    texture._handle.value = next;
    _replaceTexture(previous, next);
    _releaseAfterFrame(previous);
    return null;
  }

  /// Hands [texture] back to the device once no frame in flight can still
  /// sample it.
  void _releaseAfterFrame(TextureHandle texture) {
    _renderers.removeWhere((WeakReference<Renderer> r) => r.target == null);
    // One renderer releases it: a handle released twice is a mistake a
    // backend may refuse. With none alive nothing is drawing it either, and
    // it goes with the device.
    for (final renderer in _renderers) {
      if (renderer.target case final Renderer live) {
        live.releaseTextureAfterFrame(texture);
        break;
      }
    }
  }

  /// Builds the environment a panorama asset at [path] makes — a Radiance
  /// `.hdr` or any image Flutter decodes — and hands it back ready to be
  /// built again when the file changes.
  ///
  /// Throws an [AssetNotFoundException] when the bundle has no [path], and
  /// what `EnvironmentMap.fromEncoded` throws when the file does not decode
  /// or the device has no cube textures (a [Flutter3dException]); both
  /// answered null before 1.0.
  ///
  /// **The cube and its irradiance come back together.** The roughest level
  /// of the chain is the diffuse term (`EnvironmentMap.diffuseLevel`), so one
  /// prefilter makes both, and a swap after the file changed runs it again
  /// and puts the new cube, with its level count, on every registered scene
  /// whose environment was the old one; then the old one goes back to the
  /// device as a swapped texture does. [size] and [levels] stay as given, so
  /// the new file may be a panorama of another size.
  ///
  /// **A swap costs what the prefilter costs.** It runs where the swap runs,
  /// and `EnvironmentMap` states the cost: at the default thirty-two a
  /// fraction of a millisecond, at 512 not something to wait for on every
  /// save.
  ///
  /// **For a game that lights its world from a panorama of its own**, the
  /// call it makes in place of reading the file and calling
  /// `EnvironmentMap.fromPanorama`. Put the result on a scene with
  /// [SwappableEnvironment.applyTo]; a scene a `SceneSurface` draws is
  /// registered already, and any other has to be passed to [registerScene]
  /// for a swap to reach it.
  Future<SwappableEnvironment> loadEnvironment(
    String path, {
    required GraphicsDevice device,
    int size = 32,
    int levels = 4,
  }) async {
    Future<Uint8List?> read() => _readAsset(path);

    Future<BuiltEnvironment> first(Uint8List bytes) =>
        EnvironmentMap.fromEncoded(
          device,
          bytes,
          decodeImage: defaultImageDecoder,
          size: size,
          levels: levels,
        );

    // On a swap, a file the readers refuse, or a device with no cubes, is no
    // environment rather than a failed swap: the last good one stays.
    Future<BuiltEnvironment?> build(Uint8List bytes) async {
      try {
        return await first(bytes);
      } on Flutter3dException {
        return null;
      }
    }

    // The first load says why, as every loader does: the one call a game
    // makes has nothing good to fall back on.
    final bytes = await read() ?? (throw AssetNotFoundException(path));
    final built = await first(bytes);
    return registerEnvironment(
      path,
      built,
      read: read,
      build: build,
      loadedFrom: bytes,
    );
  }

  /// Wraps [environment], built from the file [read] reads, so that a [swap]
  /// after the file changed builds it again with [build] and puts the result
  /// where the old one was — see [loadEnvironment].
  ///
  /// For an environment made some other way than [loadEnvironment] makes it:
  /// a size chosen per device, a decoder of the game's own. [loadedFrom] are
  /// the bytes [environment] was built from, when the caller has them;
  /// without them the first swap takes the file as it finds it as the
  /// starting point rather than as a change.
  SwappableEnvironment registerEnvironment(
    String path,
    BuiltEnvironment environment, {
    required TextureBytesSource read,
    required EnvironmentBuild build,
    Uint8List? loadedFrom,
  }) {
    final swappable = SwappableEnvironment._(
      path,
      environment,
      read,
      build,
      loadedFrom == null
          ? null
          : _fingerprint(ByteData.sublistView(loadedFrom)),
    );
    if (!enabled) return swappable;
    _environments
      ..removeWhere((SwappableEnvironment e) => e.path == path)
      ..add(swappable);
    _registerExtension();
    return swappable;
  }

  /// Builds [bytes] in place of the environment registered at [path], as a
  /// changed file would: what `ext.flutter3d.assets.put` does for a
  /// panorama. Why it did not take when it did not, or null when it did or
  /// nothing is registered there — [hasEnvironment] tells those two apart.
  Future<String?> putEnvironment(String path, Uint8List bytes) async {
    if (!enabled) return null;
    for (final environment in _environments) {
      if (environment.path == path) {
        return _adoptEnvironment(environment, bytes);
      }
    }
    return null;
  }

  /// Stops watching [environment], for a game letting it go with the level it
  /// lit: a swap after that would prefilter a sky nobody draws and release a
  /// cube already released.
  void forgetEnvironment(SwappableEnvironment environment) => _environments
      .removeWhere((SwappableEnvironment e) => identical(e, environment));

  /// Whether an environment is registered at [path].
  bool hasEnvironment(String path) =>
      _environments.any((SwappableEnvironment e) => e.path == path);

  /// Builds [bytes] for [environment] and puts the result on every
  /// registered scene that was lit by the old one. Why not, when it did not.
  Future<String?> _adoptEnvironment(
    SwappableEnvironment environment,
    Uint8List bytes,
  ) async {
    final BuiltEnvironment? next;
    try {
      next = await environment._build(bytes);
    } on Object catch (error) {
      return '$error';
    }
    if (next == null) {
      return 'the new bytes do not decode into a panorama this device can '
          'hold as a cube';
    }
    final previous = environment.built;
    environment._built.value = next;
    _scenes.removeWhere((WeakReference<Scene> s) => s.target == null);
    for (final reference in _scenes) {
      if (reference.target case final Scene scene
          when identical(scene.environment, previous.texture)) {
        // The level count with the cube: the shader reads roughness against
        // it, and a chain that changed length under the old count would
        // read the wrong lobe.
        scene
          ..environment = next.texture
          ..environmentLevels = next.levels;
      }
    }
    _releaseAfterFrame(previous.texture);
    return null;
  }

  /// Every slot of every material in the registered scenes, and every
  /// scene's environment, that held [previous] now holds [next].
  int _replaceTexture(TextureHandle previous, TextureHandle next) {
    _scenes.removeWhere((WeakReference<Scene> s) => s.target == null);
    final seen = Set<RenderMaterial>.identity();
    TextureHandle? swapped(TextureHandle? slot) =>
        identical(slot, previous) ? next : slot;
    for (final reference in _scenes) {
      final scene = reference.target;
      if (scene == null) continue;
      scene.environment = swapped(scene.environment);
      scene.root.traverse((SceneNode node) {
        if (node is! MeshNode || !seen.add(node.material)) return;
        node.material
          ..albedo = swapped(node.material.albedo)
          ..normal = swapped(node.material.normal)
          ..metallicRoughness = swapped(node.material.metallicRoughness)
          ..occlusion = swapped(node.material.occlusion)
          ..emissiveTexture = swapped(node.material.emissiveTexture)
          ..lightmap = swapped(node.material.lightmap)
          ..coatMap = swapped(node.material.coatMap)
          ..sheenMap = swapped(node.material.sheenMap);
      });
    }
    return seen.length;
  }

  /// Remembers [scene] until it is garbage, for [setMaterial] to find
  /// materials in. `SceneSurface` registers the scene it draws.
  void registerScene(Scene scene) {
    if (!enabled) return;
    _scenes.removeWhere((WeakReference<Scene> s) => s.target == null);
    if (_scenes.any((WeakReference<Scene> s) => identical(s.target, scene))) {
      return;
    }
    _scenes.add(WeakReference<Scene>(scene));
    _registerExtension();
  }

  /// The fields [setMaterial] understands, and how many numbers each takes.
  /// A shader's own parameters are named with [parameterField] in front.
  static const Map<String, int> materialFields = <String, int>{
    'baseColor': 4,
    'emissive': 3,
    'emissiveStrength': 1,
    'roughness': 1,
    'metallic': 1,
    'normalScale': 1,
    'alphaCutoff': 1,
  };

  /// What a field of [setMaterial] starts with when it sets one of
  /// `RenderMaterial.parameters` rather than a field every material has:
  /// `parameters/windStrength` is the `windStrength` a `.fmat` lists under
  /// `parameters` — the editor's own spelling of the same key.
  ///
  /// **Written into the list the material already has, and only that.** The
  /// renderer binds `RenderMaterial.parameters` afresh every frame, so a number
  /// written in place is drawn on the next one with nothing rebuilt, the way
  /// `RenderMaterial.polylineViewport` is. A parameter the material was not loaded
  /// with is refused rather than added: the map may be a constant, and a
  /// member the compiled block does not have makes every frame of that
  /// material throw in the encoder. A list of another length is refused for
  /// the same reason — the block's layout is the shader's, not the panel's.
  static const String parameterField = 'parameters/';

  /// Sets [fields] on every material called [name] in the registered
  /// scenes, from the next frame on, and keeps them as overrides.
  ///
  /// **For an inspector dragging a slider.** Nothing is saved and nothing is
  /// reloaded; the material the frame is drawn with changes. What the
  /// simulation reads is not a material's business, so nothing here goes
  /// near the tape — a tunable is the door for that.
  ///
  /// **The overrides outlive the file.** A model swapped after the drag
  /// brings its materials as the file has them, which is the value before
  /// the drag; every swap puts the overrides back on, so the colour somebody
  /// is still dragging does not snap back each time the model is saved.
  /// [clearMaterial] drops them.
  ///
  /// [fields] maps a name from [materialFields] to a number or a list of
  /// that many numbers, or a [parameterField] name to as many numbers as
  /// that parameter of every such material has. Throws [ArgumentError]
  /// naming the field otherwise, and keeps nothing of a call it refused.
  /// Returns how many materials took the change.
  int setMaterial(String name, Map<String, Object?> fields) {
    if (!enabled) return 0;
    for (final MapEntry(key: field, :value) in fields.entries) {
      _numbers(field, value);
    }
    for (final material in _materials(only: name)) {
      for (final MapEntry(key: field, :value) in fields.entries) {
        if (field.startsWith(parameterField)) {
          _checkParameter(material, field, _numbers(field, value).length);
        }
      }
    }
    (_overrides[name] ??= <String, Object?>{}).addAll(fields);
    return _applyOverrides(only: name);
  }

  static void _checkParameter(
    RenderMaterial material,
    String field,
    int count,
  ) {
    final parameter = field.substring(parameterField.length);
    final held = material.parameters[parameter];
    if (held == null) {
      final has = material.parameters.names;
      throw ArgumentError.value(
        field,
        'field',
        '${material.name} has no parameter "$parameter" '
            '(${has.isEmpty ? 'it has none' : 'it has ${has.join(', ')}'}); '
            'one is added by writing it into the material file',
      );
    }
    if (held.length != count) {
      throw ArgumentError.value(
        count,
        field,
        'takes ${held.length} number${held.length == 1 ? '' : 's'}, as '
        '${material.name} was loaded with',
      );
    }
  }

  /// Forgets the overrides for [name], or for every material when null. The
  /// materials keep what they were set to until their file is loaded again.
  void clearMaterial({String? name}) {
    if (name == null) {
      _overrides.clear();
    } else {
      _overrides.remove(name);
    }
  }

  /// Every named material in the registered scenes, or every one called
  /// [only], once however many nodes wear it.
  Set<RenderMaterial> _materials({String? only}) {
    _scenes.removeWhere((WeakReference<Scene> s) => s.target == null);
    final seen = Set<RenderMaterial>.identity();
    for (final scene in _scenes) {
      scene.target?.root.traverse((SceneNode node) {
        if (node is! MeshNode) return;
        final name = node.material.name;
        if (name == null || (only != null && name != only)) return;
        seen.add(node.material);
      });
    }
    return seen;
  }

  int _applyOverrides({String? only}) {
    final touched = <RenderMaterial>[
      for (final material in _materials(only: only))
        if (_overrides.containsKey(material.name)) material,
    ];
    for (final material in touched) {
      for (final MapEntry(key: field, :value)
          in _overrides[material.name]!.entries) {
        _write(material, field, _numbers(field, value));
      }
    }
    return touched.length;
  }

  static List<double> _numbers(String field, Object? value) {
    final parameter = field.startsWith(parameterField);
    final count = materialFields[field];
    if (count == null && !parameter) {
      throw ArgumentError.value(
        field,
        'field',
        'not a material field; there are ${materialFields.keys.join(', ')}, '
            'and $parameterField<name> for a parameter of its shader',
      );
    }
    final numbers = switch (value) {
      final num one => <double>[one.toDouble()],
      final List<Object?> many => <double>[
        for (final item in many)
          if (item is num) item.toDouble(),
      ],
      _ => const <double>[],
    };
    if (numbers.isEmpty ||
        (value is List<Object?> && value.length != numbers.length) ||
        (count != null && numbers.length != count)) {
      throw ArgumentError.value(
        value,
        field,
        count == null
            ? 'takes a number or a list of numbers'
            : 'takes $count number${count == 1 ? '' : 's'}',
      );
    }
    return numbers;
  }

  static void _write(RenderMaterial material, String field, List<double> v) {
    switch (field) {
      case 'baseColor':
        material.baseColor = LinearColor.fromSrgb(v[0], v[1], v[2], v[3]);
      case 'emissive':
        material.emissive = LinearColor(v[0], v[1], v[2]);
      case 'emissiveStrength':
        // A material file's strength, a plain multiple; the material's is
        // nits.
        material.emissiveStrength =
            v[0] * RenderMaterial.defaultEmissiveStrength;
      case 'roughness':
        material.roughness = v[0];
      case 'metallic':
        material.metallic = v[0];
      case 'normalScale':
        material.normalScale = v[0];
      case 'alphaCutoff':
        material.alphaCutoff = v[0];
      default:
        // A parameter. A swapped model whose material no longer carries it,
        // or carries it at another length, is left as the file has it; the
        // override waits for one that does.
        final held =
            material.parameters[field.substring(parameterField.length)];
        if (held != null && held.length == v.length) held.setAll(0, v);
    }
  }

  /// Refreshes the registered bundles whose bytes changed, then relinks every
  /// live renderer.
  ///
  /// Several surfaces reassembling in one hot reload share one run: a call
  /// while one is in flight gets that one's report.
  Future<HotSwapReport> swap() {
    if (!enabled) return Future<HotSwapReport>.value(HotSwapReport.none);
    return _running ??= _swap().whenComplete(() => _running = null);
  }

  Future<HotSwapReport> _swap() async {
    final refreshed = <String>[];
    final refused = <String>[];
    for (final entry in List<_Library>.of(_libraries)) {
      final library = entry.library.target;
      if (library == null) continue;
      final ByteData? bytes;
      try {
        bytes = await entry.read();
      } on Object catch (error) {
        refused.add('${library.name}: could not be read ($error)');
        continue;
      }
      if (bytes == null) continue;
      final fingerprint = _fingerprint(bytes);
      if (fingerprint == entry.fingerprint) continue;
      try {
        library.refresh(bytes);
        entry.fingerprint = fingerprint;
        entry.onRefreshed?.call(bytes);
        refreshed.add(library.name);
      } on ShaderBundleException catch (refusal) {
        // The library is as it was; the next reload tries these bytes again
        // only if they change, since the same bytes would be refused again.
        entry.fingerprint = fingerprint;
        refused.add('${library.name}: ${refusal.reason}');
      }
    }
    final compiled = <String>[];
    _sources.removeWhere((_MaterialSource m) => m.library.target == null);
    for (final source in List<_MaterialSource>.of(_sources)) {
      if (await _compileSource(source, refused) case final String path) {
        compiled.add(path);
      }
    }
    final models = <ModelSwapReport>[];
    for (final model in List<SwappableModel>.of(_models)) {
      final bytes = await _changed(model, refused);
      if (bytes == null) continue;
      final report = await model._adopt(bytes);
      if (report.refused case final String reason) {
        refused.add('${model.path}: $reason');
      } else {
        models.add(report);
      }
    }
    if (models.isNotEmpty) _applyOverrides();
    final textures = <String>[];
    for (final texture in List<SwappableTexture>.of(_textures)) {
      final bytes = await _changed(texture, refused);
      if (bytes == null) continue;
      if (await _adoptTexture(texture, bytes) case final String reason) {
        refused.add('${texture.path}: $reason');
      } else {
        textures.add(texture.path);
      }
    }
    final environments = <String>[];
    for (final environment in List<SwappableEnvironment>.of(_environments)) {
      final bytes = await _changed(environment, refused);
      if (bytes == null) continue;
      if (await _adoptEnvironment(environment, bytes)
          case final String reason) {
        refused.add('${environment.path}: $reason');
      } else {
        environments.add(environment.path);
      }
    }
    final pipelines = <String>[];
    _pipelines.removeWhere((SwappablePipeline p) => p.isCanceled);
    for (final pipeline in List<SwappablePipeline>.of(_pipelines)) {
      final bytes = await _changed(pipeline, refused);
      if (bytes == null) continue;
      if (pipeline._adopt(bytes) case final String reason) {
        refused.add('${pipeline.path}: $reason');
      } else {
        pipelines.add(pipeline.path);
      }
    }
    final levels = <String>[];
    for (final level in List<SwappableLevel>.of(_levels)) {
      final bytes = await _changed(level, refused);
      if (bytes == null) continue;
      if (await level._adopt(bytes) case final String reason) {
        refused.add('${level.path}: $reason');
      } else {
        levels.add(level.path);
      }
    }
    _renderers.removeWhere((WeakReference<Renderer> r) => r.target == null);
    for (final renderer in _renderers) {
      renderer.target?.relinkShaders();
    }
    final report = HotSwapReport(
      renderers: _renderers.length,
      refreshed: List<String>.unmodifiable(refreshed),
      refused: List<String>.unmodifiable(refused),
      models: List<ModelSwapReport>.unmodifiable(models),
      textures: List<String>.unmodifiable(textures),
      environments: List<String>.unmodifiable(environments),
      compiled: List<String>.unmodifiable(compiled),
      pipelines: List<String>.unmodifiable(pipelines),
      levels: List<String>.unmodifiable(levels),
    );
    for (final line in refused) {
      debugPrint('flutter3d: kept the last version that loaded, $line');
    }
    _last = report;
    swaps.value++;
    return report;
  }

  /// Compiles [source] when its text changed since the last swap looked,
  /// and refreshes its library: its path when that took, null when nothing
  /// changed or it was refused, the reason then in [refused].
  Future<String?> _compileSource(
    _MaterialSource source,
    List<String> refused,
  ) async {
    final library = source.library.target;
    if (library == null) return null;
    final String? text;
    try {
      text = await source.read();
    } on Object catch (error) {
      refused.add('${source.path}: could not be read ($error)');
      return null;
    }
    if (text == null) return null;
    final fingerprint = _textFingerprint(text);
    final seen = source.fingerprint;
    source.fingerprint = fingerprint;
    if (seen == null || seen == fingerprint) return null;
    if (source.backend case final backend?
        when BackendId.normalize(backend) == BackendId.impeller) {
      refused.add(
        '${source.path}: Impeller runs only what impellerc compiled ahead of '
        'time, so the edit waits for the build hook to compile it into the '
        'bundle; the swap after the next build refreshes it',
      );
      return null;
    }
    try {
      final bytes = source
          .compile(
            MaterialSourceCompileRequest(
              source: text,
              from: source.path,
              backend: source.backend,
            ),
          )
          .encode();
      library.refresh(bytes);
      source.onRefreshed?.call(bytes);
    } on RuntimeShadersException catch (refusal) {
      // The message names the file, as `from`, and the line.
      refused.add(refusal.message);
      return null;
    } on ShaderBundleException catch (refusal) {
      refused.add('${source.path}: ${refusal.reason}');
      return null;
    } on Object catch (error) {
      refused.add('${source.path}: $error');
      return null;
    }
    return source.path;
  }

  static int _textFingerprint(String text) =>
      _fingerprint(ByteData.sublistView(Uint8List.fromList(utf8.encode(text))));

  /// [file]'s bytes when they differ from the last ones seen, or null when
  /// they do not, cannot be read now, or are the first ones seen — which are
  /// the starting point rather than a change. A read that throws goes into
  /// [refused].
  Future<Uint8List?> _changed(_Watched file, List<String> refused) async {
    final Uint8List? bytes;
    try {
      bytes = await file._read();
    } on Object catch (error) {
      refused.add('${file.path}: could not be read ($error)');
      return null;
    }
    if (bytes == null) return null;
    final fingerprint = _fingerprint(ByteData.sublistView(bytes));
    final seen = file._fingerprint;
    file._fingerprint = fingerprint;
    return seen == null || seen == fingerprint ? null : bytes;
  }

  /// An asset's bytes, or null when the bundle has no such file.
  static Future<Uint8List?> _readAsset(String path) async {
    try {
      // Revalidated on the web: a watched file read from the browser's cache
      // would never look changed.
      final data = await loadRevalidatedAsset(path);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } on FlutterError {
      return null;
    }
  }

  void _registerExtension() {
    if (_extensionRegistered || !identical(this, instance)) return;
    _extensionRegistered = true;
    registerFlutter3dExtension(
      'ext.flutter3d.assets.swap',
      (String method, Map<String, String> parameters) async {
        final report = parameters['last'] == 'true'
            ? await (instance._running ??
                  Future<HotSwapReport>.value(
                    instance._last ?? HotSwapReport.none,
                  ))
            : await instance.swap();
        return developer.ServiceExtensionResponse.result(
          jsonEncode(report.toJson()),
        );
      },
      answers: const <String>{
        'renderers',
        'refreshed',
        'refused',
        'models',
        'textures',
        'environments',
        'compiled',
        'pipelines',
        'levels',
      },
    );
    registerFlutter3dExtension('ext.flutter3d.material.set', (
      String method,
      Map<String, String> parameters,
    ) async {
      final name = parameters['name'];
      final fields = parameters['fields'];
      if (name == null || fields == null) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.invalidParams,
          'material.set takes a name and its fields as JSON',
        );
      }
      try {
        final touched = instance.setMaterial(
          name,
          jsonDecode(fields) as Map<String, Object?>,
        );
        return developer.ServiceExtensionResponse.result(
          jsonEncode(<String, Object?>{'materials': touched}),
        );
      } on Object catch (error) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.invalidParams,
          '$error',
        );
      }
    }, answers: const <String>{'materials'});
    registerFlutter3dExtension(
      'ext.flutter3d.assets.put',
      (String method, Map<String, String> parameters) async {
        final path = parameters['path'];
        final bytes = parameters['bytes'];
        if (path == null || bytes == null) {
          return developer.ServiceExtensionResponse.error(
            developer.ServiceExtensionResponse.invalidParams,
            'assets.put takes a path and its bytes in base64',
          );
        }
        final decoded = base64Decode(bytes);
        final report = await instance.put(path, decoded);
        final image = switch (report) {
          null when instance.hasTexture(path) => (
            kind: 'texture',
            put: instance.putTexture,
          ),
          null when instance.hasEnvironment(path) => (
            kind: 'environment',
            put: instance.putEnvironment,
          ),
          _ => null,
        };
        if (image != null) {
          final refused = await image.put(path, decoded);
          if (refused != null) {
            return developer.ServiceExtensionResponse.error(
              developer.ServiceExtensionResponse.invalidParams,
              refused,
            );
          }
          return developer.ServiceExtensionResponse.result(
            jsonEncode(<String, Object?>{'path': path, image.kind: true}),
          );
        }
        if (report == null) {
          return developer.ServiceExtensionResponse.error(
            developer.ServiceExtensionResponse.invalidParams,
            'no model, texture or environment is registered at $path',
          );
        }
        return developer.ServiceExtensionResponse.result(
          jsonEncode(report.toJson()),
        );
      },
      answers: const <String>{
        'path',
        'texture',
        'environment',
        'instances',
        'added',
        'refused',
      },
    );
  }

  /// FNV-1a over the bundle's bytes: enough to tell a changed file from an
  /// unchanged one, which is all a reload asks.
  static int _fingerprint(ByteData bytes) {
    final data = bytes.buffer.asUint8List(
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    var hash = 0x811c9dc5;
    for (final byte in data) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    return hash ^ data.length;
  }
}

/// What one [HotSwap.swap] did.
@immutable
final class HotSwapReport {
  /// A report; no models, textures, environments, sources, pipelines or
  /// levels swapped unless given.
  const HotSwapReport({
    required this.renderers,
    required this.refreshed,
    required this.refused,
    this.models = const <ModelSwapReport>[],
    this.textures = const <String>[],
    this.environments = const <String>[],
    this.compiled = const <String>[],
    this.pipelines = const <String>[],
    this.levels = const <String>[],
  });

  /// What a profile or release build reports: nothing was touched.
  static const HotSwapReport none = HotSwapReport(
    renderers: 0,
    refreshed: <String>[],
    refused: <String>[],
  );

  /// How many renderers were relinked.
  final int renderers;

  /// The bundles that changed and loaded.
  final List<String> refreshed;

  /// Every file that changed and was not taken, each as its path and why:
  /// a bundle that did not load, a model, an image or a pipeline that did
  /// not build or apply, a source that did not compile or a backend that
  /// compiles none at run time, a level that would not build or whose
  /// run's state did not fit it. Each kept the last version that did.
  final List<String> refused;

  /// The models that changed and were adopted.
  final List<ModelSwapReport> models;

  /// The textures whose file changed and whose new texture took the old
  /// one's place.
  final List<String> textures;

  /// The environments whose file changed and whose new cube took the old
  /// one's place.
  final List<String> environments;

  /// The `.f3dmat` sources that changed and were compiled while the game
  /// ran, their libraries refreshed from the result.
  final List<String> compiled;

  /// The pipeline documents that changed and took the old ones' place in
  /// the frame.
  final List<String> pipelines;

  /// The levels whose file changed and were built again, the run's state
  /// kept.
  final List<String> levels;

  /// The report as a tool reads it, every field under its own name and
  /// each model as [ModelSwapReport.toJson] writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'renderers': renderers,
    'refreshed': refreshed,
    'refused': refused,
    'models': <Object?>[for (final model in models) model.toJson()],
    'textures': textures,
    'environments': environments,
    'compiled': compiled,
    'pipelines': pipelines,
    'levels': levels,
  };
}

final class _Library {
  _Library(this.library, this.read, this.fingerprint, this.onRefreshed);

  final WeakReference<LoadedShaderLibrary> library;
  final ShaderBundleSource read;
  int? fingerprint;

  /// Told the bytes a refresh took, after it took them — how
  /// [HotMaterials] rebinds what it bound.
  final void Function(ByteData bytes)? onRefreshed;
}

/// A model a game draws, and every instance of it, kept together so a
/// changed file reaches all of them.
///
/// What [HotSwap.loadModel] and [HotSwap.registerModel] hand back. Make
/// instances through [instantiate], or hand ones made elsewhere to [track];
/// an instance the game drops is forgotten with it.
final class SwappableModel extends _Watched {
  SwappableModel._(
    super.path,
    this._asset,
    super._read,
    this._build,
    this._device,
    super._fingerprint,
  );

  /// The version drawn now; a new one after each swap.
  ModelAsset get asset => _asset;
  ModelAsset _asset;

  final ModelBuild _build;
  final GraphicsDevice? _device;
  final List<WeakReference<ModelInstance>> _instances =
      <WeakReference<ModelInstance>>[];

  /// [asset]'s `instantiate`, remembering the instance for the next swap.
  ModelInstance instantiate(
    Scene scene, {
    SceneNode? parent,
    String? name,
    bool shareMaterials = true,
  }) => track(
    _asset.instantiate(
      scene,
      parent: parent,
      name: name,
      shareMaterials: shareMaterials,
    ),
  );

  /// Remembers [instance], made from [asset] some other way —
  /// `instantiateFitted`, say — for the next swap.
  ModelInstance track(ModelInstance instance) {
    _instances
      ..removeWhere((WeakReference<ModelInstance> i) => i.target == null)
      ..add(WeakReference<ModelInstance>(instance));
    return instance;
  }

  Future<ModelSwapReport> _adopt(Uint8List bytes) async {
    final ModelAsset next;
    try {
      next = await _build(bytes);
    } on Object catch (error) {
      return ModelSwapReport(path: path, instances: 0, refused: '$error');
    }
    _instances.removeWhere(
      (WeakReference<ModelInstance> i) => i.target == null,
    );
    final swaps = <ModelSwap>[
      for (final instance in _instances)
        if (instance.target case final ModelInstance live) live.adopt(next),
    ];
    final previous = _asset;
    _asset = next;
    // Released only when no instance still draws a surface of it: a surface
    // the new file dropped stays drawn from the old asset's meshes.
    if (_device != null && swaps.every((ModelSwap s) => s.kept.isEmpty)) {
      previous.dispose();
    }
    return ModelSwapReport(
      path: path,
      instances: swaps.length,
      added: <String>{for (final swap in swaps) ...swap.added}.toList(),
    );
  }
}

/// A texture a game draws, kept so a changed image file reaches every
/// material that samples it — see [HotSwap.loadTexture].
///
/// **The handle changes; [texture] follows it.** A swap puts a new texture
/// in place of the old one rather than writing into it, because the new one
/// may be another size and because writing a level over an existing one
/// would leave its smaller mips showing the old picture.
final class SwappableTexture extends _Watched {
  SwappableTexture._(
    super.path,
    TextureHandle texture,
    super._read,
    this._build,
    super._fingerprint,
  ) : _handle = ValueNotifier<TextureHandle>(texture);

  /// The texture drawn now; a new one after each swap.
  TextureHandle get texture => _handle.value;

  /// [texture], for something that holds it outside a material and has to
  /// hear when it changes.
  ValueListenable<TextureHandle> get changes => _handle;

  final ValueNotifier<TextureHandle> _handle;
  final TextureBuild _build;
}

/// An environment a game lights with, kept so a changed panorama file is
/// prefiltered again and reaches every scene lit by it — see
/// [HotSwap.loadEnvironment].
final class SwappableEnvironment extends _Watched {
  SwappableEnvironment._(
    super.path,
    BuiltEnvironment built,
    super._read,
    this._build,
    super._fingerprint,
  ) : _built = ValueNotifier<BuiltEnvironment>(built);

  /// The cube drawn now and its level count; new ones after each swap.
  BuiltEnvironment get built => _built.value;

  /// [built], for something that holds the cube outside a scene — a
  /// weapon's own view, say — and has to hear when it changes.
  ValueListenable<BuiltEnvironment> get changes => _built;

  /// Lights [scene] with it: the cube and its level count, two fields of a
  /// scene that are only right together.
  void applyTo(Scene scene) => scene
    ..environment = built.texture
    ..environmentLevels = built.levels;

  final ValueNotifier<BuiltEnvironment> _built;
  final EnvironmentBuild _build;
}

/// A file something was built from, and what its bytes were the last time a
/// swap looked.
abstract base class _Watched {
  _Watched(this.path, this._read, this._fingerprint);

  /// The file it was loaded from, as the game named it.
  final String path;

  final Future<Uint8List?> Function() _read;
  int? _fingerprint;
}

/// What a changed file did to one [SwappableModel].
@immutable
final class ModelSwapReport {
  /// A report on the model at [path]; nothing added and nothing refused
  /// unless given.
  const ModelSwapReport({
    required this.path,
    required this.instances,
    this.added = const <String>[],
    this.refused,
  });

  /// The model file that changed, as the game named it.
  final String path;

  /// The instances that adopted the new version.
  final int instances;

  /// Surfaces the new version has that its instances could not take on
  /// (see `ModelSwap.added`); instantiate the model again to draw them.
  final List<String> added;

  /// Why the new bytes did not build, when they did not; the model is drawn
  /// as it was.
  final String? refused;

  /// The report as a tool reads it; `refused` only when the bytes did not
  /// build.
  Map<String, Object?> toJson() => <String, Object?>{
    'path': path,
    'instances': instances,
    'added': added,
    if (refused != null) 'refused': refused,
  };
}

/// A model file's bytes, already read, as the decoders read a file.
final class _MemorySource extends AssetSource {
  const _MemorySource(this.path, this.bytes);

  final String path;
  final Uint8List bytes;

  @override
  String get key => 'memory:$path';

  @override
  Future<Uint8List> read(AssetRead request) async => bytes;

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => throw StateError(
        '$path was sent as bytes and has no files beside it',
      );
}

/// What [HotSwap.loadMaterial] loaded: the library a renderer draws the
/// materials with, and how to bind each — `P8`.
final class HotMaterials {
  /// Materials drawn with [library], bound as [materials] says.
  HotMaterials(this.library, BundledMaterials materials)
    : _materials = materials;

  /// The compiled stages, refreshed in place on a hot reload.
  final LoadedShaderLibrary library;

  /// Each material's lighting model and default parameters, read off its
  /// source — as it was loaded, and again after every hot reload.
  BundledMaterials get materials => _materials;
  BundledMaterials _materials;

  /// Each surface material's program, by its name, read off the source the
  /// bundle carries — as it was loaded, and again after every hot reload:
  /// what `LevelLoader.load(programs:)` lifts the values a level wrote for
  /// an older version of one of them with (`MaterialProgram.lift`).
  Map<String, MaterialProgram> get programs => _programs ??=
      Map<String, MaterialProgram>.unmodifiable(<String, MaterialProgram>{
        for (final MapEntry(key: name, value: source) in decodeMaterialSection(
          _materials.bundle,
        ).entries)
          if (_materials.lighting.containsKey(name))
            if (parseMaterial(source) case final program
                when program.name == name)
              name: program,
      });
  Map<String, MaterialProgram>? _programs;

  final List<(WeakReference<RenderMaterial>, String)> _bound =
      <(WeakReference<RenderMaterial>, String)>[];

  /// Draws [material] with the bundle's material [name], and keeps it drawn
  /// that way across hot reloads — `P8`. Returns [material].
  ///
  /// Gives it the lighting model and a default for every `uniform` it has
  /// not got a value for. After a reload that changed the source, again: the
  /// model the new program describes — a map it now samples, the light list
  /// it now reads — and a default for a uniform it now declares, keeping the
  /// values the game set for the ones it still does and dropping the ones it
  /// no longer declares. Held weakly; a material the game drops is
  /// forgotten.
  RenderMaterial bind(RenderMaterial material, String name) {
    _rebind(material, name);
    _bound
      ..removeWhere(
        ((WeakReference<RenderMaterial>, String) it) =>
            it.$1.target == null || identical(it.$1.target, material),
      )
      ..add((WeakReference<RenderMaterial>(material), name));
    return material;
  }

  void _rebind(RenderMaterial material, String name) {
    material.lighting = _materials[name];
    material.parameters.adopt(_materials.schema(name));
  }

  /// A reload took [bytes]: read the sources again and rebind. A material
  /// whose name the new bundle no longer has keeps what it had, since there
  /// is nothing better to give it; the library refused the reload in that
  /// case anyway if the stage was in use.
  void _adopt(ByteData bytes) {
    _materials = BundledMaterials.read(bytes);
    _programs = null;
    for (final (reference, name) in List.of(_bound)) {
      final material = reference.target;
      if (material == null || !_materials.lighting.containsKey(name)) continue;
      _rebind(material, name);
    }
    _bound.removeWhere(
      ((WeakReference<RenderMaterial>, String) it) => it.$1.target == null,
    );
  }
}
