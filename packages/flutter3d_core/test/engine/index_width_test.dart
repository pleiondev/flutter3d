/// The renderer's own draws ask for 32-bit indices only where 16 bits cannot
/// hold them, so a device without `DeviceFeature.indexUint32` draws a frame.
///
/// The fullscreen passes, the sky, the shadow and post passes and the debug
/// overlay draw through an identity index list. It was bound as 32-bit
/// unconditionally, which a device without `indexUint32` refuses at the
/// first fullscreen triangle — the whole frame, for three indices.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_core/src/engine/render/identity_indices.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

void main() {
  test('a frame draws on a device without 32-bit indices', () {
    // Mutation: bind any identity list as `IndexType.int32` again. The
    // masked device then refuses the draw with an
    // UnsupportedCapabilityException naming `index-uint32`.
    final device = MaskedDevice(
      FakeBackend(),
      disabledFeatures: const <DeviceFeature>{DeviceFeature.indexUint32},
    );
    expect(device.features.has(DeviceFeature.indexUint32), isFalse);
    final mesh = DeviceMesh.upload(device, CuboidShape().build());
    final scene = Scene()
      ..add(MeshNode(mesh, RenderMaterial())..setPosition(0.0, 0.0, -5.0))
      ..add(CameraNode());
    final renderer = Renderer.create(device: device)
      ..debugDraw.addLine(
        Vector3.zero(),
        Vector3(1.0, 1.0, -5.0),
        const LinearColor(1.0, 0.0, 0.0),
      );

    final result = renderer.render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: scene.cameras.single)],
    );

    expect(result.drawCalls, greaterThan(0));
    renderer.dispose();
  });

  test('an identity list is 16-bit while it fits and 32-bit past it', () {
    expect(IdentityIndices.typeFor(3), IndexType.int16);
    expect(
      IdentityIndices.typeFor(IdentityIndices.shortLimit),
      IndexType.int16,
    );
    expect(
      IdentityIndices.typeFor(IdentityIndices.shortLimit + 1),
      IndexType.int32,
    );
    final device = FakeBackend();
    final indices = IdentityIndices();
    expect(indices.view(device, 3).lengthInBytes, 6);
    expect(indices.view(device, 70000).lengthInBytes, 280000);
    indices.release(device);
  });
}
