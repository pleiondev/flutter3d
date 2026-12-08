// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:vector_math/vector_math.dart';

/// How big a logical pixel is in the scene, seen from one camera.
///
/// **Every tool here is sized and aimed in pixels.** A snapping radius, a
/// gizmo's arrow and a measurement's end mark all have to stay the same size
/// on screen however far the camera is from them: a radius of a centimetre
/// is a whole window when the camera looks at a screw and nothing at all when
/// it backs away to see the car. So each tool is handed this rather than a
/// camera and a viewport, and turns pixels into metres at the depth it works
/// at with [sceneSize]. It is the same conversion `MeshOverlay.lookFrom`
/// takes, so what a tool draws and what it hit-tests agree.
final class ViewScale {
  /// A camera at [eye] whose logical pixel is [pixel] scene units across at a
  /// distance of one unit, or everywhere when [perspective] is false.
  const ViewScale({
    required this.eye,
    required this.pixel,
    this.perspective = true,
  });

  /// A perspective camera with a vertical [fieldOfView] in radians over a
  /// viewport [viewportHeight] logical pixels tall.
  factory ViewScale.perspective({
    required Vector3 eye,
    required double fieldOfView,
    required double viewportHeight,
  }) => ViewScale(
    eye: eye,
    pixel: 2.0 * math.tan(fieldOfView / 2.0) / viewportHeight,
  );

  /// An orthographic camera showing [height] scene units over a viewport
  /// [viewportHeight] logical pixels tall.
  factory ViewScale.orthographic({
    required Vector3 eye,
    required double height,
    required double viewportHeight,
  }) => ViewScale(eye: eye, pixel: height / viewportHeight, perspective: false);

  /// [camera] as it stands, over a viewport [viewportHeight] logical pixels
  /// tall: its lens decides which of the two factories applies.
  ///
  /// A projection that is neither perspective nor orthographic (an off-axis
  /// or a tiled one) is read as a perspective lens of the default field of
  /// view, which is near enough to size a handle and says so here rather than
  /// throwing at the first pointer move.
  factory ViewScale.ofCamera(CameraNode camera, double viewportHeight) {
    final eye = camera.readScenePosition();
    return switch (camera.projection) {
      OrthographicProjection(:final height) => ViewScale.orthographic(
        eye: eye,
        height: height,
        viewportHeight: viewportHeight,
      ),
      PerspectiveProjection(:final fieldOfView) => ViewScale.perspective(
        eye: eye,
        fieldOfView: fieldOfView,
        viewportHeight: viewportHeight,
      ),
      _ => ViewScale.perspective(
        eye: eye,
        fieldOfView: math.pi / 4,
        viewportHeight: viewportHeight,
      ),
    };
  }

  /// Where the camera stands, in scene space.
  final Vector3 eye;

  /// The scene size of one logical pixel at one unit of distance (or
  /// everywhere, for an orthographic camera).
  final double pixel;

  /// Whether distance makes things smaller.
  final bool perspective;

  /// The scene size of [pixels] logical pixels at [at].
  double sceneSize(double pixels, Vector3 at) =>
      pixels * pixel * (perspective ? (at - eye).length : 1.0);
}
