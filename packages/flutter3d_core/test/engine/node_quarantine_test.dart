/// A node a plugin placed that throws is quarantined and the frame goes on;
/// a node's registration disposes it; a name taken is a
/// `NameTakenException`.
///
///     dart test test/engine/node_quarantine_test.dart
///
/// A node the graph refuses at compile, for what it declares or for a setup
/// that throws, is quarantined the same way.
///
/// Mutation: rethrow from the per-node catch in `Renderer.render` and the
/// first test loses the frame; drop `failed:` from the frame's compile and
/// the throwing node runs, and throws, every frame; call nothing on cancel
/// in `RendererSteps.addNode` and the fourth test finds the node undisposed.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show TextureFormat;
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show
        Flutter3dPlugin,
        NameTakenException,
        PluginApiVersion,
        PluginHost,
        PluginManifest,
        PluginRegistry,
        PluginTouches,
        RenderAnchor;
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';

const ResourceId _glow = ResourceId('acme.glow');

/// Writes a resource of its own and, while [throws], throws halfway.
final class _Glow extends RenderNode {
  _Glow({this.throws = true});

  bool throws;
  int ran = 0;
  int disposed = 0;

  @override
  String get name => 'acme.glow';

  @override
  void setup(FrameGraphBuilder builder) {
    builder
      ..read(FrameResourceIds.hdrColor)
      ..write(FrameResourceIds.hdrColor)
      ..create(
        const ResourceDesc(id: _glow, format: TextureFormat.r8g8b8a8UNormInt),
      );
  }

  @override
  void execute(RenderFrame frame) {
    ran++;
    if (throws) throw StateError('the glow broke');
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }

  @override
  void dispose() => disposed++;
}

/// Reads what the glow makes, as a plugin's composite would.
final class _UsesGlow extends RenderNode {
  int ran = 0;

  @override
  String get name => 'acme.uses_glow';

  @override
  List<ResourceId> get reads => const <ResourceId>[
    _glow,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    ran++;
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

/// A node the graph refuses at compile: one that reads what nothing
/// writes, or, once [throwsInSetup], one whose setup throws.
final class _Misdeclared extends RenderNode {
  bool throwsInSetup = false;
  int ran = 0;

  @override
  String get name => 'acme.misdeclared';

  @override
  void setup(FrameGraphBuilder builder) {
    if (throwsInSetup) throw StateError('the declarations broke');
    builder
      ..read(const ResourceId('acme.nowhere'))
      ..read(FrameResourceIds.hdrColor)
      ..write(FrameResourceIds.hdrColor);
  }

  @override
  void execute(RenderFrame frame) => ran++;
}

final class _Acme extends Flutter3dPlugin {
  _Acme(this.glow);

  final RenderNode glow;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) =>
      host.registry<RendererSteps>().addNode(glow, at: RenderAnchor.afterScene);
}

_Stage _stage() {
  final device = FakeBackend();
  final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(),
      ),
    )
    ..add(camera);
  return _Stage(
    renderer: Renderer.create(device: device),
    scene: scene,
    camera: camera,
  );
}

FrameResult _draw(_Stage it) => it.renderer.render(
  width: 32,
  height: 24,
  scene: it.scene,
  views: <CameraView>[CameraView(camera: it.camera)],
);

void main() {
  test('a throwing plugin node is quarantined, its plugin named, and the '
      'frame goes on', () {
    final it = _stage();
    final glow = _Glow();
    final reader = _UsesGlow();
    PluginTestHost(
      registries: <PluginRegistry>[it.renderer.renderSteps],
    ).install(<Flutter3dPlugin>[_Acme(glow)]);
    // The application's nodes at an anchor come before the plugins', so a
    // reader of the glow says it runs after it.
    it.renderer.renderSteps.addNode(
      reader,
      at: RenderAnchor.afterScene,
      after: const <String>['acme.glow'],
    );

    final first = _draw(it);
    expect(glow.ran, 1);
    expect(first.nodeFailures, hasLength(1));
    final failure = first.nodeFailures.single;
    expect(failure.node, 'acme.glow');
    expect(failure.plugin, 'acme');
    expect(failure.owner, 'plugin "acme"');
    expect(failure.error, isA<StateError>());
    expect(
      first.skipped.where((s) => s.reason == PassSkip.failed).single.failure,
      same(failure),
    );
    // The frame was drawn to the end: the engine's passes after it ran.
    final ran = <String>{for (final pass in first.passes) pass.name};
    expect(ran, contains('composite'));

    // From the next frame on it is left out, and what read its output too.
    final second = _draw(it);
    expect(glow.ran, 1);
    expect(second.nodeFailures, isEmpty);
    final skipped = <String, SkippedPass>{
      for (final skip in second.skipped) skip.name: skip,
    };
    expect(skipped['acme.glow']!.reason, PassSkip.failed);
    expect(skipped['acme.glow']!.failure!.plugin, 'acme');
    expect(skipped['acme.uses_glow']!.reason, PassSkip.starved);
    // It ran in the frame the glow threw in, reading the glow's resource as
    // a blank, and not since.
    expect(reader.ran, 1);
  });

  for (final throwsInSetup in <bool>[false, true]) {
    test('a plugin node the graph refuses at compile is quarantined, and the '
        'frame goes on${throwsInSetup ? ' (its setup throws)' : ''}', () {
      final it = _stage();
      final node = _Misdeclared();
      PluginTestHost(
        registries: <PluginRegistry>[it.renderer.renderSteps],
      ).install(<Flutter3dPlugin>[_Acme(node)]);
      // Declared well when it was added, and refused only now.
      node.throwsInSetup = throwsInSetup;

      // Mutation: rethrow every `FrameGraphException` from the frame's
      // compile — the plugin's declaration loses this frame and every one
      // after it.
      final first = _draw(it);
      expect(node.ran, 0);
      final failure = first.nodeFailures.single;
      expect(failure.node, 'acme.misdeclared');
      expect(failure.plugin, 'acme');
      expect(
        failure.error,
        isA<FrameGraphException>().having(
          (e) => e.node,
          'node',
          'acme.misdeclared',
        ),
      );
      expect(
        first.skipped.where((s) => s.reason == PassSkip.failed).single.failure,
        same(failure),
      );
      // The frame was drawn to the end.
      expect(first.passes.map((pass) => pass.name), contains('composite'));

      // Reported once; left out of the frames that follow.
      final second = _draw(it);
      expect(second.nodeFailures, isEmpty);
      expect(
        second.skipped.singleWhere((s) => s.name == 'acme.misdeclared').reason,
        PassSkip.failed,
      );
      expect(node.ran, 0);
    });
  }

  test('the application\'s node is quarantined too, and placing it again '
      'lets it run', () {
    final it = _stage();
    final glow = _Glow();
    final added = it.renderer.renderSteps.addNode(
      glow,
      at: RenderAnchor.afterScene,
    );
    expect(_draw(it).nodeFailures.single.owner, 'the application');
    _draw(it);
    expect(glow.ran, 1);

    added.cancel();
    glow.throws = false;
    it.renderer.renderSteps.addNode(glow, at: RenderAnchor.afterScene);
    final again = _draw(it);
    expect(again.nodeFailures, isEmpty);
    expect(glow.ran, 2);
  });

  test('a frame with no node of a plugin\'s reports no failure', () {
    expect(_draw(_stage()).nodeFailures, isEmpty);
  });

  test('cancelling a registration disposes the node', () {
    final it = _stage();
    final glow = _Glow(throws: false);
    final added = it.renderer.renderSteps.addNode(
      glow,
      at: RenderAnchor.afterScene,
    );
    expect(glow.disposed, 0);
    added.cancel();
    // No frame was drawn, so nothing in flight can be using it.
    expect(glow.disposed, 1);

    final drawn = _Glow(throws: false);
    final again = it.renderer.renderSteps.addNode(
      drawn,
      at: RenderAnchor.afterScene,
    );
    _draw(it);
    again.cancel();
    // Kept until the frames in flight have finished with it.
    expect(drawn.disposed, 0);
    for (var i = 0; i < 4; i++) {
      _draw(it);
    }
    expect(drawn.disposed, 1);
  });

  test('a name taken is a NameTakenException naming who has it', () {
    final steps = _stage().renderer.renderSteps
      ..addNode(_Glow(), at: RenderAnchor.afterScene);
    expect(
      () => steps.addNode(_Glow(), at: RenderAnchor.afterBloom),
      throwsA(
        isA<NameTakenException>()
            .having((e) => e.name, 'name', 'acme.glow')
            .having((e) => e.owner, 'owner', 'the application'),
      ),
    );
    expect(
      () => steps.addStep(RenderStep.bloom),
      throwsA(isA<NameTakenException>()),
    );
  });
}

/// A renderer, and a scene with a camera to draw through.
final class _Stage {
  const _Stage({
    required this.renderer,
    required this.scene,
    required this.camera,
  });

  final Renderer renderer;
  final Scene scene;
  final CameraNode camera;
}
