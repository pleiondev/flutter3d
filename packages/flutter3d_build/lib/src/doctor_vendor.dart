/// `flutter3d doctor vendor <reference>`: a model on the hub copied into
/// the project, and the code that named it rewritten to read the copy.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_hub/flutter3d_hub.dart';

import 'cli_contract.dart';

/// What [vendorHubModel] did.
final class VendorResult {
  /// A model vendored as [file].
  const VendorResult({
    required this.pinned,
    required this.file,
    required this.generated,
    required this.bytes,
    required this.license,
    required this.rewritten,
    required this.notes,
    this.author,
    this.name,
  });

  /// The reference with the file's checksum: what was copied, exactly.
  final HubReference pinned;

  /// Where the model was copied, relative to the project:
  /// `assets_src/hub/<uuid>-<n>.<format>`.
  final String file;

  /// Where the build hook converts [file] to, and what a
  /// `BundleAssetSource` reads: `flutter3d_generated/hub/<uuid>-<n>.f3d`.
  final String generated;

  /// The file's size.
  final int bytes;

  /// The licence the model was published under.
  final String license;

  /// Who made it, when the hub says.
  final String? author;

  /// Its name on the hub, when it has one.
  final String? name;

  /// The files rewritten, relative to the project, with how many references
  /// each had.
  final Map<String, int> rewritten;

  /// What is left for the person to do, a sentence each.
  final List<String> notes;

  /// The result as `--json` prints it.
  Map<String, Object?> toJson() => <String, Object?>{
    'reference': pinned.withoutChecksum.toString(),
    'pinned': pinned.toString(),
    'file': file,
    'generated': generated,
    'bytes': bytes,
    'license': license,
    'author': ?author,
    'name': ?name,
    'rewritten': <Object?>[
      for (final MapEntry(:key, :value) in rewritten.entries)
        <String, Object?>{'file': key, 'references': value},
    ],
    'notes': notes,
  };
}

/// Copies the model [reference] names into [project]'s `assets_src/hub/`,
/// through [client] (`HubClient.shared` by default), and rewrites what
/// named it under `lib/`, `test/` and `assets/`.
///
/// **Under `assets_src/`, so the build hook converts it** like every other
/// source: a `hub:<reference>` path becomes the source's path, which
/// `Model3D` and a level read as they read any other, and a
/// `HubAssetSource(HubReference.parse('<reference>'))` becomes a
/// `BundleAssetSource` of the converted file. Every spelling of the same
/// model and version is rewritten, with a checksum or without; another
/// version is another model and is left alone. The licence, the author and
/// the pinned reference go into `assets_src/hub/ATTRIBUTION.md`.
///
/// The file is hashed as every hub fetch is, so a tampered one is refused
/// with `HubRefusal.hashMismatch` before anything is written. [dryRun]
/// writes nothing and reports what it would have rewritten.
Future<VendorResult> vendorHubModel(
  HubReference reference, {
  required Directory project,
  HubClient? client,
  bool dryRun = false,
}) async {
  final hub = client ?? HubClient.shared;
  final model = await hub.resolve(reference);
  final bytes = await hub.fetch(reference);
  final base = '${reference.uuid}-${reference.version}';
  final file = 'assets_src/hub/$base.${model.format}';
  final generated = 'flutter3d_generated/hub/$base.f3d';

  // `<uuid>@<n>`, with any checksum or none.
  final spelled =
      '${RegExp.escape('${reference.uuid}@${reference.version}')}'
      '(?:#sha256=[0-9a-f]{64})?';
  final source = RegExp(
    r'HubAssetSource\(\s*HubReference\.parse\(\s*'
    "(['\"])$spelled\\1"
    r'\s*\)\s*(?:,\s*cache:\s*[\w.]+\s*)?,?\s*\)',
  );
  final path = RegExp("(['\"])hub:$spelled\\1");

  final rewritten = <String, int>{};
  for (final directory in const <String>['lib', 'test', 'assets']) {
    final root = Directory('${project.path}/$directory');
    if (!root.existsSync()) continue;
    final files =
        root
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart') || f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final candidate in files) {
      final text = candidate.readAsStringSync();
      final count =
          source.allMatches(text).length + path.allMatches(text).length;
      if (count == 0) continue;
      rewritten[candidate.path.substring(project.path.length + 1)] = count;
      if (dryRun) continue;
      candidate.writeAsStringSync(
        text
            .replaceAllMapped(
              source,
              (m) => "BundleAssetSource(${m[1]}$generated${m[1]})",
            )
            .replaceAllMapped(path, (m) => '${m[1]}$file${m[1]}'),
      );
    }
  }

  final unhooked =
      'No build hook converts assets_src/: run `flutter3d init`, or nothing '
      'reads $file.';
  const undeclared =
      'Add `- flutter3d_generated/hub/` under `flutter: assets:` in '
      'pubspec.yaml, so the converted file is bundled.';
  final notes = <String>[
    if (!_hooked(project)) unhooked,
    if (!_declares(project, 'flutter3d_generated/hub/')) undeclared,
  ];

  if (!dryRun) {
    File('${project.path}/$file')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    _attribute(project, file, model);
  }
  return VendorResult(
    pinned: model.pinned,
    file: file,
    generated: generated,
    bytes: bytes.length,
    license: model.license,
    author: model.author,
    name: model.name,
    rewritten: rewritten,
    notes: notes,
  );
}

/// Adds [model]'s line to `assets_src/hub/ATTRIBUTION.md`, once.
void _attribute(Directory project, String file, HubModel model) {
  final attribution = File('${project.path}/assets_src/hub/ATTRIBUTION.md');
  final existing = attribution.existsSync()
      ? attribution.readAsStringSync()
      : '# Models from the flutter3d hub\n\n'
            'Copied by `flutter3d doctor vendor`, each with the licence it '
            'was published under.\n\n';
  final name = file.substring('assets_src/hub/'.length);
  if (existing.contains('`$name`')) return;
  final who = model.author == null ? '' : ' by ${model.author}';
  attribution.writeAsStringSync(
    '$existing- `$name`: ${model.name ?? 'a model'}$who, ${model.license}; '
    'hub:${model.pinned}\n',
  );
}

bool _hooked(Directory project) {
  final hook = File('${project.path}/hook/build.dart');
  return hook.existsSync() &&
      RegExp('buildAssets').hasMatch(hook.readAsStringSync());
}

bool _declares(Directory project, String line) {
  final pubspec = File('${project.path}/pubspec.yaml');
  return pubspec.existsSync() && pubspec.readAsStringSync().contains(line);
}

/// `flutter3d doctor vendor`'s `main`, in [project] (the current directory
/// by default) through [client] (`HubClient.shared` by default).
Future<int> runDoctorVendor(
  List<String> arguments, {
  Directory? project,
  HubClient? client,
  IOSink? out,
}) async {
  final sink = out ?? stdout;
  if (arguments.contains('-h') || arguments.contains('--help')) {
    sink.writeln(doctorUsage);
    return CliExit.ok;
  }
  if (cliOptions['doctor vendor']!.unknownIn(arguments)
      case final String unknown) {
    stderr.writeln('${unknownOption(unknown)}\n\n$doctorUsage');
    return CliExit.usage;
  }
  final positional = <String>[
    for (final a in arguments)
      if (!a.startsWith('-')) a,
  ];
  if (positional.length != 1) {
    stderr.writeln('doctor vendor takes one hub reference.\n\n$doctorUsage');
    return CliExit.usage;
  }
  final text = positional.single.startsWith('hub:')
      ? positional.single.substring('hub:'.length)
      : positional.single;
  final HubReference reference;
  try {
    reference = HubReference.parse(text);
  } on HubReferenceFormatException catch (e) {
    stderr.writeln('${e.message}\n\n$doctorUsage');
    return CliExit.usage;
  }
  final VendorResult result;
  try {
    result = await vendorHubModel(
      reference,
      project: project ?? Directory.current,
      client: client,
      dryRun: arguments.contains('--dry-run'),
    );
  } on HubRefusedException catch (e) {
    stderr.writeln(e.message);
    return CliExit.failure;
  }
  if (arguments.contains('--json')) {
    sink.writeln(
      const JsonEncoder.withIndent(
        '  ',
      ).convert(cliJson('doctor vendor', result.toJson())),
    );
    return CliExit.ok;
  }
  sink
    ..writeln(
      '${arguments.contains('--dry-run') ? 'Would copy' : 'Copied'} '
      'hub:${result.pinned} to ${result.file} '
      '(${result.bytes} bytes, ${result.license}).',
    )
    ..writeln('The build hook converts it to ${result.generated}.');
  for (final MapEntry(:key, :value) in result.rewritten.entries) {
    sink.writeln('  rewrote $key ($value)');
  }
  for (final note in result.notes) {
    sink.writeln('Note: $note');
  }
  return CliExit.ok;
}
