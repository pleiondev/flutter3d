#version 460 core

// `Subsurface` with the debug views compiled in — see `F3D_DEBUG_VIEWS` in
// `lib/surface.glsl`. The renderer draws through it in place of `Subsurface`
// only while a view is on.
#define F3D_DEBUG_VIEWS
#include <lib/subsurface.glsl>
