// The directional shadow map, as a full-screen stage of an application's own
// reads it — `FullscreenEffect(readsShadowMap: true)`, since 1.0.0-rc.3.
//
// The engine binds the sun's cascaded map as `shadow_map_texture`, nearest,
// and the block below; a stage includes this file and asks
// `ShadowMapLit(world, viewDistance)` whether a point is in the sun. The
// block's order is the contract (`FullscreenEffect.readsShadowMap` lists
// it), so a stage that declares the block itself keeps it.
//
// The same lookup the engine's light shafts take (`post/light_shafts.frag`):
// the cascade the distance picks, the next where the point falls outside it,
// and outside every cascade lit, since nothing was recorded there. One tap,
// no filter: a stage that wants a soft edge takes its own taps.
#ifndef SHADOW_MAP_INPUT_GLSL_
#define SHADOW_MAP_INPUT_GLSL_

#include <lib/shadow_storage.glsl>

uniform sampler2D shadow_map_texture;

uniform ShadowMapInfo {
  /// Screen to world, carrying the framebuffer origin, for turning the
  /// surface buffer's depth back into a point — see [ShadowMapWorldAt].
  mat4 inverse_view_projection;
  /// The three cascades, world to light clip; copies of the first where
  /// there are fewer.
  mat4 shadow_matrix;
  mat4 shadow_matrix_far;
  mat4 shadow_matrix_farthest;
  /// xyz: the eye. w: one while a map is bound, nought on a frame that
  /// drew none.
  vec4 camera;
  /// xyz: the way the camera looks, a unit vector. w: unclaimed.
  vec4 forward;
  /// x, y: where the first and second cascades end. z: how many cascades,
  /// nought for none. w: unclaimed.
  vec4 cascades;
  /// x, y, z: each cascade's depth bias. w: the storage mode
  /// `lib/shadow_storage.glsl` reads.
  vec4 bias;
}
shadow_map_info;

/// Where the surface buffer's [depth] — metres along the view axis — puts
/// the pixel at [uv]: the pixel's ray crossed with the plane that depth
/// names, as the engine's occlusion pass reconstructs it.
vec3 ShadowMapWorldAt(vec2 uv, float depth) {
  vec2 xy = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  vec4 nearH = shadow_map_info.inverse_view_projection * vec4(xy, 0.0, 1.0);
  vec4 farH = shadow_map_info.inverse_view_projection * vec4(xy, 1.0, 1.0);
  vec3 origin = nearH.xyz / nearH.w;
  vec3 along = normalize(farH.xyz / farH.w - origin);
  vec3 axis = shadow_map_info.forward.xyz;
  return origin +
         along * ((depth - dot(origin - shadow_map_info.camera.xyz, axis)) /
                  dot(along, axis));
}

/// One where [world] is in the sun, nought where a caster stands between;
/// [viewDistance] picks the cascade, as the surface buffer's depth does.
float ShadowMapLit(vec3 world, float viewDistance) {
  int count = int(shadow_map_info.cascades.z + 0.5);
  if (shadow_map_info.camera.w < 0.5 || count < 1) return 1.0;
  int cascade = 0;
  if (count > 1 && viewDistance > shadow_map_info.cascades.x) cascade = 1;
  if (count > 2 && viewDistance > shadow_map_info.cascades.y) cascade = 2;
  for (int attempt = 0; attempt < 3; attempt++) {
    int which = cascade + attempt;
    if (which >= count) break;
    mat4 matrix = which == 0
        ? shadow_map_info.shadow_matrix
        : (which == 1 ? shadow_map_info.shadow_matrix_far
                      : shadow_map_info.shadow_matrix_farthest);
    vec4 light = matrix * vec4(world, 1.0);
    if (light.w <= 0.0) continue;
    vec3 at = light.xyz / light.w;
    vec2 inTile = vec2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    if (inTile.x < 0.0 || inTile.x > 1.0 || inTile.y < 0.0 || inTile.y > 1.0) {
      continue;
    }
    if (at.z > 1.0) {
      if (which < count - 1) continue;
      at.z = 1.0;
    }
    vec2 uv = vec2((inTile.x + float(which)) / float(count), inTile.y);
    float stored = ShadowStored(textureLod(shadow_map_texture, uv, 0.0).r,
                                shadow_map_info.bias.w);
    float bias = which == 0
        ? shadow_map_info.bias.x
        : (which == 1 ? shadow_map_info.bias.y : shadow_map_info.bias.z);
    return at.z - bias > stored ? 0.0 : 1.0;
  }
  return 1.0;
}

#endif  // SHADOW_MAP_INPUT_GLSL_
