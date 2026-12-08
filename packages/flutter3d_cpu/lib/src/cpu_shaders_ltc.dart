// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `lib/ltc.glsl`: the GGX lobe over a rectangle light, by linearly
/// transformed cosines — `L7`.
library;

import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';

/// A texel's coordinates in the LTC tables.
final class _LtcUv {
  const _LtcUv(this.u, this.v);

  /// Across, in UV of the table.
  final double u;

  /// Down, in UV of the table.
  final double v;
}

/// `LtcUv`.
_LtcUv _uv(double x, double y, double half) {
  final u = x * (63.0 / 64.0) + 0.5 / 64.0;
  final v = y * (63.0 / 64.0) + 0.5 / 64.0;
  return _LtcUv(u, (v + half) * 0.5);
}

/// The sheen's directional albedo from the second table's z lane — `M2`,
/// as `ReadLayersOnMaps` reads it.
double sheenAlbedo(BoundTexture table, double roughness, double nDotV) {
  final uv = _uv(roughness, math.sqrt((1.0 - nDotV).clamp(0.0, 1.0)), 1.0);
  return table.sample(uv.u, uv.v).z;
}

/// `EnvBrdf` in `lib/pbr.glsl`: the split-sum scale and bias on F0, from
/// the second table's norm and Fresnel lanes — the GGX lobe with
/// height-correlated Smith integrated over the hemisphere, plain and
/// weighted by `(1 − v·h)⁵`.
///
/// A stage run without the table, as a test that binds by hand may run it,
/// reflects as a mirror does: all of F0 and no bias. Every draw the renderer
/// makes binds it.
EnvBrdf envBrdf(BoundTexture? table, double roughness, double nDotV) {
  if (table == null) return const EnvBrdf(scale: 1.0, bias: 0.0);
  final uv = _uv(
    roughness.clamp(0.0, 1.0),
    math.sqrt((1.0 - nDotV).clamp(0.0, 1.0)),
    1.0,
  );
  final dfg = table.sample(uv.u, uv.v);
  return EnvBrdf(scale: dfg.x - dfg.y, bias: dfg.y);
}

/// The split-sum terms [envBrdf] returns: specular is `F0 · scale + bias`.
final class EnvBrdf {
  /// The two terms, both unitless.
  const EnvBrdf({required this.scale, required this.bias});

  /// What F0 is multiplied by; unitless.
  final double scale;

  /// What is added after; unitless.
  final double bias;
}

/// `LtcEdge`.
Vector3 _edge(Vector3 a, Vector3 b) {
  final axis = a.cross(b);
  final len = axis.length;
  final angle = math.acos(a.dot(b).clamp(-1.0, 1.0));
  return len > 1e-6 ? (axis..scale(angle / (len * 6.2831853))) : Vector3.zero();
}

/// `LtcRectangle`: x the lobe integrated over the rectangle, y the norm, z
/// the Fresnel term.
Vector3 ltcRectangle(
  BoundTexture table,
  Vector3 n,
  Vector3 v,
  double roughness,
  List<Vector3> corners,
) {
  final x = roughness.clamp(0.0, 1.0);
  final y = math.sqrt((1.0 - n.dot(v)).clamp(0.0, 1.0));
  final upper = _uv(x, y, 0.0);
  final lower = _uv(x, y, 1.0);
  final inverse = table.sample(upper.u, upper.v);
  final fit = table.sample(lower.u, lower.v);

  final along = v - n * n.dot(v);
  final alongLength = along.length;
  final t1 = alongLength > 1e-5
      ? (along..scale(1.0 / alongLength))
      : (n.cross(
          n.z.abs() < 0.999 ? Vector3(0.0, 0.0, 1.0) : Vector3(1.0, 0.0, 0.0),
        )..normalize());
  final t2 = n.cross(t1);

  // `mat3(vec3(m00, 0, m02), vec3(0, 1, 0), vec3(m20, 0, m22))`, columns.
  Vector3 transform(Vector3 p) {
    final a = p.dot(t1);
    final b = p.dot(t2);
    final c = p.dot(n);
    return Vector3(
      inverse.x * a + inverse.z * c,
      b,
      inverse.y * a + inverse.w * c,
    )..normalize();
  }

  final l = <Vector3>[for (final p in corners) transform(p)];
  // Any number of corners, summed in order as the GLSL sums them: four for
  // the panel, eight for `LtcOctagon`'s disc — `F18`.
  final sum = Vector3.zero();
  for (var i = 0; i < l.length; i++) {
    sum.add(_edge(l[i], l[i == l.length - 1 ? 0 : i + 1]));
  }
  final f = -sum;
  final len = f.length;
  final z = len > 1e-9 ? f.z / len : 0.0;
  final at = _uv(z * 0.5 + 0.5, len.clamp(0.0, 1.0), 1.0);
  final sphere = table.sample(at.u, at.v).w;
  return Vector3(math.max(len * sphere, 0.0), fit.x, fit.y);
}
