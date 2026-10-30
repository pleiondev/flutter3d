/// `lib/shadow_map_input.glsl` for a stage written in Dart: the sun's map as
/// a full-screen stage of an application's own reads it, under
/// `FullscreenEffect(readsShadowMap: true)` — since 1.0.0-rc.3.
library;

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart' show worldAtDepth;
import 'cpu_shaders_evsm.dart' show shadowStored;

const String _block = 'ShadowMapInfo';

/// `ShadowMapWorldAt`: where the surface buffer's [depth] — metres along the
/// view axis — puts the pixel at ([u], [v]), through the block's inverse
/// view-projection, eye and forward.
Vector3 shadowMapWorldAt(ShaderBindings b, double u, double v, double depth) {
  final eye = b.vec4(_block, 'camera', Vector4.zero());
  final forward = b.vec4(_block, 'forward', Vector4.zero());
  return worldAtDepth(
    b.mat4(_block, 'inverse_view_projection'),
    Vector3(eye.x, eye.y, eye.z),
    Vector3(forward.x, forward.y, forward.z),
    u,
    v,
    depth,
  );
}

/// `ShadowMapLit`: one where [world] is in the sun, nought where a caster
/// stands between, [viewDistance] picking the cascade. One where the frame
/// drew no map, and outside every cascade.
double shadowMapLit(ShaderBindings b, Vector3 world, double viewDistance) {
  final shadow = b.textures['shadow_map_texture'];
  final eye = b.vec4(_block, 'camera', Vector4.zero());
  final cascades = b.vec4(_block, 'cascades', Vector4.zero());
  final bias = b.vec4(_block, 'bias', Vector4.zero());
  final count = (cascades.z + 0.5).floor();
  if (shadow == null || eye.w < 0.5 || count < 1) return 1.0;
  var cascade = 0;
  if (count > 1 && viewDistance > cascades.x) cascade = 1;
  if (count > 2 && viewDistance > cascades.y) cascade = 2;
  final matrices = <String>[
    'shadow_matrix',
    'shadow_matrix_far',
    'shadow_matrix_farthest',
  ];
  for (var attempt = 0; attempt < 3; attempt++) {
    final which = cascade + attempt;
    if (which >= count) break;
    final light = b
        .mat4(_block, matrices[which])
        .transformed(Vector4(world.x, world.y, world.z, 1.0));
    if (light.w <= 0.0) continue;
    final x = light.x / light.w;
    final y = light.y / light.w;
    var z = light.z / light.w;
    final tileX = x * 0.5 + 0.5;
    final tileY = 0.5 - y * 0.5;
    if (tileX < 0.0 || tileX > 1.0 || tileY < 0.0 || tileY > 1.0) continue;
    if (z > 1.0) {
      if (which < count - 1) continue;
      z = 1.0;
    }
    final stored = shadowStored(
      shadow.sample((tileX + which) / count, tileY).x,
      bias.w,
    );
    return z - bias[which] > stored ? 0.0 : 1.0;
  }
  return 1.0;
}
