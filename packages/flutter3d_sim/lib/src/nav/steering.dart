/// Steering a body by where it wants to be, in plan: arrive at a post,
/// pursue something moving, keep with a flock.
///
/// ## A velocity wanted, not a force
///
/// Each answers the velocity a body would like this step, no faster than
/// its top speed, as [Avoidance.velocity] takes it for its preferred
/// velocity: steer, then avoid, then hand the result to the controller. A
/// route over the mesh says where to go next; these say how to come at it.
///
/// ## The same on every machine
///
/// Arithmetic only — products, sums, square roots — over neighbours in the
/// order they are given. Nothing is kept from one step to the next.
library;

import 'dart:math' as math;

import 'avoidance.dart';

/// How much each of a flock's three urges counts.
final class FlockWeights {
  /// Weights of one each, separation half again, keeping apart within
  /// [separationDistance] metres.
  const FlockWeights({
    this.separation = 1.5,
    this.alignment = 1.0,
    this.cohesion = 1.0,
    this.separationDistance = 1.0,
  });

  /// How strongly a body moves away from neighbours nearer than
  /// [separationDistance], a weight against [alignment] and [cohesion].
  final double separation;

  /// How strongly a body takes up its neighbours' mean velocity, a weight.
  final double alignment;

  /// How strongly a body moves towards its neighbours' middle, a weight.
  final double cohesion;

  /// How near a neighbour has to be to push, in metres.
  final double separationDistance;
}

/// Arrive, pursue and flock, each a velocity wanted in plan.
abstract final class Steering {
  /// Towards (`targetX`, `targetZ`) at [maxSpeed], slowing in proportion
  /// inside [slowingRadius] so the body stops on the point rather than past
  /// it; nought on it.
  static AvoidanceVelocity arrive({
    required double x,
    required double z,
    required double targetX,
    required double targetZ,
    required double maxSpeed,
    required double slowingRadius,
  }) {
    final dx = targetX - x;
    final dz = targetZ - z;
    final distance = math.sqrt(dx * dx + dz * dz);
    if (distance == 0.0) return const AvoidanceVelocity(x: 0.0, z: 0.0);
    final speed = slowingRadius > 0.0 && distance < slowingRadius
        ? maxSpeed * distance / slowingRadius
        : maxSpeed;
    return AvoidanceVelocity(
      x: dx / distance * speed,
      z: dz / distance * speed,
    );
  }

  /// At [maxSpeed] towards where a target at (`targetX`, `targetZ`) moving
  /// at (`targetVx`, `targetVz`) will be when the body could reach it: the
  /// time to cover today's distance at top speed, at most [maxLeadSeconds].
  static AvoidanceVelocity pursue({
    required double x,
    required double z,
    required double targetX,
    required double targetZ,
    required double targetVx,
    required double targetVz,
    required double maxSpeed,
    double maxLeadSeconds = 2.0,
  }) {
    final dx = targetX - x;
    final dz = targetZ - z;
    final distance = math.sqrt(dx * dx + dz * dz);
    final lead = maxSpeed <= 0.0
        ? 0.0
        : math.min(maxLeadSeconds, distance / maxSpeed);
    return _toward(
      targetX + targetVx * lead - x,
      targetZ + targetVz * lead - z,
      maxSpeed,
    );
  }

  /// A body at ([x], [z]) moving at ([vx], [vz]) among [neighbors]: its
  /// velocity, plus apart from those within the separation distance, plus
  /// towards their mean velocity, plus towards their middle, each by its
  /// weight, no faster than [maxSpeed]. Alone, its own velocity.
  static AvoidanceVelocity flock({
    required double x,
    required double z,
    required double vx,
    required double vz,
    required List<AvoidanceNeighbor> neighbors,
    required double maxSpeed,
    FlockWeights weights = const FlockWeights(),
  }) {
    if (neighbors.isEmpty) return AvoidanceVelocity(x: vx, z: vz);
    var apartX = 0.0;
    var apartZ = 0.0;
    var meanVx = 0.0;
    var meanVz = 0.0;
    var middleX = 0.0;
    var middleZ = 0.0;
    final near = weights.separationDistance;
    for (final n in neighbors) {
      final dx = x - n.x;
      final dz = z - n.z;
      final d = math.sqrt(dx * dx + dz * dz);
      if (d > 0.0 && d < near) {
        // Harder the nearer: nought at the edge, one when touching.
        final push = (near - d) / near / d;
        apartX += dx * push;
        apartZ += dz * push;
      }
      meanVx += n.vx;
      meanVz += n.vz;
      middleX += n.x;
      middleZ += n.z;
    }
    final count = neighbors.length.toDouble();
    meanVx /= count;
    meanVz /= count;
    middleX = middleX / count - x;
    middleZ = middleZ / count - z;
    final wantX =
        vx +
        apartX * weights.separation * maxSpeed +
        (meanVx - vx) * weights.alignment +
        middleX * weights.cohesion;
    final wantZ =
        vz +
        apartZ * weights.separation * maxSpeed +
        (meanVz - vz) * weights.alignment +
        middleZ * weights.cohesion;
    final speed = math.sqrt(wantX * wantX + wantZ * wantZ);
    if (speed <= maxSpeed) return AvoidanceVelocity(x: wantX, z: wantZ);
    return AvoidanceVelocity(
      x: wantX / speed * maxSpeed,
      z: wantZ / speed * maxSpeed,
    );
  }

  /// ([dx], [dz]) scaled to [speed]; nought for no direction.
  static AvoidanceVelocity _toward(double dx, double dz, double speed) {
    final length = math.sqrt(dx * dx + dz * dz);
    if (length == 0.0) return const AvoidanceVelocity(x: 0.0, z: 0.0);
    return AvoidanceVelocity(x: dx / length * speed, z: dz / length * speed);
  }
}
