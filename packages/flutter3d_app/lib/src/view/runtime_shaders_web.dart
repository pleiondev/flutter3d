/// The run-time shaders a `Flutter3dView` builds in a browser, where a
/// material is spliced into WebGPU's own compiled stage.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuFullscreenUvLocation, webGpuMaterialHost;

/// [RuntimeShaders] for [backend] with what this platform has for it: on
/// WebGPU, the engine's compiled `Unlit` stage a material is spliced into
/// and the location its full-screen stage hands the coordinates at, both
/// made only when the device is WebGPU's.
RuntimeShaders platformRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String stage) prebuilt,
  Map<String, String>? engineSources,
}) {
  final webGpu = backend == BackendId.webgpu;
  return RuntimeShaders(
    backend: backend,
    loadShaders: loadShaders,
    addMaterials: addMaterials,
    engineSources: engineSources,
    webGpuHost: webGpu ? webGpuMaterialHost() : null,
    webGpuFullscreenUvLocation: webGpu ? webGpuFullscreenUvLocation() : null,
    prebuilt: prebuilt,
  );
}
