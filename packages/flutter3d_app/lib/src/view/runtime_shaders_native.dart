/// The run-time shaders a `Flutter3dView` builds off the web, where no
/// device draws with WebGPU's own stages.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show WebGpuSectionStages;

/// [RuntimeShaders] for [backend] with what this platform has for it: off
/// the web, nothing beyond what it is handed. WebGPU's host is the web's
/// (`runtime_shaders_web.dart`), and naming it here would carry the engine's
/// WGSL into every native build; [webGpuStages] is taken for the shape
/// both share and not read.
RuntimeShaders platformRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String stage) prebuilt,
  Map<String, String>? engineSources,
  WebGpuSectionStages? webGpuStages,
}) => RuntimeShaders(
  backend: backend,
  loadShaders: loadShaders,
  addMaterials: addMaterials,
  engineSources: engineSources,
  prebuilt: prebuilt,
);
