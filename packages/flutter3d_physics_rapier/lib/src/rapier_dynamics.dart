/// Rapier underneath `flutter3d_physics`' bodies.
///
/// A [RigidDynamics], so a game builds one where it built a `Dynamics` and
/// nothing past that line changes: the bodies are still [RigidBody] objects
/// on a [CollisionWorld], their colliders still what the broadphase, the
/// sweeps and the character controller see.
///
/// ## Who holds what
///
/// Rapier holds the bodies' truth; a [RigidBody] is its mirror, as it is of
/// the C core's in `flutter3d_physics_native`. Before a step, whatever a
/// game did to a body since the last one — an impulse, a teleport, a
/// switch to kinematic, a combine rule — is found by comparing it with what
/// the mirror was left at, and written in; after the step every body is
/// written back. The rest of the world stands in Rapier as bodies of its
/// own: level geometry fixed, movers (characters, doors, lifts) moved to
/// where they are each step, at the speed they moved, so a lift carries a
/// crate. Triggers stand nowhere: they block nothing.
///
/// ## What is Rapier's and what is the world's
///
/// The step, the contacts, the joints, the rays and the sweeps are
/// Rapier's, in f32, to bits of its own — the same on every platform, since
/// it is built with its enhanced determinism, but not the reference's nor
/// the C core's. What a query does in Dart (a filter's predicate, triggers,
/// two ignored colliders, an overlap, a depenetration) stays the world's, as
/// `QueryFilter` says. Friction and restitution combine by flutter3d's
/// rules, not Rapier's own (see `CombineRule`). A body's pushes gathered by
/// `applyForce` and `applyTorque` are taken into its velocity before the
/// step, as the reference takes them, and reach Rapier with it.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:vector_math/vector_math.dart';

import 'rapier_bindings.dart';

/// The body types the library names.
const int _dynamic = 0, _kinematic = 1, _fixed = 2, _moved = 3;

/// The shapes the library names.
const int _box = 0, _sphere = 1, _capsule = 2, _hull = 3, _mesh = 4;

/// The doubles one contact takes in the library's report.
const int _contactStride = 13;

/// Scratch the calls read and write: no call allocates.
final Pointer<Double> _p = calloc<Double>(3);
final Pointer<Double> _q = calloc<Double>(4);
final Pointer<Double> _v = calloc<Double>(14);
final Pointer<Double> _u = calloc<Double>(3);

/// Frees a world nobody disposed.
final NativeFinalizer _finalizer = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<RapierWorldRef>)>>(
    f3drWorldFree,
  ).cast(),
);

void _put(Pointer<Double> to, Vector3 v) {
  to[0] = v.x;
  to[1] = v.y;
  to[2] = v.z;
}

void _putTurn(Quaternion q) {
  _q[0] = q.x;
  _q[1] = q.y;
  _q[2] = q.z;
  _q[3] = q.w;
}

/// `flutter3d_physics`' rigid dynamics stepped by Rapier.
final class RapierDynamics extends RigidDynamics
    with WorldMirror
    implements Finalizable {
  /// A Rapier world for [world]'s bodies, in [world]'s gravity
  /// (`CollisionWorld.properties`), solving each step with [iterations]
  /// (four by default, Rapier's own).
  ///
  /// [gravity], when given, is the world's from now on, as `Dynamics` says.
  /// Unless [castsRays] is false, Rapier casts the world's rays and sweeps
  /// too (`CollisionWorld.rays`, `sweeps`): a query that can go to the core
  /// goes there, and meets the bodies where Rapier has them.
  RapierDynamics({
    required this.world,
    Vector3? gravity,
    int iterations = 4,
    bool castsRays = true,
  }) : _w = f3drWorldNew() {
    _finalizer.attach(this, _w.cast(), detach: this);
    if (gravity != null) {
      world.properties = world.properties.copyWith(gravity: gravity);
    }
    f3drWorldSetIterations(_w, iterations);
    if (castsRays) {
      world
        ..rays = RapierWorldRays(this)
        ..sweeps = RapierWorldSweeps(this);
      world.mirrors.add(this);
    }
    _pushGravity();
  }

  final Pointer<RapierWorldRef> _w;
  bool _disposed = false;

  /// Whether these dynamics have stepped or been restored: whether the
  /// slots their bodies have are the ones a save of theirs names.
  bool _ran = false;

  @override
  final CollisionWorld world;

  /// Metres per second squared: the world's (`world.properties.gravity`).
  /// A fresh vector each call.
  @override
  Vector3 get gravity => world.properties.gravity;

  Vector3? _pushedGravity;

  void _pushGravity() {
    final g = world.properties.gravity;
    if (_pushedGravity == g) return;
    _pushedGravity = g;
    f3drWorldSetGravity(_w, g.x, g.y, g.z);
  }

  @override
  final List<RigidBody> bodies = <RigidBody>[];

  final Map<Collider, RigidBody> _byCollider = <Collider, RigidBody>{};
  final Map<RigidBody, _Mirror> _mirrors = <RigidBody, _Mirror>{};
  final Map<Collider, _Standing> _standing = <Collider, _Standing>{};

  /// Whose each library slot is: a body's collider, or a standing one.
  final Map<int, Collider> _owners = <int, Collider>{};

  /// The library's slot for [body]; null for a body not added. For a joint.
  int? slotOf(RigidBody body) => _mirrors[body]?.slot;

  /// The slot [collider] is in the library as: a body's, or the one it
  /// stands as; null for a trigger or one not seen yet.
  int? slotOfCollider(Collider collider) => switch (_byCollider[collider]) {
    final RigidBody body => _mirrors[body]?.slot,
    null => _standing[collider]?.slot,
  };

  /// The collider the library's [slot] stands for.
  Collider? colliderOfSlot(int slot) => _owners[slot];

  @override
  RigidBody add(RigidBody body) {
    bodies.add(body);
    _byCollider[body.collider] = body;
    _mirrors[body] = _mirrorFor(body);
    return body;
  }

  _Mirror _mirrorFor(RigidBody body) {
    final collider = body.collider;
    _putTurn(body.orientation);
    _put(_p, collider.position);
    _put(_u, body.inertiaLocal);
    final slot = _shaped(
      collider.shape,
      (kind, a, b, c, points, count) => f3drBodyAdd(
        _w,
        _typeOf(body),
        kind,
        a,
        b,
        c,
        points,
        count,
        _p,
        _q,
        body.mass,
        _u,
        body.canRotate ? 1 : 0,
        collider.layer & Layers.all,
        collider.mask & Layers.all,
      ),
    );
    if (slot < 0) {
      throw ArgumentError.value(
        collider.shape,
        'body.collider.shape',
        'Rapier cannot make this shape',
      );
    }
    _owners[slot] = collider;
    f3drBodySetDamping(_w, slot, 0.0, body.angularDamping);
    final mirror = _Mirror(slot)..surface(_w, body);
    _put(_v, body.velocity);
    _v[3] = body.angularVelocity.x;
    _v[4] = body.angularVelocity.y;
    _v[5] = body.angularVelocity.z;
    f3drBodySetVelocity(_w, slot, _v);
    return mirror..take(body);
  }

  @override
  void remove(RigidBody body) {
    bodies.remove(body);
    _byCollider.remove(body.collider);
    final mirror = _mirrors.remove(body);
    if (mirror != null) {
      f3drBodyRemove(_w, mirror.slot);
      _owners.remove(mirror.slot);
    }
    world.remove(body.collider);
  }

  @override
  RigidBody? bodyOf(Collider collider) => _byCollider[collider];

  @override
  void step(double dt) {
    if (dt <= 0.0) return;
    _ran = true;
    _stand(dt);
    for (final body in bodies) {
      // What a game pushed with since the last step, as velocity, which the
      // mirror then hands Rapier as a change.
      if (!body.isAsleep) body.takePushes(dt);
      _mirrors[body]!.give(_w, body);
    }
    _pushGravity();
    f3drWorldStep(_w, dt);
    for (final body in bodies) {
      _mirrors[body]!.fetch(_w, body);
    }
    _readContacts();
    world.reindex();
  }

  @override
  void mirror() => _standAll();

  /// The [CollisionWorld.revision] the standing colliders were last made at.
  int _revision = -1;

  /// Every collider that is not a body stands: one that joined is made, one
  /// that left (or became a trigger, or changed shape) is taken out or made
  /// again, and every mover is put where it is, for a query.
  void _standAll() {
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
        f3drBodyRemove(_w, standing.slot);
        _owners.remove(standing.slot);
        return true;
      });
    }
    for (final collider in world.movers) {
      if (_byCollider.containsKey(collider)) continue;
      if (collider.kind == ColliderKind.trigger) {
        final gone = _standing.remove(collider);
        if (gone != null) {
          f3drBodyRemove(_w, gone.slot);
          _owners.remove(gone.slot);
        }
        continue;
      }
      _standingNow(collider).place(_w, collider);
    }
  }

  /// Puts the movers where they are, for a query between steps; the world
  /// never stood yet stands first.
  void placeMovers() {
    if (_revision != world.revision) {
      _standAll();
      return;
    }
    for (final collider in world.movers) {
      if (collider.kind == ColliderKind.trigger) continue;
      _standing[collider]?.place(_w, collider);
    }
  }

  /// The world as it is now, before a step: every mover moved from where it
  /// was at the last step to where it is, at the speed that takes.
  void _stand(double dt) {
    _standAll();
    for (final MapEntry(key: collider, value: standing) in _standing.entries) {
      standing.follow(_w, collider);
    }
  }

  _Standing _standingNow(Collider collider) {
    final had = _standing[collider];
    if (had != null && identical(had.shape, collider.shape)) return had;
    if (had != null) {
      f3drBodyRemove(_w, had.slot);
      _owners.remove(had.slot);
    }
    final moves = collider.kind != ColliderKind.static;
    _putTurn(Quaternion.identity());
    _put(_p, collider.position);
    _u
      ..[0] = 0.0
      ..[1] = 0.0
      ..[2] = 0.0;
    final slot = _shaped(
      collider.shape,
      (kind, a, b, c, points, count) => f3drBodyAdd(
        _w,
        moves ? _moved : _fixed,
        kind,
        a,
        b,
        c,
        points,
        count,
        _p,
        _q,
        0.0,
        _u,
        0,
        collider.layer & Layers.all,
        collider.mask & Layers.all,
      ),
    );
    if (slot < 0) {
      throw ArgumentError.value(
        collider.shape,
        'collider.shape',
        'Rapier cannot make this shape',
      );
    }
    f3drBodySetSurface(
      _w,
      slot,
      collider.material?.mechanical?.friction?.value ??
          MaterialCatalog.defaultFriction,
      collider.material?.mechanical?.restitution?.value ?? 0.0,
      -1,
      -1,
      0,
    );
    _owners[slot] = collider;
    final standing = _Standing(slot, collider.shape)..placed(collider);
    _standing[collider] = standing;
    return standing;
  }

  /// [shape] made through [make], with its kind, sizes and points: a box, a
  /// sphere and a capsule as themselves, a height field as its triangles,
  /// and anything else convex as the hull of its support points.
  int _shaped(
    CollisionShape shape,
    int Function(
      int kind,
      double a,
      double b,
      double c,
      Pointer<Double> points,
      int count,
    )
    make,
  ) {
    switch (shape) {
      case CollisionBox(:final halfExtents):
        return make(
          _box,
          halfExtents.x,
          halfExtents.y,
          halfExtents.z,
          nullptr,
          0,
        );
      case CollisionSphere(:final radius):
        return make(_sphere, radius, 0.0, 0.0, nullptr, 0);
      case CollisionCapsule(:final halfHeight, :final radius):
        return make(_capsule, halfHeight, radius, 0.0, nullptr, 0);
      default:
        final mesh = shape is CollisionHeightfield;
        final points = mesh ? _trianglesOf(shape) : _supportsOf(shape);
        final buffer = calloc<Double>(points.length);
        try {
          buffer.asTypedList(points.length).setAll(0, points);
          return make(
            mesh ? _mesh : _hull,
            0.0,
            0.0,
            0.0,
            buffer,
            points.length ~/ 3,
          );
        } finally {
          calloc.free(buffer);
        }
    }
  }

  @override
  void push(CharacterPush push) =>
      _pusher.push(push.by, push.velocity, strength: push.strength);

  /// The one rule every backend shoves a crate by.
  late final Pusher _pusher = Pusher(this);

  @override
  List<StepContact> get contacts => _contacts;
  List<StepContact> _contacts = const <StepContact>[];

  /// The last step's contacts in contact, by pair and manifold.
  Map<(int, int, int), StepContact> _touching =
      <(int, int, int), StepContact>{};

  void _readContacts() {
    final count = f3drContactCount(_w);
    final now = <(int, int, int), StepContact>{};
    if (count > 0) {
      final buffer = calloc<Double>(count * _contactStride);
      try {
        f3drContacts(_w, buffer);
        final values = buffer.asTypedList(count * _contactStride);
        for (var i = 0; i < count; i++) {
          final o = i * _contactStride;
          final a = _owners[values[o].toInt()];
          final b = _owners[values[o + 1].toInt()];
          if (a == null || b == null) continue;
          if (!_byCollider.containsKey(a) && !_byCollider.containsKey(b)) {
            continue;
          }
          final idA = world.idOf(a), idB = world.idOf(b);
          if (idA == null || idB == null) continue;
          final feature = values[o + 2].toInt();
          final contact = StepContact(
            a: a,
            b: b,
            idA: idA,
            idB: idB,
            feature: feature,
            phase: ContactPhase.begin,
            point: Vector3(values[o + 3], values[o + 4], values[o + 5]),
            normal: Vector3(values[o + 6], values[o + 7], values[o + 8]),
            impulse: values[o + 9],
            relativeVelocity: Vector3(
              values[o + 10],
              values[o + 11],
              values[o + 12],
            ),
          );
          final key = (contact.idA, contact.idB, feature);
          now[key] = _touching.containsKey(key)
              ? contact.withPhase(ContactPhase.persist)
              : contact;
        }
      } finally {
        calloc.free(buffer);
      }
    }
    final reported = <StepContact>[...now.values];
    for (final MapEntry(:key, value: was) in _touching.entries) {
      if (now.containsKey(key)) continue;
      reported.add(
        StepContact(
          a: was.a,
          b: was.b,
          idA: was.idA,
          idB: was.idB,
          feature: was.feature,
          phase: ContactPhase.end,
          point: was.point,
          normal: was.normal,
          impulse: 0.0,
          relativeVelocity: Vector3.zero(),
        ),
      );
    }
    reported.sort();
    _touching = now;
    _contacts = List<StepContact>.unmodifiable(reported);
  }

  /// What a save carries beyond the bodies' own: Rapier's world, warm
  /// starts, sleep and joints included, as bytes in base64; the world's
  /// properties; which of Rapier's slots each body and each standing
  /// collider is, and where each standing one was at the last step, which
  /// the next step's speed for a mover is reckoned from; and the contacts
  /// the last step had, so the step after a rewind tells begun from held as
  /// the run did.
  ///
  /// **A rewind of this world, or a load into one staged afresh.** The
  /// bytes name bodies and colliders by slot, and the save says whose each
  /// slot is in terms a world staged again has as well: a body by its place
  /// among the bodies, its shape's kind and size and its mass; a standing
  /// collider by its shape's kind and size and where it stands, to the bit.
  /// A collider's world id is not used: it counts what was added, and a
  /// world built twice counts differently.
  @override
  Object? saveState() {
    placeMovers();
    final count = f3drSnapshotTake(_w);
    if (count < 0) return null;
    final bytes = calloc<Uint8>(count);
    try {
      f3drSnapshotCopy(bytes);
      return <String, Object?>{
        'rapier': base64Encode(bytes.asTypedList(count)),
        'world': world.properties.toJson(),
        'bodies': <Object?>[
          for (final body in bodies)
            <Object?>[_mirrors[body]!.slot, _bodyKey(body)],
        ],
        'standing': <Object?>[
          for (final MapEntry(key: collider, value: standing)
              in _standing.entries)
            <Object?>[
              standing.slot,
              _standingKey(collider),
              standing._at.x,
              standing._at.y,
              standing._at.z,
            ],
        ],
        'contacts': <Object?>[
          for (final contact in _touching.values)
            if ((slotOfCollider(contact.a), slotOfCollider(contact.b))
                case (final int a, final int b))
              <Object?>[
                a,
                b,
                contact.feature,
                ...contact.point.storage,
                ...contact.normal.storage,
              ],
        ],
      };
    } finally {
      calloc.free(bytes);
    }
  }

  /// Back to what [saveState] gave, after the bodies' own `restore` and
  /// with the world's colliders put back: the standing ones are matched to
  /// Rapier's slots by where they stand.
  ///
  /// Into the dynamics that saved, as a rollback does, or into one staged
  /// afresh and not stepped yet, with the same bodies added in the same
  /// order and the same level, as a loaded game is: whichever slots the new
  /// one gave them, each body and collider is matched to the one the save
  /// names. A body added since is made again as it is now, a collider
  /// standing since stands again at the next step, and whatever the save
  /// holds that nothing here matches goes. Joints are the save's, under the
  /// handles they had: a world staged afresh joins its bodies in the order
  /// the saved one did.
  ///
  /// A save that cannot be read changes nothing.
  @override
  void restoreState(Object? saved) {
    final rapier = switch (saved) {
      {'rapier': final String text} => base64Decode(text),
      _ => null,
    };
    if (rapier == null || saved is! Map<String, Object?>) return;
    final bytes = calloc<Uint8>(rapier.length);
    try {
      bytes.asTypedList(rapier.length).setAll(0, rapier);
      if (f3drSnapshotRestore(_w, bytes, rapier.length) == 0) return;
    } finally {
      calloc.free(bytes);
    }
    if (saved case {'world': final Map<String, Object?> json}) {
      world.properties = WorldProperties.fromJson(json);
    }
    _pushedGravity = world.properties.gravity;
    _owners.clear();
    _rematchBodies(_entries(saved['bodies'], 2));
    _ran = true;
    _rematchStanding(_entries(saved['standing'], 5));
    final touching = <(int, int, int), StepContact>{};
    for (final entry in _entries(saved['contacts'], 9)) {
      final [slotA, slotB, feature, ...rest] = entry;
      if (slotA is! int || slotB is! int || feature is! int) continue;
      final a = _owners[slotA], b = _owners[slotB];
      if (a == null || b == null) continue;
      final idA = world.idOf(a), idB = world.idOf(b);
      final v = <double>[
        for (final n in rest)
          if (n is num) n.toDouble(),
      ];
      if (idA == null || idB == null || v.length != 6) continue;
      final contact = StepContact(
        a: a,
        b: b,
        idA: idA,
        idB: idB,
        feature: feature,
        phase: ContactPhase.persist,
        point: Vector3(v[0], v[1], v[2]),
        normal: Vector3(v[3], v[4], v[5]),
        impulse: 0.0,
        relativeVelocity: Vector3.zero(),
      );
      // Keyed as a step keys it, by the contact's own order of the two.
      touching[(contact.idA, contact.idB, feature)] = contact;
    }
    _touching = touching;
  }

  /// The lists of [length] in [list], a save's; nothing for one that is
  /// not a list.
  static List<List<Object?>> _entries(Object? list, int length) => [
    if (list is List<Object?>)
      for (final entry in list)
        if (entry is List<Object?> && entry.length == length) entry,
  ];

  /// Each body to the slot the save gave the body it is: in dynamics that
  /// have stepped or been restored before (a rewind), the slot it has if
  /// the save's body there is one like it; otherwise, and for any left, the
  /// first like it not yet taken, in order (a world staged afresh). A body
  /// the save does not have is made again as it is now; a body the save has
  /// that nothing here is goes.
  void _rematchBodies(List<List<Object?>> saved) {
    final taken = List<bool>.filled(saved.length, false);
    final matched = <RigidBody, int>{};
    int? take(bool Function(int slot, Object? key) like) {
      for (var i = 0; i < saved.length; i++) {
        if (taken[i]) continue;
        if (saved[i] case [final int slot, final key] when like(slot, key)) {
          taken[i] = true;
          return slot;
        }
      }
      return null;
    }

    // Slots name the same body only in the dynamics that gave them out; in
    // ones staged afresh the same numbers may be anyone's.
    if (_ran) {
      for (final body in bodies) {
        final had = _mirrors[body]!.slot;
        final key = _bodyKey(body);
        if (take((slot, k) => slot == had && k == key) case final slot?) {
          matched[body] = slot;
        }
      }
    }
    for (final body in bodies) {
      if (matched.containsKey(body)) continue;
      final key = _bodyKey(body);
      if (take((_, k) => k == key) case final slot?) matched[body] = slot;
    }
    for (var i = 0; i < saved.length; i++) {
      if (taken[i]) continue;
      if (saved[i] case [final int slot, ...]) f3drBodyRemove(_w, slot);
    }
    for (final body in bodies) {
      final slot = matched[body];
      if (slot == null) {
        _mirrors[body] = _mirrorFor(body);
        continue;
      }
      // Not written in: what the library has there is the save's body,
      // contact numbers and all, and a write would be a change the next
      // step answers by meeting its contacts anew.
      if (_mirrors[body]!.slot != slot) {
        _mirrors[body] = _Mirror(slot)..remember(body);
      }
      _owners[slot] = body.collider;
      _mirrors[body]!.fetch(_w, body);
    }
  }

  /// Each collider that stands to the slot of the one the save has standing
  /// where it stands, with the same shape, the first not yet taken, and
  /// where the save says it was at the last step. One the save does not
  /// have stands again at the next step; one the save has that nothing
  /// here matches goes.
  void _rematchStanding(List<List<Object?>> saved) {
    final taken = List<bool>.filled(saved.length, false);
    _standing.clear();
    void match(Collider collider) {
      if (collider.kind == ColliderKind.trigger) return;
      if (_byCollider.containsKey(collider)) return;
      if (_standing.containsKey(collider)) return;
      final key = _standingKey(collider);
      for (var i = 0; i < saved.length; i++) {
        if (taken[i]) continue;
        if (saved[i] case [
          final int slot,
          final String k,
          final num x,
          final num y,
          final num z,
        ] when k == key) {
          taken[i] = true;
          final standing = _Standing(slot, collider.shape)..placed(collider);
          standing._at.setValues(x.toDouble(), y.toDouble(), z.toDouble());
          _standing[collider] = standing;
          _owners[slot] = collider;
          return;
        }
      }
    }

    world.statics.forEach(match);
    world.movers.forEach(match);
    for (var i = 0; i < saved.length; i++) {
      if (taken[i]) continue;
      if (saved[i] case [final int slot, ...]) f3drBodyRemove(_w, slot);
    }
    // What stood since, or stands nowhere in the save, stands at the next
    // query or step rather than on a revision counted before the restore.
    _revision = -1;
  }

  /// What tells a body in a world staged again, beside its place among the
  /// bodies: its shape's kind and size and its mass, to the bit.
  static String _bodyKey(RigidBody body) =>
      '${_shapeKey(body.collider.shape)} ${_bitsOf(body.mass)}';

  /// What tells a standing collider in a world staged again: its shape's
  /// kind and size, and where it stands, to the bit.
  static String _standingKey(Collider collider) {
    final at = collider.position;
    return '${_shapeKey(collider.shape)} ${_bitsOf(at.x)} ${_bitsOf(at.y)} '
        '${_bitsOf(at.z)}';
  }

  /// A shape's kind as a number no build renames, and its bounds' half
  /// extents: the same text on the VM and in a web build.
  static String _shapeKey(CollisionShape shape) {
    final kind = switch (shape) {
      CollisionBox() => 0,
      CollisionSphere() => 1,
      CollisionCapsule() => 2,
      CollisionWedge() => 3,
      CollisionHeightfield() => 4,
      _ => 5,
    };
    final half = shape.boundsHalfExtents;
    return '$kind ${_bitsOf(half.x)} ${_bitsOf(half.y)} ${_bitsOf(half.z)}';
  }

  static final ByteData _scratch = ByteData(8);

  /// The 64 bits of [value], in hex.
  static String _bitsOf(double value) {
    _scratch.setFloat64(0, value);
    return '${_scratch.getUint32(0).toRadixString(16).padLeft(8, '0')}'
        '${_scratch.getUint32(4).toRadixString(16).padLeft(8, '0')}';
  }

  /// Lets the Rapier world go; nothing here may be used after.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    world.mirrors.remove(this);
    if (world.rays case RapierWorldRays(dynamics: final d) when d == this) {
      world.rays = null;
    }
    if (world.sweeps case RapierWorldSweeps(dynamics: final d) when d == this) {
      world.sweeps = null;
    }
    _finalizer.detach(this);
    f3drWorldFree(_w);
  }
}

int _typeOf(RigidBody body) {
  if (body.isKinematic) return _kinematic;
  return body.mass > 0.0 ? _dynamic : _fixed;
}

/// The kind a body is in a contact: a driven one (2) or a body (1).
int _surfaceKindOf(RigidBody body) => body.isKinematic ? 2 : 1;

/// The rule's number in the library: its place in [CombineRule.values], -1
/// for none, and -1 for one a later version adds that this does not know.
int _ruleOf(CombineRule? rule) =>
    rule == null ? -1 : CombineRule.values.indexOf(rule);

/// A body's mirror: its slot, and what the body was left at after the last
/// step, to tell what a game did to it since.
final class _Mirror {
  _Mirror(this.slot);

  final int slot;
  final Vector3 _at = Vector3.zero();
  final Vector3 _velocity = Vector3.zero();
  final Vector3 _spin = Vector3.zero();
  final Quaternion _turn = Quaternion.identity();
  bool _asleep = false;
  bool _kinematic = false;
  double _friction = 0.0, _restitution = 0.0;
  CombineRule? _frictionRule, _restitutionRule;

  void take(RigidBody body) {
    _at.setFrom(body.collider.position);
    _velocity.setFrom(body.velocity);
    _spin.setFrom(body.angularVelocity);
    _turn.setFrom(body.orientation);
    _asleep = body.isAsleep;
    _kinematic = body.isKinematic;
  }

  /// The body's numbers in a contact, remembered as the library's.
  void remember(RigidBody body) {
    _friction = body.friction;
    _restitution = body.restitution;
    _frictionRule = body.frictionCombine;
    _restitutionRule = body.restitutionCombine;
  }

  /// The body's numbers in a contact, into the library, and remembered.
  void surface(Pointer<RapierWorldRef> w, RigidBody body) {
    remember(body);
    f3drBodySetSurface(
      w,
      slot,
      _friction,
      _restitution,
      _ruleOf(_frictionRule),
      _ruleOf(_restitutionRule),
      _surfaceKindOf(body),
    );
  }

  /// Whatever changed in [body] since [take], into the library.
  void give(Pointer<RapierWorldRef> w, RigidBody body) {
    final switched = _kinematic != body.isKinematic;
    if (switched) f3drBodySetType(w, slot, _typeOf(body));
    if (switched ||
        _friction != body.friction ||
        _restitution != body.restitution ||
        !identical(_frictionRule, body.frictionCombine) ||
        !identical(_restitutionRule, body.restitutionCombine)) {
      surface(w, body);
    }
    final turn = body.orientation;
    final at = body.collider.position;
    if (!_same(_turn, turn) || _at != at) {
      _put(_p, at);
      _putTurn(turn);
      f3drBodySetPose(w, slot, _p, _q);
    }
    if (switched ||
        _velocity != body.velocity ||
        _spin != body.angularVelocity) {
      _put(_v, body.velocity);
      _v[3] = body.angularVelocity.x;
      _v[4] = body.angularVelocity.y;
      _v[5] = body.angularVelocity.z;
      f3drBodySetVelocity(w, slot, _v);
    }
    if (_asleep != body.isAsleep) {
      body.isAsleep ? f3drBodySleep(w, slot) : f3drBodyWake(w, slot);
    }
  }

  /// The library's body into [body], and remembered.
  void fetch(Pointer<RapierWorldRef> w, RigidBody body) {
    if (f3drBodyGet(w, slot, _v) == 0) return;
    final v = _v;
    if (body.canRotate) body.orientation = Quaternion(v[3], v[4], v[5], v[6]);
    body.collider.moveTo(Vector3(v[0], v[1], v[2]));
    body.velocity.setValues(v[7], v[8], v[9]);
    if (body.rotates || body.isKinematic && body.canRotate) {
      body.angularVelocity.setValues(v[10], v[11], v[12]);
    }
    final asleep = v[13] != 0.0;
    if (asleep && !body.isAsleep) body.sleep();
    if (!asleep && body.isAsleep) body.wake();
    take(body);
  }
}

bool _same(Quaternion a, Quaternion b) =>
    a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;

/// A collider standing in the library as a body of its own: fixed for the
/// level, moved for a mover.
final class _Standing {
  _Standing(this.slot, this.shape);

  final int slot;

  /// The shape it was made as: a collider that changes shape stands again.
  final CollisionShape shape;

  /// Where the collider was at the last step, to move it from.
  final Vector3 _at = Vector3.zero();

  /// Where the library has it now.
  final Vector3 _inLibrary = Vector3.zero();
  int _layer = 0, _mask = 0;

  void placed(Collider collider) {
    _at.setFrom(collider.position);
    _inLibrary.setFrom(collider.position);
    _layer = collider.layer;
    _mask = collider.mask;
  }

  void _filter(Pointer<RapierWorldRef> w, Collider collider) {
    if (_layer == collider.layer && _mask == collider.mask) return;
    _layer = collider.layer;
    _mask = collider.mask;
    f3drBodySetFilter(w, slot, _layer & Layers.all, _mask & Layers.all);
  }

  /// Put where [collider] is now, for a query between steps, if it is not
  /// there already.
  void place(Pointer<RapierWorldRef> w, Collider collider) {
    _filter(w, collider);
    if (_inLibrary == collider.position) return;
    _put(_p, collider.position);
    _putTurn(Quaternion.identity());
    f3drBodySetPose(w, slot, _p, _q);
    _inLibrary.setFrom(collider.position);
  }

  /// Moved, over the step coming, from where it was at the last step to
  /// where it is: a lift carries what stands on it.
  void follow(Pointer<RapierWorldRef> w, Collider collider) {
    _filter(w, collider);
    if (collider.kind == ColliderKind.static) {
      place(w, collider);
      _at.setFrom(collider.position);
      return;
    }
    // Still since the last step: Rapier left it where it was moved to,
    // at rest, and a move to the same place would only wake what it holds.
    if (_at == collider.position) return;
    _put(_p, _at);
    _put(_u, collider.position);
    f3drBodyMove(w, slot, _p, _u);
    _at.setFrom(collider.position);
    _inLibrary.setFrom(collider.position);
  }
}

/// A height field as the flat list of its triangles' corners, around the
/// collider's position, as the C core meshes one.
Float64List _trianglesOf(CollisionHeightfield field) {
  final x0 = -field.width * 0.5;
  final z0 = -field.depth * 0.5;
  final y0 = -(field.highest + field.lowest) * 0.5;
  final out = Float64List((field.rows - 1) * (field.columns - 1) * 18);
  var o = 0;
  void corner(int column, int row) {
    out[o++] = x0 + column * field.cellSize;
    out[o++] = y0 + field.sample(column, row);
    out[o++] = z0 + row * field.cellSize;
  }

  for (var row = 0; row + 1 < field.rows; row++) {
    for (var column = 0; column + 1 < field.columns; column++) {
      corner(column, row);
      corner(column + 1, row + 1);
      corner(column + 1, row);
      corner(column, row);
      corner(column, row + 1);
      corner(column + 1, row + 1);
    }
  }
  return out;
}

/// A convex shape as its support points in the twenty-six directions of a
/// cube's faces, edges and corners and the sixteen between them on the two
/// tilted belts: forty-two, the count `ShapePhysics.customShapeSamples`
/// names.
Float64List _supportsOf(CollisionShape shape) {
  final directions = <(double, double, double)>[
    for (final x in const <double>[-1, 0, 1])
      for (final y in const <double>[-1, 0, 1])
        for (final z in const <double>[-1, 0, 1])
          if (x != 0 || y != 0 || z != 0) (x, y, z),
    for (final (across, up) in const <(double, double)>[
      (2, 1),
      (1, 2),
      (2, -1),
      (1, -2),
    ])
      for (final s in const <double>[-1, 1]) ...<(double, double, double)>[
        (s * across, up, 0.0),
        (0.0, up, s * across),
      ],
  ];
  final out = Float64List(directions.length * 3);
  final point = Vector3.zero();
  for (var i = 0; i < directions.length; i++) {
    final (x, y, z) = directions[i];
    shape.supportPoint(x, y, z, point);
    out
      ..[i * 3] = point.x
      ..[i * 3 + 1] = point.y
      ..[i * 3 + 2] = point.z;
  }
  return out;
}

/// Rapier casting a world's rays: `CollisionWorld.rayCast` through the
/// world [dynamics] holds, its movers put where they are first, the
/// collider met named back.
final class RapierWorldRays extends WorldRays {
  /// Rays cast in [dynamics]' Rapier world.
  RapierWorldRays(this.dynamics);

  /// The dynamics whose world the rays are cast in.
  final RapierDynamics dynamics;

  @override
  bool rayCast(RayQuery query) {
    final RayQuery(:out, :ignore) = query;
    out.reset();
    dynamics.placeMovers();
    _put(_p, query.origin);
    _put(_u, query.direction);
    final slot = f3drRayCast(
      dynamics.native,
      _p,
      _u,
      query.maxDistance,
      query.mask & Layers.all,
      ignore == null ? -1 : dynamics.slotOfCollider(ignore) ?? -1,
      _v,
    );
    if (slot < 0) return false;
    out
      ..distance = _v[0]
      ..collider = dynamics.colliderOfSlot(slot);
    out.point.setValues(_v[1], _v[2], _v[3]);
    out.normal.setValues(_v[4], _v[5], _v[6]);
    return true;
  }
}

/// Rapier sweeping a world's shapes: `CollisionWorld.sweep` through the
/// world [dynamics] holds, as the reference sweeps it — the shape's
/// bounding box moved without turning, and a shape that starts inside
/// something meeting nothing.
final class RapierWorldSweeps extends WorldSweeps {
  /// Sweeps in [dynamics]' Rapier world.
  RapierWorldSweeps(this.dynamics);

  /// The dynamics whose world the shapes are swept in.
  final RapierDynamics dynamics;

  @override
  bool sweep(SweepQuery query) {
    final SweepQuery(:out, :ignore) = query;
    out.reset();
    dynamics.placeMovers();
    final half = query.shape.boundsHalfExtents;
    final scratch = calloc<Double>(9);
    try {
      _put(scratch, half);
      _put(scratch + 3, query.origin);
      _put(scratch + 6, query.delta);
      final slot = f3drBoxCast(
        dynamics.native,
        scratch,
        scratch + 3,
        scratch + 6,
        query.mask & Layers.all,
        ignore == null ? -1 : dynamics.slotOfCollider(ignore) ?? -1,
        _v,
      );
      if (slot < 0) return false;
      out
        ..fraction = _v[0]
        ..collider = dynamics.colliderOfSlot(slot);
      out.normal.setValues(_v[1], _v[2], _v[3]);
      return true;
    } finally {
      calloc.free(scratch);
    }
  }
}

/// The world the library holds, for the backend's joints: this package's
/// own reach into a [RapierDynamics], which its barrel does not export.
extension RapierDynamicsNative on RapierDynamics {
  /// The library's world; a [StateError] once disposed.
  Pointer<RapierWorldRef> get native {
    if (_disposed) throw StateError('RapierDynamics used after dispose');
    return _w;
  }
}
