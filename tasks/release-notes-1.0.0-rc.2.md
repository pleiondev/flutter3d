<!--
Release notes for `v1.0.0-rc.2` (draft).

The text of the GitHub Release for the tag `v1.0.0-rc.2`, for Dmitrii to
publish with `gh release edit v1.0.0-rc.2 --notes-file` (see
`tasks/1.0-publish.md`). This comment is for us and GitHub does not show it; the
rest of the file is the release. Facts come from the tree and the package
CHANGELOGs as of 2026-10-21 (`4.3Z` at `5ee268299`). A line marked
**(question for Dmitrii: …)** waits for something only Dmitrii can say: a
proof on hardware, a count at the tag, a channel that does not exist yet.
Each one is visible on purpose, so the file cannot go to `gh release edit`
with one left in. The counts of the migration tables are the ones the
migration guide prints, and the structure rule holds the guide to them;
read them off the guide again at the tag.

Question for Dmitrii, before the day: the list under "What changed since
October 14" has grown to 30 entries. The order is mine. Which three or four
lead is yours; the records, `FrameDemand` and the photo rows are the ones a
project from October hits first when it compiles.
-->

## flutter3d 1.0.0-rc.2

This is the release candidate of flutter3d 1.0, and the API I mean to keep.
From 1.0.0 on, a break waits for a major version, and the candidates
already hold to that. If you are on 0.8, this is the release to move to.
If you installed `1.0.0-rc.1` in October, there is a section for you
below.

All 61 packages are at `1.0.0-rc.2`, the two platform plugins (`pad_input`
and `flutter3d_pointer_lock`) included. pub.dev still shows 0.8.x as the
default for most of them until 1.0.0, so ask for the candidate by name:

```yaml
dependencies:
  flutter3d: ^1.0.0-rc.2
  flutter3d_app: ^1.0.0-rc.2
```

The same constraint admits 1.0.0 when it comes, so you will not have to
touch it again.

### Coming from 0.8

```bash
dart pub global activate flutter3d_build 1.0.0-rc.2
dart pub global activate flutter3d_lints 1.0.0-rc.2
dart pub global run flutter3d_build:migrate --dry-run .
```

`migrate` moves your constraints, runs `dart fix` with the fix data every
package ships, and then makes the rewrites that need resolved code. Between
0.8 and this release the API changed in 3036 places. 358 of them need a
decision from you, and each of those gets a TODO in your code with a link
to its entry in the
[migration guide](https://flutter3d.pleion.dev/reference/migrating-to-1.0/).
Another 386 are backend internals that no application called. Your levels,
effects and recordings from 0.8 open without a step of their own, because
1.0 reads every older version of each format.

### Coming from 1.0.0-rc.1 (October 14)

On 2026-10-14, 45 packages went to pub.dev as `1.0.0-rc.1`. The other 16
did not, and the build tool was one of them, so the `migrate` that upload
pointed at could not be installed. That upload went out before the
candidate was finished. This release is the finished candidate, it
has all 61 packages, and it breaks some of what that upload shipped.

The same `migrate` command carries a project from `1.0.0-rc.1` to here. The
table for that step has 941 entries. 51 are left to you, 201 need nothing
at all, and `dart fix` or `migrate` does the rest. Of what `migrate` does,
201 entries are records that became classes: it rewrites every `.$1` and
`.$2` read and every record literal into the class.

What changed since October 14:

- **An app can move to a new Flutter on its own schedule.** The build tool is on
  pub.dev now, and its hook compiles the engine's shaders with the SDK
  that builds your app. A shader bundle built for another Dart is refused
  at load as stale, and so is one built for another engine revision on
  the same Dart, which is what a Flutter hotfix changes. The refusal tells
  you to run `dart run flutter3d_build:init`. A project that builds
  without the hook can write its own bundle with `stampedEngineBundle`,
  and `flutter3d doctor` says when the hook or an `assets:` line is
  missing.
- **No public signature names a record.** A record can never gain a
  field, and 1.x has to grow. Every record the API handed you or took from
  you is a final class with named fields, `==` and `toString`: `ChunkKey`,
  `ScreenBounds`, `HdrImage`, `collides:` as a `CollisionFilter`, a
  model's drawn parts as `DrawnPart`, and so on through the packages.
  `migrate` rewrites the reads and the literals. A destructuring pattern
  you rewrite yourself, and its entry in the guide shows the class's
  pattern.
- **When a view draws is a `FrameDemand`.** `ViewSettings.continuous` is
  `frames`. `FrameDemand.continuous` is still the default and draws every
  refresh, so a view that set nothing draws as it did.
  `FrameDemand.onRequest` draws when the view is built again or when you
  call `Flutter3dEngine.requestFrame()`, so an orbit or a loader can ask
  for a frame without rebuilding the widget. `migrate` writes
  `continuous: x` as `frames: x ? FrameDemand.continuous :
  FrameDemand.onRequest`.
- **A photo's rows are a `PhotoRows`, and a pick has a request.**
  `capturePhoto`'s `onRows` takes one `PhotoRows` (`bytes`, `top`,
  `count` and the photo's `width`) where it took three positional
  arguments. This one is by hand: `dart fix` has no rule that rewrites a
  closure's parameters, so `migrate` leaves a TODO linked to the entry.
  `capturePhotoImage` (new) gives you a `ui.Image` on the software and
  WebGPU devices as well as on Impeller. `Renderer.pick` (new) takes a
  `PickRequest` and answers a `PickResult`, so what a later pick reports
  arrives as a field of the result. `pickPixel` stays.
- **A reshaped mesh is picked where it is drawn.** After
  `DeviceMesh.overwriteVertices`, a raycast hits the new surface and the
  node's box holds it, with no `markBoundsDirty()`. A tap used to hit the
  surface as it was uploaded. `DeviceMesh.source` is a getter now, and a
  read compiles as before.
- **A web view shows the frame as it was drawn.** The WebGL2 canvas kept
  the size the device was opened at, so a large window showed a
  1280×720 frame stretched by CSS. It takes the frame's size now, and
  `DeviceSettings.canvasSize` sets that size (by default the layout times
  the pixel ratio). The WebGPU canvas composites alpha premultiplied, so a
  view with a transparent clear shows the page behind it, as the other
  three presenters did. On the web a second live view on a device that
  another view shows is refused with a `DeviceUnavailableException`; it
  used to take the canvas and leave the first view blank.
- **Reduce motion is honoured.** While the platform asks for less motion
  (`MediaQuery.disableAnimations`), `Model3D`'s clip and `Particles3D`
  hold still. `respectReduceMotion: false` keeps motion that means
  something.
- **A model keeps more of its file.** `ModelInstance.indexOf` and
  `extrasOf` lead a picked node back to its node in the asset and its glTF
  `extras`, so a picked wall can answer its IFC id. Morph targets are
  known by name (`MorphState.setWeight` takes one, `copyWeightsFrom`
  matches a garment's shapes to a body's), and `Skeleton.rebound` moves a
  garment's skeleton onto a body by joint name. A mesh past 8192 vertices
  keeps its morphs: its delta texture was wider than any device allows,
  so a ten-thousand-vertex head loaded without expressions. A glTF line or
  point primitive is named in a warning when it is dropped, and a decoder
  can read its file in ranges (`ModelDecoder.ranged`).
- **Smaller additions.** `OrbitController.animateTo` flies to a point,
  and pitch and yaw limits bound every turn. `RenderSettings.dataColors()`
  draws the exact colour a material wrote and keeps edge smoothing. A
  polyline made without a viewport size keeps its width through a resize.
  `Material3D(extensions:)` reaches clear coat and sheen.
  `Flutter3dAppLocalizations.delegateFor` adds a language with one table
  and one call. An outside feed in `flutter3d_sim` is a `DataSource`.
- **Less copying.** On Impeller a widget drawn into a texture is wrapped
  where it was read back with `toByteData` and uploaded again every frame.
  WebGPU and the wgpu sidecar take readback staging buffers from a pool,
  and wgpu keeps a kernel's last eight bind groups. A liquid's
  cross-section modes and its meniscus are solved once per shape and
  shared between vessels.
- **Two fixes in the C physics core.** Copying or zeroing nothing at a
  null pointer no longer reaches `memcpy` and `memset`, which the
  sanitizer on Linux reported as undefined behaviour. The core builds
  clean for x86-64 Linux under clang with `-Werror` in both precisions.
- **Your own material has a page:**
  [Your own material](https://flutter3d.pleion.dev/core/own-material/),
  from `init` to a `.f3dmat` drawn on every backend, and which backend
  compiles it when. Its worked example is an occlusion map baked as the
  sun's visibility. For the built-in models that is now one switch,
  `RenderMaterial.occlusionAffects: OcclusionAffects.direct`, which
  darkens the lights and leaves the sky alone (`indirect` is the
  opposite; `both` stays the default).
- **Replacing what a mesh node draws moves its bounds.** `mesh`,
  `skeleton`, `morph` and `skinReach` are setters now, and a morph weight
  written on a node in a scene moves them too. You no longer call
  `markBoundsDirty()` after `mesh =`. Before, a branch could be culled
  with the box of what it used to draw.
- **Scene space is called scene.** `SceneNode.worldMatrix` is
  `sceneMatrix`, a mesh's `worldBounds` is `sceneBounds`, and so on
  through the family. A member named `world` now always answers a
  `WorldPosition`, in doubles.
- **Every public member is documented**, and an undocumented one now fails
  analysis.
- **Names say one thing.** A callback has one name across the packages. A
  listener is subscribed, its callbacks begin with `on`, and what it hands
  back is a `Registration` you cancel. A settings value is named
  `settings`, every registry adds the same way, and a name taken twice is
  the same refusal (`NameTakenException`) in all nine registries. A field
  of view, a ray cast and a half-size had two names each; they have one.
- **Time is a `Duration` wherever a setting holds one**: coyote time,
  every animation fade (`fade:` on a layer, a cross-fade, a graph's goal),
  the runner's timers, a shake. A clock steps or updates, and only
  playback advances (`AnimationPlayer.advance`). A structure rule keeps
  both.
- **Input says how far.** `InputState.value` is `magnitude`, so it no
  longer shares a word with the typed `valueOf`. A dual axis is read as a
  copy you own, and `GamePadButton` is `GamepadButton`.
- **`addSystem` takes a `SystemSettings`.** `after:` and `before:` (and
  rc.2's `reads:` and `writes:`) are fields of
  `settings: SystemSettings(…)` on `LoopRegistry`, `EngineLoop`, `TestLoop`
  and the four genres' `addSystem`, so the call grows by a field from now
  on. `migrate` moves the arguments; a class that extends `LoopRegistry`
  changes its override by hand.
- **A hook an outside author implements takes one object that can
  grow.** An occlusion test is handed
  an `OcclusionQueryContext` that says which view is asking, a projection
  a `ProjectionRequest` with the target's size, and the shadow techniques,
  a contributor's bounds, a compute step's preparation, a cloud fetch and
  a server's party step get a context of their own. `addContributor`
  answers the `Registration` that takes the contributor out. A warning
  reaches you one way, through an `IssueSink`.
- **Masks are 32 bits everywhere.** A default of `~0` was 64 bits on the
  VM and 32 under dart2js, so a node on bit 40 drew on one and not the
  other. `RenderLayers.all` is the default now.
- **A light made with no intensity is a sun or a bulb**, as a `Light3D`
  already was. A `LightNode` used to get 5,790 lux or candela whatever its
  type, a floodlight for a table lamp. The view's default scene is lit by
  the brighter sun now.
- **Numbers carry their units.** A type that lives in a world takes the
  world's numbers, the water's sun is in lux and its glow in nits, and a
  saved pose turns as its body does (`BodyPose.orientation`).
- **Plugins reach further, and break less.** A Wasm module can drive a
  render step, and the sample draws on all four backends. A
  plugin's broken pass skips that pass and names the plugin, and the
  frame still draws. A frame graph that cannot compile is a
  `PluginException`. A node the graph refuses is left out and named, and
  the rest of the frame draws. A plugin's vertex layouts
  are refused until something can bind one, rather than accepted and
  ignored. A Wasm system declares the fields it reads and writes, so the
  loop orders two modules that touch one field, and in a browser, where
  fuel cannot be counted, a render module that takes longer than 50 ms
  is switched off. `Flutter3dView` takes a `RuntimeShaders`, so a data
  plugin's materials install in a view too. A plugin's tests get
  `PluginTestHost`, which the engine keeps compiling as its calls grow.
- **The hardware layer answers to Direct3D 12** as well as Vulkan, Metal
  and WebGPU. A back face's stencil masks and an exact integer clear are
  features a device has or lacks, a shader error the device reports late
  reaches the app, and a bit-exact kernel computes `sin`, `cos` and `pow`
  one way on every backend. GPU timings are a stream that any number of
  listeners hear, a registry opens a backend by its `BackendId`, and a
  pipeline's descriptor is checked before a backend builds it.
- **Formats.** The material language is at version 4 (the standard model's
  injection points moved), and a version 3 material still reads. The
  network wire refuses protocol 3.0 by name. A project file keeps the
  sections it does not know and writes the safe-to-copy flag. `pad_input`
  and `flutter3d_pointer_lock` end with `close()`. The units contract now
  covers sound: a gain is a linear amplitude factor, and a level in
  decibels says so in its name.
- **A new viewer starts on the widgets.** `flutter3d create project --kind
  viewer` writes `Scene3D`, `OrbitCamera3D`, a sun and a `Model3D`, the
  shape the quickstart teaches.
- **Liquids live in their world.** Spilt liquid lies down as a puddle, the
  air holds water, and a fluid's step goes where the hardware layer puts
  it. The river's water is stepped and its surface built on the GPU.
- **Testing a game.** Each edge of the engine ships its fake beside it, so
  a game is tested without mocking the simulation. The site has a page for
  it, [Testing a game](https://flutter3d.pleion.dev/reference/testing-a-game/).
- **Replays** name the physics they were recorded on and check the
  simulation they are played back on.
- **A cookbook.** Twenty-six tasks, one file each and none over forty lines
  of code,
  in [`examples/cookbook`](https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook).
  CI draws a frame of every recipe on the software rasteriser.

The full list is in each package's CHANGELOG, under `1.0.0-rc.2`.

### What 1.0 is

The short version. The [longer one](https://flutter3d.pleion.dev/reference/what-1.0-is/)
is on the site.

- **Semver, checked by CI.** Every public name is in a committed snapshot,
  and a change that breaks one without a major version fails the build.
  The command line is held the same way.
- **Four backends behind one hardware layer**: Impeller through Flutter
  GPU, WebGPU, WebGL2, and a software rasteriser in plain Dart. The app
  picks one at run time and falls back with a banner when it has to.
- **A run happens the same way twice.** A fixed step, ordered phases, and
  arithmetic chosen to round the same everywhere, so a run is a tape and
  the tape replays it. Bug reports, rollback netcode and laboratory runs a
  server checks are all built on that.
- **An agent edits what you edit.** The level editor and the model editor
  are MCP servers too, and every package ships agent skills.

### What is not proven yet

I would rather say this here than have someone find it.

- **Phones.** Frame pacing is measured on a Mac: 660 frames of the shooter
  tape, p99 12.25 ms, no frame over 50 ms (`doc/pacing/macos.md`). No
  phone has a pacing file in the tree yet. **(question for Dmitrii: the
  A55 and iPhone 13 runs and the two-hour soak, done by the tag, or
  stated here as not measured?)**
- **The C physics core across platforms.** dart2js and dart2wasm agree
  with the native library on all 22 digests of the two tapes
  (`doc/parity/c-core.md`). The Android, iOS, Linux and MSVC columns of
  that table still read "to measure". The Linux and MSVC columns come from
  the tape-parity workflow, which runs on the tag; Android and iOS are
  played by hand. **(question for Dmitrii: the four columns as they stand
  at the tag.)**
- **Windows.** CI builds the games and the editor and runs the native
  physics tests under MSVC. Nobody had played a game on Windows when I
  wrote this. The session that will is written down in
  `doc/windows-session.md`, and no `doc/windows/<date>.md` from it exists
  yet. **(question for Dmitrii: played before the tag, and with what
  result, or does this line stay as it is?)**
- **The nightly on the GPU runner.** rc.2 waits for three green nights
  in a row (`tool/nightly_badge.sh`). **(question for Dmitrii: the count
  on the badge at the tag.)**
- **App sizes.** A web build of `flutter3d_app`'s example loads 1.78 MB
  with its shaders. A release APK of the same example for arm64 is
  20,775,093 bytes, 19.8 MiB (measured 2026-10-19). The IPA is not
  measured yet. **(question for Dmitrii: an IPA number by the tag, or
  "not measured"?)**

### What comes next

`1.0.0-rc.3` adds to this contract and changes nothing in it: the
viewer widget, text and sprites, video on a surface, more lighting models,
terrain and WebXR, and the cookbook loading its models from the model hub.
1.0.0 follows rc.3, once the hub's server is running.
**(question for Dmitrii: "changes nothing in it" is a promise in your
name. Keep it as written, and say a date for rc.3 or leave dates out?)**

Bugs and questions: **(question for Dmitrii: which of the issue tracker,
Discussions and a chat channel are open on the day, and their links.)**
