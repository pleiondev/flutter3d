@Tags(['golden', 'skip_very_good_optimization'])
library;

/// The looks and data pages: each control changes the picture it says it
/// does, the pick of one copy agrees with the ray and carries its depth, and
/// the edges add their draws to the part they ink.
///
///     flutter test test/pages/looks_and_data_test.dart
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_showcase/pages/environment/grass_and_terrain.dart';
import 'package:flutter3d_showcase/pages/scene/cad_edges_and_clip.dart';
import 'package:flutter3d_showcase/pages/scene/point_clouds_and_lines.dart';
import 'package:flutter3d_showcase/pages/shading/fabric_skin_hair.dart';
import 'package:flutter3d_showcase/pages/view_input/instance_picking.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

/// One frame of [demo] at 320 by 180, with [before] run on it once it is
/// built: its pixels and what the frame reported.
Future<(Uint8List, FrameResult)> _shot<T extends ShowcaseDemo>(
  T demo, [
  void Function(T demo, DemoRun run)? before,
]) async {
  final CpuDevice device = cpuDevice();
  final DemoRun run = await DemoRun.start(device, demo);
  try {
    before?.call(demo, run);
    run.update(1 / 60);
    final FrameResult frame = run.render(320, 180);
    run.demo.verify(run.scene, frame);
    final ByteData pixels = await device.readback(frame.frame);
    return (Uint8List.fromList(pixels.buffer.asUint8List()), frame);
  } finally {
    run.dispose();
  }
}

/// How many pixels differ between two frames by more than a rounding error.
int _differing(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    final int delta =
        (a[i] - b[i]).abs() +
        (a[i + 1] - b[i + 1]).abs() +
        (a[i + 2] - b[i + 2]).abs();
    if (delta > 12) count++;
  }
  return count;
}

/// The control labelled [label] among those [run]'s page offers.
T _control<T extends DemoControl>(DemoRun run, String label) =>
    run.demo
            .controls(run.context)
            .firstWhere((DemoControl c) => c.label == label)
        as T;

void main() {
  test('the wax slider thins the wax, and the full layered model draws '
      'what the lighter one leaves out', () async {
    // Mutation: write the thickness into a name the subsurface block does
    // not have, or leave the lacquer on `pbrLayered` both ways, and the two
    // frames come back the same.
    final (Uint8List thin, _) = await _shot(
      FabricSkinHairDemo(),
      (FabricSkinHairDemo d, DemoRun run) =>
          _control<SliderControl>(run, 'Wax thickness').onChanged(0.0),
    );
    final (Uint8List thick, _) = await _shot(
      FabricSkinHairDemo(),
      (FabricSkinHairDemo d, DemoRun run) =>
          _control<SliderControl>(run, 'Wax thickness').onChanged(1.0),
    );
    expect(_differing(thin, thick), greaterThan(50));

    final (Uint8List full, _) = await _shot(FabricSkinHairDemo());
    final (Uint8List lighter, _) = await _shot(
      FabricSkinHairDemo(),
      (FabricSkinHairDemo d, DemoRun run) =>
          _control<ToggleControl>(run, 'Every layer texture').onChanged(false),
    );
    expect(_differing(full, lighter), greaterThan(50));
  });

  test('the snow line moves the snow down the hill', () async {
    // Mutation: write the snow line into `rule1`, the rock's rule, and the
    // crown keeps the colour it had.
    final (Uint8List high, _) = await _shot(
      GrassAndTerrainDemo(),
      (GrassAndTerrainDemo d, DemoRun run) =>
          _control<SliderControl>(run, 'Snow line').onChanged(5.0),
    );
    final (Uint8List low, _) = await _shot(
      GrassAndTerrainDemo(),
      (GrassAndTerrainDemo d, DemoRun run) =>
          _control<SliderControl>(run, 'Snow line').onChanged(1.0),
    );
    expect(_differing(high, low), greaterThan(100));
  });

  test('the pick names the copy the ray named, with its depth and the '
      'point it landed on', () async {
    final CpuDevice device = cpuDevice();
    final InstancePickingDemo demo = InstancePickingDemo();
    final DemoRun run = await DemoRun.start(device, demo);
    try {
      run.update(1 / 60);
      final FrameResult frame = run.render(320, 180);
      demo.verify(run.scene, frame);
      // The software device answers when the frame that drew the ids
      // returns. Mutation: draw a batch as one id, as before rc.3, and the
      // pick answers with no copy.
      final PickResult? picked = await demo.pending;
      expect(picked, isNotNull);
      expect(picked!.instanceIndex, demo.hostHit!.instanceIndex);
      expect(picked.depth, isNotNull);
      expect(
        picked.point!.distanceTo(demo.hostHit!.point),
        lessThan(0.05),
        reason: 'the pick and the ray landed on the same block face',
      );
      expect(demo.selected!.index, picked.instanceIndex);
    } finally {
      run.dispose();
    }
  });

  test('the edges ink the part with draws of their own, and the cut lets '
      'the ray through to the shaft', () async {
    // Mutation: leave `edges` out of the page's settings, and the frame has
    // the same draws and pixels either way.
    final (Uint8List inked, FrameResult withEdges) = await _shot(
      CadEdgesAndClipDemo(),
    );
    final (Uint8List plain, FrameResult without) = await _shot(
      CadEdgesAndClipDemo(),
      (CadEdgesAndClipDemo d, _) => d.edges = false,
    );
    expect(withEdges.drawCalls, greaterThan(without.drawCalls));
    expect(_differing(inked, plain), greaterThan(50));

    // Uncut, the same ray stops at the housing (the page's own check reads
    // which part it should be).
    final CadEdgesAndClipDemo whole = CadEdgesAndClipDemo();
    await _shot(whole, (CadEdgesAndClipDemo d, _) => d.cut = false);
    expect(whole.throughCut?.node?.name, 'housing');
  });

  test(
    'the slider draws a window of the octree boxes from one buffer',
    () async {
      // Mutation: ignore the slider and draw every box, and the two frames
      // match.
      final (Uint8List root, _) = await _shot(
        PointCloudsAndLinesDemo(),
        (PointCloudsAndLinesDemo d, _) => d.cellsShown = 0.0,
      );
      final (Uint8List every, _) = await _shot(PointCloudsAndLinesDemo());
      expect(_differing(root, every), greaterThan(20));
    },
  );
}
