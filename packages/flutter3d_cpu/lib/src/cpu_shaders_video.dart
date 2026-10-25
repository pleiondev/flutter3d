/// `video_planes.frag`: a video or camera frame's luma and chroma planes
/// turned into the RGB a material samples.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';

/// `video_planes.frag`: luma from a one-channel texture, chroma from a
/// two-channel one (swapped for NV21), through the three affine rows of
/// `VideoPlanesInfo`, clamped and written as they are, gamma-encoded.
final class VideoPlanesShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `VideoPlanes`.
  const VideoPlanesShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final lumaTexture = b.textures['luma_texture'];
    final chromaTexture = b.textures['chroma_texture'];
    if (lumaTexture == null || chromaTexture == null) {
      return Vector4(0.0, 0.0, 0.0, 1.0);
    }
    final luma = lumaTexture.sample(v[0], v[1]).x;
    final chroma = chromaTexture.sample(v[0], v[1]);
    final params = b.vec4('VideoPlanesInfo', 'params', Vector4.zero());
    final (cb, cr) = params.x > 0.5
        ? (chroma.y, chroma.x)
        : (chroma.x, chroma.y);
    double row(String name) {
      final w = b.vec4('VideoPlanesInfo', name, Vector4.zero());
      final value = w.x * luma + w.y * cb + w.z * cr + w.w;
      return math.min(math.max(value, 0.0), 1.0);
    }

    return Vector4(row('red'), row('green'), row('blue'), 1.0);
  }
}
