---
description: Fourteen steps from an empty project to a third-person platformer with double jump, dash, wall slides, ice and conveyors, springs, checkpoints, enemies and a follow camera.
---

# Tutorial: build a platformer

Fourteen steps. The engine underneath is the one the [shooter tutorial](/shooter/tutorial/) uses, and not one line of it changes; doing both tutorials is how you see that.

<div class="goal">
<ul>
<li>A third-person runner with a double jump, dash, wall slide, mantle, slide, long jump and ground pound</li>
<li>Ice, mud and conveyor floors; one-way platforms, springs, crumbling ledges and breakable blocks</li>
<li>Coins, checkpoints, hazards, a kill plane and patrolling enemies you can stomp</li>
<li>A follow camera that gets out of walls, kicks on landing and cuts on death</li>
<li>A rigged model whose clip, one of eight, is chosen by a pure function, and a box when there is no model at all</li>
</ul>
</div>

## Set the project up {.step}

```yaml
dependencies:
  flutter: { sdk: flutter }

  # The backend; why it is the one named line is covered in the quickstart.
  flutter3d_impeller:  ^1.0.0-rc.3
  flutter3d:           ^1.0.0-rc.3
  flutter3d_game:      ^1.0.0-rc.3
  flutter3d_game_platformer: ^1.0.0-rc.3
  flutter3d_app:       ^1.0.0-rc.3
  flutter3d_audio:     ^1.0.0-rc.3
  flutter3d_particles: ^1.0.0-rc.3
  vector_math: ^2.2.0
```

Note what is *not* there: `flutter3d_game_shooter`. A genre is a package, and this game inherits none of the other one's vocabulary.

<div class="warn">
<p>The versions come from <a href="https://pub.dev/publishers/pleion.dev/packages">pub.dev</a>. Every line is on the same set, the release candidate 1.0.0-rc.1, and the lines have to agree: <code>flutter3d_app</code> 1.0.0-rc.1 asks for <code>flutter3d</code> <code>'&gt;=1.0.0-rc.1 &lt;1.1.0'</code>, so one package left on 0.8.0 stops <code>pub get</code>. To work against a checkout instead, for engine changes of your own, swap each line for a <code>path:</code> into it. <a href="/first-project/">Your first project</a> covers the deployment-target trap that lives beside the pubspec.</p>
</div>

## Bind the two keys the genre adds {.step}

`GameAction` is not an enum, and this is the reason. A platformer needs actions the engine has never heard of, and it must be able to declare them without editing the engine.

```dart
import 'package:flutter/services.dart';

abstract final class MyActions {
  // The engine's table plus this game's own two.
}

static ActionMap _actions() {
  final map = DesktopInput.addDefaultsTo(ActionMap(actions: ActionSet.common));
  map.buttons
    ..bind(InputSource.key(LogicalKeyboardKey.controlLeft.keyId),
           PlatformerActions.dropThrough)
    ..bind(InputSource.key(LogicalKeyboardKey.keyC.keyId),
           PlatformerActions.dropThrough);
  return map;
}
```

The dash is already the pointer's. Drop-through is bound to control, which is where a player looks for crouch and is what it becomes when crouching exists.

<div class="why">
<p>Drop-through is its own action rather than "down plus jump", because <strong>in a third-person game with a free camera there is no down</strong>: the stick is read against the camera, and pushing it towards yourself means walking backwards.</p>
</div>

## Read the settings before opening the devices {.step}

```dart
// In main(), before runApp: the settings are read once, asynchronously.
final config = await SettingsFile(
  appName: 'ascent',
  defaultActions: _actions,
).read();

// In the screen, with that config: the player's map, or the game's own.
_devices = DesktopInput(state: _input, actions: config.actionsOr(_actions));
```

Settings first, devices second. The bindings a player saved are the ones the keyboard should be reading from the **first** key press, not from the first rebind.

<div class="note">
<p><code>SettingsFile</code> comes from <code>flutter3d_game</code>, so add that package to the pubspec like the rest. The catalogues used later on this page (<code>Sounds</code>, <code>Effects</code>, <code>RunnerClips</code>, <code>PlatformerLooks</code>) are exported by no package at all: they are the application's own definitions, and the demo's live in <code>apps/flutter3d_demo_platformer/lib/src/</code> as <code>sounds.dart</code>, <code>effects.dart</code>, <code>runner_clips.dart</code> and <code>looks.dart</code>. The blocks that use them are excerpts of that application.</p>
</div>

## Put the game in a view, and hand it each level's scene {.step}

```dart
final Scene _empty = Scene();   // drawn until the level arrives

Widget build(BuildContext context) => Flutter3dView(
  scene: _empty,
  camera: _camera,
  // The view's options come in four groups: the device, the view, the loop
  // and the plugins.
  loop: LoopSettings(input: _input),
  plugins: PluginSettings(
    plugins: <Flutter3dPlugin>[_platformer, _placedSounds, _placedBursts],
    registries: <PluginRegistry>[EntityKinds()],
  ),
  onKeyEvent: _devices.handleKeyEvent,
  onCreated: (Flutter3dEngine engine) {
    // One pool, one draw call, added once. Everything this game throws into
    // the air goes through it.
    engine.renderer.renderSteps.addContributor(
      ParticleContributor(_particles),
    );
    unawaited(_loadLevel(engine));
  },
  onBeforeFrame: (EngineFrame frame) => _pad.update(frame.seconds),
  onListenerMoved: (ListenerPose ears) => _ears.placeAt(
    ears.position,
    ears.forward,
    origin: ears.origin,
    up: ears.up,
  ),
);

Future<void> _loadLevel(Flutter3dEngine engine) async {
  final level = await stageLevel(engine.device);
  engine.scene = level.scene;           // drawn from the next frame
  _platformer.simulation = level.sim;   // stepped from the next step
}
```

The view opens the device, makes the renderer, runs the loop with the genre in it, and owns focus and the lifecycle; the game hangs its own work on the loop's phases. The renderer must build its frame targets before anything else has taken device memory, which is why the view draws an empty scene until the level is up; the failure mode behind that is in the [first-scene tutorial](/core/tutorial/#a-scene-that-is-never-null).

## Author a level with the genre's floors {.step}

```json
{
  "version": 1,
  "name": "Ascent",
  "fogColor": [0.05, 0.07, 0.12],
  "fogDensity": 0.004,
  "materials": {
    "moss":  { "roughness": 1.0, "albedo": "assets/textures/moss_albedo.png",
               "normal": "assets/textures/moss_normal.png",
               "orm": "assets/textures/moss_orm.png", "texelsPerMetre": 0.5 },
    "ice":   { "roughness": 1.0, "albedo": "assets/textures/ice_albedo.png",
               "normal": "assets/textures/ice_normal.png",
               "orm": "assets/textures/ice_orm.png", "texelsPerMetre": 0.4 }
  },
  "brushes": [
    {"at": [0, -0.5, -2.5],  "size": [120, 1, 55], "material": "moss"},
    {"at": [0, -0.5, 124.5], "size": [120, 1, 7],  "material": "ice",
     "surface": "ice"}
  ],
  "entities": [
    {"type": "player_spawn", "at": [0, 0, -20], "yaw": 0},
    {"type": "collectible",  "at": [4, 1, 8],   "what": "coin", "howMany": 1},
    {"type": "checkpoint",   "at": [0, 0, 40],  "order": 1},
    {"type": "spring",       "at": [12, 0.2, 52], "speed": 16.0},
    {"type": "oneway",       "at": [6, 4, 60],  "size": [4, 0.3, 4]},
    {"type": "conveyor",     "at": [0, 0.2, 70], "size": [8, 0.4, 4],
     "velocity": [0, 0, 4]},
    {"type": "crumbling",    "at": [10, 6, 84], "delay": 0.4, "gone": 2.5},
    {"type": "breakable",    "at": [0, 3, 96]},
    {"type": "hazard",       "at": [-8, 0.5, 30], "size": [6, 1, 6],
     "damagePerSecond": 40.0},
    {"type": "enemy",        "at": [3, 0, 45],  "route": [[3,0,45],[9,0,45]],
     "speed": 2.2},
    {"type": "exit",         "at": [0, 1, 200], "size": [6, 4, 1]}
  ]
}
```

The `surface` word on a brush is the whole of the ice mechanic in the document. What it means lives in `Surfaces.common()`, in code, where it belongs.

<div class="note">
<p>The textures, the level and the model this page names are not shipped as a starter kit; the real ones live in the demo at <code>apps/flutter3d_demo_platformer/assets/</code>, including <code>textures/moss_*.png</code> and <code>ice_*.png</code>, <code>levels/ascent.json</code> and the runner model <code>models/penguin.glb</code>. Point your paths there, or at your own files. The box-runner fallback below means the game runs before any of them exist.</p>
<p>One level is where a tutorial stops; the demo ships five, chained by each document's <code>"next"</code> (<code>first_steps</code>, <code>ascent</code>, <code>cisterns</code>, <code>foundry</code>, <code>spire</code>) with no list of them in its Dart at all. <code>levelNext</code> in the step below is the whole of the mechanism.</p>
</div>

## Load the level, and spawn into it {.step}

```dart fragment
Future<void> _loadLevel() async {
  final kinds = platformerRegistry();

  final loaded = await LevelLoader().load(
    'assets/levels/ascent.json',
    device: _device!,
    registry: kinds,
    rules: platformerRules(),
  );

  final dynamics = Dynamics(world: loaded.collision);
  // The crate kind is told where bodies go *after* there is a world, exactly
  // as the shooter tells its monster kind where the bestiary is.
  (kinds[PlatformerEntities.crate] as CrateKind?)?.dynamics = dynamics;

  // A fixed seed, so a replay of the run rolls the same dice.
  final actors = ActorSystem(
    world: loaded.collision,
    random: GameRandom(1),
  );
  final mechanisms = MechanismWorld(loaded.collision);
  final fixtures = FixtureVisuals(
    loaded.scene, loaded,
    appearance: const PlatformerLooks(),
    device: _device!,
  )..bindLights();

  loaded.level.spawnInto(
    SpawnContext(
      world: loaded.collision,
      actors: actors,
      mechanisms: mechanisms,
      onFixture: fixtures.add,
    ),
    registry: kinds,
  );
  // ...
}
```

## Build the runner {.step}

```dart
// The authored point is where the feet go; the body is a box about its middle.
final start = loaded.level.playerStart?.position ?? Vector3.zero();

final runner = Runner(
  body: CharacterController(
    world: loaded.collision,
    position: start + Vector3(0.0, 0.9, 0.0),
  ),
  // What this game's floors are made of. The names live in the level
  // document, on the brushes, beside the material that paints them.
  surfaces: Surfaces.common(),
  settings: const RunnerSettings(
    jumpSpeed: 9.5,
    airJumpSpeed: 8.2,     // weaker: a double jump is a recovery, not a stair
    airJumps: 1,
    jumpCut: 0.45,         // variable jump height — the one control that matters
    coyote: Duration(milliseconds: 120),
    jumpBuffer: Duration(milliseconds: 120),
    dashSpeed: 18.0,
    dashCooldown: Duration(milliseconds: 550),
    wallJumpUp: 9.0,
    wallJumpPush: 7.5,     // the push is what stops a chimney becoming a ladder
    mantleHigh: 1.5,       // under a jump's 1.88 m, on purpose
    stompBounceHeld: 11.0, // above a standing jump, so stomps chain upwards
  ),
);
```

<div class="why">
<p><code>jumpCut</code> is the single control that separates a platformer from a shooter that happens to have gaps in the floor. The height of every jump has to be a decision the player makes, not one the tuning made for them.</p>
</div>

## The simulation, and the camera that owns "forward" {.step}

```dart
_sim = PlatformerSimulation(
  runner: runner,
  collision: loaded.collision,
  input: _input,
  startAt: start,              // the feet, as authored — see Runner.reviveAt
  mechanisms: mechanisms,
  dynamics: dynamics,
  actors: actors,
  random: _random,             // the same GameRandom the ActorSystem rolls
  levelNext: loaded.level.next,
  killPlane: -20.0,
);
_followCamera = FollowCamera(world: loaded.collision);
```

```dart
void _step(double dt) {
  // The camera owns "forward", and the simulation takes it as a number.
  _sim!.cameraYaw = _followCamera!.yaw;
  _sim!.step(dt);

  if (_sim!.deaths != _deathsSeen) {
    _deathsSeen = _sim!.deaths;
    // A cut instead of a chase.
    _followCamera!.cut();
    _drawnAt.jumpTo(runner.body.position);
  } else {
    _drawnAt.push(runner.body.position);
  }
  _drawnYaw.push(runner.yaw);
}
```

<div class="warn">
<p>Pass <code>ActorSystem</code> to the simulation, or there are no enemies. It was built by the application from the day the package existed and never stepped: the system was there, the brains were there, and nothing called them.</p>
</div>

## Run the loop {.step}

```dart
void _onTick(Duration now) {
  final dt = _lastTick == Duration.zero
      ? 1.0 / 60.0
      : (now - _lastTick).inMicroseconds / 1e6;
  _lastTick = now;
  _elapsed += dt;

  // Paused whenever the mouse is not ours: a game that keeps running behind a
  // menu is a game that kills the player while they are reading it.
  _loop.isPaused = !_devices.isCaptured || _sim == null;
  // As many fixed steps as the frame holds, a quarter of a second at most
  // (`longestFrameSeconds`), then the frame's own phases.
  _loop.frame(dt);

  _particles.update(dt);
  _animateRunner(dt);
  _placeCamera(dt);
  _fixtures?.sync(_elapsed);
  _burnLamps();
  if (mounted) setState(() {});
}
```

Simulation in `_step`, presentation in `_onTick`. Nothing in `_step` draws and nothing in `_onTick` decides.

## Place the camera, and pose the runner {.step}

```dart
void _placeCamera(double dt) {
  final camera = _followCamera!;
  camera.look(_input.lookDelta);

  _drawnAt.read(_loop.alpha, _scratch);   // interpolated, not the last step
  camera.follow(_scratch, dt);

  // Squash, stretch, lean, and the flip a double jump turns. Built from what
  // the runner did this step and applied here, because this is what draws.
  _pose.advance(runner, dt);
  final scale = _pose.scale;

  node
    ..setPosition(_scratch.x, _scratch.y - _runnerDrop, _scratch.z)
    ..setScale(scale.x, scale.y, scale.z)
    ..setRotation(
      Quaternion.axisAngle(Vector3(0, 1, 0),
              _drawnYaw.read(_loop.alpha) + _runnerFacing + _pose.spin) *
          Quaternion.axisAngle(Vector3(1, 0, 0), _pose.lean) *
          Quaternion.axisAngle(Vector3(0, 0, 1), _pose.roll),
    );

  // Speed widens the view a little, the cheapest way to make fast feel fast.
  // Read off the drawn body so it moves at the display's rate.
  final speed = runner.body.velocity.length;
  if (speed > 9.0) camera.widen(((speed - 9.0) / 14.0).clamp(0.0, 0.12));

  _camera
    ..setPositionFrom(camera.eye)
    ..lookAt(camera.target)
    ..projection = _lens.copyWith(fieldOfView: _lens.fieldOfView + camera.extraFieldOfView);

  // Along the camera's own forward rather than through a yaw: aimAt reads an
  // angle as a first-person camera's, and this one is not.
  _ears.aimAlong(camera.eye, camera.target - camera.eye);
  _audio.update(_ears);
}
```

`_runnerDrop` is one number reconciling two conventions: a body is a box about its middle, a model of somebody standing has its feet at the origin.

```dart
_runnerDrop = runner.body.halfExtents.y - asset.localBounds.min.y;
```

## Dress the runner, and let the clips drive themselves {.step}

A box now and the model when it arrives, so the game is playable either way and a missing asset never stands between the player and the game. The demo ships `penguin.glb`, which has geometry and no clips at all, so what it actually shows is the box replaced by a model that stands still; a rigged file makes the rest of this step do something. `RunnerClips` names the eight the game asks for (idle, walk, run, jump, falling, landing, duck and death), and `crossFadeToNamed` on a player that has none of them is what the `null` check below is for.

```dart
SceneNode _boxRunner(GraphicsDevice device, Scene scene, Runner runner) {
  final box = MeshNode(
    SharedMeshes(device).box(runner.body.halfExtents * 2.0),
    RenderMaterial(
      name: 'runner',
      baseColor: const LinearColor(0.90, 0.42, 0.28),
      roughness: 0.5,
    ),
    name: 'runner box',
  );
  scene.add(box);
  return box;
}

Future<void> _dressRunner(GraphicsDevice device, Scene scene, Runner runner) async {
  final document = await decodeModelInIsolate(
    ModelLoadRequest(
      source: const BundleAssetSource('assets/models/penguin.glb'),
    ),
  );
  final asset = await ModelAsset.fromDocument(document,
      device: device,
      name: 'runner');
  if (!mounted) return;

  final instance = asset.instantiate(scene, name: 'runner');
  setState(() {
    _runnerNode = instance.root;
    _runnerAnimation = instance.player;      // null when the file has no clips
    _runnerDrop = runner.body.halfExtents.y - asset.localBounds.min.y;
  });
  scene.remove(box);
}
```

Which clip to play is a pure function of what the runner is doing, which makes it testable without a device:

```dart fragment
void _animateRunner(double dt) {
  final player = _runnerAnimation;
  if (player == null) return;

  final wanted = RunnerClips.forRunner(runner);   // pure, and tested as one
  if (wanted != _clip) {
    // A short fade, and shorter still into a jump: a quarter of a second of
    // blending into a take-off is a quarter of a second of the runner still
    // standing there while the body is already in the air.
    player.crossFadeToNamed(wanted,
        fade: wanted == RunnerClips.jump
            ? const Duration(milliseconds: 60)
            : const Duration(milliseconds: 140));
    _clip = wanted;
  }

  final speed = math.sqrt(runner.body.velocity.x * runner.body.velocity.x +
      runner.body.velocity.z * runner.body.velocity.z);
  player
    ..speed = RunnerClips.rateFor(wanted, speed)
    ..advance(dt);
}
```

<div class="note">
<p>Once a frame, not once a step. The simulation runs at 60 Hz and the animation should run at whatever the display does.</p>
</div>

## Turn the step's events into sound and light {.step}

The simulation publishes what happened in a step on its event bus: a jump, a dash, a landing and how hard, a coin, a checkpoint, a spring. The game subscribes once, when the run starts, and hears each event in the frame after the step that published it.

```dart fragment
void _hear(EventRegistry bus, Runner runner) {
  Vector3 at() => runner.position;
  final camera = _followCamera;

  bus
    ..onFrame<Jumped>('hear a jump', (_) {
      _audio.play(runner.airJumpsLeft < 1 ? Sounds.airJump : Sounds.jump, at());
    })
    ..onFrame<Dashed>('hear a dash', (_) {
      _audio.play(Sounds.dash, at());
      _particles.burst(Effects.dash, at());
      camera?.widen(0.1);
    })
    ..onFrame<WallJumped>('see a wall jump', (_) {
      _particles.burst(Effects.dust, at());
    })
    ..onFrame<CollectibleTaken>('hear a coin', (taken) {
      final where = taken.event.collectible.origin ?? at();
      _audio.play(Sounds.coin, where);
      _particles.burst(Effects.coin, where);
    })
    ..onFrame<CheckpointReached>('hear a checkpoint', (_) {
      _audio.play(Sounds.checkpoint, at());
      _particles.burst(Effects.checkpoint, at(), direction: _up);
    })
    ..onFrame<RunnerDied>('hear a death', (_) {
      _audio.play(Sounds.death, at());
      _particles.burst(Effects.death, at());
      camera?.shake(0.5, seconds: 0.4);
    })
    // Everything the level's own machinery did this step.
    ..onFrame<SpringFired>('see a spring', (fired) {
      _particles.burst(Effects.spring, fired.event.at, direction: _up);
    })
    ..onFrame<BlockCrumbled>('see a block crumble', (crumbled) {
      _particles.burst(Effects.crumble, crumbled.event.at);
    })
    ..onFrame<BlockBroke>('see a block break', (broke) {
      _particles.burst(Effects.slam, broke.event.at);
    })
    // Landing reports how hard, which is something only the simulation knows.
    ..onFrame<Landed>('hear a landing', (landed) {
      final pounded = landed.event.pounded;
      _audio.play(Sounds.land, at());
      _feelLanding(runner.landingSpeed, pounded: pounded);
      if (pounded) {
        _particles.burst(Effects.slam, at());
      } else if (runner.landingSpeed > 6.0) {
        _particles.burst(Effects.dust, at());
      }
    });
}

void _feelLanding(double speed, {required bool pounded}) {
  // Below walking pace nothing happens: a camera that dips every time the
  // player steps off a kerb is a camera nobody can look at.
  if (speed < 6.0 && !pounded) return;
  final hardness = (speed / 20.0).clamp(0.0, 1.0);
  _followCamera?.kick(Vector3(0.0, -0.18 * hardness, 0.0));
  if (pounded) _followCamera?.shake(0.22, seconds: 0.3);
}
```

Keep every lamp alight by restating its rate, rather than starting it once:

```dart fragment
void _burnLamps() {
  for (final MapEntry<LightFixture, TorchFire> lamp in _fixtures!.flames.entries) {
    final fire = lamp.value;
    _particles.emit(fire, Effects.flame, fire.originInto(_flameAt),
        perSecond: 34.0 * lamp.key.brightness, direction: _up);
  }
}
```

A rate that is not restated goes out, which is how a lamp that was destroyed stops smoking without anybody telling it to.

## Draw it, with three cascades {.step}

```dart
final frame = renderer.render(
  width: (constraints.maxWidth * dpr).round().clamp(1, 8192),
  height: (constraints.maxHeight * dpr).round().clamp(1, 8192),
  scene: scene,
  views: <CameraView>[view],
  settings: RenderSettings(
    fog: FogSettings(
      color: loaded?.level.fogColor ?? const LinearColor(0.05, 0.07, 0.12),
      density: loaded?.level.fogDensity ?? 0.0,
    ),
    shadows: const ShadowSettings(cascades: 3, resolution: 1024),
  ),
);
return GpuFrameImage(frame: frame.frame, fit: BoxFit.fill, quality: FilterQuality.none);
```

<div class="why">
<p>This level is 120 m by 260 m, and one shadow map over that spends its resolution on ground the camera cannot see. Three cascades put the nearest one around the camera instead; the numbers are under <a href="/core/rendering/#cascades">cascades</a>.</p>
<p>1024 is the default, and it is written out here because the pairing is the decision: the atlas is <code>resolution × cascades</code> wide, so three tiles of 1024 is 3072 × 1024 and about 25 MB, while three of 2048 would be a six-thousand-pixel HDR texture and a hundred megabytes on the machine that already had to be taught not to allocate its frame targets late. Three tiles of 1024 cover about forty metres each, four centimetres of world per texel against the fourteen a single map over the whole level would give.</p>
</div>

## Test the whole thing without a device {.step}

```dart
test('the ascent can be run to its exit', () {
  final game = loadAscent();     // no renderer anywhere in here

  for (var i = 0; i < 3600; i++) {
    game.input.press(GameAction.moveForward);
    if (i % 90 == 0) game.input.press(GameAction.jump);
    game.loop.runSteps(1);
    game.input.endStep();
  }

  expect(game.sim.state, RunState.finished);
  expect(game.runner.purse['coin'], greaterThan(0));
});
```

And draw one frame in a test through the software backend, because there are failures a simulation test cannot see:

```dart
// A dev dependency.
import 'package:flutter3d_cpu/testing.dart';

test('a frame renders', () {
  final it = cpuTestDevice(width: 320, height: 180);
  final renderer = Renderer.create(
    device: it.device,
    fallbackAlbedo: it.albedo,
    fallbackNormal: it.normal,
  );
  final frame = renderer.render(width: 320, height: 180, scene: scene,
      views: <CameraView>[view], settings: const RenderSettings());
  expect(frame.drawCalls, greaterThan(0));
});
```

<div class="why">
<p>Three bugs shipped that every simulation test passed and a single rendered frame would have caught. That is why <code>flutter3d_cpu</code> is a dev dependency of the games.</p>
</div>

## Where to go from here

- [What a platformer adds](/platformer/): the reference for every type used here
- [Shooter tutorial](/shooter/tutorial/): the same core, a completely different game
- [Simulation layer](/core/simulation/): the machinery both share
- [Testing](/reference/testing/): how the tests are written, and why
