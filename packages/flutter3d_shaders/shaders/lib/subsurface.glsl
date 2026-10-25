// Subsurface — D49, `LightingModel.subsurface`: skin, wax, jade, soap, a
// leaf, marble at its edges.
//
// The metal-rough model's lobes in front, and under them the light that
// went into the material and came out again: scattered back towards the
// lit side, and carried through to the far side, strongest looking into
// the light — an ear, a candle, a thumb over a torch. The form is
// Filament's subsurface model: `scatterPower` narrows the forward lobe,
// `thickness` says how much of the light gets through at all (nought a
// sheet of paper, one solid stone), and `subsurfaceColor` is what colour
// it comes out. A thickness map, the model's own texture, multiplies the
// thickness where the mesh is thinner in places than in others.
//
// The light carried through is shadowed only as far as the material is
// thick: the shadow map sees the body itself between its far side and the
// light, and a leaf or an ear would otherwise never glow in sunlight. A
// thin object therefore lets through the light of a lamp behind a wall
// beyond it, which is the price.
#ifndef SUBSURFACE_GLSL_
#define SUBSURFACE_GLSL_

#include <lib/lit_models.glsl>

/// The model's own block, through the slot table — D21.
uniform SubsurfaceInfo {
  /// The colour the light comes out of the material.
  vec3 subsurfaceColor;
  /// Nought to one: how much of the light is kept from coming through.
  float thickness;
  /// How narrow the lobe of light carried straight through is.
  float scatterPower;
}
subsurface;

/// The model's own texture: its red channel multiplies `thickness`. White,
/// and so no change, where the material names none.
uniform sampler2D material_thickness;

float g_thickness = 0.5;

vec3 ShadeBothSides(Surface s, LightSample front, LightSample back,
                    float cosine, float visibility) {
  float metallic = clamp(s.metallic, 0.0, 1.0);
  vec3 diffuseColor = s.albedo * (1.0 - metallic);
  vec3 color = vec3(0.0);
  if (front.n_dot_l > 0.0) {
    float lobe = max(s.roughness, kLmMinRoughness);
    float alpha = lobe * lobe;
    vec3 f0 = mix(vec3(kDielectricF0), s.albedo, metallic);
    vec3 f = LmSchlick(f0, front.v_dot_h);
    vec3 specular = LmGgx(front.n_dot_h, alpha) *
                    LmSmith(s.n_dot_v, front.n_dot_l, alpha) * f *
                    frag_info.material.w;
    color = (diffuseColor * (vec3(1.0) - f) / kPi + specular) * kPi *
            front.n_dot_l;
  }
  // From either side: forward scattering as a spherical Gaussian round the
  // direction away from the light, back scattering as a wrap the thickness
  // narrows.
  float through = clamp(dot(s.v, -front.l), 0.0, 1.0);
  float power = max(subsurface.scatterPower, 0.0);
  float forward = exp2(through * power - power);
  float backward = clamp(cosine * g_thickness + (1.0 - g_thickness), 0.0, 1.0) *
                   0.5;
  float scattered = mix(backward, 1.0, forward) * (1.0 - g_thickness);
  // The light through a thin body is not shadowed by that body: the thinner
  // it is, the less of the shadow the far side's light takes.
  return color * visibility + subsurface.subsurfaceColor * diffuseColor *
                                  scattered *
                                  mix(visibility, 1.0, 1.0 - g_thickness);
}

void main() {
  Surface s = ReadSurface();
  ApplyCommonMaps(s);
  ApplyMetallicRoughnessMap(s);
  g_thickness = clamp(subsurface.thickness *
                          texture(material_thickness, v_texcoord).r,
                      0.0, 1.0);

  float metallic = clamp(s.metallic, 0.0, 1.0);
  vec3 diffuseColor = s.albedo * (1.0 - metallic);
  vec3 f0 = mix(vec3(kDielectricF0), s.albedo, metallic);
  float indirectOcclusion = IndirectOcclusion(s);
  vec3 ambient = (diffuseColor * LmIrradiance(s, s.n) +
                  LmSpecularAmbient(s, f0, s.roughness)) *
                 indirectOcclusion;
  // What comes through from the environment behind: its light from the far
  // side, and what is seen straight through, as much as the thickness lets.
  vec3 behind = LmIrradiance(s, -s.n) +
                (LmLevels() > 0.0 ? LmPrefiltered(-s.v, s.roughness)
                                  : s.ambient);
  ambient += subsurface.subsurfaceColor * diffuseColor * behind *
             (0.5 * (1.0 - g_thickness)) * indirectOcclusion;
  ambient += diffuseColor * SampleLightmap() * indirectOcclusion;

  vec3 lit = AccumulateLightsBothSides(s) * DirectOcclusion(s) + ambient +
             s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // SUBSURFACE_GLSL_
