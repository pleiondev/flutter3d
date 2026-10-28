/// The run-time shaders a `Flutter3dView` builds off the web.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuFullscreenUvLocationOf, webGpuMaterialHostOf;

import '../webgpu_define.dart';
import '../wgpu_engine_stages.dart';

/// [RuntimeShaders] for [backend] with what this platform has for it.
///
/// **On the wgpu drawing device, the engine's WGSL host**, since
/// 1.0.0-rc.3: the device compiles the same WGSL the browser's WebGPU does,
/// so a plugin's material is spliced into the same compiled `Unlit` stage
/// and a full-screen one meets the same full-screen location, both read
/// off the table the device was opened over ([wgpuEngineStages], which a
/// native build carries for that device already). Every other native
/// backend gets nothing beyond what it is handed; [device] is taken for the
/// shape the web's factory shares and not read. The define is tested
/// first, as every file reaching into `flutter3d_webgpu` does, so a build
/// with `FLUTTER3D_WEBGPU=false` folds the host away.
RuntimeShaders platformRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String stage) prebuilt,
  Map<String, String>? engineSources,
  GraphicsDevice? device,
}) {
  final wgsl = webGpuInThisBuild && backend == BackendId.wgpu
      ? wgpuEngineStages
      : null;
  return RuntimeShaders(
    backend: backend,
    loadShaders: loadShaders,
    addMaterials: addMaterials,
    engineSources: engineSources,
    webGpuHost: wgsl == null ? null : webGpuMaterialHostOf(wgsl),
    webGpuFullscreenUvLocation: wgsl == null
        ? null
        : webGpuFullscreenUvLocationOf(wgsl),
    prebuilt: prebuilt,
  );
}
