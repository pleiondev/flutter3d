/// A level of detail picked through the lens the frame is drawn with: an
/// orthographic camera at a pixel size, and a window cut from one.
///
///     dart test test/engine/lod_drawn_lens_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// A unit cube twice over, the coarser level taking over below a tenth of
/// the view's height.
LodGroup _group() {
  final mesh = DeviceMesh.upload(FakeBackend(), CuboidShape().build());
  return LodGroup(
    crossFade: 0.0,
    levels: <LodLevel>[
      LodLevel(node: MeshNode(mesh, RenderMaterial()), maxScreenFraction: 1),
      LodLevel(node: MeshNode(mesh, RenderMaterial()), maxScreenFraction: 0.1),
    ],
  );
}

void main() {
  test('a pixel-size camera measures the view it draws, not its box', () {
    final group = _group();
    // The fallback box is two units tall, and a unit cube fills most of it;
    // drawn at 32 pixels a unit into 960 rows the view is 30 units tall.
    final camera = CameraNode(
      projection: const OrthographicProjection.pixelPerfect(
        pixelsPerUnit: 32.0,
      ),
    )..setPosition(0.0, 0.0, 5.0);
    expect(group.select(camera), 0);

    camera.drawnAt(1280, 960);
    expect(group.screenFraction(camera), closeTo(math.sqrt(3.0) / 30.0, 1e-9));
    expect(group.select(camera), 1);
    expect(
      group.pixelsPerUnit(camera, viewportHeight: 960.0),
      closeTo(32.0, 1e-9),
    );
  });

  test('a window cut from a pixel-size camera sees the whole frame', () {
    final group = _group();
    // The top-left quarter of a 1280 × 960 frame, drawn into 640 × 480.
    final camera = CameraNode(
      projection: const CropProjection(
        OrthographicProjection.pixelPerfect(pixelsPerUnit: 32.0),
        frameAspect: 4.0 / 3.0,
        left: 0.0,
        top: 0.0,
        right: 0.5,
        bottom: 0.5,
      ),
    )..setPosition(0.0, 0.0, 5.0);
    camera.drawnAt(640, 480);

    final drawn = camera.drawnProjection;
    expect(drawn, isA<CropProjection>());
    final base = (drawn as CropProjection).base as OrthographicProjection;
    expect(
      base.viewHeightFor(const ProjectionRequest(aspect: 4.0 / 3.0)),
      closeTo(30.0, 1e-9),
    );
    expect(group.select(camera), 1);
    // The window's 480 rows are half the frame's, which is 32 a unit.
    expect(
      group.pixelsPerUnit(camera, viewportHeight: 480.0),
      closeTo(32.0, 1e-9),
    );
  });

  test('a zoomed box is measured zoomed', () {
    final group = _group();
    final camera = CameraNode(
      projection: const OrthographicProjection(height: 40.0, zoom: 0.5),
    );
    // The box is 40 tall, the view twice that: the cube covers under a
    // tenth of either, and the view's share is the one asked.
    expect(group.screenFraction(camera), closeTo(math.sqrt(3.0) / 80.0, 1e-9));
  });
}
