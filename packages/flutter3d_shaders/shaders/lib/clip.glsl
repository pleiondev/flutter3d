// The section cut, `RenderSettings.clipping`: the block and the one test every
// stage that reads a surface makes with it.
//
// **The layout is `ClipUniforms`' in flutter3d_core**, member for member, and
// `clippedAway` in flutter3d_cpu is the same test in Dart. A plane keeps the
// side its normal points into; the box is a matrix into the box's own space,
// where it is the cube from -1 to 1, so a turned box costs nothing more.
//
// **Only where the stage may discard anyway.** The opaque variants
// (`F3D_OPAQUE`) never include this: a `discard` anywhere in a stage turns off
// early depth and hidden-surface removal for every draw through it, cut or
// not. A cut node is drawn through the stage that discards instead, and only
// while the cut is on; see `opaqueStage` in `renderer_mesh_encode.dart`.
//
// Include it only from a stage that calls `ClippedAway`: a block declared and
// not read stays visible to reflection with no buffer behind it, and binding
// it is a native crash on Metal (`surface.glsl` says more).

#ifndef CLIP_GLSL_
#define CLIP_GLSL_

uniform ClipInfo {
  /// x: how many of [clip_planes] cut. y: the box, nought none, one keep its
  /// inside, minus one cut its inside away. zw: unused.
  vec4 clip_params;

  /// xyz: the normal, w: the offset, in scene space; a point is kept where
  /// `dot(n, p) + w` is not negative.
  vec4 clip_planes[6];

  /// A scene point into the box's own space.
  mat4 clip_box;
}
clip_info;

/// Whether the scene-space point [p] is on the side a cut takes away.
bool ClippedAway(vec3 p) {
  int count = int(clip_info.clip_params.x);
  for (int i = 0; i < 6; i++) {
    if (i >= count) break;
    vec4 plane = clip_info.clip_planes[i];
    if (dot(plane.xyz, p) + plane.w < 0.0) return true;
  }
  float mode = clip_info.clip_params.y;
  if (mode == 0.0) return false;
  vec3 local = (clip_info.clip_box * vec4(p, 1.0)).xyz;
  bool inside = all(lessThanEqual(abs(local), vec3(1.0)));
  return inside != (mode > 0.0);
}

#endif  // CLIP_GLSL_
