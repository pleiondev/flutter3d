// Hair — D49, `LightingModel.hair`: hair cards, fur shells, a brush's
// bristles, brushed thread.
//
// A strand reflects along its length, not off a surface: Kajiya and Kay's
// strand lighting with Scheuermann's two highlights ("Hair Rendering and
// Shading", GDC 2004). The first, white, is the light off the cuticle,
// shifted towards the tip; the second, coloured by the hair, is the light
// that went into the strand and out again, shifted towards the root and
// broader. Both are shifted along the normal by their own amount, since a
// cuticle's scales tilt the strand's surface. The diffuse wraps a quarter
// of the way round, as light through a mass of strands does, and a light
// behind the hair shines through its edges (`transmission`).
//
// The strand runs along the mesh's tangent, or its bitangent where the
// cards were laid out the other way round (`alongBitangent`). The
// highlights' width is the material's roughness.
#ifndef HAIR_GLSL_
#define HAIR_GLSL_

#include <lib/lit_models.glsl>

/// The model's own block, through the slot table — D21.
uniform HairInfo {
  /// The cuticle's highlight colour.
  vec3 primaryTint;
  /// How far the cuticle's highlight is shifted along the normal.
  float primaryShift;
  /// The second highlight's colour, over the hair's own.
  vec3 secondaryTint;
  /// How far the second highlight is shifted along the normal.
  float secondaryShift;
  /// How much of a light behind the hair shines through it.
  float transmission;
  /// One when the strands run along the bitangent rather than the tangent.
  float alongBitangent;
}
hair;

vec3 g_strand = vec3(1.0, 0.0, 0.0);
float g_exponent = 64.0;

/// The highlight of a strand running along [t], of [exponent].
float StrandHighlight(vec3 t, vec3 v, vec3 l, float exponent) {
  vec3 h = normalize(l + v);
  float t_dot_h = dot(t, h);
  float sin_th = sqrt(max(1.0 - t_dot_h * t_dot_h, 0.0));
  return smoothstep(-1.0, 0.0, t_dot_h) * pow(sin_th, exponent);
}

vec3 ShadeBothSides(Surface s, LightSample front, LightSample back,
                    float cosine, float visibility) {
  float wrapped = clamp(cosine * 0.75 + 0.25, 0.0, 1.0);
  vec3 color = s.albedo * wrapped;
  vec3 t1 = normalize(g_strand + s.n * hair.primaryShift);
  vec3 t2 = normalize(g_strand + s.n * hair.secondaryShift);
  vec3 highlights =
      hair.primaryTint * StrandHighlight(t1, s.v, front.l, g_exponent) +
      hair.secondaryTint * s.albedo *
          StrandHighlight(t2, s.v, front.l, g_exponent * 0.25);
  color += highlights * (0.5 * wrapped * frag_info.material.w);
  float through = clamp(dot(s.v, -front.l), 0.0, 1.0);
  color += s.albedo * (hair.transmission * pow(through, 8.0));
  return color * visibility;
}

void main() {
  Surface s = ReadSurface();
  ApplyCommonMaps(s);
  ApplyMetallicRoughnessMap(s);
  g_strand = LmStrand(s, hair.alongBitangent > 0.5);
  float alpha = max(s.roughness * s.roughness, 1e-3);
  g_exponent = clamp(2.0 / (alpha * alpha) - 2.0, 4.0, 512.0);

  float indirectOcclusion = IndirectOcclusion(s);
  vec3 ambient = (s.albedo * LmIrradiance(s, s.n) +
                  hair.primaryTint *
                      LmSpecularAmbient(s, vec3(0.046), s.roughness) *
                      frag_info.material.w) *
                 indirectOcclusion;
  ambient += s.albedo * SampleLightmap() * indirectOcclusion;

  vec3 lit = AccumulateLightsBothSides(s) * DirectOcclusion(s) + ambient +
             s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // HAIR_GLSL_
