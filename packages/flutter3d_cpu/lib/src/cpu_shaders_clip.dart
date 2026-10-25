/// The section cut — `RenderSettings.clipping` — as the stages that read a
/// surface make it: the members, and the test every one of them runs before
/// anything else.
///
/// **The block's layout is `ClipUniforms`' in `flutter3d_core`**:
/// `clip_params.x` the plane count, `clip_params.y` the box (nought none, one
/// keep its inside, minus one cut it away), `clip_planes` six of
/// `(normal, offset)` in scene space, a point kept where `dot(n, p) + w` is
/// not negative, and `clip_box` a scene point into the box's own space, where
/// the box is the cube from −1 to 1.
///
/// **Where the members are is the stage's**, as in `lib/clip.glsl`: a lit
/// stage reads them at the end of `FragInfo` ([fragInfoClipBlock]), which
/// the engine writes on every draw, so an opaque variant, which never cuts on
/// a GPU, reads this draw's cut here and never the planes a cut node before
/// it left; the depth pre-draw and the pick pass read the `ClipInfo` block
/// ([clipInfoBlock]).
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_layout.dart';

/// The block the depth pre-draw and the pick pass read the cut from, as the
/// engine binds it.
const String clipInfoBlock = 'ClipInfo';

/// The block a lit stage reads the cut from, at its end.
const String fragInfoClipBlock = 'FragInfo';

/// Whether the fragment whose varyings are [v] is cut away by the members of
/// [block] in [b]. False when nothing is bound, which is what a stage reads
/// with the cut off.
bool clippedAway(
  Float32List v,
  ShaderBindings b, {
  String block = clipInfoBlock,
}) {
  final params = b.read(block, 'clip_params');
  if (params == null || params.length < 2) return false;
  final count = params[0].toInt();
  final boxMode = params[1];
  if (count <= 0 && boxMode == 0.0) return false;
  final x = v[kVWorld], y = v[kVWorld + 1], z = v[kVWorld + 2];
  if (count > 0) {
    final planes = b.read(block, 'clip_planes');
    if (planes != null) {
      for (var i = 0; i < count && i * 4 + 3 < planes.length; i++) {
        final d =
            planes[i * 4] * x +
            planes[i * 4 + 1] * y +
            planes[i * 4 + 2] * z +
            planes[i * 4 + 3];
        if (d < 0.0) return true;
      }
    }
  }
  if (boxMode == 0.0) return false;
  final local = b.mat4(block, 'clip_box').transformed3(Vector3(x, y, z));
  final inside =
      local.x.abs() <= 1.0 && local.y.abs() <= 1.0 && local.z.abs() <= 1.0;
  return inside != (boxMode > 0.0);
}
