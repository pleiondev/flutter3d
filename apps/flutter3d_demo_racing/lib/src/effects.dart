import 'package:flutter3d/flutter3d.dart' show LinearColor;
import 'package:flutter3d_particles/flutter3d_particles.dart';

/// What this game throws into the air, as recipes rather than code.
///
/// The same shape the other two games use: an emitter, a lifetime, a size and a
/// list of affectors, all data. **This game had none of it** — no particles at
/// all, so a car could lock its wheels, slide sideways across a kerb and throw
/// up nothing, and the only thing that changed on screen was a number.
///
/// Colours are linear and their alpha reads as brightness, because these draw
/// additively into an HDR target. A racing palette is dust and rubber smoke:
/// pale, thin, and quick to fade, because it is seen at sixty metres a second
/// and anything that lingers reads as fog.
abstract final class Effects {
  /// Tyre smoke: the wheels turning faster or slower than the road.
  ///
  /// Rises and drifts rather than flying: rubber smoke has almost no momentum
  /// of its own, and a cone of fast particles reads as sparks. What sells it is
  /// how long it hangs, which is why the lifetime is the longest here.
  static final ParticleEffect smoke = ParticleEffect(
    count: 6,
    lifetime: const Range(0.5, 1.1),
    size: const Range(0.35, 0.8),
    color: LinearColor(0.62, 0.60, 0.58, 0.55),
    emitter: const SphereEmitter(
      radius: Range(0.05, 0.2),
      speed: Range(0.4, 1.2),
    ),
    affectors: <ParticleAffector>[
      // Upwards, slightly: smoke off a hot tyre rises, and gravity pulling it
      // down is the difference between smoke and dirt.
      const ParticleGravity(acceleration: 1.1),
      const ParticleDrag(2.6),
      const ParticleSizeOverLife(from: 0.6, to: 2.4),
      const ParticleFade(startsAt: 0.2),
    ],
  );

  /// Dirt thrown by a wheel that has left the road.
  ///
  /// Heavier, faster and much shorter-lived than smoke: this is thrown by the
  /// tyre rather than boiled off it, so it flies and falls.
  static final ParticleEffect dirt = ParticleEffect(
    count: 10,
    lifetime: const Range(0.25, 0.6),
    size: const Range(0.1, 0.26),
    color: LinearColor(0.42, 0.34, 0.22, 0.9),
    emitter: const SphereEmitter(
      radius: Range(0.05, 0.18),
      speed: Range(2.0, 5.0),
    ),
    affectors: <ParticleAffector>[
      // Ballistic: falls by the world's gravity, as everything
      // thrown in this game does (once a fixed -9 of its own).
      const ParticleGravity(),
      const ParticleDrag(1.2),
      const ParticleSizeOverLife(from: 1.0, to: 0.6),
      const ParticleFade(startsAt: 0.5),
    ],
  );

  /// Gravel flicked out of the verge by a wheel that has left the road, which
  /// lands on whatever the camera saw — the tarmac, the kerb, a barrier — and
  /// skips off it.
  ///
  /// Heavier than [dirt] and thrown harder, so it reaches the road beside
  /// the car; what makes it gravel rather than dirt is the landing, against
  /// the frame's own depth, with a bounce and a skid along the surface.
  static final ParticleEffect gravel = ParticleEffect(
    count: 6,
    lifetime: const Range(0.6, 1.2),
    size: const Range(0.05, 0.11),
    color: LinearColor(0.36, 0.33, 0.29, 1.0),
    emitter: const SphereEmitter(
      radius: Range(0.05, 0.2),
      speed: Range(3.0, 6.5),
    ),
    affectors: <ParticleAffector>[
      const ParticleGravity(),
      const ParticleDrag(0.4),
      const ParticleDepthCollision(bounce: 0.35, friction: 0.3),
      const ParticleFade(startsAt: 0.7),
    ],
  );

  /// The scrape of a car against a barrier.
  static final ParticleEffect sparks = ParticleEffect(
    count: 12,
    lifetime: const Range(0.15, 0.4),
    size: const Range(0.04, 0.1),
    // Well above one: sparks are what the bloom is for.
    color: LinearColor(2.4, 1.5, 0.5, 1.0),
    emitter: const SphereEmitter(
      radius: Range(0.0, 0.1),
      speed: Range(3.0, 8.0),
    ),
    affectors: <ParticleAffector>[
      // Ballistic: falls by the world's gravity, as everything
      // thrown in this game does (once a fixed -14 of its own).
      const ParticleGravity(),
      const ParticleDrag(0.8),
      const ParticleSizeOverLife(from: 1.0, to: 0.4),
      const ParticleFade(startsAt: 0.4),
    ],
  );
}
