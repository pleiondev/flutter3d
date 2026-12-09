/// Compute on Impeller, held to `flutter3d_conformance`'s compute checks —
/// 1.0.0-rc.4, on a Flutter whose flutter_gpu has the compute pass
/// (flutter/flutter#193805, Flutter beta from 3.51).
///
///     flutter test --enable-impeller --enable-flutter-gpu \
///         test/compute_gpu_test.dart
///
/// with `impellerCompute: true` under `hooks: user_defines:
/// flutter3d_impeller:` in the workspace's pubspec. On a Flutter without the
/// pass the same file holds the refusal instead: the device lists no
/// compute and says why, naming the change and the define. Without
/// `--enable-impeller` there is no flutter_gpu context, and every test
/// skips saying so.
library;

import 'package:flutter3d_conformance/flutter3d_conformance.dart'
    show ConformanceDeclinedException, computeChecks;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';
import 'package:flutter3d_impeller/src/gpu_upstream.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart' show computeShaders;
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_test/flutter_test.dart';

/// The device, or null with the test skipped where the tester runs no
/// Impeller.
Future<GpuRenderBackend?> _open() async {
  try {
    // The package's own bundle, which its hook built: a root package's asset
    // is keyed without the `packages/<name>/` prefix.
    return await GpuRenderBackend.open(
      width: 64,
      height: 64,
      bundleAsset: 'assets/shaders/flutter3d.shaderbundle',
    );
  } on Object catch (error) {
    markTestSkipped(
      'no flutter_gpu context here (run with --enable-impeller '
      '--enable-flutter-gpu): $error',
    );
    return null;
  }
}

void main() {
  // The bundle is an asset, and `rootBundle` answers only under a binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  test('compute is listed exactly where the pass and the stages are', () async {
    // Mutation: list compute on the pass alone, and a bundle built without
    // the define promises stages it does not have; on the API alone, and
    // OpenGL ES promises compute it cannot run.
    final device = await _open();
    if (device == null) return;
    try {
      final reach = FlutterGpuReach.probe(gpu.gpuContext);
      final stages = computeShaders.any(
        (String name) => device.shaders[name] != null,
      );
      expect(
        device.features.has(DeviceFeature.compute),
        reach.computePass && stages,
      );
      if (device.features.has(DeviceFeature.compute)) {
        expect(device.limits.maxComputeInvocationsPerWorkgroup, greaterThan(0));
        expect(device.limits.maxComputeWorkgroupsPerDimension, greaterThan(0));
        expect(device.upstreamFeatures, isNot(contains(DeviceFeature.compute)));
        return;
      }
      // The refusal, by name, on every compute member.
      final refused = isA<UnsupportedCapabilityException>()
          .having((e) => e.feature, 'feature', DeviceFeature.compute)
          .having(
            (e) => '$e',
            'words',
            reach.computePass
                ? contains('impellerCompute: true')
                : reach.computeApi
                ? contains('OpenGL ES')
                : contains('flutter/flutter#193805'),
          );
      expect(() => device.beginComputePass(), throwsA(refused));
      expect(
        () => device.createBuffer(
          const BufferDescriptor(
            lengthInBytes: 16,
            usage: BufferUsage.standardStorage,
          ),
        ),
        throwsA(refused),
      );
    } finally {
      device.dispose();
    }
  });

  for (final check in computeChecks) {
    test('it computes: ${check.name}', () async {
      // Mutation: bind the storage buffer by its instance name rather than
      // its block's, and the scan is refused; read the host copy back after
      // a dispatch, and every sum is its input.
      final device = await _open();
      if (device == null) return;
      try {
        if (!device.features.has(DeviceFeature.compute)) {
          markTestSkipped(
            'this device does not compute: '
            '${FlutterGpuReach.probe(gpu.gpuContext).computeRefusal()}',
          );
          return;
        }
        await check.run(device);
      } on ConformanceDeclinedException catch (declined) {
        // The engine's own stage is compiled in, and has no reason to
        // decline; a kernel bundle loaded at run time does, by name.
        if (check.name == 'a compute pass scans a buffer in place') {
          fail('Impeller declined its own compute stage: ${declined.reason}');
        }
        markTestSkipped(declined.reason);
      } finally {
        device.dispose();
      }
    });
  }

  test(
    'a frame places its splat sort on this device where it computes',
    () async {
      // Mutation: leave the SplatSort stages out of the define's stages, and
      // the sort stays on the CPU on a device that computes.
      final device = await _open();
      if (device == null) return;
      try {
        const stages = <String>[
          'SplatSortCount',
          'SplatSortScan',
          'SplatSortScatter',
        ];
        final site = FrameCompute.of(device).placeOnFrame(
          'splat sort',
          (GraphicsDevice d) =>
              d.features.has(DeviceFeature.compute) &&
              stages.every((String name) => d.shaders[name] != null),
        );
        expect(
          site?.device,
          device.features.has(DeviceFeature.compute) ? same(device) : isNull,
        );
      } finally {
        device.dispose();
      }
    },
  );
}
