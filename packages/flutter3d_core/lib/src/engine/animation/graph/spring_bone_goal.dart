part of 'animation_goals.dart';

/// One joint of a [SpringBoneGoal]'s chain, and how the bone from it to the
/// next joint swings — the settings of a VRM spring joint, under its names.
final class SpringJoint {
  /// The joint at [joint], swinging by these settings; the defaults are the
  /// VRM format's.
  SpringJoint(
    this.joint, {
    this.stiffness = 1.0,
    this.drag = 0.5,
    this.gravityPower = 0.0,
    Vector3? gravityDir,
    this.hitRadius = 0.0,
  }) : gravityDir = (gravityDir ?? Vector3(0.0, -1.0, 0.0)).normalized();

  /// Index of the joint, in the skeleton's joint list.
  final int joint;

  /// How hard the bone is pulled back to where the graph had it, per
  /// second: nought lets it hang as it falls.
  final double stiffness;

  /// How much of last step's swing is lost each step, nought to one: one
  /// stops it dead, nought lets it swing for ever.
  final double drag;

  /// How hard [gravityDir] pulls the bone's end, per second.
  final double gravityPower;

  /// Which way gravity pulls, in the world; down when not given.
  final Vector3 gravityDir;

  /// The radius of the bone's end where it meets a [SpringCollider], in the
  /// world's units.
  final double hitRadius;
}

/// A ball or a capsule a [SpringBoneGoal]'s chain is kept out of: a head
/// the hair falls over, a body a tail swings against.
final class SpringCollider {
  /// A ball of [radius] around [offset] in [joint]'s own frame; the pose's
  /// origin when [joint] is -1.
  SpringCollider.sphere({
    required this.joint,
    Vector3? offset,
    required this.radius,
  }) : offset = offset ?? Vector3.zero(),
       tail = null;

  /// A capsule of [radius] round the segment from [offset] to [tail], both
  /// in [joint]'s own frame; the pose's origin when [joint] is -1.
  SpringCollider.capsule({
    required this.joint,
    Vector3? offset,
    required Vector3 this.tail,
    required this.radius,
  }) : offset = offset ?? Vector3.zero();

  /// The joint the collider moves with, or -1 for the pose's origin.
  final int joint;

  /// The ball's centre, or the capsule's first end, in [joint]'s frame.
  final Vector3 offset;

  /// The capsule's other end in [joint]'s frame; null for a ball.
  final Vector3? tail;

  /// How far out from its centre, or its segment, it keeps the chain, in
  /// the world's units.
  final double radius;
}

/// A chain that swings after the body that carries it — hair, a tail, an
/// ear, a strip of cloth — VRM's spring bones, laid on what the graph made
/// of the frame as one of its goals.
///
/// **Each bone's end is a point with a memory.** A step carries on what it
/// moved last step, less [SpringJoint.drag]; pulls it back towards where the
/// graph has it by [SpringJoint.stiffness]; lets gravity pull it; and then
/// puts it back at the bone's own length from the joint and outside every
/// collider. The joint is turned to point at it. The last joint of [joints]
/// is the chain's tip: it marks where the last bone ends and is not itself
/// turned.
///
/// **In the world, not in the pose.** The ends are carried in the space
/// [modelToScene] takes the pose to — the model's world matrix, written by
/// the game before each step as it writes a goal's target — so a character
/// who runs, stops or turns leaves the hair behind and it swings after;
/// with [modelToScene] left alone it swings only after the clip.
///
/// **On the graph's steps, the same on every replay.** It moves only by the
/// steps the graph hands it, with nothing but sums, products and square
/// roots, and [AnimationGoal.save] carries where every end is and was, so a
/// run restored from a snapshot swings on as the one that was saved. Made
/// for a fixed step: the swing a step carries on is a step's, not a
/// second's.
///
/// **It keeps swinging at weight nought**, unseen, so a chain faded in is
/// already hanging rather than dropping from where the clip held it.
final class SpringBoneGoal extends AnimationGoal {
  /// A chain through [joints], parent to child, kept out of [colliders].
  ///
  /// Throws an [ArgumentError] for fewer than two joints: one joint holds no
  /// bone to swing.
  SpringBoneGoal({
    required List<SpringJoint> joints,
    List<SpringCollider> colliders = const <SpringCollider>[],
    this.name,
    Matrix4? modelToScene,
    super.weight,
  }) : joints = List<SpringJoint>.unmodifiable(joints),
       colliders = List<SpringCollider>.unmodifiable(colliders),
       modelToScene = modelToScene ?? Matrix4.identity(),
       _tails = List<double>.filled(
         joints.length < 2 ? 0 : (joints.length - 1) * 6,
         0.0,
       ) {
    if (joints.length < 2) {
      throw ArgumentError.value(
        joints.length,
        'joints',
        'A spring chain needs two joints at least, one bone',
      );
    }
  }

  /// The chains a VRM 1.0 file's `VRMC_springBone` extension describes, one
  /// goal for each of its springs, with the colliders of the spring's
  /// collider groups, each once.
  ///
  /// [extension] is the extension's object as the file's JSON holds it.
  /// [jointOf] maps a glTF node index to the pose's joint index; the same
  /// index when not given, which is how a pose made by
  /// `AnimationPose.fromNodes` from the file's nodes counts them.
  ///
  /// A spring of fewer than two joints is skipped, a field the reader does
  /// not know is ignored, and a missing setting takes the format's default.
  /// A spring's `center` is not read: [modelToScene] is the one space the
  /// chain is carried in.
  static List<SpringBoneGoal> fromVrm(
    Map<String, Object?> extension, {
    int Function(int node)? jointOf,
  }) => _fromVrm(extension, jointOf: jointOf);

  /// The chains a loaded model's file describes in `VRMC_springBone`, read
  /// off its [ModelDocument.rootExtensions] as [fromVrm] reads them; none
  /// for a file without the extension.
  ///
  /// The hook between a model read from disk and its springs:
  ///
  ///     final graph = AnimationGraph(...)
  ///       ..goals.addAll(SpringBoneGoal.fromDocument(document));
  static List<SpringBoneGoal> fromDocument(
    ModelDocument document, {
    int Function(int node)? jointOf,
  }) => switch (document.rootExtensions['VRMC_springBone']) {
    final Map<String, Object?> extension => _fromVrm(
      extension,
      jointOf: jointOf,
    ),
    _ => const <SpringBoneGoal>[],
  };

  /// [goals] as a `VRMC_springBone` object, the shape [fromVrm] reads: each
  /// goal a spring, its colliders a collider group of its own.
  ///
  /// [nodeOf] maps a pose's joint index back to the file's node; the same
  /// index when not given, as [fromVrm]'s `jointOf`. Every setting is
  /// written, defaults included, so the object reads back the same
  /// whatever a reader's defaults are.
  static Map<String, Object?> toVrm(
    List<SpringBoneGoal> goals, {
    int Function(int joint)? nodeOf,
  }) {
    final node = nodeOf ?? (int joint) => joint;
    List<double> xyz(Vector3 v) => <double>[v.x, v.y, v.z];
    final colliders = <Object?>[];
    final groups = <Object?>[];
    final springs = <Object?>[];
    for (final goal in goals) {
      final first = colliders.length;
      for (final c in goal.colliders) {
        colliders.add(<String, Object?>{
          'node': node(c.joint),
          'shape': <String, Object?>{
            if (c.tail case final tail?)
              'capsule': <String, Object?>{
                'offset': xyz(c.offset),
                'tail': xyz(tail),
                'radius': c.radius,
              }
            else
              'sphere': <String, Object?>{
                'offset': xyz(c.offset),
                'radius': c.radius,
              },
          },
        });
      }
      final group = goal.colliders.isEmpty ? null : groups.length;
      if (group != null) {
        groups.add(<String, Object?>{
          'colliders': <int>[for (var i = first; i < colliders.length; i++) i],
        });
      }
      springs.add(<String, Object?>{
        'name': ?goal.name,
        'joints': <Object?>[
          for (final j in goal.joints)
            <String, Object?>{
              'node': node(j.joint),
              'stiffness': j.stiffness,
              'dragForce': j.drag,
              'gravityPower': j.gravityPower,
              'gravityDir': xyz(j.gravityDir),
              'hitRadius': j.hitRadius,
            },
        ],
        if (group != null) 'colliderGroups': <int>[group],
      });
    }
    return <String, Object?>{
      'specVersion': '1.0',
      if (colliders.isNotEmpty) 'colliders': colliders,
      if (groups.isNotEmpty) 'colliderGroups': groups,
      'springs': springs,
    };
  }

  static List<SpringBoneGoal> _fromVrm(
    Map<String, Object?> extension, {
    int Function(int node)? jointOf,
  }) {
    final joint = jointOf ?? (int node) => node;
    Vector3? xyz(Object? from) => switch (from) {
      [final num x, final num y, final num z] => Vector3(
        x.toDouble(),
        y.toDouble(),
        z.toDouble(),
      ),
      _ => null,
    };
    double number(Object? from, double fallback) =>
        from is num ? from.toDouble() : fallback;

    final colliders = <SpringCollider?>[
      for (final entry in extension['colliders'] as List<Object?>? ?? const [])
        switch (entry) {
          {
            'node': final int node,
            'shape': {'sphere': final Map<String, Object?> s},
          } =>
            SpringCollider.sphere(
              joint: joint(node),
              offset: xyz(s['offset']),
              radius: number(s['radius'], 0.0),
            ),
          {
            'node': final int node,
            'shape': {'capsule': final Map<String, Object?> c},
          } =>
            SpringCollider.capsule(
              joint: joint(node),
              offset: xyz(c['offset']),
              tail: xyz(c['tail']) ?? Vector3.zero(),
              radius: number(c['radius'], 0.0),
            ),
          _ => null,
        },
    ];
    final groups = <List<int>>[
      for (final entry
          in extension['colliderGroups'] as List<Object?>? ?? const [])
        <int>[
          if (entry case {'colliders': final List<Object?> indices})
            for (final i in indices)
              if (i is int && i >= 0 && i < colliders.length) i,
        ],
    ];
    return <SpringBoneGoal>[
      for (final spring in extension['springs'] as List<Object?>? ?? const [])
        if (spring case {'joints': final List<Object?> entries})
          if (<SpringJoint>[
                for (final entry in entries)
                  if (entry case {'node': final int node})
                    SpringJoint(
                      joint(node),
                      stiffness: number(entry['stiffness'], 1.0),
                      drag: number(entry['dragForce'], 0.5),
                      gravityPower: number(entry['gravityPower'], 0.0),
                      gravityDir: xyz(entry['gravityDir']),
                      hitRadius: number(entry['hitRadius'], 0.0),
                    ),
              ]
              case final springJoints when springJoints.length >= 2)
            SpringBoneGoal(
              joints: springJoints,
              name: spring['name'] as String?,
              colliders: <SpringCollider>[
                for (final i in <int>{
                  if (spring['colliderGroups'] case final List<Object?> used)
                    for (final g in used)
                      if (g is int && g >= 0 && g < groups.length) ...groups[g],
                })
                  ?colliders[i],
              ],
            ),
    ];
  }

  /// The chain's joints, parent to child, the last its tip.
  final List<SpringJoint> joints;

  /// What the chain is kept out of.
  final List<SpringCollider> colliders;

  /// What the file that described it called it, or null.
  final String? name;

  /// The pose's space to the world's — the model's world matrix — written
  /// in place by the game before each step.
  final Matrix4 modelToScene;

  /// Each bone's end now and a step ago, in the world, six to a bone.
  final List<double> _tails;

  /// Whether [_tails] holds anything yet; filled from the pose when not.
  bool _started = false;

  /// What steps have been handed over since the last [apply] moved the
  /// ends: the graph steps a goal, then applies it.
  double _pending = 0.0;

  bool _checked = false;
  final Matrix4 _world = Matrix4.identity();
  final Matrix4 _fromWorld = Matrix4.identity();
  final Matrix4 _frame = Matrix4.identity();

  @override
  void step(double dt) {
    super.step(dt);
    _pending += dt;
  }

  /// Forgets where the ends were, so the next [apply] starts from where the
  /// graph has the chain: for a model put down somewhere new, which would
  /// otherwise whip its hair across the distance.
  void reset() {
    _started = false;
    _pending = 0.0;
  }

  @override
  Map<String, Object?> _saveInputs() => <String, Object?>{
    'world': modelToScene.storage.toList(),
    if (_started) 'tails': List<double>.of(_tails),
  };

  @override
  void _restoreInputs(Map<String, Object?> from) {
    if (from['world'] case final List<Object?> world when world.length == 16) {
      for (var i = 0; i < 16; i++) {
        if (world[i] case final num v) modelToScene.storage[i] = v.toDouble();
      }
    }
    _pending = 0.0;
    _started = false;
    if (from['tails'] case final List<Object?> tails
        when tails.length == _tails.length) {
      for (var i = 0; i < tails.length; i++) {
        _tails[i] = (tails[i] as num?)?.toDouble() ?? 0.0;
      }
      _started = true;
    }
  }

  @override
  void apply(AnimationPose pose) {
    if (!_checked) _check(pose);
    final dt = _pending;
    _pending = 0.0;
    final toWorld = modelToScene;
    _fromWorld.copyInverse(toWorld);
    final seed = !_started;
    _started = true;
    for (var i = 0; i < joints.length - 1; i++) {
      final spring = joints[i];
      final head = spring.joint;
      final at = toWorld.transform3(
        pose.modelMatrixOf(head, _world).getTranslation(),
      );
      // Where the graph has the bone's end: what it is pulled back to.
      final had = toWorld.transform3(
        pose.modelMatrixOf(joints[i + 1].joint, _world).getTranslation(),
      )..sub(at);
      final length = had.length;
      if (length < 1e-9) continue;
      final o = i * 6;
      if (seed) {
        for (var k = 0; k < 3; k++) {
          _tails[o + k] = _tails[o + 3 + k] = at[k] + had[k];
        }
      }
      if (dt > 0.0) {
        final now = Vector3(_tails[o], _tails[o + 1], _tails[o + 2]);
        final before = Vector3(_tails[o + 3], _tails[o + 4], _tails[o + 5]);
        final next = now.clone()
          ..addScaled(now - before, 1.0 - spring.drag)
          ..addScaled(had, spring.stiffness * dt / length)
          ..addScaled(spring.gravityDir, spring.gravityPower * dt);
        _keepLength(next, at, length);
        // Out of the colliders and back to the bone's length, a few times:
        // the length alone can pull an end pushed out of a ball back in.
        for (var round = 0; round < _collisionRounds; round++) {
          var pushed = false;
          for (final collider in colliders) {
            pushed |= _pushOut(collider, pose, next, spring.hitRadius);
          }
          if (!pushed) break;
          _keepLength(next, at, length);
        }
        for (var k = 0; k < 3; k++) {
          _tails[o + 3 + k] = now[k];
          _tails[o + k] = next[k];
        }
      }
      if (weight <= 0.0) continue;
      final wanted = _fromWorld.rotate3(
        Vector3(_tails[o], _tails[o + 1], _tails[o + 2])..sub(at),
      );
      final from = _fromWorld.rotate3(had);
      if (wanted.length2 < 1e-18 || from.length2 < 1e-18) continue;
      final graphHad = _rotation(pose, head);
      _turnJointWorld(
        pose,
        head,
        _fromTo(from..normalize(), wanted..normalize()),
        _world,
      );
      if (weight < 1.0) {
        _setRotation(
          pose,
          head,
          _slerp(graphHad, _rotation(pose, head), weight),
        );
      }
    }
  }

  /// Each joint the child of the one before it, and every joint in the
  /// skeleton: a chain that skips a joint would turn one it does not move.
  void _check(AnimationPose pose) {
    for (var i = 0; i < joints.length; i++) {
      final joint = joints[i].joint;
      if (joint < 0 || joint >= pose.nodeCount) {
        throw ArgumentError(
          'Spring joint $joint is not in a skeleton of ${pose.nodeCount}.',
        );
      }
      if (i > 0 && pose.parents[joint] != joints[i - 1].joint) {
        throw ArgumentError(
          'Spring joint $joint is not the child of ${joints[i - 1].joint}: a '
          'chain runs parent to child.',
        );
      }
    }
    for (final collider in colliders) {
      if (collider.joint < -1 || collider.joint >= pose.nodeCount) {
        throw ArgumentError(
          'A spring collider on joint ${collider.joint}, not in a skeleton '
          'of ${pose.nodeCount}.',
        );
      }
    }
    _checked = true;
  }

  /// [end] moved out of [collider] by [hitRadius] more than its own radius;
  /// whether it had to be.
  bool _pushOut(
    SpringCollider collider,
    AnimationPose pose,
    Vector3 end,
    double hitRadius,
  ) {
    final frame = _frame..setFrom(modelToScene);
    if (collider.joint >= 0) {
      frame.multiply(pose.modelMatrixOf(collider.joint, _world));
    }
    final a = frame.transform3(collider.offset.clone());
    final centre = switch (collider.tail) {
      null => a,
      final Vector3 tail => _closestOnSegment(
        a,
        frame.transform3(tail.clone()),
        end,
      ),
    };
    final away = end - centre;
    final reach = collider.radius + hitRadius;
    final distance = away.length;
    if (distance >= reach || distance < 1e-12) return false;
    end.setFrom(centre..addScaled(away, reach / distance));
    return true;
  }
}

/// How many times an end is pushed out of the colliders and put back at
/// its bone's length in one step: enough to settle an end wedged between a
/// ball and its own joint, few enough to cost nothing on a free one, which
/// takes one.
const int _collisionRounds = 8;

/// [end] put back at [length] from [from], along the way it lies.
void _keepLength(Vector3 end, Vector3 from, double length) {
  final along = end - from;
  final d = along.length;
  if (d < 1e-12) return;
  end
    ..setFrom(from)
    ..addScaled(along, length / d);
}

/// The point of the segment [a]–[b] nearest [p].
Vector3 _closestOnSegment(Vector3 a, Vector3 b, Vector3 p) {
  final ab = b - a;
  final l2 = ab.length2;
  if (l2 < 1e-18) return a;
  final t = ((p - a).dot(ab) / l2).clamp(0.0, 1.0);
  return a..addScaled(ab, t);
}

/// The shortest turn taking unit [a] to unit [b], by square roots alone: a
/// spring runs in a game's step, and a step must turn the same on every
/// machine.
Quaternion _fromTo(Vector3 a, Vector3 b) {
  final w = 1.0 + a.dot(b);
  if (w < 1e-9) {
    // Opposite: half a turn about any axis square to [a].
    final axis = a.cross(
      a.x.abs() < 0.9 ? Vector3(1.0, 0.0, 0.0) : Vector3(0.0, 1.0, 0.0),
    )..normalize();
    return Quaternion(axis.x, axis.y, axis.z, 0.0);
  }
  final axis = a.cross(b);
  return Quaternion(axis.x, axis.y, axis.z, w)..normalize();
}

/// Turns [joint] in [pose] by [delta] in the pose's space, through its
/// parent's frame; [scratch] holds the world matrices on the way.
void _turnJointWorld(
  AnimationPose pose,
  int joint,
  Quaternion delta,
  Matrix4 scratch,
) {
  final newWorld = (delta * _rotationOf(pose.modelMatrixOf(joint, scratch)))
    ..normalize();
  final parent = pose.parents[joint];
  _setRotation(
    pose,
    joint,
    parent < 0
        ? newWorld
        : (_rotationOf(pose.modelMatrixOf(parent, scratch)).conjugated() *
                newWorld
            ..normalize()),
  );
}
