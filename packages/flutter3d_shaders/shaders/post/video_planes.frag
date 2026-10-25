#version 460 core

// A video or camera frame's luma and chroma planes turned into the RGB a
// material samples: `VideoTexture`'s conversion on the GPU.
//
// **Two planes in, one picture out.** The luma is a one-channel texture at
// the frame's size and the chroma a two-channel one at half size (NV12's U
// then V; NV21 swaps them, and a three-plane frame is interleaved into this
// shape on the host). The colour equation and the range are three rows of
// an affine matrix the host builds from the frame's standard, so one stage
// reads BT.601, 709 and 2020 in the video range or the full one.
//
// **Gamma-encoded out, as it came in.** Video's R'G'B' is what the output
// texture holds, recorded as sRGB, so a colour slot decodes it the way it
// decodes a picture loaded from a file. Nothing here linearises it.
//
// **Read at the nearest texel**, chroma included, as the host conversion
// reads it: a frame converted on the GPU and the same frame converted on the
// host are the same picture to within rounding.
precision highp float;

in vec2 v_uv;

out vec4 frag_color;

uniform sampler2D luma_texture;
uniform sampler2D chroma_texture;

uniform VideoPlanesInfo {
  /// Red as weights of luma, the first chroma channel and the second, and a
  /// constant: the range's offsets and scales folded in.
  vec4 red;
  /// Green, the same way.
  vec4 green;
  /// Blue, the same way.
  vec4 blue;
  /// x: one where the chroma plane holds V before U (NV21). yzw unused.
  vec4 params;
}
planes_info;

void main() {
  float luma = textureLod(luma_texture, v_uv, 0.0).r;
  vec2 chroma = textureLod(chroma_texture, v_uv, 0.0).rg;
  if (planes_info.params.x > 0.5) chroma = chroma.yx;
  vec4 ycc = vec4(luma, chroma, 1.0);
  vec3 rgb = vec3(dot(planes_info.red, ycc), dot(planes_info.green, ycc),
                  dot(planes_info.blue, ycc));
  frag_color = vec4(clamp(rgb, vec3(0.0), vec3(1.0)), 1.0);
}
