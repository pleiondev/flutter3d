#version 460 core

// A picture behind the scene in the sky's place — `SkySettings.backdrop`.
//
// **The cube sky's vertex stage, read as a picture.** `sky_cube.vert` hands
// over three floats and a tint per corner; for a cube the floats are the
// view ray, and here the renderer writes the picture's coordinates into the
// first two instead, already fitted to the view, so this stage needs no
// vertex stage of its own and no uniform block (which `sky.vert` says does
// not reach the sky's pipeline on one backend). The fit is affine in the
// screen, so the coordinates interpolate across the triangle exactly.
//
// **Outside the picture is the clear colour.** `BackdropFit.contain` leaves
// bars where the picture does not reach, and those fragments are discarded
// rather than clamped to the picture's edge, which would smear it.
precision highp float;

in vec3 v_ray;
in vec4 v_tint;

layout(location = 0) out vec4 frag_color;

uniform sampler2D backdrop_texture;

void main() {
  vec2 uv = v_ray.xy;
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) discard;
  // Decoded from sRGB, as the cube sky decodes its faces: a picture is
  // authored in display space.
  vec3 texel = texture(backdrop_texture, uv).rgb;
  vec3 linear = mix(texel / 12.92,
                    pow((texel + 0.055) / 1.055, vec3(2.4)),
                    step(vec3(0.04045), texel));
  frag_color = vec4(linear * v_tint.rgb, 1.0);
}
