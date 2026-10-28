import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';

import 'asset_source.dart';
import 'f3d/f3d.dart';
import 'gltf/gltf.dart';
import 'lighting_model.dart';
import 'obj/obj.dart';
import 'ranged_decode.dart';
import 'stl/stl.dart';

// **This is the half of loading a model that needs nothing from Flutter**, and
// the other half is `flutter3d`'s `model_loader.dart`: `decodeModelInIsolate`,
// which reads the asset bundle, spawns an isolate and answers `kIsWeb`. What is
// here decodes bytes that somebody else has already read, which is what a
// modeller, a server and a test all want and none of them wanted an SDK for.
export 'asset_source.dart';

/// Which decoder to use.
///
/// **A class with constant values rather than an enum**, so a later release
/// can name a format of its own without breaking a `switch` written against
/// this one: a switch over these needs a default, which is where a format
/// it does not know goes. The values compare by identity; [name] is for a
/// message, never for a file.
final class ModelFormat {
  /// A format called [name]. The engine's own are the constants below.
  const ModelFormat(this.name);

  /// What the format is called, for a message.
  final String name;

  /// Pick from the file extension, falling back to sniffing the bytes.
  static const ModelFormat auto = ModelFormat('auto');

  /// glTF 2.0, as `.gltf` or `.glb`.
  static const ModelFormat gltf = ModelFormat('gltf');

  /// Wavefront OBJ.
  static const ModelFormat obj = ModelFormat('obj');

  /// The engine's own container, produced by `dart run flutter3d_build:convert`.
  static const ModelFormat f3d = ModelFormat('f3d');

  /// STL, binary or text.
  static const ModelFormat stl = ModelFormat('stl');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static ModelFormat? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The engine's own values, in the order the enum had them.
  static const List<ModelFormat> values = <ModelFormat>[
    auto,
    gltf,
    obj,
    f3d,
    stl,
  ];

  @override
  String toString() => 'ModelFormat.$name';
}

/// A decoder for a format the engine does not ship.
///
/// **The plugin boundary for reading, and it is one interface wide.** The engine
/// knows glTF, OBJ and its own container; anything else — a studio's internal
/// format, a compressed variant, a format that has not been invented yet —
/// arrives as one of these and needs no change to this package.
///
/// Consulted before the built-in decoders, so an application can also *replace*
/// one: a project with its own glTF reader gets its own glTF reader.
///
/// **Implementations must be sendable**, and that is not a formality — see
/// [ModelLoadRequest.decoders] for the isolate that makes it one.
///
/// **Extended outside this package, and stays so through 1.x.** A base class
/// rather than an interface (decision 5 of `tasks/1.0-api-review.md`): a
/// member added in a minor arrives with a default body, so a decoder written
/// against 1.0 keeps compiling. Write `extends ModelDecoder`, on a `final`
/// or `base` class.
abstract base class ModelDecoder {
  /// A decoder; `const` so one can be a constant.
  const ModelDecoder();

  /// Whether this decoder wants the file [ModelProbe] names.
  bool handles(ModelProbe probe);

  /// Reads [ModelDecodeContext.bytes] into a document — or, for a
  /// [readsRanges] decoder, what it asks [ModelDecodeContext.read] for.
  Future<ModelDocument> decode(ModelDecodeContext context);

  /// Whether this decoder reads its file in ranges rather than being handed
  /// it whole: a pager through a big file — splats, a point cloud's octree,
  /// a tiled terrain — that wants its header first and the rest as it is
  /// drawn.
  ///
  /// **False by default, and a ranged decoder is chosen by name.** The file
  /// is not read before it is asked, so [handles] sees an empty
  /// [ModelProbe.bytes] and [decode] an empty [ModelDecodeContext.bytes]:
  /// everything comes through [ModelDecodeContext.read], each a ranged read
  /// of the source, and [ModelDecodeContext.progress] is what the loader's
  /// listener hears.
  ///
  /// **Decoded where the load was called, not on a background isolate**,
  /// because its reads and the listener live there. Moving its own heavy
  /// work off the calling isolate is the decoder's to do.
  ///
  /// A member rather than a flag on the registry, so it travels with the
  /// decoder wherever the decoder goes: a request's own decoders, and those
  /// `ModelDecoders.withDecoders` adds.
  bool get readsRanges => false;
}

/// What [ModelDecoder.handles] is asked about: a file, by name and bytes.
///
/// **One object, so a minor can hand a decoder more** — the file's media
/// type, where it came from — without breaking a decoder written against
/// 1.0.
final class ModelProbe {
  /// A probe of the file [fileName] holding [bytes].
  const ModelProbe({required this.fileName, required this.bytes});

  /// The file's name, lower case; may be empty.
  final String fileName;

  /// The whole file, so a decoder with no useful suffix can sniff its magic.
  final Uint8List bytes;
}

/// What [ModelDecoder.decode] is handed.
///
/// One object for the reason [ModelProbe] gives.
final class ModelDecodeContext {
  /// The [bytes] to decode, the [request] they were read for, and the way
  /// to [resolveUri] their siblings.
  ///
  /// [sourceRead], made by the loader for a
  /// `ModelDecoder.readsRanges` decoder, is the load's own read of
  /// `request.source`: [read] reads ranges of the source under its cancel
  /// signal, and [progress] tells its listener. Without it [read] cuts
  /// [bytes] and [progress] tells nobody.
  const ModelDecodeContext({
    required this.bytes,
    required this.request,
    required this.resolveUri,
    this.sourceRead,
  });

  /// The file; empty for a `ModelDecoder.readsRanges` decoder, which reads
  /// it through [read].
  final Uint8List bytes;

  /// The load's read of `request.source`, which [read] and [progress] go
  /// through; null when the file was read whole before the decode.
  final AssetRead? sourceRead;

  /// How finely [progress] is told to an [AssetProgress], which counts in
  /// whole units: parts of a million, so its `fraction` is the decoder's to
  /// six places.
  static const int _progressUnits = 1000000;

  /// [range] of the file: a ranged read of the source for a
  /// `ModelDecoder.readsRanges` decoder, [range] cut from [bytes] for any
  /// other, so a decoder written to read in ranges reads the same either
  /// way.
  Future<Uint8List> read(AssetByteRange range) async {
    final load = sourceRead;
    if (load == null) return range.of(bytes);
    final source = request.source;
    load.throwIfCanceled(source.key);
    final read = await source.read(
      AssetRead(cancel: load.cancel, range: range),
    );
    load.throwIfCanceled(source.key);
    return read;
  }

  /// Says the decode is [fraction] of the way through, nought to one: what
  /// the load's progress listener hears from a `ModelDecoder.readsRanges`
  /// decoder, whose file never arrives whole to be counted.
  void progress(double fraction) => sourceRead?.progress(
    (fraction.clamp(0.0, 1.0) * _progressUnits).round(),
    total: _progressUnits,
  );

  /// How it is to be read.
  final ModelLoadRequest request;

  /// Fetches a sibling file — a `.gltf`'s buffer, an `.obj`'s material
  /// library — and is the only way to reach the file system from here: a
  /// decode runs on a background isolate that has none.
  final AssetUriResolver resolveUri;

  /// What the project said about this file to the plugin [pluginId]: the
  /// `<pluginId>.<option>` keys of [ModelLoadRequest.importSettings], by
  /// option name without the id, so `acme_ply.up` is `up` to `acme_ply`.
  /// Empty when it said nothing.
  ///
  /// **A decoder asks by its own plugin's id**, which its author knows: the
  /// asset build hands a decoder the settings of the manifest rule that
  /// matched the file, every plugin's together, and each reads its own.
  Map<String, Object?> settingsOf(String pluginId) => <String, Object?>{
    for (final MapEntry(:key, :value) in request.importSettings.entries)
      if (key.startsWith('$pluginId.'))
        key.substring(pluginId.length + 1): value,
  };
}

/// Everything a decode needs, in one sendable object.
final class ModelLoadRequest {
  /// A request to read [source], its format found from the file and every
  /// other choice at the loaders' defaults unless given.
  const ModelLoadRequest({
    required this.source,
    this.format = ModelFormat.auto,
    this.layout = VertexLayout.standard,
    this.objNormals = ObjNormals.smooth,
    this.stlNormals = StlNormals.fromFile,
    this.decoders = const <ModelDecoder>[],
    this.lightingModels,
    this.importSettings = const <String, Object?>{},
    this.gltfExtensions = const <GltfExtensionReader>[],
  });

  /// The readers of glTF extensions the built-in loader does not read
  /// itself, which a glTF read is handed (`GltfLoader.decode`): a file
  /// requiring one loads, and each reads its blocks. **Sent with the
  /// request**, for the reason [decoders] gives; `ModelDecoders.withDecoders`
  /// adds the registered ones.
  final List<GltfExtensionReader> gltfExtensions;

  /// What a project's asset manifest says about this file to plugins:
  /// `<pluginId>.<option>` keys with their values (text, numbers, booleans,
  /// lists and maps of them), as the rule that matched the file spells
  /// them. A decoder reads its own through
  /// [ModelDecodeContext.settingsOf]; the built-in readers read none.
  ///
  /// Empty unless a caller passes it: the asset build passes the matched
  /// rule's. **Sent with the request**, for the reason [decoders] gives, so
  /// it holds plain data only.
  final Map<String, Object?> importSettings;

  /// Where the file is read from, and the key its decode is cached under.
  final AssetSource source;

  /// The format to read the file as; [ModelFormat.auto] picks it from the
  /// extension, then from the bytes.
  final ModelFormat format;

  /// The vertex layout the meshes are decoded into.
  final VertexLayout layout;

  /// What an OBJ with no `vn` records gets for normals.
  final ObjNormals objNormals;

  /// Whether an STL's facet normals are read or recomputed.
  final StlNormals stlNormals;

  /// The engine's lighting models, `Renderer.lightingModels`, that a
  /// material naming its model by name is read against: a `.f3d` drawn
  /// with a plugin's lit model reads as that model, and one naming a model
  /// of a plugin this engine has not installed is refused, naming the
  /// plugin. Null reads against the built-in models alone, as a tool with
  /// no engine does.
  ///
  /// **Sent with the request**, for the reason [decoders] gives: the decode
  /// runs on a background isolate. The engine's table holds descriptions
  /// only, and crosses as a copy; a plugin's view of it does not, so hand
  /// the renderer's own.
  final LightingModels? lightingModels;

  /// An application's own decoders, tried in order before the built-in ones.
  ///
  /// **Carried on the request rather than kept in a registry, and the isolate is
  /// why.** Decoding runs on a background isolate, and statics are not shared
  /// across isolates in Dart: a registry filled at startup in the main isolate
  /// is empty in the one that does the reading. It would work in a test that
  /// decoded on the main isolate and fail in the application, which is the worst
  /// shape a bug can have.
  ///
  /// Travelling with the request means they are sent, so each must be sendable:
  /// a plain object holding plain data. A decoder that closes over a texture, a
  /// device or a port cannot cross and will say so at run time.
  final List<ModelDecoder> decoders;
}

/// Decodes a model on the calling isolate.
///
/// Exposed for tests and for callers that already run off the UI thread; an
/// application drawing a frame should prefer `decodeModelInIsolate`, which is
/// `flutter3d`'s and takes the read off the UI thread as well.
///
/// [read] is what the file is read with ([AssetRead]): a progress listener,
/// a cancel signal.
///
/// A `ModelDecoder.readsRanges` decoder that claims the file by name is handed
/// the context before anything is read; its ranged reads go to the source
/// under [read]'s cancel signal, and its `progress` to [read]'s listener.
Future<ModelDocument> decodeModel(
  ModelLoadRequest request, {
  AssetRead read = AssetRead.whole,
}) async {
  if (rangedDecoderFor(request) case final ranged?) {
    return _decodeRanged(ranged, request, read);
  }
  final bytes = await read.readFrom(request.source);
  return decodeModelBytes(request, bytes, request.source.resolveUri);
}

Future<ModelDocument> _decodeRanged(
  ModelDecoder decoder,
  ModelLoadRequest request,
  AssetRead read,
) async {
  final source = request.source;
  final task = developer.TimelineTask()
    ..start(
      'decode ${decoder.runtimeType}',
      arguments: <String, Object?>{'ranged': true},
    );
  try {
    read.throwIfCanceled(source.key);
    final context = ModelDecodeContext(
      bytes: Uint8List(0),
      request: request,
      resolveUri: source.resolveUri,
      sourceRead: read,
    );
    final document = await decoder.decode(context);
    // Ends at one, as a whole read does, whatever the decoder said last.
    context.progress(1);
    return document;
  } finally {
    task.finish();
  }
}

/// Decodes already-read bytes with an explicit resolver.
///
/// The seam the isolate path uses: bytes and a resolver are both sendable-friendly,
/// while an [AssetSource] that reaches for the asset bundle is not usable off the UI
/// isolate.
Future<ModelDocument> decodeModelBytes(
  ModelLoadRequest request,
  Uint8List bytes,
  AssetUriResolver resolveUri,
) {
  // An application's own decoders first, so it can add a format and replace one.
  // Asked before the format is resolved at all: a decoder that recognises its
  // own file is a better authority than a suffix table this package wrote.
  for (final decoder in request.decoders) {
    if (!decoder.handles(
      ModelProbe(fileName: request.source.fileName.toLowerCase(), bytes: bytes),
    )) {
      continue;
    }
    final task = developer.TimelineTask()
      ..start(
        'decode ${decoder.runtimeType}',
        arguments: <String, Object?>{'bytes': bytes.length},
      );
    return decoder
        .decode(
          ModelDecodeContext(
            bytes: bytes,
            request: request,
            resolveUri: resolveUri,
          ),
        )
        .whenComplete(task.finish);
  }

  final format = _resolveFormat(request, bytes);
  // Named after the format so the background isolate's span says which decoder
  // the time went into, rather than just "decode".
  final task = developer.TimelineTask()
    ..start(
      'decode ${format.name}',
      arguments: <String, Object?>{'bytes': bytes.length},
    );

  return builtInModelDecoder(format, request)
      .decode(
        ModelDecodeContext(
          bytes: bytes,
          request: request,
          resolveUri: resolveUri,
        ),
      )
      .whenComplete(task.finish);
}

/// The decoder this package ships for [format], configured from [request].
///
/// **The built-in readers are [ModelDecoder]s too**, and this is the one place
/// they are made: [decodeModelBytes] reaches them here after an application's
/// own decoders have passed, and anything else that wants "what this package
/// would read this with" — a converter, a drop target — asks the same
/// function rather than keeping a `switch` of its own that could fall behind.
/// An application that wants a built-in reader configured differently puts
/// one in [ModelLoadRequest.decoders], where it is asked first.
ModelDecoder builtInModelDecoder(
  ModelFormat format,
  ModelLoadRequest request,
) => switch (format) {
  // Synchronous and essentially free: the header is read and everything
  // else becomes a view over these bytes when it is asked for.
  ModelFormat.f3d => const F3dDecoder(),
  ModelFormat.obj => ObjLoader(
    layout: request.layout,
    normals: request.objNormals,
  ),
  ModelFormat.stl => StlLoader(
    layout: request.layout,
    normals: request.stlNormals,
  ),
  // `gltf`, `auto` once nothing narrowed it, and a format a later release
  // names that this one has no reader of its own for.
  _ => GltfLoader(layout: request.layout),
};

/// Every file suffix a built-in reader answers to, and which reader.
///
/// Read by [recognizedModelFormat] and by `flutter3d_build`'s converter, which
/// walks a directory for the files it can convert — two readers of one list,
/// where there used to be two lists.
const Map<String, ModelFormat> builtInModelExtensions = <String, ModelFormat>{
  '.f3d': ModelFormat.f3d,
  '.obj': ModelFormat.obj,
  '.stl': ModelFormat.stl,
  '.gltf': ModelFormat.gltf,
  '.glb': ModelFormat.gltf,
};

/// Whether a file called [fileName] is one [decodeModelBytes] would read on
/// its name alone — a built-in suffix, or one of [decoders] claiming it.
///
/// **By name, with no bytes**, because the callers are the ones that have not
/// read the file yet or should not trust what it starts with: a drop target
/// deciding whether to try at all, and a converter walking a directory. A
/// decoder that recognises its format only by magic answers false here, which
/// is the honest answer to a question asked without the bytes.
bool canDecodeFileName(
  String fileName, {
  List<ModelDecoder> decoders = const <ModelDecoder>[],
}) {
  if (recognizedModelFormat(fileName) != null) return true;
  final name = fileName.toLowerCase();
  final nothing = Uint8List(0);
  return decoders.any(
    (ModelDecoder decoder) =>
        decoder.handles(ModelProbe(fileName: name, bytes: nothing)),
  );
}

/// Chooses a decoder from the file name, then from the bytes.
///
/// Extension first because it is what the author intended; sniffing is the
/// fallback for names that carry no useful suffix.
ModelFormat _resolveFormat(ModelLoadRequest request, Uint8List bytes) {
  if (request.format != ModelFormat.auto) return request.format;
  return recognizedModelFormat(request.source.fileName) ??
      sniffModelFormat(bytes);
}

/// The format [fileName]'s own extension names, or null when it names none
/// of the four this package reads.
///
/// **Read off [builtInModelExtensions], the one place this package's own list
/// of extensions is written down.** `_resolveFormat` reads it for the same
/// reason a drop target does — `ui-31n`'s own "drop неизвестного расширения":
/// a caller deciding whether a dropped file is one this application can open
/// needs the same answer `decodeModel` itself would give, not a second list
/// of suffixes kept beside this one that could name a fifth format this
/// package still could not read. A caller with decoders of its own asks
/// [canDecodeFileName] instead.
ModelFormat? recognizedModelFormat(String fileName) {
  final name = fileName.toLowerCase();
  for (final MapEntry<String, ModelFormat> each
      in builtInModelExtensions.entries) {
    if (name.endsWith(each.key)) return each.value;
  }
  return null;
}

/// Guesses a format from the leading bytes.
ModelFormat sniffModelFormat(Uint8List bytes) {
  if (isF3dFile(bytes)) return ModelFormat.f3d;

  // 'glTF' little-endian magic marks a GLB container.
  if (bytes.length >= 4 &&
      bytes[0] == 0x67 &&
      bytes[1] == 0x6C &&
      bytes[2] == 0x54 &&
      bytes[3] == 0x46) {
    return ModelFormat.gltf;
  }

  // Skip whitespace, then a '{' means JSON, i.e. a .gltf document.
  for (var i = 0; i < bytes.length && i < 64; i++) {
    final byte = bytes[i];
    if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) continue;
    if (byte == 0x7B) return ModelFormat.gltf;
    break;
  }

  // Checked ahead of the OBJ default, and after everything above: a binary
  // STL's own size is decisive regardless of what its header text says (see
  // `isBinaryStl`), and an ASCII one is the one format here that looks like
  // plain text the way OBJ does, so it needs its own check rather than
  // falling into that default by looking similar enough.
  if (isBinaryStl(bytes) || looksLikeAsciiStl(bytes)) return ModelFormat.stl;

  return ModelFormat.obj;
}
