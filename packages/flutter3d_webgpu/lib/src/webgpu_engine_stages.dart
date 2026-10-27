/// The stages a WebGPU device was opened over, reached by type through
/// `GraphicsDevice.extension<WebGpuEngineStages>()`.
///
/// **No `package:web` here**, so a caller on the VM (the view's run-time
/// shaders, their tests) names it as it names [WebGpuSectionStages].
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceExtension;

import 'webgpu_bundle_section.dart';

/// The engine's stages a WebGPU device draws with — those `open` was
/// handed, else the project's `webgpu` bundle, else the table this package
/// was compiled with — as a `DeviceExtension`, since 1.0.0-rc.3.
///
/// ```dart
/// final stages = device.extension<WebGpuEngineStages>()?.stages;
/// final host = stages == null ? null : webGpuMaterialHostOf(stages);
/// ```
///
/// **What `webGpuMaterialHostOf` and `webGpuFullscreenUvLocationOf` take**,
/// so a material loaded while the game runs is spliced into the stage the
/// device draws with, and the page never names the compiled table: the
/// calls that default to it keep all of it in `main.dart.js` beside the
/// project's bundle. An extension rather than a getter on the device so it
/// answers through a wrapper, and on the VM.
final class WebGpuEngineStages extends DeviceExtension {
  /// The extension of a device opened over [stages].
  const WebGpuEngineStages(this.stages);

  /// The stages the device was opened over.
  final WebGpuSectionStages stages;

  @override
  String get name => 'webgpu.engineStages';
}
