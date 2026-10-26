// The picking pass's body, shared by its two stages: `object_id.frag`, which
// writes the id alone, and `object_id_depth.frag`, which defines
// F3D_OBJECT_DEPTH and writes the surface's depth beside it into a second
// RGBA8 attachment. One body, so the two can never disagree about which
// fragments are there to be picked: a hole in a masked material and a part a
// section cut took away are discarded by the same lines in both.
//
// Includes lib/color.glsl rather than lib/surface.glsl for the reason
// `normals.frag` gives: merely declaring FragInfo would leave it visible to
// reflection while the compiled shader binds no buffer for it, and binding
// that phantom block is a native crash on Metal. This stage declares a block of
// its own and reads that.
//
// The surface buffer is left undeclared the way the shadow passes leave it —
// see `shadow_depth.frag` — and the depth stage declares its own output in the
// slot it would have taken.
#define F3D_NO_SURFACE_BUFFER
// No fog: shadow_depth.frag gives the reason.
#define F3D_NO_FOG
#include <lib/color.glsl>
#include <lib/clip.glsl>

// Declared after the header's inputs, so it takes the location every vertex
// stage gives it, after `v_lightmap_uv` — as a material that reads
// `instance` declares it.
in vec4 v_instance;

uniform IdInfo {
  /// xyz: the id, low byte first, each as a fraction of 255 — the batch's
  /// first when its copies are numbered. w: unused.
  vec4 id;

  /// x: the material's alpha cutoff, negative when it is not masked — the
  /// encoding `FragInfo.material2.x` uses. y: the tint's alpha, the
  /// `base_color.a` the scene pass multiplies the texel by. z: one when the
  /// draw's copies are numbered, nought otherwise. w: unused.
  vec4 mask;
}
id_info;

/// The same texture the scene pass reads, for the one thing it reads it for
/// here: where a masked material's alpha falls under its cutoff is a hole, and
/// a hole is where the thing behind it is on the screen.
uniform sampler2D base_color_texture;

#ifdef F3D_OBJECT_DEPTH
/// The second attachment: how far along the view axis the surface is, as
/// four bytes `Renderer.pick` reads back beside the id.
layout(location = 1) out vec4 frag_depth;

uniform PickDepthInfo {
  /// xyz: the eye of the view being drawn, in scene space. w: unused.
  vec4 eye;

  /// xyz: the view's forward axis, unit length. w: unused.
  vec4 forward;
}
pick_depth_info;

/// [depth] as a float the bytes of an RGBA8 texel carry exactly: the
/// exponent biased by 127 in alpha, the 23 bits of the mantissa below its
/// leading one in red, green and blue, low byte first. Nought in every byte
/// for a depth that is not above nought, which is the clear — "no surface".
///
/// **Arithmetic, not the bits.** `floatBitsToUint` would say it in a line,
/// and `impellerc`'s GLSL ES output has no bit casts (see `NonFinite` in
/// `lib/surface.glsl`). Every step here is exact in highp float: a division
/// by a power of two, a mantissa scaled to a whole number under 2^23, and
/// bytes split off it by powers of two.
vec4 EncodePickDepth(float depth) {
  if (!(depth > 0.0)) return vec4(0.0);
  float exponent = floor(log2(depth));
  float mantissa = depth / exp2(exponent);
  // log2 may round across a power of two; one step either way puts the
  // mantissa back in [1, 2).
  if (mantissa >= 2.0) {
    mantissa *= 0.5;
    exponent += 1.0;
  }
  if (mantissa < 1.0) {
    mantissa *= 2.0;
    exponent -= 1.0;
  }
  float biased = clamp(exponent + 127.0, 1.0, 254.0);
  float bits = floor((mantissa - 1.0) * 8388608.0);
  return vec4(mod(bits, 256.0),
              mod(floor(bits / 256.0), 256.0),
              floor(bits / 65536.0),
              biased) /
         255.0;
}
#endif  // F3D_OBJECT_DEPTH

void main() {
  // What the scene pass threw away, thrown away here too, before the write: a
  // click through a fence's hole has to answer with what is seen through it.
  // The alpha is the one `ReadSurface` computes — texel, tint, vertex colour —
  // or the two stages would disagree about where the hole is.
  float cutoff = id_info.mask.x;
  if (cutoff >= 0.0) {
    float alpha = texture(base_color_texture, v_texcoord).a *
                  id_info.mask.y * v_color.a;
    if (alpha < cutoff) discard;
  }
  // And what a section cut took away: a click there reaches what is behind.
  if (ClippedAway(v_world_position)) discard;
#ifdef F3D_OBJECT_DEPTH
  frag_depth = EncodePickDepth(dot(v_world_position - pick_depth_info.eye.xyz,
                                   pick_depth_info.forward.xyz));
#endif
  if (id_info.mask.z < 0.5) {
    frag_color = vec4(id_info.id.xyz, 1.0);
    return;
  }
  // Exact in highp float, whose 24 bits hold every id the target can: the
  // bytes back to a whole number, the copy's index added (rounded, since a
  // varying is interpolated even when it is the same at every corner), and
  // split into bytes again by powers of two, which divide without error.
  vec3 first = floor(id_info.id.xyz * 255.0 + 0.5);
  float id = first.x + first.y * 256.0 + first.z * 65536.0 +
             floor(v_instance.x + 0.5);
  vec3 bytes =
      vec3(mod(id, 256.0), mod(floor(id / 256.0), 256.0), floor(id / 65536.0));
  frag_color = vec4(bytes / 255.0, 1.0);
}
