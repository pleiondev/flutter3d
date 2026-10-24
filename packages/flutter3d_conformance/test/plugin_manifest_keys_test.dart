/// `plugin.manifest` on the keys 1.0.0-rc.3 reads: a requirement names a
/// feature or a limit the engine reports, a reason stands beside a
/// permission the plugin asks for, a conflict with a plugin installed
/// beside it is a refusal, and the report carries the manifest that
/// `plugin.report` and `doctor` show.
///
///     dart test test/plugin_manifest_keys_test.dart
///
/// Each test was written by breaking what it covers in the suite first; the
/// mutation that would defeat it is named in the test.
library;

import 'package:flutter3d_conformance/plugins.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

/// A view plugin that registers nothing, under the manifest [build] makes.
final class _Declares extends Flutter3dPlugin {
  _Declares(this.build);

  final PluginManifest Function() build;

  @override
  PluginManifest get manifest => build();

  @override
  void install(PluginHost host) {}
}

PluginManifest _manifest({
  String id = 'acme_fog',
  List<PluginRequirement> requires = const <PluginRequirement>[],
  Set<PluginPermission> permissions = const <PluginPermission>{},
  Map<String, String> permissionReasons = const <String, String>{},
  List<String> optionalDependsOn = const <String>[],
  List<String> conflicts = const <String>[],
  Set<String> nativeApis = const <String>{},
}) => PluginManifest(
  id: id,
  apiVersion: PluginApiVersion.current,
  touches: PluginTouches.view,
  requires: requires,
  permissions: permissions,
  permissionReasons: permissionReasons,
  optionalDependsOn: optionalDependsOn,
  conflicts: conflicts,
  nativeApis: nativeApis,
);

PluginCheckOutcome _manifestCheck(
  PluginManifest Function() build, {
  PluginHarness harness = const PluginHarness(),
}) => checkPluginConformance(
  () => _Declares(build),
  harness: harness,
).firstWhere((PluginCheckOutcome o) => o.check == 'plugin.manifest');

void main() {
  test('a manifest with every new key reads, writes back and passes', () {
    // Mutation: leave a new key out of `PluginManifest.toJson` — the check's
    // round trip names it lost.
    final outcome = _manifestCheck(
      () => _manifest(
        requires: const <PluginRequirement>[
          PluginRequirement.compute,
          PluginRequirement.texture3D,
          PluginRequirement.colorAttachments(4),
        ],
        permissions: <PluginPermission>{PluginPermission.network},
        permissionReasons: const <String, String>{
          'network': 'to fetch the fog of the day',
        },
        optionalDependsOn: const <String>['acme_wind'],
        nativeApis: const <String>{'vulkan', 'metal'},
      ),
    );
    expect(outcome.passed, isTrue, reason: outcome.says);
  });

  test('a requirement the engine cannot report fails, named', () {
    // Mutation: drop the requirement names from the manifest check — a
    // plugin requiring `compute-shaders` is switched off on every device
    // and still earns the badge.
    final feature = _manifestCheck(
      () => _manifest(
        requires: const <PluginRequirement>[
          PluginRequirement.feature('compute-shaders'),
        ],
      ),
    );
    expect(feature.passed, isFalse);
    expect(
      feature.says,
      allOf(contains('"compute-shaders"'), contains('"requires"')),
    );
    final limit = _manifestCheck(
      () => _manifest(
        requires: const <PluginRequirement>[
          PluginRequirement.limit('maxGBufferTargets', 4),
        ],
      ),
    );
    expect(limit.passed, isFalse);
    expect(limit.says, contains('"maxGBufferTargets"'));
  });

  test('a reason for a permission not asked for fails', () {
    // Mutation: hold only `fromJson` to the reasons — a manifest made in
    // code carries a reason a person reads for something never asked.
    final outcome = _manifestCheck(
      () => _manifest(
        permissionReasons: const <String, String>{'files': 'to save'},
      ),
    );
    expect(outcome.passed, isFalse);
    expect(
      outcome.says,
      allOf(contains('"permissionReasons"'), contains('files')),
    );
  });

  test('a conflict with a plugin installed beside it is a refusal', () {
    // Mutation: read only a thrown install as a refusal — the plugin is
    // left off by its own `conflicts` and the check passes.
    final outcome = _manifestCheck(
      () => _manifest(conflicts: const <String>['acme_wind']),
      harness: PluginHarness(
        dependencies: () => <Flutter3dPlugin>[
          _Declares(() => _manifest(id: 'acme_wind')),
        ],
      ),
    );
    expect(outcome.passed, isFalse);
    expect(outcome.says, contains('"conflicts"'));
  });

  test('the report carries the manifest it was judged on', () {
    // Mutation: drop `manifest` from `conformanceReport` — `plugin.report`
    // and `doctor` have nothing to show but the checks.
    final manifest = _manifest(nativeApis: const <String>{'vulkan'});
    final report = conformanceReport(
      'acme_fog',
      const <PluginCheckOutcome>[],
      manifest: manifest,
    );
    expect(report['manifest'], manifest.toJson());
    expect(
      conformanceReport('acme_fog', const <PluginCheckOutcome>[]),
      isNot(contains('manifest')),
    );
  });
}
