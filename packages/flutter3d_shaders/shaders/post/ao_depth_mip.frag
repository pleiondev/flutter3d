#version 460 core

// One level of the occlusion's depth chain — 1.0.0-rc.3,
// `AmbientOcclusionSettings.depthMips`: each texel the nearest drawn depth
// of the two by two under it in the level before, whose depth is in alpha
// (the surface buffer's, metres along the view axis). Nought is nothing
// drawn and is left out of the nearest, so a patch half sky keeps its
// surface's depth and a patch all sky stays nought.
//
// The nearest rather than the mean, as XeGTAO's prefilter keeps the
// nearest: a mean of a railing's depth and the wall behind it is a depth
// nothing stands at, and a horizon read off it rises out of nowhere.
//
// `flutter3d_cpu`'s `AoDepthMipShader` is this, line for line.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D source_texture;

uniform AoDepthInfo {
  /// x, y: one texel of the level read. zw: unclaimed.
  vec4 params;
}
ao_depth_info;

float Nearer(float a, float b) {
  if (a <= 0.0) return b;
  if (b <= 0.0) return a;
  return min(a, b);
}

void main() {
  vec2 half_texel = ao_depth_info.params.xy * 0.5;
  float a = textureLod(source_texture, v_uv + vec2(-half_texel.x, -half_texel.y), 0.0).a;
  float b = textureLod(source_texture, v_uv + vec2(half_texel.x, -half_texel.y), 0.0).a;
  float c = textureLod(source_texture, v_uv + vec2(-half_texel.x, half_texel.y), 0.0).a;
  float d = textureLod(source_texture, v_uv + vec2(half_texel.x, half_texel.y), 0.0).a;
  float nearest = Nearer(Nearer(a, b), Nearer(c, d));
  frag_color = vec4(nearest);
}
