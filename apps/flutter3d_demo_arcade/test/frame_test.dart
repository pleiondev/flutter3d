/// The yard, drawn — not the simulation, the picture. Follows
/// `site/content/reference/testing.md`'s own "And draw one frame anyway"
/// pattern: a bare `Scene`/`Renderer` on a CPU device, no widget tree and no
/// `GameWidget`. See `apps/flutter3d_demo_arcade/lib/main.dart`'s own doc
/// comment for why mounting the real `Flutter3dFlameWidget` is not what this
/// file tries to do.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_arcade/src/arcade_game.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameQuality, QualityPreset;
import 'package:flutter_test/flutter_test.dart';

/// The same top-down camera `ArcadeScreen` builds, standing alone so this
/// file does not need a widget tree to get one.
CameraNode _topDownCamera() =>
    CameraNode(projection: const OrthographicProjection(height: 22.0))
      ..setPosition(0.0, cameraHeight, 0.0)
      ..setLocalForward(Vector3(0.0, -1.0, 0.0), up: Vector3(0.0, 0.0, -1.0));

void main() {
  test('a frame renders', () {
    final it = cpuTestDevice(width: 320, height: 180);
    final renderer = Renderer.create(
      device: it.device,
      fallbackAlbedo: it.albedo,
      fallbackNormal: it.normal,
    );

    final game = ArcadeGame();
    final scene = Scene();
    game.spawnWorld(it.device, scene);
    scene.add(_topDownCamera());

    final frame = renderer.render(
      width: 320,
      height: 180,
      scene: scene,
      views: <CameraView>[CameraView(camera: scene.cameras.first)],
      settings: arcadeRenderSettings,
    );

    expect(frame.drawCalls, greaterThan(0));
  });

  test('the yard\'s edges are smoothed, and nothing else is touched', () async {
    Future<Uint8List> draw(RenderSettings settings) async {
      final it = cpuTestDevice(width: 320, height: 180);
      final renderer = Renderer.create(
        device: it.device,
        fallbackAlbedo: it.albedo,
        fallbackNormal: it.normal,
      );
      final scene = Scene();
      ArcadeGame().spawnWorld(it.device, scene);
      scene.add(_topDownCamera());
      final result = renderer.render(
        width: 320,
        height: 180,
        scene: scene,
        views: <CameraView>[CameraView(camera: scene.cameras.first)],
        settings: settings,
      );
      // The edge pass is what this frame said it ran.
      expect(result.antiAliasing.fxaa, settings.antiAlias.enabled);
      return (await it.device.readback(result.frame)).buffer.asUint8List();
    }

    final hard = await draw(
      arcadeRenderSettings.copyWith(antiAlias: const AntiAliasSettings()),
    );
    // Mutation: drop `antiAlias` from `arcadeRenderSettings` and the frame
    // the game draws is the hard one, pixel for pixel.
    final smoothed = await draw(arcadeRenderSettings);
    var moved = 0;
    for (var i = 0; i < hard.length; i += 4) {
      if (hard[i] != smoothed[i] ||
          hard[i + 1] != smoothed[i + 1] ||
          hard[i + 2] != smoothed[i + 2]) {
        moved++;
      }
    }
    expect(moved, greaterThan(0), reason: 'an edge was smoothed');
    // SMAA leaves the inside of a surface alone: what moved is the
    // outlines, a small share of the frame.
    expect(moved, lessThan(320 * 180 ~/ 5), reason: 'only the edges');
  });

  test('the ground and the ship are both actually drawn', () async {
    // The cheapest guard against "the scene built but everything is at the
    // origin, invisible, or the wrong colour" — a coloured yard floor plus a
    // ship reads as more than one flat brightness across the frame.
    final it = cpuTestDevice(width: 320, height: 180);
    final renderer = Renderer.create(
      device: it.device,
      fallbackAlbedo: it.albedo,
      fallbackNormal: it.normal,
    );

    final game = ArcadeGame();
    final scene = Scene();
    game.spawnWorld(it.device, scene);
    scene.add(_topDownCamera());

    final result = renderer.render(
      width: 320,
      height: 180,
      scene: scene,
      views: <CameraView>[CameraView(camera: scene.cameras.first)],
      settings: arcadeRenderSettings,
    );
    final pixels = await it.device.readback(result.frame);

    final rgba = pixels.buffer.asUint8List();
    var low = 255;
    var high = 0;
    for (var i = 0; i < rgba.length; i += 4) {
      final brightness = rgba[i] + rgba[i + 1] + rgba[i + 2];
      if (brightness < low) low = brightness;
      if (brightness > high) high = brightness;
    }

    expect(
      high - low,
      greaterThan(20),
      reason: 'every pixel of the frame is the same brightness',
    );
  });

  test('auto shrinks the picture on the first slow frames, with no effect '
      'to give up first', () {
    final quality = GameQuality(
      preset: QualityPreset.auto,
      table: arcadeQualityTable,
    );
    final full = quality.adaptive.row.setting;
    var frames = 0;
    while (quality.adaptive.row.setting == full && frames < 200) {
      quality.adaptive.recordFrame(66000, thermalPressure: 0.9);
      frames++;
    }
    // Mutation: the standard table, and the row waits while effects the
    // yard never draws are given up one by one.
    expect(quality.adaptive.row.setting, isNot(full));
    expect(quality.effectsShed, isEmpty);
  });
}
