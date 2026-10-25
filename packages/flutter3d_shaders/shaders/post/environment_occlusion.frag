#version 460 core

// The real world in front of the virtual one: where an AR runtime measured
// the room nearer than what the scene drew, the scene's light is taken away,
// so the camera's picture behind the frame shows through.
//
// **Two depths in metres, compared per pixel.** The scene's is the surface
// buffer's `a`, the depth along the view axis, nought where nothing was
// drawn; the room's is the runtime's depth image, one `r32Float` of metres
// for one view of the frame. Both are depths along the view axis, which is
// what ARCore, WebXR's depth sensing and a headset's environment depth hand
// out, so the comparison needs no matrix.
//
// **Only inside the view the depth was measured from.** The picture holds the
// frame's views side by side; `view_rect` is the measured view's rectangle in
// it, and every pixel outside it passes through. Inside, the view's own uv
// goes through two affine rows to the depth image's, which is how a runtime
// says how its image sits on the view (WebXR's `normDepthBufferFromNormView`);
// the identity where the two cover the same field.
//
// **Faded over `feather` metres, not cut.** A depth image is coarse and its
// edges wander frame to frame; a hard test would flicker along every edge of a
// hand held in front of a model. The scene is kept whole up to the room's
// depth and gone `feather` metres behind it, linearly between.
//
// **Premultiplied out**: colour and alpha scaled together, so a runtime that
// blends the frame over its camera picture by alpha shows the room where the
// scene was hidden.
//
// Read at the nearest texel throughout: the surface buffer is data, and a
// float depth image is not filterable on every backend.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D scene_texture;
uniform sampler2D surface_texture;
uniform sampler2D environment_depth_texture;

uniform EnvironmentOcclusionInfo {
  /// The measured view's rectangle in the picture, in uv: xy its corner,
  /// zw its size.
  vec4 view_rect;
  /// The depth image's u as weights of the view's u and v and a constant.
  /// w unused.
  vec4 depth_u;
  /// The depth image's v, the same way.
  vec4 depth_v;
  /// x: the feather in metres, above nought. y: one when there is a depth
  /// image to read, nought to pass everything through. zw unused.
  vec4 params;
}
occlusion_info;

void main() {
  vec4 scene = textureLod(scene_texture, v_uv, 0.0);
  vec4 rect = occlusion_info.view_rect;
  vec2 local = (v_uv - rect.xy) / rect.zw;
  if (occlusion_info.params.y < 0.5 || local.x < 0.0 || local.y < 0.0 ||
      local.x > 1.0 || local.y > 1.0) {
    frag_color = scene;
    return;
  }
  float drawn = textureLod(surface_texture, v_uv, 0.0).a;
  if (drawn <= 0.0) {
    frag_color = scene;
    return;
  }
  vec3 at = vec3(local, 1.0);
  vec2 depth_uv = vec2(dot(occlusion_info.depth_u.xyz, at),
                       dot(occlusion_info.depth_v.xyz, at));
  float room = textureLod(environment_depth_texture, depth_uv, 0.0).r;
  // Nought is how a runtime says it measured nothing there, as infinity is;
  // neither occludes.
  if (!(room > 0.0)) {
    frag_color = scene;
    return;
  }
  float hidden = clamp((drawn - room) / occlusion_info.params.x, 0.0, 1.0);
  frag_color = scene * (1.0 - hidden);
}
