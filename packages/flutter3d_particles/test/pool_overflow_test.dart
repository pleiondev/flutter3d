/// A full particle pool says how many emissions it turned away in the frame's
/// one list of overflows, `FrameResult.overflows`, on the frame after it
/// happened and not again.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 16;

ParticleEffect _puff(int count) => ParticleEffect(
  count: count,
  emitter: const SphereEmitter(speed: Range.exact(0.0)),
  lifetime: const Range.exact(5.0),
  size: const Range.exact(0.5),
  color: LinearColor(0.8, 0.5, 0.2, 1.0),
);

void main() {
  for (final mesh in <bool>[false, true]) {
    test(
      '${mesh ? 'a mesh' : 'a sprite'} contributor reports its full pool once',
      () {
        final device = CpuDevice(
          width: _size,
          height: _size,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
        );
        final pool = ParticleSystem(capacity: 4);
        final camera = CameraNode();
        final scene = Scene()..add(camera);
        final renderer = Renderer.create(device: device)
          ..renderSteps.addContributor(
            mesh
                ? MeshParticleContributor(
                    pool,
                    mesh: DeviceMesh.upload(device, CuboidShape().build()),
                  )
                : ParticleContributor(pool),
          );
        FrameResult frame() => renderer.render(
          width: _size,
          height: _size,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: const RenderSettings(
            tonemap: false,
            bloom: BloomSettings(enabled: false),
          ),
        );

        // Six asked of a pool of four: two never spawned.
        pool.burst(_puff(6), Vector3(0.0, 0.0, -5.0));
        expect(pool.dropped, 2);
        // Mutation: report `pool.dropped` itself rather than what is new,
        // and the second frame lists the two again.
        expect(
          frame().overflowOf(ParticleContributor.overflowResource),
          const ResourceOverflow(
            resource: ParticleContributor.overflowResource,
            capacity: 4,
            dropped: 2,
          ),
        );
        expect(frame().overflows, isEmpty);
        // Three more turned away, then a reset: the count starts again from
        // nought rather than staying silent until it passes five.
        pool.burst(_puff(3), Vector3(0.0, 0.0, -5.0));
        expect(
          frame().overflowOf(ParticleContributor.overflowResource)?.dropped,
          3,
        );
        pool
          ..resetDropped()
          ..burst(_puff(1), Vector3(0.0, 0.0, -5.0));
        expect(
          frame().overflowOf(ParticleContributor.overflowResource)?.dropped,
          1,
        );
      },
    );
  }
}
