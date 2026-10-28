/// The XR and studio pages: the phone's own AR viewer, WebXR's hit test,
/// the studio's float environment, shadow catcher and backdrop, and the
/// rooms' area lights, fog volume and blended probes.
///
///     flutter test test/pages/xr_and_studio_test.dart
@Tags(['golden', 'skip_very_good_optimization'])
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_showcase/pages/environment/room_lighting.dart';
import 'package:flutter3d_showcase/pages/environment/studio_lighting.dart';
import 'package:flutter3d_showcase/pages/sim_audio_xr/ar_handoff.dart';
import 'package:flutter3d_showcase/pages/sim_audio_xr/webxr.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

/// [frames] frames of [demo] at 320 by 180 on the software device, its own
/// claim checked on the last; the last frame's RGBA bytes and the renderer's
/// memory labels.
Future<(Uint8List, List<String>)> _run(
  ShowcaseDemo demo, {
  int frames = 1,
}) async {
  final CpuDevice device = cpuDevice();
  final DemoRun run = await DemoRun.start(device, demo);
  try {
    late FrameResult frame;
    for (var i = 0; i < frames; i++) {
      run.update(1 / 60);
      frame = run.render(320, 180);
    }
    demo.verify(run.scene, frame);
    final ByteData pixels = await device.readback(frame.frame);
    final List<String> memory = <String>[
      for (final MemoryEntry e in run.context.renderer.memoryReport().entries)
        e.label,
    ];
    return (Uint8List.fromList(pixels.buffer.asUint8List()), memory);
  } finally {
    run.dispose();
  }
}

/// The brightness, r + g + b, of the pixel at [x], [y].
int _sum(Uint8List frame, int x, int y) {
  final int at = (y * 320 + x) * 4;
  return frame[at] + frame[at + 1] + frame[at + 2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ar-handoff', () {
    test('draws and keeps its claim on every platform choice', () async {
      // Mutation: hand an Android browser `sceneViewerUrl` instead of
      // `sceneViewerIntent`, and the claim's intent check throws.
      for (var i = 0; i < 4; i++) {
        await _run(ArHandoffDemo()..placeChoice = i);
      }
    });

    test('a press hands the launcher the route and the title', () async {
      // Mutation: build the launch without `route` from `routeFor` (always
      // Scene Viewer), and the iPhone's launch names the wrong viewer.
      final ArHandoffDemo demo = ArHandoffDemo()..placeChoice = 0;
      final DemoRun run = await DemoRun.start(cpuDevice(), demo);
      try {
        final List<DemoControl> controls = demo.controls(run.context);
        (controls[1] as ToggleControl).onChanged(true);
        await Future<void>.delayed(Duration.zero);
        expect(demo.launches, hasLength(1));
        expect(demo.launches.single.route.name, 'quickLook');
        expect(demo.launches.single.title, 'Desk lamp');
        expect(demo.launches.single.uri.path, endsWith('.usdz'));
      } finally {
        run.dispose();
      }
    });
  });

  group('webxr', () {
    test('the reticle follows the aim along the floor', () async {
      // Mutation: cast the ray straight ahead (no tilt) and it never meets
      // the floor; the claim finds no hit and throws.
      await _run(WebXrDemo()..aimDegrees = 30.0, frames: 2);
      await _run(WebXrDemo()..aimDegrees = 60.0, frames: 2);
    });
  });

  group('studio-lighting', () {
    test('the catcher shows the shadow and nothing else', () async {
      // The ball's shadow falls to its lower left on the floor, and the
      // paper a few pixels further left is out of it. At full strength the
      // shadowed point is far darker; at nought it is the paper again.
      //
      // Mutation: give the floor `LightingModel.pbr` and an opaque mode,
      // and the floor draws a grey of its own over the backdrop: the
      // nought-strength frame no longer equals the paper.
      final (Uint8List dark, _) = await _run(StudioLightingDemo());
      final (Uint8List none, _) = await _run(
        StudioLightingDemo()..shadowOpacity = 0.0,
      );
      expect(_sum(dark, 116, 101), lessThan(_sum(none, 116, 101) - 150));
      expect((_sum(none, 116, 101) - _sum(none, 110, 101)).abs(), lessThan(40));
    });

    test('the backdrop stands in the sky\'s place', () async {
      // Mutation: drop `backdrop:` from the sky, and the corner shows the
      // studio's dim grey instead of the paper.
      final (Uint8List paper, _) = await _run(StudioLightingDemo());
      final (Uint8List studio, _) = await _run(
        StudioLightingDemo()..backdrop = false,
      );
      expect(_sum(paper, 160, 20), greaterThan(_sum(studio, 160, 20) + 100));
    });
  });

  group('room-lighting', () {
    test('the ball in the doorway reads both rooms mixed', () async {
      // Mutation: give the probes boxes without `blendDistance`, and the
      // ball takes one probe whole; no blend cube is made.
      final (_, List<String> doorway) = await _run(
        RoomLightingDemo(),
        frames: 2,
      );
      // Just past the doorway the right room leads and the left room has a
      // share; the walls on the doorway's line mix the other way round.
      const String ball = 'probe right room blend left room';
      expect(doorway.where((String l) => l.startsWith(ball)), isNotEmpty);
      final (_, List<String> left) = await _run(
        RoomLightingDemo()..ballX = -3.0,
        frames: 2,
      );
      expect(left.where((String l) => l.startsWith(ball)), isEmpty);
    });

    test('every ceiling shape draws and casts', () async {
      // Mutation: leave `castsShadow` false on the softbox, and no cube
      // shadow pass runs; the claim throws.
      for (var i = 0; i < 3; i++) {
        await _run(RoomLightingDemo()..shapeChoice = i);
      }
    });
  });
}
