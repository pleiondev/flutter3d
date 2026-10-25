/// The physics core underneath `flutter3d_physics`' bodies — P9.
///
/// A [RigidDynamics], so a game builds one where it built a `Dynamics` and
/// nothing past that line changes: the bodies are still [RigidBody] objects
/// on a [CollisionWorld], their colliders still what the broadphase, the
/// sweeps and the character controller see.
///
/// ## Who holds what
///
/// The core holds the bodies' truth; a [RigidBody] is its mirror. Before a
/// step, whatever a game did to a body since the last one — an impulse, a
/// push, a teleport, a restore — is found by comparing it with what the
/// mirror was left at, and written in; after the step, every body is written
/// back: its collider moved, its velocity, spin and orientation, asleep or
/// not. The rest of the world — level geometry, characters, doors, lifts —
/// stands in the core as fixed bodies, made as colliders appear, moved as
/// they move and taken out as they go. Triggers stand nowhere: they block
/// nothing.
///
/// ## What is different from Dynamics
///
/// Contacts turn a body that can turn, a box falls flat off an edge, joints
/// and bullets are the core's own ([native]); the step is the core's, in
/// f32, to bits of its own — the same bits on every platform, but not the
/// reference's, so a run's digests are not the reference's either. A
/// rollback restores [snapshot]s, which carry the warm starts and the sleep
/// a body's own `save()` does not; a body restored on its own is put where
/// it was and moving as it was, and the core takes it from there.
///
/// The core steps in its world's air (`CollisionWorld.properties`), which
/// drags what moves through it; the reference has no air. A scene held equal
/// across the two is made in a vacuum: a world whose air's density is next
/// to none.
///
/// ## Under the `accurate` profile
///
/// The core is float, and stays so: it is the `deterministic` profile's
/// engine. A simulation under `SimulationProfile.accurate` (double maths,
/// adaptive steps, held to analytic tests rather than to bits) runs the
/// Dart engine, `flutter3d_physics`, not this one; native cloth refuses a
/// profile that is not bit-exact, and its owner falls back to the Dart
/// cloth. What the wrapper does in doubles under either profile is what
/// stays exact across the boundary: a body's place in the world is a
/// `WorldPosition` in doubles, the origin added (`NativeWorld.positionOf`),
/// and the laws and expressions the core evaluates (`NativeLaw`,
/// `NativeExpression`) run in binary64, rounded to f32 once where a body's
/// material holds the answer.
///
/// One thing follows the world's profile (`WorldProperties.profile`) here as
/// in the reference: in a world that is not bit-exact a contact damps by
/// the loss factor of what its bodies and colliders are made of
/// (`InelasticProperties.lossFactor`, `restitutionOfLossFactor`), and in a
/// bit-exact one the core is given none and steps as it always did.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:vector_math/vector_math.dart';

import 'core/core.dart' as c show ContactPhases;
import 'native_force_fields.dart';
import 'native_ragdoll.dart' show turnBy;
import 'native_world.dart';

/// `flutter3d_physics`'s rigid dynamics stepped by the C core: a
/// [NativeWorld] that mirrors a `CollisionWorld`'s bodies, steps them and
/// writes them back, with [NativeForceFields] applied before each step.
final class NativeDynamics extends RigidDynamics with WorldMirror {
  /// A core world for [world]'s bodies, in [world]'s properties
  /// (`CollisionWorld.properties`: its gravity, its air and its wind), with
  /// its sleep: under 0.08 m/s for half a second.
  ///
  /// [gravity], when given, is the world's from now on, as `Dynamics` says.
  /// The air is the world's too: this used to take it all but away, a
  /// vacuum to match the reference, and a crate and a spark in one game fell
  /// through two different airs.
  NativeDynamics({
    required this.world,
    Vector3? gravity,
    int substeps = 4,
    int threads = 1,
    bool movesCharacters = false,
    bool castsRays = false,
  }) {
    if (gravity != null) {
      world.properties = world.properties.copyWith(gravity: gravity);
    }
    if (movesCharacters) world.characterMover = NativeCharacterMover(this);
    if (castsRays) {
      world
        ..rays = NativeWorldRays(this)
        ..sweeps = NativeWorldSweeps(this);
    }
    // Queried between steps, the copy is brought up to date inside each step
    // — see [WorldMirror] — so what is asked between steps changes nothing.
    if (movesCharacters || castsRays) world.mirrors.add(this);
    _pushProperties();
    native
      ..setSleep(speed: 0.08, timeSeconds: 0.5)
      ..substeps = substeps;
    if (threads != 1) native.threads = threads;
  }

  @override
  final CollisionWorld world;

  /// Metres per second squared: the world's (`world.properties.gravity`), as
  /// `Dynamics`' is. A fresh vector each call.
  @override
  Vector3 get gravity => world.properties.gravity;

  /// The world's properties as the core was last given them.
  WorldProperties? _pushed;

  /// Gives the core what changed in `world.properties` since it was last
  /// given them — and nothing when nothing did.
  ///
  /// **Not every step.** The step used to write its gravity into the core
  /// each time, so a rewind that restored the core's gravity had it written
  /// over by the next step with whatever Dart held, and a run rewound across
  /// a change of gravity stepped on under the new one. The core's snapshot
  /// and [saveState] carry the world now, and this only follows a change.
  void _pushProperties() {
    final now = world.properties;
    if (now == _pushed) return;
    native.applyProperties(now, previous: _pushed);
    final before = _pushed;
    _pushed = now;
    if (before != null && before.profile.isBitExact != now.profile.isBitExact) {
      _giveLossToAll();
    }
  }

  /// [_giveLoss] for every body and every standing collider.
  void _giveLossToAll() {
    for (final MapEntry(key: body, value: mirror) in _mirrors.entries) {
      _giveLoss(mirror.handle, body.collider);
    }
    for (final MapEntry(key: collider, value: standing) in _standing.entries) {
      _giveLoss(standing.handle, collider);
    }
  }

  /// Gives the core [collider]'s material's loss factor for [handle]
  /// (`NativeWorld.setLossFactor`), in a world whose profile is not
  /// bit-exact, and takes it away in one that is.
  ///
  /// **What the reference does too.** A contact damps by the lossier side's
  /// η as `restitutionOfLossFactor` says, in both cores, and only where the
  /// profile does not promise bits: under the deterministic one the core is
  /// given none, and steps to the bits, the digests and the snapshots it
  /// always did.
  void _giveLoss(NativeBody handle, Collider collider) {
    final eta = world.properties.profile.isBitExact
        ? 0.0
        : collider.material?.inelastic?.lossFactor?.value ?? 0.0;
    // Nought for a body the core holds none of changes nothing, so until
    // one was given a deterministic world makes no call at all.
    if (eta > 0.0 || _lossGiven) native.setLossFactor(handle, eta);
    if (eta > 0.0) _lossGiven = true;
  }

  /// Whether the core was ever given a loss factor.
  bool _lossGiven = false;

  /// The core's world: joints, bullets, the air, the fast mode.
  final NativeWorld native = NativeWorld();

  /// The solver hook: forces computed in Dart, applied in [step] after the
  /// bodies are mirrored in and before the core steps — a game's springs,
  /// magnets and currents, and a plugin's (see [NativeForceField]).
  ///
  /// Empty until something is added, and then nothing changes: no force is
  /// added and [saveState] writes what it always wrote. With a field in it,
  /// the save carries the fields' state under `fields`. A field acting on a
  /// body made in [native] by hand should [keep] it, or a [restore] takes
  /// it out as nobody's.
  late final NativeForceFields forceFields = NativeForceFields(native);

  @override
  final List<RigidBody> bodies = <RigidBody>[];

  final Map<Collider, RigidBody> _byCollider = <Collider, RigidBody>{};
  final Map<RigidBody, _Mirror> _mirrors = <RigidBody, _Mirror>{};
  final Map<Collider, _Standing> _standing = <Collider, _Standing>{};

  /// Whose each core body is: a body's collider, or a standing collider.
  final Map<NativeBody, Collider> _owners = <NativeBody, Collider>{};
  final Map<CollisionShape, _HullAt> _hulls = <CollisionShape, _HullAt>{};
  final Map<CollisionShape, NativeMesh> _meshes =
      <CollisionShape, NativeMesh>{};
  late final Pusher _pusher = Pusher(this);
  int _sweep = 0;

  /// Bodies made in [native] by hand — a ragdoll's — that a [restore] keeps
  /// rather than taking out as nobody's.
  final Set<NativeBody> _kept = <NativeBody>{};

  /// Keeps [body], made in [native] by hand, through every [restore].
  void keep(NativeBody body) => _kept.add(body);

  /// Lets [body] go: a [restore] takes it out again if its snapshot has it.
  void release(NativeBody body) => _kept.remove(body);

  /// The core's handle for [body]; null for a body not added. For a game
  /// that reaches past the bodies into [native]: joining two crates with a
  /// hinge, making a thrown body a bullet, giving one heat.
  NativeBody? handleOf(RigidBody body) => _mirrors[body]?.handle;

  @override
  RigidBody add(RigidBody body) {
    bodies.add(body);
    _byCollider[body.collider] = body;
    _mirrors[body] = _mirrorFor(body);
    return body;
  }

  /// The collider [handle] stands for — a body's, or one standing in the
  /// core — or null for a body made by hand.
  Collider? colliderOf(NativeBody handle) => _owners[handle];

  /// The core body [collider] stands as; null for a trigger, a body's own,
  /// or one not seen yet.
  NativeBody? standingOf(Collider collider) => _standing[collider]?.handle;

  /// The core body [collider] is: a body's own, or the one it stands as.
  NativeBody? handleOfCollider(Collider collider) =>
      switch (_byCollider[collider]) {
        final RigidBody body => _mirrors[body]?.handle,
        null => _standing[collider]?.handle,
      };

  @override
  void mirror() => mirrorWorld();

  /// The world as it is now, in the core: a collider that joined stands, one
  /// that left — or turned into a trigger, or changed shape — is taken out
  /// or made again, and every one that moves is put where it is. How fast
  /// each moves is still the next [step]'s to say.
  ///
  /// **Made and taken out here only, at the end of a step** — [mirror], from
  /// [CollisionWorld.update] — and in [step]: a body made or taken out takes
  /// or frees a slot of the core, the slots are the order its pairs are found
  /// in, and a query between steps that made one changed the simulation it
  /// asked about. A query [placeMovers] only.
  void mirrorWorld() {
    if (world.revision != _revision) {
      _revision = world.revision;
      final present = <Collider>{};
      void stand(Collider collider) {
        if (collider.kind == ColliderKind.trigger) return;
        if (_byCollider.containsKey(collider)) return;
        present.add(collider);
        _standingNow(collider);
      }

      world.statics.forEach(stand);
      world.movers.forEach(stand);
      _standing.removeWhere((collider, standing) {
        if (present.contains(collider)) return false;
        native.removeBody(standing.handle);
        _owners.remove(standing.handle);
        return true;
      });
    }
    for (final collider in world.movers) {
      if (collider.kind == ColliderKind.trigger) {
        // Turned into one since — a monster that died: it blocks nothing.
        final gone = _standing.remove(collider);
        if (gone != null) {
          native.removeBody(gone.handle);
          _owners.remove(gone.handle);
        }
        continue;
      }
      if (_byCollider.containsKey(collider)) continue;
      // Made again if it changed shape — a body that crouched — since.
      _standingNow(collider).place(native, collider);
    }
  }

  /// Every mover that stands put where it is now, for a query between steps:
  /// a lift moved this step, a character that moved before this one — and
  /// nothing made or taken out, which [mirrorWorld] keeps to the step. The
  /// world never stood yet — no step, no `update` — stands first, so a
  /// query does not ask an empty core.
  void placeMovers() {
    if (_revision == -1) {
      mirrorWorld();
      return;
    }
    for (final collider in world.movers) {
      if (collider.kind == ColliderKind.trigger) continue;
      _standing[collider]?.place(native, collider);
    }
  }

  /// The [CollisionWorld.revision] [mirrorWorld] last stood the world at.
  int _revision = -1;

  /// [body] made in the core as it is now, and its mirror.
  _Mirror _mirrorFor(RigidBody body) {
    final _ShapeAt(:shape, :offset) = _shapeOf(body.collider.shape);
    final turn = body.orientation;
    final handle = native.addBody(
      position: body.collider.position + _turned(turn, offset),
      type: body.isKinematic
          ? NativeBodyType.kinematic
          : NativeBodyType.dynamic,
      mass: body.mass,
    );
    shape(handle);
    native
      ..setOrientation(handle, turn)
      ..setVelocity(handle, body.velocity)
      ..setAngularVelocity(handle, body.angularVelocity)
      ..lockRotation(handle, locked: !body.canRotate)
      ..setDamping(handle, angular: body.angularDamping)
      ..setFriction(handle, body.friction)
      ..setRestitution(handle, body.restitution)
      ..setCollisionFilter(
        handle,
        layer: body.collider.layer & Layers.all,
        mask: body.collider.mask & Layers.all,
      );
    if (body.frictionCombine != null || body.restitutionCombine != null) {
      native.setCombineRules(
        handle,
        friction: body.frictionCombine,
        restitution: body.restitutionCombine,
      );
    }
    _owners[handle] = body.collider;
    _giveLoss(handle, body.collider);
    return _Mirror(handle, offset)..take(body);
  }

  @override
  void remove(RigidBody body) {
    bodies.remove(body);
    _byCollider.remove(body.collider);
    final mirror = _mirrors.remove(body);
    if (mirror != null) {
      native.removeBody(mirror.handle);
      _owners.remove(mirror.handle);
    }
    world.remove(body.collider);
  }

  @override
  RigidBody? bodyOf(Collider collider) => _byCollider[collider];

  @override
  void push(CharacterPush push) =>
      _pusher.push(push.by, push.velocity, strength: push.strength);

  @override
  void step(double dt) {
    if (dt <= 0.0) return;
    _stand(dt);
    for (final body in bodies) {
      // What a game pushed with since the last step (`applyForce`), as
      // velocity, which the mirror then hands the core as a change.
      if (!body.isAsleep) body.drainPushes(dt);
      _mirrors[body]!.give(native, body);
    }
    if (forceFields.isNotEmpty) forceFields.apply(dt);
    _pushProperties();
    native.step(dt);
    for (final body in bodies) {
      _mirrors[body]!.fetch(native, body);
    }
    _readContacts();
    world.reindex();
  }

  /// What the last step found in contact, as the core reports it: a
  /// manifold a contact, so two bodies that meet on two faces are two
  /// (`StepContact.feature`), and phases the core tells from the manifolds
  /// it keeps in its snapshot — so, unlike the reference's, they hold across
  /// a restore. Only the pairs with a body of these dynamics in them; a
  /// body made in [native] by hand is not one.
  @override
  List<StepContact> get contacts => _contacts;
  List<StepContact> _contacts = const <StepContact>[];

  /// The colliders and world ids of the core bodies in the last step's
  /// contacts, for a contact that ends after one of them was taken out of
  /// the world and so out of [_owners]; and the next step's, kept to be
  /// cleared and swapped rather than made again.
  Map<NativeBody, _ContactName> _named = <NativeBody, _ContactName>{};
  Map<NativeBody, _ContactName> _naming = <NativeBody, _ContactName>{};

  /// The last step's contacts in contact, by their ids and feature: the one
  /// way a contact whose body is gone is still told as one that had a body.
  /// In a save ([saveState]), as the core's phases are in its snapshot.
  final Set<_ContactKey> _reported = <_ContactKey>{};

  /// What a report's vectors are read into on their way into a contact,
  /// which keeps none of them.
  final Vector3 _point = Vector3.zero();
  final Vector3 _normal = Vector3.zero();
  final Vector3 _velocity = Vector3.zero();

  _ContactName? _nameOf(NativeBody handle) {
    final collider = _owners[handle];
    if (collider != null) {
      final id = world.idOf(collider);
      return id == null ? null : _ContactName(collider, id);
    }
    return _named[handle];
  }

  void _readContacts() {
    final contacts = <StepContact>[];
    final named = _naming..clear();
    forEachContactReport(native, (a, b, part, phase, reals, at) {
      final ia = _nameOf(a), ib = _nameOf(b);
      if (ia == null || ib == null) return;
      final key = ia.id < ib.id
          ? _ContactKey(ia.id, ib.id, part)
          : _ContactKey(ib.id, ia.id, part);
      if (!_byCollider.containsKey(ia.collider) &&
          !_byCollider.containsKey(ib.collider) &&
          !_reported.contains(key)) {
        return;
      }
      named[a] = ia;
      named[b] = ib;
      contacts.add(
        StepContact(
          a: ia.collider,
          b: ib.collider,
          idA: ia.id,
          idB: ib.id,
          feature: part,
          phase: switch (phase) {
            c.ContactPhases.began => ContactPhase.begin,
            c.ContactPhases.persisted => ContactPhase.persist,
            c.ContactPhases.ended => ContactPhase.end,
            // A phase this binding was not written for is a core newer
            // than it: refused, rather than told as one it is not.
            _ => throw StateError(
              'the physics core reported a contact in phase $phase, which '
              'this binding does not know; it was written for '
              '${c.ContactPhases.began} to ${c.ContactPhases.ended}',
            ),
          },
          normal: _normal..setValues(reals[at], reals[at + 1], reals[at + 2]),
          point: _point..setValues(reals[at + 3], reals[at + 4], reals[at + 5]),
          impulse: reals[at + 6],
          relativeVelocity: _velocity
            ..setValues(reals[at + 7], reals[at + 8], reals[at + 9]),
        ),
      );
    });
    contacts.sort();
    _naming = _named;
    _named = named;
    _reported.clear();
    for (final contact in contacts) {
      if (contact.phase != ContactPhase.end) {
        _reported.add(_ContactKey(contact.idA, contact.idB, contact.feature));
      }
    }
    _contacts = List<StepContact>.unmodifiable(contacts);
  }

  /// The whole world as the core holds it, warm starts and sleep and all,
  /// for a rollback.
  Uint8List snapshot() => native.snapshot();

  /// The [snapshot], as text a simulation's save can hold — taken with every
  /// mover put where it is first. A step that moved one and ended without
  /// the core stepping — a runner put back at its checkpoint — left it where
  /// the core last had it, unless a query between steps had put it in place:
  /// a run that drew frames saved other bytes than one that did not, the
  /// simulation itself the same.
  @override
  ///
  /// **With which core body stands for which collider.** The core's bodies
  /// hold no collider, and a world staged afresh and restored did not know
  /// which of the bodies the snapshot brought were its level's: it took them
  /// out as nobody's and stood the level again in other slots, and every
  /// save after differed from the run that was saved. Each is told by what
  /// a world staged again has as well — its shape's kind and size, and where
  /// it is, every mover having just been put in place: a collider's id is a
  /// count of what was added, and a world built twice counts differently.
  Object? saveState() {
    placeMovers();
    return <String, Object?>{
      'core': base64Encode(snapshot()),
      'standing': <Object?>[
        for (final MapEntry(key: collider, value: standing)
            in _standing.entries)
          <Object?>[
            _keyOf(collider.shape, standing._inCore),
            standing.handle.raw,
            standing.offset.x,
            standing.offset.y,
            standing.offset.z,
            _hulls[collider.shape]?.hull.id ?? -1,
            _meshes[collider.shape]?.id ?? -1,
            // Where it was at the last step and whether it moved: what the
            // next step's speed for it is reckoned from, whatever order a
            // game puts its colliders and the core back in.
            standing._at.x,
            standing._at.y,
            standing._at.z,
            if (standing._moving) 1 else 0,
          ],
      ],
      // Only with a field in it: a world without one saves what it always
      // saved, to the byte.
      if (forceFields.isNotEmpty) 'fields': forceFields.saveState(),
      // The world it steps in. The core's bytes hold its gravity, air and
      // wind already; these are what Dart reads them from, so a rewind puts
      // back both and the next step does not write the new world over the
      // old.
      'world': world.properties.toJson(),
      // The pairs the last step had in contact, by their world ids: the
      // core keeps their phases in its bytes, and these say which of its
      // reports are this dynamics' once a body of them is gone.
      'contacts': <Object?>[
        for (final _ContactKey(:a, :b, :feature)
            in _reported.toList()..sort(_byKey))
          <int>[a, b, feature],
      ],
    };
  }

  static int _byKey(_ContactKey x, _ContactKey y) => x.a != y.a
      ? x.a.compareTo(y.a)
      : x.b != y.b
      ? x.b.compareTo(y.b)
      : x.feature.compareTo(y.feature);

  /// What tells a standing collider in a world staged again: its shape's
  /// kind and size, and where it stands, to the bit.
  ///
  /// **The same text on every platform.** It was the shape's `runtimeType`
  /// and each number's `toString`, and a web build writes both differently
  /// (a minified type name, `2` for `2.0`), so a save, and the digest of
  /// it, differed between the VM and dart2js. A stable kind and each
  /// float's bits read the same everywhere.
  static String _keyOf(CollisionShape shape, Vector3 at) {
    final half = shape.boundsHalfExtents;
    return '${_kindOf(shape)} ${_bitsOf(half.x)} ${_bitsOf(half.y)} '
        '${_bitsOf(half.z)} ${_bitsOf(at.x)} ${_bitsOf(at.y)} ${_bitsOf(at.z)}';
  }

  /// [_keyOf] as saves before rc.1 wrote it, so a standing collider in one
  /// is still found on the VM that wrote it.
  static String _legacyKeyOf(CollisionShape shape, Vector3 at) {
    final half = shape.boundsHalfExtents;
    return '${shape.runtimeType} ${half.x} ${half.y} ${half.z} '
        '${at.x} ${at.y} ${at.z}';
  }

  /// A shape's kind as a number no build renames: a shape of a game's own
  /// is one kind whatever its class.
  static int _kindOf(CollisionShape shape) => switch (shape) {
    CollisionBox() => 0,
    CollisionSphere() => 1,
    CollisionCapsule() => 2,
    CollisionWedge() => 3,
    CollisionHeightfield() => 4,
    _ => 5,
  };

  static final ByteData _scratch = ByteData(8);

  /// The 64 bits of [value], in hex.
  static String _bitsOf(double value) {
    _scratch.setFloat64(0, value);
    return '${_scratch.getUint32(0).toRadixString(16).padLeft(8, '0')}'
        '${_scratch.getUint32(4).toRadixString(16).padLeft(8, '0')}';
  }

  /// Back to what [saveState] wrote. **The world's colliders first**: the
  /// core's bodies are matched to them by where they stand, so a game puts
  /// its own back — as a simulation's `restore` does, its player and actors
  /// before its dynamics — and then this.
  ///
  /// A save whose core bytes are not base64 throws a [FormatException], and
  /// one the core refuses an [ArgumentError], both before anything here or
  /// in the world has changed.
  @override
  void restoreState(Object? saved) {
    // Read before anything is put back, so a damaged save changes nothing.
    final core = switch (saved) {
      {'core': final String core} || final String core => base64Decode(core),
      _ => null,
    };
    // The world first: [restore] stands the level again, and a save made
    // under another gravity is that gravity's from its first step. Put back
    // as it was if the core then refuses the bytes.
    final properties = world.properties;
    if (saved case {'world': final Map<String, Object?> json}) {
      world.properties = WorldProperties.fromJson(json);
    }
    try {
      switch (saved) {
        case {'core': String(), 'standing': final List<Object?> list}:
          restore(core!, standing: list);
        case String():
          restore(core!);
      }
    } on ArgumentError {
      world.properties = properties;
      rethrow;
    }
    // A save from before any field was added has none, and the fields here
    // start again from nothing, as they did then.
    if (forceFields.isNotEmpty) {
      forceFields.restoreState(saved is Map ? saved['fields'] : null);
    }
    // The pairs the saved step had in contact; a save from before they were
    // kept has none, and a contact ending after it whose body is gone is
    // not reported, as before.
    if (saved case {'contacts': final List<Object?> keys}) {
      for (final key in keys) {
        if (key case [final int a, final int b, final int feature]) {
          _reported.add(_ContactKey(a, b, feature));
        }
      }
    }
  }

  /// Back to [bytes], every body's mirror with it.
  ///
  /// What came and went since the snapshot is put right, as a simulation
  /// restoring a save has already put its own world right: a body added
  /// since is made again as it is now, a collider standing since stands
  /// again next step, and whatever the snapshot holds that nothing here
  /// names any more — a crate since broken, a wall since taken out — goes.
  /// Handles carry a generation, so a slot used again since is told apart.
  /// Hulls and meshes made since are gone with the snapshot, so they are
  /// made again as they are needed.
  ///
  /// [standing], as [saveState] wrote it, says which core body stood for
  /// which collider: those are taken as they are, and nothing is made again
  /// for them.
  void restore(Uint8List bytes, {List<Object?>? standing}) {
    native.restore(bytes);
    // The core now holds the gravity, air and wind it was saved with, which
    // are the world's when [restoreState] put the world back. Its gravity
    // and air are written again all the same — writing them changes nothing
    // the core steps, and a save from before the world was in it is then
    // stepped in the world as it is, as it always was; the wind is not,
    // because writing it wakes whatever feels it, and the snapshot's sleep
    // is part of what a rewind restores.
    final now = world.properties;
    native
      ..gravity = now.gravity
      ..setAir(temperature: now.airTemperature, density: now.airDensity)
      ..airPressure = now.airPressure;
    _pushed = now;
    _hulls.clear();
    _meshes.clear();
    if (standing != null) _restand(standing);
    // What stood since the snapshot is gone from the core with it: the next
    // query stands the world again rather than trusting a revision counted
    // before the restore — or a character moved before the next step walks
    // a world with no floor.
    _revision = -1;
    _standing.removeWhere((_, standing) => !native.contains(standing.handle));
    // Where each stands, and whether it moves, as the snapshot has it: a
    // lift restored to where it was is not a lift that jumped there.
    _standing.forEach(
      (collider, standing) => standing.resume(native, collider),
    );
    for (final body in bodies) {
      if (!native.contains(_mirrors[body]!.handle)) {
        _mirrors[body] = _mirrorFor(body);
      }
    }
    // The loss factors are set up, not state, so a snapshot holds none: a
    // core restored into from another world's save is given them again.
    if (!now.profile.isBitExact) _giveLossToAll();
    final named = <NativeBody>{
      for (final mirror in _mirrors.values) mirror.handle,
      for (final standing in _standing.values) standing.handle,
      ..._kept,
    };
    for (final body in native.readTransforms().bodies) {
      if (!named.contains(body)) native.removeBody(body);
    }
    // Whether each is driven is the body's, as its own restore put it back
    // and as the snapshot has it when the two were saved together; a core
    // restored from another save is brought to its bodies.
    for (final body in bodies) {
      final handle = _mirrors[body]!.handle;
      final kinematic = native.typeOf(handle) == NativeBodyType.kinematic;
      if (kinematic != body.isKinematic) {
        native.setType(
          handle,
          body.isKinematic ? NativeBodyType.kinematic : NativeBodyType.dynamic,
        );
      }
    }
    for (final body in bodies) {
      _mirrors[body]!.fetch(native, body);
    }
    _owners
      ..clear()
      ..addAll(<NativeBody, Collider>{
        for (final MapEntry(key: collider, value: standing)
            in _standing.entries)
          standing.handle: collider,
        for (final MapEntry(key: body, value: mirror) in _mirrors.entries)
          mirror.handle: body.collider,
      });
    // The last step's contacts were of a world that is gone: none until the
    // next step, whose phases the core tells from its snapshot. Every body
    // now held is named, so a contact of one taken out before that step
    // still ends as its own.
    _contacts = const <StepContact>[];
    _reported.clear();
    _named.clear();
    _owners.forEach((handle, collider) {
      if (world.idOf(collider) case final id?) {
        _named[handle] = _ContactName(collider, id);
      }
    });
    world.reindex();
  }

  /// [_standing] as a save had it: each collider by its id, its body, its
  /// offset and the hull or mesh it is shaped by, written into nothing of
  /// the core.
  void _restand(List<Object?> saved) {
    // Every collider that could stand, by what tells it; two alike in one
    // place are taken in the world's order.
    final byKey = <String, List<Collider>>{};
    // A save written before the keys were the same on every platform names
    // a collider the old way.
    final legacy = <String, String>{};
    for (final collider in <Collider>[...world.statics, ...world.movers]) {
      if (collider.kind == ColliderKind.trigger) continue;
      if (_byCollider.containsKey(collider)) continue;
      final key = _keyOf(collider.shape, collider.position);
      (byKey[key] ??= <Collider>[]).add(collider);
      legacy[_legacyKeyOf(collider.shape, collider.position)] ??= key;
    }
    _standing.clear();
    for (final entry in saved) {
      if (entry case [
        final String key,
        final int raw,
        final num ox,
        final num oy,
        final num oz,
        final int hull,
        final int mesh,
        final num ax,
        final num ay,
        final num az,
        final int moving,
      ]) {
        final handle = NativeBody(raw);
        final alike = byKey[key] ?? byKey[legacy[key]];
        if (alike == null || alike.isEmpty || !native.contains(handle)) {
          continue;
        }
        final collider = alike.removeAt(0);
        final offset = Vector3(ox.toDouble(), oy.toDouble(), oz.toDouble());
        _standing[collider] = _Standing(handle, offset, collider.shape)
          ..adopt(
            native,
            collider,
            at: Vector3(ax.toDouble(), ay.toDouble(), az.toDouble()),
            moving: moving != 0,
          );
        if (hull >= 0) {
          _hulls[collider.shape] = _HullAt(NativeHull(hull), offset);
        }
        if (mesh >= 0) _meshes[collider.shape] = NativeMesh(mesh);
      }
    }
  }

  /// Lets the core go. Nothing can be stepped after, and the world's
  /// characters go back to their own sweeps.
  void dispose() {
    if (world.characterMover case final NativeCharacterMover mover
        when identical(mover.dynamics, this)) {
      world.characterMover = null;
    }
    if (world.rays case final NativeWorldRays rays
        when identical(rays.dynamics, this)) {
      world.rays = null;
    }
    if (world.sweeps case final NativeWorldSweeps sweeps
        when identical(sweeps.dynamics, this)) {
      world.sweeps = null;
    }
    world.mirrors.remove(this);
    native.dispose();
  }

  /// Every collider that is not a body's and not a trigger, standing in the
  /// core as a fixed body where it is now.
  void _stand(double dt) {
    final sweep = ++_sweep;
    void consider(Collider collider) {
      if (collider.kind == ColliderKind.trigger) return;
      if (_byCollider.containsKey(collider)) return;
      final standing = _standingNow(collider);
      standing.sweep = sweep;
      standing.follow(native, collider, dt);
    }

    world.statics.forEach(consider);
    world.movers.forEach(consider);
    _standing.removeWhere((collider, standing) {
      if (standing.sweep == sweep) return false;
      native.removeBody(standing.handle);
      _owners.remove(standing.handle);
      return true;
    });
  }

  /// [collider]'s standing body, made if it has none and made again if it
  /// has changed shape since.
  _Standing _standingNow(Collider collider) {
    final standing = _standing[collider];
    if (standing != null && identical(standing.shape, collider.shape)) {
      return standing;
    }
    if (standing != null) {
      native.removeBody(standing.handle);
      _owners.remove(standing.handle);
    }
    return _standing[collider] = _standingFor(collider);
  }

  _Standing _standingFor(Collider collider) {
    final _ShapeAt(:shape, :offset) = _shapeOf(collider.shape);
    final handle = native.addBody(
      position: collider.position + offset,
      type: NativeBodyType.fixed,
      mass: 0.0,
    );
    shape(handle);
    _owners[handle] = collider;
    _giveLoss(handle, collider);
    return _Standing(handle, offset, collider.shape)..placed(native, collider);
  }

  /// What shapes a core body as [shape], and where the core puts its origin
  /// from the collider's: nowhere else but for a hull, which the core
  /// centres on its centre of mass.
  _ShapeAt _shapeOf(CollisionShape shape) {
    switch (shape) {
      case CollisionBox(:final halfExtents):
        return _ShapeAt(
          (b) => native.setShape(b, NativeShape.box(halfExtents)),
          Vector3.zero(),
        );
      case CollisionSphere(:final radius):
        return _ShapeAt(
          (b) => native.setShape(b, NativeShape.sphere(radius)),
          Vector3.zero(),
        );
      case CollisionCapsule(:final radius, :final halfHeight):
        return _ShapeAt(
          (b) => native.setShape(b, NativeShape.capsule(radius, halfHeight)),
          Vector3.zero(),
        );
      case CollisionWedge():
        final _HullAt(:hull, :offset) = _hulls[shape] ??= _hullOf(shape);
        return _ShapeAt((b) => native.setHull(b, hull), offset);
      case CollisionHeightfield():
        final mesh = _meshes[shape] ??= _meshOf(shape);
        return _ShapeAt((b) => native.setMesh(b, mesh), Vector3.zero());
      default:
        final _HullAt(:hull, :offset) = _hulls[shape] ??= _hullOfCustom(shape);
        return _ShapeAt((b) => native.setHull(b, hull), offset);
    }
  }

  /// A shape of a game's own as the hull of its support points, sampled in
  /// [customShapeDirections] directions: the core holds convex hulls, and a
  /// convex shape is the hull of its supports.
  _HullAt _hullOfCustom(CollisionShape shape) {
    final points = <Vector3>[
      for (final ShapeSampleDirection(:x, :y, :z) in customShapeDirections)
        () {
          final out = Vector3.zero();
          shape.supportPoint(x, y, z, out);
          return out;
        }(),
    ];
    final hull = native.createHull(points);
    return _HullAt(hull, native.hullOffset(hull));
  }

  /// A wedge as six corners: the floor's four, and the top edge's two over
  /// its uphill side.
  _HullAt _hullOf(CollisionWedge wedge) {
    final h = wedge.halfExtents;
    final axis = wedge.uphill.axis;
    final high = wedge.uphill.sign * h[axis];
    final points = <Vector3>[
      for (final x in <double>[-h.x, h.x])
        for (final z in <double>[-h.z, h.z]) Vector3(x, -h.y, z),
      for (final across in <double>[-1.0, 1.0])
        axis == 0
            ? Vector3(high, h.y, across * h.z)
            : Vector3(across * h.x, h.y, high),
    ];
    final hull = native.createHull(points);
    return _HullAt(hull, native.hullOffset(hull));
  }

  /// A height field as the triangles its own heights describe, split the
  /// way it splits them — corner (0, 0) to (1, 1) — and wound up.
  NativeMesh _meshOf(CollisionHeightfield field) {
    final x0 = -field.width * 0.5;
    final z0 = -field.depth * 0.5;
    final y0 = -(field.highest + field.lowest) * 0.5;
    final vertices = <Vector3>[
      for (var row = 0; row < field.rows; row++)
        for (var column = 0; column < field.columns; column++)
          Vector3(
            x0 + column * field.cellSize,
            y0 + field.sample(column, row),
            z0 + row * field.cellSize,
          ),
    ];
    final indices = <int>[
      for (var row = 0; row + 1 < field.rows; row++)
        for (var column = 0; column + 1 < field.columns; column++)
          ...() {
            final a = row * field.columns + column;
            final right = a + 1, below = a + field.columns;
            return <int>[a, below + 1, right, a, below, below + 1];
          }(),
    ];
    return native.createMesh(vertices, indices);
  }
}

/// [offset] turned by [q].
Vector3 _turned(Quaternion q, Vector3 offset) =>
    offset.length2 == 0.0 ? Vector3.zero() : turnBy(q, offset);

/// A body's mirror: its handle, the core's origin from the collider's, and
/// what the body was left at after the last step, to tell what a game did
/// to it since.
final class _Mirror {
  _Mirror(this.handle, this.offset);

  final NativeBody handle;
  final Vector3 offset;
  final Vector3 _at = Vector3.zero();
  final Vector3 _velocity = Vector3.zero();
  final Vector3 _spin = Vector3.zero();
  final Quaternion _turn = Quaternion.identity();
  bool _asleep = false;
  bool _kinematic = false;
  CombineRule? _friction, _restitution;

  /// Remembers [body] as it is now.
  void take(RigidBody body) {
    _at.setFrom(body.collider.position);
    _velocity.setFrom(body.velocity);
    _spin.setFrom(body.angularVelocity);
    _turn.setFrom(body.orientation);
    _asleep = body.isAsleep;
    _kinematic = body.isKinematic;
    _friction = body.frictionCombine;
    _restitution = body.restitutionCombine;
  }

  /// Whatever changed in [body] since [take], into the core.
  void give(NativeWorld native, RigidBody body) {
    // The switch first: the core keeps the rule for the velocity the body
    // keeps, and whatever velocity the body has now is written after it.
    if (_kinematic != body.isKinematic) {
      native.setType(
        handle,
        body.isKinematic ? NativeBodyType.kinematic : NativeBodyType.dynamic,
      );
    }
    if (!identical(_friction, body.frictionCombine) ||
        !identical(_restitution, body.restitutionCombine)) {
      native.setCombineRules(
        handle,
        friction: body.frictionCombine,
        restitution: body.restitutionCombine,
      );
    }
    final turn = body.orientation;
    final turned = !_same(_turn, turn);
    if (turned) native.setOrientation(handle, turn);
    final at = body.collider.position;
    if (turned || _at != at) {
      native.setPosition(handle, at + _turned(turn, offset));
    }
    if (_velocity != body.velocity) native.setVelocity(handle, body.velocity);
    if (_spin != body.angularVelocity) {
      native.setAngularVelocity(handle, body.angularVelocity);
    }
    if (_asleep && !body.isAsleep && native.isAsleep(handle)) {
      native.wake(handle);
    }
  }

  /// The core's body into [body], and remembered.
  void fetch(NativeWorld native, RigidBody body) {
    final turn = native.orientationOf(handle);
    if (body.canRotate) body.orientation = turn;
    body.collider.moveTo(
      native.localPositionOf(handle) - _turned(body.orientation, offset),
    );
    body.velocity.setFrom(native.velocityOf(handle));
    body.angularVelocity.setFrom(native.angularVelocityOf(handle));
    final asleep = native.isAsleep(handle);
    if (asleep && !body.isAsleep) body.sleep();
    if (!asleep && body.isAsleep) body.wake();
    take(body);
  }
}

bool _same(Quaternion a, Quaternion b) =>
    a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;

/// A collider standing in the core as a fixed body, and where it was put.
final class _Standing {
  _Standing(this.handle, this.offset, this.shape);

  final NativeBody handle;
  final Vector3 offset;

  /// The shape it was made as: a collider that changes shape — a crouch —
  /// stands again as the new one.
  final CollisionShape shape;

  /// Where the collider was at the last step, for how fast it moved since.
  final Vector3 _at = Vector3.zero();

  /// Where the core has it now.
  final Vector3 _inCore = Vector3.zero();
  int _layer = 0, _mask = 0;
  bool _moving = false;
  int sweep = 0;

  void placed(NativeWorld native, Collider collider) {
    _at.setFrom(collider.position);
    _inCore.setFrom(collider.position);
    _filter(native, collider);
  }

  void _filter(NativeWorld native, Collider collider) {
    if (_layer == collider.layer && _mask == collider.mask) return;
    _layer = collider.layer;
    _mask = collider.mask;
    native.setCollisionFilter(
      handle,
      layer: _layer & Layers.all,
      mask: _mask & Layers.all,
    );
  }

  /// Put where [collider] is now, between steps, for a query — only if it is
  /// not there already: writing a place wakes what lies against it, and a
  /// simulation must not depend on how many rays were cast between two of
  /// its steps. The next step's [follow] writes the same place, and how
  /// fast it moved since [_at], whether or not this ran first.
  void place(NativeWorld native, Collider collider) {
    _filter(native, collider);
    if (_inCore == collider.position) return;
    native.setPosition(handle, collider.position + offset);
    _inCore.setFrom(collider.position);
  }

  /// Taken over as a save had it: the filter it was given then, which is
  /// the collider's, and where the core holds it — read, not written. Where
  /// the core holds it, not where the collider is: a collider put back after
  /// this, its body restored, is put in place by the next query only if the
  /// core does not have it there already.
  void adopt(
    NativeWorld native,
    Collider collider, {
    required Vector3 at,
    required bool moving,
  }) {
    _layer = collider.layer;
    _mask = collider.mask;
    _at.setFrom(at);
    _moving = moving;
    _inCore.setFrom(native.localPositionOf(handle) - offset);
    _adopted = true;
  }

  /// Taken over from a save by [adopt]: [resume] has nothing to add.
  bool _adopted = false;

  /// Where [collider] is now — put back by its owner's restore before the
  /// core's — and whether it was moving when the core's snapshot was taken.
  /// The collider's own position rather than the core's, which is rounded
  /// to f32 and would read as a move.
  void resume(NativeWorld native, Collider collider) {
    if (_adopted) {
      _adopted = false;
      return;
    }
    _at.setFrom(collider.position);
    // Where the core has it, which a query compares with the collider: the
    // two differ when the collider was put back after the core was.
    _inCore.setFrom(native.localPositionOf(handle) - offset);
    _moving = native.velocityOf(handle).length2 != 0.0;
  }

  /// Moved, or refiltered, as [collider] was. Moved, it is given the
  /// velocity it moved at over the [dt] coming: a lift that only jumped would
  /// push a crate on it out of its floor a little each step and leave it
  /// behind, where one that moves carries it.
  void follow(NativeWorld native, Collider collider, double dt) {
    final moved = _at != collider.position;
    if (moved) {
      native
        ..setPosition(handle, collider.position + offset)
        ..setVelocity(handle, (collider.position - _at) / dt);
      _at.setFrom(collider.position);
      _inCore.setFrom(collider.position);
    } else if (_moving) {
      native.setVelocity(handle, Vector3.zero());
    }
    _moving = moved;
    _filter(native, collider);
  }
}

/// The core moving a world's characters — P9: `CharacterController`'s step
/// geometry through `NativeWorld.moveCharacter` in the world [dynamics]
/// mirrors, the world mirrored as it is this step first.
///
/// **The box the reference sweeps.** A character moves as its shape's
/// bounding box, as the controller's own sweeps move it and as it stands in
/// the core for everything else to meet: one volume. A capsule inside it
/// rolled off a ledge's edge before the box would leave it, and a jump the
/// platformer's route was built for fell short.
final class NativeCharacterMover extends CharacterMover {
  /// A mover through the world [dynamics] mirrors.
  NativeCharacterMover(this.dynamics);

  /// The dynamics whose core world the characters move in.
  final NativeDynamics dynamics;

  @override
  CharacterMoved move(CharacterMove move) {
    final body = move.body;
    dynamics.placeMovers();
    final moved = dynamics.native.moveCharacter(
      shape: NativeShape.box(body.shape.boundsHalfExtents),
      position: body.position,
      move: move.delta,
      velocity: body.velocity,
      maxSlopeCos: move.walkableNormalY,
      stepHeight: move.stepHeight,
      mayStep: move.mayStep,
      // One-way platforms as the controller says them: floors from above,
      // or not there at all while it drops through.
      mask: body.dropThrough ? ~body.fromAboveLayers & Layers.all : Layers.all,
      fromAbove: body.dropThrough ? 0 : body.fromAboveLayers & Layers.all,
      ignore: dynamics.standingOf(body.collider),
    );
    return CharacterMoved(
      position: moved.position,
      grounded: moved.grounded,
      hitWall: moved.hitWall,
      hitCeiling: moved.hitCeiling,
      stepped: moved.stepped,
      steppedUp: moved.steppedUp,
      velocity: moved.velocity,
      groundNormal: moved.groundNormal,
      ground: switch (moved.ground) {
        final NativeBody ground => dynamics.colliderOf(ground),
        null => null,
      },
    );
  }
}

/// The core casting a world's rays — P9: `CollisionWorld.raycast` through the
/// world [dynamics] mirrors, its movers put where they are first, the body
/// met named back as its collider. A body made in the core by hand is met
/// too, and named as nobody's.
final class NativeWorldRays extends WorldRays {
  /// Rays cast in the world [dynamics] mirrors.
  NativeWorldRays(this.dynamics);

  /// The dynamics whose core world the rays are cast in.
  final NativeDynamics dynamics;

  @override
  bool rayCast(RayQuery query) {
    final RayQuery(:out, :ignore) = query;
    out.reset();
    dynamics.placeMovers();
    final hit = dynamics.native.rayCast(
      query.origin,
      query.direction,
      query.maxDistance,
      mask: query.mask & Layers.all,
      ignore: ignore == null ? null : dynamics.handleOfCollider(ignore),
    );
    if (hit == null) return false;
    out
      ..distance = hit.distance
      ..collider = dynamics.colliderOf(hit.body);
    out.point.setFrom(hit.point);
    out.normal.setFrom(hit.normal);
    return true;
  }
}

/// The core sweeping a world's shapes — `CollisionWorld.sweep` through the
/// world [dynamics] mirrors, as [NativeWorldRays] casts its rays: the
/// shape's bounding box moved without turning, the body met named back as
/// its collider, and a shape that starts inside something meeting nothing,
/// as the reference's does.
final class NativeWorldSweeps extends WorldSweeps {
  /// Sweeps in the world [dynamics] mirrors.
  NativeWorldSweeps(this.dynamics);

  /// The dynamics whose core world the shapes are swept in.
  final NativeDynamics dynamics;

  @override
  bool sweep(SweepQuery query) {
    final SweepQuery(:out, :ignore) = query;
    out.reset();
    dynamics.placeMovers();
    final hit = dynamics.native.castShape(
      NativeShape.box(query.shape.boundsHalfExtents),
      query.origin,
      query.delta,
      mask: query.mask & Layers.all,
      ignore: ignore == null ? null : dynamics.handleOfCollider(ignore),
    );
    if (hit == null || hit.fraction <= 0.0) return false;
    out
      ..fraction = hit.fraction
      ..collider = dynamics.colliderOf(hit.body);
    out.normal.setFrom(hit.normal);
    return true;
  }
}

/// The directions a [CustomShape] is sampled in for the core's hull: the six
/// axes, the twelve edge diagonals and the eight corner diagonals of a cube,
/// and the sixteen between them on the two tilted belts — forty-two, the
/// count `ShapePhysics.customShapeSamples` names.
final List<ShapeSampleDirection> customShapeDirections =
    List<ShapeSampleDirection>.unmodifiable(<ShapeSampleDirection>[
      for (final x in <double>[-1, 0, 1])
        for (final y in <double>[-1, 0, 1])
          for (final z in <double>[-1, 0, 1])
            if (x != 0 || y != 0 || z != 0)
              ShapeSampleDirection(x: x, y: y, z: z),
      // The belts' tilts: (2, 1), (1, 2), (2, -1) and (1, -2), across and up.
      for (var k = 0; k < _beltAcross.length; k++)
        for (final s in <double>[-1, 1])
          for (final axis in <int>[0, 1])
            axis == 0
                ? ShapeSampleDirection(
                    x: s * _beltAcross[k],
                    y: _beltUp[k],
                    z: 0.0,
                  )
                : ShapeSampleDirection(
                    x: 0.0,
                    y: _beltUp[k],
                    z: s * _beltAcross[k],
                  ),
    ]);

const List<double> _beltAcross = <double>[2, 1, 2, 1];
const List<double> _beltUp = <double>[1, 2, -1, -2];

/// One direction of [customShapeDirections]: not of unit length, only its
/// way counts.
final class ShapeSampleDirection {
  /// The direction ([x], [y], [z]), of any non-zero length.
  const ShapeSampleDirection({
    required this.x,
    required this.y,
    required this.z,
  });

  /// Its x, in no unit.
  final double x;

  /// Its y, in no unit.
  final double y;

  /// Its z, in no unit.
  final double z;

  @override
  bool operator ==(Object other) =>
      other is ShapeSampleDirection &&
      other.x == x &&
      other.y == y &&
      other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'ShapeSampleDirection($x, $y, $z)';
}

/// A hull the core holds, and where the core puts its origin from the
/// collider's: on the hull's centre of mass.
final class _HullAt {
  const _HullAt(this.hull, this.offset);

  final NativeHull hull;
  final Vector3 offset;
}

/// What shapes a core body, and where the core puts its origin from the
/// collider's.
final class _ShapeAt {
  const _ShapeAt(this.shape, this.offset);

  final void Function(NativeBody) shape;
  final Vector3 offset;
}

/// A core body's collider and its world id, as a contact names it.
final class _ContactName {
  const _ContactName(this.collider, this.id);

  final Collider collider;
  final int id;
}

/// A contact by its two world ids, the lower first, and its feature.
final class _ContactKey {
  const _ContactKey(this.a, this.b, this.feature);

  final int a;
  final int b;
  final int feature;

  @override
  bool operator ==(Object other) =>
      other is _ContactKey &&
      other.a == a &&
      other.b == b &&
      other.feature == feature;

  @override
  int get hashCode => Object.hash(a, b, feature);
}
