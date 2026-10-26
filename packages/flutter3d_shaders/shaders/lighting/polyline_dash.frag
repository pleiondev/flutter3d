#version 460 core

// A polyline's dashes — `LightingModel.polylineDashed`: `Unlit` behind
// `PolylineVertex`, with the gaps cut out; the body is
// `lib/polyline_dash.glsl`, shared with the debug twin beside this file.
//
// **A stage of its own rather than a branch in `Unlit`**, so a solid line and
// every unlit surface keep the stage they always had, and only a material
// that asked for dashes reads this block. Not at mediump: the distance along
// a route of kilometres needs every bit of a float to place a dash of one
// metre.
//
// No opaque variant, which keeps a dashed line out of the depth pre-draw: the
// pre-draw would write depth where a gap is, and the gap would hide what is
// behind it.
#include <lib/polyline_dash.glsl>
