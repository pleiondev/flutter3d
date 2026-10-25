/// Version 5 of the material language compiled by the real compilers:
/// `impellerc` for Impeller, the GLSL ES translation for WebGL2, glslang
/// and naga for WebGPU.
///
///     dart test test/material_language_5_compile_test.dart
///
/// `flutter3d_core`'s `material_language_v5_test.dart` holds the text the
/// language writes for each of version 5's additions; this holds that every
/// compiler takes it. Skipped where the SDK has no `impellerc`; the WebGPU
/// half needs glslang and naga on `PATH` beside it.
@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_shaders/compile.dart';
import 'package:test/test.dart';

/// The version 5 fixture: every builtin version 5 adds, in a material that
/// lights itself.
final String _rim = File(
  '../flutter3d_core/test/fixtures/v5/rim_glow.f3dmat',
).readAsStringSync();

void main() {
  test('version 5 compiles on Impeller, WebGL2 and WebGPU', () {
    // Mutation: write `atan2` into the GLSL as the language names it, or
    // spread `refract`'s ratio into a vector, and no backend compiles it.
    final MaterialCompilers located;
    try {
      located = MaterialCompilers.locate();
    } on MaterialBuildException catch (error) {
      markTestSkipped('no impellerc in this SDK: $error');
      return;
    }
    final scratch = Directory.systemTemp.createTempSync('f3d_lang5_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final bundle = compileMaterial(
      _rim,
      source: 'fixtures/v5/rim_glow.f3dmat',
      engine: loadShaders(),
      compilers: located,
      scratch: scratch,
    );
    expect(bundle.section(ShaderBundle.impellerSection), isNotNull);
    expect(bundle.section(ShaderBundle.webglSection), isNotNull);
    expect(bundle.names, containsAll(<String>['RimGlow', 'RimGlowVertex']));
    if (located.wgsl != null) {
      expect(bundle.section(ShaderBundle.webgpuSection), isNotNull);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
