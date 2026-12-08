// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// `ap-03`: [runConvert], the one-model converter — the same converter
/// `packages/flutter3d/tool/convert_asset.dart` was, moved here so a build
/// hook (`ap-05`) and a project that only has the published `flutter3d`
/// package can both reach it, plus what that tool never had: a directory on
/// the input side, and the texture/mip options `ap-09`'s row promises —
/// accepted and validated now, wired to an actual encoder once `ap-07`
/// exists.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException;

import 'build_exceptions.dart';
import 'chunk_generate.dart';
import 'convert/confine.dart' show outsideMessage, resolveInside;
import 'device_classes.dart';
import 'impostor_bake.dart';
import 'lod_generate.dart';
import 'texture_encode.dart';

/// The compression family a texture should target — `ap-09`'s own row.
///
/// A `final class` with const instances, not an `enum`: `ap-09` already
/// names a fifth candidate (`ASTC`) the plan defers rather than rules out,
/// so this is a set a later track adds to, the same shape
/// `tool/structure.dart`'s "an enum in a published package is machinery or
/// is not an enum" rule asks for anything that is not a closed loop's own
/// step.
final class TextureFamily {
  const TextureFamily._(this.name);

  /// The word `--textures` and a manifest's `textures:` spell it with.
  final String name;

  /// The family of the platform being built for, which only a build hook
  /// knows; anywhere else it converts as [none] does.
  static const TextureFamily auto = TextureFamily._('auto');

  /// BC1 for an opaque image and BC3 for one with alpha: desktop GPUs.
  static const TextureFamily bc = TextureFamily._('bc');

  /// ETC2 for an opaque image, mobile GPUs; an image with alpha is left as
  /// it arrived, since the EAC alpha block is not encoded.
  static const TextureFamily etc2 = TextureFamily._('etc2');

  /// ASTC 4×4 for an opaque image: every iOS GPU this engine runs on and the
  /// Vulkan-class Android ones, at BC3's bytes and a better picture than
  /// ETC2's. An image with alpha is left as it arrived, since the encoder
  /// writes RGB blocks that read back opaque. Never what a build hook picks
  /// on its own: ETC2 is what OpenGL ES 3.0 guarantees, ASTC is a choice.
  static const TextureFamily astc = TextureFamily._('astc');

  /// No compression: every image stays as the source encoded it.
  static const TextureFamily none = TextureFamily._('none');

  /// One cooked texture for every device family — `gfx-83n`. Not a GPU
  /// format: a 4×4 block intermediate the load turns into BC, ASTC, ETC2 or
  /// RGBA8 against what the device reports sampling.
  static const TextureFamily universal = TextureFamily._('universal');

  /// Basis Universal UASTC LDR 4×4 in KTX2, the interchange format every
  /// Basis-aware tool and `KHR_texture_basisu` reader opens: sixteen bytes
  /// a block, alpha kept, unpacked to RGBA8 by this engine's loader. Opt
  /// in where the files are also read by something other than this engine;
  /// [universal] is the one this engine loads in a GPU format. Never what a
  /// build hook picks on its own.
  static const TextureFamily basis = TextureFamily._('basis');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static TextureFamily? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every family, in the order a usage text lists them; what [parse]
  /// accepts.
  static const List<TextureFamily> values = <TextureFamily>[
    auto,
    bc,
    etc2,
    astc,
    universal,
    basis,
    none,
  ];

  /// The family [text] names. Throws a [ConvertUsageException] naming the
  /// families there are, rather than answering null for a word a person
  /// typed wrong.
  static TextureFamily parse(String text) =>
      tryParse(text) ??
      (throw ConvertUsageException(
        'unknown texture family "$text" — expected one of '
        '${values.join(', ')}',
      ));

  /// The family [text] names, or null: for a caller with a fallback of its
  /// own, such as a build hook's target.
  static TextureFamily? tryParse(String text) {
    for (final family in values) {
      if (family.name == text) return family;
    }
    return null;
  }

  @override
  String toString() => name;
}

/// What [runConvert] prints when its arguments do not read.
///
/// **The one-model converter's, not the command line's.** `dart run
/// flutter3d_build:convert` was this converter until 1.0; it is `flutter3d
/// convert` under its old name now, whose usage is `convertUsage`. This one
/// stays for a build script that calls [runConvert] itself, for the single
/// output file and `--classes` the command does not take.
const String modelConvertUsage = '''
Usage: runConvert(<model-or-directory> [options])

The one-model converter a build script calls; the command line is
`flutter3d convert`. Converts a glTF, GLB, OBJ or STL model into the
engine's .f3d container. A Gaussian splat capture (.ply or .spz) becomes a
.f3dsplat instead: a tree of merged levels of detail, paged so a viewer
loads only what it draws. A directory converts every recognised file under
it, recursively.

Options:
  -o, --output <path>       Where to write the result. For a single input
                             file: the output file (default: input with its
                             extension replaced by .f3d). For a directory
                             input: the output directory, mirroring the
                             input's own relative paths (default: alongside
                             each source file).
  --textures <family>       auto | bc | etc2 | astc | universal | basis | none
                             (default: auto). Chooses which compressed texture
                             family a converted image targets. `bc` picks BC1
                             for an opaque image and BC3 for one with alpha;
                             `etc2` refuses (and leaves the source image as it
                             arrived) an image with alpha, since the EAC alpha
                             block is not encoded yet. `astc` writes ASTC 4x4
                             for an opaque image and refuses one with alpha the
                             same way. `universal` writes a
                             4x4 block intermediate that is not a GPU format:
                             the load turns it into BC, ASTC, ETC2 or RGBA8
                             against what the device samples, so one cooked
                             file serves every device family at twenty bytes
                             a block. `basis` writes Basis Universal UASTC in
                             KTX2, sixteen bytes a block with alpha kept, for
                             files other tools read too. `auto` behaves like
                             `none` here: the machine converting a texture is
                             not the one that loads it, so only a build hook,
                             which is told its target, resolves it. Name a
                             family, or `universal` for a file every device
                             can load.
  --no-mips                 Skip the mip chain and keep the base level alone.
                             Every compressed image otherwise carries one,
                             down to the last level that is whole 4x4 blocks.
  --lods <ratios>           Comma-separated triangle ratios, each strictly
                             between 0 and 1 (e.g. 0.5,0.25,0.1). Every node
                             that draws something gains one simplified level
                             per ratio, cut from its full mesh and switched
                             in by screen size. Also --lods=<ratios>.
  --impostor                Bake an octahedral impostor for every node that
                             draws something: 8x8 views of its colour and its
                             normals, drawn by the software rasteriser into
                             two atlases, as the level its chain ends in.
  --chunks[=<triangles>]    Split every static mesh of more than this many
                             triangles (default 65536) into clusters of up
                             to 4096 that the renderer culls one by one by
                             view, facing and occlusion. For scans and CAD.
  --classes <names>         Comma-separated device classes: phone, web,
                             desktop. Writes one file per class beside the
                             output (model.phone.f3d, model.web.f3d, ...)
                             instead of model.f3d, each cut to its class's
                             budget: its own level-of-detail chain, impostor
                             and largest texture side. Where a class names
                             no chain (desktop), --lods and --impostor apply.
  -h, --help                Show this text.
''';

/// What [runConvert]'s arguments asked for: one input, where it goes, and
/// the model steps it runs through.
final class ConvertSettings {
  /// The settings for [input]: `auto` textures with mips, and no levels of
  /// detail, impostor, chunks or device classes unless given.
  const ConvertSettings({
    required this.input,
    this.output,
    this.textures = TextureFamily.auto,
    this.mips = true,
    this.lods = const <double>[],
    this.impostor = false,
    this.chunks,
    this.classes = const <DeviceClass>[],
  });

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  ConvertSettings copyWith({
    String? input,
    String? output,
    TextureFamily? textures,
    bool? mips,
    List<double>? lods,
    bool? impostor,
    int? chunks,
    List<DeviceClass>? classes,
    bool clearOutput = false,
    bool clearChunks = false,
  }) => ConvertSettings(
    input: input ?? this.input,
    output: clearOutput ? null : (output ?? this.output),
    textures: textures ?? this.textures,
    mips: mips ?? this.mips,
    lods: lods ?? this.lods,
    impostor: impostor ?? this.impostor,
    chunks: clearChunks ? null : (chunks ?? this.chunks),
    classes: classes ?? this.classes,
  );

  /// The model file, or the directory whose recognised files are all
  /// converted, recursively.
  final String input;

  /// `--output`: the output file for a single input, or the directory that
  /// mirrors a directory input. Null writes beside each source, with its
  /// extension replaced by `.f3d`.
  final String? output;

  /// `--textures`: the compression family converted images target.
  final TextureFamily textures;

  /// Whether each compressed image carries its mip chain; `--no-mips`
  /// keeps the base level alone.
  final bool mips;

  /// The triangle ratios `--lods` asked for, or empty for none — see
  /// [generateLods].
  final List<double> lods;

  /// Whether `--impostor` asked for a baked card at the end of each chain —
  /// see [bakeImpostors].
  final bool impostor;

  /// The triangle count `--chunks` splits meshes above, or null for none —
  /// see [splitLargeMeshes].
  final int? chunks;

  /// The device classes `--classes` asked for (`N7`), or empty for the
  /// single file a conversion always wrote.
  final List<DeviceClass> classes;

  /// Parses [arguments]. Throws a [ConvertUsageException] saying what was
  /// wrong — an unknown flag, a missing value, more than one input — rather
  /// than answering null and leaving the caller to print the usage without
  /// the reason.
  static ConvertSettings parse(List<String> arguments) {
    String? input;
    String? output;
    var textures = TextureFamily.auto;
    var mips = true;
    var lods = const <double>[];
    var impostor = false;
    int? chunks;
    var classes = const <DeviceClass>[];

    String valueOf(int at, String flag) => at < arguments.length
        ? arguments[at]
        : throw ConvertUsageException('$flag needs a value');

    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      switch (argument) {
        case '-o' || '--output':
          output = valueOf(++i, argument);
        case '--textures':
          textures = TextureFamily.parse(valueOf(++i, argument));
        case '--no-mips':
          mips = false;
        case '--impostor':
          impostor = true;
        case '--chunks':
          chunks = defaultChunkThreshold;
        case _ when argument.startsWith('--chunks='):
          chunks =
              parseChunkThreshold(argument.substring('--chunks='.length)) ??
              (throw const ConvertUsageException(
                '--chunks= takes a triangle count',
              ));
        case '--classes':
          classes =
              parseDeviceClasses(valueOf(++i, argument)) ??
              const <DeviceClass>[];
          if (classes.isEmpty) {
            throw ConvertUsageException(
              '--classes names device classes: '
              '${DeviceClass.values.map((DeviceClass c) => c.name).join(', ')}',
            );
          }
        case '--lods':
          lods = parseLodRatios(valueOf(++i, argument));
        case _ when argument.startsWith('--lods='):
          lods = parseLodRatios(argument.substring('--lods='.length));
        case '-h' || '--help':
          throw const ConvertUsageException.helpAsked();
        case _ when argument.startsWith('-'):
          throw ConvertUsageException('unknown option "$argument"');
        case _ when input == null:
          input = argument;
        default:
          throw ConvertUsageException(
            'one input at a time: "$input" and "$argument"',
          );
      }
    }

    if (input == null) {
      throw const ConvertUsageException('no input named');
    }
    return ConvertSettings(
      input: input,
      output: output,
      textures: textures,
      mips: mips,
      lods: lods,
      impostor: impostor,
      chunks: chunks,
      classes: classes,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConvertSettings &&
          other.input == input &&
          other.output == output &&
          other.textures == textures &&
          other.mips == mips &&
          _sameList(other.lods, lods) &&
          other.impostor == impostor &&
          other.chunks == chunks &&
          _sameList(other.classes, classes);

  @override
  int get hashCode => Object.hash(
    input,
    output,
    textures,
    mips,
    Object.hashAll(lods),
    impostor,
    chunks,
    Object.hashAll(classes),
  );
}

/// The extensions [convertOne] reads without being handed a decoder: every
/// suffix `flutter3d_formats` has a built-in reader for, except `.f3d`, which
/// is what this writes.
///
/// **Read off [builtInModelExtensions] rather than listed here again.** It was
/// a second list once, and a format added to the decoders would have been one
/// a directory walk silently passed over.
final Set<String> recognizedExtensions = <String>{
  for (final String suffix in builtInModelExtensions.keys)
    if (suffix != '.f3d') suffix,
};

/// The one-model converter, as a function: one model or a directory of them
/// in, one `.f3d` per model out (or one per device class with `--classes`).
/// The build hook converts through the same code; the command line is
/// `flutter3d convert`, which also reads scenes and materials from other
/// tools. Prints [modelConvertUsage] for arguments that do not read.
///
/// [decoders] are an application's own readers, asked before the built-in
/// ones exactly as `decodeModel` asks them, and a directory walk picks up any
/// file one of them claims by name.
Future<int> runConvert(
  List<String> arguments, {
  IOSink? out,
  IOSink? err,
  List<ModelDecoder> decoders = const <ModelDecoder>[],
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;

  final ConvertSettings options;
  try {
    options = ConvertSettings.parse(arguments);
  } on ConvertUsageException catch (error) {
    stderrSink.writeln('${error.message}\n\n$modelConvertUsage');
    return 2;
  }

  if (options.textures == TextureFamily.auto) {
    stdoutSink.writeln(
      'note: --textures auto accepted, but only a build hook knows the '
      'target it converts for — textures pass through unencoded until a run '
      'names bc, etc2 or universal explicitly',
    );
  }

  final inputEntity = FileSystemEntity.typeSync(options.input);
  if (inputEntity == FileSystemEntityType.notFound) {
    stderrSink.writeln('No such file or directory: ${options.input}');
    return 1;
  }

  final jobs = inputEntity == FileSystemEntityType.directory
      ? _planDirectory(options.input, options.output, decoders)
      : <(String, String)>[
          (options.input, options.output ?? _defaultOutput(options.input)),
        ];

  var failures = 0;
  for (final (source, destination) in jobs) {
    if (_isSplat(source)) {
      final ok = await convertSplat(
        source,
        destination,
        stdoutSink,
        stderrSink,
      );
      if (!ok) failures++;
      continue;
    }
    // One file per device class when `--classes` names any (`N7`), each with
    // its class's budget over what the command line asked for; the single
    // file otherwise, exactly as before.
    final budgets = options.classes.isEmpty
        ? const <DeviceClassBudget?>[null]
        : <DeviceClassBudget?>[
            for (final c in options.classes) DeviceClassBudget.presetFor(c),
          ];
    for (final budget in budgets) {
      final ok = await convertOne(
        source,
        budget == null
            ? destination
            : deviceClassDestination(destination, budget.deviceClass),
        stdoutSink,
        stderrSink,
        textures: options.textures,
        mips: options.mips,
        lods: budget?.lods ?? options.lods,
        impostor: budget?.impostor ?? options.impostor,
        chunks: options.chunks,
        impostorCell: budget?.impostorCell ?? 64,
        maxTextureSide: budget?.textures.maxSide,
        decoders: decoders,
      );
      if (!ok) failures++;
    }
  }
  return failures == 0 ? 0 : 1;
}

/// Whether [path] is a model this converter reads: a built-in suffix other
/// than `.f3d`, or a file one of [decoders] claims by name.
bool _recognised(String path, List<ModelDecoder> decoders) {
  if (recognizedExtensions.contains(_extensionOf(path))) return true;
  final name = path.substring(path.lastIndexOf('/') + 1).toLowerCase();
  final nothing = Uint8List(0);
  return decoders.any(
    (ModelDecoder decoder) =>
        decoder.handles(ModelProbe(fileName: name, bytes: nothing)),
  );
}

List<(String, String)> _planDirectory(
  String directory,
  String? outputRoot,
  List<ModelDecoder> decoders,
) {
  final root = Directory(directory);
  return <(String, String)>[
    for (final entity in root.listSync(recursive: true))
      if (entity is File &&
          (_recognised(entity.path, decoders) ||
              _looksLikeSplatCapture(entity.path)))
        (
          entity.path,
          outputRoot == null
              ? _defaultOutput(entity.path)
              : '$outputRoot/${_relativeF3d(root.path, entity.path)}',
        ),
  ];
}

String _relativeF3d(String root, String path) {
  final relative = path.startsWith('$root/')
      ? path.substring(root.length + 1)
      : path;
  final suffix = _outputSuffix(path);
  final dot = relative.lastIndexOf('.');
  return dot < 0 ? '$relative$suffix' : '${relative.substring(0, dot)}$suffix';
}

/// The suffixes read as a splat capture rather than a model: a binary PLY
/// of fitted Gaussians, or its compressed SPZ form.
const Set<String> splatExtensions = <String>{'.ply', '.spz'};

bool _isSplat(String path) => splatExtensions.contains(_extensionOf(path));

/// Whether a file found by a directory walk is a capture: any `.spz`, and a
/// `.ply` only when its header names the fitted colour `f_dc_0`. A mesh or
/// point cloud saved as PLY is left alone there, as it was before splats
/// were converted at all; named on its own it is still tried and refused.
bool _looksLikeSplatCapture(String path) {
  if (!_isSplat(path)) return false;
  if (_extensionOf(path) != '.ply') return true;
  final file = File(path).openSync();
  try {
    final head = latin1.decode(file.readSync(4096));
    final end = head.indexOf('end_header');
    return head.substring(0, end < 0 ? head.length : end).contains('f_dc_0');
  } finally {
    file.closeSync();
  }
}

/// `.f3dsplat` for a splat capture, `.f3d` for everything else.
String _outputSuffix(String path) =>
    _isSplat(path) ? splatOctreeExtension : '.f3d';

String _extensionOf(String path) {
  final dot = path.lastIndexOf('.');
  final slash = path.lastIndexOf('/');
  return dot > slash ? path.substring(dot).toLowerCase() : '';
}

String _defaultOutput(String input) {
  final dot = input.lastIndexOf('.');
  final slash = input.lastIndexOf('/');
  final suffix = _outputSuffix(input);
  if (dot > slash) return '${input.substring(0, dot)}$suffix';
  return '$input$suffix';
}

/// Converts one splat capture — a `.ply` or `.spz` — into the paged tree of
/// levels of detail `SplatLod` draws from (`.f3dsplat`), and writes what
/// happened to [out]/[err]. Returns whether it succeeded.
///
/// The cloud keeps the axes its source file stores: a PLY as written, an SPZ
/// in its right, up, back. The written tree is read back and its leaves
/// counted against the source, the same double-check [convertOne] makes: a
/// tree that silently lost a box of splats draws a hole nobody would trace
/// to the converter.
Future<bool> convertSplat(
  String inputPath,
  String outputPath,
  IOSink out,
  IOSink err, {
  int leafCapacity = 512,
  int grid = 8,
}) async {
  final input = File(inputPath);
  if (!input.existsSync()) {
    err.writeln('No such file: $inputPath');
    return false;
  }
  final bytes = input.readAsBytesSync();
  final clock = Stopwatch()..start();
  final SplatCloud cloud;
  try {
    cloud = _extensionOf(inputPath) == '.spz'
        ? parseSplatSpz(bytes, keepHigherBands: false)
        : parseSplatPly(bytes);
  } on Object catch (error) {
    err.writeln('Could not read $inputPath as a splat capture: $error');
    return false;
  }
  final tree = buildSplatOctree(cloud, leafCapacity: leafCapacity, grid: grid);
  final encoded = encodeSplatOctree(tree);
  clock.stop();

  final output = File(outputPath);
  output.parent.createSync(recursive: true);
  output.writeAsBytesSync(encoded);

  final back = parseSplatOctree(encoded);
  if (back.leafSplatCount != cloud.count) {
    err.writeln(
      'Round trip disagrees with the source ($inputPath): '
      '${cloud.count} splats in, ${back.leafSplatCount} in the tree',
    );
    return false;
  }

  out
    ..writeln('$inputPath -> $outputPath')
    ..writeln(
      '  ${cloud.count} splats, ${tree.nodes.length} nodes, root of '
      '${tree.nodes.first.splatCount}',
    )
    ..writeln(
      '  ${_bytes(bytes.length)} in, ${_bytes(encoded.length)} out, built in '
      '${clock.elapsedMilliseconds} ms',
    );
  return true;
}

/// Converts one recognised model file, and writes what happened to [out]/
/// [err]. Returns whether it succeeded.
///
/// Public rather than a private helper of [runConvert]: `ap-05`'s hook
/// converts one planned file at a time too, against its own cache decision
/// rather than against every argument on a command line, and calls this
/// directly instead of going through argument parsing it has no arguments
/// for.
///
/// [decoders] are read before the built-in readers, and the one that reads
/// the file is handed [importSettings] (see [decodeModelFile]).
Future<bool> convertOne(
  String inputPath,
  String outputPath,
  IOSink out,
  IOSink err, {
  TextureFamily textures = TextureFamily.auto,
  bool mips = true,
  List<double> lods = const <double>[],
  bool impostor = false,
  int? chunks,
  int impostorCell = 64,
  int? maxTextureSide,
  List<ModelDecoder> decoders = const <ModelDecoder>[],
  Map<String, Object?> importSettings = const <String, Object?>{},
}) async {
  final input = File(inputPath);
  if (!input.existsSync()) {
    err.writeln('No such file: $inputPath');
    return false;
  }

  final bytes = input.readAsBytesSync();
  final readClock = Stopwatch()..start();

  final ModelDocument decoded;
  try {
    decoded = await _decode(
      bytes,
      inputPath,
      decoders,
      importSettings: importSettings,
    );
  } on Object catch (error) {
    err.writeln('Could not decode $inputPath: $error');
    return false;
  }
  readClock.stop();

  final writeClock = Stopwatch()..start();
  final F3dConversion converted;
  try {
    converted = await convertDocument(
      decoded,
      report: (String line) => out.writeln('  $line'),
      textures: textures,
      mips: mips,
      lods: lods,
      impostor: impostor,
      chunks: chunks,
      impostorCell: impostorCell,
      maxTextureSide: maxTextureSide,
    );
  } on F3dRoundTripException catch (error) {
    err.writeln('Round trip disagrees with the source ($inputPath):');
    for (final problem in error.problems) {
      err.writeln('  $problem');
    }
    return false;
  }
  writeClock.stop();
  final document = converted.document;
  final encoded = converted.bytes;

  final output = File(outputPath);
  output.parent.createSync(recursive: true);
  output.writeAsBytesSync(encoded);

  out.writeln('$inputPath -> $outputPath');
  out.writeln(
    '  ${document.surfaces.length} surfaces, ${document.vertexCount} '
    'vertices, ${document.triangleCount} triangles, '
    '${document.materials.length} materials, ${document.images.length} '
    'images, ${document.animations.length} animations',
  );
  out.writeln(
    '  ${_bytes(bytes.length)} in, ${_bytes(encoded.length)} out '
    '(${(encoded.length / bytes.length).toStringAsFixed(2)}x)',
  );
  out.writeln(
    '  decoded in ${readClock.elapsedMicroseconds} us, '
    'encoded in ${writeClock.elapsedMicroseconds} us',
  );
  for (final warning in document.warnings) {
    out.writeln('  warning: $warning');
  }
  return true;
}

/// What [convertDocument] made: the document as written, after levels,
/// chunks, impostors and texture encoding, and the `.f3d` bytes of it.
///
/// A class rather than a record, so a conversion can later report more
/// (what it dropped) without breaking a reader.
final class F3dConversion {
  /// The conversion of [document] into [bytes].
  const F3dConversion({required this.document, required this.bytes});

  /// The document as written.
  final ModelDocument document;

  /// The `.f3d` bytes of it.
  final Uint8List bytes;
}

/// The written `.f3d` did not read back as the document it was written from.
final class F3dRoundTripException extends Flutter3dFormatException {
  /// The failed round trip, with every difference found in [problems].
  const F3dRoundTripException(this.problems);

  /// What differed, one line each.
  final List<DocumentDifference> problems;

  @override
  String get message =>
      'the written file disagrees with its source: ${problems.join('; ')}';

  @override
  String toString() => 'F3dRoundTripException: $message';
}

/// Runs a decoded [document] through the model steps — levels of detail,
/// chunks, a device class's texture budget, impostors, texture encoding —
/// and encodes it as `.f3d`, read back and compared before it is returned.
///
/// [convertOne] is this with a file on either side. `flutter3d convert`
/// calls it with documents it assembled itself, from a USD stage or a PLY
/// mesh, which have no file a decoder could be pointed at. [report] hears
/// one line per step that did something.
///
/// Throws [F3dRoundTripException] when the bytes do not read back as the
/// document.
Future<F3dConversion> convertDocument(
  ModelDocument document, {
  void Function(String line)? report,
  TextureFamily textures = TextureFamily.auto,
  bool mips = true,
  List<double> lods = const <double>[],
  bool impostor = false,
  int? chunks,
  int impostorCell = 64,
  int? maxTextureSide,
}) async {
  final say = report ?? (String _) {};

  // The mesh levels first: a level is one more surface sharing its base's
  // material, so it rides on whatever the images become, and the impostor
  // below goes after the coarsest of them.
  final levelled = generateLods(
    document,
    lods,
    report: (level) => say('$level'),
  );

  // After the levels, so a level still above the threshold is split too, and
  // before the impostor, whose bake draws the mesh whichever way it is cut.
  final chunked = switch (chunks) {
    null => levelled,
    final int threshold => () {
      final MeshSplit(document: split, meshesSplit: count) = splitLargeMeshes(
        levelled,
        threshold: threshold,
      );
      say('chunks: $count meshes above $threshold triangles split');
      return split;
    }(),
  };

  // A device class's texture budget (`N7`): the source's images are fitted
  // before anything reads them, so the impostor is baked from what that class
  // will draw up close, and before they are compressed, so the chain is cut
  // from the smaller image. The atlases the bake adds are not fitted: their
  // size is the class's impostor cell, a budget of its own.
  final fitted = maxTextureSide == null
      ? chunked
      : fitDocumentTextures(
          chunked,
          maxTextureSide,
          report: (message) => say('texture: $message'),
        );

  // Before the textures: the bake reads the source's own images, and a
  // block-compressed one is not something it can decode. The atlases it adds
  // are then compressed with the rest.
  final baked = impostor
      ? await bakeImpostors(
          fitted,
          cell: impostorCell,
          report: (message) => say('impostor: $message'),
        )
      : fitted;

  final encodedDocument = await encodeDocumentTextures(
    baked,
    textures,
    mips: mips,
    report: (message) => say('texture: $message'),
  );

  final encoded = F3dWriter(encodedDocument).write();

  // Re-read what was just written and check it against the source — the
  // same double-check `convert_asset.dart` always made, moved rather than
  // relaxed: a converter that silently drops a surface produces a file that
  // looks fine until somebody renders it.
  final roundTrip = F3dDocument.parse(encoded);
  final problems = compareModelDocuments(encodedDocument, roundTrip);
  if (problems.isNotEmpty) throw F3dRoundTripException(problems);
  return F3dConversion(document: encodedDocument, bytes: encoded);
}

/// The model file at [path] decoded as [convertOne] decodes it: [decoders]
/// first, then the built-in reader for its suffix, sibling files read
/// relative to it and only inside [root] (see [fileUriResolverFor]).
///
/// [importSettings] are what the project says about the file to plugins,
/// `<pluginId>.<option>` keys, handed to the decoder that reads it as
/// [ModelLoadRequest.importSettings].
///
/// Throws [SourceFormatException] for a file no reader claims or a reference
/// outside [root], and whatever the reader throws for one it cannot read.
Future<ModelDocument> decodeModelFile(
  String path, {
  List<ModelDecoder> decoders = const <ModelDecoder>[],
  String? root,
  Map<String, Object?> importSettings = const <String, Object?>{},
}) => _decode(
  File(path).readAsBytesSync(),
  path,
  decoders,
  root: root,
  importSettings: importSettings,
);

/// [bytes] decoded the way `decodeModel` decodes them — [decoders] first,
/// then the built-in reader for the suffix — rather than through a `switch`
/// of this file's own that an application's decoder could never reach.
Future<ModelDocument> _decode(
  Uint8List bytes,
  String path,
  List<ModelDecoder> decoders, {
  String? root,
  Map<String, Object?> importSettings = const <String, Object?>{},
}) {
  if (!_recognised(path, decoders)) {
    if (isF3dFile(bytes)) {
      throw const SourceFormatException('That is already a .f3d file.');
    }
    throw SourceFormatException('Unrecognised extension: $path');
  }
  return decodeModelBytes(
    ModelLoadRequest(
      source: _PathSource(path),
      layout: VertexLayout.standard,
      decoders: decoders,
      importSettings: importSettings,
    ),
    bytes,
    fileUriResolverFor(path, root: root),
  );
}

/// A model named by its path, for the request [_decode] builds. Nothing reads
/// through it — [convertOne] has the bytes already — but a decoder is chosen
/// by the file name a source carries.
final class _PathSource extends AssetSource {
  const _PathSource(this.path);

  final String path;

  @override
  String get key => 'file:$path';

  @override
  Future<Uint8List> read(AssetRead request) => File(path).readAsBytes();

  @override
  AssetUriResolver get resolveUri => fileUriResolverFor(path);
}

/// Reads sibling files relative to the model, the way the decoders expect.
///
/// **Only inside [root]**, the model's own directory when null: a URI that
/// climbs out with `..` or names an absolute path throws
/// [SourceFormatException] instead of being read, so a document cannot put
/// a file from elsewhere on the disk into what it converts to.
AssetUriResolver fileUriResolverFor(String modelPath, {String? root}) {
  final directory = File(modelPath).parent.path;
  final inside = root ?? directory;
  return (request) async {
    final uri = request.uri;
    if (uri.startsWith('data:')) return decodeDataUri(uri);
    final reference = Uri.decodeComponent(uri);
    final path = resolveInside(reference, directory: directory, root: inside);
    if (path == null) {
      throw SourceFormatException(outsideMessage(reference, inside));
    }
    final file = File(path);
    if (!file.existsSync()) {
      throw FileSystemException('Referenced file not found', file.path);
    }
    return file.readAsBytes();
  };
}

String _bytes(int count) {
  if (count < 1024) return '$count B';
  if (count < 1024 * 1024) return '${(count / 1024).toStringAsFixed(1)} KB';
  return '${(count / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Whether [a] and [b] hold equal elements in the same order.
bool _sameList<T>(Iterable<T>? a, Iterable<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  final ib = b.iterator;
  for (final x in a) {
    ib.moveNext();
    if (x != ib.current) return false;
  }
  return true;
}
