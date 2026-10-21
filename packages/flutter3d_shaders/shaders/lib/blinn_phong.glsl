// The `BlinnPhong` lighting model, for `lighting/blinn_phong.frag` and its opaque variant
// `lighting/blinn_phong_opaque.frag` — `A1.2`. A header rather than the stage itself
// so both stages are this text: the opaque one defines `F3D_OPAQUE` first,
// which takes the alpha cut's `discard` out of `ReadSurface`.

#ifndef BLINN_PHONG_GLSL_
#define BLINN_PHONG_GLSL_

// Blinn-Phong: diffuse plus a half-vector specular lobe.
//
// Not energy conserving and not physically based, but it is what most older
// engines shipped, and it stays useful for stylised looks where a controllable
// highlight matters more than correctness.
#include <lib/material_maps.glsl>
#include <lib/shadow.glsl>

float LightVisibility(Surface s, LightSample light, int index) {
  return ShadowFactor(s, light, index);
}

vec3 ShadeLight(Surface s, LightSample light) {
  // Map perceptual roughness onto a Phong exponent. The mapping is arbitrary;
  // it just has to feel monotonic as the roughness slider moves.
  float shininess = mix(256.0, 4.0, s.roughness);
  float specular = pow(light.n_dot_h, shininess) * frag_info.material.w;

  // The caller already dropped lights with N.L at zero, so no separate gate is
  // needed to keep the highlight off facing-away geometry.
  return s.albedo + vec3(specular);
}

void main() {
  Surface s = ReadSurface();
  ApplyCommonMaps(s);
  // Roughness drives the Phong exponent, so the ORM map does reach the
  // output here.
  ApplyMetallicRoughnessMap(s);
  vec3 ambient =
      s.albedo * (s.ambient + SampleLightmap()) * IndirectOcclusion(s);
  vec3 lit = AccumulateLights(s) * DirectOcclusion(s) + ambient + s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // BLINN_PHONG_GLSL_
