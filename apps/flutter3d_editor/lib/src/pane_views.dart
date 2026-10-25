import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';

/// A camera and a view for every pane `EditorViewports` keeps: what the
/// picture draws through once it is split.
///
/// **One frame, several views.** Every pane is a [CameraView] into its own
/// rectangle of the frame the renderer hands back, so the panes are drawn
/// in one render and the pick pass, which draws every view into its own
/// rectangle too, answers a click in any of them by the pixel. A flat pane
/// draws through its own orthographic camera, placed where
/// `ViewportPane.flatRay` traces from, so what a click selects by its ray
/// and what it selects by its pixel are the same thing; a perspective pane
/// draws through the fly camera's.
final class PaneViews {
  /// Four cameras and views, each clearing to [clearColor].
  PaneViews({required LinearColor clearColor})
    : cameras = List<CameraNode>.generate(
        4,
        (int i) => CameraNode(name: 'editor pane $i'),
        growable: false,
      ) {
    views = <CameraView>[
      for (final camera in cameras)
        CameraView(camera: camera, clearColor: clearColor),
    ];
  }

  /// The flat panes' cameras, one per pane kept. Added to the scene with
  /// the fly camera's.
  final List<CameraNode> cameras;

  /// One view per pane kept.
  late final List<CameraView> views;

  /// Whether [viewports] is cut into panes, or is the one view the editor
  /// always drew — one pane through the fly camera, which then draws through
  /// the editor's own view exactly as before.
  static bool isSplit(EditorViewports viewports) =>
      viewports.layout.paneCount > 1 || viewports.panes.first.angle.isFlat;

  /// The views [viewports] shows, in its order: the first is the frame's
  /// own, the rest `moreViews`.
  List<CameraView> shown(EditorViewports viewports) =>
      views.sublist(0, viewports.layout.paneCount);

  /// Points every shown pane's view where its pane looks, into its own
  /// rectangle of the frame: a flat pane through its orthographic camera,
  /// a perspective pane through [perspective].
  void place(EditorViewports viewports, CameraNode perspective) {
    final rects = viewports.layout.rects;
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      final pane = viewports.panes[i];
      final view = views[i]
        ..viewportFraction = ViewportRect(r.x, r.y, r.width, r.height);
      if (!pane.angle.isFlat) {
        view.camera = perspective;
        continue;
      }
      final eye = pane.eye;
      final camera = cameras[i]
        ..projection = OrthographicProjection(
          height: pane.span,
          near: ViewportPane.near,
          far: ViewportPane.far,
        )
        ..setPosition(eye.x, eye.y, eye.z)
        ..lookAt(pane.center, up: pane.angle.up);
      view.camera = camera;
    }
  }
}
