/// Reads `.f3d`'s materials and the images their textures bind to.
///
/// **A part of `f3d_loader.dart`, not a file of its own.** Every reader here
/// calls the private byte-view helpers (`_section`, `_recordOffset`, `_string`,
/// `_blobOffset`, ...) declared on `F3dDocument` in `f3d_loader.dart`. A
/// `part` keeps the phase in its own file without making those helpers public.
part of 'f3d_loader.dart';

extension _F3dMaterials on F3dDocument {
  // ---------------------------------------------------------------- materials

  List<SurfaceMaterial> _readMaterials() {
    final table = _table(F3dSection.materials, F3dRecord.material);
    final layers = _readMaterialExtensions();
    return <SurfaceMaterial>[
      for (var i = 0; i < table.count; i++) _readMaterial(i, layers[i]),
    ];
  }

  /// Section 22, by material index. Absent in a file written before `M1`,
  /// which reads as no material having any layer.
  Map<int, MaterialExtensions> _readMaterialExtensions() {
    final table = _table(
      F3dSection.materialExtensions,
      F3dRecord.materialExtensions,
    );
    final layers = <int, MaterialExtensions>{};
    for (var i = 0; i < table.count; i++) {
      final o = _recordOffset(
        F3dSection.materialExtensions,
        i,
        F3dRecord.materialExtensions,
      );
      final json = _string(
        _view.getUint32(o + 4, Endian.little),
        _view.getUint32(o + 8, Endian.little),
      );
      final decoded = json == null ? null : jsonDecode(json);
      if (decoded is! Map<String, Object?>) continue;
      final read = materialExtensionsFromJson(
        decoded,
        texture: _bindingFromJson,
      );
      if (read != null) layers[_view.getUint32(o, Endian.little)] = read;
    }
    return layers;
  }

  TextureBinding? _bindingFromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final image = json['image'];
    if (image is! int || image < 0) return null;
    final texCoord = json['texCoord'];
    final flags = json['sampling'];
    return TextureBinding(
      imageIndex: image,
      texCoordSet: texCoord is int ? texCoord : 0,
      sampling: flags is int ? _samplingFrom(flags) : const TextureSampling(),
    );
  }

  SurfaceMaterial _readMaterial(int index, MaterialExtensions? extensions) {
    var o = _recordOffset(F3dSection.materials, index, F3dRecord.material);

    final name = _string(
      _view.getUint32(o, Endian.little),
      _view.getUint32(o + 4, Endian.little),
    );
    o += 8;

    // The file holds the tint sRGB-encoded, as it always has; the engine
    // holds it linear.
    final baseColor = LinearColor.fromSrgb(
      _view.getFloat32(o, Endian.little),
      _view.getFloat32(o + 4, Endian.little),
      _view.getFloat32(o + 8, Endian.little),
      _view.getFloat32(o + 12, Endian.little),
    );
    o += 16;

    final metallic = _view.getFloat32(o, Endian.little);
    final roughness = _view.getFloat32(o + 4, Endian.little);
    final normalScale = _view.getFloat32(o + 8, Endian.little);
    final occlusionStrength = _view.getFloat32(o + 12, Endian.little);
    o += 16;

    final emissive = LinearColor(
      _view.getFloat32(o, Endian.little),
      _view.getFloat32(o + 4, Endian.little),
      _view.getFloat32(o + 8, Endian.little),
    );
    final emissiveStrength = _view.getFloat32(o + 12, Endian.little);
    o += 16;

    final alphaModeWord = _view.getUint32(o, Endian.little);
    final alphaCutoff = _view.getFloat32(o + 4, Endian.little);
    final doubleSided = _view.getUint32(o + 8, Endian.little) != 0;
    final unlit = _view.getUint32(o + 12, Endian.little) != 0;
    o += 16;

    final bindings = <TextureBinding?>[];
    for (var b = 0; b < 5; b++) {
      bindings.add(_readBinding(o));
      o += F3dRecord.textureBinding;
    }

    return SurfaceMaterial(
      name: name,
      baseColor: baseColor,
      metallic: metallic,
      roughness: roughness,
      baseColorTexture: bindings[0],
      metallicRoughnessTexture: bindings[1],
      normalTexture: bindings[2],
      normalScale: normalScale,
      occlusionTexture: bindings[3],
      occlusionStrength: occlusionStrength,
      occlusionAffects: _occlusionTargets[index] ?? OcclusionAffects.both,
      emissiveTexture: bindings[4],
      emissive: emissive,
      emissiveStrength: emissiveStrength,
      alphaMode: alphaModeOf(alphaModeWord) ?? SurfaceAlphaMode.opaque,
      alphaCutoff: alphaCutoff,
      doubleSided: doubleSided,
      unlit: unlit,
      extensions: extensions,
      lightingModel: _lighting[index],
      extras: _extrasOf(F3dExtrasOwner.material, index),
      physicalMaterial: _references[index]?.physicalMaterial,
      materialVersion: _references[index]?.version,
    );
  }

  TextureBinding? _readBinding(int offset) {
    final imageIndex = _view.getInt32(offset, Endian.little);
    if (imageIndex < 0) return null;

    return TextureBinding(
      imageIndex: imageIndex,
      texCoordSet: _view.getUint32(offset + 4, Endian.little),
      sampling: _samplingFrom(_view.getUint32(offset + 8, Endian.little)),
    );
  }

  TextureSampling _samplingFrom(int flags) {
    SamplerAddressMode wrap(int shift) {
      final value = (flags >> shift) & F3dSamplingFlags.wrapMask;
      return textureWrapOf(value) ?? SamplerAddressMode.repeat;
    }

    return TextureSampling(
      magLinear: flags & F3dSamplingFlags.magLinear != 0,
      minLinear: flags & F3dSamplingFlags.minLinear != 0,
      useMipmaps: flags & F3dSamplingFlags.useMipmaps != 0,
      mipLinear: flags & F3dSamplingFlags.mipNearest == 0,
      wrapS: wrap(F3dSamplingFlags.wrapSShift),
      wrapT: wrap(F3dSamplingFlags.wrapTShift),
    );
  }

  // ------------------------------------------------------------------- images

  List<EncodedImage> _readImages() {
    final table = _table(F3dSection.images, F3dRecord.image);
    final uriTable = _section(F3dSection.imageUris);
    return <EncodedImage>[
      for (var i = 0; i < table.count; i++)
        () {
          final o = _recordOffset(F3dSection.images, i, F3dRecord.image);
          final dataOffset = _view.getUint32(o, Endian.little);
          final dataLength = _view.getUint32(o + 4, Endian.little);

          return EncodedImage(
            // A view, not a copy: image bytes are the largest thing in the file
            // and the decoder downstream only reads them.
            bytes: _bytes.buffer.asUint8List(
              _blobOffset(dataOffset, dataLength),
              dataLength,
            ),
            name: _string(
              _view.getUint32(o + 8, Endian.little),
              _view.getUint32(o + 12, Endian.little),
            ),
            mimeType: _string(
              _view.getUint32(o + 16, Endian.little),
              _view.getUint32(o + 20, Endian.little),
            ),
            sourceUri: i < uriTable.count ? _imageUriAt(i) : null,
          );
        }(),
    ];
  }

  /// The string image `i`'s `imageUris` record names, or null when it names
  /// nothing — see `EncodedImage.sourceUri`.
  String? _imageUriAt(int i) {
    final o = _recordOffset(F3dSection.imageUris, i, F3dRecord.imageUri);
    return _string(
      _view.getUint32(o, Endian.little),
      _view.getUint32(o + 4, Endian.little),
    );
  }
}
