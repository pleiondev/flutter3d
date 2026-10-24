/// The subsurface, cloth and hair models — D49: `lighting/subsurface.frag`,
/// `lighting/cloth.frag` and `lighting/hair.frag`, each answering a light
/// from both sides through `accumulateLightsBothSides`, as
/// `lib/lit_models.glsl` has them.
///
/// Each model's numbers come in a block of its own, the model's slot table
/// (D21): the renderer binds every member, at its default where the
/// material sets none. The defaults below are those same defaults, for a
/// stage a test binds by hand.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_shaders/flutter3d_shaders.dart' show dielectricF0;
import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart';
import 'cpu_shaders_layout.dart';
import 'cpu_shaders_lighting.dart';
import 'cpu_shaders_ltc.dart';
import 'cpu_shaders_surface.dart';

const double _pi = math.pi;

/// `kLmMinRoughness`.
const double _minRoughness = 0.045;

/// [member] of [block] as three floats, or [fallback].
Vector3 _vec3(ShaderBindings b, String block, String member, Vector3 fallback) {
  final data = b.read(block, member);
  if (data == null || data.length < 3) return fallback;
  return Vector3(data[0], data[1], data[2]);
}

/// [member] of [block] as one float, or [fallback].
double _float(ShaderBindings b, String block, String member, double fallback) {
  final data = b.read(block, member);
  if (data == null || data.isEmpty) return fallback;
  return data[0];
}

/// `LmGgx`.
double _ggx(double nDotH, double alpha) {
  final a = nDotH * alpha;
  final k = alpha / math.max(1.0 - nDotH * nDotH + a * a, 1e-7);
  return k * k / _pi;
}

/// `LmSmith`.
double _smith(double nDotV, double nDotL, double alpha) {
  final a2 = alpha * alpha;
  final lambdaV = nDotL * math.sqrt(nDotV * nDotV * (1.0 - a2) + a2);
  final lambdaL = nDotV * math.sqrt(nDotL * nDotL * (1.0 - a2) + a2);
  return 0.5 / math.max(lambdaV + lambdaL, 1e-5);
}

/// `LmSchlick`.
Vector3 _schlick(Vector3 f0, double vDotH) {
  final f = math.pow(1.0 - vDotH, 5.0).toDouble();
  return Vector3(
    f0.x + (1.0 - f0.x) * f,
    f0.y + (1.0 - f0.y) * f,
    f0.z + (1.0 - f0.z) * f,
  );
}

/// `LmCharlie`.
double _charlie(double roughness, double nDotH) {
  final invAlpha = 1.0 / (roughness * roughness);
  final sin2h = math.max(1.0 - nDotH * nDotH, 0.0078125);
  return (2.0 + invAlpha) *
      math.pow(sin2h, invAlpha * 0.5).toDouble() /
      (2.0 * _pi);
}

/// `LmNeubelt`.
double _neubelt(double nDotV, double nDotL) =>
    1.0 / math.max(4.0 * (nDotL + nDotV - nDotL * nDotV), 1e-4);

/// `reflect(-v, n)`.
Vector3 _reflect(Vector3 view, Vector3 n) => n * (2.0 * n.dot(view)) - view;

/// The environment the models are lit by: `LmLevels`, `LmIrradiance`,
/// `LmPrefiltered` and `LmSpecularAmbient`, read once per fragment.
final class _Environment {
  _Environment(this.b)
    : levels = b.vec4('FragInfo', 'frame_params', Vector4.zero()).w,
      strength = b.vec4('FragInfo', 'material', Vector4.zero()).z,
      cube = b.textures['environment_texture'];

  final ShaderBindings b;
  final double levels;
  final double strength;
  final BoundTexture? cube;

  bool get present => levels > 0.0 && cube != null;

  /// `LmIrradiance`.
  Vector3 irradiance(Surface s, Vector3 direction) {
    final cube = this.cube;
    if (!present || cube == null) return s.ambient.clone();
    final texel = cube.sampleCube(
      direction.x,
      direction.y,
      direction.z,
      levels,
    );
    return Vector3(texel.x, texel.y, texel.z)..scale(strength);
  }

  /// `LmPrefiltered`.
  Vector3 prefiltered(Vector3 direction, double roughness) {
    final cube = this.cube;
    if (!present || cube == null) return Vector3.zero();
    final texel = cube.sampleCube(
      direction.x,
      direction.y,
      direction.z,
      roughness.clamp(0.0, 1.0) * levels,
    );
    return Vector3(texel.x, texel.y, texel.z)..scale(strength);
  }

  /// `LmSpecularAmbient`.
  Vector3 specular(Surface s, Vector3 f0, double roughness) {
    final ab = envBrdf(b.textures['ltc_texture'], roughness, s.nDotV);
    final seen = prefiltered(_reflect(s.view, s.normal), roughness);
    return Vector3(
      seen.x * (f0.x * ab.scale + ab.bias),
      seen.y * (f0.y * ab.scale + ab.bias),
      seen.z * (f0.z * ab.scale + ab.bias),
    );
  }
}

/// `writeDebugView`, then `writeLit` with the surface's own roughness: the
/// end of every stage in this file.
Vector4 _finish(
  FragmentContext c,
  Float32List v,
  ShaderBindings b,
  Surface s,
  Vector3 lit,
) =>
    writeDebugView(c, v, b, s, lit) ??
    writeLit(
      c,
      v,
      b,
      color: lit,
      alpha: s.alpha,
      normal: s.normal,
      roughness: s.roughness,
    );

/// `lighting/cloth.frag`: a Charlie sheen over a Lambert base, wrapping
/// round the terminator in the subsurface colour when there is one.
final class ClothShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Cloth`.
  const ClothShader();

  /// The model's block, as the slot table names it.
  static const String block = 'Cloth';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final sheenTint = _vec3(b, block, 'sheenColor', Vector3.all(1.0));
    final fromAlbedo = _float(b, block, 'sheenFromAlbedo', 1.0).clamp(0.0, 1.0);
    final subsurface = _vec3(b, block, 'subsurfaceColor', Vector3.zero());
    final wraps = subsurface.x + subsurface.y + subsurface.z > 0.0;
    final sheenRoughness = s.roughness.clamp(0.07, 1.0);
    double follow(double albedo) =>
        1.0 + (math.sqrt(math.max(albedo, 0.0)) - 1.0) * fromAlbedo;
    final sheen = Vector3(
      sheenTint.x * follow(s.albedo.x),
      sheenTint.y * follow(s.albedo.y),
      sheenTint.z * follow(s.albedo.z),
    );
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, front, back, cosine, toLight, visibility) {
        final nDotL = math.max(cosine, 0.0);
        final wrapped = wraps ? math.max((cosine + 0.5) / 2.25, 0.0) : nDotL;
        final diffuse = s.albedo * wrapped;
        if (wraps) {
          diffuse.multiply(
            Vector3(
              (subsurface.x + nDotL).clamp(0.0, 1.0),
              (subsurface.y + nDotL).clamp(0.0, 1.0),
              (subsurface.z + nDotL).clamp(0.0, 1.0),
            ),
          );
        }
        if (front == null) return diffuse..scale(visibility);
        final facing = s.normal.dot(front.direction).clamp(0.0, 1.0);
        final lobe =
            _charlie(sheenRoughness, front.nDotH) *
            _neubelt(s.nDotV, facing) *
            specularStrength *
            front.nDotL *
            _pi;
        return (diffuse + sheen * lobe)..scale(visibility);
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        (s.albedo.clone()..multiply(environment.irradiance(s, s.normal)))
          ..scale(indirectOcclusion);
    final table = b.textures['ltc_texture'];
    final sheenAlbedoAtView = table == null
        ? 0.0
        : sheenAlbedo(table, sheenRoughness, s.nDotV);
    final incoming = environment.present
        ? environment.prefiltered(_reflect(s.view, s.normal), sheenRoughness)
        : s.ambient.clone();
    ambient
      ..add(
        (sheen.clone()..multiply(incoming))
          ..scale(sheenAlbedoAtView * specularStrength * indirectOcclusion),
      )
      ..add(
        (s.albedo.clone()..multiply(sampleLightmap(v, b, c)))
          ..scale(indirectOcclusion),
      );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `lighting/subsurface.frag`: the metal-rough lobes in front, and the light
/// scattered back and carried through under them.
final class SubsurfaceShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Subsurface`.
  const SubsurfaceShader();

  /// The model's block, as the slot table names it.
  static const String block = 'Subsurface';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final colour = _vec3(b, block, 'subsurfaceColor', Vector3.all(1.0));
    final power = math.max(_float(b, block, 'scatterPower', 12.234), 0.0);
    final map = b.textures['material_thickness'];
    final mapped = map == null ? 1.0 : map.sample(v[kVUv], v[kVUv + 1]).x;
    final thickness = (_float(b, block, 'thickness', 0.5) * mapped).clamp(
      0.0,
      1.0,
    );
    final metallic = s.metallic.clamp(0.0, 1.0);
    final diffuseColour = s.albedo * (1.0 - metallic);
    final dielectric = Vector3.all(dielectricF0);
    final f0 = dielectric + (s.albedo - dielectric) * metallic;
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, front, back, cosine, toLight, visibility) {
        var colourOut = Vector3.zero();
        if (front != null) {
          final lobe = math.max(s.roughness, _minRoughness);
          final alpha = lobe * lobe;
          final f = _schlick(f0, front.vDotH);
          final specular =
              f *
              (_ggx(front.nDotH, alpha) *
                  _smith(s.nDotV, front.nDotL, alpha) *
                  specularStrength);
          colourOut =
              (Vector3(
                      diffuseColour.x * (1.0 - f.x) / _pi,
                      diffuseColour.y * (1.0 - f.y) / _pi,
                      diffuseColour.z * (1.0 - f.z) / _pi,
                    ) +
                    specular)
                ..scale(_pi * front.nDotL);
        }
        final through = s.view.dot(-toLight).clamp(0.0, 1.0);
        final forward = math.pow(2.0, through * power - power).toDouble();
        final backward =
            (cosine * thickness + (1.0 - thickness)).clamp(0.0, 1.0) * 0.5;
        final scattered =
            (backward + (1.0 - backward) * forward) * (1.0 - thickness);
        // Shadowed only as far as the material is thick — the GLSL's
        // reason.
        return colourOut.scaled(visibility) +
            (colour.clone()..multiply(diffuseColour)).scaled(
              scattered * (visibility + (1.0 - visibility) * (1.0 - thickness)),
            );
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        ((diffuseColour.clone()
                ..multiply(environment.irradiance(s, s.normal))) +
              environment.specular(s, f0, s.roughness))
          ..scale(indirectOcclusion);
    final behind =
        environment.irradiance(s, -s.normal) +
        (environment.present
            ? environment.prefiltered(-s.view, s.roughness)
            : s.ambient.clone());
    ambient
      ..add(
        (colour.clone()
            ..multiply(diffuseColour)
            ..multiply(behind))
          ..scale(0.5 * (1.0 - thickness) * indirectOcclusion),
      )
      ..add(
        (diffuseColour.clone()..multiply(sampleLightmap(v, b, c)))
          ..scale(indirectOcclusion),
      );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `LmStrand`: the direction a strand runs in along the surface.
Vector3 strandDirection(Surface s, Float32List v, {required bool bitangent}) {
  final raw = Vector3(v[kVTangent], v[kVTangent + 1], v[kVTangent + 2]);
  var t = raw - s.normal * s.normal.dot(raw);
  if (bitangent && t.length2 > 1e-12) {
    t = s.normal.cross(t.normalized()) * (v[kVTangent + 3] < 0.0 ? -1.0 : 1.0);
  }
  if (t.length2 <= 1e-12) {
    final up = s.normal.y.abs() < 0.999
        ? Vector3(0.0, 1.0, 0.0)
        : Vector3(1.0, 0.0, 0.0);
    t = up.cross(s.normal);
  }
  return t.normalized();
}

/// `lighting/hair.frag`: Kajiya and Kay's strands with Scheuermann's two
/// shifted highlights, a wrapped diffuse and the light shining through.
final class HairShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Hair`.
  const HairShader();

  /// The model's block, as the slot table names it.
  static const String block = 'Hair';

  /// `StrandHighlight`.
  static double highlight(Vector3 t, Vector3 v, Vector3 l, double exponent) {
    final h = (l + v)..normalize();
    final tDotH = t.dot(h);
    final sinTh = math.sqrt(math.max(1.0 - tDotH * tDotH, 0.0));
    final x = (tDotH + 1.0).clamp(0.0, 1.0);
    final ramp = x * x * (3.0 - 2.0 * x);
    return ramp * math.pow(sinTh, exponent).toDouble();
  }

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final primaryTint = _vec3(b, block, 'primaryTint', Vector3.all(1.0));
    final primaryShift = _float(b, block, 'primaryShift', 0.05);
    final secondaryTint = _vec3(b, block, 'secondaryTint', Vector3.all(1.0));
    final secondaryShift = _float(b, block, 'secondaryShift', -0.1);
    final transmission = _float(b, block, 'transmission', 0.5);
    final strand = strandDirection(
      s,
      v,
      bitangent: _float(b, block, 'alongBitangent', 0.0) > 0.5,
    );
    final alpha = math.max(s.roughness * s.roughness, 1e-3);
    final exponent = (2.0 / (alpha * alpha) - 2.0).clamp(4.0, 512.0);
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;
    final t1 = (strand + s.normal * primaryShift)..normalize();
    final t2 = (strand + s.normal * secondaryShift)..normalize();

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, front, back, cosine, toLight, visibility) {
        final wrapped = (cosine * 0.75 + 0.25).clamp(0.0, 1.0);
        final colour = s.albedo * wrapped;
        final highlights =
            primaryTint * highlight(t1, s.view, toLight, exponent) +
            (secondaryTint.clone()..multiply(s.albedo)) *
                highlight(t2, s.view, toLight, exponent * 0.25);
        colour.add(highlights..scale(0.5 * wrapped * specularStrength));
        final through = s.view.dot(-toLight).clamp(0.0, 1.0);
        colour.add(
          s.albedo * (transmission * math.pow(through, 8.0).toDouble()),
        );
        return colour..scale(visibility);
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        ((s.albedo.clone()..multiply(environment.irradiance(s, s.normal))) +
              (primaryTint.clone()..multiply(
                    environment.specular(s, Vector3.all(0.046), s.roughness),
                  ))
                  .scaled(specularStrength))
          ..scale(indirectOcclusion)
          ..add(
            (s.albedo.clone()..multiply(sampleLightmap(v, b, c)))
              ..scale(indirectOcclusion),
          );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}
