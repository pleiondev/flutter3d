/// Ways between floors the walk does not join, put there by hand: a ladder
/// up a wall, written into a level as an entity, baked into the mesh, routed
/// over and climbed by an actor.
///
///     dart test test/navmesh_off_mesh_links_test.dart
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition, WorldPositionVector;
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const NavMeshSettings _settings = NavMeshSettings(
  cellSize: 0.25,
  agentRadius: 0.35,
);

Brush _box(double x0, double y0, double z0, double x1, double y1, double z1) =>
    Brush(
      center: WorldPosition((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
      size: Vector3(x1 - x0, y1 - y0, z1 - z0),
    );

/// A floor, and a platform three metres up against its east half: a wall no
/// body walks or jumps.
List<Brush> _wall() => <Brush>[
  _box(-6, -1, -3, 6, 0, 3),
  _box(2, 0, -3, 6, 3, 3),
];

/// A ladder from the foot of the wall to the top of the platform.
const NavLinkDef _ladder = NavLinkDef(
  start: WorldPosition(1.4, 0.0, 0.0),
  end: WorldPosition(2.8, 3.0, 0.0),
  kind: 'ladder',
);

final Vector3 _floor = Vector3(-4.0, 0.0, 0.0);
final Vector3 _top = Vector3(5.0, 3.0, 0.0);

void main() {
  group('a ladder', () {
    test('without it the platform is out of reach', () {
      final mesh = NavMesh.bake(_wall(), settings: _settings);
      expect(mesh.route(_floor, _top)!.complete, isFalse);
    });

    test('carries a route up the wall, and says it is a ladder', () {
      // Mutation: leaving authored links out of the bake leaves the route
      // incomplete at the foot of the wall.
      final mesh = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      final route = mesh.route(_floor, _top)!;
      expect(route.complete, isTrue);
      expect(route.jumps, hasLength(1));
      final crossed = route.crossings.single;
      expect(crossed.kind, 'ladder');
      expect(crossed.isAuthored, isTrue);
      expect(crossed.rise, closeTo(3.0, 0.11));
      // The leg it marks starts at the foot and ends at the top.
      final i = route.jumps.single;
      expect(route.points[i].x, closeTo(1.4, 1e-4));
      expect(route.points[i + 1].y, closeTo(3.0, 0.11));
    });

    test('is climbed down as well, unless it is one way', () {
      final both = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      expect(both.route(_top, _floor)!.complete, isTrue);
      final up = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[
          NavLinkDef(
            start: WorldPosition(1.4, 0.0, 0.0),
            end: WorldPosition(2.8, 3.0, 0.0),
            kind: 'ladder',
            bidirectional: false,
          ),
        ],
      );
      expect(up.route(_floor, _top)!.complete, isTrue);
      expect(up.route(_top, _floor)!.complete, isFalse);
    });

    test('is taken by a route with no jump reach of its own', () {
      // Mutation: filtering authored links by the body's reach, as a jump
      // is, drops a ladder nobody could jump.
      final mesh = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      const reach = JumpReach(jumpSpeed: 1.0, gravity: 9.81, runSpeed: 3.0);
      expect(mesh.route(_floor, _top, jumps: reach)!.complete, isTrue);
    });

    test('priced at its cost, when it has one, so a long climb is avoided', () {
      // Two ladders: a near one priced as a hundred metres and a far one at
      // its length. The route takes the far one.
      final mesh = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[
          NavLinkDef(
            start: WorldPosition(1.4, 0.0, 0.0),
            end: WorldPosition(2.8, 3.0, 0.0),
            kind: 'slow',
            cost: 100.0,
          ),
          NavLinkDef(
            start: WorldPosition(1.4, 0.0, 2.0),
            end: WorldPosition(2.8, 3.0, 2.0),
            kind: 'fast',
          ),
        ],
      );
      expect(mesh.route(_floor, _top)!.crossings.single.kind, 'fast');
    });

    test('an end off the mesh leaves the link out and is reported', () {
      final mesh = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[
          NavLinkDef(
            start: WorldPosition(1.4, 0.0, 0.0),
            end: WorldPosition(40.0, 3.0, 0.0),
          ),
        ],
      );
      expect(mesh.links, isEmpty);
      expect(mesh.unplacedLinks, hasLength(1));
    });

    test('changes the digest, and a mesh without one keeps its own', () {
      final walked = NavMesh.bake(_wall(), settings: _settings);
      final none = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[],
      );
      final linked = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      expect(none.digest, walked.digest);
      expect(linked.digest, isNot(walked.digest));
      // The kind is part of what was baked.
      final door = NavMesh.bake(
        _wall(),
        settings: _settings,
        offMeshLinks: const <NavLinkDef>[
          NavLinkDef(
            start: WorldPosition(1.4, 0.0, 0.0),
            end: WorldPosition(2.8, 3.0, 0.0),
            kind: 'door',
          ),
        ],
      );
      expect(door.digest, isNot(linked.digest));
    });

    test('a jump-only bake keeps the digest it had before authored links', () {
      // The links from a reach alone: their digest is pinned by
      // navmesh_links_test; here, adding no authored link does not move it.
      const reach = JumpReach(jumpSpeed: 7.0, gravity: 24.0, runSpeed: 6.0);
      final a = NavMesh.bake(_wall(), settings: _settings, jumps: reach);
      final b = NavMesh.bake(
        _wall(),
        settings: _settings,
        jumps: reach,
        offMeshLinks: const <NavLinkDef>[],
      );
      expect(b.digest, a.digest);
      expect(b.links.every((l) => !l.isAuthored), isTrue);
    });

    test('is kept when part of a tiled mesh is baked again', () {
      const tiled = NavMeshSettings(
        cellSize: 0.25,
        agentRadius: 0.35,
        tileSize: 8,
        maxEdgeError: 0.1,
      );
      final mesh = NavMesh.bake(
        _wall(),
        settings: tiled,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      final crate = _box(-5, 0, -2.5, -4.5, 1, -2);
      final again = mesh.rebake(
        <Brush>[..._wall(), crate],
        minX: -5,
        minZ: -2.5,
        maxX: -4.5,
        maxZ: -2,
      );
      final whole = NavMesh.bake(
        <Brush>[..._wall(), crate],
        settings: tiled,
        offMeshLinks: const <NavLinkDef>[_ladder],
      );
      expect(again.digest, whole.digest);
      expect(again.route(_floor, _top)!.complete, isTrue);
    });
  });

  group('in a level', () {
    Level level() => Level(
      name: 'wall',
      brushes: _wall(),
      entities: <EntityDef>[
        EntityDef.fromJson(const <String, Object?>{
          'type': 'nav_link',
          'at': <double>[1.4, 0.0, 0.0],
          'props': <String, Object?>{
            'to': <double>[2.8, 3.0, 0.0],
            'kind': 'ladder',
          },
        }),
      ],
    );

    test('a nav_link entity is read as a link, its ends world positions', () {
      final links = NavLinkDef.inLevel(level());
      expect(links, hasLength(1));
      expect(links.single.start, const WorldPosition(1.4, 0.0, 0.0));
      expect(links.single.end, const WorldPosition(2.8, 3.0, 0.0));
      expect(links.single.kind, 'ladder');
      expect(links.single.bidirectional, isTrue);
    });

    test('bakeLevel bakes the level\'s links', () {
      // Mutation: bakeLevel not reading the entities leaves the platform out
      // of reach.
      final mesh = NavMesh.bakeLevel(level(), settings: _settings);
      expect(mesh.route(_floor, _top)!.complete, isTrue);
    });

    test('the kind validates a link with no far end', () {
      final out = <LevelIssue>[];
      const NavLinkKind().validate(
        EntityCheck(
          entity: EntityDef(type: 'nav_link'),
          scope: LevelScope(Level(name: 'empty')),
          out: out,
        ),
      );
      expect(out.single.message, contains('"to"'));
    });
  });

  test('an actor climbs the ladder to a post on the platform', () {
    // Mutation: an actor treating an authored link as a jump stays at the
    // foot of the wall.
    final world = CollisionWorld(
      properties: WorldProperties(gravity: Vector3(0.0, -24.0, 0.0)),
    );
    for (final brush in _wall()) {
      world.addBox(
        brush.center.toVector3Relative(WorldPosition.origin),
        brush.size,
      );
    }
    world.update();
    final system = ActorSystem(world: world, random: GameRandom(3))
      ..navMeshes = <NavMesh>[
        NavMesh.bake(
          _wall(),
          settings: _settings,
          offMeshLinks: const <NavLinkDef>[_ladder],
        ),
      ];
    final actor = system.spawn(
      body: CharacterController(world: world, position: Vector3(-4, 0.9, 0)),
      brain: BehaviorBrain(
        BehaviorTree.read(const <String, Object?>{
          'kind': 'goTo',
          'key': 'post',
          'within': 0.5,
        }, BehaviorKinds()).tree!,
      ),
      facing: Facing(),
      name: 'climber',
    );
    system.entities.set(
      actor.entity,
      Blackboard(
        values: <String, Object?>{
          'post': <double>[_top.x, 3.9, _top.z],
        },
      ),
    );
    for (var i = 0; i < 600; i++) {
      system
        ..beginStep()
        ..step(1.0 / 60.0, focus: Vector3(0, -50, 0));
    }
    final at = actor.body!.position;
    expect(at.y, greaterThan(3.0));
    expect(at.x, closeTo(_top.x, 0.5));
  });
}
