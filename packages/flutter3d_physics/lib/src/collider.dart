import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Registration;
import 'package:vector_math/vector_math.dart';

import 'collision_shape.dart';
import 'collision_world.dart';

/// How a collider takes part in the world.
///
/// The same three roles Flame's `CollisionType` names, with the meanings a 3D
/// game needs: what blocks movement, what moves under its own control, and what
/// only reports that something passed through it.
///
/// **An open class with constants, not an enum** (§A.2 of
/// `tasks/1.0-api-review.md`): a later minor may add a role — a one-way
/// platform, a sensor that blocks some layers — and a `switch` written
/// against three values would stop compiling. A `switch` over this needs a
/// default; [name] is its word in a file.
final class ColliderKind {
  const ColliderKind._(this.name, {required this.blocks});

  /// Never moves, blocks movement. Level geometry.
  static const ColliderKind static = ColliderKind._('static', blocks: true);

  /// Moved by game logic rather than by physics, blocks movement, and carries
  /// anything standing on it. Doors, lifts, platforms.
  static const ColliderKind kinematic = ColliderKind._(
    'kinematic',
    blocks: true,
  );

  /// Blocks nothing and reports overlap. Pickups, damage volumes, the button at
  /// the end of a corridor, the line that finishes the level.
  ///
  /// The reason this belongs in the collision system rather than beside it: a
  /// second system with its own broadphase and its own idea of what overlaps
  /// what is a second system that can disagree with the first one, and the
  /// disagreements show up as a pickup you cannot collect while standing
  /// visibly inside it.
  static const ColliderKind trigger = ColliderKind._('trigger', blocks: false);

  /// Every kind this build knows, in the order the enum declared them.
  static const List<ColliderKind> values = <ColliderKind>[
    static,
    kinematic,
    trigger,
  ];

  /// The kind written as [name]; null for a word this build does not know.
  static ColliderKind? byName(String name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }

  /// The kind's word in a file and a message.
  final String name;

  /// Whether a collider of this kind blocks movement.
  final bool blocks;

  @override
  String toString() => 'ColliderKind.$name';
}

/// The one layer constant that means the same thing in every game.
///
/// A collider takes part in a test when each side is in the other's mask —
/// that rule is this package's, and it is what keeps a rocket from colliding
/// with the player who fired it and a player-only trigger from firing when
/// something else walks over it.
///
/// **Which bit means what is not this package's business.** This class used to
/// name `world`, `player`, `monster`, `projectile`, `pickup` and `trigger`,
/// which was three names too many the moment a collision world stopped being
/// part of one game. A game declares its own; see `CollisionLayers` in
/// `flutter3d_game`, which still names those five and forwards [all] here.
///
/// Two of the old six went nowhere: `projectile` and `solid` had no user
/// anywhere in the workspace, so they were deleted rather than moved.
abstract final class Layers {
  /// Every bit set. The default mask: see everything, and let the other side
  /// decide whether it wants to be seen.
  static const int all = 0xFFFFFFFF;
}

/// Told when colliders begin, continue and stop overlapping.
///
/// Attached to a [Collider], the way Flame attaches `CollisionCallbacks` to a
/// component. [CollisionContext.self] is always the collider the listener
/// belongs to, so an implementation never has to work out which of the two
/// it is.
///
/// A mixin class rather than an interface so a monster or a pickup can take the
/// three defaults and override only the one it cares about — which is almost
/// always [onCollisionStart].
abstract base mixin class CollisionListener {
  /// Called on the first step the pair overlaps. Nothing, by default.
  void onCollisionStart(CollisionContext context) {}

  /// Called for every step the pair stays overlapping, the first one excepted.
  void onCollision(CollisionContext context) {}

  /// Called on the first step the pair no longer overlaps. Nothing, by
  /// default.
  void onCollisionEnd(CollisionContext context) {}
}

/// What a [CollisionListener] is told: its own collider and the one it met.
///
/// **One object, so a minor can hand a listener more** — where they touch,
/// how hard — without breaking a listener written against 1.0. **Reused**:
/// the world owns one and sets it before every call of every pair of every
/// step, so a step's contacts allocate nothing for it; a listener reads it
/// during the call and does not keep it (keeping [self] or [other] is
/// fine).
final class CollisionContext {
  /// A context telling [self]'s listener that it met [other].
  CollisionContext({required this.self, required this.other});

  /// The collider the listener belongs to.
  Collider self;

  /// The collider it met.
  Collider other;
}

/// A shape, somewhere, that takes part in collision.
final class Collider {
  /// A collider of [shape] at [position] (copied; the origin by default),
  /// static on layer bit zero and testing every layer unless told
  /// otherwise. Its bounds are computed here.
  Collider({
    required this.shape,
    Vector3? position,
    this.kind = ColliderKind.static,
    // Bit zero, which a game usually calls its world. Written as a number
    // because naming it here is the mistake this package was extracted to
    // stop making.
    this.layer = 1 << 0,
    this.mask = Layers.all,
    this.userData,
    this.material,
  }) : position = position?.clone() ?? Vector3.zero() {
    refreshBounds();
  }

  /// The volume this collider occupies, centred on [position]. A new shape
  /// is seen by queries once [refreshBounds] has run.
  CollisionShape shape;

  /// Centre of the shape, in world space.
  final Vector3 position;

  /// Whether it blocks and who moves it: static level geometry, a
  /// kinematic body moved by game logic, or a trigger that only reports.
  ColliderKind kind;

  /// Which layer this collider is on.
  int layer;

  /// Which layers this collider tests against.
  int mask;

  /// The world this collider is in, once it has been added to one.
  ///
  /// Set by [CollisionWorld.add] and cleared by [CollisionWorld.remove], and
  /// by nothing else: a collider that said it was in a world the world had
  /// never filed it in would be asked for by a listener and never found.
  CollisionWorld? get world => _world;
  CollisionWorld? _world;

  /// Replaced, never changed in place, so a step walks the list it started
  /// with while a listener cancels itself, and allocates nothing for it.
  List<CollisionListener> _listeners = const <CollisionListener>[];

  /// Everything told what this collider touches, in the order it asked;
  /// empty for the overwhelming majority — every brush in the level — and
  /// the world only walks colliders with one, so silence is free.
  List<CollisionListener> get listeners => _listeners;

  /// Tells [listener] what this collider begins, goes on and stops touching,
  /// until the answer is cancelled.
  ///
  /// **A subscription, not a slot.** A collider may be heard by a trigger
  /// and by the Flame component wrapping it at once, and a second listener
  /// set into a slot silently took the first one's place. One asked for
  /// after the collider is already in the world is heard from the next
  /// step: the normal case, since a mechanism wraps a collider the level
  /// reader placed a moment earlier.
  Registration onContact(CollisionListener listener) {
    _listeners = List<CollisionListener>.unmodifiable(<CollisionListener>[
      ..._listeners,
      listener,
    ]);
    world?.refreshReporter(this);
    return Registration(() {
      if (!_listeners.contains(listener)) return;
      _listeners = List<CollisionListener>.unmodifiable(<CollisionListener>[
        for (final l in _listeners)
          if (!identical(l, listener)) l,
      ]);
      world?.refreshReporter(this);
    });
  }

  /// What this collider is made of, from the world's `MaterialCatalog`
  /// (`CollisionWorld.materials`), or null for nothing in particular.
  ///
  /// **The numbers a body's own fields leave unsaid.** A `RigidBody` made
  /// with a material and no friction or restitution of its own takes the
  /// material's; two colliders that both have one meet as
  /// `MaterialCatalog.contact` says — a measured pair, or the engine's rule
  /// over their own — in the reference `Dynamics`. A file names it by its
  /// id (`PhysicalMaterial.id`).
  ///
  /// Given when the collider is made: what a body is made of does not change
  /// under the solver's contacts.
  final PhysicalMaterial? material;

  /// Whatever the game wants to find its way back to: a monster, a pickup, the
  /// definition of the door this collider belongs to.
  ///
  /// Untyped because the physics has no business knowing any of those types,
  /// and a generic parameter would spread through every query signature to buy
  /// one cast at the call site.
  Object? userData;

  /// How far this collider moved during the current step.
  ///
  /// Only meaningful for [ColliderKind.kinematic], and only the character
  /// controller reads it — to carry a player standing on a lift, which
  /// collision response alone cannot do.
  final Vector3 delta = Vector3.zero();

  /// How fast this collider's *surface* drags whatever stands on it, in m/s.
  ///
  /// Independent of [delta], and the difference is the whole point: a lift
  /// moves, so its transform changed and [delta] says by how much; a conveyor
  /// belt does not move at all and only its skin does. Both carry a passenger,
  /// and until this existed only the first could.
  ///
  /// A travelator, a river, a boost pad, an escalator and a rotating disc
  /// (roughly) are all this vector. The engine never learns which.
  ///
  /// Read by the character controller when it decides what is carrying it.
  /// Zero on everything by default, so nothing changes for a collider that
  /// never sets it.
  final Vector3 surfaceVelocity = Vector3.zero();

  /// True when this collider blocks movement.
  bool get isSolid => kind.blocks;

  /// Whether [other] and this one should be tested at all.
  bool interactsWith(Collider other) =>
      (mask & other.layer) != 0 && (other.mask & layer) != 0;

  /// Moves the collider, recording the motion for anything riding it.
  void moveTo(Vector3 to) {
    delta.setFrom(to - position);
    position.setFrom(to);
  }

  /// Cached bounds, refreshed by the world when it indexes this collider.
  final Aabb3 bounds = Aabb3();

  /// Where the broadphase last saw this collider.
  ///
  /// [moveTo] moves [position] and nothing else — the grid is rebuilt once a
  /// step, and until it is, [bounds] describes where this was when it was last
  /// indexed. That is one step behind for anything that has moved this step,
  /// and it has to be, because a narrow phase testing a mover where it *is*
  /// while the grid answers for where it *was* misses it in whichever cell it
  /// has left: the collider is never handed to the test at all.
  ///
  /// So this is the position every query moves a body against, named rather
  /// than fished back out of the middle of [bounds].
  final Vector3 indexedAt = Vector3.zero();

  /// Recomputes [bounds] from [shape] at [position], and records that
  /// position as [indexedAt].
  void refreshBounds() {
    shape.computeBounds(position, bounds);
    indexedAt.setFrom(position);
  }
}

/// Files [collider] as in [world], or in none: [CollisionWorld]'s own door to
/// [Collider.world], not exported.
void fileColliderInWorld(Collider collider, CollisionWorld? world) =>
    collider._world = world;

/// What a step does to a [Collider] once it has been moved and read: in
/// `package:flutter3d_physics/backend.dart`, as [CollisionWorldStepping].
extension ColliderStepping on Collider {
  /// Forgets this step's motion: [delta] back to zero.
  void clearDelta() => delta.setZero();
}
