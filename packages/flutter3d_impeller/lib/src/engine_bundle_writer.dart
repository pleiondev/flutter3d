/// The engine's bundle as bytes, from `impellerc`'s output: what this
/// package's build writes, and what a project's own script writes without
/// `flutter3d_build`'s hook. Pure, so the library exports it without
/// reaching `dart:io`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp;

/// [impellerc]'s output for the stages [manifest] (the bundle manifest's JSON)
/// lists, in the engine's container: the stage list, the compiled section, and
/// the [EngineBundleStamp] with [dart] and [engine], [needs] and [full].
///
/// **How a project writes its engine bundle without the hook.** Compile
/// `flutter3d_shaders`' `shaders/flutter3d.shaderbundle.json` with the
/// `impellerc` of the Flutter the application builds with (`--shader-bundle`
/// with the manifest's text, `shaders/` and the SDK's `shader_lib` as
/// includes), pass its output
/// here with the manifest's text, the first token of that SDK's
/// `dart --version` as [dart] and its engine revision as [engine]
/// (`engineRevisionAt` in `package:flutter3d_shaders/compile.dart`), and
/// write the bytes to [EngineBundleStamp.projectAsset],
/// `flutter3d_generated/shaders/flutter3d.f3dshaders`, listed under the
/// project's `flutter: assets:`. The device loads it before the bundle this
/// package ships and refuses it, as stale, on another Dart or, when the
/// application knows its own, another engine revision. An empty [engine] is
/// not checked.
///
/// Pure, so a test reads what a build would write without `impellerc`.
ByteData stampedEngineBundle(
  List<int> impellerc, {
  required String manifest,
  required String dart,
  required String engine,
  List<String> needs = const <String>[],
  bool full = true,
}) {
  final entries = (jsonDecode(manifest) as Map<String, Object?>).entries;
  final stages = <ShaderBundleStage>[
    for (final MapEntry(key: name, value: entry) in entries)
      ShaderBundleStage(
        name,
        kind: switch ((entry! as Map<String, Object?>)['type']) {
          'fragment' => ShaderStageKind.fragment,
          // The engine's compute stages, compiled in with the
          // `impellerCompute` user define since 1.0.0-rc.4.
          'compute' => ShaderStageKind.compute,
          _ => ShaderStageKind.vertex,
        },
      ),
  ];
  return EngineBundleStamp(
        dart: dart,
        engine: engine,
        needs: needs,
        full: full,
        stages: stages.length,
      )
      .bundle(
        stages: stages,
        sections: <String, ByteData>{
          ShaderBundle.impellerSection: Uint8List.fromList(
            impellerc,
          ).buffer.asByteData(),
        },
      )
      .encode();
}
