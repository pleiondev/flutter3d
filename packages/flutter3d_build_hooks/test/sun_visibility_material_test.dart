/// The worked example of the site's page on an application's own material
/// (`site/content/core/own-material.md`): sun visibility baked into the
/// occlusion map, darkening the lights and leaving the sky alone. The page
/// shows `test/fixtures/sun_visibility.f3dmat` as it is, the software
/// backend's evaluator answers it as the page says, and the real compilers
/// build it: `impellerc` for Impeller, glslang and naga for WebGPU.
///
///     dart test test/sun_visibility_material_test.dart
///
/// Skipped where the SDK has no `impellerc`, as
/// `standard_injection_compile_test.dart` is; the rest runs everywhere.
@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter3d_build_hooks/flutter3d_build_hooks.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_shaders/compile.dart';
import 'package:test/test.dart';

const String _fixture = 'test/fixtures/sun_visibility.f3dmat';
const String _page = '../../site/content/core/own-material.md';

void main() {
  final source = File(_fixture).readAsStringSync();

  test('the page shows the fixture as it is', () {
    // Mutation: edit the material on the page and not here, or here and
    // not on the page.
    final page = File(_page).readAsStringSync();
    expect(page, contains('```f3dmat\n$source```\n'));
  });

  test('occlusion darkens the lights and leaves the sky alone', () {
    // Mutation: write the composite as `(direct + indirect) * occlusion`,
    // the language's default, and the sky darkens with the sun.
    final program = specializeMaterial(
      parseMaterial(source),
      const MaterialVariant('SunVisibility'),
    );
    List<double> lit(double occlusion) => composeMaterialLit(
      program,
      MaterialSurfaceValues(
        inputs: <String, List<double>>{
          'albedo': <double>[0.5, 0.5, 0.5],
          'alpha': <double>[1],
          'occlusion': <double>[occlusion],
          'emissive': <double>[0, 0, 0],
          'ambient': <double>[0.2, 0.2, 0.2],
        },
        sample: (_, _, _) => const <double>[1, 1, 1, 1],
      ),
      direct: const <double>[0.8, 0.8, 0.8],
      lightmap: const <double>[0, 0, 0],
    );

    // In the sun: the lights and the sky (0.8 + 0.5 * 0.2).
    expect(lit(1)[0], closeTo(0.9, 1e-9));
    // In the shadow the sun's visibility baked: the sky alone.
    expect(lit(0)[0], closeTo(0.1, 1e-9));
  });

  test('it compiles on Impeller and on WebGPU', () {
    final MaterialCompilers located;
    try {
      located = MaterialCompilers.locate();
    } on MaterialBuildException catch (error) {
      markTestSkipped('no impellerc in this SDK: $error');
      return;
    }
    final scratch = Directory.systemTemp.createTempSync('f3d_sun_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final bundle = compileMaterial(
      source,
      source: 'assets_src/materials/sun_visibility.f3dmat',
      engine: loadShaders(),
      compilers: located,
      scratch: scratch,
    );
    expect(bundle.section(ShaderBundle.impellerSection), isNotNull);
    expect(bundle.section(ShaderBundle.webglSection), isNotNull);
    if (located.wgsl != null) {
      expect(bundle.section(ShaderBundle.webgpuSection), isNotNull);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
