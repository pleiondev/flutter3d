/// `ap-05`: the hook itself — `buildAssets(input, output)`, the function a
/// project's own `hook/build.dart` calls (written there by `ap-10`).
///
/// **Planning and executing stay two different questions.** [AssetLayout]
/// (`ap-04`) already answers "what to convert and where" with no Flutter
/// object in sight; this file answers "did it change, and does converting
/// it again matter" — a content hash, not a modification time, because a
/// file touched but not changed (a checkout, a rebase, an editor that
/// rewrites on every save) must not look like a source that moved.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:hooks/hooks.dart';

import 'build_steps.dart';
import 'convert.dart';
import 'device_classes.dart';
import 'layout.dart';
import 'pipeline_version.dart';
import 'plugin_discovery.dart';
import 'shader_build.dart' show ShaderBuildTarget;
import 'user_defines.dart';

/// What one call to [runAssetBuild] did, for a hook's own log line and for
/// a test to assert against without parsing stdout.
final class AssetBuildReport {
  /// The report of one run: what it [converted], what it [skipped], and the
  /// [dependencies] it declares.
  const AssetBuildReport({
    required this.converted,
    required this.skipped,
    required this.dependencies,
    this.sizes = const <AssetSize>[],
  });

  /// Source paths this run actually decoded and wrote — cache miss, new
  /// file, or a stamp that moved.
  final List<String> converted;

  /// Source paths this run left alone because the cache already agreed.
  final List<String> skipped;

  /// Every planned source, converted or not — what a hook declares to
  /// [HookOutputBuilder.dependencies] so the *next* invocation is asked for
  /// at all when one of them changes.
  final List<String> dependencies;

  /// What every file this build carries weighs, and what took the bytes
  /// inside it: one [AssetSize] per written model, converted this run or
  /// left alone by the cache, since both ship. Largest first.
  ///
  /// **What a size budget reads.** A bundle that grew by four megabytes
  /// says nothing about why; this says it was the textures of one model, or
  /// the levels of detail of another, without opening the files.
  final List<AssetSize> sizes;

  /// The bytes of every file in [sizes].
  int get totalBytes => sizes.fold(0, (sum, size) => sum + size.bytes);

  /// The bytes of [sizes] by what they hold, summed over every file:
  /// `geometry`, `textures`, `animation` and `other`, each key always there.
  Map<String, int> get bytesByKind => <String, int>{
    for (final kind in AssetSize.kinds)
      kind: sizes.fold(0, (sum, size) => sum + size.byKind[kind]!),
  };

  /// The texture bytes of [sizes] by the family they were written in, by
  /// the family's name, since 1.0.0-rc.3: what a size budget reads to see
  /// whether a phone build shipped BC it cannot sample. A file whose family
  /// the build did not say is counted under `unknown`.
  Map<String, int> get textureBytesByFamily {
    final byFamily = <String, int>{};
    for (final size in sizes) {
      if (size.textures == 0) continue;
      final name = size.textureFamily?.name ?? 'unknown';
      byFamily[name] = (byFamily[name] ?? 0) + size.textures;
    }
    return byFamily;
  }

  /// The report as JSON, since 1.0.0-rc.3: the totals, the bytes by kind
  /// and by texture family, and every file's [AssetSize.toJson], largest
  /// first. What the build writes beside its cache as
  /// [assetSizesFileName] for a size check to read.
  Map<String, Object?> toJson() => <String, Object?>{
    'totalBytes': totalBytes,
    'bytesByKind': bytesByKind,
    'textureBytesByFamily': textureBytesByFamily,
    'files': <Map<String, Object?>>[for (final size in sizes) size.toJson()],
  };

  /// The rows a log or a reviewer reads: one per file, largest first, with
  /// its parts, then the total. Empty when the build wrote no models.
  String toTable() {
    if (sizes.isEmpty) return '';
    final rows = <String>[
      '| file | bytes | geometry | textures | animation | other |',
      '| --- | ---: | ---: | ---: | ---: | ---: |',
      for (final size in sizes)
        // One element, wrapped to the line.
        // ignore: no_adjacent_strings_in_list
        '| ${size.path.split('/').last} | ${size.bytes} | ${size.geometry} | '
            '${size.textures}${size._familySuffix} | ${size.animation} | '
            '${size.other} |',
      // One element, wrapped to the line.
      // ignore: no_adjacent_strings_in_list
      '| all | $totalBytes | ${bytesByKind['geometry']} | '
          '${bytesByKind['textures']} | ${bytesByKind['animation']} | '
          '${bytesByKind['other']} |',
    ];
    return rows.join('\n');
  }
}

/// The name of the file the asset build writes beside its cache in
/// `flutter3d_generated/`: [AssetBuildReport.toJson] of the last build. A
/// dot file, as the cache is, so it is not bundled with the application.
const String assetSizesFileName = '.flutter3d_sizes.json';

/// What one file a build writes weighs, split by what holds the bytes.
///
/// For an `.f3d`, [geometry] is its vertices, indices and morph targets,
/// [textures] its encoded images, [animation] its keyframes, and [other]
/// the rest: the directory, the record tables, names and metadata. The
/// four add up to [bytes]. A file this cannot read is all [other].
final class AssetSize {
  /// A file of [bytes] at [path], built from [source], split as given.
  const AssetSize({
    required this.path,
    required this.source,
    required this.bytes,
    this.geometry = 0,
    this.textures = 0,
    this.animation = 0,
    this.textureFamily,
  });

  /// [bytes], the contents of the file at [path] built from [source], split
  /// by reading its `.f3d` directory: no image is decoded and no mesh is
  /// built, so measuring a bundle costs a read of each file's tables.
  factory AssetSize.ofF3d({
    required String path,
    required String source,
    required Uint8List bytes,
    TextureFamily? textureFamily,
  }) {
    final split = _splitF3d(bytes);
    return AssetSize(
      path: path,
      source: source,
      bytes: bytes.length,
      geometry: split?.$1 ?? 0,
      textures: split?.$2 ?? 0,
      animation: split?.$3 ?? 0,
      textureFamily: textureFamily,
    );
  }

  /// The names [byKind] and [toJson] use, in order.
  ///
  /// **An open list: a later version appends.** A kind it adds (audio,
  /// shaders) takes its bytes out of [other] and shows under its own name,
  /// with a field to match; a reader that walks this list and [byKind]
  /// rather than the four fields keeps up without a change, and every
  /// part still adds up to [bytes].
  static const List<String> kinds = <String>[
    'geometry',
    'textures',
    'animation',
    'other',
  ];

  /// The written file.
  final String path;

  /// The source file it was built from.
  final String source;

  /// The file's size.
  final int bytes;

  /// Vertices, indices and morph targets.
  final int geometry;

  /// Encoded images.
  final int textures;

  /// Keyframe times and values.
  final int animation;

  /// The compression family [textures] were written in — the build's own,
  /// or the matching rule's `textures:` — since 1.0.0-rc.3; null where the
  /// build did not say. The family asked for: an image a family's encoder
  /// leaves as it arrived (ASTC and ETC2 with alpha) is counted here too.
  final TextureFamily? textureFamily;

  /// What is left of [bytes]: tables, names, metadata.
  int get other => bytes - geometry - textures - animation;

  /// The four parts under the names of [kinds].
  Map<String, int> get byKind => <String, int>{
    'geometry': geometry,
    'textures': textures,
    'animation': animation,
    'other': other,
  };

  /// The file as JSON: its `path`, `source`, `bytes`, the four parts and,
  /// where the build said, the `textureFamily` by name.
  Map<String, Object?> toJson() => <String, Object?>{
    'path': path,
    'source': source,
    'bytes': bytes,
    ...byKind,
    if (textureFamily case final family?) 'textureFamily': family.name,
  };

  @override
  String toString() =>
      '$path: ${_readableBytes(bytes)} ('
      '${[for (final MapEntry(:key, :value) in byKind.entries)
        if (value > 0) '$key ${_readableBytes(value)}${key == 'textures' ? _familySuffix : ''}'].join(', ')})';

  String get _familySuffix => switch (textureFamily) {
    final family? => ' ${family.name}',
    null => '',
  };
}

/// [bytes] as a person reads them: `812 B`, `4.2 KB`, `3.1 MB`.
String _readableBytes(int bytes) => switch (bytes) {
  < 1024 => '$bytes B',
  < 1024 * 1024 => '${(bytes / 1024).toStringAsFixed(1)} KB',
  _ => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB',
};

/// The geometry, texture and animation bytes of an `.f3d`, read from its
/// directory and the three tables that point into the blob; null when the
/// bytes are not an `.f3d` this build can walk. Every range is clamped to
/// the file, so a damaged table under-counts rather than over-counts.
(int, int, int)? _splitF3d(Uint8List bytes) {
  if (bytes.length < f3dHeaderBytes) return null;
  final data = ByteData.sublistView(bytes);
  int u32(int at) =>
      at + 4 <= bytes.length ? data.getUint32(at, Endian.little) : 0;
  if (u32(0) != f3dMagic) return null;
  final sectionCount = u32(8);
  final entryBytes = switch (u32(12)) {
    0 => f3dSectionEntryBytes,
    final given => given,
  };
  if (entryBytes < f3dSectionEntryBytes) return null;
  final sections = <int, (int, int, int)>{
    for (var i = 0; i < sectionCount; i++)
      if (f3dHeaderBytes + (i + 1) * entryBytes <= bytes.length)
        u32(f3dHeaderBytes + i * entryBytes): (
          u32(f3dHeaderBytes + i * entryBytes + 4),
          u32(f3dHeaderBytes + i * entryBytes + 8),
          u32(f3dHeaderBytes + i * entryBytes + 12),
        ),
  };
  final limit = bytes.length;

  /// Sums [measure] over the records of section [kind], each [record] bytes
  /// or the section's own stride when it says a longer one.
  int sum(int kind, int record, int Function(int at) measure) {
    final section = sections[kind];
    if (section == null) return 0;
    final (offset, length, count) = section;
    if (count == 0) return 0;
    final stride = length ~/ count < record ? record : length ~/ count;
    var total = 0;
    for (var i = 0; i < count; i++) {
      final at = offset + i * stride;
      if (at + record > offset + length || at + record > limit) break;
      total += measure(at);
    }
    return total > limit ? limit : total;
  }

  final geometry =
      sum(
        F3dSection.meshes,
        F3dRecord.mesh,
        (at) => u32(at + 8) + u32(at + 16),
      ) +
      sum(F3dSection.morphTargets, F3dRecord.morphTarget, (at) {
        final flags = u32(at + 28);
        final streams =
            1 +
            ((flags & F3dMorphFlags.hasNormals) != 0 ? 1 : 0) +
            ((flags & F3dMorphFlags.hasTangents) != 0 ? 1 : 0);
        return u32(at + 12) * 3 * 4 * streams;
      });
  final textures = sum(F3dSection.images, F3dRecord.image, (at) => u32(at + 4));
  int keys(int at) => (u32(at + 20) + u32(at + 28)) * 4;
  final animation =
      sum(F3dSection.tracks, F3dRecord.track, keys) +
      sum(F3dSection.pointerTracks, F3dRecord.pointerTrack, keys);
  final counted = geometry + textures + animation;
  // A table that claims more than the file holds is a damaged file, not a
  // reason to report a negative rest.
  if (counted > limit) return (0, 0, 0);
  return (geometry, textures, animation);
}

/// The cache entry for one source file — content hash plus both version
/// stamps, so either one moving is treated exactly like the content moving.
final class _CacheEntry {
  const _CacheEntry({
    required this.hash,
    required this.formatVersion,
    required this.pipelineVersion,
    required this.textures,
    required this.lods,
  });

  factory _CacheEntry.fromJson(Map<String, Object?> json) => _CacheEntry(
    hash: json['hash']! as String,
    formatVersion: json['formatVersion']! as int,
    pipelineVersion: json['pipelineVersion']! as int,
    textures: json['textures'] as String? ?? '(unrecorded)',
    lods: json['lods'] as String? ?? '',
  );
  final String hash;
  final int formatVersion;

  final int pipelineVersion;

  /// Which compression family the cached output was written with — `gfx-69n`.
  ///
  /// The source bytes and the pipeline version say nothing about it, so a build
  /// that changed family would otherwise find every file "unchanged" and ship
  /// the previous family's textures. Defaulted when absent so a cache written
  /// before this field is read rather than thrown away — it then mismatches
  /// once, which is the right amount of rebuilding.
  final String textures;

  /// Which level-of-detail ratios the manifest asked for — `C5` — whether an
  /// impostor ends them — `C4` — and above how many triangles a mesh is split
  /// — `C9`. A rule that gains or changes either
  /// changes nothing about the source's bytes, so without this the old file
  /// would stand.
  final String lods;

  Map<String, Object?> toJson() => <String, Object?>{
    'hash': hash,
    'formatVersion': formatVersion,
    'pipelineVersion': pipelineVersion,
    'textures': textures,
    'lods': lods,
  };

  bool matches(_CacheEntry other) =>
      hash == other.hash &&
      formatVersion == other.formatVersion &&
      pipelineVersion == other.pipelineVersion &&
      textures == other.textures &&
      lods == other.lods;
}

/// One file a planned source becomes: the single `.f3d`, or one class's.
final class _Target {
  const _Target({
    required this.key,
    required this.destination,
    required this.lods,
    required this.impostor,
    required this.stamp,
    this.impostorCell = 64,
    this.maxTextureSide,
  });

  /// The cache key: the source path, plus `#class` for a class's file.
  final String key;
  final String destination;
  final List<double> lods;
  final bool impostor;
  final int impostorCell;
  final int? maxTextureSide;

  /// The class budget's own stamp, appended to the cache entry's `lods`;
  /// empty for the single file, whose entry is spelled as it always was.
  final String stamp;
}

String _cachePath(AssetLayout layout) =>
    '${layout.generatedDir.path}/.flutter3d_cache.json';

/// The asset cache's envelope: `format` and the layout of its entries.
///
/// **A cache, so a mismatch is a rebuild, not a refusal.** A cache written
/// by another layout — the bare map before 1.0, or a later build's — reads
/// as empty, and everything converts again once. That is the conservative
/// answer for a stamp, and why the layout is matched exactly here, which a
/// file a person keeps would never be.
const String _cacheFormat = 'f3d.assetCache';
const int _cacheLayout = 1;

Map<String, _CacheEntry> _readCache(String path) {
  final file = File(path);
  if (!file.existsSync()) return const <String, _CacheEntry>{};
  try {
    return switch (jsonDecode(file.readAsStringSync())) {
      {
        'format': _cacheFormat,
        'version': _cacheLayout,
        'entries': final Map<String, Object?> entries,
      } =>
        <String, _CacheEntry>{
          for (final entry in entries.entries)
            entry.key: _CacheEntry.fromJson(
              entry.value! as Map<String, Object?>,
            ),
        },
      _ => const <String, _CacheEntry>{},
    };
  } on FormatException {
    // A cache nobody can read is a cache that has nothing in it — the
    // conservative failure, since it converts everything rather than
    // trusting a stamp it cannot make sense of.
    return const <String, _CacheEntry>{};
  } on TypeError {
    return const <String, _CacheEntry>{};
  }
}

void _writeCache(String path, Map<String, _CacheEntry> cache) {
  final file = File(path)..parent.createSync(recursive: true);
  file.writeAsStringSync(
    jsonEncode(<String, Object?>{
      'format': _cacheFormat,
      'version': _cacheLayout,
      'requires': const <String>[],
      'generator': 'flutter3d',
      'entries': <String, Object?>{
        for (final entry in cache.entries) entry.key: entry.value.toJson(),
      },
    }),
  );
}

/// Runs the whole pipeline once against [projectRoot]: plans with
/// [AssetLayout], converts what the cache says changed, skips what it
/// says did not, and reports both.
///
/// Kept apart from [buildAssets] so a test can call it against a plain
/// [Directory] rather than a [BuildInput] — the object a real `hook/
/// build.dart` invocation hands over, and the one thing here neither
/// `AssetLayout` nor a unit test needs to construct.
///
/// [deviceClasses] are the classes this build carries (`N7`), of those the
/// manifest's `classes:` names; null carries every one it names. A manifest
/// that names none writes the single `.f3d` whatever this says, and so does
/// one that leaves out a class this build carries: the loader falls back to
/// the single file for a class with none of its own, so that class needs it.
///
/// [decoders] are a project's own readers, a plugin's among them: a source
/// one of them claims by name is planned and converted, and the decoder that
/// reads a source is handed the `<pluginId>.<option>` keys of the rule that
/// matched it ([ModelDecodeContext.settingsOf]). A change to those keys
/// converts the file again.
Future<AssetBuildReport> runAssetBuild(
  Directory projectRoot, {
  IOSink? log,
  TextureFamily textures = TextureFamily.auto,
  List<DeviceClass>? deviceClasses,
  List<ModelDecoder> decoders = const <ModelDecoder>[],
}) async {
  final layout = AssetLayout(projectRoot: projectRoot);
  final plan = layout.plan(decoders: decoders);
  final cachePath = _cachePath(layout);
  final previous = _readCache(cachePath);
  final next = <String, _CacheEntry>{};

  final converted = <String>[];
  final skipped = <String>[];
  // Every file this build carries and the source it came from, converted or
  // not: the size report weighs what ships, not what this run touched.
  final carried = <(String, String, TextureFamily)>[];
  final sink = log ?? stdout;

  final classes = layout.manifest.classes;
  final building = <DeviceClassBudget>[
    for (final budget in classes)
      if (deviceClasses == null || deviceClasses.contains(budget.deviceClass))
        budget,
  ];
  // A class this build carries that the manifest names no budget for — a
  // web build of `classes: [phone, desktop]` — reads the single file, so it
  // is written beside the class files rather than leaving that class nothing.
  final single =
      classes.isEmpty ||
      (deviceClasses ?? const <DeviceClass>[]).any(
        (c) => !building.any((b) => b.deviceClass == c),
      );

  for (final job in plan) {
    final bytes = File(job.source).readAsBytesSync();
    final hash = sha256.convert(bytes).toString();
    final ruleLods = job.rule?.lods ?? const <double>[];
    final ruleImpostor = job.rule?.impostor ?? false;
    final chunks = job.rule?.chunks;
    // A rule's `textures:` overrides the build's family for the files it
    // matches; `auto` in a rule is the build's own.
    final family = switch (job.rule?.textures) {
      null || TextureFamily.auto => textures,
      final named => named,
    };
    // What the rule says to plugins, for whichever decoder reads the file;
    // stamped only where a project's decoders could read it, so a build
    // without any keeps the cache entries it always wrote.
    final settings = job.rule?.settings ?? const <String, Object?>{};
    final settingsStamp = decoders.isEmpty || settings.isEmpty
        ? ''
        : ' settings ${jsonEncode(settings)}';

    // **What a build carries is exactly what it wrote.** The generated
    // directory is bundled whole, so a file a previous build left for another
    // class — a phone's model after a web build, or the single `.f3d` from
    // before the project named classes — would ship with this one.
    if (classes.isNotEmpty) {
      for (final stale in <String>[
        if (!single) job.destination,
        for (final c in DeviceClass.values)
          if (!building.any((b) => b.deviceClass == c))
            deviceClassDestination(job.destination, c),
      ]) {
        final file = File(stale);
        if (file.existsSync()) file.deleteSync();
      }
    }

    // One target per class, and the one file a project without classes has
    // always had when [single] says so — with the cache key and stamp it
    // always had, so turning this feature off is not a rebuild.
    final targets = <_Target>[
      if (single)
        _Target(
          key: job.source,
          destination: job.destination,
          lods: ruleLods,
          impostor: ruleImpostor,
          stamp: '',
        ),
      for (final budget in building)
        _Target(
          key: '${job.source}#${budget.deviceClass.name}',
          destination: deviceClassDestination(
            job.destination,
            budget.deviceClass,
          ),
          lods: budget.lods ?? ruleLods,
          impostor: budget.impostor ?? ruleImpostor,
          impostorCell: budget.impostorCell,
          maxTextureSide: budget.textures.maxSide,
          stamp: ' ${budget.stamp}',
        ),
    ];

    var anyConverted = false;
    var allSkipped = true;
    for (final target in targets) {
      final entry = _CacheEntry(
        hash: hash,
        formatVersion: f3dVersion,
        pipelineVersion: assetPipelineVersion,
        textures: family.name,
        lods:
            '${target.lods.join(',')}${target.impostor ? ' impostor' : ''}'
            '${chunks == null ? '' : ' chunks $chunks'}${target.stamp}'
            '$settingsStamp',
      );
      next[target.key] = entry;

      final unchanged = previous[target.key]?.matches(entry) ?? false;
      if (unchanged && File(target.destination).existsSync()) continue;
      allSkipped = false;

      final ok = await convertOne(
        job.source,
        target.destination,
        sink,
        sink,
        textures: family,
        lods: target.lods,
        impostor: target.impostor,
        chunks: chunks,
        impostorCell: target.impostorCell,
        maxTextureSide: target.maxTextureSide,
        decoders: decoders,
        importSettings: settings,
      );
      if (ok) anyConverted = true;
    }
    if (anyConverted) converted.add(job.source);
    if (allSkipped) skipped.add(job.source);
    for (final target in targets) {
      carried.add((target.destination, job.source, family));
    }
  }

  _writeCache(cachePath, next);
  sink.writeln(
    'flutter3d_build: ${converted.length} converted, ${skipped.length} '
    'unchanged',
  );
  final sizes = <AssetSize>[
    for (final (path, source, family) in carried)
      if (File(path) case final file when file.existsSync())
        AssetSize.ofF3d(
          path: path,
          source: source,
          bytes: file.readAsBytesSync(),
          textureFamily: family,
        ),
  ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  final report = AssetBuildReport(
    converted: converted,
    skipped: skipped,
    dependencies: <String>[for (final job in plan) job.source],
    sizes: sizes,
  );
  File('${layout.generatedDir.path}/$assetSizesFileName')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(report.toJson()));
  if (sizes.isNotEmpty) {
    sink.writeln(report.toTable());
    sink.writeln(
      'flutter3d_build: ${_readableBytes(report.totalBytes)} of models ('
      '${[for (final MapEntry(:key, :value) in report.bytesByKind.entries)
        if (value > 0) '$key ${_readableBytes(value)}'].join(', ')}); largest ${sizes.first}',
    );
  }
  return report;
}

/// The compression family the platform being built for guarantees —
/// `gfx-69n`, and `ap-09`'s own table.
///
/// **Not a guess about a device.** A block format is guaranteed by the
/// platform: every desktop GPU samples BC, and ETC2 is required by OpenGL ES
/// 3.0 and by Metal on every iOS device this engine runs on. Getting it wrong
/// is not a worse picture — `uploadTexture` refuses a format the device does
/// not sample and says so by name, and the material draws untextured — which
/// is exactly why this reads the target rather than picking a default.
///
/// **The web gets nothing**, and that is the one target where a guess would be
/// a guess: a browser is whatever machine it is running on, and `ap-09`'s
/// answer there is to ship both sets and choose at load time from the
/// context's extensions. Until that exists, a web build carries what it
/// carried.
///
/// Null is a build that names no target, and takes [TextureFamily.auto]:
/// `HookConfig.code` throws without a code configuration, `buildCodeAssets` is
/// the guard that says so, and a build that cannot see its target must not
/// invent one.
///
/// **A function over an `OS` rather than over a `BuildInput`**, because the
/// input cannot be built with a code configuration outside `code_assets`
/// itself — `CodeAssetBuildInputBuilder`, which holds `setupCode`, is not among
/// the symbols that library exports. This table is the part that can be got
/// wrong, so this is the part that is tested; the guard beside it is one read
/// of a documented flag.
TextureFamily familyForTargetOS(OS? targetOS) => switch (targetOS) {
  OS.macOS || OS.windows || OS.linux => TextureFamily.bc,
  OS.android || OS.iOS => TextureFamily.etc2,
  _ => TextureFamily.auto,
};

/// Says on stderr, where the build's log keeps it, each key under
/// `hooks: user_defines: <package>:` this build does not read. The defines
/// are read from the project's pubspec, or from the workspace's above it
/// when the project is a workspace member.
void _warnUnreadUserDefines(Directory projectRoot, String package) {
  for (Directory? at = projectRoot; at != null;) {
    final pubspec = File('${at.path}/pubspec.yaml');
    final text = pubspec.existsSync() ? pubspec.readAsStringSync() : '';
    unknownUserDefineWarnings(text, package: package).forEach(stderr.writeln);
    if (!RegExp(r'^resolution:\s*workspace', multiLine: true).hasMatch(text)) {
      return;
    }
    final parent = at.parent;
    at = parent.path == at.path ? null : parent;
  }
}

TextureFamily _familyForTarget(BuildInput input) => familyForTargetOS(
  input.config.buildCodeAssets ? input.config.code.targetOS : null,
);

/// `hook/build.dart`'s own body — what `ap-10` writes into a consumer's
/// project is a `main` that hands `arguments` and this function straight to
/// `package:hooks`' own `build()`.
///
/// ```dart
/// // The build runs these from dev_dependencies; nothing here ships.
/// // ignore_for_file: depend_on_referenced_packages
/// import 'package:flutter3d_build/flutter3d_build.dart';
/// import 'package:hooks/hooks.dart';
///
/// void main(List<String> arguments) async {
///   await build(arguments, buildAssets);
/// }
/// ```
///
/// The engine's three [BuildStep]s and nothing else: [buildAssetsWith] with
/// no steps of the project's own.
Future<void> buildAssets(BuildInput input, BuildOutputBuilder output) =>
    buildAssetsWith(const <BuildStep>[])(input, output);

/// The hook's body with a project's own [steps] beside the engine's —
/// importers, bakers, generated files — ordered by their `after` and
/// `before` against `models`, `materials` and `plugins`. See [BuildStep].
///
/// ```dart
/// void main(List<String> arguments) async {
///   await build(arguments, buildAssetsWith(<BuildStep>[WindBaker()]));
/// }
/// ```
///
/// Every step's inputs are declared to the hook, so an edit to any of them
/// runs the build again. A step that throws fails the build with a
/// [BuildError] naming it.
///
/// [decoders] are the project's own model readers, a plugin's among them,
/// which the `models` step converts with ([runAssetBuild]): each is handed
/// the `<pluginId>.<option>` keys of the manifest rule that matched its
/// file, and reads its own with [ModelDecodeContext.settingsOf].
///
/// ```dart
/// await build(arguments, buildAssetsWith(const [], decoders: [PlyDecoder()]));
/// ```
Future<void> Function(BuildInput input, BuildOutputBuilder output)
buildAssetsWith(
  Iterable<BuildStep> steps, {
  List<ModelDecoder> decoders = const <ModelDecoder>[],
}) {
  final given = List<BuildStep>.unmodifiable(steps);
  final readers = List<ModelDecoder>.unmodifiable(decoders);
  // Checked now, when the hook is written, rather than on the first build.
  buildStepOrder(given);
  return (BuildInput input, BuildOutputBuilder output) =>
      _buildAssets(input, output, given, readers);
}

Future<void> _buildAssets(
  BuildInput input,
  BuildOutputBuilder output,
  List<BuildStep> steps,
  List<ModelDecoder> decoders,
) async {
  // `packageRoot` is a directory `Uri` — its own path ends in `/`, and
  // `Directory.fromUri(...).path` keeps that trailing slash rather than
  // dropping it the way a hand-typed directory path never would. Every path
  // this hook builds from it (the cache file, a logged conversion line, a
  // declared dependency) would otherwise carry a doubled slash — harmless
  // to the OS, but not to a string comparison, and not to the cache's own
  // keys staying the same string across two different callers of this same
  // function. Found by a real end-to-end test, not by reading the API.
  final root = Directory.fromUri(input.packageRoot).path;
  final projectRoot = Directory(
    root.endsWith('/') ? root.substring(0, root.length - 1) : root,
  );

  // **Which family — `gfx-69n`.** A project's own word first: `textures: bc`
  // (or `etc2`, or `none`) under this package's key in its
  // `hook_user_defines`, which is also how `--textures` finally reaches the
  // application path. Failing that, the platform being built for.
  // A value that is not one of the choices fails the build naming them; a
  // key this does not read is a warning (`user_defines.dart`).
  _warnUnreadUserDefines(projectRoot, input.packageName);
  final TextureFamily? requested;
  final List<DeviceClass>? requestedClasses;
  final bool impellerCompute;
  try {
    requested = texturesDefine(input.userDefines['textures']);
    requestedClasses = deviceClassesDefine(input.userDefines['deviceClasses']);
    impellerCompute = impellerComputeDefine(
      input.userDefines['impellerCompute'],
    );
  } on FormatException catch (error, stackTrace) {
    Error.throwWithStackTrace(BuildError(message: error.message), stackTrace);
  }
  final textures = requested ?? _familyForTarget(input);

  // **Which device classes — `N7`.** Only matters to a manifest that names
  // some. A project's own `deviceClasses: [web]` user define first, for a
  // build the target cannot tell apart; failing that, the target: a native
  // build carries the phone and desktop files, a web build the web's alone.
  final deviceClasses =
      requestedClasses ??
      deviceClassesForTargetOS(
        input.config.buildCodeAssets ? input.config.code.targetOS : null,
      );

  // **The steps — models, then materials, then plugins, then the project's
  // own.** Materials (P8) come after the models and in the same hook, because
  // they land in the same directory the project already bundles; one that
  // does not compile fails the build here, naming its file and line, rather
  // than a draw at run time. The plugin list (`lib/plugins.g.dart`) is
  // written before the Dart is compiled, so a plugin dependency added since
  // the last build is in this one; the package graph and every pubspec read
  // are declared below, so adding or removing one reruns the hook.
  // **The shaders — D15.** Every stage when the project asks for every one
  // (`fullShaders: true` among this package's user defines, what
  // `--full-shaders` sets); the native target's section for a native build,
  // both sections when the build names no target.
  final fullShaders = input.userDefines['fullShaders'] == true;
  final shaderTarget = input.config.buildCodeAssets
      ? ShaderBuildTarget.native
      : ShaderBuildTarget.any;

  // **Compute on Impeller — 1.0.0-rc.4.** `impellerCompute: true` compiles
  // the engine's compute stages into the project's bundle, as
  // flutter3d_impeller's own hook does into the bundle it ships, but only
  // where the SDK's flutter_gpu has the compute pass (Flutter beta from
  // 3.51); elsewhere the log says why and the bundle is built without them.
  final BuildStepsReport report;
  try {
    report = await runBuildSteps(
      projectRoot,
      steps: steps,
      textures: textures,
      deviceClasses: deviceClasses,
      fullShaders: fullShaders,
      impellerCompute: impellerCompute,
      shaderTarget: shaderTarget,
      decoders: decoders,
    );
  } on MaterialBuildException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      BuildError(message: error.toString()),
      stackTrace,
    );
  } on PluginDiscoveryException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      BuildError(message: error.toString()),
      stackTrace,
    );
  } on BuildStepException catch (error, stackTrace) {
    Error.throwWithStackTrace(BuildError(message: error.message), stackTrace);
  }

  for (final source in report.dependencies) {
    output.dependencies.add(Uri.file(source));
  }
}
