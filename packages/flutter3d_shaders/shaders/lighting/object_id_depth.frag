#version 460 core

// The picking pass with the depth beside the id: `object_id.frag`'s body, and
// in a second RGBA8 attachment how far along the view axis the picked surface
// is, so `PickResult.depth` and `position` are read off the frame that
// answered the pick rather than worked out again on the host.
//
// Colour rather than the pass's depth buffer for the reason the shadow pass
// gives (`shadow_depth.frag`): a depth texture cannot be sampled or read back
// on every backend, and an RGBA8 texel is what every readback hands back. The
// depth is the view axis's, as the surface buffer's is — a plane every ray of
// the view crosses once, through either lens — and the renderer turns it into
// a distance along the pick's own ray.
#define F3D_OBJECT_DEPTH
#include <lib/object_id.glsl>
