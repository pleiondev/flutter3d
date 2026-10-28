/// A manifest key a minor after 1.0 gives a meaning to is read only from a
/// manifest written against that minor or later.
///
///     dart test test/manifest_keys_since_test.dart
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/src/manifest.dart'
    show readPluginManifestWith;
import 'package:flutter3d_plugin_api/src/manifest_keys.dart';
import 'package:test/test.dart';

/// The table a later minor would have: `conflicts` read from 1.1 on.
const Map<String, PluginApiVersion> _since = <String, PluginApiVersion>{
  'conflicts': PluginApiVersion(1, 1),
};

Map<String, Object?> _manifest(String apiVersion) => <String, Object?>{
  'id': 'wind',
  'apiVersion': apiVersion,
  'conflicts': <String>['storm'],
};

void main() {
  // Mutation: read every key whatever the manifest's apiVersion, and the
  // 1.0 manifest's `conflicts`, which meant something else to its author,
  // starts switching plugins off.
  test('a 1.0 manifest keeps a 1.1 key in extra, unread', () {
    final old = readPluginManifestWith(_manifest('1.0'), _since);
    expect(old.conflicts, isEmpty);
    expect(old.extra['conflicts'], <String>['storm']);
  });

  test('a manifest at the key\'s minor or later reads it', () {
    for (final version in <String>['1.1', '1.4']) {
      final read = readPluginManifestWith(_manifest(version), _since);
      expect(read.conflicts, <String>['storm'], reason: version);
      expect(read.extra.containsKey('conflicts'), isFalse, reason: version);
    }
  });

  test('a later key is never refused, even malformed, in an older '
      'manifest', () {
    final odd = readPluginManifestWith(<String, Object?>{
      ..._manifest('1.0'),
      'conflicts': 7,
    }, _since);
    expect(odd.extra['conflicts'], 7);
    expect(
      () => readPluginManifestWith(<String, Object?>{
        ..._manifest('1.1'),
        'conflicts': 7,
      }, _since),
      throwsA(isA<PluginFormatException>()),
    );
  });

  test('which keys are later, by the declared version', () {
    expect(laterManifestKeys(_manifest('1.0'), '1.0', _since), <String>{
      'conflicts',
    });
    expect(laterManifestKeys(_manifest('1.1'), '1.1', _since), isEmpty);
    expect(laterManifestKeys(_manifest('x'), 'x', _since), isEmpty);
  });

  test('the engine\'s table names only keys the reader knows, after 1.0', () {
    for (final MapEntry(key: key, value: since)
        in PluginManifest.manifestKeysSince.entries) {
      expect(since.compareTo(const PluginApiVersion(1, 0)), greaterThan(0));
      expect(
        PluginManifest.fromJson(<String, Object?>{
          'id': 'p',
          'apiVersion': '1.0',
          key: null,
        }).extra.containsKey(key),
        isTrue,
        reason: key,
      );
    }
  });
}
