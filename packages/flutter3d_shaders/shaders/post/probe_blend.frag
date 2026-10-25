#version 460 core

// One face of one level of two reflection probes mixed — `F1`'s blend
// volumes: what a mesh standing where two probes' boxes overlap reads, so
// walking through a doorway crosses from one room's reflection to the next
// instead of snapping.
//
// **Mixed after the convolution, not before.** Both inputs are filtered
// chains, and a level of a mix is the mix of the levels because the
// prefilter is linear, so this reads the same level of each, at the texel
// the output writes, and blends them. One pass a face a level, as the
// prefilter is, into a cube the renderer keeps for that pair and weight.
//
// `FaceDirection` is `probe_prefilter.frag`'s table, copied rather than
// shared so that stage stays byte for byte what it was.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

/// The probe with the most weight, filtered.
uniform samplerCube first_texture;

/// The other probe, filtered to the same levels.
uniform samplerCube second_texture;

uniform ProbeBlendInfo {
  /// x: which face is being written, 0..5 in +X, −X, +Y, −Y, +Z, −Z order.
  /// y: the level read and written. z: the second probe's share, nought to
  /// one. w: unused.
  vec4 params;
}
probe_blend_info;

/// The direction the texel at [st] of [face] looks along, with t measured
/// down the face from row zero.
vec3 FaceDirection(int face, vec2 st) {
  float u = st.x * 2.0 - 1.0;
  float v = st.y * 2.0 - 1.0;
  if (face == 0) return normalize(vec3(1.0, -v, -u));
  if (face == 1) return normalize(vec3(-1.0, -v, u));
  if (face == 2) return normalize(vec3(u, 1.0, v));
  if (face == 3) return normalize(vec3(u, -1.0, -v));
  if (face == 4) return normalize(vec3(u, -v, 1.0));
  return normalize(vec3(-u, -v, -1.0));
}

void main() {
  int face = int(probe_blend_info.params.x + 0.5);
  float lod = probe_blend_info.params.y;
  vec3 axis = FaceDirection(face, v_uv);
  vec3 first = textureLod(first_texture, axis, lod).rgb;
  vec3 second = textureLod(second_texture, axis, lod).rgb;
  frag_color = vec4(mix(first, second, probe_blend_info.params.z), 1.0);
}
