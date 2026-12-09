/// The GPU splat sort on Impeller held to the CPU's, splat for splat —
/// 1.0.0-rc.4, `H11` on the backend that draws natively.
///
///     flutter test --enable-impeller --enable-flutter-gpu \
///         test/impeller_splat_sort_test.dart
///
/// on a Flutter whose flutter_gpu has the compute pass (flutter/flutter#193805,
/// Flutter beta from 3.51), with `impellerCompute: true` under
/// `hooks: user_defines: flutter3d_impeller:` in the workspace's pubspec.
/// The same claim as `flutter3d_webgpu`'s `splat_sort_gpu_test.dart`, and the
/// same cloud: equality with the CPU's stable sort, ties included. Where the
/// device does not compute the cloud is sorted on the CPU, which this checks
/// instead: the sort is not placed, and the device says why.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';
import 'package:flutter_test/flutter_test.dart';

/// The device, or null with the test skipped where the tester runs no
/// Impeller.
Future<GpuRenderBackend?> _open() async {
  try {
    return await GpuRenderBackend.open(width: 64, height: 64);
  } on Object catch (error) {
    markTestSkipped(
      'no flutter_gpu context here (run with --enable-impeller '
      '--enable-flutter-gpu): $error',
    );
    return null;
  }
}

/// [count] splats in a box around the origin, a fifth of them copies of
/// earlier ones — the same distance from any eye, so a tie whatever the
/// quantisation — and half-transparent in a colour that depends on the
/// index, so an order shows in a picture.
SplatCloud _cloud(int count, {double extent = 2.0, double size = 0.05}) {
  final random = math.Random(11);
  final centers = Float32List(count * 3);
  for (var i = 0; i < count; i++) {
    final copy = i % 5 == 4 && i > 0;
    for (var k = 0; k < 3; k++) {
      centers[i * 3 + k] = copy
          ? centers[(i ~/ 2) * 3 + k]
          : (random.nextDouble() * 2.0 - 1.0) * extent;
    }
  }
  return SplatCloud(
    centers: centers,
    colors: Float32List.fromList(<double>[
      for (var i = 0; i < count; i++) ...<double>[
        (i % 3) / 2.0,
        ((i ~/ 3) % 3) / 2.0,
        ((i ~/ 9) % 3) / 2.0,
        0.5,
      ],
    ]),
    scales: Float32List.fromList(<double>[
      for (var i = 0; i < count; i++) ...<double>[size, size, size],
    ]),
    rotations: Float32List.fromList(<double>[
      for (var i = 0; i < count; i++) ...<double>[0.0, 0.0, 0.0, 1.0],
    ]),
  );
}

/// The GPU sort's index buffer, read back, against the CPU's order.
Future<void> _expectSameOrder(
  GraphicsDevice device,
  SplatCloud cloud,
  Vector3 eye,
) async {
  final reference = SplatSorter()..sort(cloud, eye);
  final keys = SplatSorter()..quantize(cloud, eye);
  final gpu = SplatGpuSort.place(device, readable: true)!
    ..sort(keys.keys, cloud.count, frameIndex: 0);
  final indices = await gpu.readIndices();
  gpu.dispose();
  expect(indices.length, cloud.count * 6);
  for (var n = 0; n < cloud.count; n++) {
    final want = reference.order[n];
    for (var k = 0; k < 6; k++) {
      final got = indices[n * 6 + k];
      if (got != want * 6 + k) {
        fail(
          'place $n holds index $got where ${want * 6 + k} belongs '
          '(splat $want; the GPU put splat ${got ~/ 6} there)',
        );
      }
    }
  }
}

void main() {
  // The bundle is an asset, and `rootBundle` answers only under a binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a hundred thousand splats come out in the CPU\'s order, ties and all',
    () async {
      // Mutation: leave the GPU read of a buffer a compute pass bound, and
      // every index read back is the zero the host copy holds.
      final device = await _open();
      if (device == null) return;
      try {
        if (!device.features.has(DeviceFeature.compute)) {
          expect(SplatGpuSort.place(device), isNull);
          markTestSkipped(
            'this device does not compute; the cloud sorts on the CPU',
          );
          return;
        }
        expect(SplatGpuSort.availableOn(device), isTrue);
        final cloud = _cloud(100003);
        await _expectSameOrder(device, cloud, Vector3(0.3, 4.0, 7.0));
        await _expectSameOrder(device, cloud, Vector3(0.1, -0.2, 0.05));
        await _expectSameOrder(device, _cloud(1), Vector3(0.0, 0.0, 5.0));
        await _expectSameOrder(device, _cloud(255), Vector3(0.0, 0.0, 5.0));
      } finally {
        device.dispose();
      }
    },
  );
}
