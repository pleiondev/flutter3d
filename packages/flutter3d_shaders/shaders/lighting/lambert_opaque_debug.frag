#version 460 core

// `LambertOpaque` with the debug views compiled in — see `F3D_DEBUG_VIEWS` in
// `lib/surface.glsl`. The renderer draws through it in place of the opaque
// variant only while a view is on; the defines are the variant's, so a draw
// keeps the variant's code, its missing `discard` included, and the picture
// beside the view is the one the variant draws.
#define F3D_MEDIUMP
#define F3D_OPAQUE
#define F3D_NO_METALLIC_ROUGHNESS_MAP
#define F3D_DEBUG_VIEWS
#include <lib/lambert.glsl>
