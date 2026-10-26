// A polyline's dashes, for `lighting/polyline_dash.frag` and its debug twin
// `lighting/polyline_dash_debug.frag`. A header rather than the stage itself
// so both stages are this text: the twin defines `F3D_DEBUG_VIEWS` first.
//
// **Measured along the line, in metres.** `buildPolyline` writes the
// distance from the first point into the texcoord's x and the vertex stage
// passes it through, so a dash is the same length in the world however the
// camera sees it, and the pattern runs on round every elbow rather than
// starting again at each segment.

#ifndef POLYLINE_DASH_GLSL_
#define POLYLINE_DASH_GLSL_

// `Unlit`'s reasons: no shadow term and no light list, so neither block is
// declared and left unbound.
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

#endif  // POLYLINE_DASH_GLSL_
