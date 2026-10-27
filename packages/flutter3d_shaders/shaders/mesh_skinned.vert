#version 460 core

// The skinned vertex stage.
//
// A second vertex shader rather than a branch inside mesh.vert, and the reason
// is structural rather than a performance guess: flutter_gpu takes the vertex
// layout from the `in` declarations, so joints and weights being attributes
// makes this a different layout, and a different layout is a different shader
// whatever the body does. Declaring the joint matrices in the static shader and
// leaving them unread would also be the phantom-uniform trap — reflection would
// report the block while the compiled function bound no buffer.
//
// The fragment side is untouched: skinning moves vertices, and every lighting
// model reads the same varyings either way.
in vec3 position;
in vec3 normal;
in vec2 texcoord;
in vec4 tangent;
in vec4 color;

#include <lib/morph.glsl>

/// Four joint indices, held as floats. See VertexLayout.joints.
in vec4 joints;

/// Their influences. Normalized here rather than trusted, because an exporter
/// that rounds to a normalized byte leaves sums a little off one, and the error
/// shows up as a mesh that breathes.
in vec4 weights;

uniform FrameInfo {
  mat4 mvp;
  mat4 model;
  mat4 normal_matrix;
}
frame_info;

/// Must match Skeleton.maxJoints on the Dart side.
///
/// A fixed array with the count implied by the data, the same shape the lights
/// use: shaders are compiled ahead of time, so a permutation per joint count is
/// not available even if it were desirable.
#define kMaxJoints 64

uniform SkinInfo {
  mat4 joint_matrices[kMaxJoints];
}
skin_info;

out vec3 v_world_position;
out vec3 v_normal;
out vec2 v_texcoord;
out vec4 v_tangent;
out vec4 v_color;
out vec2 v_lightmap_uv;
/// `P8`: an instance's own four numbers, a material's `instance` — from
/// slot 1 in the instanced stage, nought in every other.
out vec4 v_instance;

/// [joint] as an index into `joint_matrices`, kept inside the array.
///
/// glTF requires every JOINTS_0 value to name a joint of the skin, and the
/// palette past the skin's own joints is padded with identity, but the loader
/// does not police the vertex data. Indexing a uniform array out of range is
/// undefined, and a stray NaN there survives even a zero weight, so an index
/// past the end reads the last (padding) slot instead.
int JointIndex(float joint) {
  return F3D_CLAMP_TRUNC(joint, 0, kMaxJoints - 1);
}

/// The blended bone transform for this vertex.
mat4 SkinMatrix() {
  // Renormalizing costs three adds and a divide, and it is what stops a mesh
  // from swelling or shrinking where the authored weights do not quite sum to
  // one. A zero sum means the vertex named no joints at all, and falling back
  // to full influence on the first one leaves it rigid instead of collapsing it
  // to the origin.
  float total = weights.x + weights.y + weights.z + weights.w;
  vec4 w = total > 1e-5 ? weights / total : vec4(1.0, 0.0, 0.0, 0.0);

  return w.x * skin_info.joint_matrices[JointIndex(joints.x)] +
         w.y * skin_info.joint_matrices[JointIndex(joints.y)] +
         w.z * skin_info.joint_matrices[JointIndex(joints.z)] +
         w.w * skin_info.joint_matrices[JointIndex(joints.w)];
}

void main() {
  mat4 skin = SkinMatrix();
  // Skin first, then place: the joint matrices work in the mesh's own space, so
  // the model matrix still has to carry the result into the world.
  // Morphed in the rest pose and skinned afterwards, which is the order glTF
  // specifies and the only one that composes: a face morphs where it was
  // modelled and the skeleton then carries it.
  vec3 morphed_position = position;
  vec3 morphed_normal = normal;
  vec4 morphed_tangent = tangent;
  ApplyMorph(morphed_position, morphed_normal, morphed_tangent);

  mat4 skinnedModel = frame_info.model * skin;

  vec4 world = skinnedModel * vec4(morphed_position, 1.0);
  v_world_position = world.xyz;

  // The joint transform rotates and may scale, so the normal needs the same
  // treatment it gets from the model matrix. mat3(skin) is exact while the
  // joints only rotate and translate, which is the case for every rig in
  // practice; a non-uniformly scaled joint would need the inverse transpose,
  // and computing that per vertex is the trade this deliberately does not make.
  mat3 skinRotation = mat3(skin);
  v_normal =
      mat3(frame_info.normal_matrix) * (skinRotation * morphed_normal);
  // The bitangent sign flips with a mirror (see mesh.vert), and here the
  // tangent has gone through two matrices, either of which may be one.
  bool mirrored = (determinant(mat3(frame_info.model)) < 0.0) !=
                  (determinant(skinRotation) < 0.0);
  v_tangent = vec4(
      mat3(frame_info.model) * (skinRotation * morphed_tangent.xyz),
      mirrored ? -morphed_tangent.w : morphed_tangent.w);

  v_texcoord = texcoord;
  v_color = color;
  v_lightmap_uv = vec2(0.0);
  v_instance = vec4(0.0);

  gl_Position = frame_info.mvp * (skin * vec4(morphed_position, 1.0));
}
