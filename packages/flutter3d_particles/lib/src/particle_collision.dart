import 'package:vector_math/vector_math.dart';

import 'particle_affector.dart';

/// Stops particles at a level floor, and throws them back up off it.
///
/// **The collision this package can do, and the one it says it cannot.** A
/// particle here is simulated on the CPU, before the frame it is drawn in has
/// a depth buffer, so colliding with the scene's depth — what a GPU particle
/// system does — has nothing to read. What every effect that lands still
/// needs is the floor: a splash that falls through the water it came out of,
/// or sparks that sink into the stone they bounced off, is the tell. A plane
/// at a height is that, and it is exact rather than a guess at the depth a
/// frame might have had.
///
/// An effect document asking for `"against": "depth"` is read and told that
/// this build has no such collision (see `EffectDescription.unsupported`),
/// rather than refused or quietly drawn as something else.
///
/// **Checked before the particle moves**, which is when an affector runs: a
/// particle that would cross the plane during this step has its fall turned
/// into a rise by [bounce] instead, and one already below it — born there, or
/// pushed there by something else — is put back on it.
final class ParticlePlaneCollision extends ParticleAffector {
  /// A floor at [height], 0 m by default, that lands particles dead and
  /// keeps their sideways speed unless [bounce] and [friction] say.
  ///
  /// Asserts that [bounce] is not negative and [friction] is within
  /// nought to one.
  const ParticlePlaneCollision({
    this.height = 0.0,
    this.bounce = 0.0,
    this.friction = 0.0,
  }) : assert(
         bounce >= 0.0,
         'a bounce is a fraction of the fall, never below 0',
       ),
       assert(
         friction >= 0.0 && friction <= 1.0,
         'friction is the fraction of the sideways speed one landing takes',
       );

  /// The floor's height on the y axis, metres.
  final double height;

  /// The fraction of its falling speed a particle keeps going up again: 0
  /// lands dead, 1 bounces as high as it fell.
  final double bounce;

  /// The fraction of its sideways speed a particle loses each landing.
  final double friction;

  @override
  void apply(ParticleStep step) {
    final particle = step.particle;
    final dt = step.dt;
    final position = particle.position;
    final velocity = particle.velocity;
    if (position.y < height) position.y = height;
    if (velocity.y >= 0.0 || position.y + velocity.y * dt >= height) return;
    // `F2`: a landing is what a collision sub-emitter fires on; a particle
    // lying on the floor, pulled into it by one step of gravity and stopped
    // again, is resting there and hits nothing.
    final impact = -velocity.y > restingSpeed;
    velocity
      ..y = -velocity.y * bounce
      ..x *= 1.0 - friction
      ..z *= 1.0 - friction;
    // A fresh vector a hit: the affector is const, and a shared one could
    // be scaled in place by whoever reads it.
    if (impact) step.collide(Vector3(0.0, 1.0, 0.0));
  }

  /// The falling speed below which reaching the floor is resting on it, not
  /// a hit that sets off a collision sub-emitter, in metres per second:
  /// three steps of the Earth's gravity at the system's sub-step.
  static const double restingSpeed = 0.25;
}
