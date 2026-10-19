# 41. The application API against other engines (4.3Z, 2026-10-19)

A read-only audit of the surface an application or a game writes against, at
`369635159` (branch 4.3Z, `integ-43z`), before 1.0.0-rc.2. The subject is the
scene graph and its nodes, transforms and spaces, cameras, lights and their
units, materials and textures, meshes and asset loading, animation, the loop
and its time, input, the physics facade, audio, the widget layer
(`Scene3D`, `Model3D`, `Flutter3dView`), and errors and lifecycles. The
packages read are `flutter3d`, `flutter3d_core`, `flutter3d_app`,
`flutter3d_game`, `flutter3d_sim`, `flutter3d_physics`, `flutter3d_audio_core`
and `flutter3d_foundation`, through their committed snapshots
(`packages/<pkg>/api/<pkg>.api`, cited `<pkg>.api:N` without the `flutter3d_`
prefix), their sources, `docs/CONTRACTS.md` and the site.

It is measured against Bevy (0.16 and 0.17, with the current docs.rs at
0.20), Fyrox, three-d, G3N, Kaiju, Panda3D 1.10, Ursina, pygfx, Godot 4,
Unreal Engine 5, Filament, Ogre-next, jMonkeyEngine 3.7 and LibGDX 1.13.
Findings already open or closed in audits 25, 33 and 40 are not repeated
(`fieldOfView`, `advance` for frames, `NativeHit.at`, records in parameters,
`Light3D.lumens`, world entry points, `3D`/`3d`); every finding below was
checked against those files and is new.

No code was changed and no suite was run. The tools were rg, fd, Read,
WebFetch and WebSearch.

Severity:
- **BLOCKER**: only a major could change it after 1.0, so it is fixed before
  rc.2. As in audits 33 and 40, a rename that two spellings of one concept
  would otherwise freeze counts, and so does a contract sentence whose
  absence lets users depend on either reading.
- **RC3**: additive.
- **NOTE**: cosmetic, a doc, or a decision worth one sentence.

## Verdict

**Measured capability by capability, the application surface is as complete
as any engine in the comparison, and the parts that must grow are already
open.** Every axis the fourteen engines share is present:

- a node tree with keep-world reparenting (`attach`);
- a quaternion transform with non-uniform scale;
- open projections in a stated `[0, 1]` depth convention;
- open light types in photometric units, with a physical camera;
- glTF-complete materials with texture transforms and alpha modes;
- skinning, morphs, clips, layers, a state machine and root motion;
- a fixed step with an open `TimeSource`;
- typed actions with rebinding;
- layered collision with triggers;
- buses, ducking and spatial audio;
- one exception root.

Where engines regretted a shape, flutter3d mostly took the shape they moved
to. Light is photometric from the start, where Bevy changed every default
light in 0.13. Custom projections are an open base class, where Bevy made
them a component and then took that back in 0.16. Sets that grow are open
classes, not enums.

**What would freeze badly is a band of twelve small inconsistencies, each a
rename or a default.** They are not gaps. They are places where the same
concept is spelled or scaled two ways, or where an engine-internal member sits
on a user's type. The four that matter most to a user:

- **"World" names two spaces on one class.** `SceneNode.readWorldPosition`
  answers scene space in float32 and `SceneNode.worldPosition` answers world
  space in doubles (B1).
- **A texture view's exposure ignores the frame's.** It defaults to 1.0 where
  the main view's is 1.6 (B3).
- **`LightNode()` and `Light3D()` default to lights 91 times apart** for the
  same point light (B4).
- **The width of every layer mask is unwritten**, and `~0` means 64 bits on
  the VM and 32 on the web (B5).

The others are a projection hook whose single `double` cannot grow (B2), and
solver and renderer internals on `RigidBody`, `Collider`, `CollisionWorld`,
`SceneNode` and `CameraView` (B6). The rest are naming: three diagnostic
channels (B7), two widget error-builder shapes (B8), `GamePad` beside
`Gamepad` (B9), audio units missing from CONTRACTS (B10), three spellings of
a fade time in one animation API (B11), and `value` beside `valueOf` with
different types (B12). Each is a rename or a short contract text with a
`fix_data.yaml` migration. None needs a design decision except B1's
breadth and B3's rule.

| # | Severity | Item | Kind of fix |
|---|---|---|---|
| B1 | BLOCKER | `readWorldPosition` (scene, float32) beside `worldPosition` (world, double) on `SceneNode`; `worldMatrix` documented "node-to-world" | rename + docs |
| B2 | BLOCKER | `Projection.toMatrix(double aspect)` is a user hook whose context cannot grow | parameters |
| B3 | BLOCKER | `CameraViewSettings.exposure` 1.0 for texture views vs `RenderSettings.exposure` 1.6; its `settings.exposure` is ignored | parameters (nullable) |
| B4 | BLOCKER | `LightNode.intensity` defaults to `defaultIntensity` (5 790.6, the pre-1.0 unit) where `Light3D` defaults to 15 000 lux / 63.7 cd | rename + default |
| B5 | BLOCKER | Mask width unwritten; `~0` (VM: 64 bits) vs `0xFFFFFFFF` defaults | docs + constant |
| B6 | BLOCKER | Engine-only members on user types (`RigidBody.drainForces`, `updateSleep`, `CameraView.markDrawn`, `SceneNode.childrenView` handing out the live list, …) | manual (hide) |
| B7 | BLOCKER | Diagnostics in three shapes: `List<String>? warnings`, `IssueSink onIssue`, `void Function(String)` | parameters |
| B8 | BLOCKER | `ViewSettings.failure: Widget Function(Object)` vs `Model3D.errorBuilder: Widget Function(BuildContext, Model3DFailure)` | rename + parameters |
| B9 | BLOCKER | `GamePadButton`/`GamePadAxis` beside `Gamepad`/`GamepadPlatform`/`GamepadSection` | rename |
| B10 | BLOCKER (docs) | CONTRACTS promises a unit for every number but has no audio section: `gain`, `volume`, `rate`, `pan` | docs |
| B11 | BLOCKER | Fade times: `fadeTo({seconds})`, `playLayer({fadeIn})`, `crossFadeTo({durationSeconds})`; `AnimationMarker.at`; `advance(…, clipDuration)` | rename |
| B12 | BLOCKER | `InputState.value(GameAction) → double` beside `valueOf(GameAction) → bool` | rename |
| R1 | RC3 | No marker events below the game layer (`AnimationPlayer` has none) | additive |
| R2 | RC3 | Physics queries take four different filter sets; no query-filter value | additive |
| R3 | RC3 | `InputState.dualAxis` hands out its live vector, against "Who owns a vector" | bug fix |
| R4 | RC3 | A body cannot switch between kinematic and dynamic; no per-light shadow settings | additive |
| N1–N7 | NOTE | sRGB decided by slot, not texture; `channels`/`lightChannels` on one light; two time-scale knobs; two creation-callback types; two input models; a linear volume slider; `StateError` in a texture view | docs |

## Blockers

**B1. "World" is two spaces on `SceneNode`.**
CONTRACTS "Three spaces" (`docs/CONTRACTS.md:125-147`) is clear. World space
is `WorldPosition`'s doubles. Scene space is float32 relative to
`Scene.origin`, "the space every node's `worldMatrix` is in". The class
uses one word for both:

- `WorldPosition get worldPosition` (`scene_node.dart:266`) is world space.
- `void setWorldPosition(WorldPosition)` (`:276`) is world space.
- `Vector3 readWorldPosition([Vector3? out])` (`:294`) is "this node's
  position in its scene's own space, float32 and relative to `Scene.origin`".
- `Matrix4 get worldMatrix` (`:313`) is documented as "The node-to-world
  transform", which contradicts CONTRACTS. So do `inverseWorldMatrix`,
  `MeshNode.worldBounds`, `worldBoundsCenter`, `worldBoundsRadius`,
  `worldNormalMatrix`, `isWorldMirrored` and `worldVersion`
  (core.api:4905-4960, 3265-3300).

The site repeats it: "`attach` (reparent without moving in world space)"
(`site/content/core/scene.md:28`). A reader who calls `readWorldPosition`
on a node 5 km out after an origin shift gets a small number and believes
the node moved.

Other engines with a floating or large-world frame give the render-relative
space a name of its own. Unreal 5's LWC keeps world positions in doubles
and draws in a camera-relative translated world space
(https://dev.epicgames.com/documentation/en-us/unreal-engine/large-world-coordinates-in-unreal-engine-5).
Engines without one use one word for one space: Godot's
`global_position`/`global_transform`
(https://docs.godotengine.org/en/stable/classes/class_node3d.html), Bevy's
`GlobalTransform`, jMonkeyEngine's `getWorldTranslation`. None of them gives
two answers under one word.

Why now: every member is a getter or method name, and a rename after 1.0 is
a major.

*Fix:* rename `readWorldPosition` to `readScenePosition` (migration
`rename`). Correct the `worldMatrix` doc and the site's sentence to "scene
space". Then decide the family once. Either rename it to `scene…`
(`sceneMatrix`, `sceneBounds`, …; eight renames, `rename`), or add one
CONTRACTS sentence: "on a scene node, `world…` names scene space; the one
member in world space is `worldPosition`". Add a rule that a member whose
name says `World` returns `WorldPosition` or is listed in that sentence.

**B2. `Projection.toMatrix(double aspect)` is a hook that cannot grow.**
`Projection` is `abstract base` and documented as the type outsiders extend
("A skewed one for a portal is the case that made the point",
`projection.dart:28-33`). Its one abstract method takes a bare `double`
(`projection.dart:47`; core.api:4228-4235). Field-review amendment 2 says a
hook takes "one context object that can gain members". The structure rule
only fails a hook with more than one parameter, so this one passes.

Bevy shows the cost. Its `CameraProjection` trait now requires five
methods, among them `update(&mut self, width, height)` and
`get_clip_from_view_for_sub(&self, sub_view: &SubCameraView)`. The second
was added for sub-camera views. 0.16 also stopped custom projections being
components ("Refactor and simplify custom projections",
https://bevy.org/learn/migration-guides/0-15-to-0-16/;
https://docs.rs/bevy/latest/bevy/camera/trait.CameraProjection.html).
Engines that avoided the problem take a matrix value instead of a hook:
Filament `Camera::setCustomProjection(mat4, near, far)`, Ogre-next
`Frustum::setCustomProjectionMatrix`, jMonkeyEngine `Camera.setFrustum`.
Godot has no custom projection, only `PROJECTION_FRUSTUM` with an offset
(https://docs.godotengine.org/en/stable/classes/class_camera3d.html).

flutter3d's own wrappers already want more than an aspect:
`TiledProjection`, `CropProjection` and `JitteredProjection` carry the
viewport crop and the jitter in their fields because the hook cannot say
them. The next needs are the pixel size for a pixel-exact orthographic view,
and the eye for stereo off-axis.

*Fix:* `Matrix4 toMatrix(ProjectionRequest request)`, a final class holding
`aspect`, `width`, `height` and room to grow. Keep a
`projectToNdc(…, {aspect})` convenience. Migration `parameters`. One
subclass outside the engine exists today: the conformance fixtures.

**B3. A texture view has its own exposure, at another default, and ignores
the frame's.**
`CameraViewSettings` has two exposures:

- `settings` is a `RenderSettings?` with `exposure` (default
  `RenderSettings.defaultExposure`, 1.6, `render_settings.dart:2032`);
- `exposure` (default 1.0, `render_view.dart:293, 319`; core.api:741-751) is
  "for a texture view: what the light is multiplied by before it is clipped
  and encoded".

The planar pass reads only the second (`renderer_planar_pass.dart:210`). So a
security-camera monitor or a mirror of the same scene is drawn at 1/1.6 of
the main view's exposure, and setting `settings: rs.copyWith(exposure: …)`
on it changes nothing. CONTRACTS lists `CameraViewSettings.exposure` beside
`RenderSettings.exposure` as "that factor" (`CONTRACTS.md:349-361`) without
saying they differ. `RenderSettings.exposure`'s own doc adds a third
multiplication: "a camera given both ways counts twice"
(`render_settings.dart:2022-2025`).

Other engines put exposure in one place per camera. Bevy 0.13 added the
`Exposure` component on the camera and moved every scene to it ("You will
have to adjust the intensity of your lights and/or your camera exposure via
the new `Exposure`", https://bevy.org/learn/migration-guides/0-12-to-0-13/).
Filament has `Camera::setExposure(aperture, shutter, ISO)`
(https://google.github.io/filament/Filament.md.html). Godot's
`Camera3D.attributes` is "the CameraAttributes to use for this camera"
(https://docs.godotengine.org/en/stable/classes/class_camera3d.html). None
of them has a second, silently unused exposure on the same object.

Why now: changing the 1.0 default, or making the field nullable, changes
every picture and every reader of a `double`.

*Fix:* make it `double? exposure`. Null takes `settings?.exposure`, and then
the frame's. Write one CONTRACTS sentence saying which exposure a view uses.
Migration `parameters`. Decide also whether "counts twice" stays. If it does,
CONTRACTS says so. If not, `RenderSettings.camera` replaces `exposure` while
`physicalCamera` is on.

**B4. Two default lights 91 times apart, and a conversion factor named as a
default.**
The two light types disagree:

- `LightNode({…, this.intensity = defaultIntensity, …})` with
  `static const double defaultIntensity = 5790.583578; // π × 1843.2`
  (`light_node.dart:59, 156`; core.api:2552-2575). The doc says it is the
  pre-1.0 unit: "1.0 with `x` is `x * LightNode.defaultIntensity` now".
- `Light3D` with no `intensity` takes 15 000 lux for a directional light
  and an 800-lumen lamp (63.7 cd) for a point or spot light
  (`scene_widgets.dart:1020-1046`; app.api:268-289).

So `LightNode(type: LightType.point)` is 5 790 cd, about 72 800 lm, a
stadium floodlight. `Light3D.point()` beside it is a household bulb. CONTRACTS
names `LightNode.defaultIntensity` as the migration factor
(`CONTRACTS.md:367-377`), and `Scene.ambientIntensity`, `SkySettings` and
`PhysicalCamera` docs use it as a unit (`scene.dart:268`, `sky_settings.dart:159`).

Bevy's 0.13 migration is the regret this repeats. Every default light was
re-scaled at once ("`PointLight`'s default intensity is now `1_000_000.0`",
"`DirectionalLight`'s default illuminance is now
`light_consts::lux::AMBIENT_DAYLIGHT`",
https://bevy.org/learn/migration-guides/0-12-to-0-13/). Bevy also gives its
values names by what they are (`light_consts::lux`, `light_consts::lumens`).

Why now: a default is behaviour, and a public `const` is copied into
callers at compile time.

*Fix:* rename the constant to `Photometric.legacyUnit` (or
`LightNode.legacyUnit`). Give `LightNode` the same type-dependent defaults
as `Light3D` (factory or nullable `intensity` resolved by type), or make
`intensity` required. Migration `rename` for the constant. The default
change is `manual` with a changelog line, because a `LightNode` without
an intensity changes brightness.

**B5. The width of every layer mask is unwritten, and `~0` is two numbers.**
These masks are plain `int`s:

- `SceneNode.layerMask = 1` and `lightChannels = LightChannels.all`
  (`scene_node.dart:103, 116`);
- `LightNode.channels`;
- `CameraView.layerMask = ~0` (`render_view.dart:100, 128`);
- `Raycaster` `layerMask = ~0` (`raycaster.dart:292`);
- the photo capture's `layerMask = ~0` (`photo_capture.dart:453`);
- `Collider.layer`/`mask` with `Layers.all = 0xFFFFFFFF`
  (`collider.dart:86`; physics.api:666).

`LightChannels.all` is also `0xFFFFFFFF` (`light_node.dart:21`). On the VM
`~0` is −1, all 64 bits. Under dart2js bitwise operators work on unsigned
32 bits. A node on bit 40 is drawn by a default view on the VM and by none on
the web. Neither CONTRACTS nor a doc says how many bits there are. The site's
example writes `0xFFFFFFFF` (`site/content/core/rendering.md:76`), and the
code's default is `~0`.

Other engines write the width down, often in the type. Panda3D's
`CollideMask` is a `BitMask32`
(https://docs.panda3d.org/1.10/python/programming/collision-detection/collision-bitmasks).
Godot gives 20 visual layers in a 32-bit mask ("all 20 user-visible layers
… the extra 12 are reserved",
https://docs.godotengine.org/en/stable/classes/class_camera3d.html) and 32
physics layers, while `Light3D.light_cull_mask` defaults to all 32 bits
(https://docs.godotengine.org/en/stable/classes/class_light3d.html).
Filament has an 8-bit `layerMask` and 8 light channels
(https://github.com/google/filament/blob/main/filament/include/filament/LightManager.h).
Ogre-next's `setLightMask` and visibility flags are `uint32`
(https://github.com/OGRECave/ogre-next/blob/master/OgreMain/include/OgreMovableObject.h).
Unreal has three lighting channels. Fyrox and Panda3D use 32 bits. Bevy's
`RenderLayers` is unbounded by design. Each of them states its width; none
leaves it to the platform's integer.

Why now: saying "32" after 1.0 refuses bits users on the VM may already set.
Changing `~0` to `0xFFFFFFFF` changes what a default view draws.

*Fix:* one CONTRACTS sentence under "Names": render layers, light channels
and collision layers are 32-bit, bit 0 the default. Add a single
`RenderLayers.all = 0xFFFFFFFF` (or reuse `LightChannels.all`) for every
`~0` default. Make the structure rule refuse `~0` in a public default.
Migration: none for callers; this is behaviour on the VM above bit 31.

**B6. Engine internals on the types a user holds.**
These members are documented as the engine's own, and most are called only
inside their own package (checked with rg over `packages/` and `apps/`):

| Member | Doc | Called from |
|---|---|---|
| `RigidBody.drainForces(dt)` (`rigid_body.dart:342`) | "Called by the dynamics at the start of a step, not by a game" | physics only |
| `RigidBody.integrateOrientation(dt)` (`:389`) | the integrator's step | physics only |
| `RigidBody.updateSleep(dt, speedThreshold, after)` (`:482`) | "Called by the world, not by a game" | physics only |
| `CollisionWorld.refreshReporter`, `reindex`, `update`, `clearKinematicDeltas` (`collision_world.dart:257, 401, 407, 425`) | bookkeeping | physics, sim, model_core, platformer, physics_native, one app |
| `Collider.clearDelta`, `refreshBounds` (`collider.dart:267, 287`) | bookkeeping | physics, sim, flame |
| `CameraView.markDrawn()` (`render_view.dart:250`) | "Called by the renderer once the picture is in [texture]" | core only |
| `SceneNode.bindToScene` (`scene_node.dart:655`) | "user code attaches nodes with [add] instead" | core only |
| `SceneNode.childrenView` (`:168`) | "Direct access for internal traversal" | core, flame |

`childrenView` returns `_children` itself. A caller who `add`s to it skips
`_parent`, the scene's lists and the cycle guard, so the scene's
`meshes`/`lights` lists drift silently from the tree.

Other engines hide this layer behind visibility. Bevy uses `pub(crate)`,
and its hierarchy is mutated only through commands since relationships came
in 0.16. Godot uses underscore-prefixed virtuals. jMonkeyEngine has
`protected` `setParent`. In each, the solver's integration step is not a
method on the user's body. A frozen `integrateOrientation(dt)` freezes the
integrator, which CONTRACTS already says is first order and may improve.

*Fix:* make the core-only ones library-private: `drainForces`,
`integrateOrientation`, `updateSleep`, `refreshReporter`, `markDrawn`,
`bindToScene`. Move the cross-package ones (`reindex`, `update`,
`clearKinematicDeltas`, `clearDelta`) into a `flutter3d_physics/backend.dart`
library, as `flutter3d_hardware/backend.dart` already does for device
authors. Have `childrenView` return a cached `UnmodifiableListView`.
Migration `manual`, with the import named.

**B7. Three channels for the same non-fatal diagnostic.**
A warning reaches a caller in three ways:

- `List<String>? warnings` filled by the callee. In the facade:
  `bindMaterial`, `loadMaterial` (`flutter3d/lib/src/engine/assets/material_loader.dart:158, 332, 375`;
  flutter3d.api:130, 142). In core: `parseMtl`, `surfaceMaterialFromJson`,
  `materialExtensionsFromJson`, `SettingsExtensions.fromJson`
  (core.api:5012, 6286, 6384, 6508).
- `IssueSink onIssue`, a `void Function(Issue)` with severity: 30
  parameters in app, audio and game, e.g. `ModelVisuals`
  (app.api:447-458). Its home is `flutter3d_foundation`
  (foundation.api:301-307).
- `void Function(String message)` under four names: `report`
  (`uploadEncodedImage`, core.api:6538), `onFallback`, `onRefused`
  (hardware.api:570-578), and `log` (build.api:810).

Beside these, `EngineLog` (foundation.api:71) is what `Flutter3dView` takes.
A user loading a model and its materials meets all three channels on one
path.

Other engines pick one channel per layer. Bevy reports `LoadState::Failed`
and `AssetLoadFailedEvent` for assets. Godot returns `Error` and uses
`push_warning`. three.js has `LoadingManager.onError`. jMonkeyEngine has
`AssetEventListener`.

Why now: a list out-parameter cannot gain a severity, a code or a source. An
`IssueSink` can, because `Issue` is a final class with a const constructor.
Removing a named parameter is a break.

*Fix:* replace `List<String>? warnings` and the user-facing
`void Function(String)` parameters with `IssueSink? onIssue`. Hardware's
backend-author callbacks may stay with a reason in a list. Migration
`parameters` (`warnings: list` → `onIssue: (i) => list.add(i.message)`).

**B8. Two error-builder shapes in one widget package.**
The two widgets that fail to load disagree:

- `ViewSettings.failure: Widget Function(Object error)?`
  (`view_settings.dart:229`; app.api:723-738), with
  `placeholder: Widget` defaulting to `SizedBox.expand()`;
- `Model3D.errorBuilder: Widget Function(BuildContext, Model3DFailure)?`
  and `placeholder: Widget?` (app.api:413-426).

The view's builder has no `BuildContext` (so no `Theme.of`) and no stack
trace. Flutter's own convention is `Image.errorBuilder` of type
`ImageErrorWidgetBuilder = Widget Function(BuildContext, Object, StackTrace?)`
(https://api.flutter.dev/flutter/widgets/Image/errorBuilder.html), and a
Flutter developer reaches for that name. `RendererFailure(error: Object?)` is
the default widget beside both.

*Fix:* `ViewSettings.errorBuilder: Widget Function(BuildContext,
Flutter3dViewFailure)?`. `Flutter3dViewFailure` holds `error`, `stackTrace`
and `refusals`, as `Model3DFailure` does. Migration `rename` + `parameters`.
`Scene3D` passes the same `ViewSettings` through.

**B9. `GamePad` beside `Gamepad`.**
`GamePadButton` (44 mentions) and `GamePadAxis` (18) in `flutter3d_game`
(`pad_device.dart:22, 155`). Beside them: `Gamepad` and `GamepadPlatform` in
`pad_input` (pad_input.api), and `GamepadSection` with `gamepad` in
`flutter3d_game_ui`. The W3C Gamepad API, Unreal ("Gamepad") and
`pad_input` itself write one word. Wire names in `ActionMap` are values and
need not change.

*Fix:* `GamepadButton`, `GamepadAxis`, migration `rename`. Add `GamePad` to
`refusedSpellings`.

**B10. CONTRACTS has no audio units.**
CONTRACTS opens: "Every number the engine takes or gives has a unit, and in
1.0 it is the same unit everywhere" (`CONTRACTS.md:3-4`). It has no section
on sound. The surface uses:

- `gain` (`SoundDef.gain`, `BusMix.gain`, `VoiceStart.gain`, …; audio_core.api:118, 304, 353);
- `volume`, "the player's slider … a linear gain clamped to `[0, 1]`"
  (`Mixer.setVolume`, `mixer.dart:120-122`; `BlendedLoop.update({volume})`);
- `rate`, `pan`, `muffle`, `priority`;
- `decibelsToGain`/`gainToDecibels` (audio_core.api:368-370).

A reader cannot tell from the contract whether `gain: 0.5` is −6 dB of
amplitude or half the power.

Others say it in the type or the name. Bevy 0.16 turned `Volume` from an
`f32` into an enum with `Linear` and `Decibels` variants ("Support decibels
in `Volume`", https://bevy.org/learn/migration-guides/0-15-to-0-16/). Godot
writes `volume_db` on every player and bus. Unreal and jMonkeyEngine use a
linear multiplier named as such.

*Fix:* an "Audio" section in CONTRACTS. `gain` and `volume` are linear
amplitude factors (1 is unchanged, 0 silent); a level in decibels says `Db`;
`rate` is a playback-speed ratio; `pan` is −1..1; distances are metres;
`muffle` and `priority` say their range. Add a rule that an audio `double`
named `…Db` is the only decibel. Docs only.

**B11. Three spellings of one fade, and a time named `at`.**
The animation API a game calls every frame uses:

- `AnimationLayer.fadeTo(double to, {double seconds = 0.15})` (`animation_layer.dart:174`);
- `AnimationPlayer.playLayer(int clip, {…, double fadeIn = 0.15, …})` (`animation_player.dart:152`);
- `AnimationPlayer.crossFadeTo(int index, {double durationSeconds = 0.15})`
  and `crossFadeToNamed` (`:210, 233`);
- `AnimationLayer.advance(double deltaSeconds, double clipDuration)`
  (`animation_layer.dart:187`), where `clipDuration` is a `double` time
  without `Seconds`;
- `AnimationMarker(this.at, this.name)` (`animation_clip.dart:7`), where `at`
  is seconds into the clip;
- `AnimationPlayer.update(deltaSeconds)` (`:441`) beside
  `AnimationLayer.advance(deltaSeconds, …)`, both of them playback. CONTRACTS
  gives playback the verb `advance` (`CONTRACTS.md:173-176`).

`fadeIn`, `clipDuration` and `at` all pass the time-word rule, because the
rule's word list does not hold them (audit 40 B6 named the same gap for other
words).

*Fix:* one name for a fade's length: `fadeSeconds` on all three. Rename
`clipDuration` to `clipSeconds` and `AnimationMarker.at` to `atSeconds`
(positional, so free for callers, but `at` is also read as a field).
Rename `AnimationPlayer.update` to `advance`, or write in CONTRACTS that a
player is "updated" by the frame. Migration `rename`.

**B12. `value` and `valueOf` answer different things for one action.**
`InputState.value(GameAction) → double` is "how far a trigger is pulled"
(`input_state.dart:147`). `InputState.valueOf<T>(InputAction<T>) → T`
answers `held(button)`, a `bool`, for the same `GameAction` (`:171-174`).
`valueOf(GameAction.jump)` is `true` while `value(GameAction.jump)` is `1.0`,
and the docs of each recommend the other for some callers.

*Fix:* rename `value` to `magnitude` (and `analogValues` to `magnitudes`,
`setActionValue`/`clearActionValue` to `setMagnitude`/`clearMagnitude`).
Migration `rename`.

## RC3: additive

**R1. Marker events stop at the game layer.**
`AnimationClip.markers` is read from glTF extras (core.api:192-201).
`AnimationState.markers` exists (core.api:470-475). The only way to hear one
pass is `AnimationMarkerPassed` and `ActorMarkerPassed` in `flutter3d_game`
(game.api:138, 176). An app on `Model3D` or `AnimationPlayer` has no
footstep event. Godot has method tracks and `AnimationMixer` signals, Unreal
has AnimNotifies, jMonkeyEngine has `AnimEventListener`, three.js has the
mixer's `finished` and `loop` events. *Fix:* `Registration
AnimationPlayer.onMarker(void Function(AnimationMarker, int clip))`.
Additive.

**R2. Physics queries have no filter value.**
The four queries take different filter sets:

- `rayCast(…, {mask, ignore, includeTriggers = false})`;
- `sweep(…, {mask, ignore, allow})`;
- `depenetrate(…, {mask, ignore, allow})`;
- `overlap(…, {mask, ignore, includeTriggers = true})`.

All are at physics.api:325-360. Triggers are excluded from rays and included
in overlaps by default, and the sweep cannot be asked either way. Godot
gathers these in `PhysicsRayQueryParameters3D` and
`PhysicsShapeQueryParameters3D` (`collision_mask`, `exclude`,
`collide_with_areas`, both defaulting areas to false). Rapier and Bevy use
`QueryFilter`, Unreal `FCollisionQueryParams`. *Fix:* a `QueryFilter` final
class accepted by all four beside today's parameters. Additive. The
differing default is a NOTE: write it in each doc.

**R3. `InputState.dualAxis` hands out live state.**
`dualAxis(DualAxisAction.move)` returns `_moveAxis` itself, and likewise
`look` and any user axis (`input_state.dart:159-163`). The `moveAxis` getter
beside it clones (`:78`). CONTRACTS says a query answers a copy
(`CONTRACTS.md:96-101`). *Fix:* clone, or take an `out`. This is a bug fix
with no signature change.

**R4. Body mode and per-light shadows.**
A `RigidBody` cannot be frozen into a kinematic body and released again.
Kinematic is a `ColliderKind` without a `RigidBody` (physics.api:181-189,
1021). That is the ragdoll-on-death and the pick-up-and-throw case, which
Rapier and Avian (`RigidBody::Kinematic…`), Godot (`freeze`) and jMonkeyEngine
(`setKinematic`) all have. A light has only `castsShadow`, with no bias,
resolution or distance of its own (core.api:2552). Godot, Unreal and Bevy
put these per light. Both are additive: a `RigidBody.kinematic` setter, and
an optional `LightShadow` field.

## Notes

- **N1. sRGB is the slot's, not the texture's, and CONTRACTS says
  otherwise.** CONTRACTS speaks of "a texture marked sRGB"
  (`CONTRACTS.md:299-301`), but no texture carries a mark.
  `RenderMaterial.albedo` is "Base colour map, sRGB" (`material.dart`), the
  shader decodes (`SrgbToLinear`), and KTX2's sRGB `vkFormat`s are uploaded
  as UNorm on purpose (`ktx2.dart:145-185`). `uploadEncodedImage` has no
  colour-space parameter (core.api:6538). The design is sound, and it avoids
  three.js's `Texture.encoding` to `colorSpace` rename (r152). But a
  linear-light texture (a video frame, a `CameraView`'s output) in a colour
  slot is decoded twice, which is why `RenderTextureEncode` exists. Write it:
  "a colour slot (albedo, emissive, sheen colour) holds sRGB-encoded bytes;
  the texture's format is never read for it".
- **N2. A light has both `channels` and `lightChannels`.** `LightNode extends
  SceneNode` inherits `lightChannels`, which lights reach this node, and adds
  `channels`, which nodes this light reaches (core.api:2552-2575, 4905). On a
  light the first is meaningless. Godot has the same pair (`layers` and
  `light_cull_mask`) but names the second by what it filters. Say in
  `channels`' doc that `lightChannels` is ignored on a light, or rename it
  `reachesChannels`.
- **N3. Two time-scale knobs that multiply.** `EngineLoop.timeScale`
  (journalled, `engine_loop.dart:422-439`) and `TimeSource.scaled(factor)`
  (sim.api:3165-3172) both scale steps per real second. Unreal keeps two on
  purpose (global and per-actor dilation) and documents the product. Say in
  both docs that they multiply and that only `timeScale` is journalled.
- **N4. Two creation-callback types.** `Flutter3dView.onCreated(Flutter3dEngine)`
  and `Scene3D.onCreated(Scene3DController)`. The controller exposes `engine`
  plus four getters that repeat it (app.api:143, 556-596). Fine, if the
  controller is documented as the declarative tree's handle.
- **N5. Two input models in one class.** `InputState` keeps the fixed
  channels `moveAxis`, `lookDelta`, `setStickAxis`, `replayMoveAxis`,
  `addLook`, `slotRequest`, `requestSlot` and `tune` beside the typed
  `DualAxisAction.move/look` they alias (`input_state.dart:73-83, 159-163,
  189-197`). Unreal deprecated its legacy action and axis mappings for
  Enhanced Input in 5.1, so a game written to both models had to migrate.
  Write in the class doc that the fixed channels are views of
  `DualAxisAction.move`/`look` and the slot and tune inputs. Do not add more.
- **N6. A linear volume slider.** `Mixer.setVolume` takes a linear gain in
  `[0, 1]` (`mixer.dart:120-122`). A slider at half is −6 dB, which sounds
  much louder than "half". Godot's docs steer sliders through
  `linear_to_db`. `GameSettings.withVolume` could map a perceptual curve.
  This is behaviour, not signature.
- **N7. A texture view without a bundle throws `StateError`**
  (`renderer_planar_pass.dart:203-207`), outside the `Flutter3dException`
  root. It is a configuration fault a user can hit. A
  `ShaderBundleException` fits, as the field review's item 4 did for stale
  bundles.

## What holds against the comparison

- **Reparenting.** `add` keeps the local transform and `attach` keeps the
  world one (`scene_node.dart:471-496`), as three.js's `attach` and Godot's
  `reparent(keep_global_transform)` do.
- **Projections are open and their depth convention is written**
  (`projection.dart:6-40`: `[0, 1]`, +Y up, no flip, reversal done by the
  renderer). Ogre, jMonkeyEngine and LibGDX leave that to the reader.
- **Light is photometric with a physical camera from the first stable
  release** (`PhysicalCamera`, `LightNode.lumens`, `Photometric`). Godot
  keeps physical units opt-in, and Bevy re-scaled in a minor.
- **Growing sets are open classes**: `LightType.custom(base:)`,
  `ColliderKind`, `ShadowCastingMode`, `AudioBus`, `GameAction` all have
  `byName`.
- **Ownership is written.** `Scene.clear` says it frees nothing on the GPU,
  and why (`scene.dart:348-355`). CONTRACTS names who owns each vector.
  LibGDX's `Disposable` and Filament's `Engine::destroy` leave this to the
  reader.
- **The time source is a hook with a context** (`TimeSource.elapsed(FrameSpan)`),
  and the loop's systems take a `LoopContext`. These are the shapes B2 asks
  of `Projection`.
