// The grass stage's fragment half — D50, `LightingModel.grass`, for
// `lighting/grass.frag` and its debug twin.
//
// A blade is thin: it is lit on the side facing the light, and the light
// behind it comes through, greener for having passed through the leaf
// (`translucency`), most of all looking into the light. That light is
// shadowed only in part, for the subsurface model's reason — the shadow
// map sees the blade itself between its far side and the light. The base
// colour runs from `rootColor` at the root to `tipColor` at the tip along
// the texture coordinate's v, so one blade mesh draws a field that is dark
// at the ground and bright at the top. A faint, broad highlight of the
// material's roughness, as on a leaf.
#ifndef GRASS_GLSL_
#define GRASS_GLSL_

// No environment reflection and no panel integral here: see lit_models.
#define F3D_NO_LTC
#include <lib/lit_models.glsl>
#include <lib/grass_block.glsl>

vec3 ShadeBothSides(Surface s, LightSample front, LightSample back,
                    float cosine, float visibility) {
  vec3 color = vec3(0.0);
  if (front.n_dot_l > 0.0) {
    float lobe = max(s.roughness, kLmMinRoughness);
    float alpha = lobe * lobe;
    vec3 f = LmSchlick(vec3(kDielectricF0), front.v_dot_h);
    vec3 specular = LmGgx(front.n_dot_h, alpha) *
                    LmSmith(s.n_dot_v, front.n_dot_l, alpha) * f *
                    frag_info.material.w;
    color = (s.albedo * (vec3(1.0) - f) / kPi + specular) * kPi *
            front.n_dot_l * visibility;
  }
  float through = clamp(dot(s.v, -front.l), 0.0, 1.0);
  float behind = max(-cosine, 0.0) * (0.5 + 0.5 * through * through);
  return color + s.albedo * s.albedo *
                     (clamp(grass.translucency, 0.0, 1.0) * behind *
                      mix(visibility, 1.0, 0.5));
}

void main() {
  Surface s = ReadSurface();
  ApplyCommonMaps(s);
  ApplyMetallicRoughnessMap(s);
  s.albedo *= mix(grass.rootColor, grass.tipColor,
                  clamp(v_texcoord.y, 0.0, 1.0));

  float indirectOcclusion = IndirectOcclusion(s);
  vec3 ambient = s.albedo *
                 (LmIrradiance(s, s.n) +
                  s.albedo * LmIrradiance(s, -s.n) *
                      (0.5 * clamp(grass.translucency, 0.0, 1.0))) *
                 indirectOcclusion;
  ambient += s.albedo * SampleLightmap() * indirectOcclusion;

  vec3 lit = AccumulateLightsBothSides(s) * DirectOcclusion(s) + ambient +
             s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // GRASS_GLSL_
