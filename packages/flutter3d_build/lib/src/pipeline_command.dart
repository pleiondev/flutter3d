/// `flutter3d pipeline`: an `f3d.pipeline` document checked against each
/// backend, compared with another, and drawn as a graph.
///
///     flutter3d pipeline check assets/frame.pipeline.json
///     flutter3d pipeline check frame.pipeline.json --backend webgl --tier 2
///     flutter3d pipeline diff frame.pipeline.json          # against standard
///     flutter3d pipeline diff phone.pipeline.json desktop.pipeline.json
///     flutter3d pipeline graph frame.pipeline.json --format mermaid
///
/// **No GPU.** Each backend is a profile: the software rasteriser told the
/// floor of what that backend reports (its colour attachments, whether it
/// computes), with the engine's own renderer planning the frame on it. A
/// pass that renderer refuses as unsupported there is a pass the backend
/// cannot run. A plugin's node is checked by what the document declares it
/// reads and writes, since its plugin is not loaded here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, builtinCpuShaders;
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show BackendId;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceFeature, GraphicsDevice;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show DocumentFormatException;

import 'cli_contract.dart';

/// A backend as `flutter3d pipeline check` stands it in: the floor of what
/// it reports, on the software rasteriser.
final class PipelineProfile {
  /// A profile called [name] for [backend], with [colorAttachments] colour
  /// attachments and compute or not.
  const PipelineProfile(
    this.name,
    this.backend, {
    required this.colorAttachments,
    required this.compute,
    required this.about,
  });

  /// What `--backend` names it by.
  final String name;

  /// The backend a pipeline's `when: {backend: …}` matches it as.
  final BackendId backend;

  /// The colour attachments one pass opens; below two there is no surface
  /// buffer, and the passes that read it cannot run.
  final int colorAttachments;

  /// Whether it runs compute work.
  final bool compute;

  /// One line on what it stands for.
  final String about;

  /// A device that answers as this backend's floor does.
  GraphicsDevice device() => CpuDevice(
    width: 64,
    height: 64,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
    maxColorAttachments: colorAttachments,
    withhold: <DeviceFeature>[if (!compute) DeviceFeature.compute],
  );
}

/// The backends `check` asks about, in the order it reports them.
const List<PipelineProfile> pipelineProfiles = <PipelineProfile>[
  PipelineProfile(
    'cpu',
    BackendId.cpu,
    colorAttachments: 3,
    compute: true,
    about: 'the software rasteriser',
  ),
  PipelineProfile(
    'impeller',
    BackendId.impeller,
    colorAttachments: 4,
    compute: false,
    about: 'Flutter GPU on Metal or Vulkan',
  ),
  PipelineProfile(
    'impeller-gles',
    BackendId.impeller,
    colorAttachments: 1,
    compute: false,
    about: 'Flutter GPU on OpenGL ES without rendering to a mip',
  ),
  PipelineProfile(
    'webgl',
    BackendId.webgl,
    colorAttachments: 4,
    compute: false,
    about: 'WebGL2',
  ),
  PipelineProfile(
    'webgpu',
    BackendId.webgpu,
    colorAttachments: 4,
    compute: true,
    about: 'WebGPU',
  ),
];

/// The settings a check plans with: every optional effect a pipeline can
/// switch off on, so what a backend cannot run shows.
const RenderSettings _everyEffect = RenderSettings(
  ambientOcclusion: AmbientOcclusionSettings(enabled: true),
  contactShadows: ContactShadowSettings(enabled: true),
  reflections: ReflectionSettings(enabled: true),
  bloom: BloomSettings(enabled: true),
  depthOfField: DepthOfFieldSettings(enabled: true),
  motionBlur: MotionBlurSettings(enabled: true),
  volumetricFog: VolumetricFogSettings(enabled: true),
  lightShafts: LightShaftSettings(enabled: true),
);

/// What one backend makes of a pipeline: [checkPipeline]'s answer.
final class PipelineCheck {
  /// The answer for [profile] at [facts].
  const PipelineCheck({
    required this.profile,
    required this.facts,
    this.stepsOff = const <String>[],
    this.nodes = const <String>[],
    this.runs = const <String>[],
    this.cannotRun = const <SkippedPass>[],
    this.error,
  });

  /// The backend asked about.
  final PipelineProfile profile;

  /// The facts the document's `when`s were asked with.
  final PipelineFacts facts;

  /// The steps the document switches off there.
  final List<String> stepsOff;

  /// The nodes of the document's own that stand in that frame.
  final List<String> nodes;

  /// Every pass the frame runs there, in order.
  final List<String> runs;

  /// The passes the frame asks for and the backend cannot run.
  final List<SkippedPass> cannotRun;

  /// Why the document could not be applied there, or null.
  final String? error;

  /// Whether the document applies and every pass it asks for runs.
  bool get isClean => error == null && cannotRun.isEmpty;

  /// The answer as `--json` writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'backend': profile.name,
    'id': profile.backend.name,
    'tier': facts.tier,
    'off': stepsOff,
    'nodes': nodes,
    'runs': runs,
    'cannotRun': <Object?>[
      for (final skip in cannotRun)
        <String, Object?>{'pass': skip.name, 'reason': skip.reason.name},
    ],
    'error': ?error,
  };
}

/// [document] on [profile]: read for that backend's frame at [tier],
/// through a view tagged [tags] that is [eye], applied to a renderer
/// planning on the backend's floor, and what it cannot run named.
PipelineCheck checkPipeline(
  PipelineDocument document,
  PipelineProfile profile, {
  int tier = 0,
  Set<String> tags = const <String>{},
  String? eye,
}) {
  final facts = PipelineFacts(
    tier: tier,
    backend: profile.backend,
    tags: tags,
    eye: eye,
  );
  final resolved = document.resolvedFor(facts);
  try {
    final plan = _plan(resolved, profile.device(), facts);
    // The same frame where nothing is out of reach: what it runs and the
    // backend's plan refuses as unsupported is what the backend cannot run.
    // A pass the frame would not run anyway — decals with none in the
    // scene — is reported unsupported by the graph too, and is not one.
    final wanted = <String>{
      for (final node in _plan(resolved, _unbounded(), facts).order) node.name,
    };
    return PipelineCheck(
      profile: profile,
      facts: facts,
      stepsOff: resolved.stepsOff,
      nodes: <String>[for (final node in resolved.added) node.name],
      runs: <String>[for (final node in plan.order) node.name],
      cannotRun: <SkippedPass>[
        for (final skip in plan.skipped)
          if ((skip.reason == PassSkip.unsupported &&
                  wanted.contains(skip.name)) ||
              skip.reason == PassSkip.failed)
            skip,
      ],
    );
  } on ArgumentError catch (error) {
    return PipelineCheck(
      profile: profile,
      facts: facts,
      error: '${error.invalidValue}: ${error.message}',
    );
  }
}

/// A device nothing a frame asks for is out of reach of.
GraphicsDevice _unbounded() => CpuDevice(
  width: 64,
  height: 64,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
  maxColorAttachments: 8,
);

/// The frame [resolved] makes on [device], planned with every optional
/// effect on and what it switches off off; an [ArgumentError] for a
/// document the renderer refuses.
CompiledFrameGraph _plan(
  PipelineDocument resolved,
  GraphicsDevice device,
  PipelineFacts facts,
) {
  final renderer = Renderer.create(device: device);
  try {
    for (final kind in <String>{
      for (final node in resolved.added) ?node.kind,
    }) {
      renderer.pipelineNodeKinds.add(_DeclaredKind(kind));
    }
    final steps = renderer.renderSteps..fromDocument(resolved);
    final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
    return renderer.planFrame(
      scene: Scene()..add(camera),
      views: <CameraView>[CameraView(camera: camera)],
      settings: steps.settingsFor(resolved, _everyEffect, facts: facts),
    );
  } finally {
    renderer.dispose();
  }
}

/// The engine's own pipeline as a renderer on [profile] describes it — the
/// file a pipeline of one's own is an edit of.
PipelineDocument standardPipeline({PipelineProfile? profile}) {
  final renderer = Renderer.create(
    device: (profile ?? pipelineProfiles.first).device(),
  );
  try {
    final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
    return renderer.describePipeline(
      scene: Scene()..add(camera),
      views: <CameraView>[CameraView(camera: camera)],
      name: 'standard',
    );
  } finally {
    renderer.dispose();
  }
}

/// A node of a pipeline standing at another anchor in the second.
final class PipelineNodeMove {
  /// [node], moved from the anchor [from] to [to].
  const PipelineNodeMove({
    required this.node,
    required this.from,
    required this.to,
  });

  /// The node's name.
  final String node;

  /// The anchor it stood at.
  final String from;

  /// The anchor it stands at.
  final String to;

  @override
  bool operator ==(Object other) =>
      other is PipelineNodeMove &&
      other.node == node &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(node, from, to);

  @override
  String toString() => 'PipelineNodeMove($node: $from -> $to)';
}

/// A node of a pipeline whose other fields differ in the second.
final class PipelineNodeChange {
  /// [node], whose [fields] differ.
  const PipelineNodeChange({required this.node, required this.fields});

  /// The node's name.
  final String node;

  /// The fields that differ, by their key in the document.
  final List<String> fields;

  @override
  bool operator ==(Object other) =>
      other is PipelineNodeChange &&
      other.node == node &&
      _sameList(other.fields, fields);

  @override
  int get hashCode => Object.hash(node, Object.hashAll(fields));

  @override
  String toString() => 'PipelineNodeChange($node: ${fields.join(', ')})';
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// What changed from one pipeline to another: [diffPipelines]'s answer.
final class PipelineDiff {
  /// A difference; nothing changed unless given.
  const PipelineDiff({
    this.added = const <String>[],
    this.removed = const <String>[],
    this.moved = const <PipelineNodeMove>[],
    this.changed = const <PipelineNodeChange>[],
    this.anchorsAdded = const <String>[],
    this.anchorsRemoved = const <String>[],
    this.offAdded = const <String>[],
    this.offRemoved = const <String>[],
    this.offWhenChanged = false,
  });

  /// The nodes only the second has.
  final List<String> added;

  /// The nodes only the first has.
  final List<String> removed;

  /// The nodes standing at another anchor.
  final List<PipelineNodeMove> moved;

  /// The nodes whose other fields differ, with the fields.
  final List<PipelineNodeChange> changed;

  /// The anchors only the second adds.
  final List<String> anchorsAdded;

  /// The anchors only the first adds.
  final List<String> anchorsRemoved;

  /// The steps only the second switches off.
  final List<String> offAdded;

  /// The steps only the first switches off.
  final List<String> offRemoved;

  /// Whether the two `offWhen` lists differ.
  final bool offWhenChanged;

  /// Whether the two pipelines are the same frame.
  bool get isEmpty =>
      added.isEmpty &&
      removed.isEmpty &&
      moved.isEmpty &&
      changed.isEmpty &&
      anchorsAdded.isEmpty &&
      anchorsRemoved.isEmpty &&
      offAdded.isEmpty &&
      offRemoved.isEmpty &&
      !offWhenChanged;

  /// The difference, a line a change, as `diff` prints it.
  List<String> get lines => <String>[
    for (final name in anchorsAdded) '+ anchor $name',
    for (final name in anchorsRemoved) '- anchor $name',
    for (final name in added) '+ node $name',
    for (final name in removed) '- node $name',
    for (final m in moved) '~ node ${m.node}: ${m.from} -> ${m.to}',
    for (final c in changed) '~ node ${c.node}: ${c.fields.join(', ')}',
    for (final name in offAdded) '+ off $name',
    for (final name in offRemoved) '- off $name',
    if (offWhenChanged) '~ offWhen',
  ];

  /// The difference as `--json` writes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'added': added,
    'removed': removed,
    'moved': <Object?>[
      for (final m in moved)
        <String, Object?>{'node': m.node, 'from': m.from, 'to': m.to},
    ],
    'changed': <Object?>[
      for (final c in changed)
        <String, Object?>{'node': c.node, 'fields': c.fields},
    ],
    'anchorsAdded': anchorsAdded,
    'anchorsRemoved': anchorsRemoved,
    'offAdded': offAdded,
    'offRemoved': offRemoved,
    'offWhenChanged': offWhenChanged,
  };
}

/// What changed from [from] to [to], node by node by name.
PipelineDiff diffPipelines(PipelineDocument from, PipelineDocument to) {
  final before = <String, PipelineNode>{
    for (final node in from.nodes) node.name: node,
  };
  final after = <String, PipelineNode>{
    for (final node in to.nodes) node.name: node,
  };
  Set<String> anchorNames(PipelineDocument d) => <String>{
    for (final anchor in d.anchors) anchor.name,
  };
  String encoded(Object? value) => jsonEncode(value);
  List<String> fields(PipelineNode a, PipelineNode b) {
    final x = a.toJson();
    final y = b.toJson();
    return <String>[
      for (final key in <String>{...x.keys, ...y.keys})
        if (key != 'name' &&
            key != 'anchor' &&
            encoded(x[key]) != encoded(y[key]))
          key,
    ];
  }

  return PipelineDiff(
    added: <String>[
      for (final name in after.keys)
        if (!before.containsKey(name)) name,
    ],
    removed: <String>[
      for (final name in before.keys)
        if (!after.containsKey(name)) name,
    ],
    moved: <PipelineNodeMove>[
      for (final MapEntry(key: name, value: a) in before.entries)
        if (after[name] case final b? when a.anchor != b.anchor)
          PipelineNodeMove(node: name, from: a.anchor, to: b.anchor),
    ],
    changed: <PipelineNodeChange>[
      for (final MapEntry(key: name, value: a) in before.entries)
        if (after[name] case final b?)
          if (fields(a, b) case final differ when differ.isNotEmpty)
            PipelineNodeChange(node: name, fields: differ),
    ],
    anchorsAdded: anchorNames(to).difference(anchorNames(from)).toList(),
    anchorsRemoved: anchorNames(from).difference(anchorNames(to)).toList(),
    offAdded: to.stepsOff.toSet().difference(from.stepsOff.toSet()).toList(),
    offRemoved: from.stepsOff.toSet().difference(to.stepsOff.toSet()).toList(),
    offWhenChanged:
        encoded(<Object?>[for (final e in from.stepsOffWhen) e.toJson()]) !=
        encoded(<Object?>[for (final e in to.stepsOffWhen) e.toJson()]),
  );
}

/// The ways `graph` draws.
const List<String> pipelineGraphFormats = <String>['dot', 'mermaid'];

/// [document] as a graph in [format] (`dot` or `mermaid`): its nodes in
/// order, boxed by anchor, each joined to the node that last wrote what it
/// reads — dashed where the read is optional — and a node's `when` under
/// its name.
String drawPipelineGraph(PipelineDocument document, {String format = 'dot'}) {
  final nodes = document.nodes;
  final edges = <(int, int, String, bool)>[];
  final lastWriter = <String, int>{};
  for (final (index, node) in nodes.indexed) {
    for (final (resource, optional) in <(String, bool)>[
      for (final r in node.reads) (r, false),
      for (final r in node.optionalReads) (r, true),
    ]) {
      if (lastWriter[resource] case final writer?) {
        edges.add((writer, index, resource, optional));
      }
    }
    for (final resource in <String>[...node.writes, ...node.keeps]) {
      lastWriter[resource] = index;
    }
  }
  String label(PipelineNode node) => switch (node.when) {
    null => node.name,
    final condition => '${node.name}\nwhen ${jsonEncode(condition.toJson())}',
  };
  // Consecutive nodes at one anchor, as the frame meets them.
  final groups = <(String, List<int>)>[];
  for (final (index, node) in nodes.indexed) {
    if (groups.isNotEmpty && groups.last.$1 == node.anchor) {
      groups.last.$2.add(index);
    } else {
      groups.add((node.anchor, <int>[index]));
    }
  }
  final out = StringBuffer();
  if (format == 'mermaid') {
    String text(String s) => s.replaceAll('"', "'").replaceAll('\n', '<br/>');
    out.writeln('flowchart TB');
    for (final (at, (anchor, members)) in groups.indexed) {
      out.writeln('  subgraph a$at["${text(anchor)}"]');
      for (final index in members) {
        out.writeln('    n$index["${text(label(nodes[index]))}"]');
      }
      out.writeln('  end');
    }
    for (final (from, to, resource, optional) in edges) {
      out.writeln(
        '  n$from ${optional ? '-.' : '--'} ${text(resource)} '
        '${optional ? '.->' : '-->'} n$to',
      );
    }
    return out.toString();
  }
  String quoted(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';
  out
    ..writeln('digraph ${quoted(document.name ?? 'pipeline')} {')
    ..writeln('  rankdir=TB;')
    ..writeln('  node [shape=box];');
  for (final (at, (anchor, members)) in groups.indexed) {
    out
      ..writeln('  subgraph cluster_$at {')
      ..writeln('    label=${quoted(anchor)};');
    for (final index in members) {
      out.writeln('    n$index [label=${quoted(label(nodes[index]))}];');
    }
    out.writeln('  }');
  }
  for (final (from, to, resource, optional) in edges) {
    out.writeln(
      '  n$from -> n$to [label=${quoted(resource)}'
      '${optional ? ', style=dashed' : ''}];',
    );
  }
  out.writeln('}');
  return out.toString();
}

/// Runs `flutter3d pipeline [arguments]` and returns its exit code
/// ([CliExit]): `check` 0 when every backend runs every pass the document
/// asks for, 3 when one cannot, 1 when the document cannot be read or
/// applied; `diff` and `graph` 0, or 1 for a file that cannot be read.
int runPipeline(List<String> arguments, {IOSink? out, IOSink? err}) {
  final say = out ?? stdout;
  final complain = err ?? stderr;
  if (arguments.contains('-h') || arguments.contains('--help')) {
    say.writeln(pipelineUsage);
    return CliExit.ok;
  }
  int usage(String why) {
    complain.writeln('$why\n\n$pipelineUsage');
    return CliExit.usage;
  }

  if (cliOptions['pipeline']!.unknownIn(arguments) case final String bad) {
    return usage(unknownOption(bad));
  }
  final backends = <String>[];
  final tags = <String>{};
  final paths = <String>[];
  String? tier;
  String? eye;
  String? format;
  var json = false;
  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    final equals = argument.indexOf('=');
    final name = argument.startsWith('--') && equals > 0
        ? argument.substring(0, equals)
        : argument;
    String value() => equals > 0 && argument.startsWith('--')
        ? argument.substring(equals + 1)
        : (++i < arguments.length ? arguments[i] : '');
    switch (name) {
      case '--backend':
        backends.add(value());
      case '--tier':
        tier = value();
      case '--view':
        tags.add(value());
      case '--eye':
        eye = value();
      case '--format':
        format = value();
      case '--json':
        json = true;
      default:
        paths.add(argument);
    }
  }
  if (paths.isEmpty) return usage('Name check, diff or graph.');
  final verb = paths.first;
  final files = paths.sublist(1);
  final tierValue = switch (tier) {
    null => 0,
    final text => int.tryParse(text),
  };
  if (tierValue == null ||
      tierValue < 0 ||
      tierValue >= QualitySetting.tierCount) {
    return usage(
      '--tier takes an effect tier from 0 to ${QualitySetting.tierCount - 1}.',
    );
  }
  final profiles = <PipelineProfile>[];
  for (final wanted in backends) {
    final found = pipelineProfiles.where((p) => p.name == wanted).firstOrNull;
    if (found == null) {
      return usage(
        'No backend "$wanted"; the backends are '
        '${pipelineProfiles.map((p) => p.name).join(', ')}.',
      );
    }
    profiles.add(found);
  }
  final drawAs = format ?? 'dot';
  if (!pipelineGraphFormats.contains(drawAs)) {
    return usage('--format draws ${pipelineGraphFormats.join(' or ')}.');
  }
  final facts = PipelineFacts(
    tier: tierValue,
    backend: profiles.firstOrNull?.backend,
    tags: tags,
    eye: eye,
  );
  final askedFacts =
      tier != null || backends.isNotEmpty || tags.isNotEmpty || eye != null;

  PipelineDocument? read(String path) {
    if (path == 'standard') {
      return standardPipeline(
        profile: profiles.firstOrNull ?? pipelineProfiles.first,
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      complain.writeln('$path: not there');
      return null;
    }
    try {
      return PipelineDocument.parse(file.readAsStringSync());
    } on DocumentFormatException catch (error) {
      complain.writeln('$path: ${error.message}');
      return null;
    }
  }

  void printJson(Map<String, Object?> body) => say.writeln(
    const JsonEncoder.withIndent('  ').convert(cliJson('pipeline', body)),
  );

  switch (verb) {
    case 'check':
      if (files.length != 1) return usage('check reads one pipeline.');
      final document = read(files.single);
      if (document == null) return CliExit.failure;
      final checks = <PipelineCheck>[
        for (final profile in profiles.isEmpty ? pipelineProfiles : profiles)
          checkPipeline(
            document,
            profile,
            tier: tierValue,
            tags: tags,
            eye: eye,
          ),
      ];
      if (json) {
        printJson(<String, Object?>{
          'verb': 'check',
          'file': files.single,
          'backends': <Object?>[for (final check in checks) check.toJson()],
        });
      } else {
        for (final check in checks) {
          final head = '${check.profile.name} (${check.profile.about})';
          if (check.error case final error?) {
            say.writeln('$head: cannot apply: $error');
            continue;
          }
          final off = check.stepsOff.isEmpty
              ? ''
              : '; off: ${check.stepsOff.join(', ')}';
          say.writeln(
            check.cannotRun.isEmpty
                ? '$head: runs every pass$off'
                : '$head: cannot run '
                      '${check.cannotRun.map((s) => '${s.name} (${s.reason.name})').join(', ')}'
                      '$off',
          );
        }
      }
      if (checks.any((c) => c.error != null)) return CliExit.failure;
      return checks.every((c) => c.isClean) ? CliExit.ok : CliExit.refused;
    case 'diff':
      if (files.isEmpty || files.length > 2) {
        return usage('diff reads one pipeline, or two.');
      }
      final a = read(files.first);
      final b = read(files.length == 2 ? files[1] : 'standard');
      if (a == null || b == null) return CliExit.failure;
      // Against the standard, the first is the edit: what it changes.
      final (from, to) = files.length == 2 ? (a, b) : (b, a);
      final diff = diffPipelines(
        askedFacts ? from.resolvedFor(facts) : from,
        askedFacts ? to.resolvedFor(facts) : to,
      );
      if (json) {
        printJson(<String, Object?>{
          'verb': 'diff',
          'from': files.length == 2 ? files.first : 'standard',
          'to': files.length == 2 ? files[1] : files.first,
          ...diff.toJson(),
        });
      } else if (diff.isEmpty) {
        say.writeln('the same frame');
      } else {
        diff.lines.forEach(say.writeln);
      }
      return CliExit.ok;
    case 'graph':
      if (files.length != 1) return usage('graph draws one pipeline.');
      if (json) return usage('graph draws; it takes no --json.');
      final document = read(files.single);
      if (document == null) return CliExit.failure;
      say.write(
        drawPipelineGraph(
          askedFacts ? document.resolvedFor(facts) : document,
          format: drawAs,
        ),
      );
      return CliExit.ok;
    default:
      return usage('No "$verb": pipeline takes check, diff or graph.');
  }
}

/// A plugin's node, standing in for the plugin that is not loaded here:
/// what the document says it reads and writes, and nothing drawn.
final class _DeclaredKind extends PipelineNodeKind {
  const _DeclaredKind(this.name);

  @override
  final String name;

  @override
  RenderNode create(PipelineNodeContext context) => _Declared(context.node);
}

final class _Declared extends RenderNode {
  _Declared(this._node);

  final PipelineNode _node;

  static List<ResourceId> _ids(List<String> names) => <ResourceId>[
    for (final name in names) ResourceId(name),
  ];

  @override
  String get name => _node.name;

  @override
  List<ResourceId> get reads => _ids(_node.reads);

  @override
  List<ResourceId> get optionalReads => _ids(_node.optionalReads);

  @override
  List<ResourceId> get writes => _ids(_node.writes);

  @override
  List<ResourceId> get keeps => _ids(_node.keeps);

  @override
  void execute(RenderFrame frame) {}
}
