#version 460 core

// `Lambert` with the debug views compiled in — see `F3D_DEBUG_VIEWS` in
// `lib/surface.glsl`. The renderer draws through it in place of `Lambert`
// only while a view is on.
// `A1.1`: a material stage — its colour arithmetic may run at mediump
// where `shaders/PRECISION.md` says it can.
#define F3D_MEDIUMP
#define F3D_DEBUG_VIEWS
#include <lib/lambert.glsl>
