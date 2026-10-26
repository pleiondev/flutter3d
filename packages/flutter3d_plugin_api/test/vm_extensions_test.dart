/// The engine's VM service extensions: the door the engine registers its
/// own through is not the public library's, and the application's view
/// keeps out of the engine's areas.
///
///     dart test test/vm_extensions_test.dart
///
/// Mutation: export `registerFlutter3dExtension` from the public library
/// again, or drop the area check from the application's view — an
/// application takes `ext.flutter3d.render.capture2`, and the minor that
/// adds it stops at start with a name taken.
library;

import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/internal.dart' as engine;
import 'package:test/test.dart';

Future<developer.ServiceExtensionResponse> _answer(
  String method,
  Map<String, String> parameters,
) async =>
    developer.ServiceExtensionResponse.result(jsonEncode(<String, Object?>{}));

void main() {
  test('the public library does not hand out the engine\'s door', () {
    final library = File('lib/flutter3d_plugin_api.dart').readAsStringSync();
    expect(
      library,
      contains(
        "export 'src/vm_extensions.dart' hide registerFlutter3dExtension;",
      ),
    );
    expect(
      File('lib/internal.dart').readAsStringSync(),
      contains('show registerFlutter3dExtension'),
    );
  });

  test('the application\'s view keeps out of the engine\'s areas', () {
    final extensions = VmExtensions();
    for (final name in <String>[
      'ext.flutter3d.render.capture2',
      'ext.flutter3d.f3d.scene.tree',
      'ext.flutter3d.timeline.rewind',
      'ext.flutter3d.flutter3d_post.bloom',
    ]) {
      expect(
        () => extensions.add(name, _answer),
        throwsA(
          isA<ArgumentError>().having(
            (e) => '${e.message}',
            'message',
            contains('engine'),
          ),
        ),
        reason: name,
      );
    }
    final registration = extensions.add('ext.flutter3d.my_game.score', _answer);
    addTearDown(registration.cancel);
  });

  // A tool finds the extensions a game offers by listing them, so the ones
  // added since rc.2 left the number where rc.2 published it; it moves when
  // an extension rc.2 had changes, and this expectation moves with it.
  //
  // Mutation: raise `vmSchemaVersion` to 1.1.0 for a new extension again.
  test('a new extension leaves the schema version where rc.2 put it', () {
    final published =
        File(
          '../../tool/api/baseline/v1.0.0-rc.2/flutter3d_plugin_api.api',
        ).readAsLinesSync().singleWhere(
          (line) => line.startsWith('const String vmSchemaVersion '),
        );
    expect(published, "const String vmSchemaVersion = '1.0.0'");
    expect(vmSchemaVersion, '1.0.0');
  });

  test('the engine registers its own areas through the internal library', () {
    final registration = engine.registerFlutter3dExtension(
      'ext.flutter3d.render.vmTestOnly',
      _answer,
    );
    addTearDown(registration.cancel);
  });
}
