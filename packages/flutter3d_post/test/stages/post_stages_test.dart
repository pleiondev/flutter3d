/// The stages of this package's own: the text the addons build at run time
/// is the text the build compiles from `assets_src/` for Impeller, and it
/// builds for the three backends that compile while a game runs.
///
///     dart test test/stages/post_stages_test.dart
library;

import 'dart:io';

import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeBackends, runtimeMaterialBundle;
import 'package:flutter3d_core/formats.dart'
    show MaterialStageKind, describeMaterial, parseMaterial;
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show ShaderBundle;
import 'package:flutter3d_post/accessibility.dart';
import 'package:flutter3d_post/distortion.dart';
import 'package:flutter3d_shaders/compile.dart' show loadShaders;
import 'package:test/test.dart';

/// Each stage by the file the build compiles it from.
const Map<String, String> _stages = <String, String>{
  'assets_src/post_shockwave.f3dmat': shockwaveStage,
  'assets_src/post_color_vision.f3dmat': colorVisionStage,
};

void main() {
  test('the build compiles the same text the addons build at run time', () {
    // Mutation: change a line of one and not the other, and Impeller draws
    // a stage the other backends do not.
    for (final MapEntry(key: path, value: source) in _stages.entries) {
      expect(File(path).readAsStringSync(), source, reason: path);
    }
    // And nothing in assets_src/ that no addon draws.
    expect(
      <String>[
        for (final file in Directory('assets_src').listSync())
          file.uri.pathSegments.last,
      ]..sort(),
      <String>['post_color_vision.f3dmat', 'post_shockwave.f3dmat'],
    );
  });

  test('each is a full-screen stage under a name the engine has not taken, '
      'with the uniforms its program sets', () {
    final uniforms = <String, List<String>>{
      'PostShockwave': <String>[
        'wave0',
        'wave1',
        'wave2',
        'wave3',
        'thickness',
        'fringe',
        'aspect',
      ],
      'PostColorVision': <String>['red', 'green', 'blue', 'compare'],
    };
    for (final source in _stages.values) {
      final program = parseMaterial(source);
      expect(program.kind, MaterialStageKind.fullscreen, reason: program.name);
      final bindings = describeMaterial(program);
      expect(
        bindings.uniforms.keys,
        uniforms[program.name],
        reason: program.name,
      );
      // The finished picture alone: no surface buffer, so it draws on a
      // device with one colour attachment too.
      expect(bindings.readsSurfaceBuffer, isFalse, reason: program.name);
    }
  });

  test('each builds for the software rasteriser, WebGL2 and WebGPU', () {
    final headers = loadShaders().sources;
    for (final MapEntry(key: path, value: source) in _stages.entries) {
      final cpu = runtimeMaterialBundle(
        source,
        backend: RuntimeBackends.cpu.name,
        from: path,
      );
      expect(cpu.sections.keys, contains(ShaderBundle.materialSection));
      // Mutation: a function the GLSL translation does not know, or a
      // `let` the WGSL writer cannot type, and these throw.
      final webgl = runtimeMaterialBundle(
        source,
        backend: RuntimeBackends.webgl.name,
        from: path,
        engineSources: headers,
      );
      expect(webgl.sections.keys, contains(ShaderBundle.webglSection));
      final webgpu = runtimeMaterialBundle(
        source,
        backend: RuntimeBackends.webgpu.name,
        from: path,
        webGpuFullscreenUvLocation: 0,
      );
      expect(webgpu.sections.keys, contains(ShaderBundle.webgpuSection));
    }
  });
}
