/// `post/environment_occlusion.frag`: the room's depth taking the scene's
/// light away where the room is nearer than what the scene drew.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';

/// `post/environment_occlusion.frag`: inside the measured view's rectangle,
/// the surface buffer's depth against the depth image's, through the two
/// affine rows of `EnvironmentOcclusionInfo`, and the scene scaled by what
/// is left of it, colour and alpha together.
final class EnvironmentOcclusionShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `EnvironmentOcclusion`.
  const EnvironmentOcclusionShader();

  static const String _block = 'EnvironmentOcclusionInfo';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneTexture = b.textures['scene_texture'];
    if (sceneTexture == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final u = v[0];
    final w = v[1];
    final scene = sceneTexture.sample(u, w);
    final surface = b.textures['surface_texture'];
    final room = b.textures['environment_depth_texture'];
    final rect = b.vec4(_block, 'view_rect', Vector4.zero());
    final params = b.vec4(_block, 'params', Vector4.zero());
    if (surface == null ||
        room == null ||
        params.y < 0.5 ||
        rect.z <= 0.0 ||
        rect.w <= 0.0) {
      return scene;
    }
    final lu = (u - rect.x) / rect.z;
    final lv = (w - rect.y) / rect.w;
    if (lu < 0.0 || lv < 0.0 || lu > 1.0 || lv > 1.0) return scene;
    final drawn = surface.sample(u, w).w;
    if (drawn <= 0.0) return scene;
    final du = b.vec4(_block, 'depth_u', Vector4.zero());
    final dv = b.vec4(_block, 'depth_v', Vector4.zero());
    final measured = room
        .sample(du.x * lu + du.y * lv + du.z, dv.x * lu + dv.y * lv + dv.z)
        .x;
    // Nought is how a runtime says it measured nothing there, as infinity
    // is; neither occludes.
    if (!(measured > 0.0)) return scene;
    final hidden = math.min(math.max((drawn - measured) / params.x, 0.0), 1.0);
    return scene..scale(1.0 - hidden);
  }
}
