/// Particles, on the CPU — P9, phase 10.
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'core/core.dart' as c;
import 'native_world.dart';

/// How particles move: gravity, the wind they drift towards at [drag] per
/// second, and a floor at [floorY] they bounce off with [restitution] and
/// lose [friction] of their sliding speed on.
///
/// The gravity is required, or read from a world by [ParticleForces.of] —
/// see `CoreClothSettings`.
final class ParticleForces {
  /// Forces falling at [gravity]; still air, no drag and no floor unless
  /// given.
  ParticleForces({
    required this.gravity,
    Vector3? wind,
    this.drag = 0.0,
    this.floorY = double.negativeInfinity,
    this.restitution = 0.0,
    this.friction = 0.0,
  }) : wind = wind ?? Vector3.zero();

  /// Forces in [world], falling at its gravity, in still air with no drag
  /// and no floor.
  factory ParticleForces.of(NativeWorld world) =>
      ParticleForces(gravity: world.gravity);

  /// Gravity, m/s².
  final Vector3 gravity;

  /// The wind's velocity, m/s, that particles drift towards at [drag].
  final Vector3 wind;

  /// How fast a particle drifts towards the [wind], per second, as
  /// v' = w + (v − w) / (1 + drag dt).
  final double drag;

  /// The floor's height, in metres.
  final double floorY;

  /// The fraction of the speed into the floor that bounces back, 0..1.
  final double restitution;

  /// The fraction of the sliding speed lost on the floor, 0..1.
  final double friction;
}

/// One particle to emit.
///
/// A class rather than a record, so it can carry more in a minor without
/// breaking a backend that mixes the system in.
final class NativeParticle {
  /// A particle at [position] moving at [velocity], living [lifeSeconds] seconds.
  const NativeParticle({
    required this.position,
    required this.velocity,
    required this.lifeSeconds,
  });

  /// Where, in metres.
  final Vector3 position;

  /// How fast, in metres a second.
  final Vector3 velocity;

  /// How long it lives, in seconds.
  final double lifeSeconds;

  /// Equal to another with the same fields, as the record it was compared.
  @override
  bool operator ==(Object other) =>
      other is NativeParticle &&
      other.position == position &&
      other.velocity == velocity &&
      other.lifeSeconds == lifeSeconds;

  @override
  int get hashCode => Object.hash(position, velocity, lifeSeconds);

  @override
  String toString() =>
      'NativeParticle(position: $position, velocity: $velocity, life: $lifeSeconds)';
}

/// A set of particle slots, filled round and round, that fall, drift,
/// bounce and die: on the CPU ([NativeParticles]), or on a GPU through the
/// hardware layer (`ParticleCloudWorkload` in `flutter3d_effects`, from
/// [particleKernels]), the same steps. Visual, not the game's state.
///
/// **Mixed in, not implemented**, outside this library: a `base` type, so a
/// member added in a 1.x release arrives with a body and nothing that mixes
/// it in has to change.
abstract base mixin class NativeParticleCloud {
  /// How many slots there are.
  int get capacity;

  /// Puts [particles] into the next slots, the oldest going first.
  void emit(List<NativeParticle> particles);

  /// Steps every living particle as [ParticleCloudStep] says.
  void step(ParticleCloudStep step);

  /// Every slot: position xyz and the life it has left, four floats apiece;
  /// nought or less is dead.
  Float32List read();

  /// Frees the slots.
  void dispose();
}

/// What [NativeParticleCloud.step] is handed: every living particle is
/// stepped [steps] times by [dt] under [forces].
///
/// **One object, so a minor can hand a cloud more** — a collider to bounce
/// off, a field — without breaking one written against 1.0. **Reusable**:
/// a cloud stepped every frame keeps one and sets it before the call; the
/// cloud reads it during the call and does not keep it.
final class ParticleCloudStep {
  /// [steps] steps, one unless given, of [dt] seconds under [forces].
  ParticleCloudStep({required this.forces, required this.dt, this.steps = 1});

  /// What pushes the particles.
  ParticleForces forces;

  /// Each step's length, in seconds.
  double dt;

  /// How many steps.
  int steps;
}

/// [particles] as `f3d_particles_emit` takes them, seven floats apiece, in a
/// block the caller frees.
c.F32s packParticles(List<NativeParticle> particles) {
  final data = c.F32s.alloc(particles.isEmpty ? 7 : particles.length * 7);
  for (var i = 0; i < particles.length; i++) {
    final p = particles[i];
    data[i * 7] = p.position.x;
    data[i * 7 + 1] = p.position.y;
    data[i * 7 + 2] = p.position.z;
    data[i * 7 + 3] = p.velocity.x;
    data[i * 7 + 4] = p.velocity.y;
    data[i * 7 + 5] = p.velocity.z;
    data[i * 7 + 6] = p.lifeSeconds;
  }
  return data;
}

/// [forces] as the core's `F3dParticleForces` in a block of the core's memory the
/// caller frees.
int writeParticleForces(ParticleForces forces) {
  final f = c.coreAlloc(c.F3dParticleForcesLayout.size);
  for (var k = 0; k < 3; k++) {
    c.writeF32(
      f + c.F3dParticleForcesLayout.gravity + k * 4,
      forces.gravity[k],
    );
    c.writeF32(f + c.F3dParticleForcesLayout.wind + k * 4, forces.wind[k]);
  }
  c.writeF32(f + c.F3dParticleForcesLayout.drag, forces.drag);
  c.writeF32(
    f + c.F3dParticleForcesLayout.floorY,
    forces.floorY == double.negativeInfinity ? -3.4e38 : forces.floorY,
  );
  c.writeF32(f + c.F3dParticleForcesLayout.restitution, forces.restitution);
  c.writeF32(f + c.F3dParticleForcesLayout.friction, forces.friction);
  return f;
}

/// Particles stepped by the core on the CPU: the reference for the GPU's,
/// and the fallback where there is none.
final class NativeParticles implements NativeParticleCloud {
  /// [capacity] slots, all dead. Throws an [ArgumentError] for none, or
  /// when the core has no memory.
  NativeParticles(int capacity) : _p = c.f3d_particles_create(capacity) {
    if (_p == 0) {
      throw ArgumentError.value(capacity, 'capacity', 'none, or no memory');
    }
    _finalizer.attach(this, _p, detach: this);
  }

  static final Finalizer<int> _finalizer = Finalizer<int>(
    c.f3d_particles_destroy,
  );

  int _p;

  int get _live {
    if (_p == 0) throw StateError('these particles were disposed');
    return _p;
  }

  @override
  int get capacity => c.f3d_particles_capacity(_live);

  @override
  void emit(List<NativeParticle> particles) {
    final data = packParticles(particles);
    try {
      c.f3d_particles_emit(_live, data, particles.length);
    } finally {
      data.free();
    }
  }

  @override
  void step(ParticleCloudStep request) {
    final forces = request.forces;
    final dt = request.dt;
    final steps = request.steps;
    final f = writeParticleForces(forces);
    try {
      for (var s = 0; s < steps; s++) {
        c.f3d_particles_step(_live, f, dt);
      }
    } finally {
      c.coreFree(f);
    }
  }

  @override
  Float32List read() {
    final n = capacity;
    final out = c.F32s.alloc(n * c.particleFloats);
    try {
      c.f3d_particles_read(_live, out, n);
      return out.copy(n * c.particleFloats);
    } finally {
      out.free();
    }
  }

  @override
  void dispose() {
    if (_p == 0) return;
    _finalizer.detach(this);
    c.f3d_particles_destroy(_p);
    _p = 0;
  }
}
