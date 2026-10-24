/// `lighting/shadow_catcher.frag`: a surface that shows only the shadows on
/// it — `LightingModel.shadowCatcher`.
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart';
import 'cpu_shaders_layout.dart' show kMaxLights;
import 'cpu_shaders_lighting.dart';
import 'cpu_shaders_shadow_directional.dart';
import 'cpu_shaders_shadow_point.dart';
import 'cpu_shaders_surface.dart';

/// `shadow_catcher.frag`: see-through where the lights reach, darkened by
/// the share of their strength a shadow takes away.
final class ShadowCatcherShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `ShadowCatcher`.
  const ShadowCatcherShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    var open = 0.0;
    var reached = 0.0;
    final count = lightCount(b, s.scenePosition);
    for (var i = 0; i < count; i++) {
      final light = sampleLight(b, i, s);
      if (light == null) continue;
      shadowTransmittance.setValues(1.0, 1.0, 1.0);
      final strength = _luminance(light.radiance) * light.nDotL;
      // As `accumulateLights` asks it: the first eight carry a shadow.
      final visibility = i < kMaxLights
          ? shadowFactor(s, b, i, light.nDotL, c) *
                pointShadowFactor(b, s.scenePosition, s.normal, i, c)
          : 1.0;
      open += strength;
      reached +=
          strength *
          (visibility > 0.0 ? visibility : 0.0) *
          _luminance(shadowTransmittance);
    }
    final shadow = open > 0.0 ? (1.0 - reached / open).clamp(0.0, 1.0) : 0.0;
    return writeLit(
      c,
      v,
      b,
      color: s.albedo,
      alpha: shadow * s.alpha,
      normal: s.normal,
      roughness: 1.0,
    );
  }

  static double _luminance(Vector3 c) =>
      c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722;
}
