import 'particle_effect.dart';

/// When a [SubEmitter] fires: at a particle's birth, through its life, at
/// its death, or each time it lands on something.
///
/// A set a later version may add to, so a `final class` with const values
/// rather than an enum: compare against the values, not with a `switch` that
/// names every case.
final class SubEmitterTrigger {
  const SubEmitterTrigger._(this.name);

  /// Once, where and when the particle is born.
  static const SubEmitterTrigger birth = SubEmitterTrigger._('birth');

  /// Continuously while it lives, from wherever it is: a trail. At
  /// [SubEmitter.perSecond] particles a second of the parent's age.
  static const SubEmitterTrigger trail = SubEmitterTrigger._('trail');

  /// Once, where it is when its lifetime runs out. Not for a particle the
  /// pool's `clear` retires, which is an ending nobody staged.
  static const SubEmitterTrigger death = SubEmitterTrigger._('death');

  /// Each time an affector reports that it hit something
  /// (`ParticleStep.collide`): a splash where a drop lands, sparks where a
  /// spark bounces.
  static const SubEmitterTrigger collision = SubEmitterTrigger._('collision');

  /// Every trigger, in the order they are listed above.
  static const List<SubEmitterTrigger> values = <SubEmitterTrigger>[
    birth,
    trail,
    death,
    collision,
  ];

  /// The trigger called [name], or null for one this version does not know:
  /// what a reader of an effect document that names its triggers asks.
  static SubEmitterTrigger? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The trigger's name, as its constant is called.
  final String name;

  @override
  String toString() => 'SubEmitterTrigger.$name';
}

/// A second effect a particle sets off — `F2`: the trail a firework's spark
/// leaves, the burst it ends in, the splash a raindrop makes.
///
/// Listed on the parent's `ParticleEffect.subEmitters`, so every particle of
/// that effect carries it, as it carries its affectors. The child effect is
/// burst (or, for a [SubEmitterTrigger.trail], emitted at a rate) into the
/// same system, at the parent's position, along the parent's direction of
/// travel (the surface's normal for a collision), and the children start
/// with [inheritVelocity] of the parent's velocity added to their own.
/// They belong to the parent's source, so a spark's burst lights what the
/// spark lit.
///
/// **Deterministic, and bounded.** Children are emitted after the step that
/// set them off, in the pool's order, each drawing from its own emission's
/// random stream as every particle does, so the same seed and the same
/// steps give the same children. A child's own sub-emitters fire too, down
/// to [maxDepth] generations below the burst a game made, so an effect that
/// sets itself off cannot fill the pool by recursion; past that, children
/// are made without sub-emitters of their own.
final class SubEmitter {
  /// [effect] set off by [trigger]; [perSecond] is read for a trail only.
  ///
  /// Asserts a rate above nought for a trail and an [inheritVelocity] of
  /// nought or more.
  const SubEmitter({
    required this.trigger,
    required this.effect,
    this.perSecond = 0.0,
    this.inheritVelocity = 0.0,
  }) : assert(
         trigger != SubEmitterTrigger.trail || perSecond > 0.0,
         'a trail needs a rate above nought',
       ),
       assert(inheritVelocity >= 0.0, 'a child cannot inherit backwards');

  /// One burst of [effect] where the parent is born.
  const SubEmitter.birth(this.effect, {this.inheritVelocity = 0.0})
    : trigger = SubEmitterTrigger.birth,
      perSecond = 0.0;

  /// [effect] emitted at [perSecond] from the parent while it lives.
  const SubEmitter.trail(
    this.effect, {
    required this.perSecond,
    this.inheritVelocity = 0.0,
  }) : trigger = SubEmitterTrigger.trail,
       assert(perSecond > 0.0, 'a trail needs a rate above nought');

  /// One burst of [effect] where the parent dies.
  const SubEmitter.death(this.effect, {this.inheritVelocity = 0.0})
    : trigger = SubEmitterTrigger.death,
      perSecond = 0.0;

  /// One burst of [effect] each time the parent hits something.
  const SubEmitter.collision(this.effect, {this.inheritVelocity = 0.0})
    : trigger = SubEmitterTrigger.collision,
      perSecond = 0.0;

  /// Generations of sub-emission below a burst a game made: a spark's trail
  /// and its burst are one, the burst's own embers two, and that is where
  /// the chain stops.
  static const int maxDepth = 3;

  /// What sets [effect] off.
  final SubEmitterTrigger trigger;

  /// The effect set off. For a burst, its `count` particles; for a trail,
  /// one particle at a time at [perSecond].
  final ParticleEffect effect;

  /// Particles a second of the parent's age, for a
  /// [SubEmitterTrigger.trail]; not read for the others.
  final double perSecond;

  /// The share of the parent's velocity each child starts with, on top of
  /// what its own emitter gives it: nought leaves a trail hanging where it
  /// was laid, one carries a burst along with the spark it came from.
  final double inheritVelocity;
}
