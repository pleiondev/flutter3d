# flame_flutter3d

A bridge to the [Flame](https://pub.dev/packages/flame) 2D game engine. Flame
runs the game and draws its own layer; flutter3d draws the 3D one under it.
This package keeps the two in agreement on transforms, lifecycle, physics
contacts, input, the camera and the actor system, and neither engine drives
the other's renderer.

![River Sortie: a jet flies up a 3D river, shooting at tankers and helicopters, with Flame's instrument panel along the bottom](https://raw.githubusercontent.com/pleiondev/flutter3d/main/packages/flame_flutter3d/doc/river_sortie.gif)

River Sortie (`apps/flutter3d_demo_river`) is a Flame game from end to end:
Flame's components, collisions and instrument panel, drawn in 3D by flutter3d.

```dart
import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter3d/flutter3d.dart';

class MyGame extends FlameGame with HasFlutter3d {
  late final Object3dComponent jet;

  @override
  void onOpen3d() {
    scene.add(LightNode(name: 'sun'));
    jet = Object3dComponent(
      node: SceneNode(),
      scene: scene,
      plane: BridgePlane.ground(),
    );
    add(jet);
    add(FlameChaseCameraComponent(FlameChaseCamera(
      camera: camera3d,
      target: jet,
      offset: Vector3(0, 10, 10),
      lookOffset: Vector3(0, 0, -8),
    )));
  }
}

// In the widget tree:
Flutter3dFlameWidget(game: myGame)
```

## One model in a 2D game

A game that is 2D and wants one 3D thing in it, a character select screen
or a boss that turns, does not need any of the above. `Model3dComponent` is
an ordinary `PositionComponent` that loads a model and draws it into its
own rectangle of Flame's canvas, so a plain `FlameGame` in a plain
`GameWidget` shows it:

```dart
world.add(Model3dComponent(
  model: 'assets/models/robot.glb',
  size: Vector2.all(320),
  anchor: Anchor.center,
  priority: 1, // over the backdrop, under the HUD
));
```

It sits in Flame's order like a sprite does, so a 2D shape with a higher
priority passes in front of it. Position, size, anchor, angle, scale and
the camera's zoom all apply. The model's first clip loops on Flame's clock
and stops when the game is paused; `animation:` picks another clip and
`viewFrom:` the side the camera looks from. A subclass that wants more than
one model in the scene overrides `buildScene`.

On Impeller the frame reaches the canvas with no copy. On WebGL, WebGPU and
the software rasteriser it is read back and decoded, which costs a copy of
the component's pixels every frame and shows the picture a frame late. A
model a few hundred pixels square is a small copy; a whole screen of 3D is
what the bridge proper is for. `example/lib/model3d_main.dart`
is the whole thing in sixty lines.

## One clock, two layers

`Flutter3dFlameWidget` puts a flutter3d `SceneSurface` under Flame's own
`GameWidget` in one `Stack`. Flame is on top because it needs raw input.
Neither renderer is reimplemented. A `BridgeClock`, added once to the game,
calls back every frame after Flame's components have updated, and the 3D
frame is drawn from there. A bridged game runs on Flame's clock and no
other.

A game with the `HasFlutter3d` mixin owns its 3D world. Its `scene`,
`device`, `camera3d`, `renderer` and `projector` are fields of the game; it
builds the world in `onOpen3d` and uses the renderer in `onRenderer3d`, each
once, after the game has loaded. The widget then needs only the game. A game
without the mixin passes a `camera` and a `buildScene` instead, as before.

The world lives as long as the game, as Flame's components do: a game shown
again on a tab that comes back draws what it kept. `close3d()` lets the
device go, and `dispose()` calls it. A paused game is not drawn by itself,
and `redraw3d()` draws it once, for a pause menu that changes the sky.

## One plane, everywhere a point crosses

`BridgePlane` is the one place a Flame `Vector2` and a flutter3d `Vector3`
are the same point. `BridgePlane.ground(height:)` is for a top-down game,
where Flame's `y` becomes flutter3d's `z`; `BridgePlane.backdrop(depth:)` is
for a side-scroller, where it stays `y`. Every bridged component takes one.

## What crosses

`Object3dComponent` keeps a Flame `PositionComponent` and a scene node in
one place, in the direction a `SyncDirection` names. Flame's effects reach
the scene in the frame they happen, and a component nested under another
lands where Flame draws it. `elevation` lifts it off the plane; scale,
visibility, `opacity` and a `tint` cross as well, and a component under a
hidden parent is hidden in 3D too. A flipped component turns the way Flame
draws it, nested or not, and `TintEffect` moves the tint as Flame's
`ColorEffect` would a sprite's paint. A component that did not move writes
nothing, so it causes no shadow redraw. `visual` is a node under it that
the game turns and the bridge leaves alone.

For many small things of one shape, `InstancedObject3dComponent` takes a
slot in a shared `InstancedMeshNode`, so a hundred shots are one draw.

`FlameChaseCamera` follows a bridged component in perspective, and
`ViewCamera` goes wherever a function says: each is a framing on a
`VirtualCamera` from `flutter3d_camera`, whose rig eases, shakes and keeps
it out of walls, and which a `CameraDirector` can take like any camera.
`CameraSyncController` keeps an orthographic camera and Flame's
`Viewfinder` framed the same; given an `eyeOffset`, it lets Flame's own
camera drive a perspective one, so `follow`, `setBounds` and zoom work as
in a flat game. A split screen is `viewport3d` and `moreViews3d` on the
game, and a `BridgeProjector` for each half.

`BridgeProjector` says where a scene point is drawn, for a score over a
target, and which point of the plane is under a touch. Under a perspective
camera Flame's own tap test misses what the player sees, so a component
with `Tap3dCallbacks` hears a tap on its drawing, and the finger lifting or
held still, and `Taps3dComponent` hands each tap to the one the ray meets
first. An instance of a batch is tapped the same way. `debugHitboxes3d` draws every hitbox in
the scene, round its craft.

`FlameInputBridge` translates Flame's keys, drags, touch stick
(`followJoystick`) and buttons (`bindButton`) into `flutter3d_game`'s
`ActionMap` and `InputState`, the objects a native game's input writes: a
key goes through the map's buttons, its composites and its slots, as it does
on the keyboard.

`FlameRigidBody` and `ActorComponent` carry a body across.
`PhysicsStepComponent` and `ActorSystemComponent` step the shared world
once, in fixed steps, the game's own when it has `HasFixedStep`, and a
component handed its stepper is drawn between two steps. A body can be
`teleport`ed, and taken out of the world with its component. `CollisionBridge` re-fires contacts as Flame's
`CollisionCallbacks`, and `ColliderRegistry` says which component a
collider belongs to.

`ChunkStreamer` builds the pieces of a world that come into view and lets
go of those that leave it. `Particles3dComponent` runs a
`flutter3d_particles` pool on Flame's clock, additive for fire and
darkening for smoke.

Beyond the plane, `Node3dComponent` is a Flame component in full 3D, moved
by `Move3dEffect`, `Rotate3dEffect` and `Scale3dEffect` on Flame's own
effect controllers; `SpriteBillboardComponent` stands a Flame `Sprite` or
`SpriteAnimation` in the scene facing the camera, or a line of Flame's
`TextPaint` written into a sprite by `BillboardAtlas.spriteOfText`; and an
`Object3dComponent`
that `follows` a `flame_forge2d` body draws Flame's own physics in 3D.

A level drawn in Tiled is stood up by `TiledWorld3d`, each tile layer a
`CellGridComponent`, drawn as instances and given Flame hitboxes as its
properties say; `GridMover` walks a maze a cell at a time.
`KinematicBodyComponent` is a lift Flame's effects move, carrying whoever
stands on it, and `PlayerInputs` shares one keyboard between players.

For whole genres there is more. `HasFixedStep` runs a game's own logic in
fixed steps, so a second of play comes out the same at any frame rate.
`ProjectedViewfinder` makes Flame's own events and conversions land on the
plane under the finger. `WrapSpace` is a world whose edges meet, with
ghosts drawn and hit across the seam; `CurvilinearSpace` bends Flame's
straight world along a road; `AtmosphereComponent` turns a day;
`CellGridComponent` is a shield worn away where it is hit;
`TrailComponent` draws a line behind a missile; `ModelAnimationComponent`
plays a model's clips; and `CharacterBodyComponent` steps a platformer's
runner.

`BridgePriority` names the order all of this updates in, and the
components take it by default.

Sound is in [`flame_flutter3d_audio`](https://pub.dev/packages/flame_flutter3d_audio),
a package of its own so that a game without sound does not carry SoLoud.

`apps/flutter3d_demo_river` (River Sortie) uses most of this package;
`apps/flutter3d_demo_arcade` the physics side. The `flame` pages of
`apps/flutter3d_showcase` show one mechanism per page.

## Versions

**`flame_flutter3d` is numbered after Flame, not with the engine.** It goes out as a
candidate with flutter3d up to 1.0.0, which ships with the engine; from then
on its major follows Flame's: Flame 1.x goes with 1.x of this package, and
Flame 2.0 brings 2.0.0 of it, while flutter3d stays where it is. A minor or
a patch here follows this package's own changes, under the same semver as
the engine, and a new major comes only with a major of Flame or a break of
its own, labelled in the CHANGELOG.

So read the version as the Flame major it works with: the pubspec names that
Flame (`flame: ^1.38.2`).
flutter3d itself is asked for with a caret on its major (`^1.0.0-rc.4`), so
every 1.x of the engine resolves under every 1.x of this package.
[SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md#versions)
says the same for all four Flame bridges.
