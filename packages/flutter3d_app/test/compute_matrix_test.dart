/// The conformance kernels on every place a native frame's compute lands,
/// and the diagnostics saying which — since 1.0.0-rc.4.
///
///     flutter test test/compute_matrix_test.dart
///     flutter test --enable-impeller --enable-flutter-gpu \
///         test/compute_matrix_test.dart
///
/// The first run opens the software rasteriser (its own compute), and the
/// wgpu drawing device (its own), and stands a device without compute in
/// for Impeller on a Flutter stable on each platform's registry: the wgpu
/// sidecar on the desktops, the CPU on Android and iOS. The second opens
/// Impeller itself where its bundle is in the test's assets; without
/// either it skips saying why. In each, every other executor the frame has
/// runs the kernels too, so one run holds the device, the sidecar and the
/// CPU to the same bytes. A machine with no wgpu adapter computes on the
/// CPU, and the test then holds the diagnostics to saying so.
@TestOn('vm')
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter3d_app/src/backend_native.dart'
    show platformDevices, platformDevicesOn;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart' show WgpuSidecar;
import 'package:flutter_test/flutter_test.dart';

import 'compute_matrix.dart';

/// The desktop this test runs on, where the sidecar is registered.
final bool _desktop =
    Platform.isMacOS || Platform.isWindows || Platform.isLinux;

/// Why the wgpu sidecar will not start on this machine, or null when it
/// does: asked once, the device closed again.
final Future<String?> _sidecarRefusedHere = () async {
  try {
    (await WgpuSidecar.open()).dispose();
    return null;
  } on DeviceUnavailableException catch (refused) {
    return refused.message;
  }
}();

/// The sidecar where it started beside [choice]'s device, else the CPU,
/// with the refusal in the diagnostics.
ComputePlacement _sidecarOrCpu(BackendChoice? choice) {
  final refused = choice?.computePassedOver.where(
    (BackendPassedOver p) => p.placement == ComputePlacement.sidecar,
  );
  if (refused == null || refused.isEmpty) return ComputePlacement.sidecar;
  // ignore: avoid_print
  print('no wgpu sidecar here, so the CPU: ${refused.first.reason}');
  expect(choice!.describe(), contains('the wgpu sidecar'));
  return ComputePlacement.cpu;
}

void main() {
  // Impeller's bundle is an asset, and `rootBundle` answers only under a
  // binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the software rasteriser computes on itself', () async {
    // Mutation: take `DeviceFeature.compute` out of the rasteriser's
    // features, and the kernels go to the sidecar or the CPU executor.
    await holdBackend(
      platformDevices(),
      BackendId.cpu,
      (_, _) => ComputePlacement.device,
    );
  });

  test('the wgpu drawing device computes on itself', () async {
    // Linux's registry, which adds the wgpu drawing device; on a Mac it
    // opens on Metal, on Windows on Direct3D 12.
    await holdBackend(
      platformDevicesOn(TargetPlatform.linux),
      BackendId.wgpu,
      (_, _) => ComputePlacement.device,
    );
  });

  test('Impeller computes on the sidecar on a desktop, else the CPU', () async {
    // Where Impeller opens (`--enable-impeller` and its bundle in the
    // assets). A Flutter beta with `impellerCompute` computes on Impeller,
    // but refuses a bundle of kernels loaded at run time, so these land
    // beside it all the same. Mutation: drop `registerWgpuSidecar` from
    // `platformDevicesOn`, and a Mac computes them on the CPU.
    await holdBackend(
      platformDevices(),
      BackendId.impeller,
      (_, BackendChoice choice) =>
          _desktop ? _sidecarOrCpu(choice) : ComputePlacement.cpu,
    );
  });

  group('a device without compute, as Impeller on Flutter stable', () {
    // Every platform's registry, from this machine: the rule and the
    // devices are real, the drawing device a stand-in. Written out rather
    // than read from `wgpuComputesOn`. Mutation: register the sidecar on
    // Android or iOS, or not on a desktop, and that platform fails.
    const desktops = <TargetPlatform>{
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    };
    for (final platform in TargetPlatform.values) {
      test('on ${platform.name}', () async {
        final sidecarRefused = await _sidecarRefusedHere;
        final expected = !desktops.contains(platform)
            ? ComputePlacement.cpu
            : sidecarRefused == null
            ? ComputePlacement.sidecar
            : ComputePlacement.cpu;
        final registry = platformDevicesOn(platform);
        final device = FakeBackend(maxColorAttachments: 4);
        addTearDown(device.dispose);
        registry.adopt(device);
        await placeAndRun(device, expected);
      });
    }
  });
}
