// Compiles the sample plugin's lit model into the bundle the GPU harness
// loads: an Impeller section from impellerc, GLSL ES 3.00 for WebGL2, and
// WGSL with its reflection for WebGPU. And what the Wasm render sample
// needs: its step's stage compiled for Impeller, its files, and the
// engine's GLSL headers WebGL2 translates its stage against.
//
//     dart run tool/build_bundle.dart
//
// The same `compileMaterial` a game's build hook runs for its own
// materials, called directly, because the plugin ships its material as
// source (`hairSource`) and this harness wants the bundle at a fixed asset
// path. Run with the Flutter SDK's Dart: the Impeller section is stamped
// with that SDK, and a device on another one refuses it by name.
import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_plugin_runtime_example/acme_sample.dart';
import 'package:flutter3d_plugin_runtime_example_gpu/plugin_render_harness.dart'
    show pulseBundleAsset, pulseDirectory, pulseFiles, pulseHeadersAsset;
import 'package:flutter3d_shaders/compile.dart';

void main() {
  final harness = Directory.current;
  final scratch = Directory.systemTemp.createTempSync('acme_sample');
  final engine = loadShaders();
  final compilers = MaterialCompilers.locate();

  /// [bytes] at [path] (`assets/…`) and, for the browser test, whose server
  /// serves `test/` and not the application's assets, at the same path
  /// under `test/` in place of `assets/`.
  void write(String path, List<int> bytes) {
    for (final at in <String>[path, path.replaceFirst('assets/', 'test/')]) {
      File('${harness.path}/$at')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
  }

  try {
    final bundle = compileMaterial(
      hairSource,
      source: 'acme_sample.dart#hairSource',
      engine: engine,
      compilers: compilers,
      scratch: scratch,
      // The plugin's namespace: `material Hair` compiles as the stage
      // `acme_sample__Hair` its lighting model names.
      namespace: 'acme_sample',
    );
    final missing = <String>[
      for (final section in <String>[
        ShaderBundle.impellerSection,
        ShaderBundle.webglSection,
        ShaderBundle.webgpuSection,
      ])
        if (bundle.section(section) == null) section,
    ];
    if (missing.isNotEmpty) {
      stderr.writeln(
        'the bundle has no ${missing.join(', ')} section: WebGPU\'s needs '
        'glslangValidator and naga on PATH',
      );
      exit(1);
    }
    write(
      'assets/acme_sample.f3dshaders',
      bundle.encode().buffer.asUint8List(),
    );
    stdout.writeln(
      'wrote assets/acme_sample.f3dshaders: ${bundle.names.join(', ')}, '
      'sections ${bundle.sections.keys.join(', ')}, for ${bundle.sdk}',
    );

    // The Wasm render sample, as data: WebGL2 and WebGPU build its step's
    // stage while the game runs, and Impeller finds the one compiled here
    // by the stage's name, as a game's build compiles it into the project.
    final plugin = Directory('${harness.path}/../plugin');
    for (final name in pulseFiles) {
      write(
        '$pulseDirectory/$name',
        File('${plugin.path}/$name').readAsBytesSync(),
      );
    }
    final pulse = compileMaterial(
      File('${plugin.path}/pulse.f3dmat').readAsStringSync(),
      source: 'plugin/pulse.f3dmat',
      engine: engine,
      compilers: compilers,
      scratch: scratch,
      // The plugin's namespace, as the build hook compiles it:
      // `fullscreen Pulse` is the stage `acme_sample__Pulse`.
      namespace: 'acme_sample',
    );
    if (pulse.section(ShaderBundle.impellerSection) == null) {
      stderr.writeln('the pulse bundle has no impeller section');
      exit(1);
    }
    write(pulseBundleAsset, pulse.encode().buffer.asUint8List());
    write(pulseHeadersAsset, utf8.encode(jsonEncode(engine.sources)));
    stdout.writeln(
      'wrote $pulseBundleAsset: ${pulse.names.join(', ')}, sections '
      '${pulse.sections.keys.join(', ')}, for ${pulse.sdk}',
    );
  } on MaterialBuildException catch (error) {
    stderr.writeln(error);
    exit(1);
  } finally {
    scratch.deleteSync(recursive: true);
  }
}
