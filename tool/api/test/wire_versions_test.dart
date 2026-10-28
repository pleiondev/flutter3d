import 'dart:io';

import 'package:api_snapshot/api_snapshot.dart';
import 'package:test/test.dart';

import '../../structure/api.dart';
import 'wire_versions.dart';

/// The newest `vX.Y.Z` tag, in semver's order, or null in a clone without
/// tags.
String? _newestTag(Directory root) {
  final listed = Process.runSync('git', <String>[
    'tag',
    '--list',
    'v*',
  ], workingDirectory: root.path);
  if (listed.exitCode != 0) return null;
  final tags =
      <String>[
        for (final line in (listed.stdout as String).split('\n'))
          if (parseVersion(line.trim().replaceFirst('v', '')) != null)
            line.trim(),
      ]..sort(
        (String a, String b) =>
            compareVersionTexts(b.substring(1), a.substring(1))!,
      );
  return tags.firstOrNull;
}

String? _show(Directory root, String tag, String path) {
  final shown = Process.runSync('git', <String>[
    'show',
    '$tag:$path',
  ], workingDirectory: root.path);
  return shown.exitCode == 0 ? shown.stdout as String : null;
}

const String _server = 'server s\n  schema 1.0.0\n';
const String _tool = 'tool s/go\n  says Goes.\n';

WireSurface _at(Map<String, String> snapshots, [String vm = '1.0.0']) =>
    (snapshots: snapshots, vmSchemaVersion: vm);

void main() {
  group('the rule', () {
    test('a tool added under the same schema version is named', () {
      final problems = wireVersionProblems(
        released: _at(<String, String>{'p/api/p.mcp': _server}),
        now: _at(<String, String>{'p/api/p.mcp': '$_server\n$_tool'}),
      );
      expect(problems.single, contains('`s`'));
      expect(problems.single, contains('not a minor past 1.0.0'));
    });

    test('a patch is not a minor', () {
      expect(
        wireVersionProblems(
          released: _at(<String, String>{'p/api/p.mcp': _server}),
          now: _at(<String, String>{
            'p/api/p.mcp': '${_server.replaceFirst('1.0.0', '1.0.1')}\n$_tool',
          }),
        ),
        hasLength(1),
      );
    });

    test('a tool added with the minor moved passes', () {
      expect(
        wireVersionProblems(
          released: _at(<String, String>{'p/api/p.mcp': _server}),
          now: _at(<String, String>{
            'p/api/p.mcp': '${_server.replaceFirst('1.0.0', '1.1.0')}\n$_tool',
          }),
        ),
        isEmpty,
      );
    });

    test('a new parameter or a new extension in any .vm moves the one VM '
        'number', () {
      final released = _at(<String, String>{
        'a/api/a.vm': 'extension ext.flutter3d.a.go\n',
        'b/api/b.vm': 'extension ext.flutter3d.b.go\n',
      });
      final grown = <String, String>{
        'a/api/a.vm': 'extension ext.flutter3d.a.go\n  last bool\n',
        'b/api/b.vm':
            'extension ext.flutter3d.b.go\n\nextension ext.flutter3d.b.stop\n',
      };
      final problems = wireVersionProblems(released: released, now: _at(grown));
      expect(problems.single, contains('vmSchemaVersion'));
      expect(problems.single, contains('2 changes'));
      expect(
        wireVersionProblems(released: released, now: _at(grown, '1.1.0')),
        isEmpty,
      );
    });

    test('a removed extension needs the major', () {
      expect(
        wireVersionProblems(
          released: _at(<String, String>{
            'a/api/a.vm': 'extension ext.flutter3d.a.go\n',
          }),
          now: _at(<String, String>{'a/api/a.vm': ''}, '1.1.0'),
        ).single,
        contains('not a major past 1.0.0'),
      );
    });

    test('a surface new since the release promised nothing', () {
      expect(
        wireVersionProblems(
          released: _at(const <String, String>{}),
          now: _at(<String, String>{'p/api/p.mcp': '$_server\n$_tool'}),
        ),
        isEmpty,
      );
    });

    test('reads the VM number from the library and from a snapshot', () {
      expect(
        vmSchemaVersionIn("const String vmSchemaVersion = '1.1.0';"),
        '1.1.0',
      );
      expect(
        vmSchemaVersionIn("const String vmSchemaVersion = '1.0.0'\n"),
        '1.0.0',
      );
    });
  });

  // The repository against its newest release tag: every MCP server's
  // schema version and `vmSchemaVersion` moved a minor past what the tag
  // announced when its snapshot gained entries, a major when it lost any.
  //
  // Mutation: set `vmSchemaVersion` back to the tag's number, or a server's
  // schema constant back to its tag's, and this names it.
  test('every wire number moved with its snapshot since the last release', () {
    final root = repositoryRootFrom(Directory.current);
    final tag = _newestTag(root);
    if (tag == null) {
      markTestSkipped('no release tag in this clone');
      return;
    }
    final released = <String, String>{};
    final now = <String, String>{};
    for (final MapEntry(key: name, value: home) in repositoryPackages(
      root,
    ).entries) {
      if (!isPublished(home)) continue;
      final relative = home.path.substring(root.path.length + 1);
      for (final suffix in <String>['mcp', 'vm']) {
        final path = '$relative/api/$name.$suffix';
        final file = File('${root.path}/$path');
        final then = _show(root, tag, path);
        if (then == null || !file.existsSync()) continue;
        released[path] = then;
        now[path] = file.readAsStringSync();
      }
    }
    const library = 'packages/flutter3d_plugin_api/lib/src/vm_extensions.dart';
    final vmThen = vmSchemaVersionIn(_show(root, tag, library) ?? '');
    final vmNow = vmSchemaVersionIn(
      File('${root.path}/$library').readAsStringSync(),
    );
    expect(vmNow, isNotNull, reason: 'vmSchemaVersion is declared in $library');
    expect(
      wireVersionProblems(
        released: _at(released, vmThen ?? vmNow!),
        now: _at(now, vmNow!),
        release: tag,
      ),
      isEmpty,
    );
  });
}
