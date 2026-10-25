// Terrain layers — D50, `LightingModel.terrainLayers`: ground painted by
// height, by slope and by a mask, for `lighting/terrain_layers.frag` and its
// debug twin.
//
// Four layers, each a tint and a roughness over one tile of a two-by-two
// atlas (`material_layers`, the model's own texture; white where the
// material names none, so the tints alone draw). Layer nought is the
// ground everywhere; each of the other three lies over what is under it as
// far as its rule says — a band of heights and a band of slopes, each with
// a soft edge — or, as far as `soften.z` says, as far as the mask's channel
// for it says (`material_layer_mask`, red for layer one, green for two,
// blue for three, read at the mesh's own coordinate: a painted splat map).
// Rock on what is steep, snow on what is high and not too steep, and
// whatever a painter put where the rules say nothing.
//
// **Heights are scene heights plus `heightOffset`.** The scene is drawn
// relative to a floating origin, so an application that moves the origin
// sets `heightOffset` to the origin's height, and the snow line stays on the
// mountain.
//
// Lit as metal-rough with the layers' roughness, from the front alone: the
// ground lets no light through.
#ifndef TERRAIN_LAYERS_GLSL_
#define TERRAIN_LAYERS_GLSL_

#define F3D_FRONT_LIGHTS_ONLY
#include <lib/lit_models.glsl>

/// The model's own block, through the slot table — D21.
uniform TerrainLayersInfo {
  /// Each layer's tint in rgb and roughness in a; layer nought the ground.
  vec4 layer0;
  vec4 layer1;
  vec4 layer2;
  vec4 layer3;
  /// Layers one to three: the heights from x to y and the slopes, nought
  /// flat to one a wall, from z to w, where each lies.
  vec4 rule1;
  vec4 rule2;
  vec4 rule3;
  /// x: how many metres a height band's edge is softened over; y: the same
  /// for a slope band; z: nought the rules alone, one the mask alone.
  vec4 soften;
  /// x: metres one atlas tile covers on the ground; y: a tile's width in
  /// texels, which picks the level read from the atlas.
  vec4 atlas;
  /// Added to the scene height before the rules read it.
  float heightOffset;
}
terrain_layers;

/// The model's own textures: the layers' two-by-two atlas, and the mask.
uniform sampler2D material_layers;
uniform sampler2D material_layer_mask;

vec3 g_f0 = vec3(kDielectricF0);

vec3 ShadeLight(Surface s, LightSample light) {
  float lobe = max(s.roughness, kLmMinRoughness);
  float alpha = lobe * lobe;
  vec3 f = LmSchlick(g_f0, light.v_dot_h);
  vec3 specular = LmGgx(light.n_dot_h, alpha) *
                  LmSmith(s.n_dot_v, light.n_dot_l, alpha) * f *
                  frag_info.material.w;
  vec3 diffuseColor = s.albedo * (1.0 - clamp(s.metallic, 0.0, 1.0));
  return (diffuseColor * (vec3(1.0) - f) / kPi + specular) * kPi;
}

/// One where [x] lies inside [lo] to [hi], nought outside, each edge
/// softened over [soft] either side.
float TerrainBand(float x, float lo, float hi, float soft) {
  float s = max(soft, 1e-4);
  return smoothstep(lo - s, lo + s, x) * (1.0 - smoothstep(hi - s, hi + s, x));
}

/// Layer [index]'s texel of the atlas at the ground coordinate [ground], in
/// tiles, read at level [lod].
vec3 TerrainTile(int index, vec2 ground, float lod) {
  vec2 corner = vec2(float(index - (index / 2) * 2), float(index / 2)) * 0.5;
  // Half a texel inside the tile at the level read, so a bilinear tap never
  // reaches the tile beside it.
  float inset = 0.5 * exp2(lod) / max(terrain_layers.atlas.y * 2.0, 1.0);
  vec2 inTile = clamp(fract(ground) * 0.5, vec2(inset), vec2(0.5 - inset));
  return textureLod(material_layers, corner + inTile, lod).rgb;
}

/// Layer [index], of [tint] and [rule], laid over [albedo] and [roughness]
/// as far as its rule and its [mask] channel say.
void TerrainOver(inout vec3 albedo, inout float roughness, vec4 rule,
                 vec4 tint, float mask, int index, float height, float slope,
                 vec2 ground, float lod) {
  float ruled = TerrainBand(height, rule.x, rule.y, terrain_layers.soften.x) *
                TerrainBand(slope, rule.z, rule.w, terrain_layers.soften.y);
  float weight = clamp(
      mix(ruled, mask, clamp(terrain_layers.soften.z, 0.0, 1.0)), 0.0, 1.0);
  albedo = mix(albedo, tint.rgb * TerrainTile(index, ground, lod), weight);
  roughness = mix(roughness, tint.a, weight);
}

void main() {
  Surface s = ReadSurface();
  // Before the normal map: a slope is the ground's, not its pebbles'.
  float slope = 1.0 - clamp(s.n.y, 0.0, 1.0);
  float height = v_world_position.y + terrain_layers.heightOffset;
  // The ground coordinate in tiles, and how fast it moves across the screen:
  // the atlas level, taken here in uniform control flow, as WGSL requires.
  vec2 ground =
      v_world_position.xz / max(terrain_layers.atlas.x, 1e-4);
  vec2 dx = dFdx(ground);
  vec2 dy = dFdy(ground);
  float footprint = max(length(dx), length(dy)) * terrain_layers.atlas.y;
  float lod = max(log2(max(footprint, 1e-6)), 0.0);
  vec3 mask = texture(material_layer_mask, v_texcoord).rgb;

  ApplyCommonMaps(s);
  ApplyMetallicRoughnessMap(s);

  vec3 albedo = terrain_layers.layer0.rgb * TerrainTile(0, ground, lod);
  float roughness = terrain_layers.layer0.a;
  TerrainOver(albedo, roughness, terrain_layers.rule1, terrain_layers.layer1,
              mask.r, 1, height, slope, ground, lod);
  TerrainOver(albedo, roughness, terrain_layers.rule2, terrain_layers.layer2,
              mask.g, 2, height, slope, ground, lod);
  TerrainOver(albedo, roughness, terrain_layers.rule3, terrain_layers.layer3,
              mask.b, 3, height, slope, ground, lod);
  s.albedo *= albedo;
  s.roughness = clamp(roughness, 0.0, 1.0);
  float metallic = clamp(s.metallic, 0.0, 1.0);
  g_f0 = mix(vec3(kDielectricF0), s.albedo, metallic);

  vec3 diffuseColor = s.albedo * (1.0 - metallic);
  float indirectOcclusion = IndirectOcclusion(s);
  vec3 ambient = (diffuseColor * LmIrradiance(s, s.n) +
                  LmSpecularAmbient(s, g_f0, s.roughness)) *
                 indirectOcclusion;
  ambient += diffuseColor * SampleLightmap() * indirectOcclusion;

  vec3 lit = AccumulateLights(s) * DirectOcclusion(s) + ambient + s.emissive;
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, lit)) return;
#endif
  WriteSurface(lit, s.alpha, s.roughness);
}

#endif  // TERRAIN_LAYERS_GLSL_
