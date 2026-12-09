/// The conformance kernels on every place a browser frame's compute lands,
/// and the diagnostics saying which — since 1.0.0-rc.4.
///
///     flutter test --platform chrome test/compute_matrix_web_test.dart
///     flutter test --platform chrome --dart-define=FLUTTER3D_WEBGPU=false \
///         test/compute_matrix_web_test.dart
///
/// WebGPU computes on itself; WebGL2 has no compute shaders and no wgpu
/// sidecar beside it, so its frame computes on the CPU executor, the
/// kernels translated to Dart. Before 1.0.0-rc.4 the browser's registry
/// had no CPU executor, and every compute step of a WebGL2 frame was
/// unsupported. A browser that hands out no WebGPU adapter skips the
/// WebGPU test saying so.
@TestOn('browser')
library;

import 'package:flutter3d_app/flutter3d_app.dart' show platformDevices;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_test/flutter_test.dart';

import 'compute_matrix.dart';

void main() {
  test('WebGPU computes on itself', () async {
    final registry = platformDevices();
    if (!registry.backendIds.contains(BackendId.webgpu)) {
      markTestSkipped('this build was made with FLUTTER3D_WEBGPU=false');
      return;
    }
    await holdBackend(
      registry,
      BackendId.webgpu,
      (_, _) => ComputePlacement.device,
    );
  });

  test('WebGL2 computes on the CPU, in Dart', () async {
    // Mutation: take the CPU compute device out of `backend_web.dart`'s
    // registry, and placing the kernels throws `noExecutor`.
    await holdBackend(
      platformDevices(),
      BackendId.webgl,
      (_, _) => ComputePlacement.cpu,
    );
  });
}
