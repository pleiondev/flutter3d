/// The plugins this editor installs, and the registries they fill:
/// [EditorPieces] for the inspector, the palette, the commands, the gizmos,
/// the importers and the asset browser (with the hints it brings along),
/// [EditorPanels] for the panels and docks, [McpTools] for an agent, and
/// [Decoders] for the models the viewport reads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart' show Decoders;
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_widgets/flutter3d_editor_widgets.dart'
    show EditorPanels;
import 'package:flutter3d_mcp/project_tools.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:flutter3d_sim/data_plugins.dart' show entityKindsSection;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show EngineLoop, EntityKinds, InputState;

import '../plugins.g.dart';

/// What the editor's plugins brought, and the host they were installed in.
///
/// **An [EngineLoop] that never steps is the host.** The plugin host belongs
/// to the loop, and the editor has no simulation to run; its loop is built,
/// installs the plugins into the registries handed to it, and is left alone.
/// A plugin that only adds editor pieces, panels, tools or decoders is
/// complete there. One that adds systems has them registered and never run,
/// which is what an editor that does not play wants of it — Play runs the
/// game in a process of its own.
///
/// **The compiled ones and the project's.** [installedPlugins] is what
/// `lib/plugins.g.dart` says this application's dependencies declare
/// (`flutter3d plugins` writes it); a list passed to [EditorPlugins.new]
/// replaces it, as decision 3 of the plugin plan has it. Beside them come
/// the data plugins of the project the open level belongs to, the
/// `.f3dplugin` documents under its `assets/plugins` ([forProject]), read
/// with their `editor:` and `entityKinds:` sections: a Dart plugin is code
/// and can only be compiled in, while a data plugin is a file the editor
/// reads like the level.
///
/// **A Dart plugin the project installs is named, not installed.** The
/// released editor was built without the project's code; what it can read
/// is the project's generated `lib/plugins.g.dart`, and each plugin there
/// that is not compiled into this editor is said in [notes] and kept in
/// [uncompiled], with [rebuild] the commands that build an editor with them.
/// Its data plugins need nothing of the sort: they and their Wasm modules
/// install from the files when a level of the project opens.
///
/// **A plugin that will not install leaves the editor without plugins, not
/// without an editor.** A render-step plugin asks for a registry this host
/// does not have — the editor's renderer is made after a device is, long
/// after this — and the host refuses it by throwing. That is caught here,
/// kept in [refusal] for the console to say, and the editor goes on with the
/// registries empty. A data plugin that does not read is left out alone,
/// and [notes] says why.
final class EditorPlugins {
  /// The registries of [plugins], or of the discovered ones when null, with
  /// the [project]'s data plugins after them; [notes] are said about data
  /// plugins that did not read.
  factory EditorPlugins({
    List<Flutter3dPlugin>? plugins,
    List<Flutter3dPlugin> project = const <Flutter3dPlugin>[],
    List<String> notes = const <String>[],
    List<MarkedPlugin> uncompiled = const <MarkedPlugin>[],
    String? rebuild,
  }) {
    final given = <Flutter3dPlugin>[
      ...plugins ?? installedPlugins.plugins,
      ...project,
    ];
    final registries = _Registries();
    try {
      return EditorPlugins._(
        registries,
        loop: _host(registries, given),
        refusal: null,
        notes: notes,
        uncompiled: uncompiled,
        rebuild: rebuild,
      );
    } on Object catch (error) {
      // Fresh registries: the refused install may have added to these.
      return EditorPlugins.none(
        refusal: '$error',
        notes: notes,
        uncompiled: uncompiled,
        rebuild: rebuild,
      );
    }
  }

  /// No plugins at all, with [refusal] saying why when it is not by choice.
  factory EditorPlugins.none({
    String? refusal,
    List<String> notes = const <String>[],
    List<MarkedPlugin> uncompiled = const <MarkedPlugin>[],
    String? rebuild,
  }) {
    final registries = _Registries();
    return EditorPlugins._(
      registries,
      loop: _host(registries, const <Flutter3dPlugin>[]),
      refusal: refusal,
      notes: notes,
      uncompiled: uncompiled,
      rebuild: rebuild,
    );
  }

  EditorPlugins._(
    _Registries registries, {
    required this.loop,
    required this.refusal,
    required List<String> notes,
    required List<MarkedPlugin> uncompiled,
    required this.rebuild,
  }) : pieces = registries.pieces,
       panels = registries.panels,
       tools = registries.tools,
       decoders = registries.decoders,
       entityKinds = registries.entityKinds,
       notes = List<String>.unmodifiable(notes),
       uncompiled = List<MarkedPlugin>.unmodifiable(uncompiled);

  /// The compiled plugins and the data plugins of the project whose root is
  /// [root], read through [listFiles] and [readBytes]; the compiled ones
  /// alone when [root] is null.
  ///
  /// [listFiles] answers the files under a directory, relative to it.
  /// [platform] is what `flutter build` builds in [rebuild]: `macos`,
  /// `windows`, `linux` or `web`.
  static Future<EditorPlugins> forProject(
    String? root, {
    required List<String> Function(String directory) listFiles,
    required Future<Uint8List> Function(String path) readBytes,
    List<Flutter3dPlugin>? plugins,
    String platform = 'macos',
  }) async {
    if (root == null) return EditorPlugins(plugins: plugins);
    final files = listFiles(root);
    Future<String?> textOf(String path) async => files.contains(path)
        ? utf8.decode(await readBytes('$root/$path'), allowMalformed: true)
        : null;
    final read =
        await ProjectPluginLoader(
          DataPluginLoader(
            sections: DataSections(<DataSection>[
              editorSection,
              entityKindsSection,
            ]),
          ),
        ).load(
          root: root,
          documents: projectPluginPaths(files),
          read: readBytes,
          pluginsFile: await textOf(projectPluginsFile),
          compiled: plugins ?? installedPlugins.plugins,
        );
    final rebuild = read.uncompiled.isEmpty
        ? null
        : rebuildCommand(
            read.uncompiled,
            root: root,
            project: _nameOf(await textOf('pubspec.yaml')),
            platform: platform,
          );
    return EditorPlugins(
      plugins: plugins,
      project: read.data,
      notes: <String>[
        for (final note in read.notes) 'plugins: $note',
        for (final missing in read.uncompiled) _uncompiledNote(missing),
        ?rebuild,
      ],
      uncompiled: read.uncompiled,
      rebuild: rebuild,
    );
  }

  /// The project's generated plugins file, relative to its root: the Dart
  /// plugins it installs, as its last build wrote them.
  static const String projectPluginsFile = 'lib/plugins.g.dart';

  /// The commands that build this editor with [missing], the Dart plugins of
  /// the project at [root], named [project] in its pubspec, for [platform].
  ///
  /// Run in the editor's own directory (`apps/flutter3d_editor`): each
  /// package is added as a dependency — the project's own by its path — and
  /// a plugin of the project's own, which no dependency's marker declares,
  /// is added under the editor's `flutter3d_plugins: with:`; then
  /// `flutter3d plugins` writes the editor's `lib/plugins.g.dart` and the
  /// build compiles them in.
  static String rebuildCommand(
    List<MarkedPlugin> missing, {
    required String root,
    required String? project,
    required String platform,
  }) {
    final packages = <String>{for (final m in missing) m.package};
    final own = <MarkedPlugin>[
      for (final m in missing)
        if (m.package == project) m,
    ];
    final adds = <String>[
      for (final package in packages)
        package == project ? "'$package:{\"path\":\"$root\"}'" : package,
    ];
    return <String>[
      'plugins: to build an editor with them, in apps/flutter3d_editor:',
      '  flutter pub add ${adds.join(' ')}',
      if (own.isNotEmpty) ...<String>[
        '  and in its pubspec.yaml, under flutter3d_plugins: with:',
        for (final m in own) '    - $m',
      ],
      '  flutter3d plugins',
      '  flutter build $platform',
    ].join('\n');
  }

  /// What the console says of [missing], a Dart plugin this editor lacks.
  static String _uncompiledNote(MarkedPlugin missing) =>
      'plugins: $missing is Dart, and this editor was built without it; '
      'build one with it to use it here';

  /// The `name:` of a pubspec's [text], or null without one.
  static String? _nameOf(String? text) => text == null
      ? null
      : RegExp(r'^name:\s*(\S+)', multiLine: true).firstMatch(text)?.group(1);

  static EngineLoop _host(_Registries registries, List<Flutter3dPlugin> all) =>
      EngineLoop(
        input: InputState(),
        registries: <PluginRegistry>[
          registries.pieces,
          registries.panels,
          registries.tools,
          registries.decoders,
          registries.entityKinds,
        ],
        plugins: all,
      );

  /// The inspector's components and hints, the palette's entries, the
  /// commands, the gizmos, the importers and the asset browser's entries the
  /// plugins brought.
  final EditorPieces pieces;

  /// The panels and docks the plugins brought.
  final EditorPanels panels;

  /// The plugins' MCP tools, for a server started beside the editor as its
  /// `projectTools`.
  final McpTools tools;

  /// The model and material decoders and the asset sources the plugins
  /// brought, which every model the viewport reads goes through.
  final Decoders decoders;

  /// The entity kinds the plugins declare for the game — a data plugin's
  /// `entityKinds:` among them — which a game's plugin needs a place for to
  /// install here at all, though the editor places by its hints.
  final EntityKinds entityKinds;

  /// The host the plugins are installed in; see the class's doc.
  final EngineLoop loop;

  /// Why no plugin was installed, or null when every one that could run did.
  final String? refusal;

  /// What reading the project's data plugins said, a line each: which were
  /// read, and which were left out and why.
  final List<String> notes;

  /// The Dart plugins the project's `lib/plugins.g.dart` installs that this
  /// editor was built without; see the class's doc.
  final List<MarkedPlugin> uncompiled;

  /// The commands that build an editor with [uncompiled], or null when
  /// nothing is missing.
  final String? rebuild;

  /// Every installed plugin and whether it is on, for the console.
  List<PluginStatus> get statuses => loop.plugins.statuses;
}

final class _Registries {
  final EditorPieces pieces = EditorPieces();
  final EditorPanels panels = EditorPanels();
  final McpTools tools = McpTools();
  final Decoders decoders = Decoders();
  final EntityKinds entityKinds = EntityKinds();
}
