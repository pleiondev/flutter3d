import 'dart:math' as math;

import 'package:flutter3d_matter/flutter3d_matter.dart' show standardGravity;
import 'package:vector_math/vector_math.dart';

import 'particle_affector.dart';
import 'sub_emitter.dart';

/// One particle, reused for the life of the system.
///
/// A pooled object rather than parallel typed arrays. Struct-of-arrays is the
/// faster layout in principle, and at the few thousand particles a corridor
/// shooter puts on screen the difference is not measurable — while the cost of
/// reading fourteen parallel `Float32List`s every time somebody touches this
/// file is paid on every change. Allocated once and reused, which is the part
/// that actually matters.
///
/// An emitter's test, or an emitter of its own, makes one with `Particle()`.
final class Particle {
  /// Where it is, in scene space, in metres; moved by [velocity] each step.
  final Vector3 position = Vector3.zero();

  /// How fast and which way it moves, in metres per second.
  final Vector3 velocity = Vector3.zero();

  /// The particle's colour as a linear RGBA buffer: linear RGB, and an alpha
  /// that behaves as brightness, since these are drawn additively.
  ///
  /// **A vector written in place, not a `LinearColor`, on purpose.** Every
  /// affector writes it every step for every particle, and the draw copies
  /// it straight into the instance buffer; an immutable colour would be an
  /// allocation per particle per step. The name says what the four numbers
  /// are: `LinearColor(p.linearRgba.x, …)` reads one, and
  /// `p.linearRgba.setValues(c.r, c.g, c.b, c.a)` writes one. Named `color`
  /// before 1.0.
  final Vector4 linearRgba = Vector4.zero();

  /// How far the quad is turned about the view axis, in radians.
  ///
  /// Zero for every particle nothing rotates, and the billboard path checks for
  /// that before doing any trigonometry — a burst of two hundred untextured
  /// sparks should not pay for a feature it does not use.
  ///
  /// **Only a billboard turns.** A mesh particle is a shape in the world and
  /// would need a real orientation; this is the angle of a camera-facing quad
  /// about the direction it faces, which is the only rotation a billboard has.
  double rotation = 0.0;

  /// How long it has lived, in seconds.
  double ageSeconds = 0.0;

  /// How long it lives, in seconds.
  double lifetimeSeconds = 0.0;

  /// The billboard's width and height now, in metres.
  double size = 0.0;

  /// The size this particle was born with.
  ///
  /// Kept apart from [size] so an affector that scales over life recomputes
  /// from the original each step. Multiplying [size] repeatedly compounds, and
  /// a particle meant to halve over a second vanishes in a tenth of one.
  double birthSize = 0.0;

  /// Set once when the particle is emitted, so an affector can vary a value per
  /// particle without asking for a random number every step and losing
  /// determinism.
  double seed = 0.0;

  /// What emitted this, for anything that wants to measure a fire rather than
  /// guess at it. Null for a burst that nobody keyed.
  Object? source;

  /// What happens to this particle each step.
  ///
  /// Held here rather than in a map from particle to affectors: the pool is
  /// shared between effects, so a particle outlives the burst that emitted it
  /// and has to carry its own rules — and hashing an object per particle per
  /// step is a cost with nothing to show for it.
  ///
  /// The list is shared with the effect and never mutated.
  List<ParticleAffector> affectors = const <ParticleAffector>[];

  /// The effects this particle sets off — `F2`, its effect's
  /// `ParticleEffect.subEmitters`, shared and never mutated, as [affectors]
  /// is. Empty for a particle [SubEmitter.maxDepth] generations down.
  List<SubEmitter> subEmitters = const <SubEmitter>[];

  /// How many sub-emissions down from a burst a game made this particle
  /// is: nought for that burst's own, one for what they set off.
  int generation = 0;

  /// Whether an affector reported a hit this step (`ParticleStep.collide`):
  /// what a collision [SubEmitter] fires on. The system clears it once it
  /// has looked.
  bool collided = false;

  /// The normal of the surface [collided] reports; unit length.
  final Vector3 collisionNormal = Vector3(0.0, 1.0, 0.0);

  /// The [ageSeconds] of the last hit an affector reported, fired or not;
  /// minus infinity before the first. What tells a landing from its settling
  /// (`ParticleStep.collide`).
  double lastHitAgeSeconds = double.negativeInfinity;

  /// How hard the world this particle is in pulls it down, m/s²: its
  /// system's `ParticleSystem.gravity`, handed over each step, and what a
  /// [ParticleGravity] with no acceleration of its own reads.
  double gravity = standardGravity;

  /// The wind where this particle is, m/s: its system's world's
  /// (`ParticleSystem.world`), handed over each step, and what a
  /// [ParticleDrag] slows it against.
  final Vector3 wind = Vector3.zero();

  /// Whether the slot holds a live particle: set when it is emitted,
  /// cleared when its [ageSeconds] reaches its [lifetimeSeconds].
  bool isAlive = false;

  /// How far through its life, in `[0, 1]`: a fraction of [lifetimeSeconds].
  double get life {
    if (lifetimeSeconds <= 0.0) return 1.0;
    final t = ageSeconds / lifetimeSeconds;
    return t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t);
  }
}

/// A range a value is drawn from when a particle is born.
///
/// A pair rather than a single number, because identical particles read as a
/// texture rather than as an effect — variation in size and lifetime is most of
/// what makes a burst look like one.
final class Range {
  /// Values drawn evenly between [min] and [max]. Checks nothing.
  const Range(this.min, this.max);

  /// Always [value]: no variation.
  const Range.exact(double value) : min = value, max = value;

  /// The least value drawn, in the units of the value it stands for.
  final double min;

  /// The most value drawn, in the units of the value it stands for.
  final double max;

  /// Returns a value drawn evenly from [min] to [max] with [random], or [min]
  /// without drawing when the two are equal.
  double sample(math.Random random) =>
      min == max ? min : min + random.nextDouble() * (max - min);
}
