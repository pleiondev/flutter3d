/// The run-time shaders a `Flutter3dView` builds in a browser, where a
/// material is spliced into WebGPU's own compiled stage.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show
        WebGpuSectionStages,
        webGpuFullscreenUvLocationOf,
        webGpuMaterialHostOf;

import '../webgpu_define.dart';

/// [RuntimeShaders] for [backend] with what this platform has for it: on
/// WebGPU, the engine's compiled `Unlit` stage a material is spliced into
/// and the location its full-screen stage hands the coordinates at, both
/// read off [webGpuStages], the stages the device was opened over
/// (`WebGpuDevice.engineStages`), and both made only when the device is
/// WebGPU's.
///
/// **The define is tested before the backend**, so a build made with
/// `FLUTTER3D_WEBGPU=false` folds both calls away and does not carry
/// WebGPU's WGSL table for a device it can never open.
///
/// **And the device's stages are handed over, never left to the default.**
/// `webGpuMaterialHost()` and `webGpuFullscreenUvLocation()` with no
/// `stages` read `webGpuEngineShaders`, the table `flutter3d_webgpu` was
/// compiled with, and dart2js shipped all 6.6 MB of it in `main.dart.js` of
/// every WebGPU page, beside the project's bundle the device opens over:
/// 1.27 MB of the example's 2.49 MB gzipped. The `…Of` calls never name
/// it, so it stays the deferred library the device loads for an
/// application with no bundle. Without [webGpuStages] a material on WebGPU
/// is off, with `RuntimeShaders`' reason.
RuntimeShaders platformRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String stage) prebuilt,
  Map<String, String>? engineSources,
  WebGpuSectionStages? webGpuStages,
}) {
  final stages = webGpuInThisBuild && backend == BackendId.webgpu
      ? webGpuStages
      : null;
  return RuntimeShaders(
    backend: backend,
    loadShaders: loadShaders,
    addMaterials: addMaterials,
    engineSources: engineSources,
    webGpuHost: stages == null ? null : webGpuMaterialHostOf(stages),
    webGpuFullscreenUvLocation: stages == null
        ? null
        : webGpuFullscreenUvLocationOf(stages),
    prebuilt: prebuilt,
  );
}
