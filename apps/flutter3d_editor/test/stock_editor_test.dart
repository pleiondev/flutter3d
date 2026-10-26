/// The released editor opens a project it was not built for: its data
/// plugins and their Wasm modules are installed from the files, and each
/// Dart plugin is named as needing an editor built with it, with the
/// command that builds one.
///
///     flutter test test/stock_editor_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_editor/src/document_events.dart';
import 'package:flutter3d_editor/src/editor_log.dart';
import 'package:flutter3d_editor/src/editor_plugins.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart' show Editing;
import 'package:flutter3d_plugin_api/editor.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _text(String text) => Uint8List.fromList(utf8.encode(text));

/// A Wasm module of ABI 1 whose step does nothing.
final Uint8List _still = Uint8List.fromList(<int>[
  0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x01, 0x0a, 0x02, 0x60, //
  0x00, 0x01, 0x7f, 0x60, 0x02, 0x7f, 0x7f, 0x00, 0x03, 0x03, 0x02, 0x00,
  0x01, 0x07, 0x16, 0x02, 0x07, 0x66, 0x33, 0x64, 0x5f, 0x61, 0x62, 0x69,
  0x00, 0x00, 0x08, 0x66, 0x33, 0x64, 0x5f, 0x73, 0x74, 0x65, 0x70, 0x00,
  0x01, 0x0a, 0x09, 0x02, 0x04, 0x00, 0x41, 0x01, 0x0b, 0x02, 0x00, 0x0b,
]);

/// A project on no disk, named `harbour`: a data plugin with a Wasm system
/// and an entity kind, and the plugins file its build wrote for a Dart
/// plugin of a dependency and one of its own.
final Map<String, Uint8List> _project = <String, Uint8List>{
  '/game/pubspec.yaml': _text('name: harbour\n'),
  '/game/assets/plugins/tides/tides.f3dplugin': _text(
    jsonEncode(<String, Object?>{
      'format': 'f3d.plugin',
      'version': DataPluginDocument.formatVersion,
      'manifest': <String, Object?>{
        'id': 'tides',
        'apiVersion': '1.0',
        'touches': 'simulation',
      },
      'phases': <Object?>[
        <String, Object?>{'name': 'tide'},
      ],
      'wasm': <Object?>[
        <String, Object?>{
          'module': 'systems/tide.wasm',
          'system': 'rise',
          'phase': 'tide',
        },
      ],
      'entityKinds': <Object?>[
        <String, Object?>{'type': 'tides.buoy'},
      ],
      'editor': <String, Object?>{
        'entityKinds': <Object?>[
          <String, Object?>{'type': 'tides.buoy', 'label': 'Buoy'},
        ],
      },
    }),
  ),
  '/game/assets/plugins/tides/systems/tide.wasm': _still,
  '/game/lib/plugins.g.dart': _text('''
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:trails/trails.dart' as p0;
import 'package:harbour/gulls.dart' as p1;

PluginGroup get installedPlugins => PluginGroup(<Flutter3dPlugin>[
  PluginGroup.marked('trails', p0.TrailsPlugin()),
  PluginGroup.marked('harbour', p1.GullsPlugin()),
]);
'''),
};

List<String> _filesUnder(String directory) => <String>[
  for (final path in _project.keys)
    if (path.startsWith('$directory/')) path.substring(directory.length + 1),
]..sort();

Future<Uint8List> _read(String path) async =>
    _project[path] ?? (throw StateError('no $path'));

/// A compiled plugin of the name the project's file gives `trails`'s.
final class TrailsPlugin extends Flutter3dPlugin {
  @override
  PluginManifest get manifest => PluginManifest(
    id: 'trails',
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {}
}

/// A compiled plugin that keeps what it hears, `<event> <path>`.
final class _Hearing extends Flutter3dPlugin {
  _Hearing(this.heard);

  final List<String> heard;

  @override
  PluginManifest get manifest => PluginManifest(
    id: 'acme.hearing',
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {
    host.maybeRegistry<EditorEventRegistry>()?.listen(
      (EditorEvent event) => heard.add('$event'),
    );
  }
}

void main() {
  test('a project\'s data plugin installs with its Wasm module', () async {
    final plugins = await EditorPlugins.forProject(
      '/game',
      listFiles: _filesUnder,
      readBytes: _read,
      plugins: const <Flutter3dPlugin>[],
    );
    // Mutation: read the editor's own sections only, so the document's
    // Wasm system is never decoded and the note says no module.
    expect(plugins.statuses.map((s) => s.manifest.id), <String>['tides']);
    // Mutation: leave the host without `EntityKinds`, so a game's data
    // plugin, whose kinds the game's levels place, refuses to install.
    expect(plugins.statuses.single.enabled, isTrue);
    expect(plugins.entityKinds.registry()['tides.buoy'], isNotNull);
    expect(
      plugins.notes,
      contains(
        'plugins: assets/plugins/tides/tides.f3dplugin read, with 1 Wasm '
        'module',
      ),
    );
    expect(plugins.pieces.paletteEntries.single.type, 'tides.buoy');
    expect(plugins.loop.systemsIn(const LoopPhase.step('tides.tide')), <String>[
      'tides.rise',
    ]);
  });

  test('a Dart plugin is named with the command that builds it in', () async {
    final plugins = await EditorPlugins.forProject(
      '/game',
      listFiles: _filesUnder,
      readBytes: _read,
      plugins: <Flutter3dPlugin>[PluginGroup.marked('trails', TrailsPlugin())],
      platform: 'macos',
    );
    // Mutation: drop the plugins file, so a project's Dart plugin is not
    // mentioned at all.
    expect(plugins.uncompiled.map((m) => '$m'), <String>[
      'package:harbour/gulls.dart#GullsPlugin',
    ]);
    final command = plugins.rebuild!;
    // The project's own package by its path, and its plugin added by name,
    // since no dependency marks it.
    expect(command, contains('flutter pub add \'harbour:{"path":"/game"}\''));
    expect(command, contains('package:harbour/gulls.dart#GullsPlugin'));
    expect(command, contains('flutter3d plugins'));
    expect(command, contains('flutter build macos'));
    expect(
      plugins.notes.where(
        (n) => n.startsWith(
          'plugins: package:harbour/gulls.dart#GullsPlugin is Dart',
        ),
      ),
      hasLength(1),
    );
    expect(plugins.notes.last, command);
    // Mutation: name every Dart plugin, compiled in or not.
    expect(plugins.notes.where((n) => n.contains('TrailsPlugin')), isEmpty);
  });

  test('a dependency\'s plugin is added as the dependency', () {
    final command = EditorPlugins.rebuildCommand(
      const <MarkedPlugin>[
        MarkedPlugin(
          package: 'trails',
          import: 'package:trails/trails.dart',
          className: 'TrailsPlugin',
        ),
      ],
      root: '/game',
      project: 'harbour',
      platform: 'windows',
    );
    // Mutation: add every package by path, the project's root.
    expect(command, contains('flutter pub add trails'));
    expect(command, isNot(contains('with:')));
    expect(command, contains('flutter build windows'));
  });

  // Mutation: swap the plugins under the open document without a word, so
  // the set installed again never hears what is open.
  test('plugins installed again hear the open document open', () {
    final first = <String>[];
    final second = <String>[];
    final level = Editing.parse(
      '{"version": 1, "brushes": [], "lights": [], "entities": []}',
      path: '/game/assets/levels/harbour.json',
    );
    DocumentEvents(log: EditorLog())
      ..plugins = EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(first)])
      ..open(level)
      ..reinstall(EditorPlugins(plugins: <Flutter3dPlugin>[_Hearing(second)]));
    expect(first, <String>[
      'document.opened /game/assets/levels/harbour.json',
      'document.closed /game/assets/levels/harbour.json',
    ]);
    expect(second, <String>[
      'document.opened /game/assets/levels/harbour.json',
    ]);
  });
}
