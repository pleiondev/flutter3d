/// The wgpu drawing device against the whole contract suite, over the
/// engine's own WGSL, on whatever the machine has: Metal here, Direct3D 12
/// or Vulkan elsewhere, Mesa's software Vulkan (lavapipe) on a Linux runner
/// with `F3D_WGPU_BACKEND` set to `vulkan` and `F3D_WGPU_FALLBACK=1`.
///
/// Here rather than in `flutter3d_wgpu`, which is plain Dart: the engine's
/// WGSL table is `flutter3d_webgpu`'s, a Flutter package, and this package
/// is where the two meet.
///
/// A machine with no adapter declines every check with the reason, never
/// passes it — except where a run asked for a backend by name, where no
/// adapter is a failure.
@TestOn('vm')
library;

import 'dart:io' show Platform;

import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter_test/flutter_test.dart' show TestOn;

final WgpuBackend? _asked = switch (Platform.environment['F3D_WGPU_BACKEND']) {
  null || '' => null,
  final String name =>
    WgpuBackend.byName(name) ??
        (throw ArgumentError('F3D_WGPU_BACKEND=$name names no backend')),
};

final bool _fallback = Platform.environment['F3D_WGPU_FALLBACK'] == '1';

void main() {
  runDeviceConformance(
    backend: 'wgpu',
    makeDevice: ({required int width, required int height}) async {
      try {
        return await WgpuDrawing.open(
          request: DeviceRequest(width: width, height: height),
          stages: wgpuEngineStages,
          backend: _asked,
          fallbackAdapter: _fallback,
        );
      } on DeviceUnavailableException catch (refused, stack) {
        if (_asked != null) rethrow;
        Error.throwWithStackTrace(
          ConformanceDeclinedException('no wgpu adapter: ${refused.message}'),
          stack,
        );
      }
    },
  );
}
