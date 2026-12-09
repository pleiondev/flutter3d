/// What the `impellerCompute` user define does to the build — 1.0.0-rc.4:
/// the value read strictly, the SDK asked for the compute pass, and the
/// engine's kernels written as GLSL and listed as compute stages beside the
/// drawing ones, which the container then carries as compute stages.
///
/// On the VM: `impellerc` itself is not run here; the GPU half is
/// `compute_gpu_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_hardware/shader_bundle.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';
import 'package:flutter3d_impeller/src/shader_bundle_build.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart' show computeShaders;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the define is a bool or absent, and nothing else', () {
    // Mutation: read anything but true as false, and `impellerCompute: yes`
    // builds without compute and says nothing.
    expect(impellerComputeOf(null), isFalse);
    expect(impellerComputeOf(false), isFalse);
    expect(impellerComputeOf(true), isTrue);
    for (final Object wrong in <Object>['true', 'yes', 1]) {
      expect(
        () => impellerComputeOf(wrong),
        throwsA(
          isA<ShaderBundleBuildException>().having(
            (e) => e.message,
            'message',
            contains('impellerCompute: true'),
          ),
        ),
      );
    }
  });

  test('the SDK is asked for the compute pass by its source', () {
    // Mutation: answer yes for any SDK, and a stable build hands impellerc
    // stages its flutter_gpu cannot run.
    final sdk = Directory.systemTemp.createTempSync('k22_sdk');
    addTearDown(() => sdk.deleteSync(recursive: true));
    expect(sdkHasComputePass(sdk.path), isFalse);
    File('${sdk.path}/bin/cache/pkg/flutter_gpu/lib/src/compute_pass.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('part of flutter_gpu;');
    expect(sdkHasComputePass(sdk.path), isTrue);
  });

  test('the engine\'s kernels join the manifest as compute stages', () {
    // Mutation: write the entries without the files, or as fragments, and
    // impellerc finds nothing or builds no compute stage.
    final into = Directory.systemTemp.createTempSync('k22_compute');
    addTearDown(() => into.deleteSync(recursive: true));
    const drawing = '{"DebugLine": {"type": "fragment", "file": "x.frag"}}';
    final manifest =
        jsonDecode(withComputeStages(drawing, into)) as Map<String, Object?>;
    expect(manifest['DebugLine'], <String, Object?>{
      'type': 'fragment',
      'file': 'x.frag',
    });
    for (final name in computeShaders) {
      final entry = manifest[name]! as Map<String, Object?>;
      expect(entry['type'], 'compute');
      final source = File(entry['file']! as String).readAsStringSync();
      expect(source, contains('layout(local_size_x = 256'));
      expect(source, contains('void main()'));
    }
    // The container says what each stage runs as.
    final bundle = ShaderBundle.decode(
      stampedEngineBundle(
        const <int>[0, 1, 2, 3],
        manifest: jsonEncode(manifest),
        dart: '3.12.0',
        engine: '',
      ),
    );
    final kinds = <String, ShaderStageKind>{
      for (final stage in bundle.stages) stage.name: stage.kind,
    };
    expect(kinds['DebugLine'], ShaderStageKind.fragment);
    for (final name in computeShaders) {
      expect(kinds[name], ShaderStageKind.compute, reason: name);
    }
  });
}
