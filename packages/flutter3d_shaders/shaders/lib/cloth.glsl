// Cloth — D49, `LightingModel.cloth`: velvet, felt, canvas, a sofa's weave.
//
// No metal and no GGX highlight: what a fabric reflects is the light its
// fibres scatter at grazing angles, the Charlie sheen of Estevez and Kulla
// with Neubelt and Pettineo's visibility, over a Lambert base. With a
// subsurface colour, the base wraps past the terminator and takes that
// colour where it does, the light the weave carries round a fold — the
// form Filament's cloth model gives, energy-conserving wrap and all.
//
// The sheen's roughness is the material's roughness; its colour is
// `sheenColor`, multiplied by the square root of the base colour as far as
// `sheenFromAlbedo` says, so a red velvet shines a paler red by default.
#ifndef CLOTH_GLSL_
#define CLOTH_GLSL_

#include <lib/lit_models.glsl>

/// The model's own block, through the slot table — D21.
uniform ClothInfo {
  /// The sheen's colour, or its tint over the base colour's root.
  vec3 sheenColor;
  /// How far the sheen follows the base colour: one is `sheenColor` times
  /// its square root, nought is `sheenColor` alone.
  float sheenFromAlbedo;
  /// The colour light takes wrapping past the terminator; black for none.
  vec3 subsurfaceColor;
}
cloth;

vec3 g_sheen_color = vec3(0.0);
float g_sheen_roughness = 0.5;

bool ClothWraps() { return dot(cloth.subsurfaceColor, vec3(1.0)) > 0.0; }

vec3 ShadeBothSides(Surface s, LightSample front, LightSample back,
                    float cosine, float visibility) {
  float n_dot_l = max(cosine, 0.0);
  // Wrapped by half, divided by (1 + w)² so the light it adds round the
  // terminator is the light it takes from the lit side.
  float wrapped = ClothWraps() ? max((cosine + 0.5) / 2.25, 0.0) : n_dot_l;
  vec3 diffuse = s.albedo * wrapped;
  if (ClothWraps()) {
    diffuse *= clamp(cloth.subsurfaceColor + vec3(n_dot_l), 0.0, 1.0);
  }
  vec3 sheen = vec3(0.0);
  if (front.n_dot_l > 0.0) {
    float facing = clamp(dot(s.n, front.l), 0.0, 1.0);
    sheen = g_sheen_color * LmCharlie(g_sheen_roughness, front.n_dot_h) *
            LmNeubelt(s.n_dot_v, facing) * frag_info.material.w *
            front.n_dot_l * kPi;
  }
  return (diffuse + sheen) * visibility;
}

void main() {
  Surface s = ReadSurface();
  ApplyCommonMaps(s);
  ApplyMetallicRoughnessMap(s);
  g_sheen_roughness = clamp(s.roughness, 0.07, 1.0);
  g_sheen_color = cloth.sheenColor *
                  mix(vec3(1.0), sqrt(max(s.albedo, vec3(0.0))),
                      clamp(cloth.sheenFromAlbedo, 0.0, 1.0));

  float indirectOcclusion = IndirectOcclusion(s);
  vec3 ambient = s.albedo * LmIrradiance(s, s.n) * indirectOcclusion;
  // The sheen of the environment: the lobe's albedo at this view, of the
  // environment seen through it.
  ambient += g_sheen_color * LmSheenAlbedo(g_sheen_roughness, s.n_dot_v) *
             (LmLevels() > 0.0
                  ? LmPrefiltered(reflect(-s.v, s.n), g_sheen_roughness)
                  : s.ambient) *
             frag_info.material.w * indirectOcclusion;
  ambient += s.albedo * SampleLightmap() * indirectOcclusion;

  vec3 lit = AccumulateLightsBothSides(s) * DirectOcclusion(s) + ambient +
             s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // CLOTH_GLSL_
