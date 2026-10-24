/// The rules a contact combines its two sides' friction and restitution
/// by, on the reference: each rule's number, how two are decided between,
/// and a slide and a bounce under each — with no rule named, the bits of
/// before.
library;

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1.0 / 60.0;

/// A floor with its top face at y = 0, of no material: the catalogue's
/// default friction and no bounce.
CollisionWorld _ground() {
  final world = CollisionWorld();
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  world.update();
  return world;
}

void _run(Dynamics dynamics, int steps) {
  for (var i = 0; i < steps; i++) {
    dynamics.step(_dt);
    dynamics.world.update();
    dynamics.world.clearKinematicDeltas();
  }
}

/// What a crate of friction [mu] naming [rule] has left of 4 m/s after half
/// a second sliding on the floor.
double _slidOnFloor(double mu, CombineRule? rule) {
  final dynamics = Dynamics(world: _ground());
  final crate = dynamics.add(
    RigidBody(
      world: dynamics.world,
      shape: CollisionBox(Vector3.all(0.25)),
      position: Vector3(0.0, 0.25, 0.0),
      friction: mu,
      frictionCombine: rule,
    ),
  );
  _run(dynamics, 20);
  crate.velocity.setValues(4.0, 0.0, 0.0);
  _run(dynamics, 30);
  return crate.velocity.x;
}

/// What a crate of friction [mu] naming [rule] has left of 4 m/s after half
/// a second sliding on a heavy slab of friction [slabMu] naming
/// [slabRule].
double _slidOnSlab(
  double mu,
  CombineRule? rule,
  double slabMu,
  CombineRule? slabRule,
) {
  final dynamics = Dynamics(world: _ground());
  dynamics.add(
    RigidBody(
      world: dynamics.world,
      shape: CollisionBox(Vector3(4.0, 0.25, 4.0)),
      position: Vector3(0.0, 0.25, 0.0),
      mass: 1e6,
      friction: slabMu,
      frictionCombine: slabRule,
    ),
  );
  final crate = dynamics.add(
    RigidBody(
      world: dynamics.world,
      shape: CollisionBox(Vector3.all(0.25)),
      position: Vector3(0.0, 0.75, 0.0),
      friction: mu,
      frictionCombine: rule,
    ),
  );
  _run(dynamics, 20);
  crate.velocity.setValues(4.0, 0.0, 0.0);
  _run(dynamics, 30);
  return crate.velocity.x;
}

void main() {
  group('the rules', () {
    test('each combines as it says', () {
      expect(CombineRule.geometricMean.combine(0.8, 0.2), closeTo(0.4, 1e-15));
      expect(CombineRule.average.combine(0.8, 0.2), closeTo(0.5, 1e-15));
      expect(CombineRule.min.combine(0.8, 0.2), 0.2);
      expect(CombineRule.multiply.combine(0.8, 0.2), closeTo(0.16, 1e-15));
      expect(CombineRule.max.combine(0.8, 0.2), 0.8);
    });

    test('one named wins over none, and the later of two over the earlier', () {
      expect(CombineRule.between(null, null), isNull);
      expect(CombineRule.between(CombineRule.min, null), CombineRule.min);
      expect(CombineRule.between(null, CombineRule.min), CombineRule.min);
      for (var i = 0; i < CombineRule.values.length; i++) {
        for (var j = 0; j < CombineRule.values.length; j++) {
          final later = CombineRule.values[i > j ? i : j];
          expect(
            CombineRule.between(CombineRule.values[i], CombineRule.values[j]),
            later,
          );
        }
      }
      expect(CombineRule.values.last, CombineRule.max);
    });

    test('are read back by name', () {
      for (final rule in CombineRule.values) {
        expect(CombineRule.byName(rule.name), same(rule));
      }
      expect(CombineRule.byName('harmonicMean'), isNull);
    });
  });

  group('a slide', () {
    // Half a second of sliding takes μ g / 2 off the speed.
    final g = WorldProperties.standard.gravity.length;

    test('against the level, with no rule, is on the body\'s own μ', () {
      expect(_slidOnFloor(0.8, null), closeTo(4.0 - 0.8 * g / 2, 0.05));
    });

    test('against the level, by a rule, meets the default μ of the floor', () {
      final floor = MaterialCatalog.defaultFriction;
      expect(
        _slidOnFloor(0.8, CombineRule.min),
        closeTo(4.0 - 0.8.clamp(0.0, floor) * g / 2, 0.05),
      );
      expect(
        _slidOnFloor(0.2, CombineRule.average),
        closeTo(4.0 - (0.2 + floor) / 2 * g / 2, 0.05),
      );
    });

    test('between bodies, by the rule either names', () {
      expect(
        _slidOnSlab(0.8, null, 0.2, null),
        closeTo(4.0 - 0.4 * g / 2, 0.05),
      );
      expect(
        _slidOnSlab(0.8, CombineRule.min, 0.2, null),
        closeTo(4.0 - 0.2 * g / 2, 0.05),
      );
      expect(
        _slidOnSlab(0.8, null, 0.2, CombineRule.multiply),
        closeTo(4.0 - 0.16 * g / 2, 0.05),
      );
      // Two that differ: the later, max over average.
      expect(
        _slidOnSlab(0.8, CombineRule.average, 0.2, CombineRule.max),
        closeTo(4.0 - 0.8 * g / 2, 0.05),
      );
    });

    test('naming today\'s rules changes no bit', () {
      expect(
        _slidOnSlab(0.8, CombineRule.geometricMean, 0.2, null),
        _slidOnSlab(0.8, null, 0.2, null),
      );
    });
  });

  group('a bounce', () {
    /// What a ball of restitution [e] naming [rule] dropped from two metres
    /// onto a heavy slab of restitution [slabE] comes back at, over what it
    /// arrived at.
    double rebound(double e, CombineRule? rule, double slabE) {
      final dynamics = Dynamics(world: _ground());
      dynamics.add(
        RigidBody(
          world: dynamics.world,
          shape: CollisionBox(Vector3(4.0, 0.25, 4.0)),
          position: Vector3(0.0, 0.25, 0.0),
          mass: 1e6,
          restitution: slabE,
        ),
      );
      final ball = dynamics.add(
        RigidBody(
          world: dynamics.world,
          shape: CollisionSphere(0.25),
          position: Vector3(0.0, 2.75, 0.0),
          restitution: e,
          restitutionCombine: rule,
        ),
      );
      var down = 0.0, up = 0.0;
      for (var i = 0; i < 120; i++) {
        _run(dynamics, 1);
        if (-ball.velocity.y > down) down = -ball.velocity.y;
        if (ball.velocity.y > up) up = ball.velocity.y;
      }
      return up / down;
    }

    test('is the larger with no rule, and the rule\'s with one', () {
      expect(rebound(0.9, null, 0.5), closeTo(0.9, 0.03));
      expect(rebound(0.9, CombineRule.min, 0.5), closeTo(0.5, 0.03));
      expect(rebound(0.9, CombineRule.multiply, 0.5), closeTo(0.45, 0.03));
    });
  });
}
