import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Layers these tests name, as a game would.
abstract final class _Layer {
  static const int world = 1 << 0;
  static const int player = 1 << 1;
  static const int monster = 1 << 2;
  static const int trigger = 1 << 5;
}

/// Rays cast elsewhere, as a core casts them: records what it was asked
/// and meets nothing.
final class _CountingRays extends WorldRays {
  final List<RayQuery> asked = <RayQuery>[];
  final List<int> masks = <int>[];

  @override
  bool rayCast(RayQuery query) {
    asked.add(query);
    masks.add(query.mask);
    query.out.reset();
    return false;
  }
}

/// A corridor along +x from the origin: the player at the origin, a
/// trigger at 2, a monster at 3, a pane of glass at 4 and a wall at 6.
final class _Corridor {
  _Corridor() {
    player = world.add(
      Collider(
        shape: CollisionBox(Vector3.all(0.4)),
        kind: ColliderKind.kinematic,
        layer: _Layer.player,
        userData: 'player',
      ),
    );
    trigger = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.2, 2.0, 2.0)),
        position: Vector3(2.0, 0.0, 0.0),
        kind: ColliderKind.trigger,
        layer: _Layer.trigger,
        userData: 'trigger',
      ),
    );
    monster = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.2, 2.0, 2.0)),
        position: Vector3(3.0, 0.0, 0.0),
        kind: ColliderKind.kinematic,
        layer: _Layer.monster,
        userData: 'monster',
      ),
    );
    glass = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.2, 2.0, 2.0)),
        position: Vector3(4.0, 0.0, 0.0),
        userData: 'glass',
      ),
    );
    wall = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.2, 2.0, 2.0)),
        position: Vector3(6.0, 0.0, 0.0),
        userData: 'wall',
      ),
    );
    world.update();
  }

  final CollisionWorld world = CollisionWorld();
  late final Collider player, trigger, monster, glass, wall;
}

void main() {
  // One rule, four queries: not the monsters, not oneself, and through
  // glass.
  QueryFilter shot(_Corridor c) => QueryFilter(
    mask: Layers.all & ~_Layer.monster,
    ignore: c.player,
    allow: (contact) => contact.other.userData != 'glass',
  );

  group('one QueryFilter drives all four queries', () {
    test('a ray passes the monster and the glass and meets the wall', () {
      final c = _Corridor();
      final hit = RayHit();
      expect(
        c.world.rayCast(
          Vector3.zero(),
          Vector3(1.0, 0.0, 0.0),
          20.0,
          hit,
          filter: shot(c),
        ),
        isTrue,
      );
      expect(hit.collider, same(c.wall));
      expect(hit.distance, closeTo(5.8, 1e-6));
    });

    test('a sweep passes the same and stops at the wall', () {
      final c = _Corridor();
      final hit = SweepHit();
      expect(
        c.world.sweep(
          CollisionBox(Vector3.all(0.4)),
          Vector3.zero(),
          Vector3(10.0, 0.0, 0.0),
          hit,
          filter: shot(c),
        ),
        isTrue,
      );
      expect(hit.collider, same(c.wall));
    });

    test('an overlap finds the wall only', () {
      final c = _Corridor();
      final out = <Collider>[];
      c.world.overlap(
        CollisionBox(Vector3(4.0, 1.0, 1.0)),
        Vector3(3.0, 0.0, 0.0),
        out,
        filter: shot(c),
      );
      // The overlap's own default meets triggers; the filter left it so.
      expect(out.map((x) => x.userData), unorderedEquals(['trigger', 'wall']));
      c.world.overlap(
        CollisionBox(Vector3(4.0, 1.0, 1.0)),
        Vector3(3.0, 0.0, 0.0),
        out,
        filter: QueryFilter(
          mask: Layers.all & ~_Layer.monster,
          ignore: c.player,
          triggers: false,
          allow: (contact) {
            expect(contact.normal, Vector3.zero());
            return contact.other.userData != 'glass';
          },
        ),
      );
      expect(out, [c.wall]);
    });

    test('a depenetration is pushed by the wall only', () {
      final c = _Corridor();
      final push = Vector3.zero();
      // A box half a metre wide centred at 3.9: inside the monster's edge,
      // the glass and nothing else.
      expect(
        c.world.depenetrate(
          Vector3(3.9, 0.0, 0.0),
          Vector3.all(0.25),
          push,
          filter: shot(c),
        ),
        isFalse,
      );
      expect(push, Vector3.zero());
      // Inside the wall, it is pushed out of it.
      expect(
        c.world.depenetrate(
          Vector3(5.7, 0.0, 0.0),
          Vector3.all(0.25),
          push,
          filter: shot(c),
        ),
        isTrue,
      );
      expect(push.x, lessThan(0.0));
    });
  });

  group('beside the query\'s own parameters', () {
    test('the masks are taken together', () {
      final c = _Corridor();
      final hit = RayHit();
      c.world.rayCast(
        Vector3.zero(),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        hit,
        mask: Layers.all & ~_Layer.world,
        filter: QueryFilter(mask: Layers.all & ~_Layer.monster),
      );
      // Neither the glass and the wall (the world's layer) nor the monster:
      // the player itself is at the origin and the ray starts inside it,
      // which a box does not report.
      expect(hit.didHit, isFalse);
    });

    test('both ignored colliders are passed', () {
      final c = _Corridor();
      final hit = RayHit();
      c.world.rayCast(
        Vector3(-1.0, 0.0, 0.0),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        hit,
        ignore: c.player,
        filter: QueryFilter(ignore: c.monster),
      );
      expect(hit.collider, same(c.glass));
    });

    test('the filter\'s triggers win over the query\'s own', () {
      final c = _Corridor();
      final hit = RayHit();
      c.world.rayCast(
        Vector3.zero(),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        hit,
        ignore: c.player,
        includeTriggers: true,
        filter: const QueryFilter(triggers: false),
      );
      expect(hit.collider, same(c.monster));
      c.world.rayCast(
        Vector3.zero(),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        hit,
        ignore: c.player,
        filter: const QueryFilter(triggers: true),
      );
      expect(hit.collider, same(c.trigger));
    });

    test('a sweep meets a trigger only when the filter asks', () {
      final c = _Corridor();
      final hit = SweepHit();
      final shape = CollisionBox(Vector3.all(0.4));
      c.world.sweep(shape, Vector3.zero(), Vector3(10.0, 0.0, 0.0), hit);
      expect(hit.collider, same(c.monster));
      c.world.sweep(
        shape,
        Vector3.zero(),
        Vector3(10.0, 0.0, 0.0),
        hit,
        filter: const QueryFilter(triggers: true),
      );
      expect(hit.collider, same(c.trigger));
    });

    test('the query\'s allow and the filter\'s must both accept', () {
      final c = _Corridor();
      final hit = SweepHit();
      c.world.sweep(
        CollisionBox(Vector3.all(0.4)),
        Vector3.zero(),
        Vector3(10.0, 0.0, 0.0),
        hit,
        allow: (contact) => contact.other.userData != 'monster',
        filter: QueryFilter(
          allow: (contact) => contact.other.userData != 'glass',
        ),
      );
      expect(hit.collider, same(c.wall));
    });
  });

  group('a core that casts the rays', () {
    test('is handed the filter\'s layers and ignored collider', () {
      final c = _Corridor();
      final rays = _CountingRays();
      c.world.rays = rays;
      c.world.rayCast(
        Vector3.zero(),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        RayHit(),
        mask: ~_Layer.player,
        filter: QueryFilter(mask: ~_Layer.monster, ignore: c.player),
      );
      expect(rays.asked, hasLength(1));
      expect(rays.masks.single, ~_Layer.player & ~_Layer.monster);
      expect(rays.asked.single.ignore, same(c.player));
    });

    test('is passed by for a predicate, which only Dart can call', () {
      final c = _Corridor();
      final rays = _CountingRays();
      c.world.rays = rays;
      final hit = RayHit();
      c.world.rayCast(
        Vector3.zero(),
        Vector3(1.0, 0.0, 0.0),
        20.0,
        hit,
        filter: shot(c),
      );
      expect(rays.asked, isEmpty);
      expect(hit.collider, same(c.wall));
    });
  });
}
