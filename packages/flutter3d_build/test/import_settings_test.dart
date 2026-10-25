/// A plugin's importer reads its own `<pluginId>.<setting>` keys from the
/// rule that matches its file, in a build step and in the editor alike.
library;

import 'dart:io';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_mcp/kit.dart'
    show ImportSettingsLookup, ImportSettingsQuery;
import 'package:test/test.dart';

const String _manifest = '''
format: 2
rules:
  - glob: "**/*.embers"
    acme_sample.reach: 2.5
    other_plugin.reach: 9
  - glob: "hot/*.embers"
    acme_sample.reach: 4
    acme_sample.glow: {colour: amber}
''';

/// Asks the lookup about the file at [path] for [plugin].
extension on ImportSettingsLookup {
  Map<String, Object?> at(String path, String plugin) =>
      this(ImportSettingsQuery(path: path, plugin: plugin));
}

void main() {
  test('settingsFor answers the plugin\'s keys of the last rule that matches, '
      'without its id', () {
    final manifest = AssetBuildManifest.parse(_manifest);
    expect(
      manifest.settingsFor('cold/a.embers', 'acme_sample'),
      <String, Object?>{'reach': 2.5},
    );
    expect(
      manifest.settingsFor('hot/b.embers', 'acme_sample'),
      <String, Object?>{
        'reach': 4,
        'glow': <String, Object?>{'colour': 'amber'},
      },
    );
    expect(
      manifest.settingsFor('cold/a.embers', 'other_plugin'),
      <String, Object?>{'reach': 9},
    );
    expect(manifest.settingsFor('a.glb', 'acme_sample'), isEmpty);
    expect(manifest.settingsFor('cold/a.embers', 'nobody'), isEmpty);
  });

  group('manifestImportSettings', () {
    late Directory project;
    setUp(() {
      project = Directory.systemTemp.createTempSync('f3d_import_settings_');
      File(
        '${project.path}/flutter3d_assets.yaml',
      ).writeAsStringSync(_manifest);
    });
    tearDown(() => project.deleteSync(recursive: true));

    test('matches a file under the sources as the build does, and one '
        'elsewhere in the project from its root', () {
      final settings = manifestImportSettings(project);
      expect(
        settings.at('${project.path}/assets_src/hot/b.embers', 'acme_sample'),
        containsPair('reach', 4),
      );
      expect(
        settings.at('hot/c.embers', 'acme_sample'),
        containsPair('reach', 4),
      );
      expect(
        settings.at('${project.path}/downloads/d.embers', 'acme_sample'),
        <String, Object?>{'reach': 2.5},
      );
    });

    test('reads the manifest again on each call, and a project without one '
        'says nothing', () {
      final settings = manifestImportSettings(project);
      expect(settings.at('a.embers', 'acme_sample'), isNotEmpty);
      File('${project.path}/flutter3d_assets.yaml').deleteSync();
      expect(settings.at('a.embers', 'acme_sample'), isEmpty);
    });
  });
}
