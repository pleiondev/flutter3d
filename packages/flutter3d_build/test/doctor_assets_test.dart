/// `doctor` on what a project's models need from it (decision 54): the hook
/// that converts `assets_src/`, and the `flutter: assets:` lines that ship
/// what it wrote. Without the hook nothing is converted; without a line for
/// `flutter3d_generated/models/` the build bundles the directory's own files
/// and drops every model under it. Neither fails a build.
library;

import 'dart:io';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_build/flutter3d_build.dart' show hookBuildContent;
import 'package:test/test.dart';

/// An application with [sources] under `assets_src/`, [assets] as its
/// `flutter: assets:` list, and init's hook when [hook] is set.
Directory _app({
  List<String> sources = const <String>['models/robot.glb'],
  List<String> assets = const <String>[],
  bool hook = true,
}) {
  final root = Directory.systemTemp.createTempSync('f3d_doctor_assets_');
  addTearDown(() => root.deleteSync(recursive: true));
  File('${root.path}/pubspec.yaml').writeAsStringSync(
    'name: app\n'
    '${assets.isEmpty ? '' : 'flutter:\n  assets:\n${assets.map((a) => '    $a\n').join()}'}',
  );
  for (final source in sources) {
    File('${root.path}/assets_src/$source').createSync(recursive: true);
  }
  if (hook) {
    File('${root.path}/hook/build.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(hookBuildContent);
  }
  return root;
}

DoctorCheck _named(List<DoctorCheck> checks, String name) =>
    checks.singleWhere((check) => check.name == name);

void main() {
  test('a project with no sources gets no line', () {
    // Mutation: drop the guard on an empty plan, and every project without
    // models is told to list a directory it has no use for.
    expect(projectAssetChecks(_app(sources: const <String>[])), isEmpty);
  });

  test('every directory the converted models land in is listed: ok', () {
    final checks = projectAssetChecks(
      _app(
        assets: const <String>[
          '- flutter3d_generated/',
          '- flutter3d_generated/models/',
        ],
      ),
    );
    expect(_named(checks, 'Asset hook').status, DoctorStatus.ok);
    expect(_named(checks, 'Asset lines').status, DoctorStatus.ok);
  });

  test('a subdirectory left out of assets: is a problem that names it', () {
    // Mutation: check only the top `flutter3d_generated/` line, and the
    // project that lists it is told it is fine while Flutter, which does
    // not bundle a directory's subdirectories, drops every model.
    final check = _named(
      projectAssetChecks(
        _app(
          sources: const <String>['models/robot.glb', 'props/crate.gltf'],
          assets: const <String>[
            '- flutter3d_generated/',
            '# - flutter3d_generated/props/',
          ],
        ),
      ),
      'Asset lines',
    );
    expect(check.status, DoctorStatus.problem);
    expect(check.detail, contains('flutter3d_generated/models/'));
    // A commented line is not a line.
    expect(check.detail, contains('flutter3d_generated/props/'));
    expect(check.detail, isNot(contains('flutter3d_generated/,')));
    expect(check.fix, contains('flutter3d init'));
    expect(check.fix, contains('flutter: assets:'));
  });

  test('sources and no hook is a problem: nothing converts them', () {
    // Mutation: report the hook only for a project that draws, as the
    // shader check does, and a project whose models never convert hears
    // nothing.
    final check = _named(projectAssetChecks(_app(hook: false)), 'Asset hook');
    expect(check.status, DoctorStatus.problem);
    expect(check.detail, contains('assets_src/'));
    expect(check.fix, contains('flutter3d init'));
  });

  test('a manifest that does not read is a problem, not a crash', () {
    final app = _app();
    File(
      '${app.path}/flutter3d_assets.yaml',
    ).writeAsStringSync('nonsense: 3\n');
    final check = _named(projectAssetChecks(app), 'Asset lines');
    expect(check.status, DoctorStatus.problem);
    expect(check.detail, contains('flutter3d_assets.yaml'));
  });

  test('the doctor reports the asset lines of the project it runs in', () {
    // Mutation: leave `projectAssetChecks` out of `runDoctorChecks`.
    final checks = runDoctorChecks(
      probe: (String _, List<String> _) => null,
      locate: (ExternalTool _) => null,
      dartVersion: '3.13.0',
      project: _app(),
    );
    expect(_named(checks, 'Asset lines').status, DoctorStatus.problem);
  });
}
