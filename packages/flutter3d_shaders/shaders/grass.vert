#version 460 core

// The grass stage's vertex half for a mesh of blades drawn as one — D50,
// `GrassVertex`: `mesh.vert`'s outputs, with every vertex bent by the wind
// and shrunk with distance through `lib/grass_wind.glsl`. Morphed first, as
// `mesh.vert` is, so the stage declares what every material vertex stage
// is bound.
in vec3 position;
in vec3 normal;
in vec2 texcoord;
in vec4 tangent;
in vec4 color;

#include <lib/morph.glsl>
#include <lib/grass_wind.glsl>

uniform FrameInfo {
  mat4 mvp;
  mat4 model;
  mat4 normal_matrix;
}
frame_info;

out vec3 v_world_position;
out vec3 v_normal;
out vec2 v_texcoord;
out vec4 v_tangent;
out vec4 v_color;
out vec2 v_lightmap_uv;
out vec4 v_instance;

void main() {
  vec3 morphed_position = position;
  vec3 morphed_normal = normal;
  vec4 morphed_tangent = tangent;
  ApplyMorph(morphed_position, morphed_normal, morphed_tangent);
  vec3 world = (frame_info.model * vec4(morphed_position, 1.0)).xyz;
  vec3 foot = (frame_info.model *
               vec4(morphed_position.x, 0.0, morphed_position.z, 1.0))
                  .xyz;
  float along =
      clamp(morphed_position.y / max(grass.bladeHeight, 1e-3), 0.0, 1.0);
  vec3 moved = GrassMove(world, foot, along, foot, false);
  v_world_position = moved;
  v_normal = mat3(frame_info.normal_matrix) * morphed_normal;
  v_texcoord = texcoord;
  bool mirrored = determinant(mat3(frame_info.model)) < 0.0;
  v_tangent = vec4(mat3(frame_info.model) * morphed_tangent.xyz,
                   mirrored ? -morphed_tangent.w : morphed_tangent.w);
  v_color = color;
  v_lightmap_uv = vec2(0.0);
  v_instance = vec4(0.0);
  gl_Position = material_vertex_info.view_projection * vec4(moved, 1.0);
}
