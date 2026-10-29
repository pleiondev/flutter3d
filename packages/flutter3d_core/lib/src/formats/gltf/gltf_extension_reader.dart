/// glTF extensions a plugin reads, beside the ones the loader reads itself.
library;

import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show
        Issue,
        IssueSink,
        NameTakenException,
        PluginException,
        PluginRegistry,
        PluginScope,
        Registration;

import '../format_exceptions.dart' show GltfFormatException;
import 'gltf_accessor.dart';
import 'gltf_asset.dart';

/// Which kind of glTF object a block of an extension sits on.
///
/// **A class with constants, not an enum**, so a kind added in a minor (a
/// sampler, a buffer view) does not break a `switch` written against this
/// one: [name] is the file's own word for the array, and [byName] reads it
/// back.
final class GltfExtensionTarget {
  const GltfExtensionTarget._(this.name);

  /// The document's root object.
  static const GltfExtensionTarget root = GltfExtensionTarget._('root');

  /// An entry of `scenes`.
  static const GltfExtensionTarget scene = GltfExtensionTarget._('scenes');

  /// An entry of `nodes`.
  static const GltfExtensionTarget node = GltfExtensionTarget._('nodes');

  /// An entry of `meshes`.
  static const GltfExtensionTarget mesh = GltfExtensionTarget._('meshes');

  /// One of a mesh's `primitives`.
  static const GltfExtensionTarget primitive = GltfExtensionTarget._(
    'primitives',
  );

  /// An entry of `materials`.
  static const GltfExtensionTarget material = GltfExtensionTarget._(
    'materials',
  );

  /// An entry of `textures`.
  static const GltfExtensionTarget texture = GltfExtensionTarget._('textures');

  /// An entry of `images`.
  static const GltfExtensionTarget image = GltfExtensionTarget._('images');

  /// An entry of `animations`.
  static const GltfExtensionTarget animation = GltfExtensionTarget._(
    'animations',
  );

  /// An entry of `skins`.
  static const GltfExtensionTarget skin = GltfExtensionTarget._('skins');

  /// An entry of `cameras`.
  static const GltfExtensionTarget camera = GltfExtensionTarget._('cameras');

  /// Every value this version names, in the order a reader is called for
  /// them. A later version appends; nothing is removed or renamed within a
  /// major.
  static const List<GltfExtensionTarget> values = <GltfExtensionTarget>[
    root,
    scene,
    node,
    mesh,
    primitive,
    material,
    texture,
    image,
    animation,
    skin,
    camera,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static GltfExtensionTarget? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name: the glTF array the object is an entry of (`root` for
  /// the root object). Never renamed within a major.
  final String name;

  /// The position in [values]: stable within a major, appended only.
  int get index => values.indexOf(this);

  @override
  String toString() => 'GltfExtensionTarget.$name';
}

/// What [GltfExtensionReader.read] is handed: one block of its extension on
/// one object of one file, with the file as the loader decoded it.
///
/// **One object, so a minor can hand a reader more** without breaking a
/// reader written against 1.0. Made by the loader only.
final class GltfExtensionReadContext {
  GltfExtensionReadContext._({
    required this.extension,
    required this.target,
    required this.index,
    required this.block,
    required this.object,
    required this.asset,
    required this._accessors,
    required this.onIssue,
    this.meshIndex,
  });

  /// The extension's name, as the file spells it: `ACME_wind`.
  final String extension;

  /// The kind of object the block sits on.
  final GltfExtensionTarget target;

  /// The object's index in its array: in `nodes` for a node, in its mesh's
  /// `primitives` for a primitive; zero for the root.
  final int index;

  /// The mesh a primitive belongs to, its index in `meshes`; null for every
  /// other target.
  final int? meshIndex;

  /// The extension's block, as the file had it: JSON values (maps, lists,
  /// strings, numbers, booleans, null).
  final Object? block;

  /// The whole JSON object the block sits on, its other keys included.
  final Map<String, Object?> object;

  /// The file as the loader decoded it. Its lists are index-aligned with
  /// the file's arrays where the loader keeps them so ([GltfAsset.nodes],
  /// [GltfAsset.materials], [GltfAsset.skins], [GltfAsset.cameras]), and
  /// every decoded object keeps the block in its `extensionData`. A reader
  /// that keeps what it read for later keys it by this object.
  final GltfAsset asset;

  final GltfAccessorReader _accessors;

  /// Where an [Issue] about a block goes: the loader adds its message to
  /// the file's warnings ([GltfAsset.warnings]).
  final IssueSink onIssue;

  /// Says [message] about a block this reader can load past, through
  /// [onIssue].
  void warn(String message) => onIssue(Issue(message));

  /// The values of the file's accessor [accessor], as floats, tightly
  /// packed (count times components; normalized integers read as the
  /// fractions they stand for): for a block that names one, an extension's
  /// own per-vertex data. Throws a [GltfFormatException] for an accessor
  /// the file does not have or cannot be read.
  Float32List readFloats(int accessor) => _accessors.readAsFloats(accessor);
}

/// Calls each of [readers] for every block of its extension in [json] — the
/// root first, then by [GltfExtensionTarget.values] and file order — with
/// [asset] as the loader decoded it; a reader's throw is a warning naming
/// it and the object. What `GltfLoader` runs once a file is decoded.
void readGltfExtensions({
  required Map<String, Object?> json,
  required GltfAsset asset,
  required GltfAccessorReader accessors,
  required List<String> warnings,
  required List<GltfExtensionReader> readers,
}) {
  List<Map<String, Object?>> entries(Object? value) => <Map<String, Object?>>[
    if (value is List)
      for (final item in value)
        if (item is Map<String, Object?>) item else <String, Object?>{},
  ];

  void visit(
    GltfExtensionTarget target,
    Map<String, Object?> object,
    int index, {
    int? meshIndex,
  }) {
    final extensions = object['extensions'];
    if (extensions is! Map || extensions.isEmpty) return;
    for (final reader in readers) {
      if (!extensions.containsKey(reader.extension)) continue;
      final where = switch (target) {
        GltfExtensionTarget.root => 'the root',
        GltfExtensionTarget.primitive =>
          'meshes[$meshIndex].primitives[$index]',
        _ => '${target.name}[$index]',
      };
      try {
        reader.read(
          GltfExtensionReadContext._(
            extension: reader.extension,
            target: target,
            index: index,
            meshIndex: meshIndex,
            block: extensions[reader.extension],
            object: object,
            asset: asset,
            accessors: accessors,
            onIssue: (issue) => warnings.add(issue.message),
          ),
        );
      } on Object catch (error) {
        warnings.add('the ${reader.extension} reader failed on $where: $error');
      }
    }
  }

  for (final target in GltfExtensionTarget.values) {
    switch (target) {
      case GltfExtensionTarget.root:
        visit(target, json, 0);
      case GltfExtensionTarget.primitive:
        final meshes = entries(json['meshes']);
        for (var m = 0; m < meshes.length; m++) {
          final primitives = entries(meshes[m]['primitives']);
          for (var p = 0; p < primitives.length; p++) {
            visit(target, primitives[p], p, meshIndex: m);
          }
        }
      default:
        final objects = entries(json[target.name]);
        for (var i = 0; i < objects.length; i++) {
          visit(target, objects[i], i);
        }
    }
  }
}

/// A glTF extension of a plugin's own, read beside the ones the loader
/// reads itself (a vendor's `ACME_wind`, a VRM file's `VRMC_vrm`).
///
/// **Registered, a file that requires it loads.** A name in a file's
/// `extensionsRequired` that neither the loader nor a registered reader
/// reads refuses the file; one a reader is registered for is accepted, and
/// the reader is called with a [GltfExtensionReadContext] for every object
/// that carries a block of it, once the file is decoded, in the order of
/// [GltfExtensionTarget.values] and then of the file's arrays. Every block
/// stays in its object's `extensionData` either way, and a writer writes
/// it back.
///
/// **Sent with a load**, as a `ModelDecoder` is: decoding runs on a
/// background isolate, so a reader is a plain object holding plain data.
/// Extendable outside this package, and stays so through 1.x.
abstract base class GltfExtensionReader {
  /// A const constructor for the readers that extend this one.
  const GltfExtensionReader();

  /// The extension this reads, as files spell it: `ACME_wind`.
  String get extension;

  /// Reads one block of [extension]: what the reader does with it — keeps
  /// it against [GltfExtensionReadContext.asset], checks it and warns — is
  /// its own. Nothing by default, which is enough to accept a file that
  /// requires the extension. A throw becomes a warning naming the reader
  /// and the object, and the file still loads.
  void read(GltfExtensionReadContext context) {}

  @override
  String toString() => 'GltfExtensionReader($extension)';
}

/// The glTF extensions plugins read, asked in the order they were
/// registered — the application's first, then each plugin's.
///
/// Reached by a plugin as `host.registry<GltfExtensionReaders>()`, a
/// companion of the `ModelDecoders` the engine hands its plugin host
/// (`ModelDecoders.gltfExtensions`); a load made through
/// `ModelDecoders.withDecoders` carries them to the loader.
final class GltfExtensionReaders extends PluginRegistry {
  /// An empty registry.
  GltfExtensionReaders() : _readers = <GltfExtensionReader>[], _scope = null;

  GltfExtensionReaders._scoped(this._readers, this._scope);

  final List<GltfExtensionReader> _readers;
  final PluginScope? _scope;

  /// Every reader, in the order they were registered.
  List<GltfExtensionReader> get readers =>
      List<GltfExtensionReader>.unmodifiable(_readers);

  /// Adds [reader] until the result is cancelled. A [PluginException] for
  /// an extension the loader reads itself ([builtInGltfExtensions]);
  /// a [NameTakenException] for one another reader reads.
  Registration add(GltfExtensionReader reader) {
    if (builtInGltfExtensions.contains(reader.extension)) {
      throw PluginException(
        'the glTF extension ${reader.extension} is read by the loader '
        'itself; a reader of its own cannot be registered',
      );
    }
    if (_readers.any((other) => other.extension == reader.extension)) {
      throw NameTakenException(
        reader.extension,
        what: 'the glTF extension reader',
      );
    }
    _readers.add(reader);
    final registration = Registration(() => _readers.remove(reader));
    _scope?.track(registration);
    return registration;
  }

  @override
  GltfExtensionReaders forPlugin(PluginScope scope) =>
      GltfExtensionReaders._scoped(_readers, scope);
}

/// The extensions `GltfLoader` reads into the document's own fields, and
/// `GltfWriter` writes from them: a block of one of these is not written
/// back from `extensionData`, and no `GltfExtensionReader` may claim one.
const Set<String> builtInGltfExtensions = <String>{
  'EXT_lights_image_based',
  'EXT_mesh_gpu_instancing',
  'EXT_meshopt_compression',
  'EXT_texture_webp',
  'KHR_animation_pointer',
  'KHR_draco_mesh_compression',
  'KHR_gaussian_splatting',
  'KHR_lights_punctual',
  'KHR_materials_anisotropy',
  'KHR_materials_clearcoat',
  'KHR_materials_dispersion',
  'KHR_materials_emissive_strength',
  'KHR_materials_ior',
  'KHR_materials_iridescence',
  'KHR_materials_pbrSpecularGlossiness',
  'KHR_materials_sheen',
  'KHR_materials_specular',
  'KHR_materials_transmission',
  'KHR_materials_unlit',
  'KHR_materials_variants',
  'KHR_materials_volume',
  'KHR_mesh_quantization',
  'KHR_texture_basisu',
  'KHR_texture_transform',
  'KHR_xmp_json_ld',
  'MSFT_lod',
};
