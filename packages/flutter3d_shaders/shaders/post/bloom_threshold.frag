#version 460 core

// First step of the bloom chain: keep what is brighter than the threshold, at
// half resolution.
//
// The downsample and the threshold are one pass because the threshold has to
// happen *before* the blur — thresholding blurred pixels would spread the
// dimmer parts of a highlight into the bloom as well — and doing it while
// already reading four texels costs nothing extra.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D source_texture;

uniform BloomInfo {
  /// x: 1/width, y: 1/height of the SOURCE texture. z: threshold. w: knee.
  vec4 params;

  /// `A1`, here and nowhere else in the chain (the step up reads its own
  /// `tint`, the same member under the same name). x: one when each of the
  /// four pixels is thresholded on its own and averaged plainly —
  /// `BloomSettings.fireflySuppression`. y: the luminance what passes rolls
  /// off towards, nought for none — `BloomSettings.highlight`. z, w unused.
  vec4 tint;
}
bloom_info;

/// [c], or black where any channel of it is NaN or infinite.
///
/// **The bloom chain's one way in, guarded.** Every later step averages
/// neighbours, so one NaN texel in the HDR frame — a normal of length nought
/// divided by itself, an overflow in a half-float target — would spread down
/// the chain and back up it into a square of black or white the size of the
/// widest level. Here, at the first read, it costs three comparisons and is
/// left out: the pixel itself still shows whatever the scene wrote, and the
/// glow around it is the glow of its neighbours.
///
/// **One comparison that a NaN fails, asked the right way round.** Not
/// `isnan` and not the bits, for the reason `NonFinite` in
/// `lib/surface.glsl` gives (WGSL has no `isNan`, `impellerc`'s GLSL ES has
/// no bit casts); and not `c != c` either, which a shader compiler working
/// under fast arithmetic — Metal's by default, under ANGLE in Chrome — is
/// free to fold to false, and did: the conformance check found the NaN
/// spread on WebGL2 on a Mac. `abs(c) < 3e38` is a comparison with a
/// constant the compiler cannot answer for it, and a NaN answers false.
vec3 Finite(vec3 c) {
  return all(lessThan(abs(c), vec3(3.0e38))) ? c : vec3(0.0);
}

/// Rec. 709 luma, which is what "how bright does this look" means.
float Luminance(vec3 color) {
  return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

/// What of [color] passes the threshold, with its soft knee, then rolled off
/// towards the highlight when there is one.
///
/// A soft knee rather than a hard step: a hard cut makes the bloom appear and
/// disappear along a visible contour as a highlight brightens through the
/// threshold.
vec3 Threshold(vec3 color) {
  float threshold = bloom_info.params.z;
  float knee = max(bloom_info.params.w, 1e-4);
  float brightness = Luminance(color);
  float soft = clamp(brightness - threshold + knee, 0.0, 2.0 * knee);
  soft = soft * soft / (4.0 * knee);
  float contribution =
      max(soft, brightness - threshold) / max(brightness, 1e-4);
  vec3 passed = color * contribution;
  // `A1`'s highlight: `h / (h + luma)`, so a pixel far above it adds about
  // `h` and one well below it what it always did. Nought is off, and then
  // the multiply is by exactly one.
  float highlight = bloom_info.tint.y;
  float rolled = highlight / (highlight + Luminance(passed));
  return passed * (highlight > 0.0 ? rolled : 1.0);
}

void main() {
  vec2 texel = bloom_info.params.xy;

  // A four-tap box at the corners of the source pixel quad: a plain single tap
  // would alias a one-pixel specular highlight in and out of existence as the
  // camera moves, which reads as flickering rather than as bloom.
  //
  // **Weighted by Karis's `1 / (1 + luma)`**, as Jimenez's bloom chain does
  // on its first step down and nowhere after (Jimenez, "Next Generation Post
  // Processing in Call of Duty: Advanced Warfare", SIGGRAPH 2014). A plain average lets one
  // texel of a glossy floor's highlight, a hundred times brighter than its
  // neighbours, own the whole quad, and it flickers as it crosses texels —
  // "fireflies". The weight takes the energy of a lone outlier down to about
  // its neighbours' and leaves a uniformly bright quad an exact average.
  vec3 s0 = Finite(texture(source_texture, v_uv + texel * vec2(-0.5, -0.5)).rgb);
  vec3 s1 = Finite(texture(source_texture, v_uv + texel * vec2(0.5, -0.5)).rgb);
  vec3 s2 = Finite(texture(source_texture, v_uv + texel * vec2(-0.5, 0.5)).rgb);
  vec3 s3 = Finite(texture(source_texture, v_uv + texel * vec2(0.5, 0.5)).rgb);
  //
  // **Unless `BloomSettings.fireflySuppression` is on — `A1`.** The weight is
  // what makes a speck's glow depend on where it lands: filling one quad it
  // passes whole, straddling four it is weighted below the threshold in
  // each, and a moving glint flashes. On, each pixel is thresholded (and
  // rolled off by the highlight) on its own and the quad averaged plainly,
  // so a pixel adds the same glow whichever quad holds it.
  if (bloom_info.tint.x > 0.5) {
    frag_color = vec4(
        (Threshold(s0) + Threshold(s1) + Threshold(s2) + Threshold(s3)) * 0.25,
        1.0);
    return;
  }
  float w0 = 1.0 / (1.0 + Luminance(s0));
  float w1 = 1.0 / (1.0 + Luminance(s1));
  float w2 = 1.0 / (1.0 + Luminance(s2));
  float w3 = 1.0 / (1.0 + Luminance(s3));
  vec3 color = (s0 * w0 + s1 * w1 + s2 * w2 + s3 * w3) / (w0 + w1 + w2 + w3);

  frag_color = vec4(Threshold(color), 1.0);
}
