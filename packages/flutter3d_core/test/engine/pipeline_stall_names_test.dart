/// A first-draw pipeline stall names the material and the node that paid
/// for it — `A9`.
///
/// A lighting model's shader name is the same `Pbr` for every material of a
/// catalogue; the stall has to say which of them the hitch was.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a stall names the material and the node of the draw that paid', () {
    // Mutation: drop `_stallSubject` around the bind in the mesh encoder (or
    // stop `_timedBuild` reading it), and the stall names neither.
    final device = FakeBackend();
    final mesh = DeviceMesh.upload(device, CuboidShape().build());
    final scene = Scene()
      ..add(
        MeshNode(mesh, RenderMaterial(name: 'Bottle glass'), name: 'Bottle')
          ..setPosition(0.0, 0.0, -5.0),
      )
      ..add(CameraNode());
    // Every build counts as a stall at a threshold of nought, so the test
    // does not depend on how slow the fake's link is.
    final renderer = Renderer.create(device: device)
      ..pacing = const FramePacing(stallThreshold: Duration.zero);

    final result = renderer.render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: scene.cameras.single)],
    );

    final lit = result.pipelineStalls.where(
      (PipelineStall s) => s.material != 'DepthPredraw',
    );
    expect(lit, isNotEmpty);
    expect(lit.first.materialName, 'Bottle glass');
    expect(lit.first.node, 'Bottle');
    expect(lit.first.toJson()['materialName'], 'Bottle glass');
    expect(lit.first.toString(), contains('"Bottle glass"'));
  });

  test('a build no draw asked for names nothing', () {
    const stall = PipelineStall(
      material: 'Pbr',
      geometry: PipelineGeometry.plain,
      micros: 9000,
      frame: 3,
    );
    expect(stall.materialName, isNull);
    expect(stall.toJson().containsKey('node'), isFalse);
  });
}
