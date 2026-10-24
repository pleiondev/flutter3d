import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter3d/flutter3d.dart';

/// Draws [scene] through [camera] at [width] × [height] and hands the still
/// back as a [ui.Image]: a thumbnail for a grid of models, a sticker for a
/// picker, a picture for a notification.
///
/// **`capturePhoto` underneath, on every backend.** The rows it hands out
/// are gathered into one buffer and decoded once, so the CPU, WebGPU and
/// Impeller devices all answer the same way, where a device's own frame
/// image is Impeller's alone. The picture is finished and opaque, as a photo
/// is — or, with [alpha] [PhotoAlpha.keep], keeps the frame's alpha for a
/// cut-out over whatever the image is drawn on (a premultiplied image, as
/// `dart:ui` takes one) — and drawn in tiles of [tileWidth] × [tileHeight] like any photo, so a
/// device whose targets are smaller than the still is told a smaller tile.
///
/// **The renderer is held until this returns**, as `capturePhoto` says: a
/// view drawing on the same renderer stops while the still is taken. A
/// still is width × height × 4 bytes in memory twice over while it is
/// decoded, which is what a file written strip by strip (`savePhoto`)
/// avoids; this is for pictures that end up on screen anyway.
///
/// The caller owns the image and disposes it.
Future<ui.Image> capturePhotoImage({
  required Renderer renderer,
  required Scene scene,
  required CameraNode camera,
  required int width,
  required int height,
  RenderSettings settings = const RenderSettings(),
  LinearColor? clearColor,
  int tileWidth = 1024,
  int tileHeight = 1024,
  PhotoAlpha alpha = PhotoAlpha.opaque,
}) async {
  // `capturePhoto` refuses a size with no pixels; the buffer only has to
  // exist until it does.
  final pixels = Uint8List(width > 0 && height > 0 ? width * height * 4 : 0);
  await capturePhoto(
    renderer: renderer,
    scene: scene,
    camera: camera,
    width: width,
    height: height,
    settings: settings,
    clearColor: clearColor,
    tileWidth: tileWidth,
    tileHeight: tileHeight,
    alpha: alpha,
    onRows: (rows) => pixels.setAll(rows.top * rows.width * 4, rows.bytes),
  );
  final decoded = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    decoded.complete,
  );
  return decoded.future;
}
