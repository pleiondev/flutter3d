#version 460 core

// The picking pass: the id the renderer gave this node, and nothing else.
//
// A `Normals`-shaped stage — every mesh drawn again through the same vertex
// stages, with a fragment stage that writes a constant instead of a colour —
// into an RGBA8 target one pixel of which is then read back. The id arrives
// as three bytes in [0, 1] so an eight-bit store hands it back exactly; the
// renderer decodes `r + g·256 + b·65536`, and zero is the clear colour, which
// is what "nothing here" reads as.
//
// An instanced batch whose copies are numbered (`mask.z` one) takes a run of
// ids, one a copy: the stage adds the instance's index to the batch's first
// id. The index comes in `v_instance.x`, which the renderer fills with it in
// the copy of the instance records it binds for this pass alone — the vertex
// stages hand those four numbers to the fragment as they are, so none of them
// changes. That run is encoding revision 2 of `f3d.object_ids`.
//
// One attachment, not two: the target is the id texture and there is no
// surface buffer beside it, so the second output is left undeclared the way the
// shadow passes leave it — see `shadow_depth.frag`.
//
// Includes lib/color.glsl rather than lib/surface.glsl for the reason
// `normals.frag` gives: merely declaring FragInfo would leave it visible to
// reflection while the compiled shader binds no buffer for it, and binding
// that phantom block is a native crash on Metal. This stage declares a block of
// its own and reads that.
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
