import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show SamplerAddressMode;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException, Issue, LinearColor;
import 'package:vector_math/vector_math.dart';

import '../animation/animation_clip.dart';
import '../animation/animation_track.dart';
import '../asset_resolver.dart';
import '../draco/draco.dart';
import '../format_exceptions.dart';
import '../model_document.dart';
import '../model_loader.dart';
import '../splat/splat_cloud.dart';
import 'glb_container.dart';
import 'gltf_accessor.dart';
import 'gltf_asset.dart';
import 'gltf_extension_reader.dart';
import 'gltf_primitive_mode.dart';
import 'gltf_xmp.dart';
import 'spec_gloss_texels.dart';

export 'gltf_primitive_mode.dart';

part 'gltf_loader_animation.dart';
part 'gltf_loader_images.dart';
part 'gltf_loader_lights_cameras.dart';
part 'gltf_loader_materials.dart';
part 'gltf_loader_mesh.dart';
// This file is the top of the decode pipeline: `load()` and the checks that
// run before it. Each phase below reads glTF JSON that the one before it
// resolved and is split into its own file, but all of them share the private
// JSON helpers at the bottom of this file, so they are `part`s of this
// library rather than files that import it — see each part's doc comment for
// why.
part 'gltf_loader_scene.dart';
part 'gltf_loader_skins.dart';
part 'gltf_loader_splats.dart';

/// Decodes glTF 2.0 and GLB into engine geometry.
///
/// Scope: geometry, node hierarchy, metal-rough materials, **skinning and
/// animation**. This paragraph said for a long time that the last two were
/// "parsed as far as the node graph but not yet turned into engine data", and
/// two thirds of that had stopped being true: `JOINTS_0`/`WEIGHTS_0` become a
/// `ModelSkin` and the skinned vertex stage, and a channel becomes an
/// `AnimationClip` an `AnimationPlayer` runs.
///
/// **Morph targets are the third**, and this paragraph also used to say they
/// were read past and dropped. A primitive's `targets` become
/// [MeshData.morphTargets], its `extras.targetNames` become their names, and
/// a target with no `POSITION` — legal glTF, meaning "morphs only normals",
/// which nothing here blends — is skipped with a warning through
/// [GltfAsset.warnings] rather than silently, the same channel every other
/// non-fatal gap in this loader already reports through.
///
/// **Compressed geometry is decoded, both kinds.** `EXT_meshopt_compression`
/// lives on a buffer view and is undone by [GltfAccessorReader] before an
/// accessor reads a byte. `KHR_draco_mesh_compression` lives on a primitive and
/// is undone in `gltf_loader_mesh.dart`, which puts the decoded values behind
/// the primitive's own accessors. A payload that does not decode is reported
/// through [GltfAsset.warnings] with the decoder's reason rather than thrown,
/// so one bad primitive — or a file that merely *offers* a compressed variant
/// beside an uncompressed one — still loads.
final class GltfLoader extends ModelDecoder {
  /// A loader decoding into [layout], or [skinnedLayout] for a skinned
  /// primitive, generating flat normals where a primitive has none unless
  /// told not to.
  GltfLoader({
    this.layout = VertexLayout.standard,
    this.skinnedLayout = VertexLayout.skinned,
    this.generateFlatNormalsWhenMissing = true,
    this.extensionReaders = const <GltfExtensionReader>[],
  });

  /// The plugins' readers of extensions this loader does not read itself:
  /// a file requiring one of theirs loads, and each is called for every
  /// block of its extension — see [GltfExtensionReader]. [decode] adds the
  /// request's own (`ModelLoadRequest.gltfExtensions`) after these.
  final List<GltfExtensionReader> extensionReaders;

  /// Target vertex layout. Attributes the layout does not declare are skipped
  /// during decode instead of being read and thrown away.
  final VertexLayout layout;

  /// Used instead of [layout] for a primitive that carries JOINTS_0 and
  /// WEIGHTS_0.
  ///
  /// Chosen per primitive rather than per file: eight extra floats on every
  /// vertex of a static mesh is a third of its size for nothing, and the
  /// renderer picks its vertex stage from the same fact — a mesh either has
  /// skinning attributes and takes the skinned pipeline, or it does not.

  final VertexLayout skinnedLayout;

  /// glTF says a primitive without NORMAL must be shaded flat. Flat shading
  /// needs per-face normals, which forces the mesh to be de-indexed. Set false
  /// to leave normals at zero instead.
  final bool generateFlatNormalsWhenMissing;

  /// A `.gltf` or `.glb` by name, or a GLB by its `glTF` magic.
  ///
  /// Not a JSON brace with no name: a `.fmat` and a level are JSON too, and a
  /// decoder in an application's own list is asked before anything is sniffed.
  @override
  bool handles(ModelProbe probe) {
    final fileName = probe.fileName;
    final bytes = probe.bytes;
    final name = fileName.toLowerCase();
    return name.endsWith('.gltf') ||
        name.endsWith('.glb') ||
        (bytes.length >= 4 &&
            bytes[0] == 0x67 &&
            bytes[1] == 0x6C &&
            bytes[2] == 0x54 &&
            bytes[3] == 0x46);
  }

  @override
  Future<ModelDocument> decode(ModelDecodeContext context) {
    final bytes = context.bytes;
    final resolveUri = context.resolveUri;
    final named = <String>{
      for (final reader in extensionReaders) reader.extension,
    };
    return _load(bytes, resolveUri, <GltfExtensionReader>[
      ...extensionReaders,
      for (final reader in context.request.gltfExtensions)
        if (named.add(reader.extension)) reader,
    ]);
  }

  /// Decodes [bytes], a `.glb` or `.gltf`, into a [GltfAsset], fetching
  /// external buffers and images through [resolveUri].
  ///
  /// Throws a [GltfFormatException] for a container that does not parse or
  /// a required extension this loader does not support; a gap it can load
  /// past goes into [GltfAsset.warnings] instead.
  Future<GltfAsset> load(Uint8List bytes, {AssetUriResolver? resolveUri}) =>
      _load(bytes, resolveUri, extensionReaders);

  Future<GltfAsset> _load(
    Uint8List bytes,
    AssetUriResolver? resolveUri,
    List<GltfExtensionReader> readers,
  ) async {
    final container = GlbContainer.parse(bytes);
    final json = container.json;

    _checkRequiredExtensions(json, readers);

    final buffers = await container.resolveBuffers(resolveUri: resolveUri);
    final reader = GltfAccessorReader(json: json, buffers: buffers);

    final warnings = <String>[..._unreadExtensions(json, readers)];
    final images = await _decodeImages(json, buffers, resolveUri, warnings);
    // The file's images, before the materials append any they bake.
    final fileImages = images.length;
    final materials = _decodeMaterials(json, images, warnings);
    final lights = _decodeLights(json, warnings);
    final (imageLights, sceneImageLight) = _decodeImageLights(
      json,
      fileImages,
      warnings,
    );
    final cameras = _decodeCameras(json, warnings);
    final variants = _decodeVariants(json);
    final graph = _decodeScene(
      json,
      reader,
      warnings,
      lights.length,
      cameras.length,
      _VariantScope(variants: variants.length, materials: materials.length),
    );
    final animations = _decodeAnimations(
      json,
      reader,
      graph.nodes,
      warnings,
      materialCount: materials.length,
      lightCount: lights.length,
    );
    final skins = _decodeSkins(json, reader, graph.nodes.length, warnings);

    final assetBlock = json['asset'];
    final generator = assetBlock is Map ? assetBlock['generator'] : null;
    // The root document's own `extras`, not `asset`'s — glTF's `asset` object
    // can carry its own `extras` too, a different, narrower thing nothing
    // here reads either, but "extras on the document" (`fmt-19`'s own row)
    // is this one: the top-level object every other key in `json` is a
    // sibling of.
    final documentExtras = _extrasOf(json);
    // Who made it and on what terms: `asset.copyright`, and the author and
    // licence of the packet the root `asset` points at, kept whole.
    final copyright = assetBlock is Map ? assetBlock['copyright'] : null;
    final xmp = documentXmpPacket(json);
    final said =
        generator is String ||
        copyright is String ||
        documentExtras != null ||
        xmp != null;

    final asset = GltfAsset(
      surfaces: graph.surfaces,
      materials: materials,
      images: images,
      warnings: warnings,
      nodes: graph.nodes,
      roots: graph.roots,
      splats: graph.splats,
      lines: graph.lines,
      imageLights: imageLights,
      sceneImageLight: sceneImageLight,
      rootExtensions: switch (json['extensions']) {
        final Map<String, Object?> extensions =>
          Map<String, Object?>.unmodifiable(extensions),
        _ => const <String, Object?>{},
      },
      sceneExtensionData: graph.sceneExtensionData,
      animations: animations,
      skins: skins,
      lights: lights,
      cameras: cameras,
      variants: variants,
      asset: said
          ? DocumentAsset(
              generator: generator is String ? generator : null,
              extras: documentExtras,
              copyright: copyright is String ? copyright : null,
              author: authorOf(xmp),
              license: licenseOf(xmp),
              xmp: xmp,
            )
          : null,
    );
    if (readers.isNotEmpty) {
      readGltfExtensions(
        json: json,
        asset: asset,
        accessors: reader,
        warnings: warnings,
        readers: readers,
      );
    }
    return asset;
  }

  /// The root's `KHR_materials_variants.variants`, by name. A variant with
  /// no name — the extension requires one — is called by its index, so a
  /// primitive's mapping to it still has something to select it by.
  List<String> _decodeVariants(Map<String, Object?> json) {
    final extensions = json['extensions'];
    final block = extensions is Map
        ? extensions['KHR_materials_variants']
        : null;
    if (block is! Map) return const <String>[];
    final variants = _mapList(block['variants']);
    return <String>[
      for (var i = 0; i < variants.length; i++)
        switch (variants[i]['name']) {
          final String name => name,
          _ => 'variant $i',
        },
    ];
  }

  /// Refuses a file that requires an extension neither this loader nor one
  /// of [readers] reads.
  void _checkRequiredExtensions(
    Map<String, Object?> json,
    List<GltfExtensionReader> readers,
  ) {
    final required = json['extensionsRequired'];
    if (required is! List) return;
    final read = <String>{for (final reader in readers) reader.extension};

    // Only what something downstream actually reads.
    const supported = <String>{
      'KHR_materials_unlit',
      'KHR_materials_emissive_strength',
      // Converted to metal-rough on read: the factors exactly, the diffuse
      // texture as the base colour (see `_metalRoughFromSpecGloss`).
      'KHR_materials_pbrSpecularGlossiness',
      // `M1`: shaded by the layered model — see `MaterialExtensions`, which
      // also says which of their textures are carried and not drawn.
      'KHR_materials_ior',
      'KHR_materials_specular',
      'KHR_materials_clearcoat',
      // `M2`, the same way.
      'KHR_materials_sheen',
      'KHR_materials_anisotropy',
      // `M3`: transmission sees the environment rather than the scene behind
      // it — see `lib/pbr.glsl` — and a file that requires it still draws
      // glass that looks like glass.
      'KHR_materials_transmission',
      'KHR_materials_volume',
      'KHR_materials_dispersion',
      'KHR_materials_iridescence',
      // Supported as far as the KTX2 reader goes — both Basis Universal
      // encodings, ETC1S and UASTC LDR, and a file's own BC/ETC2/ASTC where the
      // device samples them. A texture the reader still refuses (UASTC HDR, a
      // cube map) is refused by name at upload and becomes a warning on the
      // material rather than a refusal of the whole file, since the geometry
      // and every other texture are still worth having.
      'KHR_texture_basisu',
      // A WebP image is decoded by whatever decodes the PNGs: the browser,
      // and `dart:ui` natively. A decoder that does not read WebP refuses
      // that one texture by name at upload (`uploadEncodedImage`), the way
      // a KTX2 the reader refuses is, and the rest of the file still loads.
      'EXT_texture_webp',
      // `fmt-28`: lights round-trip in full — type, colour, intensity,
      // range, spot angles — so a file naming this as required loses
      // nothing by being let through.
      'KHR_lights_punctual',
      // The environment a file lights its model with, read into
      // `ModelDocument.imageLights`; a viewer builds it with
      // `EnvironmentMap.fromImageLight`.
      'EXT_lights_image_based',
      // `fmt-30n`: a normalized integer accessor on NORMAL/TANGENT/
      // TEXCOORD_0/COLOR_0/POSITION was already read correctly before this
      // extension existed — `GltfAccessorReader` applies `normalized` per
      // spec regardless of which attribute it is on, in
      // `GltfComponentType.readDouble`. The extension names a component-type
      // choice this reader already knew how to make, not new behaviour.
      'KHR_mesh_quantization',
      // `fmt-30n`: `GltfAccessorReader._resolveView` decodes
      // `EXT_meshopt_compression`'s own vertex and index bitstreams before
      // an accessor ever reads a byte, so a file naming this as required
      // reads exactly as it would uncompressed.
      'EXT_meshopt_compression',
      // `gfx-82n`: `_supplyDraco` decodes the payload — both connectivity
      // methods, every prediction scheme a current encoder writes — and a
      // stream it refuses costs the one primitive, with the reason in a
      // warning. Every Draco file names this as required, since its accessors
      // have no buffer views to fall back on; refusing the extension here
      // refused all of them.
      'KHR_draco_mesh_compression',
      // `C1`: a splat primitive becomes a `ModelSplat` beside the surfaces —
      // see `gltf_loader_splats.dart` for which text of it this follows.
      'KHR_gaussian_splatting',
      // `M4`: variants become `ModelSurface.variantMaterials` and
      // `ModelInstance.selectVariant`; a pointer channel becomes a track
      // on a material or light property. A pointer to a property the engine
      // does not animate is skipped with a warning naming it, which costs
      // that one channel rather than the file.
      'KHR_materials_variants',
      'KHR_animation_pointer',
      // `C8`: every transform in the file is kept. One a material's textures
      // share is honoured in the coordinates by whoever draws the surface;
      // textures that disagree are read each through its own matrix at the
      // sampler, by the layered model — see `ModelAsset.fromDocument`, which
      // warns about the one case left, a material another model draws.
      'KHR_texture_transform',
    };
    final unsupported = required.whereType<String>().where(
      (e) => !supported.contains(e) && !read.contains(e),
    );
    if (unsupported.isNotEmpty) {
      throw GltfFormatException(
        'This file requires extensions that are not implemented: '
        '${unsupported.join(', ')}. extensionsRequired means the asset cannot '
        'be rendered correctly without them.',
      );
    }
  }

  /// One warning for each name in the file's `extensionsUsed` that neither
  /// this loader nor one of [readers] reads, so a model that loads with
  /// less than the file says (one copy of an instanced node, say) says so.
  /// The blocks themselves are still kept, as `extensionData`, and written
  /// back.
  List<String> _unreadExtensions(
    Map<String, Object?> json,
    List<GltfExtensionReader> readers,
  ) {
    final used = json['extensionsUsed'];
    if (used is! List) return const <String>[];
    final read = <String>{
      ...builtInGltfExtensions,
      for (final reader in readers) reader.extension,
    };
    return <String>[
      for (final name in <String>{...used.whereType<String>()})
        if (!read.contains(name)) _unreadWarning(name),
    ];
  }
}

// --------------------------------------------------------------- JSON helpers
//
// Shared by every phase above, and the reason they are `part`s of this
// library rather than files that import it: making these public just so
// another file could see them would widen `GltfLoader`'s surface for no
// reader's benefit.

/// [json]'s own `extras`, as an opaque map — `fmt-19`'s own row. Any glTF
/// object may carry one; every phase of this pipeline that decodes one reads
/// it through here, and `gltf_writer.dart`'s own phases write it back
/// unread, which is the whole of what "carried, not interpreted" means.
Map<String, Object?>? _extrasOf(Map<String, Object?> json) {
  final extras = json['extras'];
  return extras is Map ? extras.cast<String, Object?>() : null;
}

/// [json]'s own `extensions` object, every block as the file had it, as the
/// `extensionData` every decoded object keeps; empty where it has none.
/// Unmodifiable, so two surfaces of one primitive can share it.
Map<String, Object?> _extensionDataOf(Map<String, Object?> json) =>
    switch (json['extensions']) {
      final Map<Object?, Object?> extensions when extensions.isNotEmpty =>
        Map<String, Object?>.unmodifiable(extensions.cast<String, Object?>()),
      _ => const <String, Object?>{},
    };

List<Map<String, Object?>> _mapList(Object? value) {
  if (value is! List) return const <Map<String, Object?>>[];
  return <Map<String, Object?>>[
    for (final item in value)
      if (item is Map) item.cast<String, Object?>() else <String, Object?>{},
  ];
}

List<int> _intList(Object? value) {
  if (value is! List) return const <int>[];
  return <int>[for (final item in value) ?_asInt(item)];
}

List<double> _doubleList(Object? value) {
  if (value is! List) return const <double>[];
  return <double>[for (final item in value) ?_asDouble(item)];
}

/// The warning `GltfLoader` gives a file for an extension [name] it uses and
/// nothing reads.
String _unreadWarning(String name) =>
    'This file uses the $name extension, which is not read: what it adds is '
    'not drawn. Its blocks are kept as extensionData and written back.';

/// The image a texture's [extension] block (`KHR_texture_basisu`,
/// `EXT_texture_webp`) names as its `source`, or null when it names none.
/// [warnings] hears about an extension block that is there and malformed,
/// which is a different thing from one that is absent.
int? _extensionSource(
  Map<String, Object?> texture,
  String extension,
  List<String> warnings,
) {
  final extensions = texture['extensions'];
  if (extensions is! Map) return null;
  final block = extensions[extension];
  if (block == null) return null;
  if (block is! Map) {
    warnings.add('a texture\'s $extension is not an object; ignored.');
    return null;
  }
  return _asInt(block['source']);
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is double && value == value.roundToDouble()) return value.toInt();
  return null;
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

Vector2? _vec2(Object? value) {
  if (value is! List || value.length < 2) return null;
  return Vector2(_asDouble(value[0]) ?? 0.0, _asDouble(value[1]) ?? 0.0);
}

Vector3? _vec3(Object? value) {
  if (value is! List || value.length < 3) return null;
  return Vector3(
    _asDouble(value[0]) ?? 0.0,
    _asDouble(value[1]) ?? 0.0,
    _asDouble(value[2]) ?? 0.0,
  );
}

/// glTF's `baseColorFactor`, which is linear, as the [LinearColor]
/// [SurfaceMaterial.baseColor] holds; white where the file has none.
LinearColor _linearTint(Vector4? linear) => linear == null
    ? LinearColor.white
    : LinearColor(linear.x, linear.y, linear.z, linear.w);

Vector4? _vec4(Object? value) {
  if (value is! List || value.length < 4) return null;
  return Vector4(
    _asDouble(value[0]) ?? 0.0,
    _asDouble(value[1]) ?? 0.0,
    _asDouble(value[2]) ?? 0.0,
    _asDouble(value[3]) ?? 0.0,
  );
}
