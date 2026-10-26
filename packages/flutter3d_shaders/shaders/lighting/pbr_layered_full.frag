#version 460 core

// `PbrLayered` with the three layer textures it keeps and does not draw —
// `LightingModel.pbrLayeredFull`: the clear coat's own normal map, the
// anisotropy texture and the specular map (`lib/pbr.glsl` under
// `F3D_LAYERED_FULL`).
//
// **Inside WebGL2's sixteen samplers, by trading three.** The layered stage
// already binds all sixteen, so this one gives up the point lights' shadow
// atlases (two samplers, `F3D_NO_POINT_SHADOW`, as `unlit.glsl` does) and the
// lightmap (`F3D_NO_LIGHTMAP`) for the three textures: a point light still
// lights it, unshadowed, and a level's baked light does not reach it. A
// configurator's car paint, brushed metal or lacquer under the sun and an
// environment is what it is for; a surface that needs the other three keeps
// `PbrLayered`, which loaders hand out unless asked for this one.
// `A1.1`: a material stage — its colour arithmetic may run at mediump
// where `shaders/PRECISION.md` says it can.
#define F3D_MEDIUMP
#define F3D_LAYERED
#define F3D_LAYERED_FULL
#define F3D_NO_POINT_SHADOW
#define F3D_NO_LIGHTMAP
#include <lib/pbr.glsl>
