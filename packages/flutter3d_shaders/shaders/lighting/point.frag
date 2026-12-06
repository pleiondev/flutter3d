#version 460 core

// A point of a `PointCloudNode`: an opaque square of its colour, fogged as a
// splat is, that says where it is in the surface buffer.
//
// **The splat's colour, and a surface of its own.** Points were drawn through
// `splat.frag` with every texture coordinate at the centre, where the falloff
// is one: the colour, opaque. That stage writes no second output, so a cloud
// was invisible to everything that reads the surface buffer — the occlusion,
// the reflections, and eye-dome lighting per pixel, which exists to shade a
// cloud. This writes the same colour, and in attachment one a normal facing
// the eye, fully rough, and the depth along the view axis in metres, as
// `WriteSurfaceGeometry` lays the buffer out. A pass with no surface buffer
// attached discards the second output, as it does every lit stage's.
//
// Drawn through `particle.vert`, as the splats are; its varyings, in its
// order, though the texture coordinate is not read.

in vec4 v_color;
in vec2 v_uv;
in vec3 v_world_position;

out vec4 frag_color;
layout(location = 1) out vec4 frag_surface;

#include <lib/contributor_eye.glsl>

/// `color.glsl`'s octahedral encoding, which that header's varyings keep out
/// of reach here.
vec2 EncodeOctahedral(vec3 n) {
  n /= abs(n.x) + abs(n.y) + abs(n.z);
  vec2 e = n.xy;
  if (n.z < 0.0) {
    e = (1.0 - abs(n.yx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0,
                                 n.y >= 0.0 ? 1.0 : -1.0);
  }
  return e * 0.5 + 0.5;
}

void main() {
  vec3 colour = v_color.rgb;
  if (fog_info.fog.w > 0.0) {
    float visibility = FogTransmittance(v_world_position);
    colour = mix(fog_info.fog.rgb, colour, visibility);
  }
  // The splat's premultiplied output at the centre of an opaque point.
  frag_color = vec4(colour * v_color.a, v_color.a);
  frag_surface =
      vec4(EncodeOctahedral(-fog_info.forward.xyz), 1.0,
           dot(v_world_position - fog_info.eye.xyz, fog_info.forward.xyz));
}
