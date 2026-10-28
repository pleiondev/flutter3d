/// `f3d.pipeline`: a frame's pipeline written down — its anchors, its nodes
/// with what each reads, writes and keeps, the steps switched off and the
/// settings slots it reads (D44).
library;

import 'dart:convert';

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show BackendId;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show DocumentFormatException, FormatDocument, FormatMigration, FormatSpec;

import 'engine_words.dart';

/// The `f3d.pipeline` version this build writes and the newest it reads.
///
/// **Version 2 names the engine's anchors, resources and steps `f3d.<name>`**
/// (`f3d.after_bloom`, `f3d.scene_color`, `f3d.color_grade`), as every
/// other registration carries its namespace. A version 1 document reads,
/// its words renamed on the way in ([engineWordFor]); this build writes
/// only the new ones.
const int pipelineVersion = 2;

/// `f3d.pipeline` in the format registry.
const FormatSpec pipelineFormat = FormatSpec(
  id: 'f3d.pipeline',
  version: pipelineVersion,
  suffixes: <String>['.pipeline.json'],
  fixture: 'test/fixtures/v<N>/standard.pipeline.json',
  migrations: <FormatMigration>[_engineWords],
  understands: <String>{pipelineConditionsRequirement},
);

/// The `requires` entry of a pipeline with a condition: a node's `when` or
/// an `offWhen` list. Written only when the document has one, so a reader
/// from before conditions refuses that pipeline, naming it, instead of
/// running the conditional node in every frame and the switched-off steps
/// in all of them.
const String pipelineConditionsRequirement = 'f3d.pipeline.when';

/// Version 1 to 2: every anchor, resource and step a document names, in
/// the engine's `f3d.` words. Node names are what the frame reports and
/// stay as they are.
Map<String, Object?> _engineWords(Map<String, Object?> document) {
  Object? words(Object? value) => switch (value) {
    final List<Object?> list => <Object?>[
      for (final word in list) word is String ? engineWordFor(word) : word,
    ],
    _ => value,
  };
  Object? word(Object? value) => value is String ? engineWordFor(value) : value;
  Object? each(Object? entries, Map<String, Object?> Function(Map) lift) =>
      switch (entries) {
        final List<Object?> list => <Object?>[
          for (final entry in list) entry is Map ? lift(entry) : entry,
        ],
        _ => entries,
      };
  return <String, Object?>{
    ...document,
    if (document.containsKey('anchors'))
      'anchors': each(
        document['anchors'],
        (Map anchor) => <String, Object?>{
          ...anchor.cast<String, Object?>(),
          if (anchor.containsKey('after')) 'after': word(anchor['after']),
        },
      ),
    if (document.containsKey('nodes'))
      'nodes': each(
        document['nodes'],
        (Map node) => <String, Object?>{
          ...node.cast<String, Object?>(),
          if (node.containsKey('anchor')) 'anchor': word(node['anchor']),
          if (node.containsKey('step')) 'step': word(node['step']),
          for (final key in const <String>[
            'reads',
            'optionalReads',
            'writes',
            'keeps',
          ])
            if (node.containsKey(key)) key: words(node[key]),
        },
      ),
    if (document.containsKey('off')) 'off': words(document['off']),
  };
}

/// What a `when:` of a pipeline is asked about: the frame's quality tier,
/// its backend, and the view it draws through — the tags that view carries
/// and the eye it is.
///
/// A renderer answers for its own frames (`RendererSteps.pipelineFacts`); a
/// tool asks about a frame it does not draw by making one, as
/// `flutter3d pipeline check` does per backend.
final class PipelineFacts {
  /// The facts of a frame at effect [tier], on [backend], through a view
  /// tagged [tags] that is [eye].
  const PipelineFacts({
    this.tier = 0,
    this.backend,
    this.tags = const <String>{},
    this.eye,
  });

  /// The effect tier the frame is drawn at, `QualitySetting.tier`: nought
  /// for every effect as asked, up to three.
  final int tier;

  /// The backend the frame is drawn on; null where nobody knows, and then a
  /// condition on the backend does not hold.
  final BackendId? backend;

  /// The tags of the view the frame is drawn through
  /// (`CameraViewSettings.tags`): `mirror`, `minimap`, `editor`, whatever a
  /// project calls its views.
  final Set<String> tags;

  /// Which eye of a stereo pair the view is (`CameraViewSettings.eye`),
  /// `left` or `right`; null for a view that is no eye.
  final String? eye;

  /// These facts with the given ones replaced; [clearBackend] and
  /// [clearEye] set those back to null.
  PipelineFacts copyWith({
    int? tier,
    BackendId? backend,
    Set<String>? tags,
    String? eye,
    bool clearBackend = false,
    bool clearEye = false,
  }) => PipelineFacts(
    tier: tier ?? this.tier,
    backend: clearBackend ? null : backend ?? this.backend,
    tags: tags ?? this.tags,
    eye: clearEye ? null : eye ?? this.eye,
  );

  @override
  String toString() =>
      'PipelineFacts(tier $tier, ${backend ?? 'no backend'}, '
      'tags {${tags.join(', ')}}, ${eye ?? 'no eye'})';
}

/// A pipeline's `when:` — on a node, and on an entry of `offWhen` — saying
/// for which frames it holds.
///
/// ```json
/// "when": {"tier": [2, 3], "backend": ["webgl", "impeller"]}
/// ```
///
/// Each key narrows: a condition holds for a frame whose facts match every
/// key it has, and a key matches when the frame's fact is one of its
/// values. `tier` lists `QualitySetting.tier`s, `backend` `BackendId`s,
/// `view` the tags of a view (`CameraViewSettings.tags`; any one of them
/// matches), `eye` `left` and `right`. A value may be written alone instead
/// of in a list. A condition with no key holds always.
///
/// **A key this build does not know makes the condition not hold**, and is
/// kept through a save. A later minor's narrower condition — on a platform,
/// say — then switches its node on nowhere here rather than everywhere: a
/// conditional pass is left out where the reader cannot tell it belongs.
///
/// **Optional fields of version 2, and required when used**: a pipeline
/// with a condition is written with [pipelineConditionsRequirement] in its
/// `requires`, so a reader from before conditions refuses it rather than
/// running the node in every frame.
final class PipelineCondition {
  /// A condition matching the frames whose tier is one of [tiers], whose
  /// backend one of [backends], whose view carries one of [viewTags] and
  /// is one of [eyes]; an empty set does not narrow.
  const PipelineCondition({
    this.tiers = const <int>{},
    this.backends = const <BackendId>{},
    this.viewTags = const <String>{},
    this.eyes = const <String>{},
    this.unknown = const <String, Object?>{},
  });

  /// Reads the `when:` object [json] of [what]; throws a
  /// [DocumentFormatException] for a value of the wrong type.
  factory PipelineCondition.fromJson(Object? json, String what) {
    if (json is! Map || !json.keys.every((k) => k is String)) {
      throw DocumentFormatException('$what: "when" is not an object');
    }
    final map = json.cast<String, Object?>();
    List<Object?> listed(String key) => switch (map[key]) {
      null => const <Object?>[],
      final List<Object?> list => list,
      final Object single => <Object?>[single],
    };
    Set<String> words(String key) => <String>{
      for (final value in listed(key))
        value is String && value.isNotEmpty
            ? value
            : throw DocumentFormatException(
                '$what: "when.$key" lists $value, which is not a name',
              ),
    };
    return PipelineCondition(
      tiers: Set<int>.unmodifiable(<int>{
        for (final value in listed('tier'))
          value is int
              ? value
              : throw DocumentFormatException(
                  '$what: "when.tier" lists $value, which is not a tier',
                ),
      }),
      backends: Set<BackendId>.unmodifiable(<BackendId>{
        for (final name in words('backend')) BackendId(name),
      }),
      viewTags: Set<String>.unmodifiable(words('view')),
      eyes: Set<String>.unmodifiable(words('eye')),
      unknown: FormatDocument.nestedUnknownIn(map, known: keys),
    );
  }

  /// The keys a condition is written with; any other was written by a later
  /// minor, is kept in [unknown], and makes the condition not hold.
  static const Set<String> keys = <String>{'tier', 'backend', 'view', 'eye'};

  /// The effect tiers it holds at; empty for any.
  final Set<int> tiers;

  /// The backends it holds on; empty for any.
  final Set<BackendId> backends;

  /// The view tags one of which the view must carry; empty for any view.
  final Set<String> viewTags;

  /// The eyes it holds for; empty for any view, an eye or not.
  final Set<String> eyes;

  /// The keys this build does not read, as the file had them.
  final Map<String, Object?> unknown;

  /// Whether this condition holds for a frame with [facts].
  bool holdsFor(PipelineFacts facts) =>
      unknown.isEmpty &&
      (tiers.isEmpty || tiers.contains(facts.tier)) &&
      (backends.isEmpty ||
          (facts.backend != null && backends.contains(facts.backend))) &&
      (viewTags.isEmpty || viewTags.any(facts.tags.contains)) &&
      (eyes.isEmpty || (facts.eye != null && eyes.contains(facts.eye)));

  /// Whether the condition reads anything about the view, which a frame of
  /// several views answers once for each.
  bool get readsView => viewTags.isNotEmpty || eyes.isNotEmpty;

  /// The condition as written under `when`, its sets sorted so a save is
  /// stable.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    if (tiers.isNotEmpty) 'tier': tiers.toList()..sort(),
    if (backends.isNotEmpty)
      'backend': <String>[for (final id in backends) id.name]..sort(),
    if (viewTags.isNotEmpty) 'view': viewTags.toList()..sort(),
    if (eyes.isNotEmpty) 'eye': eyes.toList()..sort(),
  }, unknown);

  @override
  String toString() => 'PipelineCondition(${jsonEncode(toJson())})';
}

/// An entry of a pipeline's `offWhen`: [steps] switched off in the frames
/// [when] holds for, beside the `off` list every frame switches off.
///
/// ```json
/// "offWhen": [{"when": {"tier": [2, 3]}, "off": ["f3d.ambient_occlusion"]}]
/// ```
final class PipelineStepsOff {
  /// [steps], by name, off where [when] holds.
  const PipelineStepsOff({
    required this.when,
    required this.steps,
    this.unknown = const <String, Object?>{},
  });

  /// The keys an entry is written with.
  static const Set<String> keys = <String>{'when', 'off'};

  /// For which frames the steps are off.
  final PipelineCondition when;

  /// The render steps it switches off, by name.
  final List<String> steps;

  /// The entry's keys this build does not read, as the file had them.
  final Map<String, Object?> unknown;

  /// The entry as written in the document's `offWhen` list.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'when': when.toJson(),
    'off': steps,
  }, unknown);
}

/// An anchor a pipeline adds: a plugin's own, standing right after another.
final class PipelineAnchor {
  /// An anchor called [name] standing right after [after].
  const PipelineAnchor({required this.name, required this.after});

  /// The anchor's name, `<namespace>.<name>`.
  final String name;

  /// The anchor it stands right after, by name: the engine's or another
  /// added one.
  final String after;

  /// The anchor as written in the document's `anchors` list.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'after': after,
  };
}

/// One node of a pipeline: where it stands, what it touches, and — for a
/// node of a plugin's own — which kind makes it.
final class PipelineNode {
  /// A node called [name] at [anchor]; not the engine's, and touching and
  /// ordered against nothing, unless told otherwise.
  const PipelineNode({
    required this.name,
    required this.anchor,
    this.kind,
    this.engine = false,
    this.step,
    this.reads = const <String>[],
    this.optionalReads = const <String>[],
    this.writes = const <String>[],
    this.keeps = const <String>[],
    this.after = const <String>[],
    this.before = const <String>[],
    this.options = const <String, Object?>{},
    this.when,
    this.unknown = const <String, Object?>{},
  });

  /// The keys a node is written with; any other a node has was written by a
  /// later minor and is kept in [unknown].
  static const Set<String> keys = <String>{
    'name',
    'anchor',
    'kind',
    'engine',
    'step',
    'reads',
    'optionalReads',
    'writes',
    'keeps',
    'after',
    'before',
    'options',
    'when',
  };

  /// The node's name, as the frame reports it.
  final String name;

  /// The anchor it stands at, by name.
  final String anchor;

  /// For a node a plugin adds, the kind that makes it — a
  /// `PipelineNodeKind`'s name; null for the engine's own nodes, which the
  /// renderer makes.
  final String? kind;

  /// Whether this is one of the engine's own passes. Written by the
  /// renderer when it describes its frame; a document applied to a renderer
  /// places none of them — they stand where the engine puts them — and an
  /// engine node it names that the renderer does not have is refused.
  final bool engine;

  /// The render step the node belongs to, by name, or null.
  final String? step;

  /// What the node reads, by resource name.
  final List<String> reads;

  /// What it reads when the frame produces it.
  final List<String> optionalReads;

  /// What it writes fresh this frame.
  final List<String> writes;

  /// What it maintains across frames.
  final List<String> keeps;

  /// Nodes at the same anchor it runs after, by name.
  final List<String> after;

  /// Nodes at the same anchor it runs before, by name.
  final List<String> before;

  /// What the [kind] is handed to make the node: its own settings, by name.
  final Map<String, Object?> options;

  /// For which frames the node runs ([PipelineCondition]); null for every
  /// frame. A node whose condition does not hold for a frame is inactive in
  /// it, and in a frame of several views runs for the views it holds for.
  final PipelineCondition? when;

  /// The node's keys this build does not read, as the file had them: written
  /// back after the node's own, so a pipeline a later minor wrote and this
  /// one opened and saved keeps what the later one added to its nodes
  /// (`FormatDocument.nestedUnknownIn`).
  final Map<String, Object?> unknown;

  /// The node as written in the document's `nodes` list: empty lists and
  /// unset fields left out, [unknown] written back after.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'name': name,
    'anchor': anchor,
    'kind': ?kind,
    if (engine) 'engine': true,
    'step': ?step,
    if (reads.isNotEmpty) 'reads': reads,
    if (optionalReads.isNotEmpty) 'optionalReads': optionalReads,
    if (writes.isNotEmpty) 'writes': writes,
    if (keeps.isNotEmpty) 'keeps': keeps,
    if (after.isNotEmpty) 'after': after,
    if (before.isNotEmpty) 'before': before,
    if (options.isNotEmpty) 'options': options,
    if (when case final condition?) 'when': condition.toJson(),
  }, unknown);
}

/// A frame's pipeline, written down (D44): what a renderer describes of its
/// own frame (`Renderer.describePipeline`), what an editor edits, what a
/// `.f3dplugin`'s `pipeline:` section brings, and what
/// `RendererSteps.fromDocument` applies.
///
/// **The standard pipeline is one of these** — the fixture
/// `test/fixtures/v1/standard.pipeline.json` is the engine's frame as the
/// renderer describes it — so a pipeline of one's own is that file edited,
/// and the two can be compared line by line.
final class PipelineDocument extends FormatDocument {
  /// A pipeline adding [anchors] and [nodes] and switching off [stepsOff],
  /// and [stepsOffWhen] where each holds; empty unless given.
  PipelineDocument({
    this.name,
    this.anchors = const <PipelineAnchor>[],
    this.nodes = const <PipelineNode>[],
    this.stepsOff = const <String>[],
    this.settings = const <String>[],
    this.stepsOffWhen = const <PipelineStepsOff>[],
    super.unknown,
  });

  /// Reads a document, lifted from any earlier version, or throws a
  /// [DocumentFormatException] saying what is wrong.
  factory PipelineDocument.fromJson(Map<String, Object?> json) {
    final document = pipelineFormat.read(
      json,
      refuse: DocumentFormatException.new,
    );
    List<Map<String, Object?>> entries(String key) => switch (document[key]) {
      null => const <Map<String, Object?>>[],
      final List<Object?> list when list.every((e) => e is Map) =>
        <Map<String, Object?>>[
          for (final entry in list) (entry! as Map).cast<String, Object?>(),
        ],
      _ => throw DocumentFormatException('"$key" is not a list of objects'),
    };
    List<String> names(Object? value, String what) => switch (value) {
      null => const <String>[],
      final List<Object?> list when list.every((e) => e is String) =>
        List<String>.unmodifiable(list.cast<String>()),
      _ => throw DocumentFormatException('$what is not a list of names'),
    };
    String text(Map<String, Object?> entry, String key, String what) =>
        switch (entry[key]) {
          final String value when value.isNotEmpty => value,
          _ => throw DocumentFormatException('$what names no "$key"'),
        };
    return PipelineDocument(
      name: document['name'] as String?,
      anchors: List<PipelineAnchor>.unmodifiable(<PipelineAnchor>[
        for (final entry in entries('anchors'))
          PipelineAnchor(
            name: text(entry, 'name', 'an anchor'),
            after: text(entry, 'after', 'an anchor'),
          ),
      ]),
      nodes: List<PipelineNode>.unmodifiable(<PipelineNode>[
        for (final entry in entries('nodes'))
          () {
            final name = text(entry, 'name', 'a node');
            final what = 'node "$name"';
            return PipelineNode(
              name: name,
              anchor: text(entry, 'anchor', what),
              kind: entry['kind'] as String?,
              engine: entry['engine'] == true,
              step: entry['step'] as String?,
              reads: names(entry['reads'], '$what: "reads"'),
              optionalReads: names(
                entry['optionalReads'],
                '$what: "optionalReads"',
              ),
              writes: names(entry['writes'], '$what: "writes"'),
              keeps: names(entry['keeps'], '$what: "keeps"'),
              after: names(entry['after'], '$what: "after"'),
              before: names(entry['before'], '$what: "before"'),
              options: switch (entry['options']) {
                null => const <String, Object?>{},
                final Map<Object?, Object?> map
                    when map.keys.every((k) => k is String) =>
                  Map<String, Object?>.unmodifiable(
                    map.cast<String, Object?>(),
                  ),
                _ => throw DocumentFormatException(
                  '$what: "options" is not an object',
                ),
              },
              when: switch (entry['when']) {
                null => null,
                final Object condition => PipelineCondition.fromJson(
                  condition,
                  what,
                ),
              },
              unknown: FormatDocument.nestedUnknownIn(
                entry,
                known: PipelineNode.keys,
              ),
            );
          }(),
      ]),
      stepsOff: names(document['off'], '"off"'),
      settings: names(document['settings'], '"settings"'),
      stepsOffWhen: List<PipelineStepsOff>.unmodifiable(<PipelineStepsOff>[
        for (final (index, entry) in entries('offWhen').indexed)
          PipelineStepsOff(
            when: PipelineCondition.fromJson(
              entry['when'] ?? const <String, Object?>{},
              'offWhen entry $index',
            ),
            steps: names(entry['off'], 'offWhen entry $index: "off"'),
            unknown: FormatDocument.nestedUnknownIn(
              entry,
              known: PipelineStepsOff.keys,
            ),
          ),
      ]),
      unknown: FormatDocument.unknownIn(
        document,
        known: _known,
        spec: pipelineFormat,
      ),
    );
  }

  /// Reads [text], a whole `.pipeline.json` file.
  factory PipelineDocument.parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (error, stack) {
      Error.throwWithStackTrace(
        DocumentFormatException('a pipeline is not JSON: ${error.message}'),
        stack,
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const DocumentFormatException('a pipeline is a JSON object');
    }
    return PipelineDocument.fromJson(decoded);
  }

  static const Set<String> _known = <String>{
    'name',
    'anchors',
    'nodes',
    'off',
    'settings',
    'offWhen',
  };

  @override
  FormatSpec get spec => pipelineFormat;

  /// [pipelineConditionsRequirement] when a node has a `when` or the
  /// document an `offWhen` list; nothing otherwise.
  @override
  List<String> get requires => <String>[
    if (stepsOffWhen.isNotEmpty || nodes.any((node) => node.when != null))
      pipelineConditionsRequirement,
  ];

  /// What the pipeline is called — `standard` for the engine's own.
  final String? name;

  /// The anchors it adds, in the order they are added.
  final List<PipelineAnchor> anchors;

  /// Its nodes, in the order the frame registers them.
  final List<PipelineNode> nodes;

  /// The render steps it switches off, by name.
  final List<String> stepsOff;

  /// The settings slots it reads, by id.
  final List<String> settings;

  /// The steps it switches off in some frames only, each list with the
  /// condition it holds under — the `offWhen` list.
  final List<PipelineStepsOff> stepsOffWhen;

  /// The nodes a plugin adds — every one not the engine's own.
  Iterable<PipelineNode> get added => nodes.where((node) => !node.engine);

  /// The steps a frame with [facts] has off: [stepsOff], then each entry of
  /// [stepsOffWhen] that holds, each step once.
  List<String> stepsOffFor(PipelineFacts facts) => <String>{
    ...stepsOff,
    for (final entry in stepsOffWhen)
      if (entry.when.holdsFor(facts)) ...entry.steps,
  }.toList();

  /// This pipeline as a frame with [facts] has it: the nodes whose `when`
  /// holds, without it; the steps of [stepsOffFor] in `off`; no `offWhen`.
  /// One file read as the phone frame, the desktop frame or a headset's
  /// eye — what `flutter3d pipeline check` and `diff` compare.
  ///
  /// A node of the frame's view ([PipelineCondition.readsView]) is resolved
  /// for the one view [facts] describe.
  PipelineDocument resolvedFor(PipelineFacts facts) => PipelineDocument(
    name: name,
    anchors: anchors,
    nodes: List<PipelineNode>.unmodifiable(<PipelineNode>[
      for (final node in nodes)
        if (node.when?.holdsFor(facts) ?? true)
          node.when == null
              ? node
              : PipelineNode(
                  name: node.name,
                  anchor: node.anchor,
                  kind: node.kind,
                  engine: node.engine,
                  step: node.step,
                  reads: node.reads,
                  optionalReads: node.optionalReads,
                  writes: node.writes,
                  keeps: node.keeps,
                  after: node.after,
                  before: node.before,
                  options: node.options,
                  unknown: node.unknown,
                ),
    ]),
    stepsOff: List<String>.unmodifiable(stepsOffFor(facts)),
    settings: settings,
    unknown: unknown,
  );

  /// The document as a `.pipeline.json` file writes it.
  Map<String, Object?> toJson() => write(<String, Object?>{
    'name': ?name,
    if (anchors.isNotEmpty)
      'anchors': <Object?>[for (final anchor in anchors) anchor.toJson()],
    'nodes': <Object?>[for (final node in nodes) node.toJson()],
    if (stepsOff.isNotEmpty) 'off': stepsOff,
    if (stepsOffWhen.isNotEmpty)
      'offWhen': <Object?>[for (final entry in stepsOffWhen) entry.toJson()],
    if (settings.isNotEmpty) 'settings': settings,
  });

  /// [toJson] as text, one node a line, the way the fixture is written.
  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}
