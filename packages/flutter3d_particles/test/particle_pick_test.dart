/// Particles answer a pick: `ParticleContributor.hitTest` names the live
/// particle whose disc the ray passes through, `MeshParticleContributor`'s
/// the one whose box it enters, and a mesh in front hides either.
///
///     dart test test/particle_pick_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A system with one still particle of [size] at each of [at].
ParticleSystem _particles(List<Vector3> at, {double size = 1.0}) {
  final system = ParticleSystem(capacity: 16, random: math.Random(1));
  for (final p in at) {
    system.burst(
      ParticleEffect(
        count: 1,
        emitter: const SphereEmitter(speed: Range.exact(0.0)),
        lifetime: const Range.exact(5.0),
        size: Range.exact(size),
        color: LinearColor(1.0, 0.5, 0.2, 1.0),
      ),
      p,
    );
  }
  return system;
}

/// The question down −Z from the origin.
final ContributorHitContext _down = ContributorHitContext(
  ray: LocalRay(Vector3.zero(), Vector3(0.0, 0.0, -1.0)),
  view: CameraView(camera: CameraNode()),
  request: const PickRequest(0.5, 0.5),
  viewportWidth: 64.0,
  viewportHeight: 64.0,
);

void main() {
  group('a billboard', () {
    test('the nearest particle whose disc the ray crosses answers', () {
      // A far one, a near one beside the ray by more than its half size, and
      // one between. Mutation: keep the farthest — the far one answers; test
      // against the full size — the one beside the ray answers.
      final particles = _particles(<Vector3>[
        Vector3(0.0, 0.0, -9.0),
        Vector3(0.7, 0.0, -2.0),
        Vector3(0.2, 0.0, -5.0),
      ]);
      final contributor = ParticleContributor(particles);
      final hit = contributor.hitTest(_down)!;
      expect(identical(hit.contributor, contributor), isTrue);
      expect(hit.element, 2);
      expect(identical(hit.part, particles.aliveAt(2)), isTrue);
      expect(hit.distance, closeTo(5.0, 1e-9));
      expect(hit.position!.z, closeTo(-5.0, 1e-9));
      expect(hit.clippable, isFalse, reason: 'particles are drawn whole');
      expect(hit.occludable, isTrue, reason: 'and depth-tested');
    });

    test('a particle that draws nothing is never hit', () {
      // Mutation: drop the size test — a particle of no size answers.
      final particles = _particles(<Vector3>[
        Vector3(0.0, 0.0, -4.0),
      ], size: 0.0);
      expect(ParticleContributor(particles).hitTest(_down), isNull);
    });

    test('a particle behind the ray is not hit', () {
      final particles = _particles(<Vector3>[Vector3(0.0, 0.0, 3.0)]);
      expect(ParticleContributor(particles).hitTest(_down), isNull);
    });
  });

  group('a mesh particle', () {
    test('the nearest copy whose box the ray enters answers', () {
      // Unit boxes scaled by two: the one at −5 is entered at 4. Mutation:
      // answer the centre's distance — 5; ignore the size — entered at 4.5.
      final mesh = DeviceMesh.upload(
        FakeBackend(),
        CuboidShape(size: Vector3.all(1.0)).build(),
      );
      final particles = _particles(<Vector3>[
        Vector3(0.0, 0.0, -9.0),
        Vector3(0.9, 0.0, -5.0),
        Vector3(3.0, 0.0, -2.0),
      ], size: 2.0);
      final contributor = MeshParticleContributor(particles, mesh: mesh);
      final hit = contributor.hitTest(_down)!;
      expect(hit.element, 1);
      expect(identical(hit.part, particles.aliveAt(1)), isTrue);
      expect(hit.distance, closeTo(4.0, 1e-9));
      expect(hit.clippable, isFalse);
    });
  });

  test('a pick names a particle, and a box in front hides it', () async {
    // Through the software rasteriser. Mutation: answer null from
    // `hitTest`, as rc.2 did — the holder stays empty.
    final device = CpuDevice(
      width: 64,
      height: 64,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final camera = CameraNode(
      projection: const PerspectiveProjection(
        fieldOfView: 1.0,
        near: 0.1,
        far: 100.0,
      ),
    );
    final particles = _particles(<Vector3>[Vector3(0.0, 0.0, -6.0)]);
    final contributor = ParticleContributor(particles);
    final scene = Scene()..add(camera);
    final renderer = Renderer.create(device: device)
      ..renderSteps.addContributor(contributor);

    Future<List<ContributorHit>> pick() async {
      final hits = ContributorHits();
      final mesh = renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
      renderer.render(
        width: 64,
        height: 64,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
      );
      await mesh;
      return hits.all;
    }

    final seen = await pick();
    expect(seen.map((ContributorHit hit) => hit.contributor), <Object>[
      contributor,
    ]);
    expect(seen.single.distance, closeTo(5.9, 1e-3));

    scene.add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
        RenderMaterial(lighting: LightingModel.unlit),
      )..setPosition(0.0, 0.0, -3.0),
    );
    expect(await pick(), isEmpty, reason: 'the box is in front of it');
  });
}
