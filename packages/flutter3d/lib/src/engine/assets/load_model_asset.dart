/// `ap-11`: `loadModelAsset('assets_src/chair.glb')` — a model named by its
/// source path, reading the build hook's own converted `.f3d`
/// (`ap-05`/`ap-10`) rather than the source itself, because that is what
/// every build after the first `init` actually ships.
library;

import 'package:flutter/foundation.dart'
    show FlutterError, debugPrint, kDebugMode, kIsWeb;
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show AssetNotFoundException;
import 'package:flutter3d_hub/flutter3d_hub.dart' show HubReference;

import 'bundle_asset_source.dart';

/// Whether [error] says the file is not there: [AssetNotFoundException] from the
/// bundle, the `FlutterError` a source of somebody else's throws for the
/// same, or `dart:io`'s for a file read from disk.
bool _isMissing(Object error) =>
    error is AssetNotFoundException ||
    error is FlutterError ||
    isMissingFile(error);

/// `assets_src/`'s own name — the one `AssetLayout.sourcesDir` in
/// `flutter3d_build` also uses — stripped from the front of a source path
/// before it is rewritten under `flutter3d_generated/`.
const String _sourceDirPrefix = 'assets_src/';

/// Where the build hook would have written [sourcePath]'s converted
/// output — `flutter3d_generated/<same relative path>.f3d`, the exact
/// mapping `AssetLayout.plan` computes in `flutter3d_build`, reimplemented
/// here in three lines rather than imported: the engine depends on no
/// build-time package, and three lines are not worth the first one.
String generatedAssetPathFor(String sourcePath) {
  final relative = sourcePath.startsWith(_sourceDirPrefix)
      ? sourcePath.substring(_sourceDirPrefix.length)
      : sourcePath;
  final dot = relative.lastIndexOf('.');
  final withoutExtension = dot < 0 ? relative : relative.substring(0, dot);
  return 'flutter3d_generated/$withoutExtension.f3d';
}

/// Where the build hook wrote [sourcePath]'s compiled material — `P8`:
/// `assets_src/fx/rim.f3dmat` is `flutter3d_generated/fx/rim.f3dshaders`,
/// the mapping `AssetLayout.materialPlan` computes in `flutter3d_build`, kept
/// beside [generatedAssetPathFor] for the reason that one is reimplemented.
String generatedMaterialPathFor(String sourcePath) {
  final relative = sourcePath.startsWith(_sourceDirPrefix)
      ? sourcePath.substring(_sourceDirPrefix.length)
      : sourcePath;
  final dot = relative.lastIndexOf('.');
  final withoutExtension = dot < 0 ? relative : relative.substring(0, dot);
  return 'flutter3d_generated/$withoutExtension.f3dshaders';
}

/// Where the build hook wrote the compiled stages of a plugin's material
/// named [material] — its stage name, `acme_ink__Ink` — for the SDK the
/// application builds with: `flutter3d_generated/shaders/acme_ink__Ink.f3dshaders`,
/// the key `EngineBundleStamp.projectMaterialAsset` in `flutter3d_shaders`
/// gives, kept beside [generatedMaterialPathFor] for the reason that one is
/// reimplemented. What `Flutter3dView` loads for every plugin's lit model.
String pluginMaterialAssetFor(String material) =>
    'flutter3d_generated/shaders/$material.f3dshaders';

/// The hub model [path] names when it is `hub:<reference>`, or null for any
/// other path. `hub` is one of `AssetSources.reservedSchemes`, so no plugin
/// takes it first; a text after it that is no reference is refused by
/// `HubReference.parse` with a sentence.
HubAssetSource? _hubSource(String path) => AssetSources.schemeOf(path) == 'hub'
    ? HubAssetSource(HubReference.parse(path.substring('hub:'.length)))
    : null;

/// Every [sourcePath] this isolate has already warned about — so a control
/// that calls [loadModelAsset] once per frame (a hot-reload preview, a level
/// that streams models in) prints the missing-hook warning once for the
/// life of the process, not once per call.
final Set<String> _warnedMissingGenerated = <String>{};

/// Loads a model by the source path a person actually wrote —
/// `loadModelAsset('assets_src/chair.glb')` — reading
/// [generatedAssetPathFor]'s own `.f3d` rather than decoding the source
/// itself, because that is what a project that has run `dart run
/// flutter3d_build:init` (`ap-10`) and built at least once ships.
///
/// **Missing the generated file is two different answers, on purpose.** In
/// [debugMode] (default: [kDebugMode]) this decodes [sourcePath] directly
/// instead — a project that has never run a build yet still draws
/// something — and prints one warning per [sourcePath] rather than one per
/// call. Outside [debugMode], a missing `.f3d` is a release build that
/// shipped without its own hook ever running, and that is an error naming
/// `flutter3d_build:init`, not a fallback a release build would keep
/// paying the decode cost of.
///
/// **The fallback reads [sourcePath] from disk, not from the asset
/// bundle.** `assets_src/` is deliberately not declared in a project's own
/// `pubspec.yaml` `assets:` — `ap-10` only writes `flutter3d_generated/`
/// there — so there is nothing bundled at [sourcePath] to read in the
/// first place; a [FileAssetSource] reaches the checkout directly instead,
/// which only exists during `flutter run`/`flutter test` from a source
/// tree, never in a shipped build. That makes the fallback unavailable on
/// the web ([kIsWeb], no `dart:io`): there, a missing generated file is
/// the release error in every build mode, not only outside [debugMode].
///
/// [generatedSource] and [fallbackSource] build the two [AssetSource]s —
/// [BundleAssetSource] and [FileAssetSource] by default. A test overrides
/// either to stand in for what a real asset bundle would serve without
/// declaring throwaway fixtures in this package's own `pubspec.yaml`,
/// which would ship them to every application that depends on it.
///
/// [deviceClass] reads that class's own file
/// first — `chair.phone.f3d` — and the single `chair.f3d` when the build
/// wrote none for it, so a class picked before a project's manifest names any
/// costs one missed read and nothing else.
///
/// **`hub:<reference>` is a model on the hub**
/// (`hub:0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3`): read as a
/// [HubAssetSource] through `HubClient.shared`, with no generated file and
/// no fallback, so `Model3D(source: 'hub:…')` and a level's `asset` name one
/// the same way.
///
/// [decoders] — the engine's [ModelDecoders], or `Decoders` — is what the
/// installed plugins added, as [loadModelByPath] takes it: a path with a
/// scheme one of them registered is read through that source and nothing
/// else, and every request made here carries the registered decoders after
/// its own, so a source in a format a plugin reads (a debug build's fallback
/// to `assets_src/`) decodes. Null reads exactly as before.
///
/// [read] is what the file is read with ([AssetRead]): a listener told as
/// its bytes arrive, and a cancel signal that stops the load before the
/// next file is read or decoded, failing it with
/// `ResourceLoadCanceledException`. A missing class file and the fallback
/// are read with it too, so one signal stops whichever read is running.
///
/// [lightingModels] is the engine's table, `Renderer.lightingModels`, that
/// a material naming its model by name is read against
/// ([ModelLoadRequest.lightingModels]): a model drawn with a plugin's lit
/// model reads as that model. Null reads the built-in models alone.
Future<ModelDocument> loadModelAsset(
  String sourcePath, {
  bool debugMode = kDebugMode,
  DeviceClass? deviceClass,
  AssetSource Function(String path) generatedSource = BundleAssetSource.new,
  AssetSource Function(String path) fallbackSource = FileAssetSource.new,
  ModelDecoders? decoders,
  AssetRead read = AssetRead.whole,
  LightingModels? lightingModels,
}) async {
  ModelLoadRequest request(AssetSource source) {
    final plain = ModelLoadRequest(
      source: source,
      lightingModels: lightingModels,
    );
    return decoders?.withDecoders(plain) ?? plain;
  }

  if (_hubSource(sourcePath) case final HubAssetSource hub) {
    return decodeModelInIsolate(request(hub), read: read);
  }
  if (decoders != null && decoders.sources.handles(sourcePath)) {
    return decodeModelInIsolate(
      request(decoders.sourceFor(sourcePath, fallback: generatedSource)),
      read: read,
    );
  }
  final generatedPath = generatedAssetPathFor(sourcePath);
  if (deviceClass case final DeviceClass reading) {
    try {
      return await decodeModelInIsolate(
        request(generatedSource(deviceClassPath(generatedPath, reading))),
        read: read,
      );
    } catch (error) {
      // No file for this class: the single one below. Anything else is not
      // a missing file.
      if (!_isMissing(error)) rethrow;
    }
  }
  try {
    return await decodeModelInIsolate(
      request(generatedSource(generatedPath)),
      read: read,
    );
  } catch (error) {
    if (!_isMissing(error)) rethrow;
    return _fallback(
      sourcePath,
      generatedPath,
      debugMode,
      fallbackSource,
      request,
      read,
    );
  }
}

/// A model named by a path somebody else wrote — a level document, a
/// vocabulary file — whichever of the two kinds of path it is.
///
/// A path under `assets_src/` is a source, and goes through [loadModelAsset]
/// to the file the build hook converted it into. Any other path is already
/// the thing to read: a level written before its project moved onto the
/// pipeline names `assets/models/pickup.glb`, which is bundled exactly as it
/// stands, and handing that to [loadModelAsset] would ask for a converted
/// file nobody ever asked the hook to write. **One function rather than the
/// same prefix test in every loader that reads a level** — the fixtures and
/// the actors of `flutter3d_game` both do, and two copies of one decision
/// are what comes apart at the next edit.
///
/// [bundleSource] is what reads the bundle in both cases; a test stands a
/// file in for it, for the reason [loadModelAsset]'s own factories give.
///
/// [decoders] — the engine's [ModelDecoders], or `Decoders` — is what a
/// plugin added: a path with a scheme one of them registered
/// (`pak:models/crate.glb`) is read through that source, and the decoders
/// they registered travel with the request. Null reads exactly as before.
///
/// [read] is [loadModelAsset]'s: progress and a cancel signal, and
/// [lightingModels] its table of the engine's lighting models.
Future<ModelDocument> loadModelByPath(
  String path, {
  AssetSource Function(String path) bundleSource = BundleAssetSource.new,
  ModelDecoders? decoders,
  DeviceClass? deviceClass,
  AssetRead read = AssetRead.whole,
  LightingModels? lightingModels,
}) {
  if (_hubSource(path) != null) {
    return loadModelAsset(
      path,
      decoders: decoders,
      read: read,
      lightingModels: lightingModels,
    );
  }
  if (decoders != null && decoders.sources.handles(path)) {
    return decodeModelInIsolate(
      decoders.withDecoders(
        ModelLoadRequest(
          source: decoders.sourceFor(path, fallback: bundleSource),
          lightingModels: lightingModels,
        ),
      ),
      read: read,
    );
  }
  if (path.startsWith(_sourceDirPrefix)) {
    return loadModelAsset(
      path,
      generatedSource: bundleSource,
      decoders: decoders,
      deviceClass: deviceClass,
      read: read,
      lightingModels: lightingModels,
    );
  }
  final plain = ModelLoadRequest(
    source: bundleSource(path),
    lightingModels: lightingModels,
  );
  return decodeModelInIsolate(
    decoders?.withDecoders(plain) ?? plain,
    read: read,
  );
}

Future<ModelDocument> _fallback(
  String sourcePath,
  String generatedPath,
  bool debugMode,
  AssetSource Function(String path) fallbackSource,
  ModelLoadRequest Function(AssetSource source) request,
  AssetRead read,
) async {
  if (!debugMode || kIsWeb) {
    throw AssetNotFoundException(
      generatedPath,
      detail:
          'run `dart run flutter3d_build:init` once per project (ap-10), '
          'then build again — its hook converts $sourcePath into '
          '$generatedPath on every build after that',
    );
  }
  if (_warnedMissingGenerated.add(sourcePath)) {
    debugPrint(
      'flutter3d: $generatedPath is missing — decoding $sourcePath directly. '
      'This only happens in debug; run `dart run flutter3d_build:init` and '
      'build once to stop seeing this.',
    );
  }
  return decodeModelInIsolate(request(fallbackSource(sourcePath)), read: read);
}
