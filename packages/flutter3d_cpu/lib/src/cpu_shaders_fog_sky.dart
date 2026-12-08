// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `post/fog_sky.frag`: the fog's colour over the sky — `FogSettings.skyBlend`,
/// 1.0.0-rc.3.
library;

import 'dart:math' as math;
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
    // The sky's own colour and the sun's glow, as the GLSL.
    final sun = b.vec4('FogSkyInfo', 'sun', Vector4.zero());
    final influence = b
        .vec4('FogSkyInfo', 'look', Vector4.zero())
        .x
        .clamp(0.0, 1.0);
    final toward = math.max(
      along.x * sun.x + along.y * sun.y + along.z * sun.z,
      0.0,
    );
    final glow =
        1.0 + 4.0 * math.max(sun.w, 0.0) * math.pow(toward, 8.0).toDouble();
    final tintX = (fog.x * (1.0 - influence) + scene.x * influence) * glow;
    final tintY = (fog.y * (1.0 - influence) + scene.y * influence) * glow;
    final tintZ = (fog.z * (1.0 - influence) + scene.z * influence) * glow;
    return Vector4(
      scene.x * (1.0 - blend) + tintX * blend,
      scene.y * (1.0 - blend) + tintY * blend,
      scene.z * (1.0 - blend) + tintZ * blend,
      scene.w,
    );
  }
}
