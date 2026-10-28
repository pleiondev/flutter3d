/// What `plugin.report` and `doctor` show of a plugin's manifest: the
/// backends, the native APIs, what it requires of the device, its
/// dependencies, optional ones and conflicts, and each permission with its
/// reason, read from the manifest its conformance report carries.
///
///     dart test test/plugin_manifest_report_test.dart
///
/// Each test names the mutation that would defeat it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_build/src/plugin_author_server.dart';
import 'package:flutter3d_build/src/plugin_template.dart';
import 'package:test/test.dart';

Directory _temp() {
  final dir = Directory.systemTemp.createTempSync('f3d_manifest_report_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

/// An `f3d.conformance` report of [plugin] carrying [manifest].
Map<String, Object?> _report(String plugin, Map<String, Object?>? manifest) =>
    <String, Object?>{
      'format': 'f3d.conformance',
      'version': 1,
      'requires': const <String>[],
      'generator': 'flutter3d_conformance',
      'plugin': plugin,
      'suite': '1.0',
      'badge': null,
      'manifest': ?manifest,
      'outcomes': const <Object?>[],
    };

Map<String, Object?> _manifest(String id, [Map<String, Object?>? more]) =>
    <String, Object?>{
      'id': id,
      'apiVersion': '1.0',
      'touches': 'view',
      ...?more,
    };

const Map<String, Object?> _fog = <String, Object?>{
  'backends': <String>['wgpu', 'webgpu'],
  'nativeApis': <String>['vulkan', 'metal'],
  'requires': <String>['compute', 'maxColorAttachments>=4'],
  'optionalDependsOn': <String>['acme_wind'],
  'conflicts': <String>['rival_fog'],
  'permissions': <String>['network', 'files'],
  'permissionReasons': <String, Object?>{
    'network': 'to fetch the fog of the day',
  },
};

void main() {
  group('plugin.report', () {
    test('shows every key of the manifest its report carries', () {
      // Mutation: leave the manifest out of `PluginWorkshop.report` — the
      // author reads the checks and not what a person installing reads.
      final dir = _temp();
      PluginWorkshop().create(dir.path, 'duel', PluginKind.genre);
      File(
        '${dir.path}/duel.conformance.json',
      ).writeAsStringSync(jsonEncode(_report('duel', _manifest('duel', _fog))));
      final says = PluginWorkshop().report(dir.path).says;
      expect(says, contains('backends: wgpu, webgpu'));
      expect(says, contains('native APIs: vulkan, metal'));
      expect(says, contains('requires: compute, maxColorAttachments>=4'));
      expect(says, contains('works with, when present: acme_wind'));
      expect(says, contains('conflicts with: rival_fog'));
      expect(says, contains('network (to fetch the fog of the day)'));
      expect(says, contains('files (no reason given)'));
    });

    test('a report without a manifest says how to get one', () {
      // A report an older suite wrote: the checks, and no manifest.
      final dir = _temp();
      PluginWorkshop().create(dir.path, 'duel', PluginKind.genre);
      File(
        '${dir.path}/duel.conformance.json',
      ).writeAsStringSync(jsonEncode(_report('duel', null)));
      final says = PluginWorkshop().report(dir.path).says;
      expect(says, contains('no manifest in the report'));
      expect(says, isNot(contains('backends:')));
    });

    test('a manifest that does not read is said, not thrown', () {
      // Mutation: let `PluginManifest.fromJson` throw out of `readIn`.
      final dir = _temp();
      PluginWorkshop().create(dir.path, 'duel', PluginKind.genre);
      File('${dir.path}/duel.conformance.json').writeAsStringSync(
        jsonEncode(
          _report(
            'duel',
            _manifest('duel', <String, Object?>{
              'requires': <String>['maxColorAttachments>=many'],
            }),
          ),
        ),
      );
      final answer = PluginWorkshop().report(dir.path);
      expect(answer.did, isTrue);
      expect(answer.says, contains('manifest does not read'));
    });
  });

  group('doctor', () {
    /// An application depending on [plugins], each a package with the
    /// discovery marker and, when it has one, a report carrying its
    /// manifest.
    Directory workspace(Map<String, Map<String, Object?>?> plugins) {
      final root = _temp();
      void package(String name, String pubspec) =>
          File('${root.path}/packages/$name/pubspec.yaml')
            ..createSync(recursive: true)
            ..writeAsStringSync('name: $name\n$pubspec');
      package('app', '''
dependencies:
${plugins.keys.map((String p) => '  $p: any').join('\n')}
''');
      for (final MapEntry(key: name, value: manifest) in plugins.entries) {
        package(name, '''
flutter3d_plugins:
  plugin: $name.dart#Plugin
''');
        if (manifest != null) {
          File(
            '${root.path}/packages/$name/$name.conformance.json',
          ).writeAsStringSync(jsonEncode(_report(name, manifest)));
        }
      }
      File('${root.path}/packages/app/.dart_tool/package_config.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'configVersion': 2,
            'packages': <Object?>[
              for (final name in <String>['app', ...plugins.keys])
                <String, Object?>{
                  'name': name,
                  'rootUri': '../../$name',
                  'packageUri': 'lib/',
                },
            ],
          }),
        );
      return Directory('${root.path}/packages/app');
    }

    test('shows each plugin\'s manifest, one line a plugin', () {
      // Mutation: leave `projectPluginChecks` out of `runDoctorChecks` —
      // or show only the backends.
      final app = workspace(<String, Map<String, Object?>?>{
        'acme_fog': _manifest('acme_fog', _fog),
        'acme_bare': null,
      });
      final checks = projectPluginChecks(app);
      final fog = checks.singleWhere(
        (DoctorCheck c) => c.name == 'Plugin acme_fog',
      );
      expect(fog.status, DoctorStatus.note);
      expect(fog.detail, contains('backends: wgpu, webgpu'));
      expect(fog.detail, contains('native APIs: vulkan, metal'));
      expect(fog.detail, contains('requires: compute'));
      expect(fog.detail, contains('conflicts with: rival_fog'));
      expect(fog.detail, contains('network (to fetch the fog of the day)'));
      // A permission without its reason is the note.
      expect(fog.fix, contains('permissionReasons'));
      // A plugin with no report has no manifest to show, and no line.
      expect(
        checks.where((DoctorCheck c) => c.name == 'Plugin acme_bare'),
        isEmpty,
      );
      expect(
        runDoctorChecks(
          probe: (_, _) => null,
          locate: (_) => null,
          project: app,
        ).map((DoctorCheck c) => c.name),
        contains('Plugin acme_fog'),
      );
    });

    test(
      'a plugin that conflicts with one installed beside it is a problem',
      () {
        // Mutation: show conflicts without comparing them to the plugins
        // installed — the app starts with acme_fog switched off and nobody
        // was told.
        final app = workspace(<String, Map<String, Object?>?>{
          'acme_fog': _manifest('acme_fog', _fog),
          'rival_fog': _manifest('rival_fog'),
        });
        final fog = projectPluginChecks(
          app,
        ).singleWhere((DoctorCheck c) => c.name == 'Plugin acme_fog');
        expect(fog.status, DoctorStatus.problem);
        expect(
          fog.detail,
          allOf(contains('"conflicts"'), contains('rival_fog')),
        );
        final rival = projectPluginChecks(
          app,
        ).singleWhere((DoctorCheck c) => c.name == 'Plugin rival_fog');
        expect(rival.status, DoctorStatus.ok);
      },
    );

    // Mutation: leave the bare-key note out of `_pluginCheck`, and a key a
    // later plugin API minor may read passes unremarked.
    test('a bare key the plugin API does not read is a note; a namespaced '
        'one is not', () {
      final app = workspace(<String, Map<String, Object?>?>{
        'acme_bare': _manifest('acme_bare', <String, Object?>{
          'license': 'MIT',
          'acme_bare.color': 'blue',
        }),
        'acme_spaced': _manifest('acme_spaced', <String, Object?>{
          'acme_spaced.color': 'blue',
        }),
      });
      final checks = projectPluginChecks(app);
      final bare = checks.singleWhere(
        (DoctorCheck c) => c.name == 'Plugin acme_bare',
      );
      expect(bare.status, DoctorStatus.note);
      expect(bare.fix, allOf(contains('"license"'), contains('<package>')));
      expect(bare.fix, isNot(contains('acme_bare.color')));
      expect(
        checks
            .singleWhere((DoctorCheck c) => c.name == 'Plugin acme_spaced')
            .status,
        DoctorStatus.ok,
      );
    });

    // Mutation: leave the backend note out of `_pluginCheck`, and a plugin
    // naming `vulkan` waits for a later engine constant to capture it.
    test('an undotted backend that is not the engine\'s is a note', () {
      final app = workspace(<String, Map<String, Object?>?>{
        'acme_bare': _manifest('acme_bare', <String, Object?>{
          'backends': <String>['vulkan', 'webgl', 'acme_vk.vulkan'],
        }),
      });
      final check = projectPluginChecks(app).single;
      expect(check.status, DoctorStatus.note);
      expect(check.fix, allOf(contains('vulkan'), contains('<package>')));
      expect(check.fix, isNot(contains('webgl')));
      expect(check.fix, isNot(contains('acme_vk.vulkan')));
    });
  });
}
