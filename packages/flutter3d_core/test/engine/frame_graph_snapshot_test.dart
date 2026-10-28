/// A compiled frame graph written down: the passes that ran with the
/// versions they read and wrote, the ones left out with why, as JSON that
/// reads back and as Mermaid text.
///
///     dart test test/engine/frame_graph_snapshot_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show PluginException;
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

const ResourceId _color = ResourceId('color');
const ResourceId _glow = ResourceId('acme.glow');
const ResourceId _shadow = ResourceId('shadow');
const ResourceId _frame = ResourceId('frame');

final class _Node extends FrameGraphNode {
  const _Node(
    this.name, {
    this.reads = const <ResourceId>[],
    this.optionalReads = const <ResourceId>[],
    this.writes = const <ResourceId>[],
    this.isActive = true,
  });

  @override
  final String name;
  @override
  final List<ResourceId> reads;
  @override
  final List<ResourceId> optionalReads;
  @override
  final List<ResourceId> writes;
  @override
  final bool isActive;
}

CompiledFrameGraph _compiled() {
  final graph = FrameGraph()
    ..addNode(const _Node('shadows', writes: <ResourceId>[_shadow]))
    ..addNode(
      const _Node(
        'scene',
        optionalReads: <ResourceId>[_shadow],
        writes: <ResourceId>[_color],
      ),
    )
    // Off by its own setting, so the shadow-free glow is skipped.
    ..addNode(
      const _Node(
        'glow',
        reads: <ResourceId>[_color],
        writes: <ResourceId>[_glow],
        isActive: false,
      ),
    )
    // Reads what the glow would have drawn: starved.
    ..addNode(
      const _Node(
        'glow_blur',
        reads: <ResourceId>[_glow],
        writes: <ResourceId>[_color],
      ),
    )
    ..addNode(
      const _Node(
        'composite',
        reads: <ResourceId>[_color],
        writes: <ResourceId>[_frame],
      ),
    );
  return graph.compile(outputs: const <ResourceId>[_frame]);
}

void main() {
  test('a graph that cannot compile is a PluginException, not an Error', () {
    // Mutation: extend Error again. A node a plugin supplies can make the
    // graph uncompilable, which is data, and a host catching a plugin's
    // refusals, or every Flutter3dException, would let it through.
    final graph = FrameGraph()
      ..addNode(const _Node('composite', reads: <ResourceId>[_color]));
    expect(
      () => graph.compile(outputs: const <ResourceId>[_frame]),
      throwsA(
        isA<FrameGraphException>()
            .having((e) => e, 'refusal', isA<PluginException>())
            .having((e) => e.message, 'message', contains('"color"')),
      ),
    );
  });

  test('the passes that ran carry the versions they read and wrote', () {
    // Mutation: write the names without their versions. The composite's
    // read of color@1 cannot be told from the scene's write.
    final snapshot = _compiled().snapshot();
    expect(snapshot.passes.map((p) => p.name), <String>[
      'shadows',
      'scene',
      'composite',
    ]);
    expect(snapshot.passes[1].reads, <String, int>{'shadow': 1});
    expect(snapshot.passes[1].writes, <String, int>{'color': 1});
    expect(snapshot.passes[2].reads, <String, int>{'color': 1});
    expect(snapshot.outputs, <String>['frame']);
  });

  test('skipped passes are listed with why and what they declared', () {
    // Mutation: snapshot only `order`. The glow and its blur vanish, which
    // is the question a picture of the graph is asked.
    final skipped = _compiled().snapshot().skipped;
    expect(skipped.map((s) => _Skip(s.name, s.reason)), const <_Skip>[
      _Skip('glow', PassSkip.settings),
      _Skip('glow_blur', PassSkip.starved),
    ]);
    expect(skipped.first.reads, <String>['color']);
    expect(skipped.first.writes, <String>['acme.glow']);
  });

  test('the JSON reads back to the same snapshot', () {
    final snapshot = _compiled().snapshot();
    final text = jsonEncode(snapshot.toJson());
    final back = FrameGraphSnapshot.fromJson(
      (jsonDecode(text) as Map).cast<String, Object?>(),
    );
    expect(jsonEncode(back.toJson()), text);
    expect(back.skipped.last.reason, PassSkip.starved);
  });

  test('a reason a later minor adds is kept by name, as are the plugin and '
      'its owner', () {
    // Mutation: refuse a reason `PassSkip.byName` does not know. `PassSkip`
    // is open, and a tool built against this version would refuse every
    // snapshot of a renderer that skips a pass for a reason added since.
    final back = FrameGraphSnapshot.fromJson(const <String, Object?>{
      'format': FrameGraphSnapshot.format,
      'version': FrameGraphSnapshot.version,
      'later': <String, Object?>{'a': 1},
      'skipped': <Object?>[
        <String, Object?>{
          'name': 'acme.glow',
          'reason': 'throttled',
          'later': true,
        },
        <String, Object?>{
          'name': 'acme.ink',
          'reason': 'failed',
          'owner': 'plugin "acme"',
          'plugin': 'acme',
          'error': 'StateError',
        },
      ],
    });
    final [throttled, failed] = back.skipped;
    final written = <Map<String, Object?>>[
      for (final entry in back.toJson()['skipped']! as List<Object?>)
        entry! as Map<String, Object?>,
    ];
    expect(throttled.reason, isNull);
    expect(throttled.reasonName, 'throttled');
    expect(written.first['reason'], 'throttled');
    expect(back.toMermaid(), contains('acme.glow (throttled)'));
    // Mutation: drop `plugin`. A tool grouping failures by plugin parses
    // the owner's sentence, which is worded for a person.
    expect(failed.reason, PassSkip.failed);
    expect(failed.owner, 'plugin "acme"');
    expect(failed.plugin, 'acme');
    expect(written.last['plugin'], 'acme');
  });

  test('a document of another format or a newer version is refused', () {
    expect(
      () => FrameGraphSnapshot.fromJson(const <String, Object?>{
        'format': 'f3d.pipeline',
        'version': 1,
      }),
      throwsFormatException,
    );
    expect(
      () => FrameGraphSnapshot.fromJson(const <String, Object?>{
        'format': FrameGraphSnapshot.format,
        'version': FrameGraphSnapshot.version + 1,
      }),
      throwsFormatException,
    );
    // Mutation: throw a bare `FormatException` again, and a caller that
    // catches the engine's family misses it.
    expect(
      () => FrameGraphSnapshot.fromJson(const <String, Object?>{
        'format': 'f3d.pipeline',
      }),
      throwsA(isA<FrameGraphSnapshotFormatException>()),
    );
  });

  test('the Mermaid text draws versions, edges and dashed skipped passes', () {
    final mermaid = _compiled().snapshot().toMermaid();
    expect(mermaid, startsWith('flowchart LR\n'));
    expect(mermaid, contains('["scene"]'));
    expect(mermaid, contains('(["color@1"])'));
    expect(mermaid, contains('["glow (settings)"]:::skipped'));
    expect(mermaid, contains('["glow_blur (starved)"]:::skipped'));
    expect(mermaid, contains(' -.-> '));
    expect(mermaid, contains('classDef skipped'));
    // Every edge joins two nodes the text declared.
    final declared = RegExp(
      r'^  (n\d+)[\[(]',
      multiLine: true,
    ).allMatches(mermaid).map((m) => m.group(1)).toSet();
    for (final edge in RegExp(
      r'^  (n\d+) [-=.]+> (n\d+)$',
      multiLine: true,
    ).allMatches(mermaid)) {
      expect(declared, containsAll(<String?>[edge.group(1), edge.group(2)]));
    }
  });

  test('the renderer keeps the last drawn frame\'s graph', () {
    // Mutation: drop `_lastFrameGraph = frameGraph`. The editor's
    // `render.graph` answers that nothing was drawn.
    final device = FakeBackend();
    final camera = CameraNode();
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(),
        )..setPosition(0.0, 0.0, -5.0),
      )
      ..add(camera);
    final renderer = Renderer.create(device: device);
    expect(renderer.lastFrameGraph, isNull);
    final result = renderer.render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
    );
    final snapshot = renderer.lastFrameGraph!.snapshot();
    expect(snapshot.passes.map((p) => p.name), <String>[
      for (final pass in result.passes) pass.name,
    ]);
    expect(
      snapshot.skipped.map((s) => s.name),
      containsAll(<String>[
        for (final s in result.skipped)
          if (renderer.lastFrameGraph!.culled.any((n) => n.name == s.name))
            s.name,
      ]),
    );
    expect(snapshot.skipped, isNotEmpty);
  });

  test('the snapshot minted at version 1 still reads, and writes back as it '
      'was', () {
    // Mutation: drop the `FormatSpec`, and the structure rule no longer
    // asks for this file; rename a key in `toJson`, and the bytes differ.
    final spec = FrameGraphSnapshot.spec;
    expect(spec.id, FrameGraphSnapshot.format);
    expect(spec.version, FrameGraphSnapshot.version);
    expect(coreFormats, contains(spec));
    for (var at = spec.since; at <= spec.version; at++) {
      final file = File(spec.fixture!.replaceAll('<N>', '$at'));
      expect(file.path, endsWith('glow.framegraph.json'));
      final text = file.readAsStringSync();
      final back = FrameGraphSnapshot.fromJson(
        (jsonDecode(text) as Map).cast<String, Object?>(),
      );
      expect(back.passes.map((p) => p.name), <String>[
        'shadows',
        'scene',
        'composite',
      ]);
      expect(back.skipped.map((s) => _Skip(s.name, s.reason)), const <_Skip>[
        _Skip('glow', PassSkip.settings),
        _Skip('glow_blur', PassSkip.starved),
      ]);
      expect(
        '${const JsonEncoder.withIndent('  ').convert(back.toJson())}\n',
        text,
      );
    }
  });
}

/// A skipped pass as the test expects it: its name and why.
final class _Skip {
  const _Skip(this.name, this.reason);

  final String name;
  final PassSkip? reason;

  @override
  bool operator ==(Object other) =>
      other is _Skip && other.name == name && other.reason == reason;

  @override
  int get hashCode => Object.hash(name, reason);

  @override
  String toString() => '($name, $reason)';
}
