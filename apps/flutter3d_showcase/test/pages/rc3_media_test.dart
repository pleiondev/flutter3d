@Tags(['golden', 'skip_very_good_optimization'])
library;

/// The rc.3 pages on media, text, effects and the platform make the claims
/// their guides do: the ridged plate holds still with specular
/// anti-aliasing on.
///
///     flutter test test/pages/rc3_media_test.dart

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_showcase/pages/shading/specular_aa.dart';
import 'package:flutter3d_showcase/src/catalog/catalog.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

/// Frames of [demo] at 320 by 180 after [steps], one picture a step, as
/// RGBA bytes; each step changes the page before its frame is drawn.
Future<List<Uint8List>> _frames(
  ShowcaseDemo demo,
  List<void Function()> steps,
) async {
  final CpuDevice device = cpuDevice();
  final DemoRun run = await DemoRun.start(device, demo);
  try {
    final List<Uint8List> out = <Uint8List>[];
    for (final void Function() step in steps) {
      step();
      run.update(1 / 60);
      final FrameResult frame = run.render(320, 180);
      run.demo.verify(run.scene, frame);
      final ByteData pixels = await device.readback(frame.frame);
      out.add(Uint8List.fromList(pixels.buffer.asUint8List()));
    }
    return out;
  } finally {
    run.dispose();
  }
}

/// How much each pixel's light moves across [frames], over the mean light.
double _shimmer(List<Uint8List> frames) {
  var spread = 0.0;
  var light = 0.0;
  for (var p = 0; p < frames.first.length; p += 4) {
    final List<double> values = <double>[
      for (final Uint8List f in frames)
        f[p] * 0.2126 + f[p + 1] * 0.7152 + f[p + 2] * 0.0722,
    ];
    final double mean = values.reduce((a, b) => a + b) / values.length;
    var variance = 0.0;
    for (final double v in values) {
      variance += (v - mean) * (v - mean);
    }
    spread += math.sqrt(variance / values.length);
    light += mean;
  }
  return spread / math.max(light, 1e-9);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every page of this set is tagged rc.3', () {
    // Mutation: tag one of them with an older version. The home page's
    // "new in rc.3" list would then leave it out.
    for (final String id in <String>['specular-aa']) {
      expect(
        kCatalog.firstWhere((f) => f.id == id).since,
        '1.0.0-rc.3',
        reason: id,
      );
    }
  });

  group('specular-aa', () {
    Future<double> shimmer({required bool antiAliased}) async {
      final SpecularAaDemo demo = SpecularAaDemo()
        ..antiAliased = antiAliased
        ..sliding = false;
      // Four frames a quarter of a pixel apart: about 1/170 m a pixel here.
      const double pixel = 1.0 / 170.0;
      return _shimmer(
        await _frames(demo, <void Function()>[
          for (var k = 0; k < 4; k++) () => demo.shift = pixel * 0.25 * k,
        ]),
      );
    }

    test('the sliding ridges shimmer far less with it on', () async {
      // Mutation: drop `specularAntiAliasing: antiAliased` from the page's
      // settings, or have the switch write nothing. Both shimmer the same.
      final double off = await shimmer(antiAliased: false);
      final double on = await shimmer(antiAliased: true);
      expect(off, greaterThan(0.0));
      expect(on, lessThan(off * 0.7), reason: 'off $off, on $on');
    });
  });
}
