import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Flutter3dException, Issue, IssueSink, MaterialParameters;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'default_image_decoder.dart';

/// A reader for a material format the engine does not ship.
///
/// **The plugin boundary for looks, and the same shape as `ModelDecoder`.** The
/// engine ships `.fmat`; a studio with a material format of its own, or one that
/// wants to read another engine's, implements this and needs no change to this
/// package. Consulted before the built-in reader, so it can also replace it.
///
/// **Synchronous, and that is the difference from models.** A model decode runs
/// on a background isolate because it is megabytes of vertices and the frame it
/// would otherwise land in is being drawn; a material is a few hundred bytes of
/// text. Moving it to an isolate would cost more in sending than it saves, and
/// the isolate is what forces a model decoder to be sendable — a constraint
/// there is no reason to inherit here.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
abstract base class MaterialDecoder {
  /// A decoder; a subclass says what it reads.
  const MaterialDecoder();

  /// Whether this decoder wants the file [MaterialProbe] names.
  bool handles(MaterialProbe probe);

  /// Reads [MaterialDecodeContext.bytes] into a document. Throws a
  /// `Flutter3dFormatException` of its own on a file it claimed and could
  /// not read.
  MaterialDocument decode(MaterialDecodeContext context);
}

/// What [MaterialDecoder.handles] is asked about: a file, by name and
/// bytes.
///
/// **One object, so a minor can hand a decoder more** — where the file came
/// from, the scene's lighting — without breaking a decoder written against
/// 1.0.
final class MaterialProbe {
  /// A probe for the file named [fileName] holding [bytes].
  const MaterialProbe({required this.fileName, required this.bytes});

  /// The file's name; may be empty.
  final String fileName;

  /// The whole file, so a decoder with no useful suffix can sniff it.
  final Uint8List bytes;
}

/// What [MaterialDecoder.decode] is handed: the file it claimed.
///
/// One object for the reason [MaterialProbe] gives.
final class MaterialDecodeContext {
  /// The claimed file's [bytes], under [fileName].
  const MaterialDecodeContext({required this.bytes, required this.fileName});

  /// The whole file.
  final Uint8List bytes;

  /// The file's name; may be empty.
  final String fileName;
}

/// Reads the material at [source], with no device involved.
///
/// Split from [bindMaterial] for the reason the model path is: reading is pure
/// and testable with no Flutter binding, and uploading is neither. [read]
/// is what the file is read with: progress and a cancel signal
/// ([AssetRead]).
///
/// [lightingModels] is the engine's table, `Renderer.lightingModels`: a
/// `.fmat` naming a plugin's lit model reads as that model, and one naming
/// a model of a plugin this engine has not installed is refused, naming the
/// plugin. Null reads against the built-in models alone, as a tool with no
/// engine does.
Future<MaterialDocument> loadMaterialDocument(
  AssetSource source, {
  List<MaterialDecoder> decoders = const <MaterialDecoder>[],
  AssetRead read = AssetRead.whole,
  LightingModels? lightingModels,
}) async {
  final bytes = await read.readFrom(source);
  final fileName = source.fileName;
  for (final decoder in decoders) {
    if (decoder.handles(MaterialProbe(fileName: fileName, bytes: bytes))) {
      return decoder.decode(
        MaterialDecodeContext(bytes: bytes, fileName: fileName),
      );
    }
  }
  if (!fileName.toLowerCase().endsWith('.fmat') && !isFmat(bytes)) {
    throw FmatFormatException(
      '$fileName is not a material this engine reads. Pass a MaterialDecoder '
      'for it, or convert it to .fmat.',
    );
  }
  return readFmat(bytes, name: fileName, lightingModels: lightingModels);
}

/// Turns a read material into one the renderer can draw with.
///
/// [resolveUri] fetches the images the document names — [AssetSource.resolveUri]
/// is the one to pass, and is what makes the paths relative to the material file
/// rather than to the working directory.
///
/// [lighting] is the scene's preferred model, used when neither the file nor
/// the material names one. [MaterialDocument.lighting] (the whole file's own
/// shader, which may be a custom one this engine does not ship) wins over
/// [SurfaceMaterial.lightingModel] (one material's own choice among the six
/// built-in models), which wins over [lighting]: each is more specific than
/// the one after it about what this material was authored against.
///
/// **An image that cannot be read is a warning, not a failure.** A missing
/// normal map should cost a normal map, not the level — the renderer binds a
/// neutral texture in its place, which is the same thing a model with an
/// undecodable image gets.
///
/// **An extra texture slot keeps its image and loses its sampler**, and says
/// so to [onIssue] when the file asked for one. [RenderMaterial.extraTextures] is
/// names to handles: a slot invented for an application's own shader has no
/// field here to hang a sampler off, so the encoder binds it with the
/// device's default. Only whether it carries a mip chain survives, because
/// that is part of the texture rather than of the sampler.
///
/// [name] is what the material is called once bound, the file's own name by
/// default. A level passes the name its surfaces use for it, because that is
/// the one a tool addresses it by (`ext.flutter3d.material.set`).
///
/// **Parameters are lifted to the material's own version** (D45). [programs]
/// are the materials written in the material language this engine draws
/// with, by name (`HotMaterials.programs`, or `parseMaterial` of each
/// source). When the model the material is drawn with is one of them, the
/// values the file sets were written for its `materialVersion` (1 when it
/// names none) and are carried to the program's own version through its
/// `updates` (`MaterialProgram.lift`), so a value renamed in a later version
/// reaches the member it is now called. A value for a parameter the program
/// no longer has is left out, and a file from a newer version of the
/// material keeps its values as written; each says so to [onIssue].
///
/// [codecs] is the image formats the engine's plugins brought
/// (`ModelDecoders.textureCodecs`): an image the material names in one of
/// them is read by its codec before the engine's own decoders.
Future<RenderMaterial> bindMaterial(
  MaterialDocument document, {
  required GraphicsDevice device,
  required AssetUriResolver resolveUri,
  String? name,
  LightingModel lighting = LightingModel.pbr,
  IssueSink? onIssue,
  ImageDecoder decodeImage = defaultImageDecoder,
  Map<String, MaterialProgram> programs = const <String, MaterialProgram>{},
  TextureCodecs? codecs,
}) async {
  // Keyed on the path **and on whether it carries a chain**, for the reason
  // spelled out where a model does the same: the chain is part of the texture,
  // not of the sampler, so two slots sampling one image differently must not be
  // handed whichever answer the first of them asked for.
  final cache = <(int, bool), TextureHandle?>{};

  Future<(TextureHandle?, SamplerDescriptor?)> resolve(
    TextureBinding? binding,
  ) async {
    if (binding == null) return (null, null);
    final index = binding.imageIndex;
    if (index < 0 || index >= document.images.length) return (null, null);

    final key = (index, binding.sampling.useMipmaps);
    if (!cache.containsKey(key)) {
      Uint8List? bytes;
      try {
        bytes = await resolveUri(AssetRequest(document.images[index]));
      } catch (_) {
        bytes = null;
      }
      TextureHandle? uploaded;
      if (bytes != null) {
        try {
          uploaded = await uploadEncodedImage(
            device,
            bytes,
            decodeImage: decodeImage,
            codecs: codecs,
            sampling: binding.sampling,
            onIssue: (issue) => onIssue?.call(
              Issue(
                '${document.images[index]}: ${issue.message}',
                severity: issue.severity,
              ),
            ),
          );
        } on Flutter3dException catch (refused) {
          // One texture costs a texture, not the material.
          onIssue?.call(Issue('${document.images[index]}: ${refused.message}'));
        }
      }
      if (uploaded == null) {
        onIssue?.call(
          Issue(
            '${document.images[index]} could not be read; the '
            'material falls back to its factors.',
          ),
        );
      }
      cache[key] = uploaded;
    }
    return (cache[key], samplerOptionsFor(binding.sampling));
  }

  final surface = document.surface;
  // The layers' textures, decoded once each however many lanes they fill.
  final decoded = <int, Future<Rgba8Image?>>{};
  Future<Rgba8Image?> layerImage(TextureBinding binding) {
    final index = binding.imageIndex;
    if (index < 0 || index >= document.images.length) {
      return Future<Rgba8Image?>.value();
    }
    return decoded[index] ??= () async {
      try {
        final bytes = await resolveUri(AssetRequest(document.images[index]));
        return await decodeImage(bytes);
      } catch (_) {
        onIssue?.call(
          Issue(
            '${document.images[index]} could not be read; the layer it packs '
            'into falls back to its factors.',
          ),
        );
        return null;
      }
    }();
  }

  final layers = surface.extensions;
  final coat = layers == null
      ? null
      : await uploadCoatMap(device, layers, image: layerImage);
  final sheen = layers == null
      ? null
      : await uploadSheenMap(device, layers, image: layerImage);
  final (albedo, albedoSampler) = await resolve(surface.baseColorTexture);
  final (normal, normalSampler) = await resolve(surface.normalTexture);
  final (orm, ormSampler) = await resolve(surface.metallicRoughnessTexture);
  final (occlusion, occlusionSampler) = await resolve(surface.occlusionTexture);
  final (emissive, emissiveSampler) = await resolve(surface.emissiveTexture);

  // Extras keep no sampler, and the file may ask for one. `RenderMaterial`'s map is
  // `String -> TextureHandle`: the encoder binds these by name with the
  // device's default, because a slot named for an application's own shader
  // has no field here to hang a sampler off. A `.fmat` that writes
  // `{"path": ..., "wrapS": "clampToEdge"}` in such a slot therefore samples
  // repeating anyway — worth a sentence rather than a silent difference
  // between what the file says and what is drawn.
  const plain = TextureSampling();
  final extra = <String, TextureHandle>{};
  for (final entry in document.extraTextures.entries) {
    final (handle, _) = await resolve(entry.value);
    if (handle == null) continue;
    extra[entry.key] = handle;
    final sampling = entry.value.sampling;
    if (sampling.wrapS != plain.wrapS ||
        sampling.wrapT != plain.wrapT ||
        sampling.magLinear != plain.magLinear ||
        sampling.minLinear != plain.minLinear) {
      onIssue?.call(
        Issue(
          'the "${entry.key}" texture asks for a sampler of its own, and an '
          'extra slot is bound with the device default; only the built-in '
          'slots keep one.',
        ),
      );
    }
  }

  final model =
      document.lighting ??
      (surface.lightingModel ??
              (surface.unlit ? LightingModel.unlit : lighting))
          .withLayers(surface.extensions);
  return RenderMaterial(
    name: name ?? surface.name,
    lighting: model,
    baseColor: surface.baseColor,
    metallic: surface.metallic,
    roughness: surface.roughness,
    albedo: albedo,
    albedoSampler: albedoSampler,
    normal: normal,
    normalSampler: normalSampler,
    normalScale: surface.normalScale,
    metallicRoughness: orm,
    metallicRoughnessSampler: ormSampler,
    occlusion: occlusion,
    occlusionSampler: occlusionSampler,
    occlusionStrength: surface.occlusionStrength,
    occlusionAffects: surface.occlusionAffects,
    emissiveTexture: emissive,
    emissiveSampler: emissiveSampler,
    emissive: surface.emissive,
    // A file's strength is glTF's, a multiple of the factor; the material's
    // is nits, and one of the file's was always drawn at the old unit's.
    emissiveStrength:
        surface.emissiveStrength * RenderMaterial.defaultEmissiveStrength,
    alphaMode: switch (surface.alphaMode) {
      SurfaceAlphaMode.opaque => MaterialAlphaMode.opaque,
      SurfaceAlphaMode.mask => MaterialAlphaMode.mask,
      SurfaceAlphaMode.blend => MaterialAlphaMode.blend,
      _ => throw UnsupportedError(
        'no material alpha mode draws ${surface.alphaMode} yet',
      ),
    },
    alphaCutoff: surface.alphaCutoff,
    doubleSided: surface.doubleSided,
    extensions: surface.extensions,
    coatMap: coat?.texture,
    coatMapSampler: coat?.sampler,
    sheenMap: sheen?.texture,
    sheenMapSampler: sheen?.sampler,
    parameterBlock: document.parameterBlock,
    // A map of the material's own: the document's may be a constant.
    parameters: MaterialParameters.over(<String, Float32List>{
      ..._liftedParameters(document, programs[model.shaderName], onIssue),
    }),
    extraTextures: extra,
    physicalMaterial: surface.physicalMaterial,
  );
}

/// [document]'s parameter values carried to [program]'s version, or as
/// written when it is drawn with no program or sets none — see
/// [bindMaterial].
Map<String, Float32List> _liftedParameters(
  MaterialDocument document,
  MaterialProgram? program,
  IssueSink? onIssue,
) {
  final written = document.parameters;
  if (program == null || written.isEmpty) return written;
  final from = document.surface.materialVersion ?? 1;
  final Map<String, List<double>> lifted;
  try {
    lifted = program.lift(<String, List<double>>{
      for (final MapEntry(:key, :value) in written.entries) key: value,
    }, from: from);
  } on MaterialVersionException catch (error) {
    onIssue?.call(
      Issue(
        'its parameter values cannot be carried to this build\'s '
        '${error.material}, so the material keeps its own: ${error.message}',
      ),
    );
    return written;
  }
  final declared = <String>{
    for (final parameter in program.parameters) parameter.name,
  };
  for (final key in lifted.keys) {
    if (!declared.contains(key)) {
      onIssue?.call(
        Issue(
          'it gives "$key", which ${program.name} at version '
          '${program.version} does not have, so it is left out',
        ),
      );
    }
  }
  return <String, Float32List>{
    for (final MapEntry(:key, :value) in lifted.entries)
      if (declared.contains(key)) key: Float32List.fromList(value),
  };
}

/// Reads and binds in one call, which is what an application usually wants.
/// [programs] lifts the parameters as [bindMaterial] says; [lightingModels]
/// is what the file is read against, as [loadMaterialDocument] says, and
/// [codecs] what its images are decoded with, as [bindMaterial] says.
Future<RenderMaterial> loadMaterial(
  AssetSource source, {
  required GraphicsDevice device,
  List<MaterialDecoder> decoders = const <MaterialDecoder>[],
  LightingModel lighting = LightingModel.pbr,
  IssueSink? onIssue,
  ImageDecoder decodeImage = defaultImageDecoder,
  Map<String, MaterialProgram> programs = const <String, MaterialProgram>{},
  LightingModels? lightingModels,
  TextureCodecs? codecs,
}) async {
  final document = await loadMaterialDocument(
    source,
    decoders: decoders,
    lightingModels: lightingModels,
  );
  for (final warning in document.warnings) {
    onIssue?.call(Issue(warning));
  }
  return bindMaterial(
    document,
    device: device,
    resolveUri: source.resolveUri,
    lighting: lighting,
    onIssue: onIssue,
    decodeImage: decodeImage,
    programs: programs,
    codecs: codecs,
  );
}

/// What [bindSurfaceMaterial] decodes a material's layer textures with: the
/// [device] they are uploaded to, and how an [image] is read for a binding.
final class LayerImages {
  /// Layer textures read through [image] and uploaded to [device]; every
  /// layer texture with [layerTextures].
  const LayerImages({
    required this.device,
    required this.image,
    this.layerTextures = false,
  });

  /// The device the packed coat and sheen maps are made on.
  final GraphicsDevice device;

  /// The decoded image a binding samples, or null when it has none.
  final Future<Rgba8Image?> Function(TextureBinding binding) image;

  /// Whether a surface with a clear coat normal map, an anisotropy texture
  /// or a specular texture is drawn with `LightingModel.pbrLayeredFull`,
  /// which draws them, the three uploaded beside the coat and sheen maps.
  /// Off by default: such a surface draws with `LightingModel.pbrLayered`,
  /// the three kept and undrawn, as it always did. See
  /// `LightingModel.pbrLayeredFull` for what the full stage trades.
  final bool layerTextures;

  @override
  bool operator ==(Object other) =>
      other is LayerImages &&
      identical(other.device, device) &&
      other.image == image &&
      other.layerTextures == layerTextures;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(device), image, layerTextures);

  @override
  String toString() => 'LayerImages(device: $device)';
}

/// [source] as a material the renderer can draw with, uploading what it samples.
///
/// **The one conversion from a decoded material to a drawable one.** Every
/// decoder in the repository produces a [SurfaceMaterial] and the renderer takes
/// a [RenderMaterial]; between them sits this, and there is one of it because the
/// mapping is long, dull and easy to get subtly wrong — an alpha mode dropped, a
/// sampler taken from the wrong slot — in a way that shows up as a picture
/// nobody can explain rather than as an error.
///
/// [layerImages] decodes the layers' textures on a device, so their channels
/// can be packed into the coat and sheen maps — see `uploadCoatMap`. Null
/// leaves both maps out, and the layers shade by their factors alone.
///
/// [textureFor] answers with an uploaded image for a slot, or null. Passing it
/// in rather than taking a list of images is what lets a caller cache: a model
/// whose nine materials sample one atlas uploads it once, and a modeller
/// rebuilding one material after an edit re-uploads nothing at all.
///
/// [transformsAtSampler] carries the maps' `KHR_texture_transform`s into
/// [RenderMaterial.textureTransforms] and draws a metal-rough material with the
/// layered model, which reads them — `C8`. For a caller that does not bake
/// them into the coordinates; see `ModelAsset.fromDocument`, which decides.
/// A material another model draws gets none, since no other stage reads them.
Future<RenderMaterial> bindSurfaceMaterial(
  SurfaceMaterial source, {
  LightingModel lighting = LightingModel.pbr,
  bool transformsAtSampler = false,
  required Future<TextureHandle?> Function(int, TextureSampling) textureFor,
  LayerImages? layerImages,
}) async {
  /// Resolves one texture slot, returning both the image and its sampler.
  ///
  /// A slot the file does not declare comes back null and the renderer binds
  /// a neutral texture instead, which is why nothing here has to record
  /// "this material has no normal map".
  Future<(TextureHandle?, SamplerDescriptor?)> resolve(
    TextureBinding? binding,
  ) async {
    if (binding == null) return (null, null);
    return (
      await textureFor(binding.imageIndex, binding.sampling),
      samplerOptionsFor(binding.sampling),
    );
  }

  final (albedo, albedoSampler) = await resolve(source.baseColorTexture);
  final (normal, normalSampler) = await resolve(source.normalTexture);
  final (orm, ormSampler) = await resolve(source.metallicRoughnessTexture);
  final (occlusion, occlusionSampler) = await resolve(source.occlusionTexture);
  final (emissive, emissiveSampler) = await resolve(source.emissiveTexture);
  final (coat, sheen) = switch ((source.extensions, layerImages)) {
    (final layers?, LayerImages(:final device, :final image)) => (
      await uploadCoatMap(device, layers, image: image),
      await uploadSheenMap(device, layers, image: image),
    ),
    _ => (null, null),
  };

  // A material that names its own model wins outright; failing that, an
  // unlit material asks for unlit shading regardless of the scene's
  // preferred model, since ignoring the flag would light something
  // authored flat.
  //
  // `M1`: a metal-rough surface with layers is drawn by the layered model,
  // and so is one whose transforms are read at the sampler — `C8`.
  final model =
      (source.lightingModel ?? (source.unlit ? LightingModel.unlit : lighting))
          .withLayers(
            source.extensions,
            textureTransforms: transformsAtSampler,
            layerTextures: layerImages?.layerTextures ?? false,
          );
  final atSampler = transformsAtSampler && model.isLayered;
  // `LayerImages.layerTextures`: the three textures the full layered stage
  // draws, the coat normal map and the anisotropy texture as they are and
  // the specular textures packed into one.
  final full = identical(model, LightingModel.pbrLayeredFull);
  final layers = source.extensions;
  final (coatNormal, coatNormalSampler) = full
      ? await resolve(layers?.clearcoatNormalTexture)
      : (null, null);
  final (anisotropyMap, anisotropySampler) = full
      ? await resolve(layers?.anisotropyTexture)
      : (null, null);
  final specular = switch ((layers, layerImages)) {
    (final layers?, LayerImages(:final device, :final image)) when full =>
      await uploadSpecularMap(device, layers, image: image),
    _ => null,
  };

  return RenderMaterial(
    name: source.name,
    lighting: model,
    baseColor: source.baseColor,
    metallic: source.metallic,
    roughness: source.roughness,
    albedo: albedo,
    albedoSampler: albedoSampler,
    normal: normal,
    normalSampler: normalSampler,
    normalScale: source.normalScale,
    metallicRoughness: orm,
    metallicRoughnessSampler: ormSampler,
    occlusion: occlusion,
    occlusionSampler: occlusionSampler,
    occlusionStrength: source.occlusionStrength,
    occlusionAffects: source.occlusionAffects,
    emissiveTexture: emissive,
    emissiveSampler: emissiveSampler,
    emissive: source.emissive,
    emissiveStrength:
        source.emissiveStrength * RenderMaterial.defaultEmissiveStrength,
    alphaMode: switch (source.alphaMode) {
      SurfaceAlphaMode.opaque => MaterialAlphaMode.opaque,
      SurfaceAlphaMode.mask => MaterialAlphaMode.mask,
      SurfaceAlphaMode.blend => MaterialAlphaMode.blend,
      _ => throw UnsupportedError(
        'no material alpha mode draws ${source.alphaMode} yet',
      ),
    },
    alphaCutoff: source.alphaCutoff,
    doubleSided: source.doubleSided,
    extensions: source.extensions,
    coatMap: coat?.texture,
    coatMapSampler: coat?.sampler,
    sheenMap: sheen?.texture,
    sheenMapSampler: sheen?.sampler,
    coatNormalMap: coatNormal,
    coatNormalMapSampler: coatNormalSampler,
    anisotropyMap: anisotropyMap,
    anisotropyMapSampler: anisotropySampler,
    specularMap: specular?.texture,
    specularMapSampler: specular?.sampler,
    textureTransforms: atSampler
        ? <MaterialMap, TextureTransform>{
            for (final map in MaterialMap.values)
              if (map.of(source)?.transform case final transform?)
                map: transform.clone(),
          }
        : null,
    physicalMaterial: source.physicalMaterial,
  );
}
