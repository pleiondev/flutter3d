/// Fifty programs nobody wrote, drawn on the wgpu drawing device and on the
/// software rasteriser — `H4`, the native half.
///
///     flutter test test/wgpu_fuzz_test.dart
///
/// The browser suites hold WebGL and WebGPU to the software rasteriser's
/// picture; this holds wgpu to it the same way: the same program, the same
/// seed, and at most [_budget] of the pixels differing by more than eight steps
/// in any channel, where the cross-backend golden tests draw the line. Each
/// program is also drawn beside its metamorphic rewrites on the device, which
/// must draw both alike within the same budget.
///
/// A machine with no adapter declines the test with the reason.
@TestOn('vm')
library;

import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter_test/flutter_test.dart';

/// The share of pixels allowed to differ from the software rasteriser's.
const double _budget = 0.012;

void main() {
  test('fifty programs draw what the software rasteriser draws', () async {
    Future<GraphicsDevice> wgpu({required int width, required int height}) =>
        WgpuDrawing.open(
          request: DeviceRequest(width: width, height: height),
          stages: wgpuEngineStages,
        );
    GraphicsDevice cpu({required int width, required int height}) => CpuDevice(
      width: width,
      height: height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    try {
      await wgpu(width: 32, height: 32);
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter: ${refused.message}');
      return;
    }
    final over = <String>[];
    var worst = 0.0;
    for (var seed = 0; seed < 50; seed++) {
      final difference = await fuzzDifference(
        seed,
        device: wgpu,
        reference: cpu,
      );
      if (difference > worst) worst = difference;
      if (difference > _budget) {
        over.add('seed $seed: ${(difference * 100).toStringAsFixed(1)}%');
      }
    }
    // ignore: avoid_print
    print('wgpu fuzz: worst ${(worst * 100).toStringAsFixed(2)}%');
    expect(over, isEmpty, reason: over.join('\n'));
  });

  test('twenty programs draw what their rewrites draw', () async {
    Future<GraphicsDevice> wgpu({required int width, required int height}) =>
        WgpuDrawing.open(
          request: DeviceRequest(width: width, height: height),
          stages: wgpuEngineStages,
        );
    try {
      await wgpu(width: 32, height: 32);
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter: ${refused.message}');
      return;
    }
    final found = <String>[];
    for (var seed = 0; seed < 20; seed++) {
      for (final finding in await fuzzSeed(seed, wgpu)) {
        found.add('seed $seed: $finding');
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
