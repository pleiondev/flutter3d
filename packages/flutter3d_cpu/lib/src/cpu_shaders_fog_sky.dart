/// `post/fog_sky.frag`: the fog's colour over the sky — `FogSettings.skyBlend`,
/// 1.0.0-rc.3.
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart' show pixelRay;

/// The fog's colour laid over the sky's pixels by the blend at the horizon,
/// thinning as (1 − elevation)² to none at the zenith; the GLSL line for line.
final class FogSkyShader extends CpuFragmentShader {
  /// Keeps no state; `builtinCpuShaders` files it under `FogSky`.
  const FogSkyShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final scene =
        b.textures['scene_texture']?.sample(v[0], v[1]) ?? Vector4.zero();
    final surface = b.textures['surface_texture'];
    if (surface == null) return scene;
    // `1.0 - step(1e-6, depth)`: one on the sky, nought on a surface.
    final sky = surface.sample(v[0], v[1]).w >= 1e-6 ? 0.0 : 1.0;
    final along = pixelRay(
      b.mat4('FogSkyInfo', 'inverse_view_projection'),
      v[0],
      v[1],
    ).along;
    final fog = b.vec4('FogSkyInfo', 'fog', Vector4.zero());
    final above = 1.0 - along.y.clamp(0.0, 1.0);
    final blend = sky * fog.w.clamp(0.0, 1.0) * above * above;
    return Vector4(
      scene.x * (1.0 - blend) + fog.x * blend,
      scene.y * (1.0 - blend) + fog.y * blend,
      scene.z * (1.0 - blend) + fog.z * blend,
      scene.w,
    );
  }
}
