/// The run-time shaders a `Flutter3dView` builds off the web, where the one
/// device that reads WGSL is the wgpu drawing device.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart'
    show WgpuDrawing, wgslFullscreenUvLocationOf, wgslMaterialHostOf;

/// [RuntimeShaders] for [backend] with what this platform has for it: on
/// the wgpu drawing device, the engine's `Unlit` stage a material is
/// spliced into and the location its full-screen stage hands the
/// coordinates at, both read off the stages [device] was opened over, as
/// WebGPU's are in a browser (`runtime_shaders_web.dart`). Elsewhere,
/// nothing beyond what it is handed.
///
/// **The device's own stages, never a table named here**, so a build that
/// never opens wgpu carries no WGSL for this, and a device opened over a
/// project's bundle splices into that bundle's `Unlit`.
RuntimeShaders platformRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String stage) prebuilt,
  Map<String, String>? engineSources,
  GraphicsDevice? device,
}) {
  final stages = backend == BackendId.wgpu && device != null
      ? WgpuDrawing.stagesOf(device)
      : null;
  return RuntimeShaders(
    backend: backend,
    loadShaders: loadShaders,
    addMaterials: addMaterials,
    engineSources: engineSources,
    webGpuHost: stages == null ? null : wgslMaterialHostOf(stages),
    webGpuFullscreenUvLocation: stages == null
        ? null
        : wgslFullscreenUvLocationOf(stages),
    prebuilt: prebuilt,
  );
}
