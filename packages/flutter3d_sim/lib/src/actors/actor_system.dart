/// Everything in the world that walks and can be hurt, and the machinery all of
/// it shares whatever game it is in.
///
/// ## What it does, and what it refuses to
///
/// It steps bodies, throttles thinking, turns actors towards things, steers
/// them round corners, tests lines of sight, applies damage, counts deaths and
/// stops corpses blocking corridors. **It has no idea what any of them is
/// doing.** That is [Brain], and the shooter's chase-and-attack machine — with
/// its alert pause, its flinch roll and its weapon — is in `lib/shooter.dart`,
/// which the barrel does not export.
///
/// ## It no longer writes the actors' save, only its own
///
/// Actors are entities and what they are made of are components, so
/// `EcsWorld.save()` writes them — and refuses to write a component type
/// nobody registered. The `save`/`restore` pair that used to be here, walking
/// its own list and calling a hand-written method per actor, is gone. What
/// replaced it cannot forget the next component somebody adds.
///
/// What came back is much smaller and is about the *system*: the think
/// schedule and where the focus was last step belong to no entity, so nothing
/// was carrying them and every restore silently re-phased the thinking and
/// forgot the aim. See [save].
///
/// ## Nothing targets anything but a focus
///
/// What everything pays attention to is named by the caller each step: one
/// focus, or several — the players of a co-op game. No infighting, and it is a
/// deliberate trade rather than an omission: it keeps the target a lookup
/// rather than a search, and removes the whole class of bug where two actors
/// lock onto each other and the fight resolves itself off screen.
///
/// With several, each actor attends to the one nearest *by walking*, which the
/// flow field already knows: it is swept from every focus at once and records
/// which one each cell's route ends at (`FlowField.sourceAt`). So several foci
/// still cost one sweep per class of body, and a monster behind a wall goes
/// for the player it can reach first rather than the one it is closest to
/// through the stone. Without navigation, or where the field has no answer,
/// it is the nearest by straight line.
library;

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Entity, EventRegistry;
import 'package:vector_math/vector_math.dart';

import '../ecs/ecs_world.dart';
import '../math/motion.dart';
import '../math/tolerances.dart';
import '../nav/avoidance.dart';
import '../nav/jump_links.dart';
import '../nav/navigation.dart';
import '../nav/navmesh/navmesh.dart';
import '../physics/layers.dart';
import '../save/game_random.dart';
import 'actor.dart';
import 'actor_components.dart';
import 'actor_hurt.dart';
import 'actor_strides.dart';
import 'brain.dart';
import 'damageable.dart';
import 'health.dart';

export 'actor_hurt.dart';

/// One of the things [ActorSystem.step] is told everything pays attention to:
/// where it is, and the body it belongs to, if any.
final class FocusPoint {
  /// A focus at [at], belonging to [body] when there is one.
  const FocusPoint({required this.at, required this.body});

  /// Where it is.
  final Vector3 at;

  /// The body it belongs to, or null for a bare point.
  final Collider? body;

  @override
  bool operator ==(Object other) =>
      other is FocusPoint && other.at == at && other.body == body;

  @override
  int get hashCode => Object.hash(at, body);

  @override
  String toString() => 'FocusPoint(at: $at, body: $body)';
}

/// Every actor in a level: spawning them, stepping their brains and bodies
/// towards the foci, counting the hurt and the dead, and saving it all.
final class ActorSystem {
  /// A system over [world], drawing its dice from [random], keeping actors
  /// in [entities] (a world of its own when null), with the actor
  /// components registered there.
  ActorSystem({required this.world, required this.random, EcsWorld? entities})
    : entities = entities ?? EcsWorld() {
    registerActorComponents(this.entities);
  }

  /// The collision world the actors' bodies move in and look through.
  final CollisionWorld world;

  /// Where actors live. Shared with everything else that has moved across, so
  /// that one `save()` covers the lot.
  ///
  /// **The run's world, which the engine sees.** A genre's run keeps its
  /// actors in a world of its own per level — its tapes' checkpoints are
  /// digests of it, and an edit of a level is built beside the one still
  /// playing — and the genre hands that world to the loop: its run is a part
  /// of the loop's snapshots, and the world is one of its `PublishedWorlds`,
  /// so the view reads where each actor is from published state
  /// ([PublishedActor]) rather than from the actor. A game that wants its
  /// actors in the loop's own world passes `loop.world` here instead. Left
  /// out, the system makes a world of its own.
  final EcsWorld entities;

  /// Randomness, shared so that a snapshot can carry where the dice were.
  ///
  /// **[GameRandom] and not `math.Random`, and the line above used to be a
  /// lie.** `math.Random` has no readable state, so a snapshot cannot carry
  /// where its dice were — which `GameRandom`'s own doc says in its first
  /// paragraph, four files away. The two sat side by side in this package for
  /// as long as nobody read them together.
  ///
  /// **Required and not defaulted**, which is the other half. It defaulted to
  /// an unseeded `math.Random()`, and the shipped shooter took that default:
  /// its saves restored everything except the flinch rolls, and ARCHITECTURE.md §9.3 —
  /// no randomness except through a `Random` that was handed in — was being
  /// kept by nothing at all. A default is how a caller takes a decision without
  /// making one.
  final GameRandom random;

  /// One handle per entity, because [Actor.onDamage] is on it.
  final Map<int, Actor> _handles = <int, Actor>{};

  /// Every actor, in the order they were spawned.
  ///
  /// Walks the handles rather than a component query, because an actor need not
  /// have any particular component: something that neither walks nor thinks is
  /// still something a collider can point back to.
  Iterable<Actor> get actors sync* {
    for (final actor in _handles.values) {
      if (actor.exists) yield actor;
    }
  }

  /// How to get to the focus from anywhere, or null for "walk straight at it".
  Navigation? navigation;

  /// How to get to any point, one mesh per width of body, or none for "walk
  /// straight at it": what [steerTowards] routes over. A flow field answers
  /// for the focus, which every actor shares; a mesh answers for a point only
  /// one of them wants — a post, a noise, cover.
  ///
  /// **One per width**, because a mesh is eroded by one radius: a body wider
  /// than the one it was baked for is routed through gaps it does not fit.
  /// Each body walks on the mesh for the narrowest radius that is still at
  /// least its own — see [navMeshFor] — and one wider than all of them walks
  /// straight. `NavMesh.bakeLevelFor` bakes a set from a roster's bodies.
  List<NavMesh> navMeshes = const <NavMesh>[];

  /// The mesh of [navMeshes] a body of [radius] walks on, or null.
  NavMesh? navMeshFor(double radius) {
    NavMesh? best;
    for (final mesh in navMeshes) {
      final r = mesh.settings.agentRadius;
      if (r < radius) continue;
      if (best == null || r < best.settings.agentRadius) best = mesh;
    }
    return best;
  }

  /// How actors walk past each other, or null for "into each other": see
  /// [Avoidance]. Each living actor on the ground turns its brain's wish
  /// into the velocity nearest it that meets no other living actor within
  /// the horizon, taking half the turning and trusting the other with half.
  /// Read from the bodies as they stand, so nothing is kept between steps.
  Avoidance? avoidance;

  /// Who is taking actors out of their brains' hands, or null for nobody: a
  /// cutscene walking them to their marks. An actor it directs on a step
  /// neither thinks nor acts that step — the director steers it through the
  /// same [Mind] — and is back with its brain the step the director lets
  /// go. Avoidance still applies, since the director only says where to go.
  /// A dead actor is nobody's to direct; it falls as it always did.
  ActorDirector? director;

  /// How often an actor far from the focus thinks.
  ///
  /// Sight tests are raycasts and they are the expensive part. Something
  /// twenty-five metres away deciding four times a second instead of sixty is
  /// invisible, and without this thirty actors are thirty rays every step.
  int thinkInterval = 4;

  /// Beyond this, an actor is on the slow schedule. In metres from the
  /// focus.
  double closeRange = 18.0;

  /// The bus this system publishes what happened onto, or null for a caller
  /// that does not listen.
  ///
  /// Set by whoever owns the step, usually by the genre simulation to its own
  /// bus (its `publishTo`), so that a death published here lands in the same
  /// ordered sequence as the shot that caused it. That ordering is the reason
  /// this is a bus handed down rather than a list collected up: a list says
  /// what happened, the step channel says what happened when.
  EventRegistry? events;

  /// What walks an actor's body in place of its brain's wish, or null for
  /// a game whose bodies go where their brains want.
  ///
  /// Asked once a step for every actor, after its brain has acted and dead
  /// or alive, so a game can step each actor's animation in the simulation
  /// and let its root motion move the body: swept like any move, stopped by
  /// a wall. Null from it is a body moved by the wish as before.
  ActorStrides? strides;

  /// Actors that died this step.
  final List<Actor> died = <Actor>[];

  /// Actors that took damage this step and survived.
  final List<ActorHurt> hurtThisStep = <ActorHurt>[];

  /// Damage dealt to whatever everything is paying attention to, this step —
  /// all the foci together. [damageToFoci] has it per focus.
  double damageToFocusThisStep = 0.0;

  /// Damage dealt to each focus this step, by its index in the list [step]
  /// was given. Written through [hurtFocus].
  List<double> get damageToFoci => List<double>.unmodifiable(_damageToFoci);
  final List<double> _damageToFoci = <double>[0.0];

  /// Where the focus is, and what body it belongs to. Set by [step].
  ///
  /// With several foci: inside a brain, the one this actor attends to; outside
  /// [step], the first.
  Vector3 get focus => _foci[_focusIndex].clone();

  /// The body [focus] belongs to, or null for a focus that is only a point.
  Collider? get focusBody => _fociBodies[_focusIndex];

  /// Which focus the actor being thought about attends to, by its index in
  /// the list [step] was given. Zero with one focus, and outside [step].
  int get focusIndex => _focusIndex;
  int _focusIndex = 0;

  /// How many foci the last [step] was given.
  int get fociCount => _foci.length;

  final List<Vector3> _foci = <Vector3>[Vector3.zero()];
  final List<Collider?> _fociBodies = <Collider?>[null];

  /// How fast the focus is moving, in metres per second.
  ///
  /// **Measured here rather than asked of a body**, because a focus is a point:
  /// callers pass one, and what it belongs to is optional. Measuring it is one
  /// subtraction a step for the whole system, and asking every brain to
  /// remember where the focus was last time would be one copy of that per
  /// brain.
  ///
  /// Zero for the step after a jump. A level load, a respawn or a lift moves
  /// the focus further in one step than anything can travel, and a velocity
  /// worked out from that is a number in the hundreds — which, to anything
  /// leading a shot, means firing at the horizon.
  ///
  /// Per focus, and like [focus] this is the attended one inside a brain. Zero
  /// for every focus on the step after their number changed: the list is
  /// matched by index, and a player leaving it shifts everyone after them.
  Vector3 get focusVelocity => _fociVelocity[_focusIndex].clone();

  /// How fast the focus at [index] is moving, as [focusVelocity] measures it.
  Vector3 focusVelocityOf(int index) => _fociVelocity[index].clone();
  final List<Vector3> _fociVelocity = <Vector3>[Vector3.zero()];
  final List<Vector3> _lastFoci = <Vector3>[];

  /// How far the focus may move in one step before it is treated as a jump
  /// rather than as movement.
  ///
  /// Two metres is a hundred and twenty metres a second at sixty hertz, which
  /// nothing in any of these games approaches — and a level load moves it much
  /// further than that.
  static const double _teleport = 2.0;

  /// From the actor currently being thought about to the focus.
  Vector3 get toFocus => _toFocus.clone();

  /// The length of [toFocus], in metres.
  double get distanceToFocus => _distance;

  int _tick = 0;
  double _distance = 0.0;

  final Vector3 _toFocus = Vector3.zero();
  final Vector3 _wish = Vector3.zero();

  /// The wish a dead actor's strides are handed: zero, set again before
  /// every call so strides that wrote into it leave nothing behind.
  final Vector3 _still = Vector3.zero();

  /// The one [ActorStride] the strides are handed, made at the first call
  /// and set before every one: a step allocates none.
  ActorStride? _stride;

  ActorStride _strideOf(Actor actor, Vector3 wish, double dt) =>
      (_stride ??= ActorStride(actor: actor, wish: wish, dt: dt))
        ..actor = actor
        ..wish = wish
        ..dt = dt;
  final Vector3 _eye = Vector3.zero();
  final Vector3 _aim = Vector3.zero();
  final RayHit _sight = RayHit();
  late final Mind _mind = Mind(this);

  /// What [Brain.onNoise] is handed, over [_mind]: one, set before every
  /// call, since a noise is told to every actor within earshot.
  late final BrainNoise _noise = BrainNoise(mind: _mind, at: Vector3.zero());

  /// Brings an actor into being: an entity, whichever components it needs, and
  /// the one handle that answers for it.
  ///
  /// **Every part is optional**, and each one left out is a component the
  /// entity does not carry:
  ///
  /// * no [body] — a turret, a trigger, a director that decides things and
  ///   stands nowhere;
  /// * no [health] — a lift, a lamp post, anything a rocket may ask and get
  ///   "nothing happened" from;
  /// * no [brain] — a barrel, or anything the game moves itself;
  /// * no [facing] — anything with no front.
  ///
  /// This used to require the first three. A game with a destructible crate had
  /// to give it a walking capsule and a brain that did nothing, which is the
  /// arrangement an entity-component design exists to remove.
  ///
  /// [entity] builds the actor under an entity a restore put back rather than
  /// a new one — see [EcsWorld.vacant] for the game that needs this, one whose
  /// actors arrive during play. It must be vacant, or this throws: building
  /// over something that is there is two actors answering to one entity.
  Actor spawn({
    CharacterController? body,
    Health? health,
    Brain? brain,
    Facing? facing,
    String? name,
    Entity? entity,
  }) {
    if (entity != null && !entities.vacant(entity)) {
      throw ArgumentError.value(entity, 'entity', 'is not a vacant slot');
    }
    final made = entity ?? entities.spawn();
    if (body != null) {
      entities
        ..set(made, CharacterBody(body))
        ..set(made, Gait(body));
    }
    if (health != null) entities.set(made, Vitality(health));
    if (facing != null) entities.set(made, facing);
    if (brain != null) entities.set(made, Thinking(brain));

    final actor = Actor(
      entities,
      made,
      name: name,
      onDamage: (Damage damage) =>
          hurt(_handles[made.index]!, damage.amount, from: damage.from),
    );
    _handles[made.index] = actor;
    body?.collider.userData = actor;
    return actor;
  }

  /// The actor a level document named [name], or null if none is spawned
  /// and alive under it — the same lookup [MechanismWorld] already offers
  /// for doors and switches, so a game can ask for a monster by name the
  /// same way it asks for a mechanism by name.
  Actor? byName(String name) {
    for (final actor in actors) {
      if (actor.name == name) return actor;
    }
    return null;
  }

  /// Every currently-live actor's name, by its entity index — `null` where
  /// an index is unused or its actor was never named.
  ///
  /// The shape [remapEntitySave] asks for as `oldNames`/`newNames`: a save
  /// taken before a level edit hands its own list to `oldNames`, and a
  /// world re-staged from the edited level hands its to `newNames`, and
  /// nothing else about either run needs to be read to remap one onto the
  /// other.
  List<String?> nameList() {
    if (_handles.isEmpty) return const <String?>[];
    var maxIndex = 0;
    for (final index in _handles.keys) {
      if (index > maxIndex) maxIndex = index;
    }
    return List<String?>.generate(maxIndex + 1, (i) => _handles[i]?.name);
  }

  /// Takes an actor out of the world entirely.
  ///
  /// Not what death does — a corpse stays, because an emptied corridor should
  /// show what happened in it. This is for a game that removes things: an enemy
  /// that bursts, a summon whose time is up.
  void remove(Actor actor) {
    final body = actor.body;
    if (body != null) world.remove(body.collider);
    entities.despawn(actor.entity);
    _handles.remove(actor.entity.index);
  }

  /// Count of actors still alive; corpses count among [actors] but not
  /// here.
  int get aliveCount {
    var count = 0;
    for (final actor in actors) {
      if (actor.isAlive) count++;
    }
    return count;
  }

  /// Forgets what happened last step: the dead, the hurt, and what the focus
  /// took.
  ///
  /// **Called by the game at the top of its own step, not by [step], and that
  /// is a bug fix rather than a preference.** These lists used to be cleared
  /// here at the start of `step`, which is halfway through a game's step — and
  /// in the shooter the player's own shot is fired *before* the actors think.
  /// So a monster killed by the player was added to [died] and wiped again in
  /// the same step, before anything downstream could look: no death sound for
  /// anything the player killed, no sparks, and nothing to count. The monster
  /// was dead and the news never left the building.
  ///
  /// Whoever owns the step owns the clearing, which is the rule every other
  /// per-step flag in this repository keeps — `InputState.beginStep`,
  /// `RaceState.clearStepFlags`, and the genre simulations' own.
  void beginStep() {
    damageToFocusThisStep = 0.0;
    _damageToFoci.fillRange(0, _damageToFoci.length, 0.0);
    died.clear();
    hurtThisStep.clear();
    _begun = true;
  }

  /// Whether [beginStep] has been called since the last [step].
  ///
  /// Only for the assertion below. A caller who forgets does not crash — the
  /// lists simply grow and the damage counter keeps climbing, which is a slow
  /// leak and a wrong number rather than a failure, and exactly the kind of
  /// thing that is found six months later.
  bool _begun = false;

  /// Advances every actor.
  ///
  /// Name what they pay attention to as one [focus], with its [focusBody], or
  /// as several [foci] — one per player of a co-op game, in an order that
  /// stays put from step to step, since [damageToFoci] and [focusIndex] are
  /// read by it. Exactly one of the two.
  void step(
    double dt, {
    Vector3? focus,
    Collider? focusBody,
    List<FocusPoint>? foci,
  }) {
    if ((focus == null) == (foci == null)) {
      throw ArgumentError('step takes either a focus or a list of foci');
    }
    if (foci != null && foci.isEmpty) {
      // Nobody to chase is a game that is over, and the game says so; a
      // system asked to step towards nothing would have to invent a place.
      throw ArgumentError.value(foci, 'foci', 'at least one');
    }
    // **Thrown, not asserted, and the difference is the whole point.** This is
    // a protocol between two objects, not an invariant of one: a game that
    // calls `step` without `beginStep` is a game whose dead and hurt lists grow
    // for ever and whose damage counter keeps climbing — a slow leak and a
    // wrong number rather than a crash, found six months later. An `assert`
    // says that out loud in debug and says nothing at all in the build a player
    // runs, which is the build where six months happen.
    if (!_begun) {
      throw StateError(
        'call ActorSystem.beginStep() at the top of your own step. It forgets '
        "last step's dead and hurt; step() no longer does, because it runs "
        "halfway through a game's step and was wiping deaths the game had not "
        'read yet.',
      );
    }
    _begun = false;
    _tick++;
    _takeFoci(focus, focusBody, foci);
    _measureFoci(dt);

    // Once for the whole system, not once per actor: everything is walking to
    // the same places, which is the entire reason this is a field and not one
    // search per actor.
    navigation?.updateAll(_foci);

    _mind.dt = dt;

    for (final actor in actors.toList(growable: false)) {
      final body = actor.body;
      _mind.actor = actor;
      _focusIndex = _foci.length == 1 ? 0 : _attend(actor);
      final focus = _foci[_focusIndex];
      // Something with no body is somewhere the engine does not know; a brain
      // that wants a place gets it from a component of the game's own.
      _toFocus.setFrom(focus);
      if (body != null) _toFocus.sub(body.position);
      _distance = _toFocus.length;

      if (!actor.isAlive) {
        // A corpse still needs its body stepped, or it hangs in the air where
        // it died.
        // Asked before the body steps and whether or not there is one: the
        // animation of something with no body still runs, and its markers
        // are still heard.
        final stride = strides?.strideOf(
          _strideOf(actor, _still..setZero(), dt),
        );
        body?.step(dt, wishDirection: Vector3.zero(), drivenBy: stride);
        continue;
      }

      final brain = actor.brain;
      final directing = director;
      final directed = directing != null && directing.directs(actor);
      if (brain != null && !directed) {
        // Thinking is throttled; moving is not. An actor whose movement ran
        // every fourth step would visibly stutter.
        final thinks =
            _distance < closeRange ||
            (_tick + actor.ordinal) % thinkInterval == 0;
        if (thinks) brain.think(_mind);
      }

      _wish.setZero();
      if (directed) {
        directing.steer(_mind);
      } else {
        brain?.act(_mind);
      }
      final avoid = avoidance;
      if (avoid != null && body != null && body.isGrounded) {
        _avoid(actor, body, avoid, dt);
      }
      final stride = strides?.strideOf(_strideOf(actor, _wish, dt));
      body?.step(dt, wishDirection: _wish, drivenBy: stride);
    }
    _focusIndex = 0;
  }

  /// Copies what the caller named into the system's own vectors, reusing
  /// them, so that a caller may build its list afresh every step.
  void _takeFoci(Vector3? focus, Collider? focusBody, List<FocusPoint>? foci) {
    final count = foci?.length ?? 1;
    // What was measured against last step's list is [_measureFoci]'s to
    // throw away, by comparing lengths — not this, which would also throw
    // away the list a restore has just put back into a fresh system.
    if (count != _damageToFoci.length) {
      _damageToFoci
        ..clear()
        ..addAll(List<double>.filled(count, 0.0));
    }
    while (_foci.length > count) {
      _foci.removeLast();
      _fociBodies.removeLast();
      _fociVelocity.removeLast();
    }
    while (_foci.length < count) {
      _foci.add(Vector3.zero());
      _fociBodies.add(null);
      _fociVelocity.add(Vector3.zero());
    }
    if (foci == null) {
      _foci.first.setFrom(focus!);
      _fociBodies.first = focusBody;
      return;
    }
    for (var i = 0; i < count; i++) {
      _foci[i].setFrom(foci[i].at);
      _fociBodies[i] = foci[i].body;
    }
  }

  void _measureFoci(double dt) {
    // Matched by index, so a change of number is a change of who is who:
    // nothing measured against last step's list means anything now.
    final known = _lastFoci.length == _foci.length;
    for (var i = 0; i < _foci.length; i++) {
      final velocity = _fociVelocity[i];
      if (!known || dt <= 0.0) {
        if (!known) velocity.setZero();
        continue;
      }
      velocity
        ..setFrom(_foci[i])
        ..sub(_lastFoci[i]);
      if (velocity.length > _teleport) {
        velocity.setZero();
      } else {
        velocity.scale(1.0 / dt);
      }
    }
    while (_lastFoci.length > _foci.length) {
      _lastFoci.removeLast();
    }
    for (var i = 0; i < _foci.length; i++) {
      if (i < _lastFoci.length) {
        _lastFoci[i].setFrom(_foci[i]);
      } else {
        _lastFoci.add(_foci[i].clone());
      }
    }
  }

  /// Which focus [actor] attends to: the one its route on the flow field ends
  /// at, or the nearest by straight line where there is no field or no route.
  int _attend(Actor actor) {
    final body = actor.body;
    if (body == null) return 0;
    final routes = navigation;
    if (routes != null) {
      final target = routes.targetOf(
        body.position,
        radius: body.shape.boundsHalfExtents.x,
        height: body.shape.boundsHalfExtents.y * 2.0,
        jump: routes.grid.jumpLinks.isEmpty
            ? null
            : JumpReach.of(body.settings, world: body.world.properties),
      );
      if (target >= 0) return target;
    }
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < _foci.length; i++) {
      final d = _foci[i].distanceToSquared(body.position);
      if (d < bestDistance) {
        best = i;
        bestDistance = d;
      }
    }
    return best;
  }

  /// Counts [amount] against the focus whose body is [body], and says whether
  /// there was one.
  ///
  /// For a brain whose attack landed on something: the focus is hurt by the
  /// game rather than here — it is the game that knows what a player is and
  /// what armour does about it — and the game reads [damageToFoci] to know
  /// which player. The attended focus is asked first, so with one focus this is
  /// exactly `body == focusBody`, and a shot aimed at one player that hits
  /// another still counts against the one it hit.
  bool hurtFocus(Collider? body, double amount) {
    var index = _fociBodies[_focusIndex] == body ? _focusIndex : -1;
    for (var i = 0; index < 0 && i < _fociBodies.length; i++) {
      if (_fociBodies[i] == body) index = i;
    }
    if (index < 0) return false;
    damageToFocusThisStep += amount;
    _damageToFoci[index] += amount;
    return true;
  }

  /// Applies damage from the outside — a shot, a blast, a crushing lift.
  ///
  /// Returns true if this killed it. What being hurt *looks* like is the
  /// brain's: this reports it and asks.
  bool hurt(Actor actor, double amount, {Object? from}) {
    final health = actor.health;
    // Nothing to hurt is not a failure: a rocket asks everything in its radius
    // and a lamp post is entitled to say no.
    if (health == null || !health.isAlive) return false;

    _mind.actor = actor;
    _mind.hurtBy = from;
    final killed = health.damage(amount);
    if (killed) {
      // A corpse stops being an obstacle: walking into the bodies of everything
      // you have killed turns a corridor into a maze of your own making.
      actor.body?.collider.kind = ColliderKind.trigger;
      died.add(actor);
      events?.publish(ActorDied(actor, from: from));
      actor.brain?.onDeath(_mind);
      return true;
    }

    // One object in both places while the lists are still here; when they go
    // it is only on the bus. Never two, which is the whole reason ActorHurt
    // is the event rather than something copied into one.
    final hurt = ActorHurt(actor, amount, from: from);
    hurtThisStep.add(hurt);
    events?.publish(hurt);
    // Made per hit rather than reused: a brain that hurts another in its
    // reply would otherwise change the amount under itself.
    actor.brain?.onHurt(BrainHurt(mind: _mind, amount: amount));
    _mind.hurtBy = null;
    return false;
  }

  /// Tells every actor within [radius] that something loud happened at [at].
  ///
  /// **The sense these actors did not have.** A brain that reacts only to being
  /// seen or being shot stands about while a fight happens next door, and a
  /// player who has just fired a shotgun knows they made a noise — a monster
  /// that did not notice reads as one that is switched off rather than one that
  /// is unaware.
  ///
  /// **Through walls on purpose.** Sound goes round corners and sight does not,
  /// which is the entire point: a line-of-sight test here would make this a
  /// slower copy of [canSee]. What a brain does about it is its own business,
  /// and the sensible thing is to go and look rather than to open fire.
  ///
  /// The dead are not told. Radius is in metres and is the caller's: a shotgun
  /// carries further than a footstep, and this layer has no opinion about
  /// either.
  void hear(Vector3 at, {required double radius}) {
    final squared = radius * radius;
    for (final actor in actors.toList(growable: false)) {
      if (!actor.isAlive) continue;
      final where = actor.body?.position;
      if (where == null) continue;
      if (where.distanceToSquared(at) > squared) continue;
      _mind.actor = actor;
      actor.brain?.onNoise(_noise..at = at);
    }
  }

  /// Puts corpses back to being solid or not, after a snapshot has restored
  /// health it did not restore collider kinds for.
  ///
  /// Called by whoever applied the snapshot. A component cannot do it: the
  /// collider's kind is a fact about the collision world, and the health that
  /// decides it lives on a different component.
  void syncCorpses() {
    for (final actor in actors) {
      if (actor.health == null) continue;
      actor.body?.collider.kind = actor.isAlive
          ? ColliderKind.kinematic
          : ColliderKind.trigger;
    }
    died.clear();
    hurtThisStep.clear();
    damageToFocusThisStep = 0.0;
    _damageToFoci.fillRange(0, _damageToFoci.length, 0.0);
  }

  // MARK: - What a brain may do

  /// Asks that the actor being stepped walk along [direction] this step,
  /// as its brain's wish; read back as [heading].
  void steer(Actor actor, Vector3 direction) => _wish.setFrom(direction);

  /// Walk towards a point that is not the focus.
  ///
  /// Over the body's mesh — [navMeshFor] — when there is one: towards the next corner of the route
  /// there, and up into a jump at a link's take-off when the mesh has links
  /// and the body's reach takes them. Straight, sliding off what it meets,
  /// when there is no mesh or the body is over no part of it. The flow field
  /// is baked towards the focus and cannot route anywhere else, which is why
  /// this is a separate method rather than `steerTowardsFocus(point)`.
  ///
  /// [point] is at the height of a body's centre, like the body's own
  /// position, and the route is found between the floors under the two.
  void steerTowards(Actor actor, Vector3 point) {
    final body = actor.body;
    if (body == null) return;
    final mesh = navMeshFor(body.shape.boundsHalfExtents.x);
    if (mesh != null && _steerOnMesh(body, mesh, point)) return;
    _wish
      ..setFrom(point)
      ..sub(body.position)
      ..y = 0.0;
    final length = _wish.length;
    if (length > GeometryTolerance.zeroLength) _wish.scale(1.0 / length);
  }

  /// Steers [body] along its route over [mesh] to [point], and says whether
  /// there was one.
  ///
  /// **The route is found again every step, from where the body is.** Nothing
  /// about it is kept, so nothing about it is in a snapshot: a run restored
  /// mid-walk finds the same route from the same place and steps on to the
  /// same bits. What that costs is a search per walking actor per step, over
  /// a mesh of a few hundred polygons.
  ///
  /// In the air over a gap there is no polygon under the body and no route,
  /// and the wish is straight at [point]; air control only adds speed along
  /// it, so the jump goes where it was aimed.
  bool _steerOnMesh(CharacterController body, NavMesh mesh, Vector3 point) {
    final half = body.shape.boundsHalfExtents.y;
    _feet
      ..setFrom(body.position)
      ..y -= half;
    _goalFeet
      ..setFrom(point)
      ..y -= half;
    // On a floor's eroded rim — an overshoot at a route's end will put it
    // there — the body is over no polygon and still on the floor: it routes
    // from the nearest point of the mesh, which brings it back.
    final start =
        body.isGrounded &&
            mesh.polygonAt(_feet) < 0 &&
            mesh.nearestPolygon(
                  _feet,
                  _onMesh,
                  within: mesh.settings.agentRadius + mesh.settings.cellSize,
                ) >=
                0
        ? _onMesh
        : _feet;
    final reach = mesh.links.isEmpty
        ? null
        : JumpReach.of(body.settings, world: body.world.properties);
    final route = mesh.route(start, _goalFeet, jumps: reach);
    if (route == null) return false;
    final within = mesh.settings.cellSize * 0.5;
    if (!route.complete) {
      // As near as there is a way to: stop there rather than pace about it.
      final dx = route.points.last.x - _feet.x;
      final dz = route.points.last.z - _feet.z;
      if (dx * dx + dz * dz <= within * within) {
        _wish.setZero();
        return true;
      }
    }
    if (route.points.length < 2) {
      // At the end; back onto the mesh if the body is off it.
      _steerAt(route.points.first);
      return true;
    }
    // A jump at the next corner, or here: points[jump] is the take-off and
    // points[jump + 1] the landing.
    final jump = route.jumps.isEmpty ? -1 : route.jumps.first;
    if (jump == 0 || jump == 1) {
      final takeOff = route.points[jump];
      final landing = route.points[jump + 1];
      final dx = takeOff.x - _feet.x;
      final dz = takeOff.z - _feet.z;
      if (body.isGrounded &&
          route.crossings.first.isAuthored &&
          dx * dx + dz * dz <= within * within) {
        // At the foot of a link the level put there — a ladder, a door —
        // the body is carried to its far end in the step it arrives. No
        // state is kept for a climb under way, so a snapshot holds nothing
        // new and a run restored at the foot climbs in the same step.
        body.teleport(
          _landing
            ..setFrom(landing)
            ..y += half,
        );
        _wish.setZero();
        return true;
      }
      if (dx * dx + dz * dz <= within * within) {
        // At the take-off, within half a cell of where the bake measured the
        // jump from: run at the landing, and go once running at it. **Air
        // control only adds speed along the wish**, so a body that leaves
        // going sideways lands sideways, off the far side.
        _steerAt(landing);
        final fx = landing.x - takeOff.x;
        final fz = landing.z - takeOff.z;
        final v = body.velocity;
        final along = v.x * fx + v.z * fz;
        final speeds = math.sqrt((v.x * v.x + v.z * v.z) * (fx * fx + fz * fz));
        if (body.isGrounded && along > 0.0 && along >= _aligned * speeds) {
          body.requestJump();
        }
        return true;
      }
    }
    // Any other corner, or a take-off not reached yet: walk to it.
    _steerAt(route.points[1]);
    return true;
  }

  /// How straight at the landing a body has to be running to jump: the
  /// cosine of about fourteen degrees.
  static const double _aligned = 0.97;

  /// Points the wish at [point] from the feet, flat.
  void _steerAt(Vector3 point) {
    _wish
      ..setFrom(point)
      ..sub(_feet)
      ..y = 0.0;
    final length = _wish.length;
    if (length > GeometryTolerance.zeroLength) _wish.scale(1.0 / length);
  }

  final Vector3 _feet = Vector3.zero();
  final Vector3 _goalFeet = Vector3.zero();
  final Vector3 _onMesh = Vector3.zero();
  final Vector3 _landing = Vector3.zero();

  /// Turns [_wish] into the velocity [avoidance] picks for [actor].
  ///
  /// The neighbours are the living actors with bodies within
  /// [Avoidance.neighborDistance], nearest first and by spawn order where
  /// two are as near, at most [Avoidance.maxNeighbors] of them.
  void _avoid(
    Actor actor,
    CharacterController body,
    Avoidance avoid,
    double dt,
  ) {
    final here = body.position;
    final reach = avoid.neighborDistance * avoid.neighborDistance;
    final near = <_Near>[];
    for (final other in actors) {
      final them = other.body;
      if (identical(other, actor) || them == null || !other.isAlive) continue;
      final dx = them.position.x - here.x;
      final dz = them.position.z - here.z;
      final d = dx * dx + dz * dz;
      if (d > reach) continue;
      near.add(
        _Near(
          d,
          other.ordinal,
          AvoidanceNeighbor(
            x: them.position.x,
            z: them.position.z,
            vx: them.velocity.x,
            vz: them.velocity.z,
            radius: them.shape.boundsHalfExtents.x,
          ),
        ),
      );
    }
    if (near.isEmpty) return;
    near.sort(
      (a, b) => a.distance2 != b.distance2
          ? a.distance2.compareTo(b.distance2)
          : a.ordinal - b.ordinal,
    );
    final speed = body.settings.walkSpeed;
    final AvoidanceVelocity(x: vx, z: vz) = avoid.velocity(
      x: here.x,
      z: here.z,
      vx: body.velocity.x,
      vz: body.velocity.z,
      radius: body.shape.boundsHalfExtents.x,
      maxSpeed: speed,
      prefX: _wish.x * speed,
      prefZ: _wish.z * speed,
      neighbors: <AvoidanceNeighbor>[
        for (final n in near.take(avoid.maxNeighbors)) n.neighbor,
      ],
      dt: dt,
    );
    // **Asked for as the controller will take it.** It adds speed along the
    // wish and caps the total at the wish's share of its top speed, so a
    // wish pointing at the velocity wanted only half turns a body already
    // moving. Pointed along the difference between the velocity wanted and
    // the one it has, and as long as the speed wanted, it lands on the
    // velocity wanted whenever a step's acceleration covers the difference,
    // and goes straight towards it when it does not.
    final want = math.sqrt(vx * vx + vz * vz);
    final dx = vx - body.velocity.x;
    final dz = vz - body.velocity.z;
    final gap = math.sqrt(dx * dx + dz * dz);
    if (gap <= GeometryTolerance.zeroLength) {
      _wish.setValues(vx / speed, 0.0, vz / speed);
    } else {
      final share = want / speed;
      _wish.setValues(dx / gap * share, 0.0, dz / gap * share);
    }
  }

  /// Asks [actor]'s animation for the gesture [name], on this step — see
  /// [ActorStrides.gesture]. Nothing when there are no strides.
  void gesture(Actor actor, String name) =>
      strides?.gesture(ActorGesture(actor, name));

  /// Asks this actor's body to jump.
  ///
  /// Through the controller's own buffered request rather than by writing
  /// `velocity.y`, and the difference is the whole reason it is here: a brain
  /// setting the speed directly can do it in mid-air, every step, and the actor
  /// flies. `requestJump` is refused unless the body is on the ground or inside
  /// its coyote window, which is the same rule the player plays by.
  void jump(Actor actor) => actor.body?.requestJump();

  /// A route when the level has one, and straight at the focus when it does
  /// not — which the field itself reports for the last cell, where straight is
  /// the right answer anyway.
  void steerTowardsFocus(Actor actor) {
    final body = actor.body;
    final routes = navigation;
    if (body != null && routes != null) {
      // The body's own reach, read off its tuning: a grid baked with jump
      // links hands this body the ones it takes, and a grid baked without
      // makes the reach a number nobody reads.
      final reach = routes.grid.jumpLinks.isEmpty
          ? null
          : JumpReach.of(body.settings, world: body.world.properties);
      final routed = routes.steer(
        body.position,
        _wish,
        radius: body.shape.boundsHalfExtents.x,
        height: body.shape.boundsHalfExtents.y * 2.0,
        jump: reach,
      );
      if (routed) {
        if (reach != null) _takeOffIfDue(body, routes, reach);
        return;
      }
    }
    // Straight at it, horizontally. The controller does the sliding, which is
    // what keeps a corner from being a wall.
    _wish.setValues(_toFocus.x, 0.0, _toFocus.z);
    if (_wish.length2 > GeometryTolerance.zeroLength) _wish.normalize();
  }

  /// Jumps when the field's next step from where [body] stands is a link and
  /// the body is at the take-off.
  ///
  /// At the take-off means within the cell's own radius of its centre: a
  /// link is baked from cell centre to cell centre, and a body that leaves
  /// from the near side of a half-metre cell lands a quarter metre short of
  /// where the reach was measured. The request goes through the controller's
  /// buffered jump like the player's, so asking every step until the body is
  /// airborne asks exactly once.
  void _takeOffIfDue(
    CharacterController body,
    Navigation routes,
    JumpReach reach,
  ) {
    if (!body.isGrounded) return;
    final link = routes.jumpAhead(
      body.position,
      radius: body.shape.boundsHalfExtents.x,
      height: body.shape.boundsHalfExtents.y * 2.0,
      jump: reach,
    );
    if (link == null) return;
    routes.grid.centerOf(link.from, _takeOff);
    final dx = _takeOff.x - body.position.x;
    final dz = _takeOff.z - body.position.z;
    final within = routes.grid.cellSize * 0.5;
    if (dx * dx + dz * dz > within * within) return;
    body.requestJump();
  }

  final Vector3 _takeOff = Vector3.zero();

  /// What [steerTowardsFocus] or [steer] last asked for, so a brain can turn to
  /// face where it is going rather than where the focus is. Around a corner
  /// those are different directions, and an actor sliding sideways while
  /// staring through a wall is the tell that gives a flow field away.
  Vector3 get heading => _wish.clone();

  /// Turns [actor] towards the direction ([x], [z]) on the ground, by at
  /// most its turn rate over [dt] seconds. Does nothing for a zero
  /// direction or an actor with no facing.
  void turnTowards(Actor actor, double x, double z, double dt) {
    if (x == 0.0 && z == 0.0) return;
    if (actor.facing == null) return;
    actor.yaw = turnedTowards(
      actor.yaw,
      Portable.atan2(-x, -z),
      actor.turnRate * dt,
    );
  }

  /// Whether an actor has a clear line to the focus.
  ///
  /// Against the level only. A ray that stopped on another actor would mean a
  /// crowd blinds itself, and two of them standing in a doorway would each wait
  /// for the other to move.
  bool canSee(Actor actor) => canSeePoint(actor, _foci[_focusIndex]);

  /// Whether there is a clear line from [actor]'s eye to [point].
  ///
  /// The general form of [canSee], which is that with the focus. Split out
  /// because an actor may care about something that is not what everybody else
  /// is looking at — the one it has turned on, the noise it went to look at —
  /// and a brain that could only ask about the focus had to charge blind at
  /// anything else.
  bool canSeePoint(Actor actor, Vector3 point) {
    final body = actor.body;
    // Nothing to see from. False rather than true: a brain that asks and gets
    // an unconditional yes charges at a player through a wall.
    if (body == null || !actor.eyeLevel(_eye)) return false;
    _aim
      ..setFrom(point)
      ..sub(_eye);
    final distance = _aim.length;
    if (distance < GeometryTolerance.sameSurface) return true;
    _aim.scale(1.0 / distance);

    return !world.rayCast(
      _eye,
      _aim,
      distance,
      _sight,
      mask: CollisionLayers.world,
      ignore: body.collider,
    );
  }

  /// The system's own state, which no component carries.
  ///
  /// **Everything else here is on an entity, and [EcsWorld.save] finds it.**
  /// These four are not: they belong to the system rather than to any actor,
  /// so a genre that saved its whole ECS still restored with the schedule and
  /// the aim reset.
  ///
  /// What that costs is small and real. [_tick] drives the think throttle, so
  /// restoring at zero re-phases every actor beyond [closeRange] — the same
  /// monsters, thinking on a different beat than the run that was saved, which
  /// is enough for a determinism check to stop matching. [_lastFoci] are what
  /// [focusVelocity] is measured from, so a restore without them spends its
  /// first step believing the player is standing still, and anything that
  /// leads a shot fires where the player already is not.
  ///
  /// One focus is written as `lastFocus`, the key it always had, so a save
  /// from before there could be several reads the same; several are
  /// `lastFoci`.
  ///
  /// A determinism test that restores into the *same* system cannot see any of
  /// this. Only one that loads the level again can, which is the documented
  /// use.
  Map<String, Object?> save() => <String, Object?>{
    'tick': _tick,
    'strides': ?strides?.save(),
    if (_lastFoci.length == 1)
      'lastFocus': <double>[_lastFoci[0].x, _lastFoci[0].y, _lastFoci[0].z],
    if (_lastFoci.length > 1)
      'lastFoci': <List<double>>[
        for (final at in _lastFoci) <double>[at.x, at.y, at.z],
      ],
  };

  /// Puts back what [save] wrote: the tick, the strides and the last foci.
  /// Anything that is not a map is ignored; foci that do not read are
  /// dropped together.
  void restore(Object? from) {
    if (from is! Map) return;
    final tick = from['tick'];
    if (tick is num) _tick = tick.toInt();
    strides?.restore(ActorStridesRestore(from['strides'], actors: actors));
    _lastFoci.clear();
    final several = from['lastFoci'];
    final saved = several is List ? several : <Object?>[from['lastFocus']];
    for (final entry in saved) {
      final at = Vector3.zero();
      if (!readVector(entry, at)) {
        _lastFoci.clear();
        break;
      }
      _lastFoci.add(at);
    }
    // Not saved: it is derived from the positions above on the next step, and
    // a velocity restored without the position it was measured from is a
    // number with nothing behind it.
    for (final velocity in _fociVelocity) {
      velocity.setZero();
    }
  }
}

/// Something that takes actors out of their brains' hands for a while — a
/// cutscene's director. See [ActorSystem.director].
///
/// **Mixed in, not implemented**, outside this library: a `base` type, so a
/// member added in a 1.x release arrives with a body and nothing that mixes
/// it in has to change.
abstract base mixin class ActorDirector {
  /// Whether it directs [actor] this step. When it does, the actor's brain
  /// is not asked, and [steer] is.
  bool directs(Actor actor);

  /// Steers a directed actor through [it], as a brain's `act` would.
  void steer(Mind it);
}

/// Another actor near enough to steer round: its squared [distance2] in
/// square metres, its [ordinal] to break ties, and how the avoidance sees it.
final class _Near {
  const _Near(this.distance2, this.ordinal, this.neighbor);

  /// The squared distance to it, in square metres.
  final double distance2;
  final int ordinal;
  final AvoidanceNeighbor neighbor;
}
