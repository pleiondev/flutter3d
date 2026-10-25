/// `flutter3d pipeline check|diff|graph`: a pipeline document checked
/// against each backend's floor, compared, and drawn, with no GPU.
///
///     dart test test/pipeline_command_test.dart
///
/// Mutation: report every skip as cannot-run in `checkPipeline` and the
/// clean backends are named; resolve nothing for the backend before the
/// check and the webgl-only node stands on every backend; join no edge in
/// `drawPipelineGraph` and the graph loses what the composite reads.
library;

import 'dart:io';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

/// Occlusion read for the desktop, a cheaper pass where WebGL draws, and
/// a plugin node standing after the scene everywhere.
final PipelineDocument _frame = PipelineDocument.fromJson(<String, Object?>{
  'format': 'f3d.pipeline',
  'version': 2,
  'name': 'product card',
  'nodes': <Object?>[
    <String, Object?>{
      'name': 'acme.sheen',
      'kind': 'acme.sheen',
      'anchor': 'f3d.after_scene',
      'reads': <Object?>['f3d.hdr_color'],
      'writes': <Object?>['f3d.hdr_color'],
    },
    <String, Object?>{
      'name': 'acme.cheap_glow',
      'kind': 'acme.glow',
      'anchor': 'f3d.after_scene',
      'reads': <Object?>['f3d.hdr_color'],
      'writes': <Object?>['f3d.hdr_color'],
      'when': <String, Object?>{'backend': 'webgl'},
    },
  ],
  'offWhen': <Object?>[
    <String, Object?>{
      'when': <String, Object?>{
        'tier': <Object?>[2, 3],
      },
      'off': <Object?>['f3d.ambient_occlusion'],
    },
  ],
});

PipelineProfile _profile(String name) =>
    pipelineProfiles.singleWhere((p) => p.name == name);

void main() {
  group('check', () {
    test('lists what a backend cannot run, and nothing where it runs', () {
      // OpenGL ES without a second colour attachment has no surface buffer,
      // so occlusion, which reads it, cannot run there.
      final gles = checkPipeline(_frame, _profile('impeller-gles'));
      expect(gles.error, isNull);
      expect(gles.cannotRun.map((s) => s.name), contains('ssao'));
      expect(
        gles.cannotRun.every((s) => s.reason == PassSkip.unsupported),
        isTrue,
      );
      expect(gles.isClean, isFalse);

      final metal = checkPipeline(_frame, _profile('impeller'));
      expect(metal.cannotRun, isEmpty, reason: '${metal.cannotRun}');
      expect(metal.runs, containsAll(<String>['ssao', 'acme.sheen']));
    });

    test('reads the when for each backend and tier', () {
      final webgl = checkPipeline(_frame, _profile('webgl'));
      expect(webgl.nodes, <String>['acme.sheen', 'acme.cheap_glow']);
      expect(webgl.runs, contains('acme.cheap_glow'));
      final webgpu = checkPipeline(_frame, _profile('webgpu'));
      expect(webgpu.nodes, <String>['acme.sheen']);

      // The phone's tier switches occlusion off, so nothing is left that
      // OpenGL ES cannot run.
      final phone = checkPipeline(_frame, _profile('impeller-gles'), tier: 2);
      expect(phone.stepsOff, <String>['f3d.ambient_occlusion']);
      expect(phone.cannotRun.map((s) => s.name), isNot(contains('ssao')));
    });

    test('a document naming an anchor nobody has cannot be applied', () {
      final lost = PipelineDocument(
        nodes: const <PipelineNode>[
          PipelineNode(name: 'acme.x', kind: 'acme.x', anchor: 'acme.nowhere'),
        ],
      );
      final check = checkPipeline(lost, _profile('cpu'));
      expect(check.error, contains('acme.nowhere'));
    });

    test(
      'the command exits 3 when a backend cannot run a pass, naming it',
      () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_check');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/card.pipeline.json')
          ..writeAsStringSync(_frame.encode());
        final out = _Caught();
        final code = await IOOverrides.runZoned(
          () => runFlutter3d(<String>[
            'pipeline',
            'check',
            file.path,
            '--backend',
            'impeller',
            '--backend',
            'impeller-gles',
          ]),
          stdout: () => out,
          stderr: () => _Caught(),
        );
        expect(code, CliExit.refused);
        final lines = '${out.text}'.trim().split('\n');
        expect(lines.first, startsWith('impeller (Flutter GPU on Metal'));
        expect(lines.first, contains('runs every pass'));
        expect(lines.last, startsWith('impeller-gles'));
        expect(lines.last, contains('cannot run'));
        expect(lines.last, contains('ssao (unsupported)'));
      },
    );
  });

  group('diff', () {
    test('names what a pipeline changes from the standard one', () {
      final standard = standardPipeline();
      final edited = PipelineDocument(
        name: 'edited',
        nodes: <PipelineNode>[
          for (final node in standard.nodes)
            if (node.name != 'bloom') node,
          const PipelineNode(
            name: 'acme.sheen',
            kind: 'acme.sheen',
            anchor: 'f3d.after_scene',
          ),
        ],
        stepsOff: <String>['f3d.bloom'],
      );
      final diff = diffPipelines(standard, edited);
      expect(diff.added, <String>['acme.sheen']);
      expect(diff.removed, <String>['bloom']);
      expect(diff.offAdded, <String>['f3d.bloom']);
      expect(diff.lines, contains('+ node acme.sheen'));
      expect(diffPipelines(standard, standard).isEmpty, isTrue);
    });

    test('names a node moved and a node whose condition changed', () {
      final narrower = PipelineDocument(
        nodes: <PipelineNode>[
          PipelineNode(
            name: 'acme.sheen',
            kind: 'acme.sheen',
            anchor: 'f3d.after_bloom',
            reads: _frame.nodes.first.reads,
            writes: _frame.nodes.first.writes,
          ),
          PipelineNode(
            name: 'acme.cheap_glow',
            kind: 'acme.glow',
            anchor: 'f3d.after_scene',
            reads: _frame.nodes[1].reads,
            writes: _frame.nodes[1].writes,
            when: PipelineCondition.fromJson(<String, Object?>{
              'backend': <Object?>['webgl', 'impeller'],
            }, 'a node'),
          ),
        ],
        stepsOffWhen: _frame.stepsOffWhen,
      );
      final diff = diffPipelines(_frame, narrower);
      expect(diff.moved, <PipelineNodeMove>[
        const PipelineNodeMove(
          node: 'acme.sheen',
          from: 'f3d.after_scene',
          to: 'f3d.after_bloom',
        ),
      ]);
      expect(diff.changed, hasLength(1));
      expect(diff.changed.single.node, 'acme.cheap_glow');
      expect(diff.changed.single.fields, <String>['when']);
      expect(diff.offWhenChanged, isFalse);
    });
  });

  group('graph', () {
    test(
      'draws each node joined to the one it reads from, boxed by anchor',
      () {
        final dot = drawPipelineGraph(standardPipeline());
        expect(dot, startsWith('digraph "standard" {'));
        expect(dot, contains('subgraph cluster_'));
        expect(dot, contains('label="f3d.before_shadows"'));
        expect(
          RegExp(r'n\d+ -> n\d+ \[label="f3d\.hdr_color"').hasMatch(dot),
          isTrue,
        );
      },
    );

    test('shows a when, and draws as mermaid', () {
      final mermaid = drawPipelineGraph(_frame, format: 'mermaid');
      expect(mermaid, startsWith('flowchart TB'));
      expect(mermaid, contains('acme.cheap_glow<br/>when'));
      expect(mermaid, contains('n0 -- f3d.hdr_color --> n1'));
    });
  });
}

/// A stream that keeps what is written to it.
final class _Caught implements Stdout {
  final StringBuffer text = StringBuffer();

  @override
  void write(Object? object) => text.write(object);

  @override
  void writeln([Object? object = '']) => text.writeln(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      text.writeAll(objects, separator);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
