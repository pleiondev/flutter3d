/// Steering in plan: arriving without overshooting, pursuing where a target
/// will be, and a flock that keeps apart, heads one way and holds together.
///
///     dart test test/steering_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

double _speed(AvoidanceVelocity v) => math.sqrt(v.x * v.x + v.z * v.z);

AvoidanceNeighbor _at(double x, double z, {double vx = 0, double vz = 0}) =>
    AvoidanceNeighbor(x: x, z: z, vx: vx, vz: vz, radius: 0.3);

void main() {
  group('arrive', () {
    test('runs at top speed far off and slows inside the radius', () {
      final far = Steering.arrive(
        x: 0,
        z: 0,
        targetX: 10,
        targetZ: 0,
        maxSpeed: 4,
        slowingRadius: 2,
      );
      expect(far.x, closeTo(4, 1e-9));
      // Mutation: seeking at top speed all the way overshoots the post.
      final near = Steering.arrive(
        x: 9,
        z: 0,
        targetX: 10,
        targetZ: 0,
        maxSpeed: 4,
        slowingRadius: 2,
      );
      expect(near.x, closeTo(2, 1e-9));
      final there = Steering.arrive(
        x: 10,
        z: 0,
        targetX: 10,
        targetZ: 0,
        maxSpeed: 4,
        slowingRadius: 2,
      );
      expect(_speed(there), 0);
    });
  });

  group('pursue', () {
    test('aims where a moving target will be, not where it is', () {
      // A target crossing from left to right, ten metres ahead.
      final v = Steering.pursue(
        x: 0,
        z: 0,
        targetX: 0,
        targetZ: 10,
        targetVx: 3,
        targetVz: 0,
        maxSpeed: 5,
      );
      // Mutation: seeking the target's position runs straight up the z
      // axis, behind it.
      expect(v.x, greaterThan(0.5));
      expect(_speed(v), closeTo(5, 1e-9));
    });

    test('a still target is sought straight', () {
      final v = Steering.pursue(
        x: 0,
        z: 0,
        targetX: 3,
        targetZ: 4,
        targetVx: 0,
        targetVz: 0,
        maxSpeed: 5,
      );
      expect(v.x, closeTo(3, 1e-9));
      expect(v.z, closeTo(4, 1e-9));
    });
  });

  group('flock', () {
    test('keeps apart from a neighbour too close', () {
      final v = Steering.flock(
        x: 0,
        z: 0,
        vx: 0,
        vz: 0,
        neighbors: <AvoidanceNeighbor>[_at(0.5, 0)],
        maxSpeed: 2,
        weights: const FlockWeights(alignment: 0, cohesion: 0),
      );
      expect(v.x, lessThan(0));
    });

    test('heads the way its neighbours head', () {
      final v = Steering.flock(
        x: 0,
        z: 0,
        vx: 0,
        vz: 0,
        neighbors: <AvoidanceNeighbor>[_at(3, 0, vz: 2), _at(-3, 0, vz: 2)],
        maxSpeed: 2,
        weights: const FlockWeights(separation: 0, cohesion: 0),
      );
      expect(v.z, greaterThan(0));
      expect(v.x.abs(), lessThan(1e-9));
    });

    test('closes on the middle of a flock it strays from', () {
      final v = Steering.flock(
        x: 0,
        z: 0,
        vx: 0,
        vz: 0,
        neighbors: <AvoidanceNeighbor>[_at(4, 4), _at(4, 6)],
        maxSpeed: 2,
        weights: const FlockWeights(separation: 0, alignment: 0),
      );
      expect(v.x, greaterThan(0));
      expect(v.z, greaterThan(0));
      expect(_speed(v), lessThanOrEqualTo(2 + 1e-9));
    });

    test('alone, it keeps its own velocity', () {
      final v = Steering.flock(
        x: 0,
        z: 0,
        vx: 1,
        vz: 0,
        neighbors: const <AvoidanceNeighbor>[],
        maxSpeed: 2,
      );
      expect(v.x, 1);
      expect(v.z, 0);
    });
  });
}
