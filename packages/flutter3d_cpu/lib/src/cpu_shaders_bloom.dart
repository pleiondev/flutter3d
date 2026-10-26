/// The three bloom stages — `bloom_threshold.frag`, `bloom_downsample.frag`
/// and `bloom_upsample.frag` — that build the mip chain the composite adds
/// back in.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';

/// What the three bloom stages share: the source texture and its texel size.
BloomSource? bloomSource(ShaderBindings b) {
  final source = b.textures['source_texture'];
  if (source == null) return null;
  final params = b.vec4('BloomInfo', 'params', Vector4.zero());
  return BloomSource(
    source: source,
    tx: params.x,
    ty: params.y,
    params: params,
  );
}

/// The texture a bloom stage reads and the block that says how, as
/// [bloomSource] answers them.
final class BloomSource {
  /// [source] with a texel [tx] across and [ty] down, and [params] whole.
  const BloomSource({
    required this.source,
    required this.tx,
    required this.ty,
    required this.params,
  });

  /// The texture bound as `source_texture`.
  final BoundTexture source;

  /// One texel across, as a fraction 0..1 of the source's width.
  final double tx;

  /// One texel down, as a fraction 0..1 of the source's height.
  final double ty;

  /// `BloomInfo.params` as bound: the texel size, then the threshold and the
  /// knee, in no unit.
  final Vector4 params;

  @override
  bool operator ==(Object other) =>
      other is BloomSource &&
      other.source == source &&
      other.tx == tx &&
      other.ty == ty &&
      other.params == params;

  @override
  int get hashCode => Object.hash(source, tx, ty, params);

  @override
  String toString() => 'BloomSource(texel: $tx x $ty, params: $params)';
}

/// Whether [r], [g] and [b] are all neither NaN nor infinite, by the stages'
/// own test (`Finite` in `bloom_threshold.frag`): each below `3.0e38` in
/// size, which a NaN and an infinity both fail.
bool _finiteColour(double r, double g, double b) =>
    r.abs() < 3.0e38 && g.abs() < 3.0e38 && b.abs() < 3.0e38;

/// `bloom_threshold.frag`: what is bright enough to glow.
final class BloomThresholdShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `BloomThreshold`.
  const BloomThresholdShader();

  static double _luminance(Vector3 c) =>
      c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722;

  /// What of [color] passes the threshold in [params], with its soft knee,
  /// then rolled off towards [highlight] when it is above nought — the
  /// GLSL's `Threshold`.
  static Vector3 _threshold(Vector3 color, Vector4 params, double highlight) {
    final threshold = params.z;
    final knee = math.max(params.w, 1e-4);
    // A soft knee rather than a hard step: a hard cut makes the bloom appear
    // along a visible contour as a highlight brightens through the threshold.
    final brightness = _luminance(color);
    var soft = (brightness - threshold + knee).clamp(0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee);
    final contribution =
        math.max(soft, brightness - threshold) / math.max(brightness, 1e-4);
    final passed = color.clone()..scale(contribution);
    // `A1`'s highlight: `h / (h + luma)`; nought leaves it alone.
    if (highlight > 0.0) {
      passed.scale(highlight / (highlight + _luminance(passed)));
    }
    return passed;
  }

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final src = bloomSource(b);
    if (src == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final u = v[0];
    final w = v[1];
    // `A1`: the first step's switches, in `BloomInfo.tint`.
    final options = b.vec4('BloomInfo', 'tint', Vector4.zero());
    final highlight = options.y;

    // A four-tap box at the corners of the source quad. A single tap aliases a
    // one-pixel highlight in and out of existence as the camera moves, which
    // reads as flickering rather than as bloom.
    final taps = <Vector3>[
      for (final d in const <List<double>>[
        <double>[-0.5, -0.5],
        <double>[0.5, -0.5],
        <double>[-0.5, 0.5],
        <double>[0.5, 0.5],
      ])
        () {
          final t = src.source.sample(u + src.tx * d[0], w + src.ty * d[1]);
          // `Finite` in `bloom_threshold.frag`: a NaN or an infinity is left
          // out at the chain's one way in rather than spread down it.
          return _finiteColour(t.x, t.y, t.z)
              ? Vector3(t.x, t.y, t.z)
              : Vector3.zero();
        }(),
    ];

    // `BloomSettings.fireflySuppression`: each pixel thresholded on its own
    // and the quad averaged plainly, so a pixel adds the same glow whichever
    // quad holds it — see `bloom_threshold.frag`.
    if (options.x > 0.5) {
      final sum = Vector3.zero();
      for (final tap in taps) {
        sum.add(_threshold(tap, src.params, highlight));
      }
      sum.scale(0.25);
      return Vector4(sum.x, sum.y, sum.z, 1.0);
    }

    // Weighted by Karis's `1 / (1 + luma)`, as `bloom_threshold.frag`.
    var sum = Vector3.zero();
    var weights = 0.0;
    for (final tap in taps) {
      final weight = 1.0 / (1.0 + _luminance(tap));
      sum += tap * weight;
      weights += weight;
    }
    final color = _threshold(sum..scale(1.0 / weights), src.params, highlight);
    return Vector4(color.x, color.y, color.z, 1.0);
  }
}

/// `bloom_downsample.frag`: the thirteen-tap filter, four boxes plus five.
final class BloomDownsampleShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `BloomDownsample`.
  const BloomDownsampleShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final src = bloomSource(b);
    if (src == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final u = v[0];
    final w = v[1];

    Vector3 at(double dx, double dy) {
      final t = src.source.sample(u + dx * src.tx, w + dy * src.ty);
      return Vector3(t.x, t.y, t.z);
    }

    final a = at(-2, 2), bb = at(0, 2), cc = at(2, 2);
    final d = at(-2, 0), e = at(0, 0), f = at(2, 0);
    final g = at(-2, -2), h = at(0, -2), i = at(2, -2);
    final j = at(-1, 1), k = at(1, 1), l = at(-1, -1), m = at(1, -1);

    // The inner four boxes carry half the weight between them; the five outer
    // ones share the rest.
    final result = (j + k + l + m) * (0.5 * 0.25);
    result.add((a + bb + d + e) * (0.125 * 0.25));
    result.add((bb + cc + e + f) * (0.125 * 0.25));
    result.add((d + e + g + h) * (0.125 * 0.25));
    result.add((e + f + h + i) * (0.125 * 0.25));
    return Vector4(result.x, result.y, result.z, 1.0);
  }
}

/// `bloom_upsample.frag`: a 1-2-1 tent over sixteen.
final class BloomUpsampleShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `BloomUpsample`.
  const BloomUpsampleShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final src = bloomSource(b);
    if (src == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    // The radius is in source texels, and is what makes the chain a filter
    // rather than four copies of the same blur.
    final radius = math.max(src.params.z, 0.0);
    final tx = src.tx * radius;
    final ty = src.ty * radius;
    final u = v[0];
    final w = v[1];

    Vector3 at(double dx, double dy) {
      final t = src.source.sample(u + dx * tx, w + dy * ty);
      return Vector3(t.x, t.y, t.z);
    }

    final a = at(-1, 1), bb = at(0, 1), cc = at(1, 1);
    final d = at(-1, 0), e = at(0, 0), f = at(1, 0);
    final g = at(-1, -1), h = at(0, -1), i = at(1, -1);

    var result = e * 4.0 + (bb + d + f + h) * 2.0 + (a + cc + g + i);
    result.scale(1.0 / 16.0);

    // The ratio of this level's weight and warmth to the one above's — see
    // `bloom_upsample.frag` for why a ratio and not the warmth itself.
    final tint = b.vec4('BloomInfo', 'tint', Vector4(1.0, 1.0, 1.0, 1.0));
    result = Vector3(result.x * tint.x, result.y * tint.y, result.z * tint.z);
    return Vector4(result.x, result.y, result.z, 1.0);
  }
}
