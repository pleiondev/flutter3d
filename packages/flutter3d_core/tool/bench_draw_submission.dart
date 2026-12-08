// A tool, not a fixed step: nothing it computes is part of a run a
// replay repeats.
// ignore_for_file: flutter3d_lints/step_prefixes_dart_math, flutter3d_lints/step_reads_no_clock, flutter3d_lints/step_uses_portable_math

// ignore_for_file: avoid_print — a command-line benchmark whose whole output is
// stdout.

/// What a draw costs the renderer on the CPU, and whether multi-draw
/// indirect would buy it back — `F3`, audit 44's `N2`.
///
///     dart run tool/bench_draw_submission.dart
///
/// **The question.** The hardware layer has `PassEncoder.multiDrawIndirect`
/// (and `DeviceFeature.multiDrawIndirect`), and the renderer does not draw
/// through it: every mesh is its own `draw`, after its own uniform blocks
/// and bindings. Multi-draw indirect would fold a run of draws into one
/// call, with the per-draw data in a storage buffer the GPU reads. What it
/// can save is at most what the renderer spends per draw today, so that is
/// the number: microseconds of renderer time per draw, at a few thousand
/// draws, with the identical-draw batching off and on.
///
/// **On the fake device, deliberately.** `FakeBackend` records and does no
/// GPU work, so the time is the engine's own: the render list, the per-draw
/// blocks, the state tracking, the encode. A driver's own per-call cost on
/// Metal or Vulkan comes on top and is what a native capture measures; this
/// is the half the engine controls, and the half an indirect path would
/// have to replace with a GPU-side per-draw table.
///
/// 4 cases: N cubes of one mesh and one material (what batching folds
/// into instanced draws), and N cubes with a material each (what it cannot).
///
/// **What it said, on the Apple M-series machine the rows were built on**
/// (2026-10-25, the VM, median of fifteen frames):
///
///     draws  materials  batching  frame ms  draw calls  us/draw
///      2000  shared     off          16.69        2001     8.35
///      2000  shared     on            0.82           2     0.41
///      2000  one each   on           19.93        2001     9.96
///      8000  shared     on            4.71           2     0.59
///      8000  one each   on           65.02        8001     8.13
///
/// About nine microseconds of engine time per draw. Where the draws share a
/// mesh and a material, `RenderSettings.batchIdenticalDraws` already folds
/// eight thousand into two calls, and multi-draw indirect has nothing left
/// to fold: "thousands of units" is tuning, not a GPU-driven pipeline.
/// Where every draw has a material of its own, nothing folds, and the
/// renderer is over a 60 Hz budget past about fifteen hundred; but there
/// the cost is the per-draw material blocks and bindings, which an
/// indirect draw would have to move into a storage buffer the stages index
/// by draw — the material-as-data change, not a draw-call change. So the
/// number asks for no GPU-driven culling row, and for a batching of draws
/// that differ only in material parameters, as a 1.x candidate.
library;

import 'dart:math';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/testing.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  print('draws  materials  batching  frame ms  draw calls  us/draw');
  for (final count in <int>[500, 2000, 8000]) {
    for (final distinct in <bool>[false, true]) {
      for (final batch in <bool>[false, true]) {
        final (ms, calls) = _measure(count, distinct: distinct, batch: batch);
        print(
          '${count.toString().padLeft(5)}  '
          '${(distinct ? 'one each' : 'shared').padRight(9)}  '
          '${(batch ? 'on' : 'off').padRight(8)}  '
          '${ms.toStringAsFixed(2).padLeft(8)}  '
          '${calls.toString().padLeft(10)}  '
          '${(ms * 1000.0 / count).toStringAsFixed(2).padLeft(7)}',
        );
      }
    }
  }
}

/// The median frame time in milliseconds and the frame's draw calls, for
/// [count] cubes on a grid all in view.
(double, int) _measure(
  int count, {
  required bool distinct,
  required bool batch,
}) {
  final device = FakeBackend();
  final renderer = Renderer.create(device: device);
  final mesh = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3.all(0.5)).build(),
  );
  final shared = RenderMaterial();
  final side = pow(count, 1 / 3).ceil();
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, side * 2.5)
    ..lookAt(Vector3.zero());
  final scene = Scene()..add(camera);
  for (var i = 0; i < count; i++) {
    final x = (i % side) - side / 2;
    final y = ((i ~/ side) % side) - side / 2;
    final z = (i ~/ (side * side)) - side / 2;
    scene.add(
      MeshNode(
        mesh,
        distinct
            ? RenderMaterial(
                baseColor: LinearColor(i / count, 0.5, 1.0 - i / count),
              )
            : shared,
      )..setPosition(x.toDouble(), y.toDouble(), z.toDouble()),
    );
  }
  final settings = RenderSettings(
    shadows: const ShadowSettings(enabled: false),
    bloom: const BloomSettings(enabled: false),
    batchIdenticalDraws: batch,
  );
  FrameResult frame() => renderer.render(
    width: 64,
    height: 64,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: settings,
  );
  // Warm the pipelines, the batches and the JIT.
  for (var i = 0; i < 5; i++) {
    frame();
  }
  final times = <int>[];
  var calls = 0;
  for (var i = 0; i < 15; i++) {
    final watch = Stopwatch()..start();
    calls = frame().drawCalls;
    times.add(watch.elapsedMicroseconds);
  }
  times.sort();
  return (times[times.length ~/ 2] / 1000.0, calls);
}
