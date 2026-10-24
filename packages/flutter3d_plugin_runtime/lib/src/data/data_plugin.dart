import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import '../data_event.dart';
import '../permissions.dart';
import '../sha256.dart';
import '../wasm/wasm.dart';
import '../world_fields.dart' show Fixed16;
import 'data_sections.dart';
import 'expressions.dart';

/// A `.f3dplugin` document that cannot be read, with the sentence that says
/// why.
final class DataPluginFormatException extends Flutter3dFormatException {
  /// A refusal that [message] explains.
  const DataPluginFormatException(this.message);

  @override
  final String message;

  @override
  String toString() => 'DataPluginFormatException: $message';
}

/// A loop phase a data plugin adds.
final class DataPhase {
  /// A phase named [name] of [kind], ordered by [after] and [before]; none
  /// of either by default.
  const DataPhase({
    required this.name,
    required this.kind,
    this.after = const <String>[],
    this.before = const <String>[],
    this.unknown = const <String, Object?>{},
  });

  /// The keys a phase is written with.
  static const Set<String> keys = <String>{'name', 'kind', 'after', 'before'};

  /// The phase's name without the plugin's prefix, which install files it
  /// under: `weather` becomes `<plugin id>.weather`.
  final String name;

  /// [PhaseKind.step] or [PhaseKind.frame].
  final PhaseKind kind;

  /// Phases of the same kind it goes after and before.
  final List<String> after;

  /// Phases of the same kind it goes before.
  final List<String> before;

  /// The keys this build does not read, as the document had them: written
  /// back after its own, so a document a later minor wrote and this one
  /// opened and saved keeps what the later one added here
  /// (`FormatDocument.nestedUnknownIn`).
  final Map<String, Object?> unknown;

  /// The [LoopPhase] of [name] and [kind], as the document names it.
  LoopPhase get phase =>
      kind == PhaseKind.frame ? LoopPhase.frame(name) : LoopPhase.step(name);

  /// The phase as a document writes it: an empty [after] or [before] left
  /// out, and [unknown] written back after its own keys.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'name': name,
    'kind': kind.name,
    if (after.isNotEmpty) 'after': after,
    if (before.isNotEmpty) 'before': before,
  }, unknown);
}

/// An event a data plugin publishes, declared on the bus as
/// `<plugin id>.<name>`.
final class DataEventDeclaration {
  /// An event named [name], with what it means as [description] when the
  /// document says.
  const DataEventDeclaration({
    required this.name,
    this.description,
    this.unknown = const <String, Object?>{},
  });

  /// The keys an event is written with.
  static const Set<String> keys = <String>{'name', 'description'};

  /// The name without the plugin's prefix.
  final String name;

  /// What the event means, for a tool's list; null when the document does
  /// not say.
  final String? description;

  /// The keys this build does not read, as the document had them: written
  /// back after its own, so a document a later minor wrote and this one
  /// opened and saved keeps what the later one added here
  /// (`FormatDocument.nestedUnknownIn`).
  final Map<String, Object?> unknown;

  /// The declaration as a document writes it, with [unknown] written back
  /// after its own keys.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'name': name,
    if (description != null) 'description': description,
  }, unknown);
}

/// One section of a document a registered reader read: the [DataSection]
/// that read it and what its `read` returned.
///
/// A class rather than a record, so a later minor can say more of a read
/// section — where in the document it was, what it required — without
/// breaking the code that reads [reader] and [section].
final class DataPluginSection {
  /// The [section] that [reader] read.
  const DataPluginSection({required this.reader, required this.section});

  /// The subsystem's reader that took the section.
  final DataSection reader;

  /// What [DataSection.read] made of it, which [reader] writes back.
  final Object section;
}

/// A plugin written as data: what a `.f3dplugin` file holds.
///
/// **Decision 4 of `tasks/0.9-plugins.md`: some plugins load while the game
/// runs.** A Dart plugin is compiled into the application. A data plugin is
/// a document an application reads at run time — from its assets, from a
/// mod folder, from a server — and installs through the same host, with the
/// same manifest, the same switch at a step boundary and the same journal.
///
/// **What the runtime reads itself** is what every engine has, a server that
/// replays a run included:
///
/// * `phases` — loop phases, step or frame, ordered by `after`/`before`,
///   added to the loop as `<plugin id>.<name>`;
/// * `events` — the events its systems publish, declared on the bus as
///   `<plugin id>.<name>` ([PluginDataEvent]);
/// * `wasm` — step systems in Wasm under ABI [wasmPluginAbi];
/// * `wasmRender` — render modules in Wasm (ABI 3, [WasmRenderSpec]), each
///   driving one of the document's `renderSteps` frame by frame in an
///   instance of its own, outside the run's state; decoded on every engine,
///   run only on one that draws;
/// * `expressions` — step systems in the expression language
///   ([ExpressionSystemSpec]).
///
/// **Every other section is read by the subsystem that owns it**, through
/// the [DataSectionRegistry] the document is read with ([sections]):
/// `entityKinds` (the kinds a level may name, `flutter3d_sim`'s
/// `entityKindsSection`), `materials` and `renderSteps` (compiled where the
/// backend compiles at run time, `flutter3d_core`'s `renderDataSections`),
/// `effects` (`flutter3d_particles`' `effectsSection`), `physicalMaterials`
/// and `materialPairs` (`flutter3d_matter`'s sections). This package reads
/// none of them and depends on none of those packages, so the interpreter a
/// replaying server steps a module with resolves without the render core.
///
/// A section no registered reader takes is kept as written in [extra] and
/// written back, and [DataPlugin.notes] says it was not read.
///
/// ```json
/// {
///   "format": "f3d.plugin", "version": 4,
///   "manifest": {"id": "gusts", "apiVersion": "1.0", "touches": "simulation"},
///   "phases": [{"name": "weather", "kind": "step",
///               "after": ["physics"], "before": ["fields"]}],
///   "events": [{"name": "gust"}],
///   "wasm": [{"module": "gusts.wasm", "system": "blow", "phase": "weather",
///             "fields": [{"name": "wind", "write": true}],
///             "events": ["gust"]}]
/// }
/// ```
///
/// **Versioned, with the format policy every engine file follows**
/// (decision 8 of `tasks/1.0-stability.md`): the envelope carries the
/// version, a 1.x engine reads every 1.x document through [_migrations], a
/// document from the future is refused with the version that reads it, and
/// keys this build does not know are kept in [extra] and written back.
///
/// **JSON.** A document is written by tools as often as by hand, and the
/// package that reads it runs in a browser and on a server; a YAML front end
/// can come later without the format changing.
final class DataPluginDocument {
  /// A document of [manifest] and what it brings; every list and map is
  /// empty unless given.
  const DataPluginDocument({
    required this.manifest,
    this.phases = const <DataPhase>[],
    this.events = const <DataEventDeclaration>[],
    this.wasm = const <WasmSystemSpec>[],
    this.wasmRender = const <WasmRenderSpec>[],
    this.expressions = const <ExpressionSystemSpec>[],
    this.sections = const <String, DataPluginSection>{},
    this.integrity = const <String, String>{},
    this.extra = const <String, Object?>{},
  });

  /// Reads [text] as a document, or throws a [DataPluginFormatException].
  /// [sections] read what their subsystems own; a section none of them
  /// reads is kept in [extra].
  factory DataPluginDocument.parse(
    String text, {
    DataSectionRegistry? sections,
  }) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DataPluginFormatException('the document is not JSON: ${error.message}'),
        stackTrace,
      );
    }
    if (json is! Map<String, Object?>) {
      throw const DataPluginFormatException('the document is not an object');
    }
    return DataPluginDocument.fromJson(json, sections: sections);
  }

  /// Reads a decoded document, or throws a [DataPluginFormatException] that
  /// says what is wrong and where. [sections] as in [parse].
  factory DataPluginDocument.fromJson(
    Map<String, Object?> document, {
    DataSectionRegistry? sections,
  }) {
    final version = document['version'] ?? document['f3dplugin'];
    if (version is! int || version < 1) {
      throw const DataPluginFormatException(
        'the document has no version in it — neither "version" nor version '
        '1\'s "f3dplugin"',
      );
    }
    // A key the format introduced after this document's version is not the
    // key it means now: the document kept it unread, and it stays in
    // [extra] (`DataSections.runtimeKeysSince`).
    final held = <String, Object?>{
      for (final MapEntry(:key, :value) in document.entries)
        if ((DataSections.runtimeKeysSince[key] ?? 0) > version) key: value,
    };
    // A newer document, another format's or a `requires` this build does
    // not know is refused by the spec; every older one is lifted through
    // [_migrations] before a key is read (decision 8 of
    // `tasks/1.0-stability.md`).
    final json = format.read(
      _withoutUnderstood(<String, Object?>{
        for (final MapEntry(:key, :value) in document.entries)
          if (!held.containsKey(key)) key: value,
      }, sections),
      refuse: DataPluginFormatException.new,
    );
    try {
      return _read(json, sections, held);
    } on DataPluginFormatException {
      rethrow;
    } on Flutter3dFormatException catch (error, stackTrace) {
      // A section's own reader refused — a Wasm system's declaration, an
      // expression system's, the manifest inside the document, a registered
      // section.
      Error.throwWithStackTrace(
        DataPluginFormatException(error.message),
        stackTrace,
      );
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DataPluginFormatException(error.message),
        stackTrace,
      );
    }
  }

  /// Bumped when an existing key changes meaning, with a step in
  /// [_migrations] and a fixture under `test/fixtures/v<N>/`.
  ///
  /// **2 is the format envelope** (`"format": "f3d.plugin", "version": 2`)
  /// in place of version 1's `"f3dplugin": 1`. No section changed meaning;
  /// a build from before looks for its version under `f3dplugin`, so it
  /// refuses a version-2 document as having none rather than misreading it.
  ///
  /// **3 has `expressions` in place of `scripts`**: interpreted Dart gave
  /// way to the expression language, and a version-2 `scripts` entry is read
  /// as an expression system with its `source` kept. A version-2 build
  /// refuses a version-3 document rather than keep its systems unread.
  ///
  /// **4 files a phase under the plugin**, as its events and Wasm systems
  /// already were: a phase named `weather` in `phases` is the loop's
  /// `<id>.weather`, and so is `weather` wherever the document orders a
  /// phase or places a system against one of its own (`after`, `before`,
  /// `wasm[].phase`, `expressions[].phase`). A name that is not one of the
  /// document's phases — the engine's `physics`, another plugin's — is the
  /// loop's name as written. A Wasm system is `<id>.<system>` in the loop,
  /// and a `wasm[].after` or `wasm[].before` that names another of the
  /// document's systems is filed the same way; any other system name is the
  /// loop's as written. In version 3 a phase was the loop's name as
  /// written, a bare one the engine could add in a minor; the lift takes
  /// `<id>.` off a version-3 name that already carried it, so it is not
  /// filed twice. A version-3 build refuses a version-4 document rather
  /// than add its phases under names the plugin does not own.
  static const int formatVersion = 4;

  /// Entry `i` lifts a document from version `i + 1` to `i + 2`. 1 → 2 is the
  /// identity: [FormatSpec.read] has read the version from `f3dplugin`.
  static const List<FormatMigration> _migrations = <FormatMigration>[
    _identity,
    _scriptsToExpressions,
    _ownPhasesBare,
  ];

  /// The data plugin format in the registry: `f3d.plugin`, read from its
  /// own envelope or from version 1's `"f3dplugin": 1`.
  ///
  /// It understands no `requires` of its own: what a document requires is
  /// a registered section's [DataSection.requirement], which the sections a
  /// document is read with answer for ([_withoutUnderstood]).
  static const FormatSpec format = FormatSpec(
    id: 'f3d.plugin',
    version: formatVersion,
    suffixes: <String>['.f3dplugin'],
    fixture: 'test/fixtures/v<N>/glow.f3dplugin',
    migrations: _migrations,
    legacyVersionKey: 'f3dplugin',
  );

  /// The plugin's manifest, under `manifest`.
  final PluginManifest manifest;

  /// The loop phases the plugin adds, in the order the document lists them.
  final List<DataPhase> phases;

  /// The events the plugin publishes, each declared on the bus as
  /// `<plugin id>.<name>` at install.
  final List<DataEventDeclaration> events;

  /// The Wasm step systems, each one module in one step phase.
  final List<WasmSystemSpec> wasm;

  /// The render modules, each driving one of the document's render steps.
  final List<WasmRenderSpec> wasmRender;

  /// The expression systems, each a rule over declared world fields in one
  /// step phase.
  final List<ExpressionSystemSpec> expressions;

  /// The sections a registered reader read, by name: each with the
  /// [DataSection] that read it and what its [DataSection.read] returned.
  final Map<String, DataPluginSection> sections;

  /// The SHA-256 of each file the document fetches from a URL, by the path
  /// it names it with, as 64 lowercase hexadecimal digits: under
  /// `integrity`, for a file no declaration of its own pins — a section's
  /// material, an effect's source. A Wasm module or an expression system
  /// pins its own with `sha256`.
  ///
  /// **A file from a URL is read only as the bytes it was pinned to.** The
  /// server can change it after the plugin was written and granted, so
  /// `DataPluginLoader` refuses a remote file nothing pins and one whose
  /// bytes hash to something else ([pinOf]).
  final Map<String, String> integrity;

  /// Top-level keys this build does not know, kept as they were read.
  final Map<String, Object?> extra;

  /// 3 → 4: a phase of the document's own written as `<id>.<name>`, and
  /// each reference to it, becomes `<name>`, which version 4 files under
  /// `<id>.` at install. Every other name stays as written.
  static Map<String, Object?> _ownPhasesBare(Map<String, Object?> document) {
    final id = switch (document['manifest']) {
      {'id': final String id} => id,
      _ => null,
    };
    final phases = document['phases'];
    if (id == null || phases is! List<Object?>) return document;
    final prefix = '$id.';
    final own = <String>{
      for (final phase in phases)
        if (phase case {'name': final String name}) name,
    };
    Object? bare(Object? name) =>
        name is String && name.startsWith(prefix) && own.contains(name)
        ? name.substring(prefix.length)
        : name;
    Object? names(Object? list) => switch (list) {
      final List<Object?> names => <Object?>[for (final n in names) bare(n)],
      _ => list,
    };
    Object? entries(Object? list, Set<String> keys) => switch (list) {
      final List<Object?> entries => <Object?>[
        for (final entry in entries)
          if (entry is Map<String, Object?>)
            <String, Object?>{
              for (final MapEntry(:key, :value) in entry.entries)
                key: !keys.contains(key)
                    ? value
                    : key == 'after' || key == 'before'
                    ? names(value)
                    : bare(value),
            }
          else
            entry,
      ],
      _ => list,
    };
    return <String, Object?>{
      for (final MapEntry(:key, :value) in document.entries)
        key: switch (key) {
          'phases' => entries(value, const <String>{'name', 'after', 'before'}),
          'wasm' || 'expressions' => entries(value, const <String>{'phase'}),
          _ => value,
        },
    };
  }

  static Map<String, Object?> _identity(Map<String, Object?> document) =>
      document;

  /// 2 → 3: each `scripts` entry becomes an `expressions` entry, its keys as
  /// they were. No script runtime ever shipped, so no script ran; its
  /// declaration (system, phase, fields, events) carries over, and its
  /// `source` is the file its author rewrites in the expression language.
  static Map<String, Object?> _scriptsToExpressions(
    Map<String, Object?> document,
  ) => switch (document['scripts']) {
    null => document,
    final Object? scripts => <String, Object?>{
      for (final MapEntry(:key, :value) in document.entries)
        if (key != 'scripts') key: value,
      'expressions': <Object?>[
        ...switch (document['expressions']) {
          final List<Object?> already => already,
          _ => const <Object?>[],
        },
        ...switch (scripts) {
          final List<Object?> list => list,
          _ => <Object?>[scripts],
        },
      ],
    },
  };

  /// [document] without the `requires` entries a section in [sections]
  /// reads, so [format] refuses only what nothing here understands: a
  /// document requiring a section nobody registered is refused, rather than
  /// installed without it.
  static Map<String, Object?> _withoutUnderstood(
    Map<String, Object?> document,
    DataSectionRegistry? sections,
  ) {
    final understood = <String>{
      for (final name in sections?.names ?? const <String>[])
        ?sections![name]?.requirement,
    };
    return switch (document['requires']) {
      final List<Object?> requires when understood.isNotEmpty =>
        <String, Object?>{
          ...document,
          'requires': <Object?>[
            for (final r in requires)
              if (!understood.contains(r)) r,
          ],
        },
      _ => document,
    };
  }

  /// Every file the document points at, in the order it names them: the
  /// Wasm modules, the expression systems' sources and what the [sections]
  /// name. What a loader reads before anything is installed.
  List<String> get resources => <String>{
    for (final system in wasm) system.module,
    for (final node in wasmRender) node.module,
    for (final system in expressions) ?system.source,
    for (final DataPluginSection(:reader, :section) in sections.values)
      ...reader.resources(section),
  }.toList(growable: false);

  static DataPluginDocument _read(
    Map<String, Object?> json,
    DataSectionRegistry? registry,
    Map<String, Object?> held,
  ) {
    final rawManifest = json['manifest'];
    if (rawManifest is! Map<String, Object?>) {
      throw const DataPluginFormatException('the document has no manifest');
    }
    final manifest = PluginManifest.fromJson(rawManifest);
    final problem = manifest.idProblem;
    if (problem != null) throw DataPluginFormatException(problem);
    final id = manifest.id;
    // A document says what it likes about itself; the engine's rights go
    // to the code the engine ships, never to a file.
    if (manifest.isEngine) {
      throw DataPluginFormatException(
        'the document names its plugin "$id", in the engine\'s own namespace '
        '"${manifest.namespace}"; a data plugin names itself after its '
        'package and is never the engine\'s',
      );
    }

    List<Map<String, Object?>> entries(String key) => switch (json[key]) {
      null => const <Map<String, Object?>>[],
      final List<Object?> list when list.every((e) => e is Map) =>
        <Map<String, Object?>>[
          for (final entry in list) (entry! as Map).cast<String, Object?>(),
        ],
      _ => throw DataPluginFormatException('"$key" is not a list of objects'),
    };
    List<String> names(Map<String, Object?> entry, String key, String what) =>
        switch (entry[key]) {
          null => const <String>[],
          final List<Object?> list when list.every((e) => e is String) =>
            List<String>.unmodifiable(list.cast<String>()),
          _ => throw DataPluginFormatException(
            '$what: "$key" is not a list of names',
          ),
        };
    String text(Map<String, Object?> entry, String key, String what) =>
        switch (entry[key]) {
          final String value when value.isNotEmpty => value,
          _ => throw DataPluginFormatException('$what names no "$key"'),
        };

    final phases = <DataPhase>[
      for (final entry in entries('phases'))
        DataPhase(
          name: text(entry, 'name', 'a phase'),
          kind: switch (entry['kind'] ?? 'step') {
            'step' => PhaseKind.step,
            'frame' => PhaseKind.frame,
            final Object? other => throw DataPluginFormatException(
              'phase "${entry['name']}": kind "$other" is neither step nor '
              'frame',
            ),
          },
          after: names(entry, 'after', 'phase "${entry['name']}"'),
          before: names(entry, 'before', 'phase "${entry['name']}"'),
          unknown: FormatDocument.nestedUnknownIn(entry, known: DataPhase.keys),
        ),
    ];

    final events = <DataEventDeclaration>[
      for (final entry in entries('events'))
        DataEventDeclaration(
          name: text(entry, 'name', 'an event'),
          description: entry['description'] is String
              ? entry['description']! as String
              : null,
          unknown: FormatDocument.nestedUnknownIn(
            entry,
            known: DataEventDeclaration.keys,
          ),
        ),
    ];
    final declared = <String>{for (final event in events) event.name};

    final wasm = <WasmSystemSpec>[
      for (final entry in entries('wasm')) WasmSystemSpec.fromJson(entry),
    ];
    final wasmRender = <WasmRenderSpec>[
      for (final entry in entries('wasmRender')) WasmRenderSpec.fromJson(entry),
    ];
    final driven = <String>{};
    for (final node in wasmRender) {
      if (!driven.add(node.step)) {
        throw DataPluginFormatException(
          'two Wasm render modules drive the render step "${node.step}"; a '
          'step is driven by one',
        );
      }
    }
    // One module is one kind: the bytes a step system steps are never the
    // ones a render node is called with.
    final stepModules = <String>{for (final system in wasm) system.module};
    for (final node in wasmRender) {
      if (stepModules.contains(node.module)) {
        throw DataPluginFormatException(
          '${node.module} is declared under "wasm" and under "wasmRender": a '
          'module is a step module or a render module, and runs in an '
          'instance of its own',
        );
      }
    }
    final expressions = <ExpressionSystemSpec>[
      for (final entry in entries('expressions'))
        ExpressionSystemSpec.fromJson(entry),
    ];
    // An event a system publishes is declared, so a tool listing what the
    // plugin says lists it, and two plugins cannot claim one name.
    void publishesDeclared(String what, List<String> published) {
      for (final event in published) {
        if (!declared.contains(event)) {
          throw DataPluginFormatException(
            '$what publishes "$event", which the document\'s "events" does '
            'not declare',
          );
        }
      }
    }

    for (final system in wasm) {
      publishesDeclared('Wasm system "${system.system}"', system.events);
    }
    for (final system in expressions) {
      publishesDeclared('expression system "${system.system}"', system.events);
    }

    for (final key in json.keys) {
      if (DataSections.reservedKeys.contains(key)) {
        throw DataPluginFormatException(
          'the section "$key" is reserved for a later minor of the engine, '
          'which nothing reads yet; take it out of the document',
        );
      }
    }
    final integrity = switch (json['integrity']) {
      null => const <String, String>{},
      final Map<String, Object?> pins => <String, String>{
        for (final MapEntry(:key, :value) in pins.entries)
          key: value is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(value)
              ? value
              : throw DataPluginFormatException(
                  '"integrity" gives "$key" as "$value", not the SHA-256 of '
                  'its bytes as 64 lowercase hexadecimal digits',
                ),
      },
      final Object? other => throw DataPluginFormatException(
        '"integrity" is a map from a path the document names to its '
        'SHA-256, not "$other"',
      ),
    };
    final context = DataSectionContext(plugin: id);
    final sections = <String, DataPluginSection>{
      for (final key in json.keys)
        if (!DataSections.runtimeKeys.contains(key))
          if (registry?[key] case final DataSection reader)
            key: DataPluginSection(
              reader: reader,
              section: reader.read(
                DataSectionRead(json[key], context: context),
              ),
            ),
    };

    return DataPluginDocument(
      manifest: manifest,
      phases: List<DataPhase>.unmodifiable(phases),
      events: List<DataEventDeclaration>.unmodifiable(events),
      wasm: List<WasmSystemSpec>.unmodifiable(wasm),
      wasmRender: List<WasmRenderSpec>.unmodifiable(wasmRender),
      expressions: List<ExpressionSystemSpec>.unmodifiable(expressions),
      sections: Map<String, DataPluginSection>.unmodifiable(sections),
      integrity: Map<String, String>.unmodifiable(integrity),
      extra: Map<String, Object?>.unmodifiable(<String, Object?>{
        ...held,
        ...FormatDocument.unknownIn(
          json,
          known: <String>{...DataSections.runtimeKeys, ...sections.keys},
          spec: format,
        ),
      }),
    );
  }

  /// The SHA-256 a fetched [path] must hash to, as the document pins it:
  /// its Wasm module's or expression system's own `sha256`, else the
  /// [integrity] entry for it; null when nothing pins it.
  String? pinOf(String path) =>
      <String?>[
        for (final system in wasm)
          if (system.module == path) system.sha256,
        for (final node in wasmRender)
          if (node.module == path) node.sha256,
        for (final system in expressions)
          if (system.source == path) system.sha256,
      ].nonNulls.firstOrNull ??
      integrity[path];

  /// The document as a `.f3dplugin` file writes it: the envelope, with a
  /// `requires` for each read section that asks for one, then [extra], then
  /// its own keys, an empty list left out, then each section as its reader
  /// writes it back.
  Map<String, Object?> toJson() => <String, Object?>{
    ...format.envelope(
      requires: <String>{
        for (final DataPluginSection(:reader) in sections.values)
          ?reader.requirement,
      }.toList(),
    ),
    for (final MapEntry(:key, :value) in extra.entries)
      if (!FormatSpec.envelopeKeys.contains(key)) key: value,
    'manifest': manifest.toJson(),
    if (phases.isNotEmpty)
      'phases': <Object?>[for (final p in phases) p.toJson()],
    if (events.isNotEmpty)
      'events': <Object?>[for (final e in events) e.toJson()],
    if (wasm.isNotEmpty) 'wasm': <Object?>[for (final w in wasm) w.toJson()],
    if (wasmRender.isNotEmpty)
      'wasmRender': <Object?>[for (final r in wasmRender) r.toJson()],
    if (expressions.isNotEmpty)
      'expressions': <Object?>[for (final e in expressions) e.toJson()],
    if (integrity.isNotEmpty) 'integrity': integrity,
    for (final MapEntry(key: name, value: DataPluginSection(:reader, :section))
        in sections.entries)
      name: reader.write(section),
  };
}

/// Where a run-time plugin's own files come from.
///
/// **The plugin's own directory, and nothing beyond it.** A path a document
/// names — `glow.f3dmat`, `systems/push.wasm` — is read through this, and
/// the application decides what backs it: its asset bundle, a mod folder, a
/// download it already made. A path that leaves the directory, or a URL, is
/// not read here at all; it goes through the doors [DataPluginLoader] holds,
/// and only for a plugin that declares the permission and is granted it.
abstract base class PluginSource {
  /// For an application's source, which supplies [read].
  const PluginSource();

  /// The bytes of [path], relative to the plugin's own directory. Throws
  /// when there is no such file.
  Future<Uint8List> read(String path);
}

/// A [PluginSource] over files already in memory: a test, or a plugin an
/// application unpacked itself.
final class MemoryPluginSource extends PluginSource {
  /// A source of [files], keyed by path relative to the plugin's directory
  /// and copied unmodifiable. [read] throws a [DataPluginFormatException]
  /// for a path not among them.
  MemoryPluginSource(Map<String, Uint8List> files)
    : _files = Map<String, Uint8List>.unmodifiable(files);

  final Map<String, Uint8List> _files;

  @override
  Future<Uint8List> read(String path) async =>
      _files[path] ??
      (throw DataPluginFormatException(
        'the plugin names "$path", and it has no such file '
        '(${_files.keys.join(', ')})',
      ));
}

/// Reads `.f3dplugin` documents into plugins, holding the doors beyond a
/// plugin's own files.
///
/// **Permissions are enforced here, where access is handed out** (decision 6
/// of `tasks/0.9-plugins.md`). Before anything is read, every permission the
/// manifest declares must be in [grants]. Then each path the document names
/// is classified:
///
/// * relative and inside the plugin's directory — read from its
///   [PluginSource], with no permission needed;
/// * an `http:` or `https:` URL — needs `network`, declared and granted,
///   and goes through [fetch];
/// * absolute, a `file:` URL, or climbing out with `..` — needs `files`,
///   declared and granted, and goes through [readFile].
///
/// Each refusal is a [PermissionException] naming the plugin, the permission
/// and the path. A Wasm module has no import that reaches either door, and
/// an expression has none to name, so what is checked here is all the reach
/// a data plugin has.
final class DataPluginLoader {
  /// A loader that grants nothing unless [grants] says so, has no door to
  /// the network or the files unless [fetch] or [readFile] is given, and
  /// steps Wasm on the interpreter unless [wasmRuntime] says otherwise.
  const DataPluginLoader({
    this.grants = PluginGrants.none,
    this.fetch,
    this.readFile,
    this.wasmRuntime = WasmRuntime.interpreter,
    this.sections,
  });

  /// The sections beyond the runtime's own that the documents are read
  /// with, each by the subsystem that registered it: the engine's
  /// [DataSectionRegistry]. Without it a document's `materials`, `effects`
  /// or `entityKinds` is kept as written and not read, and a document whose
  /// `requires` names one is refused.
  final DataSectionRegistry? sections;

  /// What the application allows the plugins it loads.
  final PluginGrants grants;

  /// The application's door to the network, for a plugin granted `network`.
  final Future<Uint8List> Function(Uri url)? fetch;

  /// The application's door to its files, for a plugin granted `files`.
  final Future<Uint8List> Function(String path)? readFile;

  /// What steps the plugins' Wasm systems: the interpreter by default, which
  /// is metered and gives one answer on every platform.
  final WasmRuntime wasmRuntime;

  /// Reads [text] and every file it names, and returns the plugin.
  ///
  /// Throws a [DataPluginFormatException] for a document that cannot be
  /// read, a [PermissionException] for a permission not granted or a door not
  /// given, a `WasmException` for a module that is not ABI 1, and lets a
  /// [PluginSource]'s own failure through.
  Future<DataPlugin> load(String text, PluginSource source) async {
    final document = DataPluginDocument.parse(text, sections: sections);
    final manifest = document.manifest;
    final refusal = grants.refusalOf(manifest);
    if (refusal != null) throw PermissionException(refusal);

    final files = <String, Uint8List>{
      for (final path in document.resources)
        path: await _read(manifest, path, source),
    };
    // A file from a URL is read only as the bytes the document pinned: a
    // module by its declaration's `sha256`, anything else by its own or by
    // the document's `integrity`.
    final modules = <String>{
      for (final system in document.wasm) system.module,
      for (final node in document.wasmRender) node.module,
    };
    for (final path in document.resources) {
      final pin = document.pinOf(path);
      if (modules.contains(path)) {
        final refusal = wasmIntegrityRefusal(
          path,
          pin,
          files[path]!,
          plugin: manifest.id,
        );
        if (refusal != null) throw WasmException(refusal);
        continue;
      }
      final refusal = _remoteIntegrityRefusal(
        path,
        pin,
        files[path]!,
        plugin: manifest.id,
      );
      if (refusal != null) throw DataPluginFormatException(refusal);
    }
    String textOf(String path) => utf8.decode(files[path]!);

    // Read before anything is installed, as every other file is: a section
    // whose files do not read refuses the plugin here, not halfway through
    // an install.
    final context = DataSectionContext(plugin: manifest.id, textOf: textOf);
    final Map<String, Object> loaded;
    try {
      loaded = <String, Object>{
        for (final MapEntry(
              key: name,
              value: DataPluginSection(:reader, :section),
            )
            in document.sections.entries)
          name: reader.load(DataSectionLoad(section, context: context)),
      };
    } on Flutter3dFormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DataPluginFormatException(error.message),
        stackTrace,
      );
    }

    return DataPlugin._(
      document,
      <String, WasmModule>{
        for (final system in document.wasm)
          system.system: WasmModule.decode(files[system.module]!),
      },
      wasmRuntime,
      Map<String, Object>.unmodifiable(loaded),
      // Decoded as what their section says they are, on every engine: a
      // render module a server never runs is still refused at load if it
      // is not one.
      <String, WasmModule>{
        for (final node in document.wasmRender)
          node.step: WasmModule.decode(
            files[node.module]!,
            kind: WasmModuleKind.render,
          ),
      },
    );
  }

  /// Whether [host] is this machine, which a plugin being written may fetch
  /// from over plain http.
  static bool _loopback(String host) =>
      host == 'localhost' || host == '127.0.0.1' || host == '::1';

  /// Why the [bytes] fetched for [path] may not be read, or null when they
  /// may: a file from a URL that nothing pins, or whose bytes hash to
  /// something else than [sha256]. A file of the plugin's own is not
  /// checked: it came with the plugin.
  static String? _remoteIntegrityRefusal(
    String path,
    String? sha256,
    Uint8List bytes, {
    required String plugin,
  }) {
    if (!wasmModuleIsRemote(path)) return null;
    if (sha256 == null) {
      return 'plugin "$plugin" fetches $path and pins no SHA-256 for it: a '
          'file from a URL is read only as the bytes it was written against, '
          'named under the document\'s "integrity" (or the declaration\'s '
          '"sha256"), so the server cannot change it under the plugin';
    }
    final found = sha256Hex(bytes);
    if (found != sha256) {
      return 'plugin "$plugin" fetched $path, and the bytes hash to $found '
          'where the document pins $sha256: the file is not the one the '
          'plugin was written against';
    }
    return null;
  }

  Future<Uint8List> _read(
    PluginManifest manifest,
    String path,
    PluginSource source,
  ) {
    final uri = Uri.tryParse(path);
    final scheme = uri?.scheme ?? '';
    if (scheme == 'http' && !_loopback(uri!.host)) {
      throw PermissionException(
        'plugin "${manifest.id}" names $path over plain http, which anybody '
        'on the way can read and answer; a plugin fetches over https, or '
        'from this machine (localhost) while it is being written',
      );
    }
    if (scheme == 'http' || scheme == 'https') {
      grants.require(
        manifest,
        PluginPermission.network,
        forWhat: 'to fetch $path',
      );
      final door = fetch;
      if (door == null) {
        throw PermissionException(
          'plugin "${manifest.id}" is granted network to fetch $path, and the '
          'loader was given no fetch to do it through',
        );
      }
      return door(uri!);
    }
    final outside =
        scheme == 'file' ||
        path.startsWith('/') ||
        path.startsWith(r'\') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
        path.split(RegExp(r'[\\/]')).contains('..');
    if (outside) {
      grants.require(
        manifest,
        PluginPermission.files,
        forWhat: 'to read $path, outside its own directory',
      );
      final door = readFile;
      if (door == null) {
        throw PermissionException(
          'plugin "${manifest.id}" is granted files to read $path, and the '
          'loader was given no readFile to do it through',
        );
      }
      return door(scheme == 'file' ? uri!.toFilePath() : path);
    }
    if (scheme.isNotEmpty) {
      throw DataPluginFormatException(
        'plugin "${manifest.id}" names $path, and "$scheme:" is not a place '
        'a plugin\'s files can be: a path inside its directory, an https '
        'URL or, granted files, a path outside it',
      );
    }
    return source.read(path);
  }
}

/// A plugin read from a `.f3dplugin` document, with every file it named
/// already in memory.
///
/// Installed like any `Flutter3dPlugin`: through the engine's host, at a step
/// boundary, switched off by withdrawing what it registered. Its install is
/// synchronous because the loader read everything first; a material or a
/// render step then arrives asynchronously from the device and draws from
/// the frame after.
///
/// **Under a `Flutter3dView` it needs nothing else.** The view hands its
/// loop run-time shaders built for the device it opened (`flutter3d_app`'s
/// `Flutter3dEngine.runtimeShaders`), so a plugin in
/// `PluginSettings.plugins` compiles its materials and render steps where
/// the backend can, and says in their statuses why where it cannot.
///
/// [save] and [restore] carry the state its Wasm systems keep outside the
/// world, for an application's snapshot and for the debug double-step
/// check, which must cover everything a step system writes.
final class DataPlugin extends Flutter3dPlugin {
  DataPlugin._(
    this.document,
    this._modules,
    this._wasmRuntime,
    this._sections,
    this._renderModules,
  );

  /// The document it was read from.
  final DataPluginDocument document;

  /// Each Wasm system's module, decoded, by system name.
  final Map<String, WasmModule> _modules;

  /// Each render module, decoded as one, by the render step it drives.
  final Map<String, WasmModule> _renderModules;

  /// The render nodes the last install made, by the step each drives: what
  /// the render step section ran. Empty on an engine that draws nothing.
  final Map<String, WasmRenderNode> _renderNodes = <String, WasmRenderNode>{};

  /// The render modules the last install runs, by the render step each
  /// drives; empty on an engine that draws nothing.
  Map<String, WasmRenderNode> get renderNodes =>
      Map<String, WasmRenderNode>.unmodifiable(_renderNodes);

  final WasmRuntime _wasmRuntime;

  /// Each registered section of [document], as its reader loaded it, by
  /// name.
  final Map<String, Object> _sections;

  final List<WasmSystem> _wasmSystems = <WasmSystem>[];
  final List<String> _notes = <String>[];

  @override
  PluginManifest get manifest => document.manifest;

  /// What the last install left out and why: a section no subsystem read,
  /// and what a section's own install left out (materials or effects on an
  /// engine that draws nothing, what an effect asked for that this build
  /// does not do). A plugin list shows these beside the plugin.
  List<String> get notes => List<String>.unmodifiable(_notes);

  @override
  void install(PluginHost host) {
    _wasmSystems.clear();
    _renderNodes.clear();
    _notes.clear();
    final id = manifest.id;

    if (document.expressions.isNotEmpty) {
      // Refused whole, before anything is registered: a simulation missing
      // one of its systems would replay as another simulation.
      throw PluginException(
        'plugin "$id" brings the expression systems '
        '${document.expressions.map((s) => s.system).join(', ')}, and this '
        'build of flutter3d_plugin_runtime reads them but evaluates no '
        'expression language; write the system in Wasm, or install the '
        'plugin on a build that evaluates them',
      );
    }
    // A phase of the document's own is filed under the plugin, wherever it
    // is named; any other is the loop's name as written.
    final own = <String>{for (final phase in document.phases) phase.name};
    String inLoop(String phase) => own.contains(phase) ? '$id.$phase' : phase;
    for (final phase in document.phases) {
      host.loop.addPhase(
        phase.kind == PhaseKind.frame
            ? LoopPhase.frame(inLoop(phase.name))
            : LoopPhase.step(inLoop(phase.name)),
        after: phase.after.map(inLoop).toList(),
        before: phase.before.map(inLoop).toList(),
      );
    }
    for (final event in document.events) {
      host.events.declare<PluginDataEvent>(
        '$id.${event.name}',
        description: event.description,
        codec: PluginDataEvent.codecFor('$id.${event.name}'),
      );
    }
    // So is a system of its own, which a Wasm system orders itself against
    // by the name the document gives it; another's is the loop's name.
    final ownSystems = <String>{for (final spec in document.wasm) spec.system};
    String systemInLoop(String system) =>
        ownSystems.contains(system) ? '$id.$system' : system;
    for (final spec in document.wasm) {
      _wasmSystems.add(
        installWasmSystem(
          host,
          WasmSystemSpec(
            module: spec.module,
            system: spec.system,
            phase: inLoop(spec.phase),
            after: spec.after.map(systemInLoop).toList(),
            before: spec.before.map(systemInLoop).toList(),
            fields: spec.fields,
            events: spec.events,
            limits: spec.limits,
          ),
          _modules[spec.system]!,
          runtime: _wasmRuntime,
        ),
      );
    }
    // What its systems keep outside the world is part of the loop's
    // snapshots, under the plugin's id: a rewind, a rollback and the
    // double-step check cover a module's memory as they cover the world.
    if (_wasmSystems.isNotEmpty) {
      host.maybeRegistry<SnapshotRegistry>()?.add(
        SnapshotPart.of(
          id: id,
          // 2: a module's globals by export name, its own under `internal`,
          // and the runtime that ran it; a build that reads 1 refuses it.
          version: 2,
          capture: save,
          restore: (context) {
            final data = context.data;
            if (data is Map) restore(data.cast<String, Object?>());
          },
          digest: () => _digestOf(<String, Object?>{
            for (final system in _wasmSystems) system.name: system.digestible(),
          }),
        ),
      );
    }
    _installSections(host);
  }

  /// Hands each registered section to the subsystem that read it, through
  /// the plugin's view of the host, so switching the plugin off takes out
  /// what each installed; and notes every section nobody read.
  void _installSections(PluginHost host) {
    final id = manifest.id;
    for (final name in document.extra.keys) {
      if (FormatSpec.envelopeKeys.contains(name)) continue;
      _notes.add(
        'section "$name" kept and not read: no subsystem this plugin was '
        'loaded with reads it',
      );
    }
    // A trigger naming one of the plugin's own events means the name it is
    // declared under on the bus; any other name is the engine's or another
    // plugin's, as written.
    final declared = <String>{for (final event in document.events) event.name};
    // A render module runs only where a frame is drawn, in an instance of
    // its own, made here so switching the plugin off and on starts it from
    // the beginning as a step system's module starts.
    final draws = host.backend != null;
    if (draws) {
      for (final spec in document.wasmRender) {
        _renderNodes[spec.step] = WasmRenderNode(
          spec,
          _renderModules[spec.step]!,
          plugin: id,
          runtime: _wasmRuntime,
        );
      }
    }
    final asked = <String>{};
    final context = DataSectionContext(
      plugin: id,
      eventName: (event) => declared.contains(event) ? '$id.$event' : event,
      numbersOf: numbersOfDataEvent,
      note: _notes.add,
      renderProgram: (step) {
        final node = _renderNodes[step];
        if (node != null) asked.add(step);
        return node;
      },
    );
    for (final MapEntry(key: name, value: DataPluginSection(:reader))
        in document.sections.entries) {
      reader.install(
        DataSectionInstall(_sections[name]!, host: host, context: context),
      );
    }
    for (final spec in document.wasmRender) {
      if (asked.contains(spec.step)) continue;
      if (draws && document.sections.containsKey('renderSteps')) {
        // A module driving nothing would be a frame's worth of work for no
        // picture, and the document's mistake on every engine that draws.
        throw PluginException(
          'plugin "$id": its Wasm render module ${spec.module} drives the '
          'render step "${spec.step}", which its "renderSteps" does not have',
        );
      }
      _notes.add(
        draws
            ? 'Wasm render module ${spec.module} not run: no section this '
                  'plugin was loaded with installs render steps'
            : 'Wasm render module ${spec.module} not run: this engine draws '
                  'nothing',
      );
    }
  }

  /// The numbers a [PluginDataEvent] carries, each read as [Fixed16]: what
  /// a module that wants its events placed publishes, a position first and
  /// then a direction. Null for any other event.
  static List<double>? numbersOfDataEvent(BusEvent event) => switch (event) {
    PluginDataEvent(:final values) => List<double>.unmodifiable(
      values.map(Fixed16.toDouble),
    ),
    _ => null,
  };

  /// FNV-1a over [document] written as JSON, as an unsigned 32-bit number:
  /// the same on the VM and in a browser, whose integers are doubles, since
  /// every product stays under 2^53.
  static int _digestOf(Object? document) {
    var hash = 0x811C9DC5;
    for (final byte in utf8.encode(jsonEncode(document))) {
      final mixed = (hash ^ byte) & 0xFFFFFFFF;
      // × 16777619, which is 2^24 + 403, kept to 32 bits.
      hash = (mixed * 403 + ((mixed & 0xFF) << 24)) % 0x100000000;
    }
    return hash;
  }

  /// The state its systems keep outside the world, by system name.
  Map<String, Object?> save() => <String, Object?>{
    for (final system in _wasmSystems) system.name: system.save(),
  };

  /// Puts back what [save] returned. A system [state] does not name keeps
  /// what it has.
  void restore(Map<String, Object?> state) {
    for (final system in _wasmSystems) {
      final saved = state[system.name];
      if (saved is Map<String, Object?>) system.restore(saved);
    }
  }
}
