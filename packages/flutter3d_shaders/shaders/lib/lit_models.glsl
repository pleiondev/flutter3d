// What the subsurface, cloth, hair, terrain and grass models share — D49,
// D50: the lobes they are built from, the environment they are lit by, and a
// light loop that hands a model the light behind the surface as well as the
// light in front of it.
//
// **Why a loop of their own.** `AccumulateLights` skips every light behind
// the surface and multiplies what is left by `n·l`, which is right for a
// surface that light does not pass through and wrong for each of these: the
// glow of an ear lit from behind, the wrapped falloff of felt, a strand lit
// along its length, a blade of grass with the sun behind it. So each model
// here answers one light as a whole — both sides, its own cosine — and the
// loop multiplies by the radiance and the shadow alone.
//
// The light behind is sampled as the light in front is, with the normal
// turned round: `SampleLight` already knows every kind of light, the panel's
// one emitting face and form factor included, and asked of the far side it
// answers the far side's cosine. Twice the sampling, on the models that need
// it and on no other.
//
// The metal-rough model's split-sum table is read here too (`F3D_LTC`), so
// these models reflect the environment with the same numbers `pbr.glsl` does.
// A model that reflects no environment and integrates no panel (grass)
// defines `F3D_NO_LTC` first: declared and unread, the table is dropped from
// the Metal function while the reflection still lists it, and a browser's
// program still declares it with nothing bound.
#ifndef F3D_NO_LTC
#define F3D_LTC
#endif
#ifndef LIT_MODELS_GLSL_
#define LIT_MODELS_GLSL_

#include <lib/material_maps.glsl>
#include <lib/shadow.glsl>
#include <lib/shading_constants.glsl>

/// The environment, convolved by roughness, as `pbr.glsl` declares it; a
/// one-texel cube when the scene has none, and `frame_params.w` nought.
uniform samplerCube environment_texture;

/// The least perceptual roughness a GGX lobe is evaluated at — `pbr.glsl`'s
/// `kMinGgxRoughness`, for its reason.
const float kLmMinRoughness = 0.045;

float LightVisibility(Surface s, LightSample light, int index) {
  return ShadowFactor(s, light, index);
}

// A model lit from its front alone — the terrain — defines
// `F3D_FRONT_LIGHTS_ONLY`, writes its own `ShadeLight` and gathers through
// the engine's `AccumulateLights`; everything else here is shared.
#ifndef F3D_FRONT_LIGHTS_ONLY
/// One light as the model answers it, from both sides: [front] sampled on
/// the surface's normal, [back] on the normal turned round, and [cosine]
/// the signed cosine to the light — `front.n_dot_l` where the light is in
/// front, minus `back.n_dot_l` where it is behind. [visibility] is the
/// shadow the light in front would cast, which the model applies itself: a
/// shadow map knows nothing of sides, and light that passed through a thin
/// leaf is not shadowed by the leaf. What it returns the loop multiplies by
/// the light's radiance and by nothing else. Defined by each stage.
vec3 ShadeBothSides(Surface s, LightSample front, LightSample back,
                    float cosine, float visibility);

/// Never called by these stages: the prototype `surface.glsl` declares has
/// to be satisfied, and [AccumulateLightsBothSides] is the loop they use.
vec3 ShadeLight(Surface s, LightSample light) {
  return ShadeBothSides(s, light, light, light.n_dot_l, 1.0);
}

/// Every active light, in front of the surface and behind it, through
/// [ShadeBothSides], which is handed the shadow rather than multiplied by
/// it.
vec3 AccumulateLightsBothSides(Surface s) {
  vec3 total = vec3(0.0);
  int count = LightCount();
  Surface turned = s;
  turned.n = -s.n;
  for (int i = 0; i < kTotalLights; i++) {
    if (i >= count) break;
    LightSample front = SampleLight(i, s);
    LightSample back = SampleLight(i, turned);
    if (front.n_dot_l <= 0.0 && back.n_dot_l <= 0.0) continue;
    light_transmittance = vec3(1.0);
    float visibility = LightHasShadow(i)
        ? LightVisibility(s, front, i) *
              PointShadowFactor(v_world_position, s.n, i)
        : 1.0;
    float cosine = front.n_dot_l > 0.0 ? front.n_dot_l : -back.n_dot_l;
    total += ShadeBothSides(s, front, back, cosine, visibility) *
             front.radiance * light_transmittance;
  }
  return total;
}
#endif  // F3D_FRONT_LIGHTS_ONLY

/// The GGX distribution — `pbr.glsl`'s `D_GGX`.
float LmGgx(float n_dot_h, float alpha) {
  float a = n_dot_h * alpha;
  float k = alpha / max(1.0 - n_dot_h * n_dot_h + a * a, 1e-7);
  return k * k * (1.0 / kPi);
}

/// Height-correlated Smith visibility — `pbr.glsl`'s `V_SmithGGXCorrelated`.
float LmSmith(float n_dot_v, float n_dot_l, float alpha) {
  float a2 = alpha * alpha;
  float lambda_v = n_dot_l * sqrt(n_dot_v * n_dot_v * (1.0 - a2) + a2);
  float lambda_l = n_dot_v * sqrt(n_dot_l * n_dot_l * (1.0 - a2) + a2);
  return 0.5 / max(lambda_v + lambda_l, 1e-5);
}

/// Schlick's Fresnel towards one at grazing.
vec3 LmSchlick(vec3 f0, float v_dot_h) {
  float f = pow(1.0 - v_dot_h, 5.0);
  return f0 + (vec3(1.0) - f0) * f;
}

/// The Charlie sheen distribution of Estevez and Kulla — `pbr.glsl`'s
/// `D_Charlie`, `sin²θ` floored for a half float's sake.
float LmCharlie(float roughness, float n_dot_h) {
  float inv_alpha = 1.0 / (roughness * roughness);
  float sin2h = max(1.0 - n_dot_h * n_dot_h, 0.0078125);
  return (2.0 + inv_alpha) * pow(sin2h, inv_alpha * 0.5) / (2.0 * kPi);
}

/// Neubelt and Pettineo's visibility for cloth.
float LmNeubelt(float n_dot_v, float n_dot_l) {
  return 1.0 / max(4.0 * (n_dot_l + n_dot_v - n_dot_l * n_dot_v), 1e-4);
}

#ifdef F3D_LTC
/// The split-sum scale and bias for GGX at [roughness] and [n_dot_v], read
/// from the LTC table's second half — `pbr.glsl`'s `EnvBrdf`.
vec2 LmEnvBrdf(float roughness, float n_dot_v) {
  vec2 dfg = textureLod(ltc_texture,
                        LtcUv(clamp(roughness, 0.0, 1.0),
                              sqrt(clamp(1.0 - n_dot_v, 0.0, 1.0)), 1.0),
                        0.0)
                 .xy;
  return vec2(dfg.x - dfg.y, dfg.y);
}

/// The Charlie sheen's directional albedo at [roughness] and [n_dot_v], from
/// the same table's spare lane, as the layered stage reads it.
float LmSheenAlbedo(float roughness, float n_dot_v) {
  return textureLod(ltc_texture,
                    LtcUv(clamp(roughness, 0.0, 1.0),
                          sqrt(clamp(1.0 - n_dot_v, 0.0, 1.0)), 1.0),
                    0.0)
      .z;
}

#endif  // F3D_LTC

/// The environment's level count; nought when the scene has none.
float LmLevels() { return frag_info.frame_params.w; }

/// The light arriving from everywhere along [direction]: the environment's
/// roughest level at the ambient strength where there is an environment, the
/// flat hemisphere `ReadSurface` left in `s.ambient` where there is not.
vec3 LmIrradiance(Surface s, vec3 direction) {
  float levels = LmLevels();
  return levels > 0.0
             ? textureLod(environment_texture, direction, levels).rgb *
                   frag_info.material.z
             : s.ambient;
}

/// The environment seen along [direction] through a lobe of [roughness], at
/// the ambient strength; nothing without an environment, since the flat
/// hemisphere has no reflection in it.
vec3 LmPrefiltered(vec3 direction, float roughness) {
  float levels = LmLevels();
  return levels > 0.0 ? textureLod(environment_texture, direction,
                                   clamp(roughness, 0.0, 1.0) * levels)
                                .rgb *
                            frag_info.material.z
                      : vec3(0.0);
}

#ifdef F3D_LTC
/// A dielectric's or a metal's reflection of the environment by the split
/// sum: [f0] at normal incidence, through [roughness].
vec3 LmSpecularAmbient(Surface s, vec3 f0, float roughness) {
  vec2 ab = LmEnvBrdf(roughness, s.n_dot_v);
  return LmPrefiltered(reflect(-s.v, s.n), roughness) * (f0 * ab.x + ab.y);
}
#endif  // F3D_LTC

/// The unit direction along the surface a strand or a blade runs in: the
/// interpolated tangent, or the bitangent when [along_bitangent], made
/// perpendicular to the normal. A mesh without tangents gets a direction
/// of its own across the normal rather than a NaN.
vec3 LmStrand(Surface s, bool along_bitangent) {
  vec3 t = v_tangent.xyz - s.n * dot(s.n, v_tangent.xyz);
  if (along_bitangent && dot(t, t) > 1e-12) {
    t = cross(s.n, normalize(t)) * (v_tangent.w < 0.0 ? -1.0 : 1.0);
  }
  if (dot(t, t) <= 1e-12) {
    vec3 up = abs(s.n.y) < 0.999 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    t = cross(up, s.n);
  }
  return normalize(t);
}

#endif  // LIT_MODELS_GLSL_
