/// The Impeller backend, on the platforms that have it.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';

import 'backend_cpu.dart';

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
Future<GraphicsDevice> createBackend({
  required int width,
  required int height,
}) async => kUseCpuBackend
    ? createCpuBackend(width: width, height: height)
    : await GpuRenderBackend.open(width: width, height: height);

/// What to call this build in a diagnostic.
String get kBackendName => kUseCpuBackend ? 'cpu' : 'impeller';

/// What the device refused while drawing, for a golden run to hold a frame to.
///
/// Null here: Impeller and the software rasteriser have no queue of refusals
/// to read, and fail loudly instead. The browser backends answer for real; see
/// `backend_web.dart`.
Future<String?> deviceErrors(GraphicsDevice device) async => null;

/// Where the full-screen vertex stage hands a run-time WGSL stage its
/// coordinates, for `RuntimeShaders`: null here, where no device is
/// WebGPU's. See `backend_web.dart`.
int? fullscreenUvLocation(GraphicsDevice device) => null;
