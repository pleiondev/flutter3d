part of 'arcade_game.dart';

/// One drawbridge of the yard: a leaf on a hinge along the ground, raised
/// into a wall and lowered flat again by the hinge's motor.
///
/// **The motor moves it, nothing else.** The leaf is an ordinary body of
/// the run's dynamics, free to turn, hinged to a post that never moves; each
/// step [ArcadeGameDrawbridges] reads how far up the leaf stands and sets
/// the hinge's [JointMotor] to drive it towards where the timetable wants
/// it. A ship or a bot that meets the leaf pushes on a motor of
/// [ArcadeGameDrawbridges.motorTorque], not on a wall that moves by fiat.
final class Drawbridge {
  Drawbridge._({
    required this.hinge,
    required this.reach,
    required this.post,
    required this.leaf,
    required this.joint,
    required this.node,
    required this.offset,
  });

  /// The middle of the hinge line, at the leaf's own height off the ground.
  final Vector3 hinge;

  /// Which way the lowered leaf lies from its hinge: a unit vector along
  /// the ground.
  final Vector3 reach;

  /// What the leaf hangs from: a body that never moves.
  final RigidBody post;

  /// The leaf.
  final RigidBody leaf;

  /// The hinge between [post] and [leaf], whose motor raises the leaf.
  final JointHandle joint;

  /// The leaf as drawn, placed from [leaf] once a frame.
  final SceneNode node;

  /// Seconds this bridge's timetable runs ahead of the yard's clock, so the
  /// two do not rise together.
  final double offset;

  /// How far the leaf stands up from lying flat, in radians: nought lowered,
  /// a quarter turn raised.
  ///
  /// Read off where the leaf's middle is against its hinge, which is the
  /// leaf's own reach turned up by the angle: a number the step computed,
  /// and nothing that depends on how a turn is written down.
  double get angle {
    final at = leaf.position;
    final out = (at.x - hinge.x) * reach.x + (at.z - hinge.z) * reach.z;
    return Portable.atan2(at.y - hinge.y, out);
  }

  /// Whether the leaf stands high enough to stop what flies at it.
  bool get isRaised => angle > math.pi / 4.0;
}

/// The yard's drawbridges: where they stand, how they are built, and the
/// timetable their motors keep.
///
/// **Behind [ArcadeGame.withDrawbridges], under its own simulation.** A yard
/// with them steps differently from one without, so a run recorded in it
/// names [ArcadeGame.drawbridgeSimulation] and a yard without them refuses
/// it; the yard everyone has recorded until now is untouched.
extension ArcadeGameDrawbridges on ArcadeGame {
  /// Seconds a bridge stays down and then up: half of it each.
  static const double cycle = 8.0;

  /// Across the hinge, metres, and how far the leaf reaches from it.
  static const double leafWidth = 3.0;

  /// How far the leaf reaches from its hinge, in metres: how high it stands
  /// when raised.
  static const double leafReach = 2.6;

  /// How thick the leaf is, in metres.
  static const double leafThickness = 0.16;

  /// The most the motor turns the leaf by, in radians a second.
  static const double motorSpeed = 1.6;

  /// The most the motor pushes with, in newton metres: enough that a ship
  /// leaning on a raised leaf does not fold it down.
  static const double motorTorque = 4000.0;

  /// Whether the run's physics can drive a hinge with a motor: the core can,
  /// the reference has no joints at all.
  static bool get canRaise => switch (usePhysics()) {
    final JointPhysics joints => joints.motorTypes.contains(JointType.hinge),
    _ => false,
  };

  /// Builds the two drawbridges into the yard and [scene]: across the bots'
  /// lanes on the left near the top and on the right lower down.
  void _buildDrawbridges(GraphicsDevice device, Scene scene) {
    final backend = switch (usePhysics()) {
      final JointPhysics joints
          when joints.motorTypes.contains(JointType.hinge) =>
        joints,
      final other => throw UnsupportedError(
        'The drawbridges need a hinge with a motor, and ${other.name} '
        'drives none.',
      ),
    };
    final mesh = DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(leafReach, leafThickness, leafWidth)).build(),
    );
    final material = engine.RenderMaterial(
      name: 'drawbridge',
      lighting: LightingModel.pbr,
      baseColor: LinearColor.fromSrgb(0.62, 0.45, 0.24, 1.0),
      roughness: 0.8,
    );
    for (final (index, hinge, reach, offset)
        in <(int, Vector3, Vector3, double)>[
          (0, Vector3(-6.0, 0.0, -3.5), Vector3(-1.0, 0.0, 0.0), 0.0),
          (1, Vector3(6.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), cycle / 4.0),
        ]) {
      final height = leafThickness / 2.0 + 0.02;
      final anchor = Vector3(hinge.x, height, hinge.z);
      final post = dynamics.add(
        RigidBody(
          world: collisionWorld,
          shape: CollisionBox(Vector3.all(0.08)),
          position: anchor - reach * 0.2,
          mass: 10.0,
          kinematic: true,
        ),
      );
      final leaf = dynamics.add(
        RigidBody(
          world: collisionWorld,
          shape: CollisionBox(
            Vector3(leafReach / 2.0, leafThickness / 2.0, leafWidth / 2.0),
          ),
          position: anchor + reach * (leafReach / 2.0),
          mass: 30.0,
          canRotate: true,
        ),
      );
      final joint = backend.join(
        JointRequest(
          JointType.hinge,
          post,
          leaf,
          dynamics: dynamics,
          anchor: anchor,
          // Turned so a motor running forward lifts the leaf off the
          // ground, whichever way it lies.
          axis: reach.cross(Vector3(0.0, 1.0, 0.0)),
          motor: const JointMotor(speed: 0.0, maxForce: motorTorque),
        ),
      );
      final node = SceneNode(name: 'drawbridge $index')
        ..add(MeshNode(mesh, material, name: 'drawbridge $index leaf'));
      scene.add(node);
      drawbridges.add(
        Drawbridge._(
          hinge: anchor,
          reach: reach,
          post: post,
          leaf: leaf,
          joint: joint,
          node: node,
          offset: offset,
        ),
      );
    }
    _showDrawbridges();
  }

  /// Whether [bridge]'s timetable has it up at [clock] seconds.
  static bool wantsUp(Drawbridge bridge, double clock) =>
      ((clock + bridge.offset) % cycle) >= cycle / 2.0;

  /// One step of the bridges, of [step] seconds, before the bodies move:
  /// the clock on, and each motor set to drive its leaf towards where the
  /// timetable wants it, slowing as it gets there.
  void _driveDrawbridges(double step) {
    if (drawbridges.isEmpty) return;
    _bridgeClock += step;
    final joints = usePhysics() as JointPhysics;
    for (final bridge in drawbridges) {
      final target = wantsUp(bridge, _bridgeClock) ? math.pi / 2.0 : 0.0;
      final speed = ((target - bridge.angle) * 3.0).clamp(
        -motorSpeed,
        motorSpeed,
      );
      joints.setMotor(
        JointMotorChange(
          bridge.joint,
          JointMotor(speed: speed, maxForce: motorTorque),
          dynamics: dynamics,
        ),
      );
    }
    // A leaf rising under the ship would lift it off the bots' height,
    // where nothing could touch it again.
    if (_shipBody.position.y != ArcadeGame.shipStart.y) {
      _shipBody.collider.position.y = ArcadeGame.shipStart.y;
      _shipBody.velocity.y = 0.0;
    }
  }

  /// Places every leaf as drawn where its body is.
  void _showDrawbridges() {
    for (final bridge in drawbridges) {
      final at = bridge.leaf.position;
      bridge.node
        ..setPosition(at.x, at.y, at.z)
        ..setRotation(bridge.leaf.orientation);
    }
  }
}
