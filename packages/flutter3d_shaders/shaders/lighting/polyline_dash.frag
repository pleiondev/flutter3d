#version 460 core

// A polyline's dashes — `LightingModel.polylineDashed`: `Unlit` behind
// `PolylineVertex`, with the gaps cut out.
//
// **Measured along the line, in metres.** `buildPolyline` writes the
// distance from the first point into the texcoord's x and the vertex stage
// passes it through, so a dash is the same length in the world however the
// camera sees it, and the pattern runs on round every elbow rather than
// starting again at each segment.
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
#define F3D_NO_POINT_SHADOW
#define F3D_NO_LIGHT_LIST
#include <lib/surface.glsl>

uniform MaterialParams {
  /// What `PolylineVertex` reads; declared here because the material's
  /// parameters are one block bound to both stages.
  vec4 viewport;
  /// x: the length of a dash in metres. y: the gap after it. z: how fast the
  /// pattern runs along the line, metres a second, towards the line's end.
  /// w: the frame's time in seconds, which the renderer writes.
  vec4 dash;
}
polyline_params;

// Never called, as in `unlit.glsl`.
vec3 ShadeLight(Surface s, LightSample light) {
  return s.albedo;
}

float LightVisibility(Surface s, LightSample light, int index) {
  return 1.0;
}

void main() {
  vec4 dash = polyline_params.dash;
  // A dash and a gap both longer than nothing, or the line is solid.
  if (dash.x > 0.0 && dash.y > 0.0) {
    float period = dash.x + dash.y;
    float along = v_texcoord.x - dash.z * dash.w;
    if (along - period * floor(along / period) >= dash.x) discard;
  }
  Surface s = ReadSurface();
  g_albedo = vec3(0.0);
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, s.albedo)) return;
#endif
  WriteSurface(s.albedo, s.alpha);
}
