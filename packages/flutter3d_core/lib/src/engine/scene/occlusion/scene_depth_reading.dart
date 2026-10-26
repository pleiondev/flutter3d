import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'hi_z_occlusion.dart';

/// The depth of what a camera last saw, read back from the device: where a
/// point stands against the scene — since 1.0.0-rc.3.
///
/// Opened with `Renderer.createSceneDepthReading` and kept up to date by that
/// renderer for as long as it is open: every frame drawn through one view
/// that fills the frame reduces its depth to [width] × [height] cells (the
/// pass hi-Z occlusion reads, `RenderStep.hiZOcclusion`) and the cells land
/// here a frame or two later. **The same pass on every backend**: a GPU
/// device reads its own depth back, and the software one reads the buffer
/// it rasterised, so a particle bounces off the same floor on both.
///
/// What a game asks is [sample]: for a point in scene space, the depth of
/// the surface the camera saw through it, the point's own depth along the
/// same view, and which way that surface faces. A particle simulation on the
/// CPU collides with the scene through it (`ParticleDepthCollision` in
/// `flutter3d_particles`), with no collider placed.
///
/// **Last frame's, and only what the camera saw.** A surface behind
/// another, outside the view or under a pixel nothing was drawn on is not
/// in the reading, and a surface that moved since is where it was. A cell
/// holds the depths of a block of pixels, so a surface is read at the
/// middle of its nearest and farthest there: a slope seen at a grazing angle
/// is a few centimetres off at a distance.
///
/// The reading is dropped, and [hasReading] is false until the next lands,
/// when the scene's origin moves: every place it held is elsewhere. A
/// reading through one camera answers for a point the next camera looks at
/// as well, in the first camera's view, until a frame through the second
/// lands.
final class SceneDepthReading {
  SceneDepthReading._(this._close);

  /// The reading's size in cells.
  static const int width = HiZOcclusion.width;

  /// The reading's height in cells.
  static const int height = HiZOcclusion.height;

  final void Function(SceneDepthReading reading) _close;

  final Float64List _far = Float64List(width * height);
  final Float64List _near = Float64List(width * height);
  final Matrix4 _viewProjection = Matrix4.zero();
  final Matrix4 _inverse = Matrix4.zero();
  final Vector3 _eye = Vector3.zero();
  final Vector3 _forward = Vector3.zero();
  Object? _camera;
  bool _hasReading = false;
  bool _closed = false;
  int _readings = 0;

  /// Whether a reading has arrived and still stands.
  bool get hasReading => _hasReading && !_closed;

  /// Readings accepted since this was opened.
  int get readings => _readings;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// The camera the standing reading was seen through, or null.
  Object? get camera => _hasReading ? _camera : null;

  /// Stops the renderer reading for this, and forgets the reading. The
  /// renderer stops reducing its depth for it once nothing else asks.
  void close() {
    if (_closed) return;
    _closed = true;
    _hasReading = false;
    _close(this);
  }

  /// Where [point], in scene space, stands against the surface the camera
  /// saw through it; null when there is no reading, the point is behind the
  /// eye or outside the view, or nothing was drawn there.
  SceneDepthSample? sample(Vector3 point) {
    if (!hasReading) return null;
    final cell = _cellOf(point);
    if (cell == null) return null;
    final (x, y, ndcX, ndcY) = cell;
    final surface = _surfaceDepth(x, y);
    if (surface == null) return null;
    final pointDepth =
        (point.x - _eye.x) * _forward.x +
        (point.y - _eye.y) * _forward.y +
        (point.z - _eye.z) * _forward.z;
    final at = _onRay(ndcX, ndcY, surface);
    if (at == null) return null;
    return SceneDepthSample._(
      surfaceDepth: surface,
      pointDepth: pointDepth,
      surfacePoint: at,
      normal: _normal(x, y, at),
    );
  }

  /// The cell [point] lands in and its place in normalised device
  /// coordinates, or null off the view or behind the eye.
  (int, int, double, double)? _cellOf(Vector3 point) {
    final m = _viewProjection.storage;
    final w = m[3] * point.x + m[7] * point.y + m[11] * point.z + m[15];
    if (!(w > 1e-6)) return null;
    final ndcX = (m[0] * point.x + m[4] * point.y + m[8] * point.z + m[12]) / w;
    final ndcY = (m[1] * point.x + m[5] * point.y + m[9] * point.z + m[13]) / w;
    if (!(ndcX >= -1.0 && ndcX <= 1.0 && ndcY >= -1.0 && ndcY <= 1.0)) {
      return null;
    }
    final x = ((ndcX * 0.5 + 0.5) * width).floor().clamp(0, width - 1);
    final y = ((0.5 - ndcY * 0.5) * height).floor().clamp(0, height - 1);
    return (x, y, ndcX, ndcY);
  }

  /// The surface's view depth in cell ([x], [y]): the middle of its nearest
  /// and farthest, or null where some pixel under it was not drawn.
  double? _surfaceDepth(int x, int y) {
    final i = y * width + x;
    final far = _far[i];
    if (far.isNaN) return null;
    return (far + _near[i]) * 0.5;
  }

  /// The point at view depth [depth] on the ray through ([ndcX], [ndcY]),
  /// or null where the ray runs parallel to the view.
  Vector3? _onRay(double ndcX, double ndcY, double depth) {
    final m = _inverse.storage;
    final ends = <Vector3>[];
    for (var z = 0; z < 2; z++) {
      final ndcZ = z.toDouble();
      final w = m[3] * ndcX + m[7] * ndcY + m[11] * ndcZ + m[15];
      ends.add(
        Vector3(
          (m[0] * ndcX + m[4] * ndcY + m[8] * ndcZ + m[12]) / w,
          (m[1] * ndcX + m[5] * ndcY + m[9] * ndcZ + m[13]) / w,
          (m[2] * ndcX + m[6] * ndcY + m[10] * ndcZ + m[14]) / w,
        ),
      );
    }
    final dn = (ends[0] - _eye).dot(_forward);
    final df = (ends[1] - _eye).dot(_forward);
    if ((df - dn).abs() < 1e-12) return null;
    final t = (depth - dn) / (df - dn);
    return ends[0] + (ends[1] - ends[0]) * t;
  }

  /// Which way the surface at cell ([x], [y]) faces, from where its
  /// neighbours' surfaces stand: across the pair of them on each axis that
  /// are both drawn, or the cell and the one that is. Facing the eye; the
  /// way back to the eye where no neighbour on an axis was drawn.
  Vector3 _normal(int x, int y, Vector3 at) {
    Vector3? centre(int cx, int cy) {
      if (cx < 0 || cy < 0 || cx >= width || cy >= height) return null;
      final depth = _surfaceDepth(cx, cy);
      if (depth == null) return null;
      return _onRay(
        (cx + 0.5) / width * 2.0 - 1.0,
        1.0 - (cy + 0.5) / height * 2.0,
        depth,
      );
    }

    Vector3? across(Vector3? before, Vector3? after) =>
        switch ((before, after)) {
          (final Vector3 b, final Vector3 a) => a - b,
          (null, final Vector3 a) => a - at,
          (final Vector3 b, null) => at - b,
          _ => null,
        };

    final toEye = (_eye - at)..normalize();
    final dx = across(centre(x - 1, y), centre(x + 1, y));
    final dy = across(centre(x, y - 1), centre(x, y + 1));
    if (dx == null || dy == null) return toEye;
    final normal = dx.cross(dy);
    if (normal.length2 < 1e-18) return toEye;
    normal.normalize();
    return normal.dot(toEye) < 0.0 ? -normal : normal;
  }
}

/// What [SceneDepthReading.sample] answers for one point: the surface the
/// camera saw through it and where the point is against it.
final class SceneDepthSample {
  SceneDepthSample._({
    required this.surfaceDepth,
    required this.pointDepth,
    required this.surfacePoint,
    required this.normal,
  });

  /// How far along the camera's forward the surface is, in metres.
  final double surfaceDepth;

  /// How far along the camera's forward the point asked about is, in
  /// metres.
  final double pointDepth;

  /// How far the point is behind the surface, in metres: above nought it
  /// is behind (inside, for a solid surface), below nought in front.
  double get behind => pointDepth - surfaceDepth;

  /// Where the surface is on the eye's ray through the point, in scene
  /// space.
  final Vector3 surfacePoint;

  /// Which way the surface faces, a unit vector in scene space, towards the
  /// eye.
  final Vector3 normal;
}

/// A new reading for a renderer to hand out, which calls [close] with
/// itself when it is closed: the engine's own code makes them.
SceneDepthReading engineSceneDepthReading(
  void Function(SceneDepthReading reading) close,
) => SceneDepthReading._(close);

/// Hands [reading] the depth pyramid's [bytes], laid out as
/// `HiZOcclusion.accept` takes them, with the view they were seen through.
/// A reading of the wrong size, or a view that cannot be inverted, drops
/// what was there.
void acceptSceneDepth(
  SceneDepthReading reading,
  ByteData bytes, {
  required Matrix4 viewProjection,
  required Vector3 eye,
  required Vector3 forward,
  required double far,
  required Object camera,
}) {
  if (reading._closed) return;
  const cells = SceneDepthReading.width * SceneDepthReading.height;
  if (bytes.lengthInBytes < cells * 4 ||
      reading._inverse.copyInverse(viewProjection) == 0.0) {
    reading._hasReading = false;
    return;
  }
  for (var i = 0; i < cells; i++) {
    final o = i * 4;
    final alpha = bytes.getUint8(o + 3);
    if (alpha < 128) {
      reading._far[i] = double.nan;
      continue;
    }
    final steps =
        bytes.getUint8(o) * 65536 +
        bytes.getUint8(o + 1) * 256 +
        bytes.getUint8(o + 2);
    final depth = steps / HiZOcclusion.depthSteps * far;
    reading._far[i] = depth;
    reading._near[i] = (alpha - 128) / 127 * depth;
  }
  reading._viewProjection.setFrom(viewProjection);
  reading._eye.setFrom(eye);
  reading._forward.setFrom(forward);
  reading._camera = camera;
  reading._hasReading = true;
  reading._readings++;
}

/// Forgets [reading]'s depths until the next arrive: the scene's origin
/// moved, and every place it held is somewhere else now.
void dropSceneDepth(SceneDepthReading reading) => reading._hasReading = false;
