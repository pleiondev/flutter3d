#version 460 core

// The `ShadowCatcher` lighting model: a surface that shows nothing but the
// shadows falling on it — `LightingModel.shadowCatcher`.
//
// **What a product on a page stands on.** A floor drawn as a floor covers
// the page behind the viewer; with no floor the product floats. This one is
// see-through wherever the lights reach it and darkens where something
// stands between it and a light, by the share of the light that is missing:
// the shadow, and nothing of the floor.
//
// **The share of the light, not of the brightness.** For each light the
// surface faces, what would arrive with nothing in the way is summed beside
// what arrives through the shadow maps; one minus their ratio is how much is
// in shadow, so a shadow from a dim fill light is faint and one from the key
// is deep, whatever the lights' colours. The base colour is the shadow's
// colour and its alpha the shadow's strength: black at one is a full shadow
// where every light is blocked. Ambient light, the environment and the
// lightmap play no part, since none of them casts.
//
// **Drawn blended**: the coverage is alpha, so a material in this model
// takes `MaterialAlphaMode.blend`, and the colour is premultiplied by it as
// every blended stage's is. Drawn opaque it is a floor of the shadow colour.
// Not material_maps.glsl: the catcher reads no map but the base colour, and
// a map declared and unread is dropped from the Metal function while the
// reflection still lists it.
#include <lib/shadow.glsl>

float LightVisibility(Surface s, LightSample light, int index) {
  return ShadowFactor(s, light, index);
}

// Not called: the loop below asks for visibility alone.
vec3 ShadeLight(Surface s, LightSample light) { return vec3(1.0); }

float CatcherLuminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void main() {
  Surface s = ReadSurface();
  float open = 0.0;
  float reached = 0.0;
  int count = LightCount();
  for (int i = 0; i < kTotalLights; i++) {
    if (i >= count) break;
    LightSample light = SampleLight(i, s);
    if (light.n_dot_l <= 0.0) continue;
    light_transmittance = vec3(1.0);
    float strength = CatcherLuminance(light.radiance) * light.n_dot_l;
    // As `AccumulateLights` asks it, so the catcher darkens exactly where a
    // lit surface would.
    float visibility = LightHasShadow(i)
        ? LightVisibility(s, light, i) *
              PointShadowFactor(v_world_position, s.n, i)
        : 1.0;
    open += strength;
    reached += strength * max(visibility, 0.0) *
               CatcherLuminance(light_transmittance);
  }
  float shadow = open > 0.0 ? clamp(1.0 - reached / open, 0.0, 1.0) : 0.0;
  WriteSurface(s.albedo, shadow * s.alpha, 1.0);
}
