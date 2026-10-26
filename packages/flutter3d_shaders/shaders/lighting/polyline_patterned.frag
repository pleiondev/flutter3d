#version 460 core

// A patterned polyline — `LightingModel.polylinePatterned`: `Unlit` behind
// `PolylineVertex`, with the gaps cut out; the body is
// `lib/polyline_patterned.glsl`, shared with the debug twin beside this file.
//
// **A stage of its own rather than a branch in `Unlit`**, so a solid line and
// every unlit surface keep the stage they always had, and only a material
// that asked for a pattern reads this block. Not at mediump: the distance along
// a route of kilometres needs every bit of a float to place a segment of one
// metre.
//
// No opaque variant, which keeps a patterned line out of the depth pre-draw:
// the pre-draw would write depth where a gap is, and the gap would hide what
// is behind it.
#include <lib/polyline_patterned.glsl>
