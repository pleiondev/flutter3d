import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

/// The sections data plugins may have beyond the runtime's own, filled by
/// the subsystems that read them: the slot [DataSectionRegistry] names.
///
/// One per engine, handed to the loop among its registries and to the
/// [DataPluginLoader] that reads documents for it:
///
/// ```dart
/// final sections = DataSections(<DataSection>[
///   entityKindsSection,        // flutter3d_sim
///   ...renderDataSections,     // flutter3d_core: materials, renderSteps
///   effectsSection,            // flutter3d_particles
///   physicalMaterialsSection,  // flutter3d_matter
///   materialPairsSection,      // flutter3d_matter
/// ]);
/// final loader = DataPluginLoader(sections: sections);
/// ```
///
/// A section registered by a compiled plugin goes again when the plugin is
/// switched off; a document read after that keeps the section as written
/// and does not read it.
final class DataSections extends DataSectionRegistry {
  /// A registry holding [sections], registered by the application.
  DataSections([Iterable<DataSection> sections = const <DataSection>[]]) {
    sections.forEach(add);
  }

  /// The keys of a `.f3dplugin` document the runtime reads itself, which no
  /// section may take: the envelope of version 1, the manifest, and what
  /// every engine has, a replaying server included (the loop's phases, the
  /// bus, and the step systems in Wasm and in the expression language), the
  /// render modules in Wasm, which it decodes and runs for the section that
  /// draws, and the `integrity` its loader pins remote files by.
  static const Set<String> runtimeKeys = <String>{
    'f3dplugin',
    'manifest',
    'phases',
    'events',
    'wasm',
    'wasmRender',
    'expressions',
    'integrity',
  };

  /// The format version each of [runtimeKeys] was introduced in: a key is
  /// read only from a document whose version is at least its number.
  ///
  /// **What keeps an old document's junk from gaining a meaning.** A
  /// document of version 2 that happened to carry an `expressions` key
  /// kept it unread, as it keeps every key it does not know; read as the
  /// key version 3 introduced, it would start running rules nobody wrote
  /// for it. So the copy in a document older than the key stays in
  /// `DataPluginDocument.extra`, written back as it was. A key a later
  /// version introduces is added here with that version.
  static const Map<String, int> runtimeKeysSince = <String, int>{
    'f3dplugin': 1,
    'manifest': 1,
    'phases': 1,
    'events': 1,
    'wasm': 1,
    'expressions': 3,
    'wasmRender': 4,
    'integrity': 4,
  };

  /// The names of the engine's own sections in 1.0, bare as they were
  /// written, which no later minor adds to.
  ///
  /// **A section the engine adds after 1.0 is `f3d.<name>`.** A bare key in
  /// a document is a key the document's author chose, kept unread by an
  /// engine with no section for it; were a later engine to read a new bare
  /// section, it would read every such key an older document carried, with
  /// whatever it meant to its author, and an application's own section of
  /// that name would stop registering. A plugin's section is in its
  /// namespace already.
  static const Set<String> engineSectionNames = <String>{
    'entityKinds',
    'materials',
    'renderSteps',
    'bindings',
    'pipeline',
    'lightTypes',
    'lodTables',
    'effects',
    'physicalMaterials',
    'materialPairs',
    'editor',
  };

  /// The prefix of every section the engine adds after 1.0
  /// ([engineSectionNames]).
  static const String enginePrefix = 'f3d.';

  /// The keys of a `.f3dplugin` document reserved for a later minor, which
  /// a document is refused for and no section may take: `vertexLayouts`,
  /// the vertex layouts of a plugin's own, which nothing of the engine
  /// binds yet.
  ///
  /// **Refused rather than kept.** An unknown key is kept and ignored; one
  /// the engine will give a meaning would then change what a plugin that
  /// already carries it draws, in a minor. The minor that gives a key its
  /// meaning takes it out of this set, which refuses nothing that read.
  static const Set<String> reservedKeys = <String>{'vertexLayouts'};

  final List<DataSection> _sections = <DataSection>[];

  @override
  Registration add(DataSection section) => _register(section, null);

  Registration _register(DataSection section, PluginScope? scope) {
    final name = section.name;
    if (runtimeKeys.contains(name) || FormatSpec.envelopeKeys.contains(name)) {
      throw ArgumentError.value(
        name,
        'section',
        'is a key the runtime reads itself; a section takes a name of its own',
      );
    }
    if (reservedKeys.contains(name)) {
      throw ArgumentError.value(
        name,
        'section',
        'is reserved for a later minor of the engine; a section takes a name '
            'of its own',
      );
    }
    // A section's name is a key of the document, which the engine's own
    // sections share: a plugin's is in its namespace (D23).
    if (scope?.manifest.nameProblem(name, what: 'the data section')
        case final problem?) {
      throw PluginException(problem);
    }
    if (this[name] != null) {
      throw NameTakenException(
        name,
        what: 'the data section',
        detail: 'one name is one section in one engine',
      );
    }
    _sections.add(section);
    final registration = Registration(() => _sections.remove(section));
    scope?.track(registration);
    return registration;
  }

  @override
  DataSection? operator [](String name) =>
      _sections.where((DataSection s) => s.name == name).firstOrNull;

  @override
  List<String> get names =>
      List<String>.unmodifiable(<String>[for (final s in _sections) s.name]);

  @override
  DataSectionRegistry forPlugin(PluginScope scope) =>
      _PluginSections(this, scope);
}

/// [DataSections] as one plugin sees it: what it registers is tracked by its
/// scope, and goes when the plugin is switched off.
final class _PluginSections extends DataSectionRegistry {
  const _PluginSections(this._sections, this._scope);

  final DataSections _sections;
  final PluginScope _scope;

  @override
  Registration add(DataSection section) => _sections._register(section, _scope);

  @override
  DataSection? operator [](String name) => _sections[name];

  @override
  List<String> get names => _sections.names;

  @override
  DataSectionRegistry forPlugin(PluginScope scope) =>
      _sections.forPlugin(scope);
}
