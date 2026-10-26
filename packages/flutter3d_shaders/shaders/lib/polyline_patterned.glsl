// A patterned polyline, for `lighting/polyline_patterned.frag` and its debug
// twin `lighting/polyline_patterned_debug.frag`. A header rather than the
// stage itself so both stages are this text: the twin defines
// `F3D_DEBUG_VIEWS` first.
//
// **Measured along the line, in metres.** `buildPolyline` writes the
// distance from the first point into the texcoord's x and the vertex stage
// passes it through, so a segment is the same length in the world however the
// camera sees it, and the pattern runs on round every elbow rather than
// starting again at each segment.

#ifndef POLYLINE_PATTERNED_GLSL_
#define POLYLINE_PATTERNED_GLSL_

// `Unlit`'s reasons: no shadow term and no light list, so neither block is
// declared and left unbound.
#define F3D_NO_POINT_SHADOW
#define F3D_NO_LIGHT_LIST
#include <lib/surface.glsl>

uniform MaterialParams {
  /// What `PolylineVertex` reads; declared here because the material's
  /// parameters are one block bound to both stages.
  vec4 viewport;
  /// x: the length of a segment in metres. y: the gap after it. z: how fast the
  /// pattern runs along the line, metres a second, towards the line's end.
  /// w: the frame's time in seconds, which the renderer writes.
  vec4 pattern;
  /// What `PolylineVertex` reads, as `viewport` is: the line's depth bias.
  vec4 depth_bias;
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
  vec4 pattern = polyline_params.pattern;
  // A segment and a gap both longer than nothing, or the line is solid.
  if (pattern.x > 0.0 && pattern.y > 0.0) {
    float period = pattern.x + pattern.y;
    float along = v_texcoord.x - pattern.z * pattern.w;
    if (along - period * floor(along / period) >= pattern.x) discard;
  }
  Surface s = ReadSurface();
  g_albedo = vec3(0.0);
#ifdef F3D_DEBUG_VIEWS
  if (WriteDebugView(s, s.albedo)) return;
#endif
  WriteSurface(s.albedo, s.alpha);
}

#endif  // POLYLINE_PATTERNED_GLSL_
