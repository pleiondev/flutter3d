/// What of the shipped bundle an application carries: all of it, or
/// nothing when the application's own selected bundle replaces it.
///
/// **A package's asset ships whether anybody reads it or not.** Flutter
/// copies every `flutter: assets:` file of every dependency into the app,
/// so `flutter3d_impeller`'s full bundle of every stage (22.4 MB on Flutter
/// 3.47) rode along beside the project's own bundle of the stages it needs,
/// which `loadEngineShaderLibrary` reads first and which makes the shipped
/// one dead weight: the selection made the IPA larger, not smaller.
///
/// An application cannot drop a dependency's asset, so the package's
/// pubspec runs this as the asset's transformer, in the application's build
/// and in its directory. When the application carries a bundle that
/// replaces the shipped one ([replacesShippedBundle]), the asset is written
/// empty, and the loader reads an empty shipped asset as absent; otherwise
/// it is copied as it is, which is the fallback for every application
/// without the hook.
///
/// No Flutter import here: a transformer runs under `dart run`, on the VM.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp;

/// Whether the application at [project] ships a bundle the Impeller
/// backend loads in place of the shipped one: its pubspec lists
/// [EngineBundleStamp.projectDirectory] under `flutter: assets:`, and
/// [EngineBundleStamp.projectAsset] is there with an Impeller section.
///
/// Anything short of all three keeps the shipped bundle: a bundle written
/// for the web alone, one the pubspec does not bundle, or bytes that are
/// not a bundle at all would leave the device with nothing to load.
bool replacesShippedBundle(Directory project) {
  final pubspec = File('${project.path}/pubspec.yaml');
  final bundle = File('${project.path}/${EngineBundleStamp.projectAsset}');
  if (!pubspec.existsSync() || !bundle.existsSync()) return false;
  final listed = pubspec.readAsLinesSync().any(
    (String line) => switch (line.trim()) {
      '- ${EngineBundleStamp.projectDirectory}' ||
      '- path: ${EngineBundleStamp.projectDirectory}' => true,
      _ => false,
    },
  );
  if (!listed) return false;
  try {
    return ShaderBundle.decode(
          ByteData.sublistView(bundle.readAsBytesSync()),
        ).section(ShaderBundle.impellerSection) !=
        null;
  } on ShaderBundleException {
    return false;
  }
}

/// Writes [output] from the shipped bundle [input] for the application at
/// [project]: empty when [replacesShippedBundle], a copy otherwise. Writes
/// `<output>.d` beside it, the depfile Flutter reads, naming the files the
/// answer depended on, so a build that turns the selection on or off
/// transforms again. Returns whether the shipped bundle was replaced.
bool selectShippedBundle({
  required File input,
  required File output,
  required Directory project,
}) {
  final replaced = replacesShippedBundle(project);
  if (replaced) {
    output.writeAsBytesSync(const <int>[]);
  } else {
    input.copySync(output.path);
  }
  final inputs = <String>[
    for (final path in <String>[
      '${project.path}/pubspec.yaml',
      '${project.path}/${EngineBundleStamp.projectAsset}',
    ])
      if (File(path).existsSync()) path,
  ];
  File('${output.path}.d').writeAsStringSync(
    '${_escaped(output.path)}: ${inputs.map(_escaped).join(' ')}\n',
  );
  return replaced;
}

/// [path] as a depfile spells it: a space escaped, as Make reads it.
String _escaped(String path) =>
    path.replaceAll(r'\', r'\\').replaceAll(' ', r'\ ');
