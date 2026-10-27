#version 460 core

// A depth-aware blur over the occlusion buffer — `gfx-32n`.
//
// **Why the occlusion needs one and the composite cannot give it.** The
// composite already averages a 2x2, and that is not a blur: the occlusion
// pass rotates its kernel by the parity of the pixel and the 2x2 averages
// exactly that pattern away. Widening it would smear the contact shadows the
// pass exists to draw, and the two are sized to each other on purpose. So the
// quality has to come from somewhere else, and that somewhere is a pass of
// its own over the occlusion buffer, before the composite reads it.
//
// **Depth-aware, because occlusion is the one signal a blur must not spread
// across a silhouette.** A plain blur pulls the dark of a corner out past the
// object that made it, which reads as a halo around every shape — the
// artefact that makes people switch ambient occlusion off. Each tap is
// weighted by how close its depth is to the centre's, so a tap on the other
// side of an edge contributes nothing.
//
// Depth comes from the surface buffer's alpha, which carries view-axis
// distance in metres — the same channel `ssao.frag` reconstructs positions
// from, and the reason this pass needs no depth attachment of its own.
//
// All four channels, since `L5`: the occlusion methods write their one number
// four times over, and the indirect one puts its light in rgb and what is left
// open in a, so a blur of the whole texel smooths both at once.

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D ao_texture;
uniform sampler2D surface_texture;

uniform SsaoBlurInfo {
  // x, y: one texel of the occlusion buffer. z: how many taps to each side,
  // 0 for none. w: how much difference in depth, in metres, halves a tap's
  // weight.
  vec4 params;
}
blur_info;

#ifdef IMPELLER_TARGET_OPENGLES
/// Tap [s] of the four [offset] texels out: right, left, down, up.
///
/// The array the other targets keep is written out here because GLSL ES 1.00
/// has no array constructor, and the zero `impellerc` starts every local
/// array from is written as one — `lib/polygon.glsl` says more.
vec2 BlurStep(int s, float offset) {
  if (s == 0) return vec2(blur_info.params.x * offset, 0.0);
  if (s == 1) return vec2(-blur_info.params.x * offset, 0.0);
  if (s == 2) return vec2(0.0, blur_info.params.y * offset);
  return vec2(0.0, -blur_info.params.y * offset);
}
#endif

void main() {
  float taps = blur_info.params.z;
  vec4 centre = texture(ao_texture, v_uv);
  if (taps < 1.0) {
    frag_color = centre;
    return;
  }

  float centreDepth = texture(surface_texture, v_uv).a;
  float falloff = max(blur_info.params.w, 1e-4);

  vec4 total = centre;
  float weightSum = 1.0;
  // Bounded at eight to each side whatever the uniform says, the same rule
  // `ssao.frag`'s own sample loop keeps: a loop a uniform can lengthen
  // without limit is a hang rather than a slow frame.
  for (int i = 1; i <= 8; i++) {
    if (float(i) > taps) break;
    float offset = float(i);
#ifndef IMPELLER_TARGET_OPENGLES
    vec2 steps[4];
    steps[0] = vec2(blur_info.params.x * offset, 0.0);
    steps[1] = vec2(-blur_info.params.x * offset, 0.0);
    steps[2] = vec2(0.0, blur_info.params.y * offset);
    steps[3] = vec2(0.0, -blur_info.params.y * offset);
#endif

    for (int s = 0; s < 4; s++) {
#ifdef IMPELLER_TARGET_OPENGLES
      vec2 at = v_uv + BlurStep(s, offset);
#else
      vec2 at = v_uv + steps[s];
#endif
      float depth = texture(surface_texture, at).a;
      // A tap across a silhouette is a tap from another surface, and the
      // whole reason this is depth-aware is that it must not count. The
      // weight falls off with the difference rather than cutting at a
      // threshold, so a curved surface does not band where the cut would be.
      // Relative to the centre's own depth, as XeGTAO's denoiser: a
      // difference that is a silhouette a metre away is one pixel's worth of
      // a floor at twenty.
      float closeness =
          exp(-abs(depth - centreDepth) / (falloff * max(centreDepth, 1e-3)));
      // And further taps count for less, which is what makes this a blur
      // rather than a box.
      float weight = closeness / offset;
      total += texture(ao_texture, at) * weight;
      weightSum += weight;
    }
  }

  frag_color = total / weightSum;
}
