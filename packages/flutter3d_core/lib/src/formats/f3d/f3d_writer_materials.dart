/// Writes `.f3d`'s materials and the images their textures bind to.
///
/// **A part of `f3d_writer.dart`, not a file of its own.** Every writer here
/// calls the blob/string helpers (`_blobAppend`, `_string`) declared on
/// `F3dWriter` in `f3d_writer.dart`. A `part` keeps the phase in its own file
/// without making those helpers public.
part of 'f3d_writer.dart';

extension _F3dWriteMaterials on F3dWriter {
  // ---------------------------------------------------------------- materials

  Uint8List _writeMaterials() {
    final table = Uint8List(document.materials.length * F3dRecord.material);
    final view = ByteData.view(table.buffer);

    for (var i = 0; i < document.materials.length; i++) {
      final material = document.materials[i];
      final _StringRef(offset: nameOffset, length: nameLength) = _string(
        material.name,
      );
      var o = i * F3dRecord.material;

      view.setUint32(o, nameOffset, Endian.little);
      view.setUint32(o + 4, nameLength, Endian.little);
      o += 8;

      // sRGB-encoded in the file, as it always was.
      final tint = material.baseColor.toSrgb();
      view.setFloat32(o, tint.r, Endian.little);
      view.setFloat32(o + 4, tint.g, Endian.little);
      view.setFloat32(o + 8, tint.b, Endian.little);
      view.setFloat32(o + 12, tint.a, Endian.little);
      o += 16;

      view.setFloat32(o, material.metallic, Endian.little);
      view.setFloat32(o + 4, material.roughness, Endian.little);
      view.setFloat32(o + 8, material.normalScale, Endian.little);
      view.setFloat32(o + 12, material.occlusionStrength, Endian.little);
      o += 16;

      view.setFloat32(o, material.emissive.r, Endian.little);
      view.setFloat32(o + 4, material.emissive.g, Endian.little);
      view.setFloat32(o + 8, material.emissive.b, Endian.little);
      view.setFloat32(o + 12, material.emissiveStrength, Endian.little);
      o += 16;

      // A code from `f3d_wire.dart`, never the enum's ordinal.
      view.setUint32(o, alphaModeCode(material.alphaMode), Endian.little);
      view.setFloat32(o + 4, material.alphaCutoff, Endian.little);
      view.setUint32(o + 8, material.doubleSided ? 1 : 0, Endian.little);
      view.setUint32(o + 12, material.unlit ? 1 : 0, Endian.little);
      o += 16;

      for (final binding in <TextureBinding?>[
        material.baseColorTexture,
        material.metallicRoughnessTexture,
        material.normalTexture,
        material.occlusionTexture,
        material.emissiveTexture,
      ]) {
        _writeBinding(view, o, binding);
        o += F3dRecord.textureBinding;
      }
    }
    return table;
  }

  /// Section 22: each material's layers, as glTF writes them — see
  /// [F3dRecord.materialExtensions].
  _Table _writeMaterialExtensions() {
    final records = <_MaterialText>[
      for (var index = 0; index < document.materials.length; index++)
        if (document.materials[index].extensions case final layers?)
          if (materialExtensionsToJson(layers, texture: _bindingJson)
              case final written when written.isNotEmpty)
            _MaterialText(index, _string(jsonEncode(written))),
    ];
    final table = Uint8List(records.length * F3dRecord.materialExtensions);
    final view = ByteData.view(table.buffer);
    for (var i = 0; i < records.length; i++) {
      final _MaterialText(:material, text: _StringRef(:offset, :length)) =
          records[i];
      final o = i * F3dRecord.materialExtensions;
      view.setUint32(o, material, Endian.little);
      view.setUint32(o + 4, offset, Endian.little);
      view.setUint32(o + 8, length, Endian.little);
    }
    return _Table(table, records.length);
  }

  /// One binding inside section 22's JSON: the image, the coordinate set and
  /// the same sampling flags a material record's bindings carry.
  Map<String, Object?> _bindingJson(TextureBinding binding) =>
      <String, Object?>{
        'image': binding.imageIndex,
        if (binding.texCoordSet != 0) 'texCoord': binding.texCoordSet,
        'sampling': _samplingFlags(binding.sampling),
      };

  int _samplingFlags(TextureSampling s) =>
      (s.magLinear ? F3dSamplingFlags.magLinear : 0) |
      (s.minLinear ? F3dSamplingFlags.minLinear : 0) |
      (s.useMipmaps ? F3dSamplingFlags.useMipmaps : 0) |
      (s.mipLinear ? 0 : F3dSamplingFlags.mipNearest) |
      (textureWrapCode(s.wrapS) << F3dSamplingFlags.wrapSShift) |
      (textureWrapCode(s.wrapT) << F3dSamplingFlags.wrapTShift);

  void _writeBinding(ByteData view, int offset, TextureBinding? binding) {
    if (binding == null) {
      // -1 rather than a separate "present" flag: an index is either a real
      // image or it is not, and one sentinel cannot disagree with itself.
      view.setInt32(offset, -1, Endian.little);
      view.setUint32(offset + 4, 0, Endian.little);
      view.setUint32(offset + 8, 0, Endian.little);
      return;
    }

    view.setInt32(offset, binding.imageIndex, Endian.little);
    view.setUint32(offset + 4, binding.texCoordSet, Endian.little);
    view.setUint32(offset + 8, _samplingFlags(binding.sampling), Endian.little);
  }

  // ------------------------------------------------------------------- images

  Uint8List _writeImages() {
    final table = Uint8List(document.images.length * F3dRecord.image);
    final view = ByteData.view(table.buffer);

    for (var i = 0; i < document.images.length; i++) {
      final image = document.images[i];
      // Still encoded. Decoding a PNG needs `dart:ui`, which the asset layer
      // deliberately does not have, and a converter that produced raw RGBA
      // would multiply the file size by ten to save a decode the GPU upload
      // path already has to do.
      final dataOffset = _blobAppend(image.bytes);
      final _StringRef(offset: nameOffset, length: nameLength) = _string(
        image.name,
      );
      final _StringRef(offset: mimeOffset, length: mimeLength) = _string(
        image.mimeType,
      );

      final o = i * F3dRecord.image;
      view.setUint32(o, dataOffset, Endian.little);
      view.setUint32(o + 4, image.bytes.length, Endian.little);
      view.setUint32(o + 8, nameOffset, Endian.little);
      view.setUint32(o + 12, nameLength, Endian.little);
      view.setUint32(o + 16, mimeOffset, Endian.little);
      view.setUint32(o + 20, mimeLength, Endian.little);
    }
    return table;
  }
}

/// A material's index and a JSON text about it interned in the strings
/// section.
final class _MaterialText {
  const _MaterialText(this.material, this.text);

  final int material;
  final _StringRef text;
}
