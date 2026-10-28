/// On a `ValidatingDevice`, each node of the frame graph is held to what it
/// declared: a node that draws into a resource it only reads is named.
///
///     dart test test/engine/validating_frame_graph_test.dart
///
/// Mutation: drop the `pushDeclared` around a node's `execute` in
/// `Renderer.render`, and the second test sees no violation.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_hardware/trace.dart' show RecordingDevice;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;
import 'package:test/test.dart';

const ResourceId _mark = ResourceId('app.mark');

/// Makes a resource of its own, drawn into, and passes the colour through.
final class _Marks extends RenderNode {
  @override
  String get name => 'app.marks';

  @override
  void setup(FrameGraphBuilder builder) {
    builder
      ..read(FrameResourceIds.hdrColor)
      ..write(FrameResourceIds.hdrColor)
      ..create(
        const ResourceDesc(id: _mark, format: TextureFormat.r8g8b8a8UNormInt),
      );
  }

  @override
  void execute(RenderFrame frame) {
    frame.device
        .beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[
              ColorTarget(texture: frame.resources.texture(_mark)),
            ],
          ),
        )
        .submit();
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

/// Reads the mark, declares no write of it, and draws into it anyway.
final class _DrawsOverWhatItReads extends RenderNode {
  @override
  String get name => 'app.sneaky';

  @override
  List<ResourceId> get reads => const <ResourceId>[
    _mark,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    frame.device
        .beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[
              ColorTarget(texture: frame.resources.texture(_mark)),
            ],
          ),
        )
        .submit();
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

({Renderer renderer, Scene scene, CameraNode camera}) _stage(
  GraphicsDevice device,
) {
  final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(),
      ),
    )
    ..add(camera);
  return (
    renderer: Renderer.create(device: device),
    scene: scene,
    camera: camera,
  );
}

FrameResult _draw(({Renderer renderer, Scene scene, CameraNode camera}) it) =>
    it.renderer.render(
      width: 32,
      height: 24,
      scene: it.scene,
      views: <CameraView>[CameraView(camera: it.camera)],
    );

bool _aboutDeclarations(HalContractViolation v) =>
    v.rule == HalRule.undeclaredRead || v.rule == HalRule.undeclaredWrite;

void main() {
  test('the engine\'s own nodes use what they declare', () {
    final violations = <HalContractViolation>[];
    final device = ValidatingDevice(FakeBackend(), onViolation: violations.add);
    final it = _stage(device);
    _draw(it);
    _draw(it);
    expect(violations.where(_aboutDeclarations), isEmpty);
  });

  test('a node that writes what it only reads is named', () {
    final violations = <HalContractViolation>[];
    final device = ValidatingDevice(FakeBackend(), onViolation: violations.add);
    final it = _stage(device);
    it.renderer.renderSteps
      ..addNode(_Marks(), at: RenderAnchor.afterScene)
      ..addNode(
        _DrawsOverWhatItReads(),
        at: RenderAnchor.afterScene,
        after: const <String>['app.marks'],
      );
    final frame = _draw(it);
    expect(frame.nodeFailures, isEmpty);
    expect(<String>{
      for (final p in frame.passes) p.name,
    }, contains('app.sneaky'));
    // The node that made the mark and drew into it broke nothing.
    expect(violations.where((v) => v.user == 'app.marks'), isEmpty);
    final named = violations.where(_aboutDeclarations).toList();
    expect(named, isNotEmpty);
    expect(named.first.rule, HalRule.undeclaredWrite);
    expect(named.first.user, 'app.sneaky');
  });

  test('a recorder around the validator still holds a node to what it '
      'declared', () {
    // Mutation: ask `device is ValidatingDevice` again in `Renderer.render`,
    // and the recorder hides the validator: no declaration, no violation.
    final violations = <HalContractViolation>[];
    final device = RecordingDevice(
      ValidatingDevice(FakeBackend(), onViolation: violations.add),
    );
    expect(device.extension<DeclaredUseChecks>(), isNotNull);
    final it = _stage(device);
    it.renderer.renderSteps
      ..addNode(_Marks(), at: RenderAnchor.afterScene)
      ..addNode(
        _DrawsOverWhatItReads(),
        at: RenderAnchor.afterScene,
        after: const <String>['app.marks'],
      );
    _draw(it);
    final named = violations.where(_aboutDeclarations).toList();
    expect(named, isNotEmpty);
    expect(named.first.user, 'app.sneaky');
  });
}
