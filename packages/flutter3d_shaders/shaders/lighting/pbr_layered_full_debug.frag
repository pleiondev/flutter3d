#version 460 core

// `PbrLayeredFull` with the debug views compiled in — see `F3D_DEBUG_VIEWS`
// in `lib/surface.glsl`. The renderer draws through it in place of
// `PbrLayeredFull` only while a view is on.
// `A1.1`: a material stage — its colour arithmetic may run at mediump
// where `shaders/PRECISION.md` says it can.
#define F3D_MEDIUMP
#define F3D_LAYERED
#define F3D_LAYERED_FULL
#define F3D_NO_POINT_SHADOW
#define F3D_NO_LIGHTMAP
#define F3D_DEBUG_VIEWS
#include <lib/pbr.glsl>
