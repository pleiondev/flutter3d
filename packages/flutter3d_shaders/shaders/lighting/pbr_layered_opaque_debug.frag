#version 460 core

// `PbrLayeredOpaque` with the debug views compiled in — see `F3D_DEBUG_VIEWS` in
// `lib/surface.glsl`. The renderer draws through it in place of the opaque
// variant only while a view is on; the defines are the variant's, so a draw
// keeps the variant's code, its missing `discard` included, and the picture
// beside the view is the one the variant draws.
#define F3D_MEDIUMP
#define F3D_LAYERED
#define F3D_OPAQUE
#define F3D_DEBUG_VIEWS
#include <lib/pbr.glsl>
