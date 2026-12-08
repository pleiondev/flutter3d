// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Colour and encoding helpers every stage in `cpu_shaders_*.dart` shares —
/// the Dart transcription of `color.glsl` plus the tone mapper from
/// `composite.frag`.
///
/// Split out on its own because nearly everything else here imports it: the
/// lighting models, the sky, the particles and the post-processing passes all
/// convert between linear and sRGB or fade toward the fog, and none of that
/// depends on a surface, a light or a shadow — only on a colour.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_layout.dart';
import 'portable_root.dart';

/// sRGB to linear, per `color.glsl`.
///
/// Through `portable_root.dart` rather than `math.pow`: this runs on every
/// pixel, and a libm that rounds its last bit differently turned a whole lit
/// frame one step over on another platform.
double toLinear(double c) =>
    c < 0.04045 ? c / 12.92 : portablePow12Over5((c + 0.055) / 1.055);

/// Linear to sRGB, the inverse.
double toSrgb(double c) => c < 0.0031308
    ? c * 12.92
    : 1.055 * portablePow5Over12(math.max(c, 0.0)) - 0.055;

/// GLSL's `smoothstep`: nought below [edge0], one above [edge1], a Hermite
/// curve between. Two equal edges are a step at [edge0] rather than the NaN the
/// division would give.
double smoothstep(double edge0, double edge1, double x) {
  // **Two equal edges are a step, not a division.** GLSL leaves this
  // undefined; Dart does not, and what it does is `0/0`, which is a NaN that
  // multiplies through the rest of the shader and comes out as a black pixel
  // nobody can trace back. The engine's own copy in `sky_settings.dart` has had
  // this line since it was written and this one lost it.
  if (edge0 == edge1) return x < edge0 ? 0.0 : 1.0;
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

/// GLSL's `fract`: the part of [x] above its floor, in `[0, 1)` for negative
/// [x] too.
double fract(double x) => x - x.floor();

/// `EncodeOctahedral` from `color.glsl`: a unit normal in two channels.
Vector2 encodeSurfaceNormal(Vector3 n) {
  final sum = n.x.abs() + n.y.abs() + n.z.abs();
  final scaled = sum > 1e-6 ? n / sum : Vector3(0.0, 0.0, 1.0);
  var e = Vector2(scaled.x, scaled.y);
  if (scaled.z < 0.0) {
    e = Vector2(
      (1.0 - scaled.y.abs()) * (scaled.x >= 0.0 ? 1.0 : -1.0),
      (1.0 - scaled.x.abs()) * (scaled.y >= 0.0 ? 1.0 : -1.0),
    );
  }
  return Vector2(e.x * 0.5 + 0.5, e.y * 0.5 + 0.5);
}

/// `DecodeOctahedral`, the inverse of what the surface buffer stored.
Vector3 decodeSurfaceNormal(double ex, double ey) {
  final x = ex * 2.0 - 1.0;
  final y = ey * 2.0 - 1.0;
  final n = Vector3(x, y, 1.0 - x.abs() - y.abs());
  final t = math.max(-n.z, 0.0);
  n.x += n.x >= 0.0 ? -t : t;
  n.y += n.y >= 0.0 ? -t : t;
  return n..normalize();
}

/// `Orthographic` — `P7`: whether `FogInfo.projection.x` says the camera
/// projects orthographically. False where the block is not bound, which is
/// what the GLSL's `F3D_NO_FOG` stages are.
bool orthographic(ShaderBindings b) =>
    b.vec4('FogInfo', 'projection', Vector4.zero()).x > 0.5;

/// `EyeDistance`: how far this fragment is from the camera, in world metres.
///
/// What the fog fades by. A distance, because fog is a property of the air
/// between two points and does not care which way the camera faces — through
/// a perspective lens. Through an orthographic one, the depth from the eye's
/// plane, as the GLSL has it.
double eyeDistance(Float32List v, ShaderBindings b) {
  if (orthographic(b)) return math.max(viewDepth(v, b), 0.0);
  final eye = b.vec4('FogInfo', 'eye', Vector4.zero());
  final dx = v[kVWorld] - eye.x;
  final dy = v[kVWorld + 1] - eye.y;
  final dz = v[kVWorld + 2] - eye.z;
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

/// `TowardsEye` — `P7`: back along the ray that reached this fragment, to
/// the eye through a perspective lens and against the view axis through an
/// orthographic one.
Vector3 towardsEye(Float32List v, ShaderBindings b) {
  if (orthographic(b)) {
    final forward = b.vec4('FogInfo', 'forward', Vector4.zero());
    return Vector3(-forward.x, -forward.y, -forward.z);
  }
  final eye = b.vec4('FogInfo', 'eye', Vector4.zero());
  return Vector3(
    eye.x - v[kVWorld],
    eye.y - v[kVWorld + 1],
    eye.z - v[kVWorld + 2],
  )..normalize();
}

/// `ViewDepth`: how far this fragment is along the view axis, in world metres.
///
/// What the surface buffer's alpha holds. A depth rather than a distance, and
/// the difference only shows on an orthographic camera, whose rays are parallel
/// rather than meeting at the eye: a distance from the eye names a sphere, and
/// a reader cannot tell which point of a parallel ray it means. A depth names a
/// plane, which every ray crosses once.
double viewDepth(Float32List v, ShaderBindings b) {
  final eye = b.vec4('FogInfo', 'eye', Vector4.zero());
  final forward = b.vec4('FogInfo', 'forward', Vector4.zero());
  return (v[kVWorld] - eye.x) * forward.x +
      (v[kVWorld + 1] - eye.y) * forward.y +
      (v[kVWorld + 2] - eye.z) * forward.z;
}

/// `WorldAtDepth` / `WorldAt`: the point [uv] is looking at, [depth] metres
/// along the view axis.
///
/// The reader's half of what [viewDepth] writes, and one copy for the two
/// passes that need it — `ssao.frag` and `reflections.frag` transcribe the same
/// six lines, and two copies of a reconstruction is two chances to reconstruct
/// somewhere different.
///
/// **Both ends of the ray are unprojected**, rather than starting it at [eye].
/// An orthographic camera's rays are parallel and meet nowhere, so a ray from
/// the camera position is not the ray the pixel looks along, and every point an
/// isometric scene reconstructed would land somewhere it is not. Under a
/// perspective camera the two agree, so this costs one matrix multiply and buys
/// a projection.
///
/// [inverse] carries the framebuffer origin, so v runs the other way from
/// clip-space y — see `UvFromNdc`.
Vector3 worldAtDepth(
  Matrix4 inverse,
  Vector3 eye,
  Vector3 axis,
  double u,
  double v,
  double depth,
) {
  final PixelRay(:origin, :along) = pixelRay(inverse, u, v);
  return origin +
      along * ((depth - (origin - eye).dot(axis)) / along.dot(axis));
}

/// `PixelRay`: where the ray through [u], [v] starts and which way it goes.
///
/// Two unprojections rather than one and the camera position, which is the
/// whole of what makes an orthographic camera work here — see [worldAtDepth].
/// The direction is also the direction the pixel *looks*, which is what a
/// reflection reflects about.
PixelRay pixelRay(Matrix4 inverse, double u, double v) {
  final x = u * 2.0 - 1.0;
  final y = 1.0 - v * 2.0;
  final Vector4 nearH = inverse * Vector4(x, y, 0.0, 1.0);
  final Vector4 farH = inverse * Vector4(x, y, 1.0, 1.0);
  final origin = Vector3(nearH.x, nearH.y, nearH.z)..scale(1.0 / nearH.w);
  return PixelRay(
    origin: origin,
    along: Vector3(farH.x, farH.y, farH.z)
      ..scale(1.0 / farH.w)
      ..sub(origin)
      ..normalize(),
  );
}

/// The ray through one pixel, as [pixelRay] answers it.
final class PixelRay {
  /// A ray from [origin] going [along].
  const PixelRay({required this.origin, required this.along});

  /// Where the ray starts, on the near plane, in world space.
  final Vector3 origin;

  /// Which way it goes, a unit vector in world space.
  final Vector3 along;

  @override
  bool operator ==(Object other) =>
      other is PixelRay && other.origin == origin && other.along == along;

  @override
  int get hashCode => Object.hash(origin, along);

  @override
  String toString() => 'PixelRay(origin: $origin, along: $along)';
}

/// `WriteSurfaceGeometry`: the octahedral normal, the roughness, the depth.
///
/// Called from the same place that writes colour, so a surface cannot be lit
/// into the frame without also describing itself — which is the failure that
/// leaves a screen-space effect reflecting whatever was in the buffer before.
///
/// **Metres along the view axis rather than `coord.z`**, matching the GLSL:
/// this rasteriser keeps its buffers in float32 and could store either, but the
/// backends it is compared against cannot — a window depth in their half float
/// stops distinguishing surfaces half a metre apart at twenty, which drew bands
/// across the occlusion in every scene. Storing what the readers actually
/// subtract costs nothing here and is the only version that survives the trip.
///
/// A debug pass takes the buffer over rather than getting one of its own, the
/// way the GLSL does: the surface buffer already has an attachment, a viewer
/// and a golden, and a second one would need all three built before it could
/// answer anything.
void writeSurface(
  FragmentContext c,
  Float32List v,
  ShaderBindings b,
  Vector3 normal,
  double roughness,
) {
  final depth = viewDepth(v, b);
  // A debug pass takes the buffer over rather than getting one of its own, as
  // `WriteSurfaceGeometry` does with `g_debug_surface_on`.
  final debug = c.debugSurface;
  if (debug != null) {
    c.surface = Vector4(debug.x, debug.y, debug.z, depth);
    return;
  }
  final encoded = encodeSurfaceNormal(normal);
  c.surface = Vector4(encoded.x, encoded.y, roughness.clamp(0.0, 1.0), depth);
}

/// `ApplyFog` from `color.glsl`: fades [color] toward the fog with distance.
///
/// Exponential rather than linear, for the reason the GLSL gives: linear fog
/// has a visible plane where it starts. The early return at zero density is
/// not an optimisation — it is what keeps a scene with no fog byte-identical,
/// which is what the golden sets are recorded against.
///
/// A height fog (`P5`) is the same fog with its density averaged over the ray
/// in closed form, from the falloff in `eye.w`; nought there skips it, as the
/// GLSL does, for the same reason the early return is there.
Vector3 applyFog(Vector3 color, Float32List v, ShaderBindings b) {
  final fog = b.vec4('FogInfo', 'fog', Vector4.zero());
  var density = fog.w;
  if (density <= 0.0) return color;

  // A linear fog's ramp — 1.0.0-rc.3: none before `projection.y`, all past
  // `projection.z`, as the GLSL takes it.
  final range = b.vec4('FogInfo', 'projection', Vector4.zero());
  if (range.z > range.y) {
    final ramp = ((eyeDistance(v, b) - range.y) / (range.z - range.y)).clamp(
      0.0,
      1.0,
    );
    return Vector3(
      color.x + (fog.x - color.x) * ramp,
      color.y + (fog.y - color.y) * ramp,
      color.z + (fog.z - color.z) * ramp,
    );
  }

  final falloff = b.vec4('FogInfo', 'eye', Vector4.zero()).w;
  if (falloff > 0.0) {
    final eyeY = b.vec4('FogInfo', 'eye', Vector4.zero()).y;
    final k = falloff * (v[kVWorld + 1] - eyeY);
    density *= k.abs() > 1e-3 ? (1.0 - math.exp(-k)) / k : 1.0 - 0.5 * k;
  }

  final t = math.exp(-density * eyeDistance(v, b)).clamp(0.0, 1.0);

  return Vector3(
    fog.x * (1.0 - t) + color.x * t,
    fog.y * (1.0 - t) + color.y * t,
    fog.z * (1.0 - t) + color.z * t,
  );
}

/// `WriteSurface` from `color.glsl`: the lit colour, faded by the fog, written
/// beside the surface geometry.
///
/// One function rather than two calls at each of five sites, because that is
/// what the GLSL is — there the fog and the geometry are written together, and
/// a transcription that splits them is one where a shader can be fogged and the
/// next one forgotten. That is exactly what had happened: of everything drawn,
/// only the three particle shaders faded with distance, and every road, wall
/// and car was drawn at full contrast to the horizon. A test that passed
/// `FogSettings` to this rasteriser was measuring a renderer with no weather.
Vector4 writeLit(
  FragmentContext c,
  Float32List v,
  ShaderBindings b, {
  required Vector3 color,
  required double alpha,
  required Vector3 normal,
  required double roughness,

  /// How much light a transmissive surface lets through, nought to one.
  double passThrough = 0.0,
}) {
  writeSurface(c, v, b, normal, roughness);
  // `g_premultiply`: a blended material's colour is weighted by its alpha,
  // after the fog, because the blend takes its source premultiplied.
  final weight = premultiplies(b) ? alpha : 1.0;
  final fogged = applyFog(color, v, b);
  return writeWeightedBlended(
    c,
    v,
    b,
    // `g_pass_through`: a thin pane lets that share of what is behind it
    // through the blend.
    Vector4(
      fogged.x * weight,
      fogged.y * weight,
      fogged.z * weight,
      alpha * (1.0 - passThrough),
    ),
  );
}

/// `g_premultiply` as `ReadSurface` sets it: `material2.x` between -1 and
/// nought, which the engine writes for `MaterialAlphaMode.blend` alone.
///
/// Asked of the bindings rather than carried on the surface, because it is
/// the material's mode and not anything the fragment computed.
bool premultiplies(ShaderBindings b) {
  final cutoff = b
      .vec4('FragInfo', 'material2', Vector4(-1.0, 1.0, 1.0, 1.0))
      .x;
  return cutoff < 0.0 && cutoff > -0.75;
}

/// `WeightedBlendedWeight` from `color.glsl` — `R8`: McGuire and Bavoil's
/// depth weight, times [alpha].
double weightedBlendedWeight(double alpha, Float32List v, ShaderBindings b) {
  final z = viewDepth(v, b).abs();
  final near = z / 5.0;
  final far = z / 200.0;
  final far3 = far * far * far;
  return alpha * (10.0 / (1e-5 + near * near + far3 * far3)).clamp(1e-2, 3e3);
}

/// `WriteWeightedBlended` from `color.glsl` — `R8`: [color] as it stands
/// unless `FogInfo.forward.w` asks for the accumulation target's share (1),
/// the revealage target's (2), or both, the second into attachment one (3).
Vector4 writeWeightedBlended(
  FragmentContext c,
  Float32List v,
  ShaderBindings b,
  Vector4 color,
) {
  final mode = b.vec4('FogInfo', 'forward', Vector4.zero()).w;
  if (mode <= 0.5) return color;
  final alpha = color.w;
  final weight = weightedBlendedWeight(alpha, v, b);
  if (mode > 2.5) c.surface = Vector4.all(alpha);
  return mode > 1.5 && mode < 2.5
      ? Vector4.all(alpha)
      : Vector4(
          color.x * weight,
          color.y * weight,
          color.z * weight,
          alpha * weight,
        );
}

/// The Khronos PBR Neutral tone mapper, from `composite.frag`.
///
/// Transcribed rather than replaced with something simpler: this is the one
/// part of the chain that is pure arithmetic on a colour, so a Reinhard curve
/// here would make every cell of the comparison differ for a reason that has
/// nothing to do with the backend.
Vector3 tonemapNeutral(Vector3 color) {
  const startCompression = 0.8 - 0.04;
  const desaturation = 0.15;

  final minChannel = math.min(color.x, math.min(color.y, color.z));
  final offset = minChannel < 0.08
      ? minChannel - 6.25 * minChannel * minChannel
      : 0.04;
  final c = Vector3(color.x - offset, color.y - offset, color.z - offset);

  final peak = math.max(c.x, math.max(c.y, c.z));
  if (peak < startCompression) return c;

  const d = 1.0 - startCompression;
  final newPeak = 1.0 - d * d / (peak + d - startCompression);
  c.scale(newPeak / peak);

  final desaturate = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
  return Vector3(
    c.x + (newPeak - c.x) * desaturate,
    c.y + (newPeak - c.y) * desaturate,
    c.z + (newPeak - c.z) * desaturate,
  );
}

/// `TonemapAces` from `composite.frag`: the Narkowicz fit.
Vector3 tonemapAces(Vector3 color) {
  const a = 2.51;
  const b = 0.03;
  const c = 2.43;
  const d = 0.59;
  const e = 0.14;
  double curve(double x) =>
      ((x * (a * x + b)) / (x * (c * x + d) + e)).clamp(0.0, 1.0);
  return Vector3(curve(color.x), curve(color.y), curve(color.z));
}

/// `AgxSigmoid` from `composite.frag`: the log sigmoid, display-encoded out.
Vector3 agxSigmoid(Vector3 color) {
  const minEv = -12.47393;
  const maxEv = 4.026069;

  double curve(double channel) {
    final logged = (math.log(math.max(channel, 1e-10)) / math.ln2).clamp(
      minEv,
      maxEv,
    );
    final v = (logged - minEv) / (maxEv - minEv);
    final v2 = v * v;
    final v4 = v2 * v2;
    final shaped =
        15.5 * v4 * v2 -
        40.14 * v4 * v +
        31.96 * v4 -
        6.868 * v2 * v +
        0.4298 * v2 +
        0.1191 * v -
        0.00232;
    return shaped.clamp(0.0, 1.0);
  }

  return Vector3(curve(color.x), curve(color.y), curve(color.z));
}

/// `TonemapAgxFull` from `composite.frag`: code 5, now the same transform as
/// [tonemapAgx].
Vector3 tonemapAgxFull(Vector3 color) => tonemapAgx(color);

/// `TonemapAgx` from `composite.frag`: inset, sigmoid, outset, linearise.
///
/// **The matrices are written out row by row here on purpose.** GLSL's `mat3`
/// takes its arguments column-major and this backend has no `mat3` at all, so
/// the one place the two implementations could silently disagree is the
/// transpose. Multiplying by hand, with the rows named, makes the convention
/// visible instead of hiding it inside a constructor whose order has to be
/// remembered — and `tonemap_curve_test.dart` checks the two backends against
/// each other on a colour whose hue would drift if either were transposed.
Vector3 tonemapAgx(Vector3 color) {
  Vector3 apply(Vector3 v, List<double> r0, List<double> r1, List<double> r2) =>
      Vector3(
        r0[0] * v.x + r0[1] * v.y + r0[2] * v.z,
        r1[0] * v.x + r1[1] * v.y + r1[2] * v.z,
        r2[0] * v.x + r2[1] * v.y + r2[2] * v.z,
      );

  // `M * v` with these as the rows of M, matching the shader's use of the
  // same literals through GLSL's column-major `mat3` — which is to say the
  // shader's `mat3(...)` holds this matrix transposed, and the product is the
  // same because the shader multiplies on the same side. Checked rather than
  // reasoned about: see the cross-backend case in the test.
  const inset0 = <double>[
    0.842479062253094,
    0.0784335999999992,
    0.0792237451477643,
  ];
  const inset1 = <double>[
    0.0423282422610123,
    0.878468636469772,
    0.0791661274605434,
  ];
  const inset2 = <double>[0.0423756549057051, 0.0784336, 0.879142973793104];
  const outset0 = <double>[
    1.19687900512017,
    -0.0980208811401368,
    -0.0990297440797205,
  ];
  const outset1 = <double>[
    -0.0528968517574562,
    1.15190312990417,
    -0.0989611768448433,
  ];
  const outset2 = <double>[
    -0.0529716355144438,
    -0.0980434501171241,
    1.15107367264116,
  ];

  final inset = apply(
    Vector3(
      math.max(color.x, 0.0),
      math.max(color.y, 0.0),
      math.max(color.z, 0.0),
    ),
    inset0,
    inset1,
    inset2,
  );
  final out = apply(agxSigmoid(inset), outset0, outset1, outset2);
  // Back to linear, as the shader's `pow(max(v, 0.0), 2.2)`: the sigmoid's
  // output is display-encoded, and the sRGB encode after the grade is the
  // only encode this frame should get.
  double linear(double v) =>
      portablePow11Over5(math.max(v, 0.0)).clamp(0.0, 1.0);
  return Vector3(linear(out.x), linear(out.y), linear(out.z));
}

/// `TonemapReinhard` from `composite.frag`, extended so white reaches white.
Vector3 tonemapReinhard(Vector3 color) {
  const white = 4.0;
  double curve(double x) =>
      (x * (1.0 + x / (white * white)) / (1.0 + x)).clamp(0.0, 1.0);
  return Vector3(curve(color.x), curve(color.y), curve(color.z));
}

/// `TonemapBy` from `composite.frag`: whichever curve the number names.
///
/// The numbers are `TonemapCurve`'s own and are part of the uniform layout —
/// see `composite.frag`'s note on why 1 is the default rather than 0.
///
/// Code 6 is a display transform the composite reads from a table; with no
/// table to hand, this answers with the function the engine's own table is
/// baked from — [tonemapAces2] — which the table approximates to its
/// sampling.
Vector3 tonemapBy(Vector3 color, int curve) => switch (curve) {
  1 => tonemapNeutral(color),
  2 => tonemapAces(color),
  3 => tonemapAgx(color),
  4 => tonemapReinhard(color),
  5 => tonemapAgxFull(color),
  6 => tonemapAces2(color),
  _ => color,
};

/// The ACES 2.0 SDR tonescale (100 nits), hue held, with a path to white —
/// what `make_tables.dart` bakes into `EngineTables.aces2Display` — `L2`.
Vector3 tonemapAces2(Vector3 color) {
  final peak = math.max(color.x, math.max(color.y, color.z));
  if (peak <= 0.0) return Vector3.zero();
  final mapped = _aces2Tonescale(peak) / 100.0;
  final scale = mapped / peak;
  final white = mapped * mapped * mapped;
  double channel(double c) =>
      (c * scale * (1.0 - white) + mapped * white).clamp(0.0, 1.0);
  return Vector3(channel(color.x), channel(color.y), channel(color.z));
}

/// `aces2Tonescale` in `make_tables.dart`, at a peak of 100 nits.
double _aces2Tonescale(double x) {
  const nR = 100.0;
  const peak = 100.0;
  const g = 1.15;
  const c = 0.18;
  const cD = 10.013;
  const t1 = 0.04;
  const rHit = 128.0;
  final m0 = peak / nR;
  final m1 = 0.5 * (m0 + math.sqrt(m0 * (m0 + 4.0 * t1)));
  final u = math.pow((rHit / m1) / ((rHit / m1) + 1.0), g);
  final m = m1 / u;
  const cT = cD / nR;
  final gIp = 0.5 * (cT + math.sqrt(cT * (cT + 4.0 * t1)));
  final ratio = math.pow(gIp / m, 1.0 / g);
  final gIpp2 = -(m1 * ratio) / (ratio - 1.0);
  final w2 = c / gIpp2;
  final s2 = w2 * m1;
  final u2 = math.pow((rHit / m1) / ((rHit / m1) + w2), g);
  final m2 = m1 / u2;
  final f = m2 * math.pow(math.max(0.0, x) / (x + s2), g);
  return math.max(0.0, f * f / (f + t1)) * nR;
}
