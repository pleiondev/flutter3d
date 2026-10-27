/// The run-time shaders a `Flutter3dView` builds from what its device is,
/// so a data plugin's materials and render steps draw with no code in the
/// application.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeShaders, runtimeShaderHeadersAsset;
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show WebGpuSectionStages;

import 'runtime_shaders_native.dart'
    if (dart.library.js_interop) 'runtime_shaders_web.dart'
    show platformRuntimeShaders;

/// What makes the [RuntimeShaders] once the view has read what it needs:
/// `platformRuntimeShaders`, which adds what only one platform has.
typedef RuntimeShadersBuild =
    RuntimeShaders Function({
      required BackendId backend,
      required Future<LoadedShaderLibrary> Function(ByteData bundle)
      loadShaders,
      required Registration Function(ShaderLibrary library) addMaterials,
      required Future<ByteData?> Function(String stage) prebuilt,
      Map<String, String>? engineSources,
      WebGpuSectionStages? webGpuStages,
    });

/// The run-time shaders for a device of [backend], loading through
/// [loadShaders] and adding to the renderer through [addMaterials], with
/// everything a backend needs read through [read] by asset key:
///
/// * **the software rasteriser**: nothing more; its device evaluates the
///   source.
/// * **WebGL2**: the engine's GLSL headers, from
///   [runtimeShaderHeadersAsset]. Absent, a material is off with the reason;
///   unreadable, [warn] says so first.
/// * **WebGPU**: the engine's compiled stage a material is spliced into,
///   from [webGpuStages], the stages the device was opened over, on the
///   web ([build]).
/// * **Impeller**: the stage the build hook compiled for each material and
///   step, by its name (`pluginMaterialAssetFor`); one it did not compile is
///   off with its `MissingShaderStageException`.
///
/// [read] answers null for an asset the application does not have.
Future<RuntimeShaders> viewRuntimeShaders({
  required BackendId backend,
  required Future<LoadedShaderLibrary> Function(ByteData bundle) loadShaders,
  required Registration Function(ShaderLibrary library) addMaterials,
  required Future<ByteData?> Function(String asset) read,
  required void Function(String message, Object error) warn,
  WebGpuSectionStages? webGpuStages,
  RuntimeShadersBuild build = platformRuntimeShaders,
}) async {
  Future<ByteData?> readOrNull(String asset) async {
    try {
      return await read(asset);
    } on Object {
      return null;
    }
  }

  final engineSources = backend == BackendId.webgl
      ? _headers(await readOrNull(runtimeShaderHeadersAsset), warn)
      : null;
  return build(
    backend: backend,
    loadShaders: loadShaders,
    addMaterials: addMaterials,
    engineSources: engineSources,
    webGpuStages: webGpuStages,
    prebuilt: (String stage) => readOrNull(pluginMaterialAssetFor(stage)),
  );
}

/// The headers in [bytes], as [runtimeShaderHeadersAsset] holds them, or
/// null when there are none or they do not read, which [warn] is told.
Map<String, String>? _headers(
  ByteData? bytes,
  void Function(String message, Object error) warn,
) {
  if (bytes == null) return null;
  try {
    final json = jsonDecode(
      utf8.decode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      ),
    );
    return switch (json) {
      final Map<String, Object?> headers
          when headers.values.every((Object? text) => text is String) =>
        headers.cast<String, String>(),
      _ => throw const DocumentFormatException(
        'not one object from a header\'s path to its text',
      ),
    };
  } on FormatException catch (error) {
    warn(
      '$runtimeShaderHeadersAsset does not read, so WebGL2 has no GLSL '
      'headers to build a plugin\'s materials against',
      error,
    );
    return null;
  }
}
