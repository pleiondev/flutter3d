/// The section cut — `RenderSettings.clipping` — as the stages that read a
/// surface make it: the `ClipInfo` block, and the test every one of them
/// runs before anything else.
///
/// **The block's layout is `ClipUniforms`' in `flutter3d_core`**:
/// `clip_params.x` the plane count, `clip_params.y` the box (nought none, one
/// keep its inside, minus one cut it away), `clip_planes` six of
/// `(normal, offset)` in scene space, a point kept where `dot(n, p) + w` is
/// not negative, and `clip_box` a scene point into the box's own space, where
/// the box is the cube from −1 to 1.
///
/// **The hardware stages keep the block from `lib/clip.glsl`**, and this
/// backend's `kept` tables are theirs, so every stage the GLSL cuts in is cut
/// here: the generated `stageBindings` list them.
///
/// **Except that the opaque variants keep it here too** ([clipStages]). On a
/// GPU they leave the cut out, because a `discard` costs a stage its early
/// depth, and the engine draws a cut node through the stage that discards
/// instead. A Dart stage has no early depth to lose, and it reads whatever
/// block the encoder last saw: an opaque variant that kept nothing would read
/// the planes a cut node before it left, so it keeps the block and the engine
/// binds it the block that cuts nothing.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart' show StageBindings;
import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_layout.dart';

/// The block's name, as the engine binds it.
const String clipInfoBlock = 'ClipInfo';

/// The stages that keep the block here and not in the GPU's tables: the
/// lighting models' opaque variants, debug views included.
const Set<String> clipStages = <String>{
  'UnlitOpaque',
  'UnlitOpaqueDebug',
  'LambertOpaque',
  'LambertOpaqueDebug',
  'BlinnPhongOpaque',
  'BlinnPhongOpaqueDebug',
  'PbrOpaque',
  'PbrOpaqueDebug',
  'PbrLayeredOpaque',
  'PbrLayeredOpaqueDebug',
  'ToonOpaque',
  'ToonOpaqueDebug',
};

/// [kept] with the `ClipInfo` block added when [name] is one of
/// [clipStages]; [kept] itself otherwise.
StageBindings? withClipBlock(String name, StageBindings? kept) {
  if (kept == null || !clipStages.contains(name)) return kept;
  if (kept.blocks.contains(clipInfoBlock)) return kept;
  return StageBindings(
    blocks: <String>{...kept.blocks, clipInfoBlock},
    samplers: kept.samplers,
  );
}

/// Whether the fragment whose varyings are [v] is cut away by the block in
/// [b]. False when nothing is bound, which is what a stage reads with the cut
/// off.
bool clippedAway(Float32List v, ShaderBindings b) {
  final params = b.read(clipInfoBlock, 'clip_params');
  if (params == null || params.length < 2) return false;
  final count = params[0].toInt();
  final boxMode = params[1];
  if (count <= 0 && boxMode == 0.0) return false;
  final x = v[kVWorld], y = v[kVWorld + 1], z = v[kVWorld + 2];
  if (count > 0) {
    final planes = b.read(clipInfoBlock, 'clip_planes');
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
  final local = b
      .mat4(clipInfoBlock, 'clip_box')
      .transformed3(Vector3(x, y, z));
  final inside =
      local.x.abs() <= 1.0 && local.y.abs() <= 1.0 && local.z.abs() <= 1.0;
  return inside != (boxMode > 0.0);
}
