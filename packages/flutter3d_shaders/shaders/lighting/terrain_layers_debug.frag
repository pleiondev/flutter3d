#version 460 core

// `TerrainLayers` with the debug views compiled in — see `F3D_DEBUG_VIEWS`
// in `lib/surface.glsl`. The renderer draws through it in place of
// `TerrainLayers` only while a view is on.
#define F3D_DEBUG_VIEWS
#include <lib/terrain_layers.glsl>
