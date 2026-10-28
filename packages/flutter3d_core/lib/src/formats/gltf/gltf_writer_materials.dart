/// Encodes `document.materials` into glTF `materials`/`textures`/`samplers`,
/// the exact inverse of `gltf_loader_materials.dart`'s `_decodeMaterials`.
///
/// **A part of `gltf_writer.dart`**, so a texture reference can be built by
/// calling straight into the sampler/texture dedup tables kept here rather
/// than threading them through a public parameter list.
part of 'gltf_writer.dart';

extension _GltfWriterMaterials on GltfWriter {
  /// Builds `materials`, `samplers` and `textures`, in that dependency order
  /// so a material's texture reference can look up an index that already
  /// exists by the time it needs one.
  _WrittenMaterials _writeMaterials() {
    final samplers = <Map<String, Object?>>[];
    final samplerIndexByValue = <_SamplerKey, int>{};
    final textures = <Map<String, Object?>>[];
    final textureIndexByValue = <_TextureKey, int>{};
    // Declared before `textureInfo` below, which adds to it whenever a
    // binding's own `KHR_texture_transform` needs recording — a texture
    // info's own extension, unlike every other one here, which are all a
    // material's.
    final extensionsUsed = <String>{};

    // `KHR_texture_basisu` and `EXT_texture_webp` are the only extensions
    // this writer ever needs here: every other one degrades gracefully in a
    // reader that ignores it, but a texture with no core `source` has
    // nothing to fall back to.
    final extensionsRequired = <String>{};

    int? samplerIndexFor(TextureSampling sampling) {
      // The all-default sampler needs no `samplers` entry at all — a texture
      // with no `sampler` key already means exactly this under the spec, and
      // every hand-built `SurfaceMaterial` in this repository's own tests
      // uses the default, so skipping it keeps their glTF output free of a
      // sampler nothing asked for.
      if (sampling == const TextureSampling()) return null;
      final key = _SamplerKey(sampling);
      final existing = samplerIndexByValue[key];
      if (existing != null) return existing;
      final GltfFilters(:magFilter, :minFilter) = toGltfFilters(sampling);
      samplers.add(<String, Object?>{
        'magFilter': magFilter,
        'minFilter': minFilter,
        'wrapS': _kGltfWrap[sampling.wrapS],
        'wrapT': _kGltfWrap[sampling.wrapT],
      });
      final index = samplers.length - 1;
      samplerIndexByValue[key] = index;
      return index;
    }

    int textureIndexFor(TextureBinding binding) {
      final samplerIndex = samplerIndexFor(binding.sampling);
      final key = _TextureKey(binding.imageIndex, samplerIndex);
      final existing = textureIndexByValue[key];
      if (existing != null) return existing;

      final image = document.images[binding.imageIndex];
      // An image core glTF has no room for (a Basis Universal KTX2, a WebP)
      // travels as its extension's `source`, which a reader then requires.
      final carrier = isKtx2BasisUniversal(image.bytes)
          ? 'KHR_texture_basisu'
          : sniffImageMimeType(image.bytes) == 'image/webp'
          ? 'EXT_texture_webp'
          : null;
      textures.add(<String, Object?>{
        'sampler': ?samplerIndex,
        if (carrier != null)
          'extensions': <String, Object?>{
            carrier: <String, Object?>{'source': binding.imageIndex},
          }
        else
          'source': binding.imageIndex,
      });
      if (carrier != null) {
        extensionsUsed.add(carrier);
        extensionsRequired.add(carrier);
      }
      // The texture's own blocks, from the first binding that names it.
      _keepExtensions(textures.last, binding.extensionData);

      final index = textures.length - 1;
      textureIndexByValue[key] = index;
      return index;
    }

    Map<String, Object?> textureInfo(TextureBinding binding) {
      final transform = binding.transform;
      final extensions = <String, Object?>{
        if (transform != null)
          'KHR_texture_transform': <String, Object?>{
            'offset': <double>[transform.offset.x, transform.offset.y],
            'scale': <double>[transform.scale.x, transform.scale.y],
            'rotation': transform.rotation,
          },
      };
      if (transform != null) extensionsUsed.add('KHR_texture_transform');
      return <String, Object?>{
        'index': textureIndexFor(binding),
        if (binding.texCoordSet != 0) 'texCoord': binding.texCoordSet,
        if (extensions.isNotEmpty) 'extensions': extensions,
      };
    }

    final materials = <Map<String, Object?>>[
      for (final material in document.materials)
        () {
          final extensions = <String, Object?>{};
          if (material.unlit) {
            extensions['KHR_materials_unlit'] = <String, Object?>{};
            extensionsUsed.add('KHR_materials_unlit');
          }
          if (material.emissiveStrength != 1.0) {
            extensions['KHR_materials_emissive_strength'] = <String, Object?>{
              'emissiveStrength': material.emissiveStrength,
            };
            extensionsUsed.add('KHR_materials_emissive_strength');
          }
          if (material.extensions case final layers?) {
            final written = materialExtensionsToJson(
              layers,
              texture: textureInfo,
            );
            extensions.addAll(written);
            extensionsUsed.addAll(written.keys);
          }

          return <String, Object?>{
            if (material.name != null) 'name': material.name,
            'pbrMetallicRoughness': <String, Object?>{
              // Written unconditionally: glTF's own default for these two
              // (1.0) is not `SurfaceMaterial`'s (0.0 metallic, 0.5
              // roughness), so leaving either out on the strength of "that's
              // the default anyway" would read back as the wrong number.
              // Linear, as the engine holds it.
              'baseColorFactor': <double>[
                material.baseColor.r,
                material.baseColor.g,
                material.baseColor.b,
                material.baseColor.a,
              ],
              'metallicFactor': material.metallic,
              'roughnessFactor': material.roughness,
              if (material.baseColorTexture case final t?)
                'baseColorTexture': textureInfo(t),
              if (material.metallicRoughnessTexture case final t?)
                'metallicRoughnessTexture': textureInfo(t),
            },
            if (material.normalTexture case final t?)
              'normalTexture': <String, Object?>{
                ...textureInfo(t),
                if (material.normalScale != 1.0) 'scale': material.normalScale,
              },
            if (material.occlusionTexture case final t?)
              'occlusionTexture': <String, Object?>{
                ...textureInfo(t),
                if (material.occlusionStrength != 1.0)
                  'strength': material.occlusionStrength,
              },
            if (material.emissiveTexture case final t?)
              'emissiveTexture': textureInfo(t),
            'emissiveFactor': <double>[
              material.emissive.r,
              material.emissive.g,
              material.emissive.b,
            ],
            if (material.alphaMode != SurfaceAlphaMode.opaque)
              'alphaMode': material.alphaMode == SurfaceAlphaMode.mask
                  ? 'MASK'
                  : 'BLEND',
            if (material.alphaMode == SurfaceAlphaMode.mask)
              'alphaCutoff': material.alphaCutoff,
            if (material.doubleSided) 'doubleSided': true,
            if (extensions.isNotEmpty) 'extensions': extensions,
            if (material.extras != null) 'extras': material.extras,
          };
        }(),
    ];

    if (extensionsUsed.isNotEmpty) {
      _extensionsUsed.addAll(extensionsUsed);
    }
    if (extensionsRequired.isNotEmpty) {
      _extensionsRequired.addAll(extensionsRequired);
    }
    return _WrittenMaterials(materials, samplers, textures);
  }
}

/// The glTF `materials`, `samplers` and `textures` arrays, as
/// `_writeMaterials` built them.
final class _WrittenMaterials {
  const _WrittenMaterials(this.materials, this.samplers, this.textures);

  final List<Map<String, Object?>> materials;
  final List<Map<String, Object?>> samplers;
  final List<Map<String, Object?>> textures;
}

/// What makes two glTF textures the same one: the image and the sampler,
/// null for the default sampler.
final class _TextureKey {
  const _TextureKey(this.imageIndex, this.samplerIndex);

  final int imageIndex;
  final int? samplerIndex;

  @override
  bool operator ==(Object other) =>
      other is _TextureKey &&
      other.imageIndex == imageIndex &&
      other.samplerIndex == samplerIndex;

  @override
  int get hashCode => Object.hash(imageIndex, samplerIndex);
}

const Map<SamplerAddressMode, int> _kGltfWrap = <SamplerAddressMode, int>{
  SamplerAddressMode.repeat: 10497,
  SamplerAddressMode.clampToEdge: 33071,
  SamplerAddressMode.mirror: 33648,
};

/// Structural-equality key for [TextureSampling], which has none of its own —
/// two textures that ask for the same filtering share one `samplers` entry
/// only if something can tell "the same" from "merely equal by chance".
final class _SamplerKey {
  _SamplerKey(this.sampling);

  final TextureSampling sampling;

  @override
  bool operator ==(Object other) =>
      other is _SamplerKey &&
      other.sampling.magLinear == sampling.magLinear &&
      other.sampling.minLinear == sampling.minLinear &&
      other.sampling.useMipmaps == sampling.useMipmaps &&
      other.sampling.mipLinear == sampling.mipLinear &&
      other.sampling.wrapS == sampling.wrapS &&
      other.sampling.wrapT == sampling.wrapT;

  @override
  int get hashCode => Object.hash(
    sampling.magLinear,
    sampling.minLinear,
    sampling.useMipmaps,
    sampling.mipLinear,
    sampling.wrapS,
    sampling.wrapT,
  );
}
