// The grass stage's vertex half — D50: a blade bent by the wind, and blades
// thinned out and shrunk away with distance. `grass.vert` and
// `grass_instanced.vert` both move their vertices through [GrassMove].
//
// **The bend grows with the square of the height**, so the root stays put
// and the tip goes furthest, and the tip drops a little as it leans, so a
// blade keeps about its length. The push is a ripple running downwind —
// the root's place along the wind sets its phase, so neighbouring blades
// move together and far ones do not — plus a slower gust field, wider than
// a blade's ripple, rolling across the field.
//
// **Thinning is per blade, and only an instanced blade has one.** A blade
// is kept while a hash of its root is below what is left of the field at
// that distance, and a kept blade shrinks towards its root as the field
// ends, so the far grass grows sparse and short rather than vanishing at a
// line. A mesh of many blades drawn as one has no root per blade to hash,
// and only shrinks.
#ifndef GRASS_WIND_GLSL_
#define GRASS_WIND_GLSL_

#include <lib/grass_block.glsl>

/// Where the material's vertex stage is projected from: the matrix of the
/// pass drawing, scene, pre-draw or shadow, so a blade casts the shadow of
/// where it sways.
uniform MaterialVertexInfo {
  mat4 view_projection;
}
material_vertex_info;

/// A number from nought to one that is the same for every vertex of the
/// blade standing at [root], and unrelated between blades.
float GrassHash(vec3 root) {
  vec2 p = mod(root.xz, 1024.0);
  return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

/// [world] moved by the wind and the distance: [foot] is the point under the
/// vertex at the blade's root, [along] how far up the blade it is, nought to
/// one, [blade] the blade's own root, and [thins] whether that root is the
/// blade's alone and so may be thinned out.
vec3 GrassMove(vec3 world, vec3 foot, float along, vec3 blade, bool thins) {
  vec2 aim = grass.wind.xy;
  float aimLength = length(aim);
  vec2 dir = aimLength > 1e-6 ? aim / aimLength : vec2(1.0, 0.0);
  float travel = dot(blade.xz, dir);
  float phase = travel * grass.gust.x - grass.time * grass.wind.w;
  float field =
      0.5 + 0.5 * sin(travel / max(grass.gust.z, 1e-3) -
                      grass.time * grass.wind.w * 0.25);
  float push = grass.wind.z * (0.5 + 0.5 * sin(phase) + grass.gust.y * field);
  float bend = along * along;
  vec3 moved = world + vec3(dir.x, 0.0, dir.y) * (push * bend);
  moved.y -= 0.5 * push * push * bend / max(grass.bladeHeight, 1e-3);

  float scale = 1.0;
  if (grass.lod.y > grass.lod.x) {
    float left = 1.0 - smoothstep(grass.lod.x, grass.lod.y,
                                  distance(blade, grass.eye));
    float kept = thins ? (GrassHash(blade) < left ? 1.0 : 0.0) : 1.0;
    scale = kept * clamp(left * 2.0, 0.0, 1.0);
  }
  return foot + (moved - foot) * scale;
}

#endif  // GRASS_WIND_GLSL_
