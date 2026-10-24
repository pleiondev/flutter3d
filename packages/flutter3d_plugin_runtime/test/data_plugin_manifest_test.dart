/// A data plugin's manifest with the keys 1.0.0-rc.3 reads: kept through a
/// document read and written, apart from the document's own `requires`, and
/// each permission's reason in the refusal a person reads.
///
///     dart test test/data_plugin_manifest_test.dart
///
/// Each test names the mutation that would defeat it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginManifest, PluginPermission, PluginRequirement;
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:test/test.dart';

final class _Untouchable extends PluginSource {
  @override
  Future<Uint8List> read(String path) =>
      fail('the source was read for $path after the plugin was refused');
}

const Map<String, Object?> _manifest = <String, Object?>{
  'id': 'gusts',
  'apiVersion': '1.0',
  'permissions': <String>['network'],
  'permissionReasons': <String, Object?>{
    'network': 'to fetch the wind of the day',
  },
  'optionalDependsOn': <String>['acme_weather'],
  'conflicts': <String>['rival_gusts'],
  'requires': <String>['compute'],
  'nativeApis': <String>['vulkan'],
};

String _document() =>
    jsonEncode(<String, Object?>{'f3dplugin': 1, 'manifest': _manifest});

void main() {
  test('the manifest keeps its keys through a document read and written', () {
    // Mutation: refuse the keys again (`PluginManifest.reservedKeys`) — the
    // document does not read.
    final document = DataPluginDocument.parse(_document());
    final manifest = document.manifest;
    expect(manifest.requires, <PluginRequirement>[PluginRequirement.compute]);
    expect(manifest.conflicts, <String>['rival_gusts']);
    expect(manifest.optionalDependsOn, <String>['acme_weather']);
    expect(manifest.nativeApis, <String>{'vulkan'});
    expect(manifest.permissionReasons, <String, String>{
      'network': 'to fetch the wind of the day',
    });
    // The manifest's `requires` names the device; the document's own,
    // beside it, names sections. Neither is read as the other.
    expect(document.toJson()['requires'], isEmpty);
    final written = document.toJson()['manifest']! as Map<String, Object?>;
    final again = PluginManifest.fromJson(
      jsonDecode(jsonEncode(written)) as Map<String, Object?>,
    );
    expect(again.toJson(), manifest.toJson());
  });

  test('a permission not granted is refused with the reason beside it', () {
    // Mutation: name the permission alone in `refusalOf` — the person
    // deciding whether to grant it does not read what it is for.
    expect(
      () => const DataPluginLoader().load(_document(), _Untouchable()),
      throwsA(
        isA<PermissionException>().having(
          (PermissionException e) => e.message,
          'message',
          allOf(
            contains('"gusts"'),
            contains('network (to fetch the wind of the day)'),
          ),
        ),
      ),
    );
    final bare = PluginManifest.fromJson(<String, Object?>{
      'id': 'gusts',
      'apiVersion': '1.0',
      'permissions': <String>['files'],
    });
    expect(
      PluginGrants.none.refusalOf(bare),
      allOf(contains('files'), isNot(contains('('))),
    );
    expect(
      PluginGrants(<PluginPermission>[PluginPermission.files]).refusalOf(bare),
      isNull,
    );
  });
}
