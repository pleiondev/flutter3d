/// Decodes `materials`, `textures` and `samplers` into engine
/// [SurfaceMaterial]s.
///
/// **A part of `gltf_loader.dart`, not a file of its own**, for the same
/// reason as the rest of this pipeline's phases: it reads the private JSON
/// helpers (`_mapList`, `_asInt`, ...) declared at the bottom of
/// `gltf_loader.dart`, and those stay unexported by staying in the same
/// library.
part of 'gltf_loader.dart';

extension _GltfMaterials on GltfLoader {
  // ---------------------------------------------------------------- materials

  List<SurfaceMaterial> _decodeMaterials(
    Map<String, Object?> json,
    List<String> warnings,
  ) {
    final materials = _mapList(json['materials']);
    final textures = _mapList(json['textures']);
    final samplers = _mapList(json['samplers']);

    TextureBinding? textureRef(Object? value) {
      if (value is! Map) return null;
      final textureIndex = _asInt(value['index']);
      if (textureIndex == null ||
          textureIndex < 0 ||
          textureIndex >= textures.length) {
        return null;
      }
      final texture = textures[textureIndex];
      // The core image first, when there is one. `KHR_texture_basisu` says a
      // reader that supports it should prefer its KTX2 over the core PNG. This
      // reader does support it — ETC1S and, since `gfx-78n`, UASTC with its
      // Zstandard wrapper — but both are *unpacked* to RGBA8, so beside a PNG
      // the KTX2 buys no memory and is the lossier of the two. The PNG wins
      // while it exists, and the extension's source is what a file that ships
      // only the KTX2 falls back to — which is the file that used to lose its
      // texture here with a one-line warning.
      final imageIndex =
          _asInt(texture['source']) ?? _basisuSource(texture, warnings);
      if (imageIndex == null) {
        warnings.add(
          'textures[$textureIndex] has neither a core "source" image nor a '
          'KHR_texture_basisu one; ignored.',
        );
        return null;
      }

      final samplerIndex = _asInt(texture['sampler']);
      final sampler =
          samplerIndex != null &&
              samplerIndex >= 0 &&
              samplerIndex < samplers.length
          ? _decodeSampler(samplers[samplerIndex])
          : const TextureSampling();

      final texCoord = _asInt(value['texCoord']) ?? 0;
      if (texCoord != 0) {
        warnings.add(
          'A texture uses TEXCOORD_$texCoord; only set 0 is decoded.',
        );
      }

      // A texture info's own extensions, not the material's. Only files that
      // put `KHR_texture_transform` in `extensionsRequired` were ever
      // refused, and the commoner atlas export lists it under
      // `extensionsUsed` only.
      //
      // `fmt-19` gave the numbers somewhere to go, and they are carried, not
      // applied: a writer gets back what the file said. How they are honoured
      // is a question about the whole material and about the model that draws
      // it, so whoever draws it answers — see `ModelAsset.fromDocument`.
      final infoExtensions = value['extensions'];
      final transformExt = infoExtensions is Map
          ? infoExtensions['KHR_texture_transform']
          : null;
      final transformMap = transformExt is Map
          ? transformExt.cast<String, Object?>()
          : const <String, Object?>{};

      return TextureBinding(
        imageIndex: imageIndex,
        texCoordSet: texCoord,
        sampling: sampler,
        transform: transformExt == null
            ? null
            : TextureTransform(
                offset: _vec2(transformMap['offset']),
                scale: _vec2(transformMap['scale']),
                rotation: _asDouble(transformMap['rotation']) ?? 0.0,
              ),
      );
    }

    return <SurfaceMaterial>[
      for (final MapEntry(key: index, value: material)
          in materials.asMap().entries)
        () {
          final pbr = material['pbrMetallicRoughness'];
          final pbrMap = pbr is Map
              ? pbr.cast<String, Object?>()
              : <String, Object?>{};
          final extensions = material['extensions'];
          final extensionsMap = extensions is Map
              ? extensions.cast<String, Object?>()
              : <String, Object?>{};

          final emissiveStrengthExt =
              extensionsMap['KHR_materials_emissive_strength'];
          final normalTex = material['normalTexture'];
          final occlusionTex = material['occlusionTexture'];

          final name = material['name'];
          final alphaMode = material['alphaMode'];

          // An older exporter's specular-glossiness material, with no
          // metal-rough of its own beside it: converted on read.
          final specGloss =
              extensionsMap['KHR_materials_pbrSpecularGlossiness'];
          final converted = pbr is! Map && specGloss is Map
              ? _metalRoughFromSpecGloss(
                  specGloss.cast<String, Object?>(),
                  textureRef,
                  warnings,
                  'materials[$index]',
                )
              : null;

          return SurfaceMaterial(
            name: name is String ? name : null,
            // Linear in the file and in the engine, taken as it is.
            baseColor:
                converted?.baseColor ??
                _linearTint(_vec4(pbrMap['baseColorFactor'])),
            metallic:
                converted?.metallic ??
                _asDouble(pbrMap['metallicFactor']) ??
                1.0,
            roughness:
                converted?.roughness ??
                _asDouble(pbrMap['roughnessFactor']) ??
                1.0,
            baseColorTexture: converted == null
                ? textureRef(pbrMap['baseColorTexture'])
                : converted.baseColorTexture,
            metallicRoughnessTexture: textureRef(
              pbrMap['metallicRoughnessTexture'],
            ),
            normalTexture: textureRef(normalTex),
            normalScale: normalTex is Map
                ? (_asDouble(normalTex['scale']) ?? 1.0)
                : 1.0,
            occlusionTexture: textureRef(occlusionTex),
            occlusionStrength: occlusionTex is Map
                ? (_asDouble(occlusionTex['strength']) ?? 1.0)
                : 1.0,
            emissiveTexture: textureRef(material['emissiveTexture']),
            emissive: switch (_vec3(material['emissiveFactor'])) {
              final Vector3 c => LinearColor(c.x, c.y, c.z),
              null => LinearColor.black,
            },
            emissiveStrength: emissiveStrengthExt is Map
                ? (_asDouble(emissiveStrengthExt['emissiveStrength']) ?? 1.0)
                : 1.0,
            alphaMode: switch (alphaMode) {
              'MASK' => SurfaceAlphaMode.mask,
              'BLEND' => SurfaceAlphaMode.blend,
              _ => SurfaceAlphaMode.opaque,
            },
            alphaCutoff: _asDouble(material['alphaCutoff']) ?? 0.5,
            doubleSided: material['doubleSided'] == true,
            unlit: extensionsMap.containsKey('KHR_materials_unlit'),
            extensions: materialExtensionsFromJson(
              extensionsMap,
              texture: textureRef,
              onIssue: (Issue issue) => warnings.add(issue.message),
              where: 'materials[$index]',
            ),
            extras: _extrasOf(material),
          );
        }(),
    ];
  }
}

/// The reflectance every dielectric is taken to have, F0 = 4 %, as the
/// metal-rough model assumes.
const double _dielectricSpecular = 0.04;

/// A `KHR_materials_pbrSpecularGlossiness` material as metal-rough: the
/// conversion Khronos publishes beside the extension's archive.
///
/// **The factors exactly, the textures as far as they go.** Metalness is
/// solved from how bright the diffuse and the specular colours are, the
/// base colour blended between the two by it, and roughness is one minus
/// glossiness. The diffuse texture becomes the base colour texture, which it
/// is for anything that is not metal. The specular-glossiness texture would
/// need its texels converted one by one, which a reader handing images on
/// undecoded cannot do: it is dropped with a warning naming [where], and
/// the factors stand for the whole surface.
({
  LinearColor baseColor,
  double metallic,
  double roughness,
  TextureBinding? baseColorTexture,
})
_metalRoughFromSpecGloss(
  Map<String, Object?> specGloss,
  TextureBinding? Function(Object? value) textureRef,
  List<String> warnings,
  String where,
) {
  final diffuse = _vec4(specGloss['diffuseFactor']) ?? Vector4(1, 1, 1, 1);
  final specular = _vec3(specGloss['specularFactor']) ?? Vector3(1, 1, 1);
  final glossiness = (_asDouble(specGloss['glossinessFactor']) ?? 1.0).clamp(
    0.0,
    1.0,
  );
  if (specGloss['specularGlossinessTexture'] != null) {
    warnings.add(
      '$where: KHR_materials_pbrSpecularGlossiness\'s '
      'specularGlossinessTexture is not converted; its factors stand for '
      'the whole surface.',
    );
  }

  double brightness(double r, double g, double b) =>
      math.sqrt(0.299 * r * r + 0.587 * g * g + 0.114 * b * b);

  final specularStrength = math.max(
    specular.x,
    math.max(specular.y, specular.z),
  );
  final oneMinusSpecular = 1.0 - specularStrength;
  final diffuseBrightness = brightness(diffuse.x, diffuse.y, diffuse.z);
  final specularBrightness = brightness(specular.x, specular.y, specular.z);
  final metallic = specularBrightness < _dielectricSpecular
      ? 0.0
      : () {
          const a = _dielectricSpecular;
          final b =
              diffuseBrightness * oneMinusSpecular / (1.0 - a) +
              specularBrightness -
              2.0 * a;
          final c = a - specularBrightness;
          final discriminant = math.max(b * b - 4.0 * a * c, 0.0);
          return ((-b + math.sqrt(discriminant)) / (2.0 * a)).clamp(0.0, 1.0);
        }();

  double channel(double d, double s) {
    final fromDiffuse =
        d *
        oneMinusSpecular /
        (1.0 - _dielectricSpecular) /
        math.max(1.0 - metallic, 1e-4);
    final fromSpecular =
        (s - _dielectricSpecular * (1.0 - metallic)) / math.max(metallic, 1e-4);
    final t = metallic * metallic;
    return (fromDiffuse + (fromSpecular - fromDiffuse) * t).clamp(0.0, 1.0);
  }

  return (
    baseColor: LinearColor(
      channel(diffuse.x, specular.x),
      channel(diffuse.y, specular.y),
      channel(diffuse.z, specular.z),
      diffuse.w,
    ),
    metallic: metallic,
    roughness: 1.0 - glossiness,
    baseColorTexture: textureRef(specGloss['diffuseTexture']),
  );
}

TextureSampling _decodeSampler(Map<String, Object?> sampler) {
  // Filter codes: 9728 NEAREST, 9729 LINEAR, plus the four mipmap variants
  // (9984 NEAREST_MIPMAP_NEAREST, 9985 LINEAR_MIPMAP_NEAREST,
  // 9986 NEAREST_MIPMAP_LINEAR, 9987 LINEAR_MIPMAP_LINEAR). The two mipmap
  // pairs disagree only on whether the *mip level* is interpolated, which is
  // `mipLinear` below and is a separate question from `minLinear` — losing
  // that distinction is what let 9985 and 9987 decode identically before.
  final magFilter = _asInt(sampler['magFilter']);
  final minFilter = _asInt(sampler['minFilter']);

  SamplerAddressMode wrap(Object? code) => switch (_asInt(code)) {
    33071 => SamplerAddressMode.clampToEdge,
    33648 => SamplerAddressMode.mirror,
    _ => SamplerAddressMode.repeat,
  };

  return TextureSampling(
    magLinear: magFilter != 9728,
    minLinear: minFilter != 9728 && minFilter != 9984 && minFilter != 9986,
    useMipmaps: minFilter == null || minFilter >= 9984,
    mipLinear: minFilter != 9984 && minFilter != 9985,
    wrapS: wrap(sampler['wrapS']),
    wrapT: wrap(sampler['wrapT']),
  );
}

/// The `magFilter` and `minFilter` GL constant pair a glTF writer should emit
/// for [sampling] — the exact inverse of [_decodeSampler]'s filter half, so a
/// document decoded from glTF and written back out names the same constant it
/// arrived with, mipmap variant included.
GltfFilters toGltfFilters(TextureSampling sampling) {
  final magFilter = sampling.magLinear ? 9729 : 9728;
  final minLinear = sampling.minLinear;
  final minFilter = switch (sampling.useMipmaps) {
    false => minLinear ? 9729 : 9728,
    true when !sampling.mipLinear => minLinear ? 9985 : 9984,
    true => minLinear ? 9987 : 9986,
  };
  return GltfFilters(magFilter: magFilter, minFilter: minFilter);
}

/// A glTF sampler's two filter constants, as GL numbers them: what
/// [toGltfFilters] answers.
final class GltfFilters {
  /// The pair [magFilter] and [minFilter].
  const GltfFilters({required this.magFilter, required this.minFilter});

  /// The magnification filter: 9728 `NEAREST` or 9729 `LINEAR`.
  final int magFilter;

  /// The minification filter: 9728 or 9729 without mipmaps, 9984 to 9987
  /// with them.
  final int minFilter;

  @override
  bool operator ==(Object other) =>
      other is GltfFilters &&
      other.magFilter == magFilter &&
      other.minFilter == minFilter;

  @override
  int get hashCode => Object.hash(magFilter, minFilter);

  @override
  String toString() => 'GltfFilters($magFilter, $minFilter)';
}
