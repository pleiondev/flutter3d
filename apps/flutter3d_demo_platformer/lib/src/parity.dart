import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter3d/flutter3d.dart'
    show CameraView, RenderSettings, Scene;
import 'package:flutter3d_app/flutter3d_app.dart' show ParityFrame;

/// What `ext.flutter3d.render.parity` draws again on the software
/// reference: [scene] through [view] at [pixels], the window's size in
/// physical pixels, with [settings], the ones the game draws with.
///
/// Null until the view has opened and a level is in, which the extension
/// reports as nothing to compare rather than comparing an empty frame.
ParityFrame? parityFrameOf({
  required Scene? scene,
  required CameraView? view,
  required Size pixels,
  required RenderSettings? settings,
}) {
  if (scene == null || view == null || settings == null) return null;
  return ParityFrame(
    scene: scene,
    views: <CameraView>[view],
    width: math.max(1, pixels.width.round()),
    height: math.max(1, pixels.height.round()),
    settings: settings,
  );
}
