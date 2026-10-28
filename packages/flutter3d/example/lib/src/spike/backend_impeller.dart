/// The Impeller backend, on the platforms that have it.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';

import 'backend_cpu.dart';
import 'backend_wgpu.dart';

/// Builds the device this application draws through.
///
/// [width] and [height] are ignored here: Impeller renders into textures the
/// engine allocates and Flutter composites the result, so there is no surface
/// to size. The WebGL implementation needs them, because there the surface is a
/// canvas it creates itself.
/// Asynchronous because loading the shader bundle is, since flutter_gpu 3.47.
/// The CPU path has nothing to wait for and says so by returning immediately;
/// the signature is shared with `backend_web.dart` because a conditional import
/// picks between them, so both answer a `Future` whether they need one or not.
///
/// The software rasteriser and the wgpu drawing device are build-time
/// choices (`cpuBackend`, `wgpuBackend`), each the backend of one golden set.
Future<GraphicsDevice> createBackend({
  required int width,
  required int height,
}) async => kUseCpuBackend
    ? createCpuBackend(width: width, height: height)
    : kUseWgpuBackend
    ? await createWgpuBackend(width: width, height: height)
    : await GpuRenderBackend.open(width: width, height: height);

/// What to call this build in a diagnostic.
String get kBackendName => kUseCpuBackend
    ? 'cpu'
    : kUseWgpuBackend
    ? 'wgpu'
    : 'impeller';

/// What the device refused while drawing, for a golden run to hold a frame to.
///
/// Null here: Impeller and the software rasteriser have no queue of refusals
/// to read, and fail loudly instead; the wgpu device reports a pipeline it
/// refused on the frame, which the runner already fails. The browser
/// backends answer for real; see `backend_web.dart`.
Future<String?> deviceErrors(GraphicsDevice device) async => null;

/// Where the full-screen vertex stage hands a run-time WGSL stage its
/// coordinates, for `RuntimeShaders`: read off the wgpu device's stages,
/// and null for Impeller and the software rasteriser, which read no WGSL.
/// See `backend_web.dart` for WebGPU's.
int? fullscreenUvLocation(GraphicsDevice device) =>
    wgpuFullscreenUvLocation(device);
