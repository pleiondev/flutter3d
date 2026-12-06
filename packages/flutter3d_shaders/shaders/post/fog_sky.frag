#version 460 core

// The fog's colour over the sky — `FogSettings.skyBlend`, 1.0.0-rc.3.
//
// The distance fog lives in `ApplyFog`, inside every lit stage, and the sky
// is not lit: it escapes the fog by construction (`sky.frag` says so). So a
// fogged level ends at its far wall in the fog's colour and the sky behind
// stands out of it at a line. This lays the fog's colour over the sky's
// pixels only — the surface buffer's cleared zero is the sky — by the blend
// at the horizon, thinning as (1 − elevation)² to none at the zenith, and
// whole below the horizon, where a ray never meets the sky at all.
//
// **The sky's own colour and the sun's glow — also 1.0.0-rc.3.** Under
// `look.x`, `FogSettings.skyColorInfluence`, the colour laid over is the fog's
// mixed towards the sky's own pixel, so a fog at a sunset takes the sunset's
// colour rather than laying a grey stripe across it. Under `sun.w`,
// `FogSettings.sunInScatter`, the colour is brightened towards the sun — the
// fog scatters the light it is lit by forwards — as `(1 + 4 · strength ·
// cos⁸)`, cos the angle between the ray and the sun, held at nought behind
// it. Both nought is the colour the fog had.
//
// `flutter3d_cpu`'s `FogSkyShader` is this, line for line.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D scene_texture;
uniform sampler2D surface_texture;

uniform FogSkyInfo {
  /// Screen to world, carrying the framebuffer origin, for each pixel's ray.
  mat4 inverse_view_projection;
  /// rgb: the fog's linear colour. w: how much of it at the horizon.
  vec4 fog;
  /// xyz: the direction towards the sun, a unit vector in world space. w:
  /// `FogSettings.sunInScatter`, nought for none. 1.0.0-rc.3.
  vec4 sun;
  /// x: `FogSettings.skyColorInfluence`, nought to one. yzw: unused.
  /// 1.0.0-rc.3.
  vec4 look;
}
fog_sky_info;

// No early return: a fragment stage that samples and returns before the end
// of `main` crashes ANGLE over Direct3D 11, so the surface's pixels take a
// blend of nought instead. A `step` rather than a select of two constants,
// which impellerc's SPIR-V to Metal step aborts on. A drawn depth is at
// least the near plane, far above the threshold.
void main() {
  vec4 scene = textureLod(scene_texture, v_uv, 0.0);
  float sky = 1.0 - step(1e-6, textureLod(surface_texture, v_uv, 0.0).a);
  vec2 xy = vec2(v_uv.x * 2.0 - 1.0, 1.0 - v_uv.y * 2.0);
  vec4 nearH = fog_sky_info.inverse_view_projection * vec4(xy, 0.0, 1.0);
  vec4 farH = fog_sky_info.inverse_view_projection * vec4(xy, 1.0, 1.0);
  vec3 along = normalize(farH.xyz / farH.w - nearH.xyz / nearH.w);
  float above = 1.0 - clamp(along.y, 0.0, 1.0);
  float blend = sky * clamp(fog_sky_info.fog.w, 0.0, 1.0) * above * above;
  vec3 tint = mix(fog_sky_info.fog.rgb, scene.rgb,
                  clamp(fog_sky_info.look.x, 0.0, 1.0));
  float toward = max(dot(along, fog_sky_info.sun.xyz), 0.0);
  tint *= 1.0 + 4.0 * max(fog_sky_info.sun.w, 0.0) * pow(toward, 8.0);
  frag_color = vec4(mix(scene.rgb, tint, blend), scene.a);
}
