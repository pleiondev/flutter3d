#version 460 core

// The grass stage's vertex half for blades drawn one an instance — D50,
// `GrassVertexInstanced`: `mesh_instanced.vert`'s layout and outputs, each
// vertex bent by the wind through `lib/grass_wind.glsl`, and each blade,
// whose root is its instance's origin, thinned out and shrunk with
// distance. Morphed first, as `mesh_instanced.vert` is, so the stage
// declares what that stage declares and takes the same layout.
in vec3 position;
in vec3 normal;
in vec2 texcoord;
in vec4 tangent;
in vec4 color;

#include <lib/morph_instanced.glsl>
#include <lib/instance_index.glsl>

/// Rows of the instance's 3x4 affine transform, in the node's space.
in vec4 i_row0;
in vec4 i_row1;
in vec4 i_row2;
/// Multiplied into the vertex colour.
in vec4 i_color;
/// The instance's own four numbers.
in vec4 i_data;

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
  mat4 instance = mat4(
      vec4(i_row0.x, i_row1.x, i_row2.x, 0.0),
      vec4(i_row0.y, i_row1.y, i_row2.y, 0.0),
      vec4(i_row0.z, i_row1.z, i_row2.z, 0.0),
      vec4(i_row0.w, i_row1.w, i_row2.w, 1.0));
  vec3 morphed_position = position;
  vec3 morphed_normal = normal;
  vec4 morphed_tangent = tangent;
  ApplyMorphInstanced(F3dInstanceIndex(), morphed_position, morphed_normal,
                      morphed_tangent);
  mat4 placed = frame_info.model * instance;
  vec3 world = (placed * vec4(morphed_position, 1.0)).xyz;
  vec3 foot =
      (placed * vec4(morphed_position.x, 0.0, morphed_position.z, 1.0)).xyz;
  vec3 blade = (placed * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
  float along =
      clamp(morphed_position.y / max(grass.bladeHeight, 1e-3), 0.0, 1.0);
  vec3 moved = GrassMove(world, foot, along, blade, true);
  v_world_position = moved;
  mat3 rotation = mat3(instance);
  v_normal = mat3(frame_info.normal_matrix) * normalize(rotation * morphed_normal);
  v_texcoord = texcoord;
  bool mirrored = (determinant(mat3(frame_info.model)) < 0.0) !=
                  (determinant(rotation) < 0.0);
  v_tangent = vec4(mat3(frame_info.model) * (rotation * morphed_tangent.xyz),
                   mirrored ? -morphed_tangent.w : morphed_tangent.w);
  v_color = color * i_color;
  v_lightmap_uv = vec2(0.0);
  v_instance = i_data;
  gl_Position = material_vertex_info.view_projection * vec4(moved, 1.0);
}
