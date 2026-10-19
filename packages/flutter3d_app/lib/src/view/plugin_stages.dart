/// The stages the build hook compiled for a plugin, read for the run-time
/// shaders that draw a data plugin's materials and render steps.
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter3d/flutter3d.dart';

/// The bundle the build hook compiled for a plugin's stage named [stage]
/// (`acme__Pulse`, the stage in its plugin's namespace), read from the
/// application's assets, or null when it is absent: the build compiled
/// none, which `RuntimeShaders` refuses with its typed
/// `MissingShaderStageException`.
///
/// **What `RuntimeShaders` takes as `prebuilt` on Impeller.** Impeller
/// draws only what `impellerc` compiled, and `flutter3d_build`'s hook
/// compiles every installed plugin's `assets_src/**/*.f3dmat` into
/// `flutter3d_generated/shaders/` (`pluginMaterialAssetFor`) for the SDK the
/// application is built with: a data plugin's materials and its render
/// steps' stages alike. Handed to the run-time shaders, they find them
/// there:
///
/// ```dart
/// RuntimeShaders(
///   backend: RuntimeBackends.impeller,
///   loadShaders: engine.device.loadShaders,
///   addMaterials: engine.renderer.renderSteps.addMaterials,
///   prebuilt: readPluginStage,
/// )
/// ```
///
/// `Flutter3dView` builds no `RuntimeShaders` of its own yet: an application
/// with data plugins puts one in `PluginSettings.registries`.
Future<ByteData?> readPluginStage(String stage) async {
  try {
    return await loadRevalidatedAsset(pluginMaterialAssetFor(stage));
  } on FlutterError {
    return null;
  }
}
