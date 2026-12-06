#version 460 core

// Eye-dome lighting over the whole picture — `RenderSettings.eyeDome`, off by
// default.
//
// **A scan has no normals to light**, so a flat-coloured point cloud reads as
// a stain. Shading every pixel by how far it sits behind the nearest surfaces
// round it on screen brings the shape out: a silhouette and a step in a
// surface darken on their far side, a flat face keeps its colour. Read off the
// surface buffer's depth in metres, so every surface takes part — a mesh in
// front of a cloud shades the points behind its edge, a second cloud the
// first — where `PointCloudContributor.eyeDome` compares a point only with the
// points of its own cloud, on the host.
//
// **The host's arithmetic, per pixel.** Each of the eight neighbours [radius]
// pixels away, cardinal and diagonal as the host's grid of cells has them,
// adds the step in powers of two of distance by which this pixel is behind
// it; a neighbour behind this pixel, or with nothing drawn, adds nothing. The
// colour is scaled by `exp(-300 × strength × response / 8)`, the host's
// curve, so a cloud shaded either way reads the same.
//
// On the light before the tone map, as a surface's own shading is, and after
// the transparent half: glass in front of a cloud is lit by the cloud's
// shading behind it, which is where the eye puts it.
//
// No early return, for the sampling stages' rule (flutter/flutter#191969): a
// pixel with nothing drawn takes the same path with a response of nought.

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D scene_texture;
uniform sampler2D surface_texture;

uniform EyeDomeInfo {
  /// x: the exponent's scale, 300 × strength / 8. y: the radius, in pixels.
  /// zw: unused.
  vec4 params;

  /// xy: one texel of the picture. zw: unused.
  vec4 screen;
}
eye_dome_info;

/// Neighbour [i] of the eight, one pixel away: right, left, down, up, then
/// the four diagonals. Written out on every target, for `ssao_blur.frag`'s
/// reason — one of them has no array constructor.
vec2 NeighbourStep(int i) {
  if (i == 0) return vec2(1.0, 0.0);
  if (i == 1) return vec2(-1.0, 0.0);
  if (i == 2) return vec2(0.0, 1.0);
  if (i == 3) return vec2(0.0, -1.0);
  if (i == 4) return vec2(1.0, 1.0);
  if (i == 5) return vec2(-1.0, 1.0);
  if (i == 6) return vec2(1.0, -1.0);
  return vec2(-1.0, -1.0);
}

void main() {
  vec4 scene = textureLod(scene_texture, v_uv, 0.0);
  float depth = textureLod(surface_texture, v_uv, 0.0).a;
  float own = log2(max(depth, 1e-6));
  vec2 reach = eye_dome_info.screen.xy * eye_dome_info.params.y;
  float response = 0.0;
  for (int i = 0; i < 8; i++) {
    float near = textureLod(surface_texture, v_uv + NeighbourStep(i) * reach,
                            0.0).a;
    float step = own - log2(max(near, 1e-6));
    // Nothing drawn here or there is no step: the sky beside a cloud's edge
    // does not darken it.
    if (depth > 0.0 && near > 0.0 && step > 0.0) response += step;
  }
  float shade = exp(-eye_dome_info.params.x * response);
  frag_color = vec4(scene.rgb * shade, scene.a);
}
