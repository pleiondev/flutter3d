@Tags(['golden', 'skip_very_good_optimization'])
library;

/// The rc.3 pages on media, text, effects and the platform make the claims
/// their guides do: the ridged plate holds still with specular
/// anti-aliasing on.
///
///     flutter test test/pages/rc3_media_test.dart

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_showcase/pages/backends/backend_wgpu.dart';
import 'package:flutter3d_showcase/pages/post/effect_history.dart';
import 'package:flutter3d_showcase/pages/post/shockwave.dart';
import 'package:flutter3d_showcase/pages/scene/video_on_surface.dart';
import 'package:flutter3d_showcase/pages/shading/specular_aa.dart';
import 'package:flutter3d_showcase/pages/widgets_misc/many_viewers.dart';
import 'package:flutter3d_showcase/src/catalog/catalog.dart';
import 'package:flutter3d_showcase/src/catalog/feature.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter3d_showcase/src/demo/demo_stage.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

/// The pages this file speaks for.
const List<String> _pages = <String>[
  'specular-aa',
  'video-on-surface',
  'text-and-billboards',
  'effect-history',
  'shockwave',
  'backend-wgpu',
  'many-viewers',
];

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

/// Opens [demo]'s page in the app's stage on a software device that
/// compiles the material language, as `openDevice` opens one, and lets it
/// draw [frames] frames.
Future<void> _visit(
  WidgetTester tester,
  ShowcaseDemo demo, {
  int frames = 8,
}) async {
  tester.view.physicalSize = const Size(560, 260);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final ValueNotifier<List<String>> declined = ValueNotifier<List<String>>(
    const <String>[],
  );
  addTearDown(declined.dispose);
  await tester.pumpWidget(
    DeviceScope(
      holder: DeviceHolder(
        open: () async => CpuDevice(
          width: 320,
          height: 180,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
          materialCompiler: materialLanguageCompiler,
        ),
      ),
      child: MaterialApp(
        home: Scaffold(
          body: DemoStage(build: () => demo, declined: declined),
        ),
      ),
    ),
  );
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The mean difference between neighbouring pixels across the middle of
/// [frame]: high for noise, low for a smooth picture.
double _grain(Uint8List frame) {
  var sum = 0.0;
  var count = 0;
  for (var y = 50; y < 130; y++) {
    for (var x = 100; x < 220; x++) {
      final int a = (y * 320 + x) * 4;
      for (var c = 0; c < 3; c++) {
        sum += (frame[a + c] - frame[a + 4 + c]).abs();
      }
      count++;
    }
  }
  return sum / count;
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

  for (final String id in _pages) {
    test('$id is tagged rc.3, draws a frame and keeps its claim', () async {
      // Mutation: tag the page with an older version, and the home page's
      // "new in rc.3" list leaves it out; or let its verify throw.
      final Feature feature = kCatalog.firstWhere((f) => f.id == id);
      expect(feature.since, '1.0.0-rc.3');
      final PageFrame page = await renderPage(feature);
      expect(page.litPixels, greaterThan(0));
    });
  }

  group('video-on-surface', () {
    /// The mean brightness of the left half of [frame].
    double leftLight(Uint8List frame) {
      var sum = 0.0;
      for (var y = 0; y < 180; y++) {
        for (var x = 0; x < 160; x++) {
          final int at = (y * 320 + x) * 4;
          sum += frame[at] + frame[at + 1] + frame[at + 2];
        }
      }
      return sum / (160 * 180);
    }

    test('the same bytes declared linear come out brighter', () async {
      // Mutation: make both left textures sRGB, or leave the material on
      // the first texture whatever the choice. The two halves then match.
      final VideoOnSurfaceDemo demo = VideoOnSurfaceDemo()..playing = false;
      final List<Uint8List> frames = await _frames(demo, <void Function()>[
        () => demo.space = 0,
        () => demo.space = 1,
      ]);
      expect(leftLight(frames[1]), greaterThan(leftLight(frames[0]) * 1.15));
    });

    test('the camera\'s NV12 frames show the picture the RGBA ones do', () {
      // Mutation: write the chroma pairs V first (NV21) while the frame says
      // NV12, or read them by BT.601. Yellow bars turn cyan, or every bar
      // shifts hue, and no offset lines the screens up.
      return _frames(VideoOnSurfaceDemo()..playing = false, <void Function()>[
        () {},
      ]).then((List<Uint8List> frames) {
        final Uint8List f = frames.single;
        var best = double.infinity;
        for (var dx = 60; dx < 260; dx++) {
          var diff = 0.0;
          var count = 0;
          for (var y = 40; y < 140; y += 2) {
            for (var x = 0; x + dx < 320 && x < 160; x++) {
              final int a = (y * 320 + x) * 4;
              final int b = (y * 320 + x + dx) * 4;
              // Only where the left screen is: brighter than the backdrop.
              if (f[a] + f[a + 1] + f[a + 2] < 60) continue;
              diff +=
                  (f[a] - f[b]).abs() +
                  (f[a + 1] - f[b + 1]).abs() +
                  (f[a + 2] - f[b + 2]).abs();
              count++;
            }
          }
          if (count > 500) best = math.min(best, diff / count);
        }
        // About 25 of 765 when they agree (the chroma is sampled at half
        // size, so bar edges differ); over 200 with the pairs swapped.
        expect(best, lessThan(60.0));
      });
    });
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

  group('effect-history', () {
    test('noise settles once each frame blends into the last', () async {
      // Mutation: build the effect without `history: true`. Nothing is bound
      // as the history and the stage draws no picture (white on the
      // software device), which the brightness check catches; or leave the
      // weight at nought, and the grain stays.
      Future<(double, double)> grainAndLight({required bool on}) async {
        final EffectHistoryDemo demo = EffectHistoryDemo()..accumulate = on;
        final List<Uint8List> frames = await _frames(demo, <void Function()>[
          for (var i = 0; i < 12; i++) () {},
        ]);
        final Uint8List last = frames.last;
        var light = 0.0;
        for (var i = 0; i < last.length; i += 4) {
          light += last[i] + last[i + 1] + last[i + 2];
        }
        return (_grain(last), light / (last.length / 4));
      }

      final (double grainOff, double lightOff) = await grainAndLight(
        on: false,
      );
      final (double grainOn, double lightOn) = await grainAndLight(on: true);
      expect(grainOn, lessThan(grainOff * 0.7), reason: '$grainOff, $grainOn');
      expect((lightOn - lightOff).abs(), lessThan(lightOff * 0.15));
    });

    test('a frame with the blend reports the pass and a history', () async {
      // Mutation: leave the node off the renderer. The pass is missing.
      final EffectHistoryDemo demo = EffectHistoryDemo();
      await _frames(demo, <void Function()>[() {}, () {}, () {}]);
      expect(demo.effect.historyFrames, 3);
    });
  });

  group('shockwave', () {
    testWidgets('the view runs the shockwave step while a ring is out', (
      tester,
    ) async {
      // Mutation: leave the addon out of the view's plugins, or never spawn.
      // No frame the view draws has the step in it.
      final ShockwaveDemo demo = ShockwaveDemo();
      await _visit(tester, demo);
      expect(find.byType(Flutter3dView), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(demo.framesWithRings, greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('many-viewers', () {
    testWidgets('six cards draw on the one device the scope shares', (
      tester,
    ) async {
      // Mutation: give each card's view a `DeviceSettings` of its own, or
      // drop the scope. The cards then open devices of their own (or fail
      // to start), and the set of devices is not the one the stage lent.
      final ManyViewersDemo demo = ManyViewersDemo();
      await _visit(tester, demo, frames: 6);
      expect(tester.takeException(), isNull);
      expect(find.byType(Flutter3dView), findsNWidgets(ManyViewersDemo.cards));
      expect(demo.devicesSeen, hasLength(1));
      expect(demo.framesDrawn.every((int n) => n > 0), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('backend-wgpu', () {
    testWidgets('the panel names the order this platform tries', (
      tester,
    ) async {
      // Mutation: build the panel from a fixed sentence instead of the
      // registry; the list of backends is then missing.
      await _visit(tester, BackendWgpuDemo(), frames: 2);
      final String order = BackendWgpuDemo.tried().join(' > ');
      expect(find.textContaining(order), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
