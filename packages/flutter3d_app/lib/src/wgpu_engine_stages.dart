/// The engine's stages in WGSL, as the wgpu drawing device reads them —
/// since 1.0.0-rc.3.
///
/// **One table for two backends, and one model.** `flutter3d_webgpu`
/// generates the engine's WGSL and its reflection for the browser;
/// wgpu-native compiles the same WGSL natively, and both devices read
/// `flutter3d_shaders`' one model of the section, so the native device is
/// handed the browser's table itself. It was copied field by field into a
/// second model before, and a field the copy forgot would have been lost.
/// Plain Dart on both sides: nothing here reaches the browser's API.
library;

import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show WebGpuSectionStages;

/// [webGpuEngineShaders], the stages the wgpu drawing device is opened
/// over.
WebGpuSectionStages get wgpuEngineStages => webGpuEngineShaders;
