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
// One attachment, not two: the frame's id target alone, for a frame that
// asked for every pixel's id (`Renderer.captureObjectIds`). A pick of one
// point draws through `object_id_depth.frag`, the same body with the depth
// beside it; the body is `lib/object_id.glsl`.
#include <lib/object_id.glsl>
