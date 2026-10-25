import 'package:vector_math/vector_math.dart';

import 'projection.dart';
import 'scene.dart';
import 'scene_node.dart';

/// A camera placed in the scene graph.
///
/// Being a node is the point: parenting a camera to a moving object is ordinary
/// hierarchy rather than a special "follow" feature, and the view matrix is just
/// the inverse of the node's world transform.
final class CameraNode extends SceneNode {
  /// A camera seeing through [projection], a default perspective when null.
  CameraNode({Projection? projection, super.name})
    : projection = projection ?? const PerspectiveProjection();

  /// How the camera maps eye space to clip space; may be replaced at any
  /// time.
  Projection projection;

  int _drawnWidth = 0;
  int _drawnHeight = 0;

  /// Says this camera is drawn into a [width] × [height] pixel view — the
  /// renderer calls it for each view before the frame builds a matrix.
  ///
  /// What reads it is a lens whose view depends on the pixels rather than
  /// the shape alone, an orthographic one at a `pixelsPerUnit` (`A4`): see
  /// [drawnProjection]. A camera drawn into two views of different sizes
  /// in one frame is told each before it is drawn.
  void drawnAt(int width, int height) {
    _drawnWidth = width;
    _drawnHeight = height;
  }

  /// [projection] as the view this camera was last drawn into sees it: an
  /// orthographic lens at a `pixelsPerUnit` resolved at that view's size
  /// (`OrthographicProjection.resolvedAt`), every other lens as it is.
  ///
  /// What the renderer builds the frame's matrices from, and what
  /// [viewProjection] multiplies, so a pick or an overlay sized to the same
  /// widget sees what was drawn. Before the first frame there is no size,
  /// and an orthographic lens shows its `height`.
  ///
  /// A [CropProjection] cut from such a lens is resolved at the size of the
  /// whole frame it is a piece of, the view's pixels over the rectangle's
  /// share of it, so a window or a photo tile shows the units per pixel the
  /// whole frame would and not the lens's fallback box.
  Projection get drawnProjection {
    final lens = projection;
    if (lens is OrthographicProjection && lens.pixelsPerUnit != null) {
      return lens.resolvedAt(_drawnWidth, _drawnHeight);
    }
    if (lens case CropProjection(
      :final OrthographicProjection base,
    ) when base.pixelsPerUnit != null) {
      final across = lens.right - lens.left;
      final down = lens.bottom - lens.top;
      if (!(across > 0.0) || !(down > 0.0)) return lens;
      return CropProjection(
        base.resolvedAt(
          (_drawnWidth / across).round(),
          (_drawnHeight / down).round(),
        ),
        frameAspect: lens.frameAspect,
        left: lens.left,
        top: lens.top,
        right: lens.right,
        bottom: lens.bottom,
      );
    }
    return lens;
  }

  /// The view this camera was last drawn into as a [ProjectionRequest]: its
  /// size in pixels, or a square shape before the first frame.
  ///
  /// What a caller sizing something against the drawn frame hands
  /// [drawnProjection]: a level of detail asking how tall the view is.
  ProjectionRequest get drawnRequest => _drawnWidth > 0 && _drawnHeight > 0
      ? ProjectionRequest.size(_drawnWidth, _drawnHeight)
      : const ProjectionRequest(aspect: 1.0);

  /// World-to-eye transform, recomputed only when the node moves.
  ///
  /// The view matrix is exactly the node's inverse world transform, so it reuses
  /// the cache every node has rather than keeping a second copy keyed on the
  /// same version.
  ///
  /// Live: the object's own cache, read-only by contract.
  Matrix4 get viewMatrix => inverseSceneMatrix;

  /// Combined view-projection for a viewport of the given aspect ratio.
  ///
  /// Not cached: aspect changes with the viewport, and the multiply is cheap next
  /// to the per-draw work it feeds.
  Matrix4 viewProjection(double aspect) =>
      drawnProjection.toMatrix(ProjectionRequest(aspect: aspect)) * viewMatrix;

  /// World-space forward direction, the node's local -Z.
  ///
  /// Normalizes [out] in place and returns it, so the returned vector and [out]
  /// are the same object.
  Vector3 readForward([Vector3? out]) {
    final result = out ?? Vector3.zero();
    final m = sceneMatrix.storage;
    result.setValues(-m[8], -m[9], -m[10]);
    if (result.length2 > 0.0) result.normalize();
    return result;
  }

  /// Where the rays this camera draws begin, in world space, written into
  /// [out] and returned — what the renderer measures every eye-relative
  /// quantity from: depths in the surface buffer, the fog's air, the shadow
  /// cascades' splits.
  ///
  /// The camera's own position, except through an orthographic lens whose
  /// near plane is behind it — `P7`. There the rays start on that plane, and
  /// what stands between it and the camera is drawn; measured from the
  /// camera it had a depth of nought or less, which the surface buffer reads
  /// as sky, and no fog in front of it. Through an orthographic lens the
  /// camera's place along its axis moves nothing in the picture, so moving
  /// the origin back to the plane changes nothing but the measurements.
  Vector3 readViewOrigin([Vector3? out]) {
    final result = readScenePosition(out);
    final lens = projection;
    if (lens is OrthographicProjection && lens.near < 0.0) {
      final forward = readForward();
      result.addScaled(forward, lens.near);
    }
    return result;
  }

  @override
  void onAttachedToScene(Scene scene) => scene.registerCamera(this);

  @override
  void onDetachedFromScene(Scene scene) => scene.unregisterCamera(this);
}
