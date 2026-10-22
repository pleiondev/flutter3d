/// The frame's placements are kept per registration of a node, not per
/// name: a node added again is placed again, and a renderer that recovered
/// from a lost device places every node afresh.
///
///     flutter test test/engine/frame_placement_test.dart
///
/// Mutation: key the placements by `context.node.name` again, as before —
/// a node cancelled and added again under its name is answered from the
/// first registration's placement, and a restored device is never asked to
/// load the kernels the lost one held.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;
import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

final List<ComputeKernel> _kernels = ComputeKernel.parseAll('''
compute Glow {
  buffer p: f32[] read_write;
  kernel { }
}
''');

/// Asks to be placed for its kernels, and passes the colour through.
final class _Placed extends RenderNode {
  int ran = 0;

  @override
  String get name => 'acme.placed';

  @override
  void setup(FrameGraphBuilder builder) {
    builder
      ..read(FrameResourceIds.hdrColor)
      ..write(FrameResourceIds.hdrColor)
      ..place(ComputePlacementRequest(_kernels));
  }

  @override
  void execute(RenderFrame frame) {
    ran++;
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

void main() {
  late FakeBackend device;
  late Renderer renderer;
  late Scene scene;
  late CameraNode camera;

  setUp(() {
    device = FakeBackend(compute: true);
    camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
    scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(),
        ),
      )
      ..add(camera);
    renderer = Renderer.create(device: device);
  });

  void draw() => renderer.render(
    width: 32,
    height: 24,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
  );

  /// Draws until the node's placement has settled, and answers how many
  /// libraries the device was asked to load meanwhile.
  Future<int> placed() async {
    final before = device.loadedLibraries.length;
    draw();
    await renderer.renderSteps.whenPlaced();
    draw();
    return device.loadedLibraries.length - before;
  }

  test('a node added again under its name is placed again', () async {
    final first = renderer.renderSteps.addNode(
      _Placed(),
      at: RenderAnchor.afterScene,
    );
    expect(await placed(), greaterThan(0));
    first.cancel();
    renderer.renderSteps.addNode(_Placed(), at: RenderAnchor.afterScene);
    expect(
      await placed(),
      greaterThan(0),
      reason: 'the new registration asks the hardware again',
    );
  });

  test('a renderer that recovered from a lost device places again', () async {
    renderer.renderSteps.addNode(_Placed(), at: RenderAnchor.afterScene);
    expect(await placed(), greaterThan(0));
    expect(await placed(), 0, reason: 'a settled placement is kept');
    renderer.recoverFromLoss();
    expect(await placed(), greaterThan(0));
  });
}
