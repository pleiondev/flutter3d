import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import 'data/data_plugin.dart';

/// One plugin class a project's generated `lib/plugins.g.dart` installs:
/// the [package] whose pubspec marks it, the [import] it is reached
/// through, and the [className].
///
/// **What a host built without the project can know of its Dart plugins.**
/// A Dart plugin is code, compiled into whatever runs it; a host that was
/// built elsewhere — the released editor, a player — cannot install one,
/// but it can read the file `flutter3d plugins` and every build write, and
/// say which of the project's plugins it lacks.
final class MarkedPlugin {
  /// The class [className] of [package], imported from [import].
  const MarkedPlugin({
    required this.package,
    required this.import,
    required this.className,
  });

  /// The package whose pubspec marks it, or the project's own for one its
  /// `flutter3d_plugins: with:` adds.
  final String package;

  /// The `package:` import the class is reached through.
  final String import;

  /// The class.
  final String className;

  /// The plugins a generated `lib/plugins.g.dart` installs, in its order.
  ///
  /// Read off the shape the build writes — an `import '…' as pN;` per
  /// library and a `PluginGroup.marked('<package>', pN.<Class>(…))` per
  /// plugin — and nothing else; a file in another shape reads as no plugins.
  static List<MarkedPlugin> readPluginsFile(String text) {
    final imports = <String, String>{
      for (final match in _importLine.allMatches(text))
        match.group(2)!: match.group(1)!,
    };
    return <MarkedPlugin>[
      for (final match in _markedEntry.allMatches(text))
        if (imports[match.group(2)!] case final String import)
          MarkedPlugin(
            package: match.group(1)!,
            import: import,
            className: match.group(3)!,
          ),
    ];
  }

  static final RegExp _importLine = RegExp(
    r"""^import '([^']+)' as (p\d+);""",
    multiLine: true,
  );

  static final RegExp _markedEntry = RegExp(
    r"""PluginGroup\.marked\(\s*'([^']+)',\s*(p\d+)\.(\w+)\(""",
  );

  @override
  String toString() => '$import#$className';
}

/// What [ProjectPluginLoader.load] read from a project.
final class ProjectPlugins {
  /// The [data] plugins read, the [notes] said about each document, and
  /// the Dart plugins the host was built without ([uncompiled]).
  const ProjectPlugins({
    this.data = const <DataPlugin>[],
    this.notes = const <String>[],
    this.uncompiled = const <MarkedPlugin>[],
  });

  /// The project's data plugins that read, in the order their documents
  /// were named, each with its Wasm modules decoded.
  final List<DataPlugin> data;

  /// A line per document: which read, with how many Wasm modules, and which
  /// were left out and why.
  final List<String> notes;

  /// The Dart plugins the project's `lib/plugins.g.dart` installs that
  /// are not among the host's compiled ones: a host that wants them is
  /// built again with them.
  final List<MarkedPlugin> uncompiled;
}

/// Reads a project's plugins into a host that was not built for it.
///
/// **The data plugins install; the Dart ones are named.** Each `.f3dplugin`
/// document is read with [loader], its own files — Wasm modules, materials,
/// a section's sources — from beside it, so a project's data plugins and
/// their modules install in a host that has never seen the project, with
/// no build. A document that does not read is left out alone, with a note.
/// A Dart plugin cannot arrive that way; the project's generated plugins
/// file says which it installs, and each one the host was not compiled with
/// comes back in [ProjectPlugins.uncompiled].
final class ProjectPluginLoader {
  /// A loader that reads each document with [loader]: its grants, its doors
  /// and the sections the host reads.
  const ProjectPluginLoader(this.loader);

  /// What each document is read with.
  final DataPluginLoader loader;

  /// Reads [documents], paths relative to the project's [root], through
  /// [read], which answers a path under [root]; and compares the plugins
  /// [pluginsFile] (the text of the project's `lib/plugins.g.dart`, when it
  /// has one) installs with the host's [compiled] ones.
  Future<ProjectPlugins> load({
    required String root,
    required List<String> documents,
    required Future<Uint8List> Function(String path) read,
    String? pluginsFile,
    Iterable<Flutter3dPlugin> compiled = const <Flutter3dPlugin>[],
  }) async {
    final data = <DataPlugin>[];
    final notes = <String>[];
    for (final path in documents) {
      final slash = path.lastIndexOf('/');
      final directory = slash < 0 ? root : '$root/${path.substring(0, slash)}';
      try {
        final plugin = await loader.load(
          utf8.decode(await read('$root/$path')),
          _BesideSource((String file) => read('$directory/$file')),
        );
        data.add(plugin);
        final modules =
            plugin.document.wasm.map((s) => s.module).toSet().length +
            plugin.document.wasmRender.length;
        notes.add(switch (modules) {
          0 => '$path read',
          1 => '$path read, with 1 Wasm module',
          _ => '$path read, with $modules Wasm modules',
        });
      } on Object catch (error) {
        notes.add('$path left out — $error');
      }
    }
    return ProjectPlugins(
      data: List<DataPlugin>.unmodifiable(data),
      notes: List<String>.unmodifiable(notes),
      uncompiled: pluginsFile == null
          ? const <MarkedPlugin>[]
          : uncompiledOf(MarkedPlugin.readPluginsFile(pluginsFile), compiled),
    );
  }

  /// Those of [declared] that none of [compiled] is.
  ///
  /// A compiled plugin is the declared one when its class has the declared
  /// name and its package — as `PluginGroup.marked` noted it, or the
  /// declared one for a plugin nobody marked — is the declared package.
  /// **A build that renames classes** (a minified web build, where every
  /// name reads `minified:…`) cannot be matched by name, so there a
  /// package's compiled plugins count for as many of its declared ones.
  static List<MarkedPlugin> uncompiledOf(
    List<MarkedPlugin> declared,
    Iterable<Flutter3dPlugin> compiled,
  ) {
    final all = compiled.toList();
    if (all.isNotEmpty &&
        all.every((p) => '${p.runtimeType}'.startsWith('minified:'))) {
      final spare = <String, int>{};
      for (final plugin in all) {
        final package = PluginGroup.packageOf(plugin);
        if (package != null) spare[package] = (spare[package] ?? 0) + 1;
      }
      final missing = <MarkedPlugin>[];
      for (final m in declared) {
        final left = spare[m.package] ?? 0;
        if (left > 0) {
          spare[m.package] = left - 1;
        } else {
          missing.add(m);
        }
      }
      return List<MarkedPlugin>.unmodifiable(missing);
    }
    final have = <(String, String)>{
      for (final plugin in all)
        (PluginGroup.packageOf(plugin) ?? '', '${plugin.runtimeType}'),
    };
    return List<MarkedPlugin>.unmodifiable(<MarkedPlugin>[
      for (final m in declared)
        if (!have.contains((m.package, m.className)) &&
            !have.contains(('', m.className)))
          m,
    ]);
  }
}

/// A document's own files, read from beside it.
final class _BesideSource extends PluginSource {
  const _BesideSource(this._read);

  final Future<Uint8List> Function(String path) _read;

  @override
  Future<Uint8List> read(String path) => _read(path);
}
