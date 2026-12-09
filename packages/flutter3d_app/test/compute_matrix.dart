/// One set of kernels, every place a frame's compute can land, and the
/// diagnostics saying which — since 1.0.0-rc.4. Shared by
/// `compute_matrix_test.dart` (the VM: the software rasteriser, Impeller,
/// the wgpu drawing device, the sidecar) and `compute_matrix_web_test.dart`
/// (the browser: WebGPU and WebGL2).
///
/// **The claim** (SUPPORT.md, "Where compute runs"): compute runs on the
/// drawing device where it has compute shaders, on the wgpu sidecar on the
/// desktops where it has none, and on the CPU, in Dart, everywhere else;
/// and the conformance kernels (a prefix sum, a particle step, skinning, a
/// blur, a uniform block with a shared tile) give the same bytes wherever
/// they land. Each check holds the bytes to one answer worked out
/// independently of every translation, so bytes equal to it on each
/// placement are equal across them.
library;

import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show computePlacementOf;
import 'package:flutter3d_shaders/kernel.dart';
import 'package:flutter_test/flutter_test.dart';

/// The conformance kernels as the bundle a step's kernels travel in.
final kernels = kernelBundle(
  'conformance kernels',
  ComputeKernel.parseAll(conformanceKernels),
).encode();

/// Every kernel check, run on [device]; a decline is a failure, since every
/// placement a frame lands on must run all of them.
Future<void> runKernels(GraphicsDevice device) async {
  for (final check in kernelChecks) {
    try {
      await check.run(device);
    } on ConformanceDeclinedException catch (declined) {
      fail(
        '${device.backendName} declined "${check.name}": ${declined.reason}',
      );
    }
  }
}

/// Places the conformance kernels for a frame drawn on [device], as a step
/// is placed, and holds where they land to [expected]; then runs every
/// kernel check there. Answers where they landed.
Future<ComputeSite> placeAndRun(
  GraphicsDevice device,
  ComputePlacement expected,
) async {
  final placed = await FrameCompute.of(device).place(
    'conformance kernels',
    (GraphicsDevice on) => on.loadShaders(kernels),
  );
  expect(
    computePlacementOf(placed.site),
    expected,
    reason:
        'a frame drawn on ${device.backendName} computes on '
        '${placed.site.device.backendName}; passed over: '
        '${placed.passedOver.join('; ')}',
  );
  await runKernels(placed.site.device);
  return placed.site;
}

/// Opens [id] from [registry], places the kernels for its frames, holds
/// them to [expected] and the diagnostics to where they landed, and runs
/// the kernels on every other executor the frame has too. A backend that
/// will not start here skips with its reason.
///
/// [expected] is asked once the device is open, with what the registry
/// recorded about it: a sidecar that would not start is in
/// `BackendChoice.computePassedOver`, and the frame then computes on the
/// CPU, which the diagnostics must say.
Future<void> holdBackend(
  DeviceRegistry registry,
  BackendId id,
  ComputePlacement Function(GraphicsDevice device, BackendChoice choice)
  expected,
) async {
  final GraphicsDevice device;
  try {
    device = await registry.openById(id, DeviceRequest(width: 64, height: 64));
  } on DeviceUnavailableException catch (refused) {
    markTestSkipped('$id does not start here: ${refused.message}');
    return;
  }
  try {
    final choice = BackendChoice.of(device)!;
    final site = await placeAndRun(device, expected(device, choice));
    // The diagnostics: where it went, by placement and device, in the
    // paragraph a bug report carries. Mutation: stop recording the
    // executors in `DeviceRegistry.computeExecutors`, and this fails.
    expect(
      choice.describe(),
      contains('${computePlacementOf(site).name} (${site.device.backendName})'),
    );
    // Every other executor of the frame, held to the same bytes.
    final all = await registry.computeExecutors(device);
    try {
      for (final executor in all.available) {
        if (identical(executor.device, site.device)) continue;
        await runKernels(executor.device);
      }
    } finally {
      for (final other in <GraphicsDevice?>[all.sidecar, all.cpu]) {
        if (other != null && !identical(other, device)) other.dispose();
      }
    }
  } finally {
    device.dispose();
  }
}
