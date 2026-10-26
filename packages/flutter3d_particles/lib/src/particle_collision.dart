import 'package:flutter3d_core/flutter3d_core.dart'
    show SceneDepthReading, SceneDepthSample;
import 'package:vector_math/vector_math.dart';

import 'particle_affector.dart';

/// Stops particles at a level floor, and throws them back up off it.
///
/// **The floor, exactly.** What every effect that lands needs is the floor:
/// a splash that falls through the water it came out of, or sparks that sink
/// into the stone they bounced off, is the tell. A plane at a height is that,
/// and it is exact where [ParticleDepthCollision], against the depth the
/// camera last saw, is as good as that reading.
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

/// Stops particles against whatever the camera saw: the floor, a wall, a
/// crate, with no collider placed — `F16`, since 1.0.0-rc.3.
///
/// **Against the frame's own depth, read back.** A particle here is
/// simulated on the CPU, before the frame it is drawn in has a depth
/// buffer, so it collides with the last one the renderer read back
/// (`ParticleStep.sceneDepth`, the system's `ParticleSystem.sceneDepth`
/// from `Renderer.createSceneDepthReading`). The GPU backends reduce and read their
/// own depth, and the software one the buffer it rasterised, so a spark
/// bounces off the same step on each. A system with no reading passes
/// through, as an effect document asking for `"against": "depth"` did before
/// there was one.
///
/// **What the depth can say, and what it cannot.** A particle is stopped
/// where the next step would carry it behind the surface the camera saw
/// through it, by at most [thickness]: farther behind than that it is behind
/// the thing, not in it, and falls on. Out of view, or behind something
/// else, nothing was seen and nothing stops it; a surface that moved since
/// the reading is where it was. The surface's facing comes from the cells
/// beside it, so a particle glances off a slope rather than stopping dead.
///
/// **Checked before the particle moves**, as [ParticlePlaneCollision] is:
/// the velocity into the surface is turned back by [bounce], the speed along
/// it loses [friction], and a particle already in it is put back on it. A
/// landing faster than [ParticlePlaneCollision.restingSpeed] is a hit
/// (`ParticleStep.collide`), what a collision sub-emitter fires on.
final class ParticleDepthCollision extends ParticleAffector {
  /// A collision that lands particles dead on whatever the camera saw,
  /// unless [bounce] and [friction] say, through surfaces up to [thickness]
  /// metres deep.
  ///
  /// Asserts a [bounce] of nought or more, a [friction] within nought to
  /// one and a [thickness] above nought.
  const ParticleDepthCollision({
    this.bounce = 0.0,
    this.friction = 0.0,
    this.thickness = defaultThickness,
  }) : assert(
         bounce >= 0.0,
         'a bounce is a fraction of the fall, never below 0',
       ),
       assert(
         friction >= 0.0 && friction <= 1.0,
         'friction is the fraction of the sideways speed one landing takes',
       ),
       assert(thickness > 0.0, 'a surface with no depth stops nothing');

  /// The fraction of its speed into the surface a particle keeps coming
  /// back out: 0 lands dead, 1 bounces as fast as it came.
  final double bounce;

  /// The fraction of its speed along the surface a particle loses each
  /// landing.
  final double friction;

  /// How deep behind the surface the camera saw a particle may be and still
  /// be in it, in metres: past it, the particle is behind the thing.
  final double thickness;

  /// [thickness] when nobody says: half a metre, thicker than a step a
  /// fast spark takes and thinner than most things a camera sees past.
  static const double defaultThickness = 0.5;

  @override
  void apply(ParticleStep step) {
    final depth = step.sceneDepth;
    if (depth == null || !depth.hasReading) return;
    final particle = step.particle;
    final position = particle.position;
    final velocity = particle.velocity;
    // Already in a surface (born there, or carried there by a step the
    // reading did not yet see): back onto it, then turned as below.
    final here = _inside(depth, position);
    if (here != null) position.setFrom(here.surfacePoint);
    final next = here ?? _inside(depth, position + velocity * step.dt);
    if (next == null) return;
    final normal = next.normal;
    final into = velocity.dot(normal);
    if (into >= 0.0) return;
    final impact = -into > ParticlePlaneCollision.restingSpeed;
    final along = velocity - normal * into;
    velocity
      ..setFrom(along * (1.0 - friction))
      ..addScaled(normal, -into * bounce);
    if (impact) step.collide(normal);
  }

  /// What [depth] says of [point] when it is in a surface: behind it by no
  /// more than [thickness]; null when it is in front, too far behind, or
  /// nothing was seen there.
  SceneDepthSample? _inside(SceneDepthReading depth, Vector3 point) {
    final sample = depth.sample(point);
    if (sample == null) return null;
    final behind = sample.behind;
    return behind > 0.0 && behind <= thickness ? sample : null;
  }
}
