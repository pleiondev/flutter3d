import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show SamplerAddressMode;
import 'package:vector_math/vector_math.dart';

import '../animation/animation_clip.dart';
import '../animation/animation_track.dart';
import '../fmat/lighting_json.dart';
import '../lighting_model.dart';
import '../model_document.dart';
import '../model_loader.dart';
import 'f3d_format.dart';
import 'f3d_wire.dart';
import 'f3d_writer.dart' show F3dExtraSection;

// The header and section directory are parsed here; reading each section's
// records is split into its own file by theme (geometry, scene, materials,
// animation). Every one of them calls the private byte-view helpers declared
// below, so they are `part`s of this library rather than files that import
// it — see each part's doc comment for why. The `late final` fields that
// cache each section's result stay on the class itself, because a field
// (unlike a method) cannot be added to a class from an extension.
part 'f3d_loader_animation.dart';
part 'f3d_loader_bundle.dart';
part 'f3d_loader_geometry.dart';
part 'f3d_loader_materials.dart';
part 'f3d_loader_scene.dart';

/// A `.f3d` file, read as a [ModelDocument].
///
/// The point of the format, and the reason `ModelDocument` was made an
/// abstraction in the first place: `ModelAsset.fromDocument`, the resource cache
/// and the instancing path are all untouched by this file existing. Adding a
/// format meant writing a decoder, not editing the loader.
///
/// Nothing is parsed eagerly. The header and the section directory are read to
/// find where things are, and every array the engine asks for afterwards is a
/// **view over the file bytes** — `Float32List.view` on the same buffer, no copy
/// and no per-element work. That is what makes loading a converted teapot a
/// different order of magnitude from parsing the OBJ it came from.
final class F3dDocument extends ModelDocument {
  F3dDocument._(
    this._bytes,
    this._view,
    this._sections,
    this.version,
    this._lightingModels,
  );

  /// Reads the header of [bytes]. The body is decoded lazily.
  ///
  /// Throws [F3dFormatException] rather than returning null: a caller that
  /// picked this decoder has already decided the bytes are a `.f3d`, and a
  /// silent null would surface later as an empty model.
  ///
  /// [understands] names section kinds beyond the engine's own that the
  /// caller reads with [section] — a tool's [f3dVendorKindStart] kinds. A
  /// section flagged [F3dSectionFlags.mustUnderstand] whose kind is neither
  /// the engine's nor in [understands] refuses the file.
  ///
  /// A material's lighting model named by name is looked up in
  /// [lightingModels] — the engine's, `Renderer.lightingModels`, so a
  /// plugin's model reads as itself — or among the built-in models when
  /// none is given. A material naming a plugin's model that table does not
  /// hold refuses the file, naming the plugin ([requires]): drawn with
  /// another model it would be a different asset, not a poorer one.
  factory F3dDocument.parse(
    Uint8List bytes, {
    Set<int> understands = const <int>{},
    LightingModels? lightingModels,
  }) {
    if (bytes.lengthInBytes < f3dHeaderBytes) {
      throw F3dFormatException(
        'File is ${bytes.lengthInBytes} bytes, too short for a header.',
      );
    }

    final view = ByteData.view(
      bytes.buffer,
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );

    final magic = view.getUint32(0, Endian.little);
    if (magic == f3dWideMagic) {
      throw const F3dFormatException(
        'This is a wide .f3d (u64 offsets, for files past 4 GiB), a variant '
        'this build does not read. Update flutter3d to open it.',
      );
    }
    if (magic != f3dMagic) {
      throw F3dFormatException(
        'Not a .f3d file: magic is 0x${magic.toRadixString(16)}, expected '
        '0x${f3dMagic.toRadixString(16)}.',
      );
    }

    // **Every version up to this build's, and only the future refused.** A 1.x
    // engine opens every file a 1.x converter wrote (decision 8 of
    // `tasks/1.0-stability.md`): a record whose meaning changes in version
    // N + 1 is read by the section reader branching on [version], which is the
    // binary form of a migrator — the bytes stay views, and only the record
    // that changed is read the old way. Version 2 changed no record, only the
    // directory: its entries carry a flags word and a table's stride is its
    // section's. Mutation: put back `!=`, and `test/fixtures/v1/box.f3d`
    // stops opening.
    final version = view.getUint32(4, Endian.little);
    if (version < 1 || version > f3dVersion) {
      throw F3dFormatException(
        version == 0
            ? 'File claims version 0, which no converter has ever written.'
            : 'File is version $version, written by a newer converter; this '
                  'build reads up to $f3dVersion. Update flutter3d to open it.',
      );
    }

    final sectionCount = view.getUint32(8, Endian.little);
    // Version 1 left the fourth word zero; from version 2 it is the size of a
    // directory entry, so the entry can grow at its tail as a record does.
    final entryBytes = version == 1
        ? f3dSectionEntryBytes
        : view.getUint32(12, Endian.little);
    if (entryBytes < (version == 1 ? 16 : f3dSectionEntryBytesV2)) {
      throw F3dFormatException(
        'Version $version directory entries are $entryBytes bytes, fewer '
        'than the $f3dSectionEntryBytesV2 the version needs.',
      );
    }
    if (entryBytes > f3dMaxSectionEntryBytes) {
      throw F3dFormatException(
        'Directory entries are $entryBytes bytes, more than the '
        '$f3dMaxSectionEntryBytes a reader accepts.',
      );
    }
    // Divided rather than multiplied: two u32 words from the file multiply
    // past what an int holds on the VM, where the product wraps negative
    // and passes a bound it should fail.
    if (sectionCount > (bytes.lengthInBytes - f3dHeaderBytes) ~/ entryBytes) {
      throw F3dFormatException(
        'Section directory claims $sectionCount entries, which runs past the '
        'end of a ${bytes.lengthInBytes}-byte file.',
      );
    }

    final sections = <int, _Section>{};
    for (var i = 0; i < sectionCount; i++) {
      final entry = f3dHeaderBytes + i * entryBytes;
      final kind = view.getUint32(entry, Endian.little);
      final offset = view.getUint32(entry + 4, Endian.little);
      final length = view.getUint32(entry + 8, Endian.little);
      final count = view.getUint32(entry + 12, Endian.little);
      final flags = version == 1
          ? 0
          : view.getUint32(entry + 16, Endian.little);

      if (offset + length > bytes.lengthInBytes) {
        throw F3dFormatException(
          'Section $kind runs from $offset for $length bytes, past the end of '
          'a ${bytes.lengthInBytes}-byte file.',
        );
      }
      if (flags & F3dSectionFlags.mustUnderstand != 0 &&
          !F3dSection.known.contains(kind) &&
          !understands.contains(kind)) {
        throw F3dFormatException(
          kind >= f3dVendorKindStart
              ? 'Section 0x${kind.toRadixString(16)} is a tool\'s own and is '
                    'marked must-understand; open the file with the tool that '
                    'wrote it.'
              : 'Section $kind is marked must-understand and this build does '
                    'not know it: the file was written by a newer converter. '
                    'Update flutter3d to open it.',
        );
      }
      final unread =
          flags &
          F3dSectionFlags.mustUnderstandIfSet &
          ~F3dSectionFlags.understood;
      if (unread != 0 && F3dSection.known.contains(kind)) {
        throw F3dFormatException(
          'Section $kind carries flag bits 0x${unread.toRadixString(16)}, '
          'which change how it reads and which this build does not know: the '
          'file was written by a newer converter. Update flutter3d to open it.',
        );
      }
      // Later duplicates win, and unknown kinds are kept rather than rejected:
      // a newer writer may add a section this build has no idea about, and
      // ignoring it is exactly what the directory is for.
      sections[kind] = _Section(offset, length, count, flags: flags);
    }

    final document = F3dDocument._(
      bytes,
      view,
      sections,
      version,
      lightingModels,
    );
    final missing = document.requires.difference(
      lightingPluginsIn(lightingModels),
    );
    if (missing.isNotEmpty) {
      throw F3dFormatException(
        'A material is drawn with a lighting model of '
        '${missing.map((String p) => '"$p"').join(', ')}, which this engine '
        'does not have: install the plugin to open the file.',
      );
    }
    return document;
  }
  final Uint8List _bytes;
  final ByteData _view;

  final Map<int, _Section> _sections;

  /// The version the file was written at, 1 to [f3dVersion].
  final int version;

  /// The table a lighting model named by name is looked up in.
  final LightingModels? _lightingModels;

  /// Every section of a kind the engine does not write itself
  /// ([F3dSection.known]), in file order: a tool's [f3dVendorKindStart]
  /// sections, and a section a newer engine wrote that this build skips.
  ///
  /// Handed back to `F3dWriter.extraSections` as they are, so a file opened
  /// and written again keeps what this build did not understand.
  late final List<F3dExtraSection> extraSections =
      List<F3dExtraSection>.unmodifiable(<F3dExtraSection>[
        for (final kind in _sections.keys)
          if (!F3dSection.known.contains(kind)) section(kind)!,
      ]);

  // Each field below caches one section's decode, done lazily and once; the
  // method it calls lives in the theme's `part` file (see the imports above).
  late final List<VertexLayout> _layouts = _readLayouts();

  final Map<int, MeshData> _meshCache = <int, MeshData>{};

  late final Map<int, List<MorphTarget>> _morphTargets = _readMorphTargets();

  late final Map<int, MeshClusters> _clusters = _readClusters();

  late final Map<int, List<double>> _morphWeights = _readMorphWeights();

  late final Map<int, List<ModelLod>> _lods = _readLods();

  /// Section 23 read once: the names, and each surface's variant → material
  /// map for [_readSurfaces] to hand to its surface.
  late final _VariantTable _variants = _readVariants();

  @override
  late final List<ModelSurface> surfaces = _readSurfaces();

  @override
  late final List<SurfaceMaterial> materials = _readMaterials();

  @override
  late final List<EncodedImage> images = _readImages();

  @override
  late final List<ModelNode> nodes = _readNodes();

  @override
  late final List<int> roots = _readRoots();

  @override
  late final List<AnimationClip> animations = _readAnimations();

  @override
  late final List<ModelSkin> skins = _readSkins();

  /// The file's own warnings, then what reading it skipped: a pointer track
  /// to a property this build does not animate.
  @override
  late final List<String> warnings = List<String>.unmodifiable(<String>[
    ..._readWarnings(),
    // After the animations are read: reading them is what finds the tracks
    // a later build's file points at and this one skips.
    if (animations.isNotEmpty) ..._skippedPointers,
  ]);

  /// The plugins whose lighting models this file's materials are drawn
  /// with: the namespace of every model section 32 names by name
  /// (`acme_ink` for `acme_ink.Ink`). [F3dDocument.parse] refuses a file
  /// naming one its `lightingModels` has no model of.
  late final Set<String> requires = Set<String>.unmodifiable(<String>{
    for (final word in _materialLightingWords().values) ?lightingPluginOf(word),
  });

  /// Filled by the pointer-track reader; read once, by [warnings].
  final List<String> _skippedPointers = <String>[];
  @override
  late final DocumentAsset? asset = _readAsset();

  @override
  late final List<ModelLight> lights = _readLights();

  @override
  late final List<ModelCamera> cameras = _readCameras();

  /// The material language (`.f3dmat`) sources the file carries, by name —
  /// [F3dSection.programs]. A material draws with one when its
  /// `lightingModel` names it; empty for a file that carries none.
  late final Map<String, String> programs = Map<String, String>.unmodifiable(
    _readNamedTexts(F3dSection.programs),
  );

  /// The level and prefab documents the file carries, by name —
  /// [F3dSection.prefabs]. Each is a JSON object in the format envelope
  /// (`"format": "f3d.level"`), read by `flutter3d_sim`'s `Level.fromJson`;
  /// this package does not read levels, so it hands them over as they are.
  /// A prefab names this file's own nodes by name, and the files it places
  /// by the paths in [files] or by this file's own path.
  late final Map<String, Map<String, Object?>> prefabs =
      Map<String, Map<String, Object?>>.unmodifiable(_readPrefabs());

  /// Files the bundle carries whole, by the path a prefab names them by —
  /// [F3dSection.files]: models, `.fmat` materials and textures of a bundle
  /// made from a scene. Views over the file's bytes, not copies.
  late final Map<String, Uint8List> files = Map<String, Uint8List>.unmodifiable(
    _readFiles(),
  );

  /// The physical materials the file carries whole, by id —
  /// [F3dSection.physicalMaterials]: each the document `flutter3d_matter`
  /// writes for one, read back by `PhysicalMaterial.fromJson` and added to
  /// a `MaterialCatalog` by whoever has one. This package does not read
  /// them. Empty for a file that carries none, which is every file whose
  /// materials name only the catalog's own.
  late final Map<String, Map<String, Object?>> physicalMaterials =
      Map<String, Map<String, Object?>>.unmodifiable(_readPhysicalMaterials());

  late final Map<int, _NodeAttachment> _attachments = _readNodeAttachments();

  late final Map<int, LightingModel> _lighting = _readMaterialLighting();

  late final Map<int, _MaterialReference> _references =
      _readMaterialReferences();

  late final Map<int, OcclusionAffects> _occlusionTargets =
      _readMaterialOcclusion();

  /// Every [F3dSection.extras] block, by owner and index.
  late final Map<_ExtrasKey, Map<String, Object?>> _extras = _readExtras();

  _Section _section(int kind) => _sections[kind] ?? const _Section(0, 0, 0);

  /// Section [kind] as the directory describes it, its bytes a view over the
  /// file, or null when the file has none — how a tool reads back its own
  /// [f3dVendorKindStart] sections. [F3dExtraSection.count] is the element
  /// count the writer gave it, and [F3dExtraSection.flags] is 0 in a
  /// version-1 file, whose directory has no flags.
  ///
  /// A class rather than a record, so a later version can say more about a
  /// section without changing this signature.
  F3dExtraSection? section(int kind) {
    final found = _sections[kind];
    if (found == null) return null;
    return F3dExtraSection(
      kind: kind,
      bytes: Uint8List.view(
        _bytes.buffer,
        _bytes.offsetInBytes + found.offset,
        found.length,
      ),
      count: found.count,
      flags: found.flags,
    );
  }

  /// The distance between two records of [kind]'s table, [recordBytes] or
  /// more.
  ///
  /// **The section's, from version 2**: `length ~/ count`, so a record a
  /// later writer lengthened at its tail is stepped over whole, and this build
  /// reads the head it knows. A version-1 file is read at [recordBytes], as it
  /// always was.
  int _stride(int kind, int recordBytes) {
    final section = _section(kind);
    if (version == 1 || section.count == 0) return recordBytes;
    final stride = section.length ~/ section.count;
    if (stride < recordBytes) {
      throw F3dFormatException(
        'Section $kind holds ${section.count} records in ${section.length} '
        'bytes, $stride each, fewer than the $recordBytes a record needs.',
      );
    }
    return stride;
  }

  /// Where record [index] of [table] starts, at the table's stride.
  int _at(int kind, int index, int recordBytes) =>
      _section(kind).offset + index * _stride(kind, recordBytes);

  /// [kind]'s section, checked to hold `count` records of [recordBytes] each.
  ///
  /// **Every table reader goes through this rather than trusting `count`.** The
  /// directory only promises that a section lies inside the file; a record
  /// count larger than the section would otherwise walk into whichever section
  /// the writer happened to put next and decode its bytes as this one's.
  _Section _table(int kind, int recordBytes) {
    final section = _section(kind);
    if (section.count * _stride(kind, recordBytes) > section.length) {
      throw F3dFormatException(
        'Section $kind claims ${section.count} records of $recordBytes bytes, '
        'more than its ${section.length} bytes hold.',
      );
    }
    return section;
  }

  /// Absolute byte offset of a blob entry, as seen by the underlying buffer.
  ///
  /// [_bytes] may itself be a view into a larger buffer, so its own offset has
  /// to be added — reading a file straight from disk gives zero, but a `.f3d`
  /// carved out of an archive would not.
  ///
  /// [byteLength] is checked against the blob section: a record naming a range
  /// past it would otherwise be read out of the next section, or — when the
  /// file is a view into a larger buffer — out of bytes that are not this file
  /// at all.
  int _blobOffset(int relative, int byteLength) {
    final blob = _section(F3dSection.blob);
    if (byteLength < 0 || relative + byteLength > blob.length) {
      throw F3dFormatException(
        'A record names blob bytes $relative..${relative + byteLength}, past '
        'the end of a ${blob.length}-byte blob.',
      );
    }
    return _bytes.offsetInBytes + blob.offset + relative;
  }

  /// A `Float32List` over the file bytes, copying only if it has to.
  ///
  /// The writer aligns every blob entry to four bytes, so the view path is the
  /// normal one. The copy exists for the case the writer cannot control: a
  /// caller handing over bytes whose own offset is not a multiple of four, where
  /// `Float32List.view` throws rather than returning something wrong.
  Float32List _floats(int relative, int count) {
    final absolute = _blobOffset(relative, count * 4);
    if (absolute % 4 != 0) {
      return Float32List.view(
        Uint8List.fromList(
          _bytes.buffer.asUint8List(absolute, count * 4),
        ).buffer,
      );
    }
    return Float32List.view(_bytes.buffer, absolute, count);
  }

  Uint32List _uint32s(int relative, int count) {
    final absolute = _blobOffset(relative, count * 4);
    if (absolute % 4 != 0) {
      final out = Uint32List(count);
      for (var i = 0; i < count; i++) {
        out[i] = _view.getUint32(
          _section(F3dSection.blob).offset + relative + i * 4,
          Endian.little,
        );
      }
      return out;
    }
    return Uint32List.view(_bytes.buffer, absolute, count);
  }

  Int32List _int32s(int relative, int count) {
    final absolute = _blobOffset(relative, count * 4);
    if (absolute % 4 != 0) {
      final out = Int32List(count);
      for (var i = 0; i < count; i++) {
        out[i] = _view.getInt32(
          _section(F3dSection.blob).offset + relative + i * 4,
          Endian.little,
        );
      }
      return out;
    }
    return Int32List.view(_bytes.buffer, absolute, count);
  }

  String? _string(int offset, int length) {
    if (length == 0) return null;
    final strings = _section(F3dSection.strings);
    if (offset + length > strings.length) {
      throw F3dFormatException(
        'A record names string bytes $offset..${offset + length}, past the '
        'end of a ${strings.length}-byte string table.',
      );
    }
    final start = _bytes.offsetInBytes + strings.offset + offset;
    try {
      return utf8.decode(_bytes.buffer.asUint8List(start, length));
    } on FormatException catch (error, stack) {
      Error.throwWithStackTrace(
        F3dFormatException(
          'String bytes $offset..${offset + length} are not UTF-8: '
          '${error.message}.',
        ),
        stack,
      );
    }
  }

  /// [build] run over values read from the file, a refusal by the type it
  /// builds turned into the format's own: a record whose counts disagree is
  /// a broken file, not a programming error, and the caller catches
  /// [F3dFormatException] alone.
  T _built<T>(String what, T Function() build) {
    try {
      return build();
    } on ArgumentError catch (error, stack) {
      Error.throwWithStackTrace(
        F3dFormatException('$what does not hold together: ${error.message}'),
        stack,
      );
    } on UnsupportedError catch (error, stack) {
      Error.throwWithStackTrace(
        F3dFormatException('$what does not hold together: ${error.message}'),
        stack,
      );
    }
  }

  /// Where record [index] of [kind] starts, refusing an index past the table —
  /// a surface naming mesh 9 of a file with three is otherwise a read of
  /// whatever follows the mesh table.
  int _recordOffset(int kind, int index, int recordBytes) {
    final section = _section(kind);
    final stride = _stride(kind, recordBytes);
    if (index < 0 || index * stride + recordBytes > section.length) {
      throw F3dFormatException(
        'Record $index of section $kind lies past the end of its '
        '${section.length} bytes.',
      );
    }
    return section.offset + index * stride;
  }

  @override
  List<String> get variants => _variants.names;

  /// The one `asset` record, or null when the section is empty — a file
  /// written before `fmt-04`, or one whose document genuinely said nothing.
  ///
  /// With who made the model and on what terms
  /// ([F3dSection.assetRights]), when the file says so.
  DocumentAsset? _readAsset() {
    final table = _table(F3dSection.asset, F3dRecord.asset);
    final extras = _extrasOf(F3dExtrasOwner.document, 0);
    final generator = table.count == 0
        ? null
        : _string(
            _view.getUint32(table.offset, Endian.little),
            _view.getUint32(table.offset + 4, Endian.little),
          );
    final rights = _table(F3dSection.assetRights, F3dRecord.assetRights);
    String? right(int index) => rights.count == 0
        ? null
        : _string(
            _view.getUint32(rights.offset + index * 8, Endian.little),
            _view.getUint32(rights.offset + index * 8 + 4, Endian.little),
          );
    final copyright = right(0);
    final author = right(1);
    final license = right(2);
    if (table.count == 0 &&
        extras == null &&
        copyright == null &&
        author == null &&
        license == null) {
      return null;
    }
    return DocumentAsset(
      generator: generator,
      extras: extras,
      copyright: copyright,
      author: author,
      license: license,
    );
  }

  /// The `extras` of the [index]th of [owner]'s kind, or null.
  Map<String, Object?>? _extrasOf(int owner, int index) =>
      _extras[_ExtrasKey(owner, index)];

  Map<_ExtrasKey, Map<String, Object?>> _readExtras() {
    final table = _table(F3dSection.extras, F3dRecord.extras);
    return <_ExtrasKey, Map<String, Object?>>{
      for (var i = 0; i < table.count; i++)
        if (_readExtrasAt(_at(F3dSection.extras, i, F3dRecord.extras))
            case MapEntry(:final key, :final value))
          key: value,
    };
  }

  MapEntry<_ExtrasKey, Map<String, Object?>>? _readExtrasAt(int o) {
    final json = _string(
      _view.getUint32(o + 8, Endian.little),
      _view.getUint32(o + 12, Endian.little),
    );
    final Object? decoded;
    try {
      decoded = json == null ? null : jsonDecode(json);
    } on FormatException catch (error, stack) {
      Error.throwWithStackTrace(
        F3dFormatException('An extras block is not JSON: $error'),
        stack,
      );
    }
    if (decoded is! Map<String, Object?>) return null;
    return MapEntry(
      _ExtrasKey(
        _view.getUint32(o, Endian.little),
        _view.getUint32(o + 4, Endian.little),
      ),
      decoded,
    );
  }

  // ----------------------------------------------------------------- warnings

  List<String> _readWarnings() {
    final table = _table(F3dSection.warnings, F3dRecord.warning);
    return <String>[
      for (var i = 0; i < table.count; i++)
        _string(
              _view.getUint32(
                _at(F3dSection.warnings, i, F3dRecord.warning),
                Endian.little,
              ),
              _view.getUint32(
                _at(F3dSection.warnings, i, F3dRecord.warning) + 4,
                Endian.little,
              ),
            ) ??
            '',
    ];
  }

  @override
  String toString() =>
      'F3dDocument(${surfaces.length} surfaces, $vertexCount '
      'vertices, ${materials.length} materials, ${images.length} images, '
      '${nodes.length} nodes, ${animations.length} animations)';
}

/// Where one section lives.
final class _Section {
  const _Section(this.offset, this.length, this.count, {this.flags = 0});

  final int offset;
  final int length;

  /// Elements, for the fixed-record tables; zero for raw byte sections.
  final int count;

  /// The directory entry's flags word; 0 in a version-1 file.
  final int flags;
}

/// `.f3d` through the same [ModelDecoder] boundary an application's own
/// formats come through, so every built-in reader is one: see
/// `builtInModelDecoder`.
final class F3dDecoder extends ModelDecoder {
  /// The decoder; it holds no state, so one const instance serves.
  const F3dDecoder();

  @override
  bool handles(ModelProbe probe) {
    final fileName = probe.fileName;
    final bytes = probe.bytes;
    return fileName.toLowerCase().endsWith('.f3d') || isF3dFile(bytes);
  }

  /// Synchronous underneath: the header is read and every array becomes a
  /// view over [bytes] when it is asked for. A material's lighting model is
  /// read against the request's `ModelLoadRequest.lightingModels`.
  @override
  Future<ModelDocument> decode(ModelDecodeContext context) {
    final bytes = context.bytes;
    return Future<ModelDocument>.value(
      F3dDocument.parse(bytes, lightingModels: context.request.lightingModels),
    );
  }
}

/// True when [bytes] begins with the `.f3d` magic.
///
/// Cheap enough to call before committing to a decoder, which is what the format
/// sniffer in `model_loader.dart` does.
bool isF3dFile(Uint8List bytes) {
  if (bytes.lengthInBytes < 4) return false;
  return bytes[0] == 0x46 && // F
      bytes[1] == 0x33 && //    3
      bytes[2] == 0x44 && //    D
      bytes[3] == 0x0A; //      \n
}

/// Section 23 read once: every variant's name, and by surface index the
/// variant → material map each surface carries.
final class _VariantTable {
  const _VariantTable(this.names, this.bySurface);

  final List<String> names;
  final Map<int, Map<int, int>> bySurface;
}

/// What a node carries by section 31: a light and a camera index, each null
/// when it carries none.
final class _NodeAttachment {
  const _NodeAttachment(this.light, this.camera);

  final int? light;
  final int? camera;
}

/// What a material names by section 37: its physical material's id and its
/// program version, each null when the record says nothing of it.
final class _MaterialReference {
  const _MaterialReference(this.physicalMaterial, this.version);

  final String? physicalMaterial;
  final int? version;
}

/// Who an `extras` block belongs to: an [F3dExtrasOwner] code and the
/// owner's index in its list. A map key, so compared by value.
final class _ExtrasKey {
  const _ExtrasKey(this.owner, this.ownerIndex);

  final int owner;
  final int ownerIndex;

  @override
  bool operator ==(Object other) =>
      other is _ExtrasKey &&
      other.owner == owner &&
      other.ownerIndex == ownerIndex;

  @override
  int get hashCode => Object.hash(owner, ownerIndex);
}

/// A pointer track and the position in its clip it was written from.
final class _PositionedTrack {
  const _PositionedTrack(this.position, this.track);

  final int position;
  final AnimationTrack track;
}

/// A vertex attribute's name and its [F3dAttributeFlags] bit.
final class _AttributeBit {
  const _AttributeBit(this.name, this.bit);

  final String name;
  final int bit;
}
