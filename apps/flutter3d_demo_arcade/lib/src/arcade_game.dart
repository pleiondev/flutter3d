/// The `FlameGame` Meteor Yard is played through, and the components that
/// wire its five bridges to real `flutter3d_sim`/`flutter3d_physics` objects.
library;

import 'dart:convert' show base64Encode;
import 'dart:math' as math;

import 'package:flame/components.dart' hide Snapshot;
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show Color, EdgeInsets, KeyEventResult, Paint;
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show Portable;
import 'package:flutter3d_game/flutter3d_game.dart'
    show ActionMap, Bindings, GameEffect, GameQualityTable, InputSource;
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'bot_brain.dart';
import 'meteors.dart';

part 'crafts.dart';
part 'drawbridges.dart';
part 'levels.dart';
part 'staging.dart';

/// Half the yard's width and depth, and how the boundary wall colliders and
/// the ground mesh both agree on the same numbers without a second constant
/// drifting from the first.
const double arenaHalfWidth = 13.0;

/// Half the yard's depth, along the screen's up and down, in metres: the
/// walls stand this far either side of the middle, and the ship starts two
/// metres in from the bottom one.
const double arenaHalfDepth = 9.0;

/// How high above the ground the camera sits — its own [BridgePlane], distinct
/// from the ground plane every prop and body sits on. See [ArcadeGame.cameraPlane].
const double cameraHeight = 20.0;

/// How many metres of the yard the orthographic camera shows top to bottom:
/// the whole of its 18-metre depth and a margin.
const double viewHeight = 22.0;

/// What every frame of the yard is drawn with: SMAA 1x on the finished
/// picture (`P1`).
///
/// **Seen from straight above, every edge here is a long straight one** —
/// the walls, the crates, the ship's hull — and the ones that run nearly
/// along a row or a column of pixels are the shallow staircases SMAA is
/// built for: it rebuilds the line behind each step from where its run ends,
/// where FXAA guesses from a few neighbours. On the finished picture rather
/// than left to multisampling, which a frame gives up whenever a pass reads
/// its surface buffer (`FrameResult.antiAliasing.msaaDeclined` says when),
/// so the edges are smooth whatever else the frame draws.
const RenderSettings arcadeRenderSettings = RenderSettings(
  antiAlias: AntiAliasSettings(enabled: true, method: EdgeSmoothing.smaa),
);

/// The player's preset as the yard draws it: the standard rows and no
/// effect of the engine's, none of which the yard draws, so auto steps the
/// picture down on the first frames too slow for it rather than first
/// giving up effects that cost the yard nothing.
final GameQualityTable arcadeQualityTable = GameQualityTable(
  rows: GameQualityTable.standard.rows,
  effects: const <GameEffect>[],
);

/// The arcade's world: no gravity, as the yard is seen from straight above
/// and the ship and the bots fly over it. Everything in the yard — the
/// ship's body, the bots, the meteors' sparks — reads this one.
final WorldProperties arcadeWorld = WorldProperties(gravity: Vector3.zero());

/// The dynamics the run's backend gives [world] — see `usePhysics` — in
/// [world]'s own gravity, [arcadeWorld]'s none. On the core the bots are
/// walked through the yard it mirrors as well.
RigidDynamics arcadeDynamics(CollisionWorld world) =>
    usePhysics().dynamics(DynamicsRequest(world));

/// A ship over a floating meteor yard, and the bots patrolling it.
///
/// **One [FlameGame], five bridges, one shared [CollisionWorld].** The ship
/// is a [FlameRigidBody] moved by [Dynamics]; the bots are
/// [ActorComponent]s moved by [ActorSystem]; both kinds of collider live in
/// the same [ArcadeGame.collisionWorld], so a [CollisionBridge] on the
/// ship's collider sees a bot as an ordinary solid body without either
/// side knowing the other's component type.
///
/// **Why a bot is not also a [FlameRigidBody].** One physical collider
/// cannot be both a [CharacterController]'s and a [RigidBody]'s — the two
/// classes each register their own with [CollisionWorld.add] and neither
/// reads the other's state. Since the ECS bridge is the one that has to
/// genuinely drive a bot's movement (through [ActorSystem.step], not a
/// hand-written animation), a bot is a [CharacterController]-bodied
/// [Actor], full stop. It still meets the ship's [Dynamics] pass as an
/// ordinary kinematic obstacle, because [Dynamics.step] tests a body against
/// *everything* in [ArcadeGame.collisionWorld] it does not itself own — the
/// same "against the level" contact a crate or a wall gets.
///
/// **Why a bot never falls.** Its world ([arcadeWorld]) has no gravity and it
/// floats far enough above the ground plane that [CharacterController]'s own
/// ground probe never reaches it, so [CharacterController.isGrounded] stays
/// false forever and nothing ever sets its vertical velocity. A flying
/// enemy in a game built on a walking controller is exactly this: a body
/// that is airborne on purpose, for good.
final class ArcadeGame extends TransparentFlameGame
    with KeyboardEvents, HasFixedStep {
  /// A game on the first level with nothing in the yard yet: the world, the
  /// dynamics, the actor system and the WASD and arrow bindings exist, and
  /// [ArcadeGameStaging.spawnWorld] puts the ship and the bots in it, and
  /// the drawbridges when [withDrawbridges] is set.
  ArcadeGame({this.withDrawbridges = false})
    : collisionWorld = CollisionWorld(properties: arcadeWorld),
      inputState = InputState(),
      bindings = Bindings(<InputSource, GameAction>{
        InputSource.key(LogicalKeyboardKey.arrowUp.keyId):
            GameAction.moveForward,
        InputSource.key(LogicalKeyboardKey.keyW.keyId): GameAction.moveForward,
        InputSource.key(LogicalKeyboardKey.arrowDown.keyId):
            GameAction.moveBack,
        InputSource.key(LogicalKeyboardKey.keyS.keyId): GameAction.moveBack,
        InputSource.key(LogicalKeyboardKey.arrowLeft.keyId):
            GameAction.moveLeft,
        InputSource.key(LogicalKeyboardKey.keyA.keyId): GameAction.moveLeft,
        InputSource.key(LogicalKeyboardKey.arrowRight.keyId):
            GameAction.moveRight,
        InputSource.key(LogicalKeyboardKey.keyD.keyId): GameAction.moveRight,
      }) {
    dynamics = arcadeDynamics(collisionWorld);
    actorSystem = ActorSystem(world: collisionWorld, random: GameRandom(7));
    inputBridge = FlameInputBridge(
      actions: ActionMap(actions: ActionSet.common, buttons: bindings),
      inputState: inputState,
    );
  }

  /// The simulation a recorded run of the yard names, so a build that plays
  /// the yard differently refuses the tape rather than replaying it wrong.
  static const SimulationVersion simulation = SimulationVersion(
    genre: 'arcade',
  );

  /// The simulation of a yard with drawbridges: its leaves are bodies the
  /// ship and the bots meet, so a run flown among them plays only among
  /// them.
  static const SimulationVersion drawbridgeSimulation = SimulationVersion(
    genre: 'arcade',
    genreVersion: 2,
  );

  /// Whether the yard has motorised drawbridges across the bots' lanes
  /// ([ArcadeGameDrawbridges]). Off by default, and only where the run's
  /// physics drives a hinge ([ArcadeGameDrawbridges.canRaise]).
  final bool withDrawbridges;

  /// The simulation this yard's runs name: [simulation], or
  /// [drawbridgeSimulation] with [withDrawbridges].
  SimulationVersion get simulationVersion =>
      withDrawbridges ? drawbridgeSimulation : simulation;

  /// The drawbridges in the yard, once [ArcadeGameStaging.spawnWorld] has
  /// built them; none without [withDrawbridges].
  final List<Drawbridge> drawbridges = <Drawbridge>[];

  /// Seconds the drawbridges' timetable has run.
  double _bridgeClock = 0.0;

  /// The loop over [inputState], the state the ship and the bots read.
  ///
  /// **The input a step reads is the loop's**, so the loop's recorders tape
  /// what the yard was flown with and a playback writes into what the yard
  /// reads. Over an input state of its own, as the mixin makes it by
  /// default, a recorded run held nothing but silence.
  @override
  EngineLoop createEngineLoop() => EngineLoop(
    input: inputState,
    timing: const WorldTiming(),
    catchUp: const CatchUp.announce(),
  );

  /// Everything a step of the yard decides, as a value: the level and its
  /// tally, the ship, the bots still flying, and the meteors' world whole.
  /// What a recorded run's checkpoints are digests of, and its start.
  Snapshot runState() {
    final shower = meteors;
    List<double> vector(Vector3 v) => <double>[v.x, v.y, v.z];
    return Snapshot(<String, Object?>{
      'level': levelIndex,
      'hits': hits,
      'rammed': rammed,
      'elapsed': elapsed,
      'nextLevelIn': _nextLevelIn,
      if (spawned) ...<String, Object?>{
        'ship': <String, Object?>{
          'at': vector(_shipBody.position),
          'velocity': vector(_shipBody.velocity),
          'flashing': ship.isFlashing,
        },
        'bots': <Object?>[
          for (final bot in bots)
            if (bot.actor.body case final body?) vector(body.position),
        ],
      },
      if (shower != null) 'meteors': base64Encode(shower.world.snapshot()),
      if (drawbridges.isNotEmpty)
        'drawbridges': <String, Object?>{
          'clock': _bridgeClock,
          'leaves': <Object?>[
            for (final bridge in drawbridges)
              <double>[
                ...vector(bridge.leaf.position),
                ...bridge.leaf.orientation.storage,
              ],
          ],
        },
    });
  }

  /// The core's world, let go with the game rather than whenever the
  /// collector gets to it.
  @override
  void onRemove() {
    if (dynamics case final NativeDynamics native) native.dispose();
    meteors?.dispose();
    super.onRemove();
  }

  /// Metres per second the ship flies at full stick deflection.
  static const double shipSpeed = 5.5;

  /// Where the ship starts every level: the bottom of the yard, flying up.
  /// A fresh vector every read, so nobody moving a copy moves the start.
  static Vector3 get shipStart => Vector3(0.0, 1.2, arenaHalfDepth - 2.0);

  /// Seconds between clearing a level and the next one starting.
  static const double levelPause = 2.0;

  /// A contact is a ram when the ship is flying at least this fast...
  static const double ramSpeed = 1.0;

  /// ...and the bot lies within 60 degrees of where it is flying.
  static const double ramCosine = 0.5;

  /// Whether a contact with a bot at [toBot] from the ship, while the
  /// ship flies along [heading], is the ship ramming it rather than the
  /// bot running into the ship.
  static bool isRam(Vector3 heading, Vector3 toBot) {
    final flat = Vector3(toBot.x, 0.0, toBot.z);
    return heading.length >= ramSpeed &&
        flat.length2 > 1e-9 &&
        heading.normalized().dot(flat.normalized()) >= ramCosine;
  }

  /// The 2D↔3D axis mapping every ground-level body shares.
  static final BridgePlane groundPlane = BridgePlane.ground();

  /// The mapping the camera alone uses — same axes, a different height, so
  /// the camera can sit above the yard instead of on it. See
  /// [CameraSyncController]'s own doc for why a camera is not an
  /// [Object3dComponent].
  static final BridgePlane cameraPlane = BridgePlane.ground(
    height: cameraHeight,
  );

  /// Every collider the player's or a bot's body owns, one world for both
  /// bridges — see this class's own doc comment.
  final CollisionWorld collisionWorld;

  /// What moves the ship's body: the run's physics backend over
  /// [collisionWorld], in [arcadeWorld]'s zero gravity. Let go in [onRemove]
  /// when it is the native core.
  late final RigidDynamics dynamics;

  /// What steps the bots: every [BotBrain] decides once a step under it, in
  /// [collisionWorld], with the ship as its focus. Seeded, so a run's bots
  /// make the same choices every time.
  late final ActorSystem actorSystem;

  /// What every input device — here, just [inputBridge] — writes into, and
  /// what the ship's own movement reads.
  final InputState inputState;

  /// Which key flies the ship which way: W and the up arrow forward, S and the
  /// down arrow back, A and D and the side arrows sideways.
  final Bindings bindings;

  /// Where Flame's key events go to become [inputState]: [bindings] read
  /// through the common action set.
  late final FlameInputBridge inputBridge;

  /// Bridged onto the ship's collider once [spawnWorld] builds it, so a
  /// contact with a bot reaches [_onShipHitBot].
  late final ShipComponent ship;
  late final RigidBody _shipBody;

  /// A trigger a little larger than the ship, kept on it every step, that
  /// the collision bridge listens on instead of the ship's own collider.
  ///
  /// **The ship's own collider never reports a bot.** Both are solid: the
  /// ship's [Dynamics] pass stops it at a bot's surface, and a bot's
  /// [CharacterController] sweep stops the bot at the ship's, never
  /// inside. The world reports overlaps, and two solids that only ever
  /// touch never overlap, so a hunter could chase the ship down and sit on
  /// it without a hit. A trigger is not solid, so neither solver stops at
  /// it, and a bot within a few centimetres of the hull overlaps it.
  late final Collider shipSensor;

  /// Every collider this game knows a Flame component for, so a contact's
  /// other side can be handed over: a wall has no entry and is silently not
  /// reported, exactly as [CollisionBridge]'s own doc says a bridge with
  /// nothing to hand over should behave.
  final ColliderRegistry _colliderComponents = ColliderRegistry();

  /// Meteors coming down on the yard, from when [ArcadeGameStaging.rainMeteors]
  /// starts them: stones that burst where their shadows grow and set the
  /// yard alight. Null before then, and in a test that never calls it.
  MeteorShower? meteors;

  /// The bots still in play. Shrinks as the ship rams them.
  final List<ActorComponent> bots = <ActorComponent>[];

  /// Seconds flown, over every level of the run.
  double elapsed = 0.0;

  /// Hits the ship has taken on this level.
  int hits = 0;

  /// Bots the ship has rammed, over the whole run.
  int rammed = 0;

  /// Which of [arcadeLevels] is being played.
  int levelIndex = 0;

  /// The level being played: its bots, their speed and behaviour, and the
  /// hits the ship may take.
  ArcadeLevel get level => arcadeLevels[levelIndex];

  /// Hits the ship can take on this level before it is lost.
  int get maxHits => level.maxHits;

  /// Where the ship is flying this step, on the ground plane. Its length is
  /// the ship's speed. What a ram is judged by, and what a dodging bot
  /// watches.
  final Vector3 shipHeading = Vector3.zero();

  /// Whether [ArcadeGameStaging.spawnWorld] has run. Before it the bot
  /// list is empty because nothing is in the yard yet, not because the ship
  /// cleared it.
  bool spawned = false;

  /// The ship has taken [maxHits] hits and the level is lost; the world stops
  /// stepping until a retry.
  bool get gameOver => hits >= maxHits;

  /// This level's bots are all down and the ship survived it.
  bool get levelCleared => spawned && bots.isEmpty && !gameOver;

  /// The last level is cleared: the run is won.
  bool get cleared => levelCleared && levelIndex == arcadeLevels.length - 1;

  bool _stoppedStepping = false;
  bool _retryRequested = false;
  double _nextLevelIn = levelPause;

  /// Set by [ArcadeGameStaging.spawnWorld], in `staging.dart` — this class's
  /// one place that assembles a run.
  late final Component _actorStepper;
  late final Component _physicsStepper;

  /// What a level's bots are uploaded to and added to, kept from
  /// [ArcadeGameStaging.spawnWorld] for every level after the first.
  late final GraphicsDevice _device;
  late final Scene _scene;

  /// The craft models by role, and every visual node waiting for or wearing
  /// one, so a bot made before its model loaded is dressed when it does.
  late final ModelWardrobe<CraftRole> wardrobe;

  /// Bots the ship has rammed this step, waiting for [_drainHits] to
  /// remove them — see that method's own doc comment for why this cannot
  /// happen right here.
  final List<ActorComponent> _pendingRemovals = <ActorComponent>[];

  /// A contact between the ship and [bot], relayed from the physics world.
  ///
  /// **A ram downs the bot; anything else hits the ship.** The ship has to
  /// be flying at the bot, by [isRam], for the bot to go. A bot that
  /// runs into a ship standing still, or flying past it, strikes the ship
  /// and keeps going. The ship blinks after a hit and cannot be hit again
  /// while it does, or one bot brushing past would take several hits in
  /// a row.
  void _onShipHitBot(ActorComponent bot) {
    if (gameOver || !bots.contains(bot)) return;
    final body = bot.actor.body;
    if (body == null) return;
    if (isRam(shipHeading, body.position - shipSensor.position)) {
      bots.remove(bot);
      rammed++;
      _pendingRemovals.add(bot);
      return;
    }
    if (ship.isFlashing) return;
    hits++;
    ship.flash();
  }

  /// Asks for the level just lost to be played again, from the next frame.
  void retry() => _retryRequested = true;

  /// The on-screen stick, on a device with a touch screen and no keys.
  ///
  /// **Flame's own [JoystickComponent], reaching the ship through the same
  /// [InputState] the keys do.** Flame's layer is on top and gets the
  /// touches, so the stick is an ordinary Flame component in its viewport;
  /// each frame its deflection is written with [InputState.setStickAxis],
  /// the call a gamepad's stick goes through, and [InputState.moveAxis]
  /// adds it to whatever keys are held. The ship, the ram rule and the
  /// dodging bots read that one axis and never learn where it came from.
  JoystickComponent? joystick;

  /// Puts [joystick] in the bottom-left corner of the viewport.
  void addJoystick() {
    final stick = JoystickComponent(
      knob: CircleComponent(
        radius: 28.0,
        paint: Paint()..color = const Color(0xCCFFFFFF),
      ),
      background: CircleComponent(
        radius: 72.0,
        paint: Paint()..color = const Color(0x44FFFFFF),
      ),
      margin: const EdgeInsets.only(left: 48.0, bottom: 64.0),
    );
    joystick = stick;
    camera.viewport.add(stick);
  }

  /// Clears the yard of bots and starts [index] of [arcadeLevels]: the
  /// ship back at [shipStart], no hits, this level's bots in their lanes.
  ///
  /// Called from [fixedUpdate], at the top of a step, for the reason
  /// [_drainHits] gives.
  void startLevel(int index) {
    for (final bot in <ActorComponent>[...bots, ..._pendingRemovals]) {
      _removeBot(bot);
    }
    bots.clear();
    _pendingRemovals.clear();
    levelIndex = index;
    hits = 0;
    _nextLevelIn = levelPause;
    _shipBody.collider.position.setFrom(shipStart);
    _shipBody.velocity.setZero();
    shipHeading.setZero();
    if (_stoppedStepping) {
      _stoppedStepping = false;
      add(_actorStepper);
      add(_physicsStepper);
    }
    _spawnBots(_device, _scene);
  }

  void _removeBot(ActorComponent bot) {
    final body = bot.actor.body;
    // At once rather than when the bot leaves the tree, which is a frame
    // later: nothing should be told it touched a bot already gone.
    if (body != null) _colliderComponents.remove(body.collider);
    wardrobe.forget(bot.visual);
    actorSystem.remove(bot.actor);
    bot.removeFromParent();
  }

  /// Actually removes every bot [_onShipHitBot] queued last step, and
  /// stops the world once the run is over — called from [fixedUpdate], at
  /// the top of the next step, before the actors and the bodies step.
  ///
  /// **Why none of this can happen from inside the collision callback
  /// itself.** [_onShipHitBot] is called *from inside*
  /// [CollisionWorld.update]'s own overlap dispatch — itself called from
  /// inside [PhysicsStepComponent.fixedUpdate]. Calling [ActorSystem.remove]
  /// there would call [CollisionWorld.remove] while the world is
  /// mid-iteration over the very list that lives in — the class of bug
  /// [CollisionWorld.removeLater]'s own doc describes for a pickup that
  /// collects itself. Draining the queue at the top of the next step, where
  /// nothing is iterating the world, keeps that out, and does it on the
  /// step rather than the frame: a bot rammed in the first step of a frame
  /// of three was stepped twice more when the queue waited for the frame.
  /// A component's removal is Flame's to carry out at the frame; until then
  /// the game's steps pass a component on its way out by.
  void _drainHits() {
    _pendingRemovals
      ..forEach(_removeBot)
      ..clear();

    if (gameOver && !_stoppedStepping) {
      _stoppedStepping = true;
      _actorStepper.removeFromParent();
      _physicsStepper.removeFromParent();
    }
  }

  /// Once a frame: the stick read for the frame's steps, the steps
  /// themselves ([HasFixedStep]), then the crafts turned to face the way
  /// they fly. Everything that decides anything is in [fixedUpdate].
  @override
  void update(double dt) {
    // The stick's deflection, screen-down as positive, into the forward-up
    // convention of the axis the keys feed. Before the steps, which read it.
    final stick = joystick;
    if (stick != null) {
      inputState.setStickAxis(stick.relativeDelta.x, -stick.relativeDelta.y);
    }
    super.update(dt);
    _turnCrafts();
    _showDrawbridges();
  }

  /// One step of the yard, of [step] seconds: the rams of the last step
  /// taken out, a retry or the next level started, the ship flown, the
  /// meteors moved and the hits they make counted.
  ///
  /// **In the steps, not the frame.** This was Flame's `update`, given the
  /// frame's time: the meteors' world stepped by whatever the frame took,
  /// the pause before the next level counted down by it, and the steppers
  /// counting steps of their own against it. Now one clock, the game's
  /// loop, cuts the time, and the yard plays the same at any frame rate.
  @override
  void fixedUpdate(double step) {
    _drainHits();
    if (_retryRequested) {
      _retryRequested = false;
      if (gameOver) startLevel(levelIndex);
    }
    if (levelCleared && !cleared) {
      _nextLevelIn -= step;
      if (_nextLevelIn <= 0.0) startLevel(levelIndex + 1);
    }
    if (!gameOver && !levelCleared) {
      final axis = inputState.moveAxis;
      if (axis.x != 0.0 || axis.y != 0.0) _shipBody.wake();
      // Forward is up the screen, and the camera looks down with its top
      // towards -Z, so forward is -Z: `axis.y * shipSpeed` along +Z flew
      // the ship down the screen on W.
      shipHeading.setValues(axis.x * shipSpeed, 0.0, -axis.y * shipSpeed);
      _shipBody.velocity.setFrom(shipHeading);
      _driveDrawbridges(step);
      elapsed += step;
      final shower = meteors;
      if (shower != null) {
        shower.step(step);
        // A stone landing on the ship, or a fire under it, is a hit.
        if (shower.hurts(_shipBody.position) && !ship.isFlashing) {
          hits++;
          ship.flash();
        }
      }
    } else {
      shipHeading.setZero();
      _shipBody.velocity.setZero();
    }
  }

  @override
  KeyEventResult onKeyEvent(
    KeyEvent event,
    Set<LogicalKeyboardKey> keysPressed,
  ) {
    if (event is KeyDownEvent &&
        gameOver &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space)) {
      retry();
      return KeyEventResult.handled;
    }
    return inputBridge.onGameKeyEvent(event, keysPressed);
  }
}

/// The player's ship: a [FlameRigidBody] that blinks for half a second
/// after a contact, proving the physics bridge's [CollisionBridge] actually
/// reached Flame rather than only flutter3d's own [CollisionListener].
///
/// The blink is counted down in the game's steps, since whether the ship can
/// be hit again depends on it, and only shown in its frames.
final class ShipComponent extends FlameRigidBody with FixedStepUpdate {
  /// The ship for [body], drawn as [node] in [scene] and mapped onto Flame's
  /// plane by [plane].
  ShipComponent({
    required super.body,
    required super.node,
    required super.scene,
    required super.plane,
  });

  static const double _flashDuration = 0.5;
  static const double _blinkRate = 14.0;

  double _flashRemaining = 0.0;

  /// Starts the half-second blink after a hit, during which [isFlashing] is
  /// true and the ship cannot be hit again.
  void flash() => _flashRemaining = _flashDuration;

  /// Still blinking from the last hit, and so not to be hit again yet.
  bool get isFlashing => _flashRemaining > 0.0;

  @override
  void fixedUpdate(double step) {
    if (_flashRemaining > 0.0) {
      _flashRemaining = (_flashRemaining - step).clamp(0.0, _flashDuration);
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    node.isVisible =
        _flashRemaining <= 0.0 || (_flashRemaining * _blinkRate).floor().isEven;
  }
}
