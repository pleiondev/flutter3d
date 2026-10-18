import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import 'actions.dart';
import 'blocks.dart';
import 'events.dart';
import 'purse.dart';
import 'runner_tuning.dart';
import 'spring.dart';
import 'surfaces.dart';
import 'water.dart';

/// The platformer's world: the standard one, falling at [Runner.runGravity].
///
/// **Set where the game stages a run** ([stagePlatformer]), with the level's
/// own laid over it (`Level.worldOver`), so the runner, the crates, the
/// chasers' jump arcs and every spark fall by one gravity. A test that stands
/// a runner in a world of its own makes the world with this.
final WorldProperties platformerWorld = WorldProperties(
  gravity: Vector3(0.0, -Runner.runGravity, 0.0),
);

/// The player: a body that runs, jumps twice, dashes, and carries a purse.
///
/// ## It owns its jump, and the controller does not mind
///
/// [CharacterController] has a jump — with coyote time and a buffer — and this
/// never calls it. Not because the controller's is wrong, but because its
/// policy is one jump from the ground and a platformer's is two with a
/// variable height, and a policy is exactly the kind of thing a genre should be
/// allowed to hold.
///
/// **What made that possible without touching `flutter3d_physics`** is worth
/// writing down, because it was the open question when this package started:
/// `velocity` is public, gravity leaves a positive `velocity.y` alone (its
/// stick-to-the-floor bias only applies while falling), and the ground probe
/// treats anything moving up as airborne. So setting `velocity.y` from out here
/// behaves exactly like the controller's own jump, and the controller needed no
/// hook, no callback and no subclass.
///
/// **It has since cost exactly one line, which is the honest version of that
/// claim.** `MovementSettings.floorSnapLength` keeps a grounded body's feet on
/// the floor they had, and a grounded body whose `velocity.y` somebody else
/// wrote looks precisely like one walking off a stair edge. So every place in
/// here that throws the runner upward also calls
/// `CharacterController.suppressFloorSnap` — still no hook and no subclass,
/// but no longer *nothing*: writing a public field is not by itself a way to
/// state an intention.
final class Runner
    with KeyHolder, Damageable, Rider, Gatherer, KeyTaker, Launchable {
  /// A runner driving [body], which is pointed back here and given the
  /// one-way platform rule.
  ///
  /// [gravity] defaults to the body's world's; [health] to 100 hit points
  /// and [purse] to an empty one.
  Runner({
    required this.body,
    Health? health,
    Purse? purse,
    this.settings = const RunnerSettings(),
    this.surfaces = const Surfaces.plain(),
    double? gravity,
  }) : gravity = gravity ?? body.world.properties.gravityMagnitude,
       health = health ?? Health(100.0),
       purse = purse ?? Purse() {
    body.collider.userData = this;
    // What this body counts as solid is a policy, and a platformer's policy is
    // that some platforms are floors from above and nothing at all from below.
    // The engine holds the mechanism and this holds the opinion.
    // One-way platforms, said to the body as a rule it keeps on either
    // backend: floors from above, passed through from below and the side,
    // nothing while dropping. [_countsAsSolid] asks the same of the runner's
    // own probes. The two backends part on one case — a jump that does not
    // clear the platform: the core lets the body fall back through, the
    // reference pushes it up out of the overlap onto the top.
    body.fromAboveLayers = PlatformerLayers.oneWay;
    _standing = body.shape;
    _crouching = CollisionBox(
      Vector3(
        body.shape.boundsHalfExtents.x,
        settings.crouchHeight,
        body.shape.boundsHalfExtents.z,
      ),
    );
    _ground = body.settings = _inWorld(body.settings);
    _land();
  }

  /// The gravity the platformer's world falls by when its level does not
  /// say, m/s²: 2.4 g — [platformerWorld]'s.
  ///
  /// **A design choice, not the Earth's**, and the world's rather than the
  /// legs': a jump in this genre is meant to be short and snappy, and at
  /// [standardGravity] a jump of [MovementSettings.jumpSpeed]'s 8 m/s hangs
  /// for 1.6 s, and at this for two-thirds of one. It is the value
  /// `MovementSettings` defaulted to, so a run that names no gravity is the
  /// run it was — and now the crates beside the runner fall by it too.
  static const double runGravity = 24.0;

  /// How hard the run's world pulls the runner down, m/s² — the world's
  /// (`CollisionWorld.properties`) when it was made: [platformerWorld]'s
  /// [runGravity] laid under the level's own (`Level.worldOver`), unless a
  /// caller handed one over.
  ///
  /// **The world's, and the runner only reads it.** Every set of movement
  /// numbers the runner hands its body — the ground's, a surface's, a
  /// crouch's — is given this gravity, so ice in a low-gravity level is low
  /// gravity ice rather than a floor that quietly puts the Earth back. The
  /// soles' grip ([RunnerSettings.grip]) is μ times this, and a wading runner
  /// is held up by a share of it.
  final double gravity;

  /// [moving] under this run's [gravity]: itself when it already falls by it
  /// — its own number, or the world's when it has none — so the tuning a
  /// body is handed keeps its identity and a run in its own world is bit for
  /// bit the run it was.
  MovementSettings _inWorld(MovementSettings moving) =>
      (moving.gravity ?? body.world.properties.gravityMagnitude) == gravity
      ? moving
      : moving.copyWith(gravity: gravity);

  /// The character controller the runner moves through the world; its
  /// collider's `userData` is this runner.
  final CharacterController body;

  /// The jump, dash, wall and crouch numbers this runner plays by.
  final RunnerSettings settings;

  /// What the floors of this game are made of, and what each does.
  ///
  /// Read every step from whatever the feet are on. A game that names no
  /// surfaces gets `MovementSettings` unchanged and pays one map lookup.
  final Surfaces surfaces;

  /// The runner's hit points, which hazards and enemies take from.
  final Health health;

  @override
  final Purse purse;

  @override
  /// The keys this runner is carrying.
  ///
  /// A locked `Door` and a keyed `Exit` ask the body in front of them what it
  /// holds, and until this line existed a platformer's answer was "nothing" —
  /// so every keyed door in the engine was unopenable in this genre and nobody
  /// had noticed, because no level had tried one.
  final KeyRing keyRing = KeyRing();

  @override
  Set<String> get keys => keyRing.keys;

  /// Which way it is facing, in radians. Follows movement rather than the
  /// camera: nobody in a third-person game steers with their shoulders.
  double yaw = 0.0;

  double _coyote = 0.0;
  double _buffer = 0.0;

  /// How long a one-way platform stays passable after asking to drop through.
  double _dropping = 0.0;

  /// How much of a slide is left, in seconds. Zero when merely crouched.
  double _sliding = 0.0;

  /// Whether the body is currently the short shape.
  bool _crouched = false;

  /// Whether the player has let go of crouch and is waiting for headroom.
  bool _wantsToStand = false;

  /// Whether a ground pound is on its way down.
  bool _pounding = false;

  /// The two shapes this body is ever in, built once in the constructor.
  ///
  /// **Not `late`**, and that is not a style preference: a late `_standing =
  /// body.shape` is read the first time somebody stands up, which is *after*
  /// the first crouch, so it captured the crouched shape and standing up became
  /// a resize to the size it already was. The runner crouched once and stayed
  /// crouched for the rest of the level.
  late final CollisionShape _standing;
  late final CollisionShape _crouching;

  /// Whether the runner is crouched — walking short, or sliding.
  bool get isCrouching => _crouched;

  /// Half the body's height when it is standing, in metres.
  ///
  /// For whatever draws the runner. The body's *current* half height is on the
  /// controller and changes with the crouch; this is the one it came back to,
  /// and a picture that wants to squash by the right amount needs both. Reading
  /// it off `body` is not enough — by the time anything is drawn the shape may
  /// already be the short one.
  double get standingHalfHeight => switch (_standing) {
    CollisionBox(:final Vector3 halfExtents) => halfExtents.y,
    CollisionCapsule(:final double halfHeight, :final double radius) =>
      halfHeight + radius,
    CollisionSphere(:final double radius) => radius,
    // A runner shaped like a ramp is not a thing, and neither is one shaped
    // like a hillside; those, and a shape of a game's own, stand as tall as
    // their bounds.
    _ => _standing.boundsHalfExtents.y,
  };

  /// Whether the runner is sliding, which is a crouch with speed in it.
  bool get isSliding => _sliding > 0.0;

  /// Whether a ground pound is in the air on its way down.
  bool get isPounding => _pounding;

  /// The bus this body publishes what it did onto, or null for a caller that
  /// does not listen.
  ///
  /// Set by whoever owns the step — [PlatformerSimulation.publishTo] hands
  /// down its own bus — so that a landing and the block it broke arrive one
  /// after the other rather than as two flags on two objects with nothing
  /// saying which came first.
  EventRegistry? events;

  /// How hard this game is being. One axis is read — what the runner is hurt
  /// by; the others describe things this genre does not have a number for.
  Difficulty difficulty = Difficulty.normal;

  /// Whether this step's landing ended a ground pound.
  ///
  /// **Wiring, not a report.** [PlatformerSimulation] reads it later in the
  /// same step to shatter the block underfoot, which is why it survived the
  /// removal of the nine flags beside it. What the *game* gets is
  /// [Landed.pounded], carried by the event and impossible to read a step
  /// late.
  bool poundedThisStep = false;

  /// What the runner is climbing, or null.
  Climbable? get climbing => _climbing;
  Climbable? _climbing;
  double _climbCooldown = 0.0;

  /// How fast the runner was falling when it last landed, in metres a second.
  double landingSpeed = 0.0;

  bool _wasGrounded = false;

  /// The numbers for ordinary ground, kept so a surface can be left again.
  late MovementSettings _ground;

  // [settings]' times in seconds, read once: a setting is a `Duration`, and
  // the step counts its timers down in `double` seconds by `dt`.
  late final double _coyoteSeconds = _seconds(settings.coyote);
  late final double _wallCoyoteSeconds = _seconds(settings.wallCoyote);
  late final double _jumpBufferSeconds = _seconds(settings.jumpBuffer);
  late final double _glideAfterSeconds = _seconds(settings.glideAfter);
  late final double _dropThroughSeconds = _seconds(settings.dropThrough);
  late final double _slideSeconds = _seconds(settings.slide);
  late final double _dashCooldownSeconds = _seconds(settings.dashCooldown);

  /// What the feet were on last step, so the tuning is looked up when it
  /// changes rather than on every one of the sixty.
  /// The surface name of the floor underfoot, or null on unnamed ground.
  ///
  /// For whatever wants to make a noise about it: a footstep on ice is not a
  /// footstep on moss, and the level already says which is which on the brush.
  /// The movement numbers are applied from this in `_readSurface`; this is the
  /// same answer, offered rather than kept.
  String? get standingOn => _standingOn;
  String? _standingOn;
  double _wallCoyote = 0.0;
  final Vector3 _wallAway = Vector3.zero();
  bool _onWall = false;
  int _airJumpsLeft = 0;
  double _dashCooldown = 0.0;

  /// Whether the runner is against a wall in the air, sliding down it.
  bool get isOnWall => _onWall;

  /// Which way the wall pushes, when there is one. Zero otherwise.
  Vector3 get wallAway => _wallAway.clone();

  /// Whether the body is standing on something, as its last step found.
  bool get isGrounded => body.isGrounded;

  /// How much of the dash is still to cool down, in seconds.
  double get dashCooldownSeconds => _dashCooldown;

  /// How many jumps are left before the feet touch down again, a count;
  /// refilled to [RunnerSettings.airJumps] on landing.
  int get airJumpsLeft => _airJumpsLeft;

  /// Where the body is, in world metres; a copy.
  Vector3 get position => body.position.clone();

  @override
  Collider? get carriedBy => body.groundBody;

  @override
  /// Hurts the runner, scaled by how hard the game is being.
  ///
  /// **The one door damage reaches the runner through**, which is why the
  /// setting is applied here: a hazard, an enemy stood against, a fall — every
  /// source arrives at this method, so a source added later is scaled without
  /// anybody remembering to.
  @override
  bool applyDamage(Damage damage) =>
      health.damage(damage.amount * difficulty.damageTaken);

  static final List<Vector3> _sides = <Vector3>[
    Vector3(1.0, 0.0, 0.0),
    Vector3(-1.0, 0.0, 0.0),
    Vector3(0.0, 0.0, 1.0),
    Vector3(0.0, 0.0, -1.0),
  ];

  final Vector3 _wish = Vector3.zero();
  final Vector3 _probe = Vector3.zero();
  final Vector3 _mantleAt = Vector3.zero();
  final SweepHit _hit = SweepHit();
  final List<Collider> _clearance = <Collider>[];

  /// What this runner is trying to walk into, for pushing things.
  ///
  /// **Not `body.velocity`, and the difference is the whole reason this
  /// exists.** A character controller slides: when it is stopped by something,
  /// the component of its velocity going into that something is projected away
  /// to zero. So a runner pressed against a crate reports no motion towards it
  /// at all, and a push driven by velocity pushes with nothing — only a glancing
  /// blow, which happens to keep some sideways speed, would ever move anything.
  ///
  /// Intent survives being blocked. This is the direction asked for, at the
  /// speed asked for, and it is zero when the runner is airborne, because
  /// shoving a crate while falling past it is not a thing a platformer does.
  ///
  /// In metres per second, live: the runner refreshes it every step.
  final Vector3 shove = Vector3.zero();

  /// One simulation step.
  ///
  /// [cameraYaw] is where the camera is looking, because in a third-person game
  /// "forward" means away from the camera. The simulation holds no camera — see
  /// the game layer's README on why — so the number arrives as an argument, and
  /// a headless test passes zero and gets world axes.
  void step(double dt, InputState input, {double cameraYaw = 0.0}) {
    _jumpHeld = input.held(GameAction.jump);
    _lifted = lift;
    lift = 0.0;

    _climbCooldown = math.max(0.0, _climbCooldown - dt);
    if (_readClimb(input)) {
      _climb(dt, input);
      return;
    }

    _readWish(input, cameraYaw);
    _readSurface();
    _probeWall(dt);
    _tickTimers(dt, input);
    _crouchAndSlide(dt, input);
    _tryMantle();
    _tryJump();
    _cutJumpShort(input);
    _glide(dt, input);
    _swim(dt, input);
    _tryDash(input);
    _slideDownWall();

    final sprinting = input.held(GameAction.sprint);
    // Read before the step, because the step is where a landing turns downward
    // speed into zero and the number is gone.
    final falling = math.max(0.0, -body.velocity.y);
    final pushing = _pushBefore(dt, sprinting);
    body
      ..dropThrough = _dropping > 0.0
      ..step(dt, wishDirection: _wish, sprint: sprinting);
    _measureRamp(dt, pushing);
    _readLanding(falling);
    _face(dt);

    final asked =
        (sprinting ? body.settings.sprintSpeed : body.settings.walkSpeed) *
        _slopeScale();
    if (body.isGrounded) {
      shove
        ..setFrom(_wish)
        ..scale(asked);
    } else {
      shove.setZero();
    }
    _bleedOffDash(dt, asked);
  }

  /// How much the ground's tilt helps or hinders the way the runner is going.
  ///
  /// One on the flat, above one running downhill, below one running up. The
  /// horizontal part of the floor's normal points straight downhill and its
  /// length is the sine of the tilt, so the whole answer is one dot product:
  /// level ground contributes nothing, a sideways traverse contributes
  /// nothing, and the steepest walkable ramp contributes the most.
  ///
  /// Read after the body's step, because that is where the normal was
  /// measured — before it, this would be scaling by the floor the runner just
  /// left.
  double _slopeScale() {
    if (!body.isGrounded || settings.slopeSpeed <= 0.0) return 1.0;
    final normal = body.groundNormal;
    final along = _wish.x * normal.x + _wish.z * normal.z;
    return math.max(0.15, 1.0 + settings.slopeSpeed * along);
  }

  /// Whether a contact counts, which for this genre is a question about
  /// one-way platforms and nothing else.
  ///
  /// Three answers, and each is a rule a player can feel:
  ///
  ///  * anything that is not a one-way platform is solid, always;
  ///  * a one-way platform is nothing at all while dropping through it;
  ///  * otherwise it is solid only as a *floor* — a contact whose normal points
  ///    up, met while not rising. Jumping up through it, and running into its
  ///    side in mid-air, both find nothing.
  ///
  /// The third clause is why this is a predicate and not a mask. With a mask
  /// the sides of a one-way platform stay solid, and a player sprinting past
  /// one stops dead on an invisible lip at chest height.
  bool _countsAsSolid(SweptContact contact) {
    final other = contact.other;
    final normal = contact.normal;
    if (other.layer & PlatformerLayers.oneWay == 0) return true;
    if (_dropping > 0.0) return false;
    return normal.y > 0.5 && body.velocity.y <= 0.0;
  }

  /// Reads what the feet are on and hands the body that surface's numbers.
  ///
  /// The lookup is skipped while the name has not changed, which is almost
  /// always: a runner crosses one floor for seconds at a time.
  void _readSurface() {
    final name = surfaceUnder(body.ground);
    if (name == _standingOn) return;
    _standingOn = name;
    _surfaceTuning = name == null
        ? _ground
        : _inWorld(surfaces.tuningFor(name));
    body.settings = _surfaceTuning;
  }

  /// What the floor alone says, before crouching has its word.
  late MovementSettings _surfaceTuning = body.settings;

  void _readWish(InputState input, double cameraYaw) {
    final axis = input.dualAxis(DualAxisAction.move);
    final turn = Portable.sinCos(cameraYaw);
    final sin = turn.sin;
    final cos = turn.cos;

    // Forward is where the camera looks: `F = (sin, 0, cos)`.
    //
    // Right is the screen's right, which is `cross(F, up)` and therefore
    // `(-cos, 0, sin)` — **not** `(cos, 0, -sin)`, which is what this said
    // until somebody played it and reported that A and D were the wrong way
    // round. The test that was supposed to cover this only ever held forward,
    // so it agreed with both signs; `strafing goes to the camera's right` is
    // the one that does not.
    _wish.setValues(
      axis.y * sin - axis.x * cos,
      0.0,
      axis.y * cos + axis.x * sin,
    );
  }

  /// Takes hold of a ladder or a rope, and reports whether the runner is on
  /// one.
  ///
  /// An overlap query rather than a listener on the volume, because the answer
  /// has to be true *while* inside rather than on the step of entering: a
  /// climber halfway up a ladder never enters it again.
  bool _readClimb(InputState input) {
    if (_climbCooldown > 0.0) {
      _climbing = null;
      return false;
    }

    _clearance.clear();
    body.world.overlap(
      body.shape,
      body.position,
      _clearance,
      mask: CollisionLayers.trigger,
    );
    Climbable? found;
    for (final other in _clearance) {
      final data = other.userData;
      if (data is Climbable) {
        found = data;
        break;
      }
    }

    if (found == null) {
      _climbing = null;
      return false;
    }
    if (_climbing == null) {
      events?.publish(const Grabbed());
    }
    _climbing = found;
    return true;
  }

  /// One step of being on a ladder or a rope.
  ///
  /// Gravity, wall probing, dashing and the rest are all skipped: a climber is
  /// somewhere else in the state machine, and the step returns before any of
  /// them. What is left is up, down, and the two ways off.
  ///
  /// The horizontal position is *written from the volume's*, which is the whole
  /// of how a rope carries its passenger: the volume swings, the climber is
  /// wherever it is, and a jump off leaves with the speed it had.
  void _climb(double dt, InputState input) {
    final rope = _climbing!;
    final axis = input.dualAxis(DualAxisAction.move);

    if (input.pressed(GameAction.jump)) {
      _letGo();
      body.velocity
        ..x = rope.swingVelocity
        ..y = settings.jumpSpeed
        ..z = 0.0;
      // The same rule as everywhere else in here: the genre wrote the upward
      // speed, so the genre says the ground was left on purpose. It matters
      // here because a climber holds a ladder without the controller ever
      // stepping, so what the body last recorded may well be the floor it
      // grabbed the ladder from.
      body.suppressFloorSnap();
      _airJumpsLeft = settings.airJumps;
      events?.publish(const Jumped());
      _ownRise = true;
      return;
    }
    if (input.pressed(PlatformerActions.dropThrough)) {
      _letGo();
      return;
    }

    final at = rope.origin;
    final climbed = body.position.y + axis.y * rope.climbSpeed * dt;
    final ceiling = rope.top + body.shape.boundsHalfExtents.y;

    body.velocity.setZero();
    body.position.setValues(at.x, math.min(climbed, ceiling), at.z);
    // The controller syncs its collider inside `step`, and this step never
    // called it.
    body.collider.position.setFrom(body.position);
    body.collider.refreshBounds();

    // Over the top: step off onto whatever the ladder was leaning against.
    if (climbed >= ceiling) {
      _letGo();
      _land();
    }
  }

  void _letGo() {
    _climbing = null;
    _climbCooldown = 0.3;
  }

  /// Crouching, sliding, standing back up, and the pound that shares the key.
  ///
  /// One button, and which verb it means is decided by where the runner is and
  /// how fast: in the air it is a ground pound, on a one-way platform it is a
  /// drop through, at speed it is a slide, and otherwise it is a crouch. A
  /// platformer that spends three keys on those four is a platformer with three
  /// keys spare and nothing to bind to them.
  void _crouchAndSlide(double dt, InputState input) {
    final held = input.held(PlatformerActions.dropThrough);
    _sliding = math.max(0.0, _sliding - dt);

    if (input.pressed(PlatformerActions.dropThrough) && !body.isGrounded) {
      _startPound();
      return;
    }

    // The same press already went into a one-way platform: do not also crouch
    // on the way through it.
    if (held && body.isGrounded && !_crouched && _dropping <= 0.0) {
      final speed = math.sqrt(
        body.velocity.x * body.velocity.x + body.velocity.z * body.velocity.z,
      );
      if (body.tryResize(_crouching)) {
        _crouched = true;
        _wantsToStand = false;
        // Fast enough to be worth a slide, or it is a crouch that happened to
        // be moving. The threshold is a walk, so a sprint always slides and a
        // shuffle never does.
        if (speed > body.settings.walkSpeed * 0.8) {
          _sliding = _slideSeconds;
          events?.publish(const Slid());
          _shoveInto(settings.slideSpeed);
        }
      }
    }

    if (!held && _crouched) _wantsToStand = true;

    if (_wantsToStand && body.tryResize(_standing)) {
      _crouched = false;
      _wantsToStand = false;
      _sliding = 0.0;
    }

    _applyCrouchTuning();
  }

  /// Sets the velocity to [speed] along the way the runner is facing.
  void _shoveInto(double speed) {
    final along = _wish.length2 > 1e-6 ? _wish.normalized() : _facingVector();
    body.velocity
      ..x = along.x * speed
      ..z = along.z * speed;
  }

  Vector3 _facingVector() {
    final turn = Portable.sinCos(yaw);
    return Vector3(turn.sin, 0.0, turn.cos);
  }

  /// A crouched runner is a slow one, and a sliding one keeps what it has.
  ///
  /// Derived from whatever the floor said rather than replacing it, which is
  /// what `MovementSettings.copyWith` is for: ice one is crouching on is still
  /// ice.
  void _applyCrouchTuning() {
    final floor = _surfaceTuning;
    if (!_crouched) {
      body.settings = _gripped(floor);
      return;
    }
    body.settings = _gripped(
      floor.copyWith(
        walkSpeed: settings.crouchSpeed,
        sprintSpeed: settings.crouchSpeed,
        // A slide keeps its speed; a crouch-walk does not slither.
        groundFriction: _sliding > 0.0
            ? settings.slideFriction
            : floor.groundFriction,
        groundAcceleration: _sliding > 0.0
            ? floor.groundAcceleration * 0.2
            : floor.groundAcceleration,
      ),
    );
  }

  /// [moving] with its ground acceleration held to what the soles can push
  /// against the floor: Coulomb's μ N over the runner's mass, N the weight
  /// less what the water bears, so μ g (1 − [lift]). See
  /// [RunnerSettings.grip].
  ///
  /// Kept from step to step while neither the numbers nor the lift change,
  /// which on a level floor is every step.
  ///
  /// **Plus what the ramp took back last step.** The controller climbs a
  /// ramp by sliding the step's motion along it, and the slide strips the
  /// speed going into the ramp — its own downward press against the floor
  /// with it — off the speed along the ground: on the 14° ramp of the
  /// slope tests a quarter of a metre a second each step, 14 m/s², which
  /// under the controller's 70 m/s² nobody noticed and against a grip of 16
  /// left a runner crawling up at 0.35 m/s. What a slope costs a runner is
  /// [RunnerSettings.slopeSpeed]'s to say, so the grip is the legs' push
  /// along the ground and what the ramp's geometry stripped is given back:
  /// measured, rather than worked out from either backend's sliding, and
  /// never past the controller's own acceleration.
  MovementSettings _gripped(MovementSettings moving) {
    if (settings.grip <= 0.0) return moving;
    final most =
        settings.grip * gravity * (1.0 - _lifted.clamp(0.0, 1.0)) + _rampLoss;
    if (moving.groundAcceleration <= most) return moving;
    final kept = _grippedTuning;
    if (kept != null && identical(_grippedFrom, moving) && _grippedAt == most) {
      return kept;
    }
    _grippedFrom = moving;
    _grippedAt = most;
    return _grippedTuning = moving.copyWith(groundAcceleration: most);
  }

  MovementSettings? _grippedFrom, _grippedTuning;
  double _grippedAt = 0.0;

  /// What the ramp underfoot stripped off the speed along the ground last
  /// step, m/s², for [_gripped] to give back. Nought off a ramp.
  double _rampLoss = 0.0;

  /// The speed along the wish the controller is about to reach on a ramp,
  /// for [_measureRamp] to compare with what it reached: null when there is
  /// nothing to measure — off the ground, on the level, asking for nothing,
  /// or already as fast as asked, where the controller's own clamp is what
  /// takes speed off.
  double? _pushBefore(double dt, bool sprinting) {
    final wish = math.sqrt(_wish.x * _wish.x + _wish.z * _wish.z);
    if (!body.isGrounded || wish < 1e-6) return null;
    if (body.groundNormal.y >= 1.0 - 1e-6) return null;
    final t = body.settings;
    final asked =
        (sprinting ? t.sprintSpeed : t.walkSpeed) * math.min(1.0, wish);
    final v = body.velocity;
    final along = (v.x * _wish.x + v.z * _wish.z) / wish;
    final reached = along + math.min(t.groundAcceleration * dt, asked - along);
    return reached < asked ? reached : null;
  }

  void _measureRamp(double dt, double? reached) {
    if (reached == null || !body.isGrounded || dt <= 0.0) {
      _rampLoss = 0.0;
      return;
    }
    final wish = math.sqrt(_wish.x * _wish.x + _wish.z * _wish.z);
    final v = body.velocity;
    final along = (v.x * _wish.x + v.z * _wish.z) / wish;
    _rampLoss = math.max(0.0, reached - along) / dt;
  }

  /// The share of the runner's weight something other than the floor bears
  /// this step, nought to one: the water about the legs, by Archimedes.
  ///
  /// **Written by whoever owns the water, before the step, and read once.**
  /// The runner does not know what a level's water is, as it does not know
  /// its pools ([inWater]); a game that puts water at the feet says how much
  /// of the weight it takes, and the step reads it into the grip and sets it
  /// back to nought, so a step nobody wrote it for is a step on dry ground.
  double lift = 0.0;

  /// [lift] as this step read it.
  double _lifted = 0.0;

  /// Drives the runner at the floor. The landing is read in [_land].
  void _startPound() {
    if (_pounding) return;
    _pounding = true;
    _sliding = 0.0;
    body.velocity
      ..x = 0.0
      ..z = 0.0
      ..y = -settings.poundSpeed;
  }

  /// The hop off something the runner has just landed on.
  ///
  /// Fixed, plus a bonus for holding the jump — the arrangement every
  /// platformer since the first one uses, and the reason is that both halves
  /// are needed: a fixed bounce is predictable enough to chain, and the held
  /// bonus is what makes chaining *worth* aiming for. A bounce scaled by how
  /// fast the runner was falling would reward height instead of timing.
  void bounce() {
    body.velocity.y = _jumpHeld
        ? settings.stompBounceHeld
        : settings.stompBounce;
    _ownRise = false;
    // Landing on a head is landing, so the body is usually *grounded* at this
    // moment and a floor snap would happily keep it there. Saying so is the
    // only way the controller can tell this apart from a stair edge.
    body.suppressFloorSnap();
    _airJumpsLeft = settings.airJumps;
    _coyote = 0.0;
    events?.publish(const Bounced());
  }

  /// Whether the jump button was down as of this step's input.
  bool _jumpHeld = false;

  /// Whether the rise the runner is in is one they asked for.
  ///
  /// **A held jump released mid-flight used to cut a spring in half.**
  /// `_cutJumpShort` fired on any upward speed, and a spring is documented as
  /// "a promise about height — the level author placed it to reach a particular
  /// ledge". Jump is held almost constantly in a platformer, so running onto a
  /// pad with it down and letting go in the air multiplied a 15 m/s throw by
  /// 0.45 and fell short of the ledge the level was built around. The held
  /// stomp bounce had it too.
  ///
  /// So the cut applies to a jump and to nothing else: set by every way of
  /// jumping, cleared by every way of being thrown.
  bool _ownRise = false;

  /// Asks to fall through the one-way platform underfoot.
  ///
  /// A window rather than a flag: the platform has to stay passable for long
  /// enough to get clear of it, and a single step is not — the body falls three
  /// centimetres in one and would land straight back on it.
  void dropThrough() {
    if (!body.isGrounded) return;
    final under = body.ground;
    if (under == null || under.layer & PlatformerLayers.oneWay == 0) return;
    _dropping = _dropThroughSeconds;
  }

  void _tickTimers(double dt, InputState input) {
    _dropping = math.max(0.0, _dropping - dt);
    if (input.pressed(PlatformerActions.dropThrough)) dropThrough();
    if (body.isGrounded) {
      _coyote = _coyoteSeconds;
      _airJumpsLeft = settings.airJumps;
    } else {
      _coyote = math.max(0.0, _coyote - dt);
    }

    _buffer = input.pressed(GameAction.jump)
        ? _jumpBufferSeconds
        : math.max(0.0, _buffer - dt);

    _dashCooldown = math.max(0.0, _dashCooldown - dt);
  }

  /// Four short sweeps, and the nearest vertical thing wins.
  ///
  /// Sideways rather than along the wish, because a runner who has stopped
  /// pressing into the wall is still on it — and a probe that follows the stick
  /// makes the wall vanish the moment the player centres it, which reads as the
  /// game dropping them.
  void _probeWall(double dt) {
    _onWall = false;
    if (body.isGrounded) {
      _wallCoyote = 0.0;
      _wallAway.setZero();
      return;
    }

    var best = double.infinity;
    for (final side in _sides) {
      _probe
        ..setFrom(side)
        ..scale(settings.wallProbe);
      // **Through the same filter the body moves by.** Without it this sweep
      // sees the side of a one-way platform as a wall — so a runner falling
      // past its edge slows to a wall slide and can jump off nothing. That is
      // the invisible lip `_countsAsSolid` was written to abolish, arrived at
      // from the other direction: the body obeyed the rule and the probe asking
      // about the body did not.
      if (!body.world.sweep(
        body.shape,
        body.position,
        _probe,
        _hit,
        ignore: body.collider,
        allow: _countsAsSolid,
      )) {
        continue;
      }
      // A floor or a ceiling is not a wall, however close it is.
      if (_hit.normal.y.abs() > 0.5) continue;
      if (_hit.fraction >= best) continue;
      best = _hit.fraction;
      _wallAway.setFrom(_hit.normal);
      _onWall = true;
    }

    if (_onWall) {
      _wallCoyote = _wallCoyoteSeconds;
    } else {
      _wallCoyote = math.max(0.0, _wallCoyote - dt);
      if (_wallCoyote <= 0.0) _wallAway.setZero();
    }
  }

  /// Caps the fall while a wall is being held.
  ///
  /// After the jump rather than before, so a wall jump leaves at its own speed
  /// and is not clamped on the step it happens.
  void _slideDownWall() {
    if (!_onWall || body.isGrounded) return;
    if (body.velocity.y < -settings.wallSlideSpeed) {
      body.velocity.y = -settings.wallSlideSpeed;
    }
  }

  /// Pulls the runner onto a ledge it is hanging under.
  ///
  /// Three questions, in the order that makes the cheap one first: is there a
  /// wall, is there a floor just past it at a height worth climbing, and is
  /// there room to stand there. Only the third needs the runner's whole shape,
  /// and skipping it is how a mantle puts somebody inside a ceiling.
  void _tryMantle() {
    if (body.isGrounded || !_onWall) return;
    if (body.velocity.y > 0.5) return;

    // Only if the player is reaching for it. Without this, walking off the end
    // of a platform grabs the edge you just left and pulls you back — the game
    // refusing to let you fall, which is not the same as being forgiving. The
    // test that walks into a pit is what noticed.
    if (_wish.x * -_wallAway.x + _wish.z * -_wallAway.z <= 0.1) return;

    final half = body.shape.boundsHalfExtents;
    final feet = body.position.y - half.y;

    // A point just beyond the wall, at the height a ledge would be.
    _mantleAt
      ..setFrom(body.position)
      ..x -= _wallAway.x * (half.x + settings.mantleReach)
      ..z -= _wallAway.z * (half.z + settings.mantleReach)
      ..y = feet + settings.mantleHigh + half.y;

    // Straight down from above the tallest ledge worth taking.
    //
    // **Deliberately not through `_countsAsSolid`**, unlike the wall probe
    // above. That filter answers "does this stop me moving", and part of its
    // answer is `velocity.y <= 0` — which is false at exactly the moment a
    // mantle happens, on the way up. This sweep asks a different question:
    // "is there a surface here I could stand on", and the top of a one-way
    // platform is one. Passing the movement filter would make every one-way
    // ledge unmantleable while rising, which is every time.
    _probe.setValues(0.0, -(settings.mantleHigh - settings.mantleLow), 0.0);
    if (!body.world.sweep(
      body.shape,
      _mantleAt,
      _probe,
      _hit,
      ignore: body.collider,
    )) {
      return;
    }
    if (_hit.normal.y < 0.5) return;

    _mantleAt.y += _probe.y * _hit.fraction;

    // Room to stand: the sweep above stopped *on* the surface, so anything
    // still overlapping there is a ceiling.
    _clearance.clear();
    body.world.overlap(
      body.shape,
      _mantleAt,
      _clearance,
      ignore: body.collider,
      includeTriggers: false,
    );
    if (_clearance.isNotEmpty) return;

    body
      ..teleport(_mantleAt)
      ..velocity.setZero();
    _land();
    events?.publish(const Mantled());
  }

  void _tryJump() {
    if (_buffer <= 0.0) return;

    if (body.isGrounded || _coyote > 0.0) {
      if (_sliding > 0.0) {
        // Out of a slide: low and long. The horizontal is *set* along the way
        // the runner is going, so a long jump aimed anywhere but forwards is a
        // long jump that goes forwards — which is what makes it a commitment
        // rather than a better jump.
        _shoveInto(settings.longJumpPush);
        body.velocity.y = settings.longJumpUp;
        _sliding = 0.0;
        events?.publish(const LongJumped());
      } else {
        body.velocity.y = settings.jumpSpeed;
      }
      // Every jump this genre owns is a departure the controller did not
      // decide, and its floor snap must not treat one as a stair edge. Both
      // branches, because a long jump leaves at six metres a second and is
      // just as much a jump.
      body.suppressFloorSnap();
      _coyote = 0.0;
    } else if (_wallCoyote > 0.0 && _wallAway.length2 > 1e-6) {
      // Up and away from the wall, and the horizontal is *set* rather than
      // added: a runner who was moving into the wall would otherwise leave with
      // almost nothing sideways and slide straight back onto it.
      body.velocity
        ..x = _wallAway.x * settings.wallJumpPush
        ..y = settings.wallJumpUp
        ..z = _wallAway.z * settings.wallJumpPush;
      // Said for the same reason as the branch above, and honestly it
      // can change nothing: this branch is only reachable while airborne —
      // `body.isGrounded || _coyote > 0.0` is tested first — and a body that
      // is already airborne is never snapped. It is here so that "the genre
      // wrote velocity.y to leave the ground" has one spelling rather than
      // three sites and an exception.
      body.suppressFloorSnap();
      _wallCoyote = 0.0;
      _onWall = false;
      // The air jump comes back. Two walls facing each other are meant to be
      // climbable; one wall and a spare jump is the same move twice.
      _airJumpsLeft = settings.airJumps;
      _buffer = 0.0;
      events?.publish(const Jumped());
      _ownRise = true;
      events?.publish(const WallJumped());
      return;
    } else if (_airJumpsLeft > 0) {
      // The second jump replaces downward speed rather than adding to it, or a
      // jump taken late in a fall does almost nothing and reads as a bug.
      body.velocity.y = settings.airJumpSpeed;
      _airJumpsLeft -= 1;
    } else {
      return;
    }

    _buffer = 0.0;
    events?.publish(const Jumped());
    _ownRise = true;
  }

  void _cutJumpShort(InputState input) {
    if (!input.released(GameAction.jump)) return;
    if (body.velocity.y <= 0.0) return;
    // Only a rise the player asked for — see [_ownRise]. Cutting a spring is
    // cutting the level's own arithmetic.
    if (!_ownRise) return;
    body.velocity.y *= settings.jumpCut;
  }

  void _tryDash(InputState input) {
    if (!input.pressed(PlatformerActions.dash)) return;
    if (_dashCooldown > 0.0) return;

    // Where it is facing when standing still, where it is asking to go
    // otherwise. A dash that refuses to happen because the stick is centred is
    // a dash that feels broken at exactly the moment it is needed.
    var x = _wish.x;
    var z = _wish.z;
    if (x == 0.0 && z == 0.0) {
      final turn = Portable.sinCos(yaw);
      x = turn.sin;
      z = turn.cos;
    }
    final length = math.sqrt(x * x + z * z);
    if (length == 0.0) return;

    body.velocity
      ..x = x / length * settings.dashSpeed
      ..z = z / length * settings.dashSpeed
      // A flat dash, so an air dash buys distance rather than height and the
      // ground friction is what ends it.
      ..y = 0.0;
    // The other way out of a pound, and it used to leave the flag up: the
    // landing at the end of the dash was then reported as a pound the player
    // did not make. Zeroing the downward speed already ends it in every sense
    // but the one the rest of this file reads.
    _pounding = false;
    _dashCooldown = _dashCooldownSeconds;
    events?.publish(const Dashed());
  }

  /// Slows a fall to a drift while the jump button is held.
  ///
  /// **Falling only.** Gliding while rising would fight [_cutJumpShort], which
  /// reads the same button on the way up and means the opposite by it.
  ///
  /// A ceiling on the speed rather than a force, because a force has to be
  /// balanced against gravity and a ceiling cannot be got wrong: the runner
  /// falls at whatever it was falling at, up to this, and a spring or a pound
  /// that has already made it faster is left alone until it slows to the
  /// limit on its own.
  void _glide(double dt, InputState input) {
    if (settings.glideFall <= 0.0) return;
    if (body.isGrounded) {
      _airborneFor = 0.0;
      _gliding = false;
      return;
    }

    _airborneFor += dt;
    final wants =
        input.held(GameAction.jump) &&
        body.velocity.y < 0.0 &&
        _airborneFor >= _glideAfterSeconds;
    _gliding = wants;
    if (!wants) return;

    if (body.velocity.y < -settings.glideFall) {
      body.velocity.y = -settings.glideFall;
    }
  }

  /// Replaces the fall with buoyancy while the runner is under water.
  ///
  /// **Set by the simulation, not found here.** The runner does not know what
  /// a level is and cannot go looking for pools; what it knows is whether it
  /// is in one, which the step tells it before this runs.
  void _swim(double dt, InputState input) {
    final water = inWater;
    // On dry land the glide is left as the glide step set it.
    if (water == null) return;

    // Gliding and swimming are the same button meaning two things, and being
    // in water wins: a runner underwater is not falling.
    _gliding = false;

    final settings = water.settings;
    final velocity = body.velocity;

    if (input.held(GameAction.jump)) {
      velocity.y = settings.riseSpeed;
    } else {
      // Buoyancy fights gravity rather than replacing it, so a runner who does
      // nothing sinks slowly instead of hanging still — floating by itself
      // reads as a bug the first time somebody wants to reach the bottom.
      velocity.y = math.max(
        -settings.sinkSpeed,
        velocity.y + settings.buoyancyRatio * gravity * dt,
      );
    }

    // Horizontal drag, which is what makes water feel like water: the
    // controller has already accelerated this step, and this takes some of it
    // back rather than capping it, so a runner entering fast slows down over a
    // moment instead of stopping at the surface.
    final slow = math.max(0.0, 1.0 - settings.drag * dt);
    velocity
      ..x *= slow
      ..z *= slow;
  }

  /// The water the runner is in, or null on dry land.
  ///
  /// Written by the step that owns this runner; see `PlatformerSimulation`.
  Water? inWater;

  /// Whether the runner is gliding right now, for a game drawing wings.
  bool get isGliding => _gliding;
  bool _gliding = false;

  /// How long since the feet last left the ground.
  double _airborneFor = 0.0;

  /// Brings speed above walking pace back down after a dash.
  ///
  /// Only downwards, and only above what was asked for, so it cannot fight the
  /// controller's own acceleration or slow a runner a spring has launched — a
  /// pad that throws you across a gap must not be quietly cancelled by this.
  void _bleedOffDash(double dt, double asked) {
    if (!body.isGrounded) return;
    // A slide is its own speed, exactly as a dash is: this is the thing that
    // hauls anything faster than a walk back down to walking pace, and running
    // it on a slide clamps eleven metres a second to a crouch's two and a half
    // in a handful of steps. The slide then travelled about as far as standing
    // still, which is what the test caught.
    if (_sliding > 0.0) return;
    final v = body.velocity;
    final speed = math.sqrt(v.x * v.x + v.z * v.z);
    if (speed <= asked || speed < 1e-4) return;
    final slowed = math.max(asked, speed - settings.dashDrag * dt);
    final scale = slowed / speed;
    v
      ..x *= scale
      ..z *= scale;
  }

  void _face(double dt) {
    if (_wish.x == 0.0 && _wish.z == 0.0) return;
    yaw = turnedTowards(
      yaw,
      Portable.atan2(_wish.x, _wish.z),
      settings.turnRate * dt,
    );
  }

  /// Thrown by a spring.
  ///
  /// The jump budget comes back and the buffer is cleared: a launch is a fresh
  /// start in the air, and a jump the player pressed a moment before landing on
  /// the pad must not fire at the top of the throw.
  @override
  void launch(double speed) {
    body.velocity.y = speed;
    _ownRise = false;
    // A pad is walked over, so the feet are on the floor under it when this
    // fires: without this line a body with a floor snap set would be entitled
    // to keep that floor, and a launch that meets anything overhead — a
    // ceiling, a ledge, a shaft — is put straight back on the pad, which fires
    // again, for ever.
    body.suppressFloorSnap();
    _buffer = 0.0;
    _coyote = 0.0;
    _airJumpsLeft = settings.airJumps;
  }

  /// Puts it back with its feet on [feet], upright, still and unhurt.
  ///
  /// **Feet, not the body's middle**, and the difference is a bug that took a
  /// player about four seconds to find. A level document says where a spawn or
  /// a checkpoint is the way a person would point at the floor; a body is a box
  /// about its centre. Teleporting the centre to the authored point buries the
  /// runner half a body deep in the floor, from where it slides, falls, dies
  /// and comes back to the same place — a death loop with no way out of it.
  void reviveAt(Vector3 feet) {
    body
      ..teleport(
        Vector3(feet.x, feet.y + body.shape.boundsHalfExtents.y, feet.z),
      )
      ..velocity.setZero();
    health.restore(<String, Object?>{'current': health.maximum, 'armour': 0.0});
    _buffer = 0.0;
    _dashCooldown = 0.0;
    // **A pound ends when the runner is out of it, and dying is out of it.**
    // This was cleared only by landing, and dying mid-pound is the ordinary way
    // a pound kills you — into a hazard, or past the kill plane. So it survived
    // the respawn, and the first *ordinary* landing afterwards reported a
    // pound: the slam, the shake, and whatever `Breakable` was under the
    // checkpoint shattered by a landing nobody aimed.
    _pounding = false;
    _land();
  }

  /// Grants the jump budget as though the feet had just touched down.
  ///
  /// **Called at construction and after a revival, and it is not politeness.**
  /// [CharacterController.isGrounded] answers for the last step that ran, and
  /// after a spawn or a teleport no step has run yet — so it says *airborne*
  /// about a runner standing on a checkpoint. Without this, the first press
  /// after coming back is spent as a double jump, which is the kind of thing a
  /// player reports as "it ate my jump" and nobody can reproduce.
  ///
  /// Coyote time is the right shape for it: being placed somewhere counts as
  /// having just been on the ground, and it expires on its own if the placing
  /// was in mid-air.
  /// Notices the moment the feet touch down, and how hard.
  void _readLanding(double fallingAt) {
    poundedThisStep = false;
    final grounded = body.isGrounded;
    if (grounded && !_wasGrounded) {
      landingSpeed = fallingAt;
      poundedThisStep = _pounding;
      _pounding = false;
      // One event carrying both, rather than two flags a caller had to read
      // together and in the right order.
      events?.publish(Landed(pounded: poundedThisStep));
    }
    _wasGrounded = grounded;
  }

  void _land() {
    _coyote = _coyoteSeconds;
    _airJumpsLeft = settings.airJumps;
  }

  /// The body, health, purse, keys and facing, with the short-lived timers
  /// a step reads (coyote time, the jump buffer, air jumps, the dash
  /// cooldown, the wall's grace and push, the ramp's loss), as a document
  /// [restore] reads back.
  Map<String, Object?> save() => <String, Object?>{
    'body': body.save(),
    'health': health.save(),
    'purse': purse.save(),
    'keys': keyRing.save(),
    'yaw': yaw,
    // The four that are invisible for exactly one step and then wrong, the
    // same argument the controller's own save makes about its pair.
    'coyote': _coyote,
    'buffer': _buffer,
    'airJumps': _airJumpsLeft,
    'dashCooldown': _dashCooldown,
    'wallCoyote': _wallCoyote,
    'wallAway': <double>[_wallAway.x, _wallAway.y, _wallAway.z],
    // What the ramp took back last step, which this step's grip gives back.
    'rampLoss': _rampLoss,
  };

  /// Puts back what [save] wrote.
  ///
  /// A missing body, health or purse is left as it is; a missing number
  /// reads as nought.
  void restore(Map<String, Object?> from) {
    final saved = from['body'];
    if (saved is Map<String, Object?>) body.restore(saved);
    final vitality = from['health'];
    if (vitality is Map<String, Object?>) health.restore(vitality);
    final held = from['purse'];
    if (held is Map<String, Object?>) purse.restore(held);
    keyRing.restore(from['keys']);
    yaw = from.number('yaw');
    _coyote = from.number('coyote');
    _buffer = from.number('buffer');
    _airJumpsLeft = from.number('airJumps').round();
    _dashCooldown = from.number('dashCooldown');
    _wallCoyote = from.number('wallCoyote');
    from.vectorInto('wallAway', _wallAway);
    _rampLoss = from.number('rampLoss');
  }
}

/// [span] in seconds, as the step's timers count. Exact for any whole
/// number of microseconds, so `Duration(milliseconds: 120)` is the `0.12`
/// the timers were set from before the settings were `Duration`s.
double _seconds(Duration span) =>
    span.inMicroseconds / Duration.microsecondsPerSecond;
