# flutter3d — architecture

**An independent implementation of a real-time 3D engine for Flutter**, written
in this repository from the geometry layer up. It is not a fork, a binding or a
wrapper around another engine, and it is not affiliated with the Flutter team.

This document states how the system is put together and why each part has the
shape it does. It is the single design reference for the repository; READMEs say
what a package is *for*, and this says how the pieces fit.

Flutter 3.47.0 stable, Dart 3.13.0. Where a fact depends on the SDK version, the
version is named.

---

## Contents

1. [What the engine is](#1-what-the-engine-is)
2. [The constraints that shape the design](#2-the-constraints-that-shape-the-design)
3. [The package map](#3-the-package-map)
4. [Rendering](#4-rendering)
5. [Scene and camera](#5-scene-and-camera)
6. [Materials, shaders and lighting](#6-materials-shaders-and-lighting)
7. [The backend contract](#7-the-backend-contract)
8. [Assets and formats](#8-assets-and-formats)
9. [The simulation layer](#9-the-simulation-layer)
10. [Physics](#10-physics)
11. [Input, audio and UI](#11-input-audio-and-ui)
12. [Extension points](#12-extension-points)
13. [How correctness is held](#13-how-correctness-is-held)
14. [Performance characteristics](#14-performance-characteristics)
15. [Limits](#15-limits)
16. [Distribution](#16-distribution)

---

## 1. What the engine is

A real-time 3D engine on Flutter GPU, a game layer on top of it, and the games
and tools built from both. It exists to build 3D games and interactive 3D applications in
Dart from one codebase, on desktop and on the web.

Three properties govern every decision below:

- **Abstraction over the graphics API.** Five independent backends (Impeller,
  WebGL2, WebGPU, wgpu-native and a software rasteriser) implement one interface, and user code names none of them.
- **A deterministic simulation.** The same start fed the same intents reaches the
  same place, exactly.
- **Game code separated from the subsystems.** The simulation does not know how a
  frame is drawn.

**Target platforms**, stated as a table because "should work" was doing too much
work in the sentence this replaces:

| | Draws | Gamepad | Pointer capture | Built here |
|---|---|---|---|---|
| macOS | yes, Impeller | yes | yes | every commit, and the golden sets |
| Web | yes, WebGL2 | yes | yes | every commit, `--wasm` |
| Android | yes, Impeller (Vulkan) | yes | n/a | played on a handset — a Galaxy A55, touch controls and all |
| iOS | yes, Impeller (Metal) | yes | n/a | simulator, clean; no physical device yet |
| Windows | built, not yet played: wgpu-native first (Direct3D 12), then Impeller, then the software backend | XInput | Raw Input, `ClipCursor` | CI builds the five games and the editor |
| Linux | runs: Impeller where the runner turns Flutter GPU on, then wgpu-native (Vulkan, run on Mesa's lavapipe only), then the software backend | joystick devices | GDK grab, X11 only | CI builds the five games and the editor; built and started here in an arm64 container |

**Windows and Linux are built, not played.** Every game and the editor has
a `windows/` and a `linux/` runner, and the CI desktop job compiles each of
them, which is also the only place the native sides of `pad_input` and
`flutter3d_pointer_lock` are compiled: this repository is written on a Mac.
Those sides only forward the platform's own numbers, and what the numbers mean —
XInput's stick y pointing up, the `xpad` driver's button order, a Linux
trigger resting at −32767 — is read in Dart and tested there. Nobody has
yet held a controller in front of either. Under Wayland the pointer cannot
be warped, so a captured mouse stops at the window's edge.

**On Linux the games run, but not yet on Impeller.** All five games and the
editor were built with Flutter 3.47.0 in an Ubuntu arm64 container, and the
plugin libraries of `pad_input` and `flutter3d_pointer_lock` were compiled and
registered there. The dungeon ran under Xvfb, loaded its level and kept
running. On that run Impeller would not start: the Linux embedder keeps
Flutter GPU off unless the engine is given `--enable-flutter-gpu`, so
`openDevice()` moved on to the next backend. With the switch on, Impeller's
GLES backend then compiled our shaders as GLSL ES 1.00 and refused the ones
that read `gl_VertexID`. That was on Mesa's software rasteriser (llvmpipe), and a
real GPU may behave otherwise. A Linux build that draws through Impeller
needs that switch set by the runner. Since 1.0.0-rc.1 no stage reads a
built-in index on that target: `lib/vertex_index.glsl` and
`lib/instance_index.glsl` make it an attribute under
`IMPELLER_TARGET_OPENGLES`, which the Impeller backend feeds from a buffer of
0, 1, 2 … in a slot after the pipeline's own, and `tool/ci.sh` runs the
conformance harness through Impeller under Xvfb on Linux. Since 1.0.0-rc.5
the bundle's OpenGL ES section is GLSL ES 3.00, because Mesa refused the
1.00 text of every stage that samples a named level.

Android has been played on a real handset — the platformer on a Galaxy A55,
where Impeller picked Vulkan by itself, rendered clean, and the on-screen
stick and buttons answered the questions only a phone can ask. iOS runs
clean in the simulator on Metal and still awaits a physical device. One
warning for anybody testing on the Android *emulator* rather than a phone:
Flutter refuses the emulator's Vulkan and Impeller-on-GLES fails on the
translator's missing ES2 extensions, so a white screen there says nothing
about real devices — `ImpellerBackend: "vulkan"` in the manifest fixes the
emulator and must not ship.

**Flutter GPU is a per-application setting on every platform, and it fails
silently.** Apple platforms want `FLTEnableFlutterGPU` in `Info.plist`; Android
wants `io.flutter.embedding.android.EnableFlutterGPU` in the manifest, which the
engine reads with a default of false. An application that has not set it fails to
initialise the shader library and draws nothing, with nothing in the log naming
the cause — which is why a scan checks every application against every platform
it has ([§13](#13-how-correctness-is-held)). Two games had already shipped
Android builds without it.

`FLTEnableImpeller` is set beside it: Flutter GPU requires Impeller, which is not
the default renderer on macOS, and a default is a thing that can change.

**Dependencies are close to none.** The render core, the physics, the game layer,
the software rasteriser and the particle system are written here. External:
`vector_math`, an audio backend and the Flutter SDK; `flutter_bloc` only in
seven of the applications, and in no package. That is not an end in itself: there is no
Dart equivalent of Jolt, assimp or miniaudio, and an FFI wrapper breaks the web.
The price is that all of this code is tested here
([§13](#13-how-correctness-is-held)). Licences are MIT/BSD/Apache/zlib; no GPL.

**One set of units, written down.** Metres, seconds as a `double` in the
simulation, radians, Y up in a right-handed frame, linear colour unless a name
says sRGB, photometric light, and world positions as `WorldPosition` in double
precision. [docs/CONTRACTS.md](docs/CONTRACTS.md) is the contract, and every
signature and format refers to it rather than restating it.

---

## 2. The constraints that shape the design

These are properties of the channel, verified by reading the Dart that ships
inside the SDK rather than inferred from documentation. Most of the architecture
follows from them.

**Shaders are compiled ahead of time into a bundle.** There is no runtime
compilation, so a material graph cannot be assembled while the game runs. The
engine uses **AOT permutations: one shader per lighting model**. The bundle format
is tied to the SDK version, so it is rebuilt whenever Flutter moves — a structure
scan compares the bundle's timestamp against its sources.

**Compute passes are not exposed on flutter_gpu.** Compute exists in Impeller,
and `impellerc` accepts `--input-type=comp`, but the Dart API does not surface
it. The hardware contract has had a compute shape since 0.8.0
([§7.6](#76-compute)), which WebGPU and the software rasteriser run and Impeller
and WebGL2 refuse, and the renderer's own frame dispatches none of it. So GPU
particles, GPU skinning, GPU culling, indirect draw and GPU sorting of
transparent objects are still unavailable; all of that runs on the CPU. What
every backend does have is a render target a full-screen pass can read from and
write into in turns, and `FieldPass` is that path.

**Reflection cannot answer "bind or not".** A shader that *declares* a uniform
block but reads nothing from it still reports the block at a non-zero size, while
the compiled Metal function has no buffer for it. Binding such a phantom block is
a `SIGSEGV` inside `setFragmentBuffer:offset:atIndex:` with no Dart stack trace,
and a `sizeInBytes == null || == 0` check does not prevent it. The engine
therefore carries its own permutation metadata — the `usesFragInfo`,
`usesMaterialMaps`, `usesEnvironment` flags on `LightingModel` — and
`tool/build_shaders.sh` prints the compiled binding table after every build so the
hand-written metadata cannot drift from it unnoticed. The same applies to
samplers: one the shader never reads is dropped from the signature.

**Since 0.8.0 the engine's own stages carry the compiler's answer instead.**
`flutter3d_impeller/tool/stage_bindings.dart` reads impellerc's reflection of
the compiled Metal function and writes three tables into `flutter3d_shaders`:
`stageBindings`, the blocks and samplers each stage kept; the layout of each
block's members, per stage, since one block name can be wider in one stage than
in another; and a class per block with one preallocated array per member. A test
holds all three to a fresh compile. Every backend hands the first two to its
stages as `ShaderHandle.kept` and `ShaderHandle.layouts`, and an encoder refuses
a block or sampler the stage dropped before anything reaches a driver. That is
what makes the 0.7.1 crash, an unlit draw handed a light list its Metal
function had no slot for, impossible whatever a caller asks. The `uses…` flags
stay as the fallback for a stage from an application's own bundle, which comes
with no table.

**Uniform blocks are reflected by struct type name, textures by variable name.**
For `uniform FrameInfo { … } frame_info;` the key is `FrameInfo`; for
`uniform sampler2D base_color_texture;` it is the variable. Unused members of a
block disappear from reflection, so writing code tolerates missing members.

**Arrays in a uniform block work.** `vec4 lights[8]` survives into the compiled
struct at the std140 size, with the member after the array at the right offset.
Individual elements are not reflected, so the array is written as one contiguous
block from its base offset — correct, because the std140 stride for a `vec4` array
is a flat 16 bytes. This is what the lighting design rests on.

**One render pass per command buffer.** Metal allows a single encoder open at a
time and flutter_gpu offers no way to end a pass; a second pass on the same buffer
aborts the process. A multi-pass frame is therefore a command buffer per pass,
submitted in order — buffers on one queue execute in submission order, so pass
ordering comes for free.

**`CommandBuffer.submit()` is asynchronous.** Resetting a host buffer immediately
after submitting rewinds a bump allocator the GPU is still reading. The engine
keeps a ring of host buffers sized by the frames in flight, which is three.

**A pass's clear covers the whole attachment**, whatever the viewport says, while
`setViewport` and `setScissor` are pass *state* and take effect part way through.
Together those two facts are what make an atlas affordable: six cube-shadow faces
are six viewport changes and six draws inside **one** pass that clears once, not
six passes.

**Dart has a GC.** Every `Vector3` is a heap object, so hot paths use pooled
temporaries, `Float32List` storage, in-place `Matrix4` operations and `out`
parameters. GC jank eats the frame budget faster than draw calls do.

**`sampleCount` is 1 or 4.** `StorageMode.deviceTransient` is tile memory: a
direct saving for MSAA and depth attachments, and such textures cannot be bound to
a shader. `Texture.asImage()` goes from a GPU texture to a `ui.Image` with no CPU
copy, and is the bridge into the widget tree.

---

## 3. The package map

66 packages and 17 applications in one pub workspace, with the
packages' examples beside them — one `flutter pub get` for the repository.

### 3.1 The layering rule

> **`flutter3d_sim` depends on neither `flutter3d` nor Flutter.** The
> simulation, the level format and the collisions know nothing about how a
> frame is drawn, nor that a screen exists — a checked claim, see §3.4.

Everything else follows from it. The things that break quietly — a collision
passing through a wall once in a thousand steps, a jump of different heights on
different monitors, a keypress eaten at a low frame rate — are reachable from an
ordinary unit test, and none of the three is visible in a screenshot.

`flutter3d_app` and `flutter3d_game` are where the two sides meet: the first
loads a level into a scene for any application, the second draws what a game's
simulation moves. A genre keeps the same split inside one package — its
simulation library names no renderer, and its `bridge.dart` does.
`flutter3d_physics` and `flutter3d_sim` are pure Dart with no Flutter, so their
tests run under `dart test` — and so does a whole simulated run, which is the
point of §3.3.

### 3.2 The packages

| Package | Owns |
|---|---|
| `flutter3d_hardware` | The graphics vocabulary a backend implements: devices, encoders, handles, formats, and the optional compute shape. Names no graphics API. Plain Dart. `trace.dart` beside it records any device's calls as a `.f3dtrace` and replays them on another ([§13](#13-how-correctness-is-held)) |
| `flutter3d_impeller` | The backend over `flutter_gpu`, and the compiled shader bundle |
| `flutter3d_webgl` | The WebGL2 backend, and GLSL translated from `flutter3d_shaders` |
| `flutter3d_webgpu` | The WebGPU backend, and WGSL with its reflection, translated from `flutter3d_shaders`. The only backend whose shaders are not the same text the others read |
| `flutter3d_cpu` | A software rasteriser: a second reference, and rendering with no GPU |
| `flutter3d_conformance` | The contract suite every backend passes, and the plugin suite of the loop (`plugins.dart`) |
| `flutter3d_conformance_render` | The render checks: a plugin's points in the frame drawn through the renderer on a backend. Apart from the contract suite because it needs `flutter3d_core`, which a backend's dev dependency on the suite should not pull in |
| `flutter3d_shaders` | The GLSL the three hardware backends compile (WebGPU after translating it to WGSL), the list of required entry points, a separate manifest of compute stages, and the tables generated from the compiler's reflection: what each stage keeps, each block's layout, a class per block ([§2](#2-the-constraints-that-shape-the-design)) |
| `flutter3d` | The engine's thin Flutter shell over `flutter3d_core`: `BundleAssetSource`, `defaultImageDecoder`, `ModelAsset`, `bindMaterial`. Re-exports, by name, what an application spells of the core, the graphics vocabulary and the foundation's value types; not the simulation, the physics or the audio, which a game names or takes through `flutter3d_game` |
| `flutter3d_core` | The engine's rendering core with no Flutter SDK behind it (mcp-03n): scene graph, render list, passes, materials, animation, and asset loading down to an injected reader or decoder — and two libraries under it that import on their own: `geometry.dart`, the mesh vocabulary every decoder and every editable mesh share (`MeshData`, `VertexLayout`, tangents, morph targets, `TriangleBvh`), and `formats.dart`, model documents, their decoders (glTF, OBJ, STL, `.f3d`, and FBX refused with a reason) and writers (the same four and `.usdz`) as `ModelDecoder`/`ModelWriter` values, material files, and the PNG, JPEG and zlib codecs a texture needs ([§8.1](#81-model-decoding), [§8.6](#86-writers)). Plain Dart |
| `flutter3d_samples` | The Khronos test models the decoders are checked against and the demo browses. Fixtures, so that a game depending on the engine does not carry them |
| `flutter3d_demo_content` | What the repository's demo games are made of and the engine is not: the shooter's roster, crypt and staging, the strategy map's water, fire and stones, and the repository's own hygiene checks over the demos. Not published |
| `flutter3d_particles` | The particle simulation and what draws it: `ParticleSystem`, emission, affectors, curves, and the billboard and mesh pass contributors. The contributors draw through `flutter3d_core`, so `flutter3d_model_core`'s `BakeParticleSystemJobRequest` depends on it directly. Plain Dart |
| `flutter3d_effects` | The elements' water and fire, drawn: `LiquidView` (a water's surface with the `LiquidLook` material, its falling sheet, drops and bubbles), `FireView` (flames, lit smoke, embers, firelight, charring), and `Elements`, which draws and sounds an `ElementsSimulation` and keeps the looks and views its bodies and waters do not hold; `liquidMeshes` draws a liquid in a vessel. Read off `flutter3d_elements` and `flutter3d_physics_native`, drawn through `flutter3d_core` and `flutter3d_particles`. Plain Dart |
| `flutter3d_elements` | The elements' simulation, with nothing that draws it: `ElementsSimulation` steps the world, the flames an `Igniter` holds, the waters, the followed game objects and every `ElementHook` over the world's fields; its events, the registries plugin elements fill, and `ElementsSimulationPlugin`. Out of `flutter3d_effects` in 1.0.0-rc.1, so a server replays the fire and the water with no renderer. Plain Dart |
| `flutter3d_physics` | Collision world, character controller, rigid bodies, spatial grid, an XPBD cloth solver. Re-exports nothing: what a world is made of is `flutter3d_matter`'s, imported from there. Plain Dart |
| `flutter3d_matter` | What a world is made of, with nothing that moves it: `WorldProperties` (gravity, air, wind, medium; the step rate is the loop's), the standard world, the constants of nature, and the `MaterialCatalog` of `PhysicalMaterial`s the native core's C header is generated from. A material's property is a `PropertyLaw` of the state a body of it is in (`ConstantLaw`, `TableLaw`, `FormulaLaw`, an open base), and the catalog's number is that law at the reference state. Out of `flutter3d_physics` in 1.0.0-rc.1, so the audio core and the particles read the air and gravity without the collision world. Plain Dart |
| `flutter3d_physics_native` | The physics core in C11, compiled from source by a build hook: rigid bodies stepped through `dart:ffi` natively and as WebAssembly in the browser, the water and fire `flutter3d_elements` steps and `flutter3d_effects` draws. `flutter3d_physics` is its reference |
| `flutter3d_foundation` | The values every package speaks, under all of them: `Flutter3dException` and its four families, `WorldPosition`, `LinearColor` and their crossings into `vector_math`, `Issue`, the file envelope (`FormatSpec`, `FormatDocument`), `Registration`, `Portable`, and `Unit` and `Quantity`, the units every number is measured in. Depends on `vector_math` alone. Out of `flutter3d_plugin_api` and `flutter3d_physics` in 1.0.0-rc.1. Plain Dart |
| `flutter3d_hub` | The model hub's client contract: the reference format `<uuid>@<n>` with an optional `#sha256=`, fixed for good and read by one function, the refusals, the cache policy, and the server protocol with its version and schemas, snapshotted in `api/flutter3d_hub.hub`. No network code in 1.0.0-rc.1. Over `flutter3d_foundation` alone, so the core can name a hub model as an asset source without a network client. Plain Dart |
| `flutter3d_fields` | Fields and subsystems: `FieldDeclaration` (a 3D grid of one quantity in a `Unit`, its transform in world positions, its residence in host memory, a device's buffer or a 3D texture, the one step that writes it and the steps that read it), `HostField`, `FieldResidenceException`; a solver as a `Subsystem` declaring what it reads and writes, its place in the step and the profiles that switch it on. `FieldRegistry` and `SubsystemRegistry` are implemented by the simulation's loop, and `SimulationVersion` is composed from the running subsystems. Its own version, over `flutter3d_plugin_api` and `flutter3d_foundation`, naming nothing that draws. Plain Dart |
| `flutter3d_plugin_api` | What a plugin is written against: `Flutter3dPlugin` and its manifest, the `PluginHost` and its registries, the loop's phases, the event bus's types, what a step publishes (`PublishedState`), and `PluginManager`, which checks versions, orders dependencies and switches plugins at step boundaries ([§12](#12-extension-points)). Its own API version; depends on `flutter3d_foundation` alone and re-exports the foundation types its signatures name. The registries a package fills are declared by that package (`DecoderRegistry` in the core, `EntityKindRegistry` and the simulation handle in the simulation, `EditorRegistry` in the editor's core, `McpToolRegistry` in `flutter3d_mcp`). Plain Dart |
| `flutter3d_plugin_runtime` | Plugins loaded while a game runs: data plugins read from a `.f3dplugin` document, sandboxed Wasm modules stepped by a deterministic interpreter, and expression systems, read but refused at install until the expression language evaluates them ([§12.1](#121-plugins)). Reads every other section through the plugin API's `DataSectionRegistry`, and depends on the plugin API alone |
| `flutter3d_post` | Post-processing as plugins, one library per family (`light`, `shading`, `reflections`, `atmosphere`, `motion`, `style`), each effect a `RenderStepAddon` that is the switch of its render step, and `standard.dart`, all six in one list. One `flutter3d_plugins:` marker per library. The passes are still drawn by `flutter3d_core` ([§12](#12-extension-points)). Seven packages until 1.0.0-rc.1. Plain Dart |
| `flutter3d_game_kit` | The gameplay parts of the demos another game would use, moved out of them, a library each: reactions and the soundtrack's cue sheet (each with a view plugin on the bus's frame channel), the ghost of a run, seeded levels, the world past the simulated part (daylight and the horizon). Five packages until 1.0.0-rc.1; none names a genre ([§12.1](#121-plugins)). No native code |
| `flutter3d_game_physics` | The gameplay parts that need the native physics core, split from `flutter3d_game_kit` so a game without them compiles no C and fetches no wgpu-native: the ragdoll, wrecks, party sessions, and the elements heard and lit (`ElementSounds`, `DaylightOnWater`) |
| `flutter3d_game_ui` | Every widget around a game, a library each: the HUD pieces (with the stereo panel, the minimap and the automap), touch controls (one stick-and-cluster layout, the vehicle layout, and the stick, buttons, pedals, toggles and slots they are made of), settings (the panel, its sections, rebinding, privacy), theme (`GameUiTheme`, `Flutter3dGameLocalizations`), access (rings by role, colour-vision roles, events spoken to screen readers), screens (title card, credits held to `LICENSES.md`, ending and scoreboard, the loss screen, cutscene overlay, the lens), photo mode, and capture (reels and the share strip). Six packages until 1.0.0-rc.1, and the widgets of `flutter3d_game` joined it then |
| `flutter3d_camera` | The virtual cameras: priorities, blends, framing by targets, walls, impulse shake seeded by the step, placed in the frame phase `camera`; the four genres' cameras are presets of it, over the `CameraRig` and the photo-mode `PhotoCamera` that moved here from `flutter3d_sim`, and a cutscene's picture (`SequenceView`: the camera's pose, the fade and the subtitle of a frame, read off the `SequencePlayer` the step moves). `flutter3d_addon_camera` until 1.0.0-rc.1. Plain Dart |
| `flutter3d_sim` | The simulation: `EngineLoop` and the event bus, fixed step (`WorldTiming`, `standardStepRate`), ECS, level format, actors, navigation, saves, replays, and the handle a view holds of a simulation (`SimulationHandle`, `LocalSimulation`, `IsolateSimulation`, the named questions of `SimulationQueryRegistry`). No camera: what places a view lives in `flutter3d_camera`; the lightmaps (a level asset baked from its brushes), the sequence player (stepped, firing signals, directing actors; what it shows is `flutter3d_camera`'s) and a light's flicker (level data the step reads) stay. Plain Dart |
| `flutter3d_net` | The network core on the simulation: one `PeerWire`, rooms, `WireHello` and `RollbackSession` for two machines or a party, the relay's WebSocket transport, and parties found by code. Plain Dart |
| `flutter3d_net_webrtc` | A `flutter3d_net` wire over a WebRTC data channel: rollback peer to peer, with the relay carrying only the handshake |
| `flutter3d_voxel` | A world of blocks: chunks, a seeded terrain, edits kept as deltas, greedy meshes to draw and boxes to collide with, and the navigation mesh baked again where an edit landed. Plain Dart |
| `flutter3d_education` | Virtual laboratory simulations built on `flutter3d_sim`'s stepping and recording primitives (`lab.dart`, `edu-04`'s pendulum the first), the experiment document and a lesson's steps; the chemistry bench is its `example/`. `flutter3d_lab` until 1.0.0-rc.1. Plain Dart |
| `flutter3d_education_lti` | LTI 1.3 launch, grade passback and xAPI reporting, and `CheckReporter`, which carries a lesson's answers to both; what `cloud/lti` serves a launch with. `flutter3d_lti` until 1.0.0-rc.1, then `flutter3d_education`'s `lti.dart`; a package of its own so that what reads an experiment resolves no cryptography. Plain Dart |
| `flutter3d_game` | What a game adds to an application that is not a widget: keyboard, gamepad and touch input, accessibility settings, the run and its timeline, the settings and their controller, rebinding, the saves, and actor and fixture visuals. Its widgets are `flutter3d_game_ui`'s. Stands on `flutter3d_app` and `flutter3d_sim`. The engine's one facade (`reexportsAllowed` in `tool/structure/boundaries.dart`): re-exports `flutter3d` through a list of every name it exports (a name added to `flutter3d` reaches the facade once somebody lists it) and, by name, from `flutter3d_app` `Flutter3dView`, `Flutter3dEngine` and the level loading, from `flutter3d_sim` the level, `EngineLoop` and `InputState`, from `flutter3d_physics` the collision world, and from `flutter3d_audio_core` the listener, emitters and sound bank; nothing else of them |
| `flutter3d_game_shooter` | Shooter rules: weapons, hitscan, projectiles, inventory, monsters |
| `flutter3d_game_platformer` | Platformer rules: runner, coins, hazards, checkpoints |
| `flutter3d_game_racing` | Racing rules: cars, circuits, laps, ghosts |
| `flutter3d_game_strategy` | Strategy rules: ground made of samples, a crowd that takes orders, flow fields shared by destination, an economy, a policy that plays a side, fog each side has to walk into |
| `flutter3d_audio_core` | 3D positioning, voice limits, mix buses, the backend seam; a Doppler shift reckoned against the world's air from `flutter3d_matter` |
| `flutter3d_audio` | The core re-exported, plus loading and streaming through SoLoud |
| `flutter3d_app` | What any application on the engine is assembled from: which backend a build draws through, the surface a frame reaches Flutter through, `Flutter3dView` (its options in four final, const groups with a full `copyWith`, `DeviceSettings`, `ViewSettings`, `LoopSettings` and `PluginSettings`, so an option a minor adds lands in one group with a default; the simulation placed inline or in an isolate by `LoopSettings.simulation`; the scene's pipelines warmed a slice at a time once the device is open; a closable banner when the GPU backend would not start and the software rasteriser draws; an `EngineLog` per engine), widgets in the scene (`Scene3D`, sugar on `Flutter3dView` taking the view's four groups whole, over `SceneSurface`; every public widget `final`; identity by key, nothing reloaded on a rebuild, a widget gone released; `Mesh3D.onTap` and `Model3D.onTap`, both handed the `HitResult` with the part hit, `OrbitCamera3D`, `Light3D.sun()` at 15 000 lux and `Light3D.lamp()` at 800 lm in candela), a level loaded into a scene, the scene published to the platform's accessibility layer, and storage. The modeller, the editor and the lessons use it and nothing above it |
| `flutter3d_stereo` | Stereo rendering: a rig of two eyes under a head, the widget that draws the pair into one frame, and the settings a pair can have |
| `flutter3d_level_scene` | `LevelScene`, which turns a level into brush meshes, materials, lights, probes, decals, mirrors and screens with no Flutter, and `meshDataOf`. Out of `flutter3d_editor_core` in 1.0.0-rc.1, so the application's level loader and the editor both stand on it and the application resolves no editor. Plain Dart |
| `flutter3d_editor_core` | The headless half of a level editor: the document being changed and undone, the handles a pointer hits, the palette a level builds out of itself, the project a template becomes; the seeded level generators; and `LightOptimizer`, which finds fewer lights that light a level the way it was lit. Plain Dart |
| `flutter3d_editor_widgets` | Editor controls the modeller and the level editor share instead of each keeping its own copy — `ui-27`'s own package: `SectionLabel`, `NumberField`, `ColorField`, `RangeSliderField`, `EnumField`, `TextureSlotRow`, `TexturePathField`, `ColorSwatchField`, `HintTextBox`/`NumbersRow`, `FieldRow` and `EditorWidgetsTheme` so far |
| `flutter3d_mcp` | The editors offered to an agent, and what their servers share. `editor.dart`: `EditorCommand` as a table of MCP tools over stdio, one document per process, plus the two verbs a caller with no screen needs — a flat listing, and the validator. `model.dart`: the modeller's own commands, the same shape. `kit.dart`: a tool paired with its handler, a server that is a list of them over one session, the two shapes of answer, and a loopback HTTP transport an open application offers its session over. `flutter3d_editor_mcp`, `flutter3d_model_mcp` and `flutter3d_mcp_kit` until 1.0.0-rc.1. Plain Dart |
| `flutter3d_editor_play` | Play from a level editor: the game a level belongs to run with `flutter run --machine`, swapped, restarted and stopped, its devices listed, and a saved level sent to it. What the editor's Play button and the `play` tools of `flutter3d_mcp`'s editor server both run. Plain Dart with `dart:io`, which is why it is not in `flutter3d_editor_core`; `attach.dart` is the part without it, a game attached to by its VM service address, which is the web editor's Play |
| `flutter3d_sim_mcp` | A level an agent plays blind, of whatever `HeadlessGame` a host hands it — step, read back, digest, hand over the run — and many seeded playtests in isolates; and a rendered frame of a level offered to an agent: drawn with no GPU in one of the renderer's debug views, one pixel read back unclamped, the passes the frame graph ran. Names no genre |
| `flutter3d_build_hooks` | What a package's own build hook needs to compile its materials: `compileMaterial`, `MaterialCompilers`, `generateMaterialAccessors`. `flutter3d_effects`' hook depends on it rather than on `flutter3d_build`, so a game resolves no MCP server through the effects. Plain Dart |
| `flutter3d_build` | The `flutter3d` command (`runFlutter3d` in `cli.dart`; `convert`, `create`, `init`, `lights`, `migrate` and `plugins` in `bin/` are one-line aliases of its subcommands, so `dart run flutter3d_build:convert` is `flutter3d convert`), the one-model converter `runConvert` for build scripts, and the build hook that runs it on every build — which also writes `lib/plugins.g.dart` from the dependencies marked `flutter3d_plugins:` — and the bakes that need a renderer or a mesh editor ahead of time: levels of detail, impostors, cluster tables, a file per device class, paged splat captures, six-way smoke sheets, and the light optimizer's command. That is why it depends on `flutter3d_cpu`, `flutter3d_mesh`, `flutter3d_model_core`, `flutter3d_editor_core` and `flutter3d_sim`, and on `flutter3d_viewer_kit` (plain Dart) for its bookmark shelf, `f3d.viewBookmarks`, which `migrate --data` and `doctor` read. Not a dependency of the engine: no game that draws a frame runs it. Plain Dart |
| `flutter3d_testing` | Rendering a scene with no GPU and comparing it against a reference image, by differing pixels or by FLIP; measuring a `QualityTable`; and timing a recorded run frame by frame (`replayPacing`) |
| `flutter3d_lints` | Analyzer rules for code that runs inside a fixed step (no wall clock, no unseeded `Random`, no `dart:math` transcendental where `Portable` answers the same everywhere) and the migration fixes `migrate` and `dart fix` share, as an analysis server plugin |
| `flutter3d_mesh` | The editable half-edge mesh — `EditMesh`, its journal, its operations — that a model decodes into once somebody starts editing it |
| `flutter3d_model_core` | The modeller's own document: `ModelProject`, commands, undo, `ExportReadiness`, its own project file ([§8.7](#87-the-project-file-and-three-undo-models)), and the rig algorithms it runs — bone-name mapping, rest-relative retargeting with a two-bone-IK foot lock, automatic skin weights — which read a rig as nodes and tracks and know nothing of a project — and the pictures of a project: `sceneFromProject`, `renderProject` for an agent's still, `RenderSnapshotJob` for a tiled, supersampled snapshot, each on a device the caller supplies. Plain Dart, for the identical Flutter-SDK-boundary reason `flutter3d_core` is |
| `pad_input` | Gamepad devices on web, Android, macOS and iOS |
| `flutter3d_pointer_lock` | Relative mouse movement: a method channel on macOS, the Pointer Lock API in a browser, which Flutter surfaces on neither |
| `flame_flutter3d` | The bridge to Flame: Flame draws its own layer and the engine its own, with transforms, lifecycle, physics contacts, input and the actors reconciled between them. Numbered after Flame from 1.0.0 (SUPPORT.md, "Versions") |
| `flame_flutter3d_audio` | Sound for a bridged Flame game: the audio scene as a component, silent until the player's first input, and loops that live as long as their component. Numbered after Flame from 1.0.0 (SUPPORT.md, "Versions") |
| `flame_multiplayer` | Turns with a replay for the one watching, a ghost's latest word and a party's spectator, over `flutter3d_net`'s wire and rollback, which it re-exports. Numbered after Flame from 1.0.0 (SUPPORT.md, "Versions") |
| `flame_multiplayer_dashwire` | A dashwire connection as a `PeerWire`, reliable and unreliable delivery kept apart. Numbered after Flame from 1.0.0 (SUPPORT.md, "Versions") |

Applications: the games `apps/flutter3d_demo_dungeon` (shooter),
`flutter3d_demo_platformer`, `flutter3d_demo_racing`, `flutter3d_demo_strategy`,
`flutter3d_demo_arcade` and `flutter3d_demo_river` (both on Flame),
`flutter3d_demo_hollow`, `flutter3d_demo_reef` and `flutter3d_demo_sandbox`;
the tools `flutter3d_editor` (level editor),
`flutter3d_modeler` (the modeller) and `flutter3d_showcase`; and the lessons
`flutter3d_lesson_viewer`, `flutter3d_stereo_lesson_viewer`,
`flutter3d_lab_pendulum` and `flutter3d_lab_incident` — sixteen
applications, the workspace's list. A new project starts from a package's example rather than an application of
its own: `packages/flutter3d_app/example` is an application on the engine and
nothing else, `packages/flutter3d_game/example` is a level to walk around and is
what the editor's game templates copy, and `packages/flutter3d/example` is the
engine's own demo.


### 3.3 Why the simulation is its own package

`flutter3d_game` was a Flutter package, and it was one for **eight files out of
eighty-nine**: five touch and keyboard widgets, one `MediaQuery` read for the
accessibility settings, and one `debugPrint`. The loop, the entity store, the
level format, the saves, the world logic, the actors, the navigation, the camera
rig and the maths imported nothing from Flutter and never had.

That would be a tidiness argument on its own. The reason it was worth doing is
that **a server which verifies a submitted run has to replay it through the same
simulation the player ran.** Not an equivalent implementation and not a rules
check: the moment a second copy of the game logic exists on the server, the
verification stops proving anything about the first. That server is an ordinary
Dart process in a container, and a Flutter SDK there to advance a headless step
is a blocker rather than an inconvenience.

Two things hold the boundary, and the comment above is neither of them:

- **the scan** — `the simulation names no Flutter` in `tool/structure.dart`
  reads this package's `lib/`, `test/` and `bin/` and fails on the first import
  of `package:flutter/`, `package:flutter_test/` or `dart:ui`. Tests and
  binaries are scanned as well as the library on purpose: a suite that needs
  `flutter_test` to run is a suite CI can only run through Flutter, and then the
  claim is true of the library and false of the thing anybody executes;
- **`dart run flutter3d_sim:headless_run`**, which walks a body through the
  shipped crypt level and prints a `DigestTrace`. It is a binary rather than a
  test because `flutter test` would only have proved that the code compiles
  under a Flutter toolchain, which was never in question.

The old invariant this replaces was a sentence in a pubspec — "depends only on
flutter, mouse_capture and vector_math" — which was unchecked, and wrong about
the package it described.

A caller that wants the loop, the level or the saves imports `flutter3d_sim`
for them, and the collision world `flutter3d_physics`, which the simulation
re-exported until 1.0.0-rc.1. `flutter3d_game` re-exported the whole of the
simulation for a while, so the split cost no existing program a line; the
re-export went when the game layer took over the run and the screens, and a
file that only steps a simulation stopped having a reason to name a Flutter
package. The facade names what a first game uses of the simulation, the
physics and the audio again, by name and nothing more.

**And why the editor's core is its own package, which is the same argument
pointing the other way.** `apps/flutter3d_editor` is an application, and nine
files of its `lib/src` named Flutter nowhere at all: the document being
selected in, nudged, resized, duplicated, undone and written back; the handles a
pointer hits; the palette a level builds out of itself; the project a template
turns into. Everything a level editor can get *catastrophically* wrong is in
those files, and everything it exists to show is not.

The reason it was worth moving is that **nothing could depend on them.** `no
package depends on an application` forbids it, and pub cannot express it anyway:
an application is not published, so such a dependency is true only inside this
checkout, on the one machine that has it. That blocked every program that wants
to read a level without a window — a command-line linter, a service that
validates an uploaded level before a player ever loads it, a tool an agent
speaks to. A level is a document, and the programs that most want to say a
document is wrong are the ones with nothing to draw.

Two files stayed behind, and each says what the boundary is: `fly_camera.dart`,
because it reaches `package:flutter3d` for a camera, and `documents.dart`,
because reading a file off a disk is where a crash loses somebody's work and
where a platform gets an opinion. The eight that moved import `flutter3d_sim`
rather than `flutter3d_game` — every type the document is made of has been in
the simulation since it stopped needing Flutter.

The scan holds this boundary with the rule it already had. `the simulation names
no Flutter` reads a **list** of packages now rather than one name, because the
second one arrived and the alternative was a thirty-first rule running the same
regexp over a different directory; `flatDartPackages` in
`tool/structure/repository.dart` says which packages are on it and what each has
a caller for that cannot supply a Flutter SDK.

Since K14 nobody is on it by default. Everything but the adapters is plain
Dart, so a package stands in exactly one of three lists beside it:
`flatDartPackages`, `flutterAdapters` (the packages whose Flutter is their
point: the shell `flutter3d`, `flutter3d_impeller`, the editor's and the
game's widgets, the Flame bridge and the platform plugins), or `flutterLeaks`
(packages on the core's side that still resolve Flutter, each with what holds
it in). `every package is plain Dart or a named Flutter adapter` holds that
and checks each list against the package's graph, so a debt paid moves to
`flatDartPackages` and stays paid. The account is
`tasks/1.0-audits/55-without-flutter-inventory.md`.

### 3.4 Rules that are scanned, not remembered

`tool/structure.dart` walks `packages/` and `apps/` and enforces 182 rules
as the first step of CI. All but two read source text in under a second; the
two snapshot rules run `tool/api` over every published package (its API, and
the tools it offers agents — see §16), and CI asks for both again by name once
the workspace is resolved. They cover the *arrangement* of the code
— who imports what, what a name says, where a thing may live — while anything
about what the code *does* stays a test.

The load-bearing ones:

- **No package names a genre.** Not just imports: a dictionary of forbidden words
  catches `CollisionLayers.monster`, which imports nothing. Words of *fiction* and
  of *one genre's repertoire* are forbidden; mechanisms are not, which keeps the
  list small — `pickup`, `sprint`, `jump`, `platform` and `coyote` are all allowed,
  because each names what a thing does rather than what kind of game it is in. The
  detector splits identifiers on `_` and camelCase humps and compares whole words,
  so `currentLap` fires and `overlaps` does not, and it strips comments, because a
  detector that fires on prose gets deleted.
- **A genre package reaches no other genre**, and **no package depends on an
  application**.
- **A genre camera turns the shared rig.** The smoothing, the impulse decay, the
  shake and the pull out of walls live once, in `flutter3d_camera`'s `CameraRig`;
  the platformer's `FollowCamera` and the racer's `ChaseCamera` are shells over
  it that differ only where a genre should differ — where to look for a runner
  who is turning around, how a car's heading blends between its velocity and the
  track. That was already true and nothing said so, which is the shape a fourth
  genre would break by *addition*: a new camera file, complete-looking, with a
  third copy of the lerp. The scan reads the code rather than the prose, because
  a file that explains the seam while going around it is the case worth catching.
- **The engine names no backend**, and **the hardware layer names no graphics
  API**.
- **A package depends only on the layers below it.** `tool/structure/layers.dart`
  places every package in a layer, from `flutter3d_foundation` (L0) up, as
  `tasks/1.0-boundaries.md` maps them; a dependency on the same layer or
  above, or one the map forbids (the native physics core on the renderer),
  fails, with no list of exceptions: the boundary work kept one while it
  moved the last of them out, and step C emptied it.
- **A package re-exports another only where the list allows it.**
  `reexportsAllowed` in `tool/structure/boundaries.dart` names each
  cross-package re-export with its reason: `flutter3d_game`, the one
  facade; `flutter3d` over the core, the graphics vocabulary and the
  foundation's value types it is the shell of; the plugin API over the
  foundation types its contract names; `flutter3d_audio` over its model;
  and `flame_multiplayer` over the network core that moved out of it. Each
  names what it admits with `show`, the facade's re-export of `flutter3d`
  aside. Beside it, **no dependency is held only to re-export it**, and
  **a package depends on what its code names**: a file that spells a type
  another package declares is in a package whose pubspec names that one, or
  names a facade the list lets carry it, read off the API snapshots.
- **The plugin API declares only the contract**: every type it declares
  is reachable from what a plugin is and is handed, the count is within a
  budget, and no loop phase is named after one package.
- **A step reaches for no clock and no loose dice** — the scan behind
  [§9.3](#93-determinism).
- **The compiled shader bundle is not older than its sources.**
- **Documents agree with the tree**: the test count, the rule count and the
  publishing order are each compared against what is actually there.

The detectors prove they fire before a single file is scanned, and a broken
detector stops the run: a green scan behind a broken detector is worse than a red
one, because people believe it.

---

## 4. Rendering

### 4.1 The frame

```
for each CameraView in ascending priority:
  1. aspect from the viewport → projection matrix
  2. view = camera.node.sceneMatrix.inverted()   (cached by matrixVersion)
  3. extract the frustum
  4. a linear pass over the scene's renderable registry:
       visible? layer mask matched? world sphere inside the frustum? → DrawItem
  5. compute packed keys, sort indices
  6. walk the sorted order: bindPipeline only on a change, uniforms per draw
  7. present
```

No tree traversal and no allocation in steps 4–6.

A frame runs its passes in order — shadows, sky, scene, post — each in its own
command buffer, because [§2](#2-the-constraints-that-shape-the-design) allows one
pass per buffer. `FrameGraph` compiles the pass list and its resources;
`FrameResources` owns render targets and releases them by identity after the
frames in flight have passed.

**The graph as 0.8.0 registers it.** Registration order is the version chain
every read resolves against, so the list below is also the order a resource is
written and read in:

```
point shadows (static) → point shadows → directional shadows → shadow moments
reflection probe 0 … n → irradiance update
render textures → planar reflections
scene → decals → scene color copy → transparent → object ids
(overlay nodes) → reflections → luminance → depth pyramid
ssao → ssao blur → contact shadows → contact shadow resolve
camera velocity → object velocity → reactive mask
  → ssao history → contact shadow history
volumetric fog → light shafts → depth of field → motion blur
temporal resolve → local exposure → bloom → composite
  → spatial upscale → antialias → viewport shading
(present nodes)
```

Every node is registered whether or not its setting is on, because a name has
to be known for a read of it to compile, and an inactive node is culled. So a
frame that switches none of 0.8.0's effects on runs the passes 0.7.4 ran. Each
pass a node opens carries the node's name as `RenderPassDescriptor.label` and
sits in a `Timeline` span of the same name, and `FrameResult.passes` reports
each node's CPU time and, where the device measures it, `gpuMicros`
([§15](#15-limits) says where that is).

### 4.2 The render list and packed sort keys

```
stateThenDepth: [ bucket:8 | pipeline:6 | material:15 | depth:14 ]  → ascending
backToFront:    [ bucket:8 |            invDepth:35            ]  → farthest first
```

The pipeline is the high-order field because shaders are compiled ahead of time:
switching a pipeline inside a pass is the most expensive state change there is, so
sorting by it is structural rather than an optimisation.

**The budget is 43 bits, not 64**, and this table said otherwise for a long
time — twelve bits of pipeline, twenty of material and twenty-four of depth,
which is a scene an order of magnitude larger than the one the code sorts.
Twenty bits are reserved for the draw index the key carries as its payload
(`payloadBits`), and what is left is above. Two consequences worth stating
rather than discovering: opaque depth **saturates past 256 units**, so two
objects further out than that sort by material instead of by distance; and
material ids wrap at 32 767, past which two materials can share one and the
sort quietly gets worse. Neither is a correctness bug — a wrong order costs
overdraw, not a wrong picture — and both are numbers somebody sizing a scene
against this document would otherwise get wrong by a factor of ten.

The transparent key carries no pipeline field at all: back-to-front is the
whole of what correctness requires there, and spending bits on state would take
them from the depth that decides whether the picture is right.

Sorting is a radix sort over packed keys (`sortPackedKeys`), with an ordinary sort
below a threshold of 96 entries, where eight passes clearing a 256-entry histogram
would cost more than they save.

Sort modes are a **setting** on the view rather than a policy welded into the
renderer: `stateThenDepth`, `backToFront`, `frontToBack`, `manual`, `none`.

### 4.3 Passes

**Shadows.** A directional light's shadow pass is a render view whose camera is
the light, with an orthographic volume fitted to the scene. Depth goes into a
**colour** target, because a depth texture cannot be sampled through flutter_gpu,
and the orthographic camera is what makes `gl_FragCoord.z` a linear distance worth
comparing. Front-face culling, PCF 3×3, a depth bias and a normal offset.

**Three cascades, side by side in one atlas.** §15 said for a long time that a
single map was all the directional light had, and that had stopped being true:
`ShadowSettings.cascades` defaults to 3, split logarithmically at
`cascadeSplit` 0.7 over a `viewDistance` of sixty metres. Each cascade fits a
sphere along the view axis and is texel-snapped to its own grid, so the shadow
does not swim as the camera moves; the shader is handed the far and farthest
matrices beside the near one and picks by depth.

The cost is the honest reason to keep the number small: the atlas is
`resolution` × `cascades` wide, so a 2048 map at three cascades is 6144 texels
across. That is the same arithmetic that made a cube tile expensive before it
got its own `cubeResolution` — one number multiplied by a count nobody was
looking at.

**A cascade is redrawn only where something in it changed.** Each tile of the
directional atlas keys on its own matrix and on the casters its volume holds,
each by its `matrixVersion` (a skinned caster by its joints'), so a camera
walking past still casters redraws nothing, and the last cascade, fitted to the
casters rather than to the camera, stays drawn while the camera walks. Casters
marked `shadowIsStatic` go further, the way the cube atlases already did: they
are drawn into a static atlas of their own, and each tile of the frame's atlas
that is redrawn starts from a copy of its static tile through the `ShadowCopy`
stage. That stage writes the stored depth to colour and to `gl_FragDepth`, so
the dynamic casters drawn over it test against the walls already there. A
device without `DeviceFeature.fragmentDepth` (Impeller's OpenGL ES path) gets no
static atlas, since the copy would hold the depth in colour only; every caster
is drawn into each redrawn tile there. As the camera walks, a cascade's texel-snapped matrix moves by whole texels across the
light, and the static tile is then scrolled: copied moved and offset in depth,
with only the static casters that reach the newly exposed strips drawn. A
texture cannot be read and written in one pass, so there are two static
atlases, and a frame that changes a static tile draws into the spare and swaps
them. Over a field of sixty static blocks a walk draws a dozen casters a frame
where redrawing the moved tiles took sixty-eight, and its frames match a
renderer drawing each from nothing to within a rounding at shadow edges.

A near cascade also pulls its depth range back to the furthest caster towards
the light, so a tall caster standing outside the cascade's sphere still shades
the floor under it, and every PCF tap stays half a texel inside its own
cascade's tile.

**The sun's soft shadow is sized in metres.** `ShadowSettings.directionalLightRadius`
is the light's apparent radius in radians; the sun's is about 0.0047. The
search for a blocker and the filter take sixteen taps each on a Vogel disc,
turned per pixel, the gap between blocker and receiver is converted to metres
with the cascade's own depth row, and the penumbra is that gap times twice the
tangent of the radius, in texels of the cascade the fragment lands in. Until
0.8.0 the radius was texels per unit of stored depth, a unit of a different
length in every cascade and every scene, so one setting drew one softness near
and another far. Nought is still the 3×3 kernel.

**EVSM is a filter chosen per frame, made from the depth atlas.**
`ShadowSettings.filter` picks `ShadowFilter.pcf`, `pcss` or `evsm`, and left
null follows the radius as before. Under `evsm` the *shadow moments* node blurs
the directional atlas once, in two separable passes, into exponential moments in
an `r32g32b32a32Float` atlas, made again only when the depth under it was
redrawn, and the lit stages read it with one filtered tap bounded by Chebyshev's
inequality. The depth atlas stays as it was, so static and dynamic casters still
combine on depth, where a minimum works, and the step that does not combine
comes after. The filter needs `DeviceFeature.float32Filterable`, which Impeller
answers false: there the node is skipped as unsupported, the frame counts it in
`FrameResult.shadowsDenied`, and the 3×3 kernel draws.

**A filter is drawn through a `ShadowTechnique`.** The renderer asks the
frame's technique three things: how many cascades, which stage (if any) turns
the depth atlas into moments and how far it blurs, and which of the three
lookups compiled into the lit stages the draws make, with its parameters. The
built-in filters are instances of it and read the settings exactly as the
renderer did before the interface, so `ShadowFilter.custom(…, technique:)` is
the way in for a filter of one's own: its cascade count, its prefilter stage
(from an application's own bundle) and its lookup's parameters run on every
backend. The lookup itself is not a technique's to replace, since it is
compiled into the lit stages; a different one is a lit stage of one's own,
named by a `LightingModel`, which is bound the same `shadow_texture` and
kernel slot.

Point lights use cube shadows in an atlas. Faces store radial distance rather than
depth, because depth is per-face and would seam at every boundary; the shader is
handed the same six matrices that drew them, so there is no second derivation to
disagree. A light keeps two atlases — one for what moves and one for what does not
— and the shader takes the nearest occluder from both; the static half is rendered
once at load, since a dungeon's walls do not move. A spot whose cone is wider
than a cube face is shadowed through the cube atlas as well, like a point light
whose cone still limits where its light falls: one tile opened past a face
spread its texels, its normal offset and its filter over up to fourteen times
the width.

**The static half is redrawn when the rows change hands, when the texture is
reallocated, and when a setting the pass reads changes** — the last of those was
missing, and its absence was a setting that could not be changed at all. Drawing
the crypt twice with opposite `casterFaces` produced two frames identical to the
pixel; the atlas simply kept what the first bake put in it. `StaticBakeKey` names
what the *pass* reads — which side of a caster is recorded, the volume's padding,
the tile size — and deliberately excludes everything the *lookup* reads, since
baking again for a bias would redraw six views of the level per occupied row to
produce the pixels already there.

**A cube face has its own resolution, and that is what paid for the sixth row.**
The atlas is six tiles across and one row per shadowed light, so deriving a cube
tile from the cascade's `resolution` — which is what it did — meant a game asking
for a 1024 sun got 6144 texels across per atlas, 201 MB at four rows, and there
are two of them. Four hundred megabytes of video memory, on a platform where a
browser tab has less. `cubeResolution` defaults to 512, which is about a
centimetre per texel two metres from a torch — finer than the penumbra it is
sampled through — and the golden sets did not move when it changed.

**A normal offset is in texels.** What it clears is the width of one texel of
the map out where the fragment is — the texel records its whole patch of surface
at one distance, and everything else in that patch compares against a distance
measured somewhere it is not. That width is a solid angle and grows with range,
so an offset fixed in metres is right at one distance and wrong at every other:
2 cm was enough beside a lamp and a third of what a floor ten metres out needed,
which showed as that floor shadowing itself across everything the light reached,
stopping dead in a straight line where the floor's own edge projects into the
atlas. Straight edges in a shadow are worth suspecting for this reason — nothing
in a scene of curved surfaces makes one, but the boundary of what a shadow map
contains does.

**Six lights cast at once rather than four**, which is the crypt's own number:
it hangs six torches, and at four rows two of them lit their corner and cast
nothing, with *which* two changing as the player walked. Two torches side by side
behaving differently is what a player reads as broken shadows, and they are right.
Six rows at the tile above is 75 MB against 50; at the tile it inherited before,
the same step would have been 302.

**Reflection probes.** A `ReflectionProbeNode` is the scene seen from a point:
six views drawn straight into the faces of a cube — `ColorTarget.face` names the
attachment — and then convolved into the levels below it by a full-screen pass
per face per level, `ColorTarget.mipLevel` naming each. The convolution is the
same fixed-spiral cosine-power lobe `EnvironmentMap.prefilter` runs on the host,
transcribed for the device, so a chain built either way is the same lobe; the
software rasteriser writes into the array a face and a level own, which is what
keeps `probe-car` comparable across the four sets. A probe is a graph node that
*keeps* its cube, like the atlases: a kept probe is drawn once and again on
`invalidate()`, a rolling one redraws a face a frame after its first six. The
physical model takes the nearest probe whose radius reaches the mesh's centre,
one per object and no blending, and the scene's environment where none does. A
probe is read at its own `intensity` (a ratio) rather than at `Scene.ambientIntensity` (lux):
the sky environment stands in for indirect light and shares the ambient knob, a
probe is that light measured, and a crypt whose ambient sits at six per cent
would otherwise reflect its torch-lit walls at six per cent. The strength
travels in the slot the flat ambient already uses, since a draw reads one term
or the other and never both. A *lightmapped* draw reads no probe at all, which
is that same rule from the other side: a lightmap is this surface's indirect
light measured per texel, a probe's roughest level is a coarser answer to the
same question, and the lit models add the lightmap on top of the environment
rather than choosing — so a wall taking both would count the room's bounce
twice. The walls keep the bake and the probe lights what the bake does not
reach; what a rough dielectric gives up is a specular lobe worth very little.
One whole cube is captured per frame across the scene, so a level with a probe
in every room stands over as many frames as it has rooms rather than paying
four or five sixfold captures of an unculled level on the frame it loads; a
probe waiting its turn binds nothing, and one whose chain is merely stale keeps
showing it. `isCaptured` says when every face stands, which is
what a level holds its visibility culling for — a kept probe captured on the
first frame, after the culler had hidden every room but the player's, would be
a picture of walls with nothing beyond them. A level asks for one with a
`reflection_probe` entity, the format's word and a kind a game puts in its own
vocabulary; the bridge builds the node the way it builds a light, and the
dungeon's generators put one at the middle of every room, which is the second
consumer beside the racing car's rolling one.

Each face is drawn through a mirror. The cube-map table is left-handed — on the
+X face column zero looks along +Z — and a right-handed camera puts every face's
left on the right, so the projection negates x and the mesh encoder flips the
winding it sets per node; a bottom-left backend stores row zero at the picture's
bottom, so there y is negated as well — two negated axes are a half turn, and
the winding stays. Neither sign is visible in a picture, which is why
`probe_faces_test.dart` projects the table's directions
through every face on both origins and `flutter3d_conformance` clears one face
of one level and reads it back through the prefilter stage.

**HDR and composite.** The scene renders into `r16g16b16a16Float`. Tone mapping
(Khronos PBR Neutral), exposure and the sRGB encode happen in a composite pass,
which is what lets anything above display white survive long enough for
post-processing to see it. Bloom is a threshold with a soft knee, a chain of
half-size targets down and a tent filter back up. `LookSettings` adds colour
grading, vignette, grain and chromatic aberration in the same pass; the software
backend mirrors all of it, so the two references can be compared exactly. The
neutral curve is the default of several `TonemapCurve`s (ACES, AgX, Reinhard),
and since 0.8.0 the curve can be a baked display table read in its place
([§4.9](#49-light-occlusion-and-air)).

**Two passes that write numbers rather than pictures, read back a frame later.**
`GraphicsDevice.readback` copies a texture — or one pixel of it — as the passes
before the call left it and answers without stalling on the GPU, and two nodes
are built on it. *Auto exposure*: with `RenderSettings.autoExposure` on, a
luminance node writes the lit scene's log luminance into a 64×64 eight-bit
target, the bytes come back a frame or two later, `ExposureMeter` averages the
band between two percentiles of their histogram — the brightest fifth, so a
dark corridor does not push a torchlit wall past white — and `ExposureAdapter`
moves the exposure towards the answer in stops, at one rate climbing and another
falling, between two limits. The composite exposes each frame with what the
frame before was metered at. Off by default, because every golden is recorded
at the setting's own number; `auto-exposure` is the one scene that turns it on,
instantly, so the captured frame is the frame after any metered one whatever the
clock did between them. *Picking by pixel*: `Renderer.pickPixel` asks the next
frame which mesh is drawn at a point; that frame draws every visible mesh once
more with the `ObjectId` stage into a frame-sized RGBA8 target, reads the one
pixel back and answers with the node whose number came back. Only on a frame
somebody asked, or the node is inactive and culled. What the scene pass throws
away the id stage throws away too: a masked material's fragments under its
cutoff, so a click through a fence's hole answers with what is seen through it.
A frame that fails — in a pass, or before one in the graph's compile — answers
its questions with the failure rather than never. The editor selects with it —
what is on the screen rather than a box a metre wider than the monster in it —
and resolves the level's own batches back to a brush by the ray, which on the
face drawn at that pixel is the face's own. Both are outputs of the frame while
they run, since their consumer is a readback the graph cannot see; the meter
asks for its readback once per answer rather than once per frame, so a queue
that answers a frame or two late holds one copy in the air rather than three.

**Contributors.** A pass can be extended without editing the renderer:
`PassContributor` receives a `PassEncoder` — the recording half of the interface,
with no `submit` — so a contributor cannot end somebody else's pass. Particles are
the first user. A contributor is handed the lights a mesh of its bounds would
get, through `ContributorLights` (the eight slots, the light list and, in a
clustered view, the cells), which is what the six-way smoke stage lights a puff
from; and it may mark the reactive mask of [§4.8](#48-the-frame-over-time)
through `PassContributor.encodeReactive`.

**X-ray silhouettes.** `RenderSettings.xray` names a layer, and every node on it
that survived culling is drawn twice more at the end of the scene pass, after the
transparent half and before the contributors. The first draw *marks*: no colour
(`BlendState.keepDestination`), no depth write, a depth test of `lessEqual`, and
a stencil that stores one wherever a fragment passes — which, after the opaque
half, is exactly the node's visible pixels. The second *paints*: a flat unlit
colour with a depth test of `greater`, only where something nearer is in the
buffer, and a stencil test of `notEqual` one, only where no marked node's visible
part is. Every mark is written before any paint. The stencil is not decorative:
a depth test alone paints a node's silhouette over its own visible half — a far
limb behind a near one — and one monster's silhouette through the monster in
front of it. Both draws go through the same node encoder as the lit draw, so a
skinned monster is skinned three times and a batch is drawn as a batch. A device
whose `DeviceFeature.stencil` is false gets no silhouettes and no stencil calls; a
scene with no layer named gets not one call more than it did before the stage
existed, which is what keeps every other golden the bytes it was. The dungeon's
sensor power-up is the consumer.

**Both extra draws use `Xray`, a seventh fragment shader, and the surface
buffer is why.** It is `unlit.frag` with `F3D_NO_SURFACE_BUFFER` in front of
it, so it declares no second output. Drawn unlit, the silhouette wrote
attachment one wherever its `greater` test passed — which is exactly where the
marked node is *behind* what the depth buffer holds — so a hidden monster's
normal, roughness and depth landed on top of the wall in front of it, and SSAO
and reflections read that buffer as the nearest surface. A blend state could
not take it back: `BlendState.keepDestination` covers attachment zero, and
`setBlend`'s attachment index is honoured on Impeller, ignored on WebGL2 (which
needs `EXT_draw_buffers_indexed` for per-attachment blending) and bypassed
entirely by the software rasteriser's surface write — so the three backends
disagreed about what was left there. A software test renders the same scene
with `showSurfaceBuffer` twice, silhouettes on and off, and requires the two
frames to be equal byte for byte. Since 0.8.0 the index is a promise wherever
`DeviceFeature.independentBlend` is true, which WebGL2 answers only with
`OES_draw_buffers_indexed`; a device answering false still ignores it, so the
silhouette keeps its own stage.

**"Culling" above is doing work, and so is "nearer".** The stage reads the render
list, which is post-cull, so a marked node the frustum test dropped — or one a
level's precomputed visibility dropped, §4.6, which is what the dungeon uses —
contributes nothing. A sensor therefore does not show the monster in the next
room, which is the culler's answer rather than this stage's and is the first
thing to check when one is reported missing. And only opaque geometry writes
depth, so only opaque geometry hides: something behind glass or behind a particle
sheet is in front of everything the depth buffer knows about and gets no
silhouette. A marked node whose *own* material is transparent is unaffected —
both extra draws take their depth state from the override material, not the
node's.

**What it costs is per marked node and is not measured yet.** Two more passes
through the node encoder each, skinning included, so a marked skinned actor is
posed and drawn three times per view where an unmarked one is drawn once; nothing
else in the frame changes, and a frame with no marked node in the list emits
nothing at all. No frame time has been taken for the one application that turns
it on — a vaults frame with the sensor on against one with it off, from the
`Renderer.encodeDraws` timeline event — and until it is, the number to expect is
unknown rather than small. If it turns out to matter, the lever is the pose: the
mark and the paint could skin from the one the lit draw already computed instead
of recomputing it twice.

### 4.4 Culling and level of detail

Frustum culling runs over a flat registry of renderables, with world bounds cached
by `matrixVersion`. A median-split BVH over world bounding spheres backs both
culling and raycasting, and is rebuilt only when a transform version changes.

The BVH is not unconditionally better, and the numbers say when: with 200,000
objects and everything on screen the tree *loses* — 4.6 ms against 2.4 ms linear —
because it can reject nothing, while with the world larger than the view it wins
outright. A rebuild of that scene costs 93 ms, so a large scene that moves every
frame belongs on the linear path.

`LodGroup` switches by the fraction of the viewport an object's bounding sphere
covers, not by distance: the same object at the same distance is worth different
detail through different lenses. Selection happens once per view, before the
render list is built, because the choice changes which nodes are visible. Hidden
levels fall out of culling and picking for free.

A level that knows how far it strays from the full mesh (`LodLevel.error`) is
switched by that instead: projected at the bounding sphere's nearest point, with
the view's height in pixels and the camera's projection (perspective or
orthographic), the coarsest level wrong by no more than `LodGroup.pixelError`
(one pixel by default) wins. Unlike a screen fraction this holds for any viewport
size. A level without an error keeps the fraction rule, and the two mix along one
chain. Both rules keep the finer level for another tenth past its threshold
(`hysteresis`), so an object parked on a threshold does not flicker.

`LodGroup.forMaterials` builds a group from one mesh and several materials, so a
distant object samples a smaller *texture*. It is per object rather than per
pixel, so a floor running to the horizon still aliases, but it covers the common
case of a prop holding a four-thousand-pixel texture while occupying thirty pixels
of screen.

**A converted model brings its own levels, and the chain can end in a card.**
`convert --lods=0.5,0.25,0.1` cuts one level per ratio from every node's full
mesh with `flutter3d_mesh`'s `simplifyMeshWithAttributesMeasured` and measures
each against the full one with `surfaceDeviation`, a sampled two-way Hausdorff
distance written beside the level as `ModelLod.error` (`.f3d` section 27). The
simplifier's own quadric error is not used for this: on a sphere cut to a tenth
it reads four to five times the measured distance. Half the square root of the
ratio stays as each level's screen fraction, for a viewer without pixels to
count; a surface with morph targets stays whole in every level. `convert --impostor` then bakes each node
that draws something from 8×8 directions laid out on an octahedral map, into an
albedo atlas and a normal-depth atlas. The bake runs on the software rasteriser,
so the atlases are the same bytes on every machine that builds them. At run time
`ImpostorNode` is a `MeshNode` drawn with `LightingModel.impostor`: the
`ImpostorVertex` stage turns the card to the eye, and the `Impostor` stage
blends the three nearest views by their barycentric weights and lights the
result diffusely, receiving shadows. A card is one draw and casts no shadow. A
node whose surfaces are skinned or morph gets no card, because its vertices sit
in the skeleton's bind space rather than the node's and a card is one pose. On
five trees at the switch distance 11% of the silhouette differs from the mesh
and the mean colour error is under 13 steps a channel; at the default `cell` of
64 a node costs two 512×512 atlases.

**A mesh the size of a scan is culled a run at a time.** `clusterMesh` in
`flutter3d_mesh` reorders a mesh's triangles into runs of up to 4096, grown
across shared positions and kept near their centre and their average normal,
and `MeshData.clusters` (`MeshClusters`) records each run's box and cone of
normals. No vertex moves and the index buffer holds the same triangles in a new
order, so anything that ignores the table draws the whole mesh. The scene pass
tests each run's box against the view's frustum, its cone against the eye in
the mesh's own space (only where the draw culls back faces, and never for an
orthographic view), and its box against the occlusion test of
[§4.7](#47-occlusion-by-depth) when one is on; the visible runs are packed to
the front of an index buffer kept per node and view, rewritten only when that
set changes. Shadows, probes and layers drawn after the pass still draw the
mesh whole. `convert --chunks` splits every static mesh above
`defaultChunkThreshold`, 65536 triangles, and leaves skinned and morphing
meshes alone.

### 4.5 Instancing

`InstancedMeshNode` draws one mesh at many places in one call: a transform and
a colour per instance, sixteen floats each, stepping once per instance in a
second vertex buffer slot. The particle system had drawn its embers this way
since it existed; this is the same path for ordinary meshes, and the backend
contract already carried everything it needs — `draw(instanceCount:)` and a
per-instance step mode are implemented by all four backends.

**One vertex shader, three passes.** `mesh_instanced.vert` produces the same
varyings from the same `FrameInfo` block as `mesh.vert`, so every fragment
shader in the bundle and both shadow passes draw from it unchanged; what the
renderer adds is a third pipeline variant beside the skinned one, the slot-1
binding and the instance count. An instance is placed **relative to its node**,
so a batch moves with its node the way a child would, and moving a thousand
costs one uniform write.

What the batch is not: it is culled as one, by the union of its instances'
bounds; a translucent batch sorts as one; a ray hits its bounds rather than its
instances; and an instance's scale is expected to be uniform, since a
non-uniform one skews the normal and the stage says so rather than paying an
inverse transpose per vertex. Each is a limit the class states, and each is a
thing to add when a scene asks.

The picture is held twice. `flutter3d/test/instancing_test.dart` draws a
grid of sixteen cubes under a sun that casts, once as a batch and once as
sixteen nodes, and holds the two to within a silhouette's worth of pixels —
not byte-identical, because the instanced stage multiplies the instance
transform into the position before the node's matrix where the plain stage
folds both into one, and the rounding lands an edge pixel over here and there.
And `instanced-field` is a golden scene in all four reference sets: twenty-five
cubes placed, turned, scaled and tinted by their slot-1 records, casting onto
the ground, held at zero against each backend's own picture and across
backends at 1.1% (software) and 0.4% (web) against Impeller — the silhouette
count of twenty-five cubes, the same kind of number `normal-mapping` carries.

**Recording that scene found two stale references.** Both view-model goldens
had been recorded before the weapon was lit by its own studio rather than by
the room's lights (29 August), and never re-recorded: the picture had changed
on every backend by design, and the only comparisons CI runs — each committed
set against the others — passed because all three sets were stale together.
Held to their own pictures, all three failed by the same 19 358 pixels.
Re-recorded, and the lesson is the one the golden script's own header gives:
a reference is a claim about the present only for as long as somebody runs it.

### 4.6 Precomputed visibility

A brush level is the one kind of level occlusion culling is cheap for, and
`LevelVisibility` is that culling: the empty space between the walls divided
into a grid of cells, a bit per pair of cells saying whether they see each
other, baked once by `dart run flutter3d_sim:bake_visibility` and stored
beside the level as `<level>.visibility.json`. A frame asks which cell the eye
is in and turns off every batch of brush geometry that touches no cell that
one can see. The frustum still runs afterwards; the two answer different
questions, and a room behind a wall in front of the camera is caught by this
one alone.

**Two cells see each other when a ray between sample points in each crosses
no solid brush** — twenty-seven points a cell, through the level's own
collision world, with cells that touch always visible. That is a sample, and
a sample can miss a line that squeezes past a doorway's edge, which would hide
a room somebody can see into: the one failure the feature must not have. So
the errors are pushed the safe way three times over. A cell no sample of which
is in empty space is closed, and an eye in a closed cell — or off the grid —
sees everything. A batch is drawn if *any* cell its box overlaps is visible.
And a query asks on behalf of every cell within a metre of the eye and grows
the box it asks about by a metre, because the misses cluster at cell
boundaries; the metre was measured, not chosen. Against fifty-five hundred
random unblocked rays through the dungeon's three levels, none crossed cells
the table calls hidden at a metre, one at half a metre, twenty-two at nought.
The price is culling: the crypt's standing point sees 54% of cells instead of
41%, and it is paid for a room that never pops.

**Batching pays for it.** A batch is the smallest thing a frame can leave out,
and a level whose walls are three batches draws all its walls from everywhere;
with a table, `BrushGeometry` bins each face by the cell its centre falls in,
so a room's walls become that room's batches. A level without a table batches
exactly as it did, which is what keeps every recorded picture where it is.

The table carries a hash of the brushes it was baked from and a table whose
hash no longer matches is refused with a word; the dungeon's tests hold the
committed sidecars fresh, so a brush moved without a re-bake fails CI rather
than hiding a room at run time. The bake is deterministic and slow enough to
be a tool rather than a load — the crypt takes half a minute, the vaults two
— and the first bake of a three-room test level saw straight through its
floor, because a sample point had landed exactly on the floor's corner and a
ray that begins on a box's surface is not blocked by it. Samples within a
centimetre of a wall are closed now, and the test that found it is kept.

### 4.7 Occlusion by depth

`RenderSettings.occlusion` culls by what stands in front, for any scene, and it
is `OcclusionMode.none` by default, so every recorded frame stays the bytes it
was. Both other modes answer one `OcclusionTest`, which the render list asks of
every mesh and, through `SceneBvh.queryFrustumWhere`, of every branch of the
tree on the way down, so a hidden block of the scene is rejected whole.

**`software` rasterises what the scene says occludes.** Meshes marked
`MeshNode.occluder`, or their simpler `occluderMesh`, are drawn each view into a
256×128 depth grid on the CPU, largest on screen first and at most two thousand
triangles a frame. A texel is written only where one mesh covers all four of its
corners, with the farthest of their depths, so the grid never claims more than
was there; a false *hidden* is a hole in the picture, a false *visible* only a
draw that was not saved. Tiles of 8×8 keep their farthest depth for a reject in
one comparison. The rasteriser uses the same near clip and edge functions as
the software backend, written again for depth alone, since `flutter3d_core`
cannot depend on a backend.

**`hiZ` needs nothing marked.** The *depth pyramid* node reduces the surface
buffer to the farthest view depth over 256×128 blocks, packed into RGBA8 as 24
bits of depth and a validity bit, and reads it back; later frames reproject it
through the camera it was seen with and answer the same test. The reading
arrives a frame or two late, so the test answers *visible* before the first
one, after a `CameraView.cut`, with several views, and on a device with no
surface buffer. A block takes up to thirty-two taps a side, which covers a
buffer up to 8192×4096 texel for texel. It took sixteen at first, and a phone
held upright is already taller than 2048 pixels: the rows no tap landed on were
never looked at, and a strip of sky there was covered by the nearer depth
around it.

The CPU tests hold a street scene to the same picture with occlusion on and
every mesh an occluder, while it draws fewer meshes, and a golden run can do
the same against the recorded references with `FLUTTER3D_GOLDEN_OCCLUSION`.

### 4.8 The frame over time

Everything in this section is off by default.

**The previous frame is a store the renderer keeps.** `FrameHistory`
(`Renderer.frameHistory`) holds, for each `CameraView`, its unjittered
view-projection and each `MeshNode`'s world matrix, joint palette, morph
weights and instance bytes as they were at the end of the last frame that drew
that view; the views of one `render` call share the first's copy of the nodes.
Views are the key rather than cameras or a place in the list, because the list
is the caller's to reorder, two views of one camera each have a last frame,
and views drawn by separate `render` calls (an editor's viewports) must not
read each other's past. A `Scene.shiftOrigin` between frames moves what was
recorded by the same shift when it is read, so a floating origin is no
motion; a view no call draws for `Renderer.viewIdleFrames` calls gives its
state back. A node is
copied only when its change key moved (its world, its skeleton's pose, its
morph, its instance data), so a still scene costs a lookup a node and allocates
nothing after the first frame, which a test counts through
`FrameHistory.allocations`. Nothing is recorded until a setting that needs a
velocity turns `tracking` on. `Renderer.frameIndex` is public, and jitter, blue
noise and every history are functions of it alone, which keeps a sequence of
frames as deterministic as one; a golden scene moves its camera frame by frame
with `GoldenScene.cameraAt`.

**Velocity is written in two layers.** With `AntiAliasSettings.temporal` on
(`TemporalSettings`, `enabled` false), the scene draws through a
`JitteredProjection`, a Halton(2, 3) sub-pixel offset repeating every
`sequenceLength` frames (16), and everything that works on the resolved
picture keeps the unjittered matrix. The *camera velocity* node rebuilds each
pixel's point from the surface buffer and carries it through last frame's
view-projection, and the sky as a direction, so a step does not move the sky
and a turn does. The *object velocity* node then draws over it every opaque
node the history says moved, through `VelocityVertex`, `VelocitySkinnedVertex`
or `VelocityInstancedVertex`, which put each vertex through both frames'
matrices, both sets of morph weights and, for a skinned mesh, both palettes.
Last frame's palette travels as a 4×64 float texture, because a second 4 KB
block is past the uniform space impellerc allows one stage. The target is
`hdrColorFormat`: it holds signed fractions, and `TextureFormat` mirrors
flutter_gpu, which has no two-channel float format.

**The resolve.** The *temporal resolve* node comes after every pass that reads
the scene's own buffers and before bloom. It takes the motion of the nearest
surface in the 3×3 around a pixel, reads last frame's colour through a
Catmull-Rom filter where that motion says the pixel was, clips it to the
neighbourhood, and drops it where the nearest surface was at a different depth,
which the history keeps in alpha. `TemporalSettings.clip` says what it clips to:
`TemporalClip.aabb`, the variance-tightened YCoCg box, by default, or a k-DOP of
8, 16 or 32 sides (`kdop8`, `kdop16`, `kdop32`), whose slabs along more axes
catch a remembered colour of the right brightness and the wrong hue. That colour
sits inside the box, and it is the trail a red object leaves on green. Two
output-sized histories swap each frame, and a `CameraView.cut`, a resize or a
frame with the resolve off starts them again. The scene draws at `renderScale`
and everything from the resolve on at the size that was asked for; material
maps take a mip bias of log2(`renderScale`) - 0.5 meanwhile, and the antialias
node follows with a robust contrast-adaptive sharpen at `sharpen` (0.25). The
price is a velocity pass, a draw per moved node into it, and the two histories.
A device with one colour attachment has no surface buffer to resolve against,
and there no jitter is applied.

**Three things lean on the resolve.** The noisy effects halve their samples:
the occlusion and the contact shadow draw half (at least four) and blend into
histories of their own through `TemporalAccumulate`, the *ssao history* and
*contact shadow history* nodes, reprojected through the velocity and clamped to
this frame's neighbourhood with nine tenths kept. Their rotation, and the march
offsets of reflections and light shafts, come from one slice of 32 of the
engine's blue noise a frame ([§4.11](#411-budgets-tables-and-device-classes)).
Without the resolve the contact shadow's march is offset by a fixed 4 × 4
Bayer pattern and nothing averages it across frames, so the *contact shadow
resolve* node averages it within the frame instead: a 4 × 4 window, one tap of
each phase, weighted by depth closeness to the centre so it stops at a
silhouette. It is culled whenever the resolve runs.
What writes no velocity of its own (particles, splats, blended meshes) would be
reprojected from the wall behind it and show at a fraction of its brightness,
so with `TemporalSettings.reactive` above nought the *reactive mask* node marks
the pixels they cover in the velocity target's spare blue channel and the
resolve trusts its history less there. And a splat cloud under a resolve needs
no sort ([§4.12](#412-gaussian-splats)).

**Motion blur and spatial upscaling use the same buffers.**
`RenderSettings.motionBlur` (`MotionBlurSettings`: `shutterFraction` 0.5, a
180-degree shutter, and `maxRadius` 20 pixels, which is also the tile width)
runs after depth of field and before the resolve, which averages its grain
away. `VelocityTileMax` walks each tile's rows and then its columns for the
longest motion in it, `VelocityNeighborMax` widens that to the tile's eight
neighbours, and `MotionBlur` gathers fifteen samples along the dominant motion
after the 2012 reconstruction filter, every read nearest, since the buffers hold
motions and depths. Switching it on fills the velocity buffer whether or not the
resolve runs. `RenderSettings.spatialUpscale` (`SpatialUpscaleSettings`,
`sharpen` 0.2) serves the other path: below a render scale of one with the
resolve off, the `Easu` pass brings the finished, tone-mapped picture up to
size with a twelve-tap filter stretched along the edge it reads from the luma
of the four nearest texels and held between them so its lobes cannot ring, and
the same sharpen follows. It runs after the tone map because a highlight in HDR
rings around any lobed filter, and it applies the grain the composite then
leaves out, so the grain lands on output pixels. In the `easu-half` test a cube
at half scale upscaled comes within 0.0145 mean error of the full-scale frame,
where a bilinear stretch comes within 0.0164.

### 4.9 Light, occlusion and air

**Many lights are listed per cell of the view.** `RenderSettings.clusteredLights`
(false) cuts each view into 16×9 tiles and 24 logarithmic slices of clip w, and
`LightClusters` lists in each cell, on the CPU per view, the lights whose range
reaches it: slices by the w range of a light's sphere, which is exact because w
is linear in position, tiles by its box's eight projected corners. The cells
ride in the light list texture after the light rows, so no lit stage gains a
sampler. A draw keeps its eight slots, and with them its shadowed lights, and
reads the rest of its tail of twenty-four from its fragment's cell. A floor
under sixty-four lights on a one-metre grid used to keep thirty-two and leave
the other spots unlit; with cells every spot is lit. A scene inside eight
lights, one using light channels, or a view whose cells would pass 4096 rows
keeps the per-draw list.

**The surface buffer has a sibling.** The scene pass can attach a third target,
the albedo buffer: each surface's own colour, sRGB-encoded at eight bits a
channel, written by the lit stages at location two and left black by unlit and
debug stages, which reflect no light. It is attached only when a pass reads it,
and reading it attaches the surface buffer too, so the attachments stay
consecutive. Impeller answers `maxColorAttachments` with four on Metal and
Vulkan, the floor both guarantee, and one on OpenGL ES; the software
rasteriser answers three.

**Occlusion by the horizon, and light from the neighbours.**
`AmbientOcclusionSettings.method` is `AmbientOcclusionMethod.ssao` by default,
the twelve-tap hemisphere kernel. `gtao` searches two slices through each point
for the highest horizon either side and integrates the cosine-weighted
visibility between them in closed form, through the multi-bounce fit of Jimenez
et al. 2016 per channel of the albedo buffer where one exists. `ssil` walks the
same slices with each sample a slab `thickness` (0.3 metres) deep over a
visibility mask of sixteen sectors, and writes the light the neighbouring
surfaces bounce: this frame's lit colour times the receiver's albedo in rgb,
and the open share of the hemisphere in alpha. The sectors are sixteen floats in
four vectors, since impellerc's OpenGL ES target has no unsigned integers. The
composite takes the occlusion from alpha and, under `ssil`, adds rgb before the
tone map. A device with two attachments has no albedo buffer, and the colour
falls back to grey.

**Exposure by place.** `RenderSettings.localExposure` (`LocalExposureSettings`:
`strength` 0.7, `shadowStops` and `highlightStops` 2) is exposure fusion at an
eighth of the frame. A `LocalExposure` pass weighs three exposures of the
scene's luminance by how near mid-grey each comes out, two wide
`LocalExposureBlur` passes blur the weights and turn them into stops, and the
composite multiplies the scene by two to that power times the strength, before
the glow is added. The wide blur stands in for blending the exposures through a
Laplacian pyramid, and the stops are applied through a bilinear upsample rather
than a guided one, since nothing finer than the blur survives it. In the window-interior test a block in near darkness beside a lit one comes
up by a fifth while the lit one does not brighten.

**The air has a thickness.** `RenderSettings.volumetricFog`
(`VolumetricFogSettings`: `density` 0.02, `steps` 24, `distance` 40 metres)
marches each view ray at half resolution through a medium thinning with height.
Each step asks the cascades whether the sun reaches it and, with clustered
lights on, which point and spot lights the cell holds there, and scatters them
with a Henyey-Greenstein phase; the start of each ray is offset by the blue
noise. An upsample weighs the four nearest fog texels by how close their depth
is to the pixel's, so a halo does not bleed across a silhouette, and the result
is composited before the tone map and before the light shafts, which add to it.
The scene pass keeps the cells it drew with for the march, since a later pass
may rebuild the light list without them.

**The tone curve can be a table, and white can be exceeded.**
`LookSettings.displayTransform` takes a float colour table over a log2 shaper
from -10 to +10 stops about 0.18, read after exposure in place of the curve.
`TonemapCurve.aces2` is the one the engine ships: 33 entries an axis of the
ACES 2.0 SDR tonescale at 100 nits, with the hue held. It is the tonescale
alone, without the reference transform's gamut mapping.
`RenderSettings.outputTransform` says what the finished frame is encoded for:
`OutputTransform.sdr` as before, or `extendedSrgb` on a device whose
`hdrOutputFormats` is not empty, which today means WebGPU on a display the
browser reports as high dynamic range. There the frame is exposed and not
tone-mapped, reference white is one and a highlight goes past it; everywhere
else the setting draws the SDR frame byte for byte.

### 4.10 Glass and transparency

**A frame with glass splits its scene around a copy of itself.** When the
scene holds a transmissive draw, the scene node draws the opaque half, the sky
and the x-ray silhouettes, keeps the glass and the transparent draws back, and
stores its depth; the
*scene color copy* node writes the scene and five halvings of it into one
texture (`SceneColorChain`); and the *transparent* node loads the scene's
targets and depth and draws the glass reading that copy where the bent ray
leaves the volume, at a level its roughness picks, then the transparent half
and the contributors. The levels sit side by side in one texture, the base on
the left and each halving stacked in a column to its right, for two reasons in
the interface: a 2D render target has no mip levels in `RenderTargetDescriptor`, and
a texture per level would cost the layered stage a sampler a level where it had
one left under WebGL2's sixteen. A frame without glass registers both nodes,
finds them inactive and draws what it drew before. A split frame draws one
sample a pixel, since a second pass cannot load the multisampled targets the
first left in tile memory, and `FrameResult.antiAliasing.msaaDeclined` says so.

**Order independence is a setting.** `RenderSettings.transparency` is
`TransparencyMode.sorted` by default, the back-to-front blend.
`weightedBlended` draws the transparent list into an accumulation target
(additive) and a revealage target (multiplied by one minus alpha), tested
against the depth the opaque pass now stores through `DepthTarget.loadAction`
and `storeAction`, and a `WboitResolve` pass lays the weighted average over the
scene, so crossing panes come out the same from either side. The test is order
independence itself: the scene drawn with its transparent draws shuffled is the
same bytes. A device whose `DeviceFeature.independentBlend` is true draws the list
once with both targets attached; elsewhere it is drawn twice, once per target.
Under this mode the scene pass does not multisample, transparent draws write no
depth, and contributors are drawn after the resolve, so a particle in front of a
pane stays in front of it.

### 4.11 Budgets, tables and device classes

**Data tables are uploaded once per device.** `EngineTables.of(device)` uploads
a generated Dart table with `createTextureFromPixels` the first time something
asks for it and keeps it for as long as the device lives, so an effect that is
off never costs its table and two renderers on one device share one copy. Three
ship: 32 slices of 64×64 void-and-cluster blue noise, generated here so the
bytes carry no licence question and are the same on every backend; the ACES 2.0
display table; and the fitted LTC tables for rectangle lights, two 64×64 tables
stacked in one 64×128 texture whose spare lane holds the sheen's directional
albedo. `flutter3d_core/tool/make_tables.dart` writes them, each hash is
pinned, and CI regenerates them. The k-DOP axes and the quality tables are
Dart constants, since no shader samples them.

**The sampler budget is WebGL2's.** WebGL2 guarantees sixteen samplers and
twelve uniform blocks a stage, and a test over `stageBindings` fails any
compiled stage above either. A feature that adds a texture to the lit stages
therefore packs rather than appends: the irradiance field is one atlas, the
light clusters ride in the light list texture, both LTC tables and the sheen
albedo are one texture, and the material layers' textures become two packed
maps ([§6.4](#64-layers-and-lobes-past-metal-rough)). `Pbr` binds thirteen
samplers and `PbrLayered` sixteen, which is the whole budget.

**Work that can wait shares one allowance.** `RenderSettings.frameWorkBudget`
is a `Duration` a frame may give to work that can be spread over frames;
`Duration.zero`, the default, is no limit. `FrameWorkBudget` lets a piece of work start when what
the frame has spent plus what a piece has lately cost still fits, so the piece
that would tip it waits for the next frame; the first piece of a frame always
runs, so every queue drains even on a device too slow to fit one. Two kinds of
work draw on it: irradiance probe updates, and the faces of the dynamic
point-shadow atlas. A face the allowance refuses is skipped before its matrix
is recorded, so the tile's old picture is still read through the matrix that
drew it, and the next frame's scan starts at the first face left out.
`Renderer.frameWorkBudget` reports what the last frame spent and put off.

`Renderer.warmUp` is the other half of an even frame. On a loading screen it
links every lit pipeline the scene's meshes need, visible or not, and the
passes the settings switch on; it captures every reflection probe at once,
where a running frame captures one; and it draws as many frames as there are
frames in flight, so the target pool already holds what a running frame needs.
[§14](#14-performance-characteristics) has what that did to the first frames of
a level.

**A device class is chosen once, and a quality table is read every frame.**
`DeviceClass` is `phone`, `web` or `desktop`, a final class with const
instances so a fourth class does not break a caller's `switch`.
`DeviceClassSelector` calls every browser `web`, and otherwise decides by
whether the GPU samples a BC format, which every desktop GPU does and almost no
phone GPU does. A short measured probe frame slower than `desktopLimit`
(8 ms) only ever demotes a desktop to a phone: a phone that measures fast on a
cool loading screen is still a phone ten minutes later. `DeviceClassPicker`
remembers the answer through a `DeviceClassMemory` and takes a player's
override. The class decides which files load
([§8.8](#88-assets-per-device-class)) and which `QualityTable` an
`AdaptiveQuality` reads.

A table lists every pair of a render scale (1.0, 0.85, 0.7, 0.6, 0.5 of the
application's own) and an effect tier (0 to 3), each with its frame time
relative to full quality and its mean FLIP against full quality over a set of
scenes. A tier keeps three quarters, half or a quarter of the samples and steps
of the screen-space effects, the fog and the shafts, halves the shadow maps from
tier 2, takes the temporal clip one k-DOP size down and scales a non-zero work
budget. It only pulls levers down, and full quality hands back the
application's own settings object. `AdaptiveQuality` (`AdaptiveQualitySettings`,
off, `budget` 16 667 µs) picks each frame the best-looking row whose estimate
fits: the table's cost, times a load measured on this device that rises with a
slow frame at once and falls back by an exponential average, times a per-row
correction learnt from the rows it visits. It keeps a row under 90% of the
budget and climbs only to one under 75% for 30 frames running, and above a
motion threshold it limits itself to smaller render scales. The committed
tables' costs are software-rasteriser stand-ins, marked unmeasured for all three
classes: the FLIP column is real, and the cost column waits for each class to be
measured on its own GPU with `measureQualityTable`.

**Targets can share a texture within a frame.** `RenderSettings.aliasTargets`
(false) lends a pooled target again once the graph says its last pass has run;
passes reach the queue in encoding order, so reuse within a frame needs no
ring. On the ten-pass CPU scene the pool makes 10 targets a frame where it made
11. `StorageMode.deviceTransient` means tile memory on the web backends too
since 0.8.0: WebGPU allocates such a target with `TRANSIENT_ATTACHMENT` where
the browser offers it, and WebGL2 invalidates it when the pass ends.

### 4.12 Gaussian splats

A `SplatCloud` arrives from a `.ply`, from SPZ versions 1 to 4 read in pure Dart
(`parseSplatSpz`, gzip through the package's own inflate and zstd through the
KTX2 decoder, so it reads on the web), or from glTF primitives carrying
`KHR_gaussian_splatting`, which load into `ModelDocument.splats` each on its
node. `SplatContributor` draws one as a contributor to the scene pass.

**It sorts less, and under a resolve not at all.** The sort is two stable
eight-bit counting passes over distance from the eye, quantised to sixteen bits
across the cloud's own range, in `Uint32List`s (`splat_sort.dart`), so native and
web produce one order. Because it orders by distance, a camera that only turns
never sorts again; a sort runs only when the eye has moved more than a fraction
of the cloud's depth, the node's matrix changed, or `invalidateSort` is called.
With `SplatComposite.automatic`, the default, a cloud under a temporal resolve
draws unsorted through `SplatHashed`: each splat is kept or dropped whole at a
pixel against the blue noise, with its opacity as the chance, and written opaque
with its depth, so the depth test orders what survives and the resolve averages
the speckle. Blue noise keeps each 3×3 neighbourhood holding its share of kept
pixels, which the history clip needs, where white noise would clump. The clip
still darkens a splat's faint tails; the cores converge.

**A large capture draws what a budget allows.** `buildSplatOctree` merges a
cloud into a tree whose leaves are the original splats and whose inner nodes
hold their children moment-matched, one Gaussian per occupied cell of a small
grid, never more splats than their children together. `SplatLod` grows a cut
from the root, refining first the node that looks biggest from the eye and only
while its children fit what is left of the budget, so a cut never exceeds its
budget and becomes the original cloud once the budget covers it. The cut is
chosen when the cloud would sort anyway. `convert` writes a capture as a
`.f3dsplat`, a node table and one page a node with coarse levels first, and
`PagedSplatOctree` reads it through any byte-range reader (an HTTP range
request, a file, bytes in memory), asking for deeper pages only where the cut
needs them, most visible first. `SplatContributor.lod` draws it.

---

## 5. Scene and camera

### 5.1 A tree with flat registries

`MeshNode`, `CameraNode` and `LightNode` extend `SceneNode`, which stays narrow:
transform, hierarchy, visibility, layer mask. Inheritance does not oblige a
per-frame tree walk — `Scene` maintains flat registries on attach/detach, so
culling is a linear pass over a contiguous list while `traverse` remains for user
code. That keeps both a familiar API and the property Dart's GC requires.

### 5.2 Versions instead of dirty flags

A node has `_localVersion` and a remembered `_seenParentVersion`. The
`sceneMatrix` getter compares the parent's version against the remembered one and
recomputes on a mismatch, recursing upwards.

- No separate update pass exists, and none is needed: a stale transform is
  structurally impossible, so the classic missed-`updateMatrixWorld` frame of
  latency cannot happen.
- Changing a node does not require walking its subtree, unlike a push-down flag.
- A query is O(depth) worst case and O(1) normally.
- `matrixVersion` gives free invalidation of everything derived: world bounds, the
  view matrix, the inverse matrix for normals.

The version counter is global on purpose. A per-node counter would let reparenting
between nodes with matching numbers go unnoticed.

### 5.3 The camera

`Projection` is sealed — `PerspectiveProjection`, `OrthographicProjection` — and
the view matrix is the node's inverted world matrix, cached by `matrixVersion`.
Because the camera is a node it parents like anything else: a camera in a cockpit
is a child node, and controllers drive **a node** rather than a camera, which is
why one orbit controller can also swing a light around a model.

The `[0, 1]` depth convention lives in exactly one place,
`PerspectiveProjection.toMatrix`, with unit tests pinning it. A swapped element in
the depth row of a projection matrix is a black viewport with no error anywhere,
and it is caught with no GPU — which is the argument for keeping the camera and
the maths in a layer that does not depend on flutter_gpu.

A camera never sees the depth turned round. Since 1.0 the renderer draws the
view's depth reversed — near at one, far at nought — wherever
`DeviceFeature.reversedDepth` says the device stores a float in `[0, 1]`, and
moves the near plane out to the nearest thing drawn (`A2.8`, `A2.9`). Both happen
at one boundary, as `toDepthRange` does: `renderer_depth.dart` rebuilds the depth
row with `withDepthPlanes` and opens every pass that draws into the view's depth
through an encoder that turns the tests it is given, so a material written for
the ordinary convention needs no second copy. Picking, `CameraNode.viewProjection`
and the post passes keep the camera's own planes, and effects read depth from the
surface buffer in metres, which neither convention touches. A far plane may be
infinite (`PerspectiveProjection.infinite`); what needs a number there takes a
stand-in of 65504 m, the most the surface buffer's half float holds.
`RenderSettings.reversedDepth` turns all of it off.

### 5.4 CameraView

A `CameraView` carries a camera, a normalised viewport fraction, a layer mask, a
priority, clear settings and a target spec. That gives split-screen, a mini-map,
rendering into a texture and shadow passes from one abstraction: a light's camera
is also a `CameraView`.

Layers are a bitmask on the node plus a mask on the view, with the
opaque/transparent split derived from the material's alpha mode.

### 5.5 Asset versus instance

`ModelAsset` holds meshes, materials and textures uploaded to the GPU — immutable,
reusable, cached. `asset.instantiate(scene, parent)` builds nodes and attachments,
so one model can stand in the scene as many times as wanted, sharing meshes and
textures.

`instantiate` rebuilds the decoded hierarchy rather than flattening it, because an
animation track says "move node 7" and node 7 has to carry its subtree.

### 5.6 Shapes are values

Geometry generators are polymorphic types rather than static methods: `Shape` with
`CuboidShape`, `SphereShape`, `LatheShape` and the rest, where surfaces of
revolution derive from `LatheShape` — sphere, cylinder, cone, torus, capsule, disc
and an arbitrary profile. A shape can be stored, passed and replaced with your own
implementation. The same pattern applies elsewhere: the depth convention is a
method on `Projection`, glTF component rules belong to `GltfComponentType`, and
pixel generation is `ProceduralTexture`.

`CuboidShape` is not `BoxShape` because `flutter/material.dart` exports its own,
and the clash would force every application to resolve an import conflict.

---

## 6. Materials, shaders and lighting

### 6.1 Lighting models

Six ship: Unlit, Lambert, Blinn-Phong, PBR (GGX), Toon and Normals. Each is a
separate pre-built fragment shader, so switching models switches pipeline — which
is why the renderer caches pipelines by shader name and sorts by it.

A seventh, `LightingModel.xray`, exists and is deliberately not on that list.
It is not a way to light a material; it is what the x-ray stage draws its two
extra passes with, and it is Unlit with the surface buffer taken away. `LightingModel.builtIn` is what a picker
offers and what `fmat` writes a shader name from, so a model whose whole
purpose is to say nothing about the surface has no business being offered.
See [§4.3](#43-passes). Three more stand outside the list for the same kind of
reason: `polyline`, which draws a route as a mark on a map; `impostor`, which
draws one kind of geometry, a card ([§4.4](#44-culling-and-level-of-detail));
and `pbrLayered`, which a material's own layers ask for and a picker has no
reason to offer ([§6.4](#64-layers-and-lobes-past-metal-rough)).

`LightingModel` is a **value class, not an enum**, so the list is not closed: an
application that builds its own bundle can add an entry and the renderer caches a
pipeline for it like any other. What it cannot do is add a shader to a bundle it
does not build. A plugin registers its models in `LightingModels`, the open
registry material files are read against, and hands the renderer the stages
([§12](#12-extension-points)).

Its `uses…` flags are **declared rather than detected**, for the reflection reason
in [§2](#2-the-constraints-that-shape-the-design), and since 0.8.0 they decide
nothing for a built-in stage: the renderer asks the compiled bundle's
`stageBindings` first and the flags only for a stage the device cannot answer
for, one from an application's own bundle. A model whose flags claim too much
is bound by the table. `pipelineGroup` is an FNV-1a
fold of the shader name rather than `hashCode`, because Dart does not promise a
string's hash is stable between runs and the draw sort uses it — a
nondeterministic sort shows up as goldens differing by a quarter of their pixels.

### 6.2 Material inputs

Metal-rough, glTF-compatible: base colour, metallic, roughness, normal (with a
full TBN), ORM, occlusion and emissive, plus alpha masking and vertex colours.
**Neutral fallback textures instead of per-map flags**, so the shader needs no
branch and the engine no bookkeeping; the alpha cutoff is a negative sentinel when
the material is not masked, so masking needs neither a flag nor a permutation.

Tangents are generated with Lengyel's method where a mesh has none and taken
analytically where the surface knows them.

A material also carries `parameterBlock`, `parameters` and `extraTextures` — the
uniform block and slots an application's own shader reads. Nothing the engine
ships uses them; they are what makes a custom shader usable without editing the
renderer. The layers glTF adds on top of metal-rough are
[§6.4](#64-layers-and-lobes-past-metal-rough).

glTF's `baseColorFactor` is linear, and `SurfaceMaterial.baseColor` is the
authored, sRGB-encoded tint the shaders convert, so since 0.8.0 the loader
converts on the way in and the writer on the way out. A factor of 0.5 used to
draw as 0.21.

### 6.3 Lights

Directional, point and spot, with glTF's inverse-square falloff, range window and
smooth cone ramp. Up to eight are packed into `vec4[8]` uniform arrays with the
count as a uniform, so switching a light on or off never rebuilds a pipeline.
Intensities are photometric (`docs/CONTRACTS.md`): lux for a directional light,
candela for a point or spot, lux for `Scene.ambientIntensity` and the sky's sun
disc, nits for a material's emissive strength. The renderer converts each to
its own scale where it is uploaded (`engine_light_units.dart`, 1843.2 nits to
a unit), so a shader never sees a photometric number. A reflection probe's
`intensity` is a ratio, the measured light times it. The lights past eight
are rows of a light list texture, from which a draw reads a ranked tail of
twenty-four, and in a clustered view the tail comes from its fragment's cell
instead ([§4.9](#49-light-occlusion-and-air)).

A fourth kind is a rectangle, and it is the one that is not punctual: what
reaches a surface is an integral over the panel rather than a value at a point.
The diffuse half of that integral is closed-form — Lambert's polygon form
factor, four `acos` calls, exact and checked against a brute-force quadrature
rather than against a shipped table. In the two metal-rough models the specular
half is integrated too, by linearly transformed cosines (Heitz, Dupuy, Hill and
Neubelt 2016): the panel's corners are turned into the frame of the fit, the
fitted inverse matrix is applied, and the vector form factor of the four edges
is summed and clipped to the horizon, so a glossy floor under a long panel
shows the whole panel. The fit is the published one, stacked into
`EngineTables.ltc`, and a test holds the integral to a brute-force one within a
fifth at three roughnesses; the worst case, the tail of a narrow lobe, is
sixteen per cent under. The other lit models keep the representative point on
the panel nearest the mirror direction, which also makes the highlight a streak
with the panel's shape. A panel rated in lumens emits pi times its axial
intensity, the Lambertian figure; until 0.8.0 it was two pi, and every panel
gave half the light its lumens promised. The rectangle's two edge
vectors ride in the arrays a punctual light uses for the direction it points and
its cone, so a fourth type cost no bytes per draw.

Indirect diffuse light can come from a grid of probes instead of from a flat
colour or an environment's roughest level. `IrradianceField` holds one: each
probe stores what a surface facing each direction receives, as an octahedral
tile with a gutter, plus two moments of depth so that Chebyshev's inequality can
refuse light that would cross a wall. It is filled by casting rays through the
scene's own raycaster — one bounce — and probes that turn out to be inside
geometry are detected and skipped.

**Since 0.8.0 the field is read at every pixel.** `IrradianceField.toAtlas()`
packs every probe's irradiance tile above and every depth-moment tile below
into one float atlas, uploaded again only when the field's version moves, and
`lib/irradiance.glsl` takes the eight probes around each fragment, weighted
trilinearly, by facing and by Chebyshev's bound, each tile read by four nearest
taps so that no backend needs filtered float textures. It takes the hemisphere
ambient's place at the strength the hemisphere had; with no field the block
says off and nothing changes. The per-object read it replaced, once facing up
and once facing down at the node's centre, also scaled the result by the
ambient strength twice, so rooms lit by a field changed brightness.
`IrradianceField.sample` stays as the bake's reference.

`IrradianceField.gpuUpdates` (nought by default) updates that many probes a
frame on the GPU, round robin. The *irradiance update* node draws a probe's six
views into a sixteen-texel cube, lit colour and surface buffer, and the
`IrradianceConvolve` kernel folds them into the probe's two tiles through a
`FieldPass`, keeping `hysteresis` (0.9) of the old value. The capture is lit by
the field itself, so each pass adds a bounce, and a field follows a room that
changes. It needs cube textures and a second colour attachment; elsewhere the
bake stands, and `Renderer.irradianceAtlas` says which texture the lit stages
read.

Image-based lighting is a prefiltered specular chain plus a diffuse level, built
by `EnvironmentMap.prefilter` from a cube map or from sky settings. The
convolution walks a fixed golden-angle spiral with no randomness in it, which is
what lets two independently written backends agree exactly.

### 6.4 Layers and lobes past metal-rough

**The layers are one object on the material and one more lighting model.**
`MaterialExtensions` on `SurfaceMaterial` holds glTF's `KHR_materials_ior`,
`specular`, `clearcoat`, `sheen`, `anisotropy`, `transmission`, `volume`,
`dispersion` and `iridescence` as a single reference, so every place that copies
a material field by field carries all of them by carrying one, and one JSON codec
in glTF's own shape serves the glTF reader and writer, `.fmat` (under
`"extensions"`) and `.f3d`. They are drawn by `LightingModel.pbrLayered`, which
is `lib/pbr.glsl` compiled a second time with `F3D_LAYERED` defined. `Pbr` is
the same file with nothing defined and compiles to what it always did, so plain
metal-rough keeps its cost and its samplers, and the two cannot drift apart
beneath the layers. A loader gives a material the layered model only when a
layer changes its shading, and with every layer at its default the layered stage
draws what `Pbr` draws. The factors ride in a `LayerInfo` block of their own,
since `FragInfo` is shared with five other stages.

What the layered stage adds: a dielectric reflectance from the index and the
specular layer; a coat as a second GGX lobe on the geometric normal, dimming
what is beneath it by its Fresnel; a Charlie sheen, whose directional albedo is
read from the LTC table's spare lane; anisotropy, stretching the GGX lobe along
the turned tangent; transmission lit by what lies behind the surface, bent by
the index through a volume and attenuated by Beer's law over the thickness,
with dispersion reading red, green and blue along three rays; and a thin film by
Belcour and Barla's two-bounce Airy sum over the base reflectance. Behind the
surface means the scene copy of [§4.10](#410-glass-and-transparency) inside
the transparent pass, and the environment everywhere else. Textures are packed
at load for the sampler budget: coat, coat roughness, transmission and
thickness into one coat map, sheen colour and roughness into a sheen map. The
specular textures, the coat's normal map and the anisotropy and iridescence
textures are kept for export and not drawn, and the loader says so in its
warnings.

**A texture transform per map.** `RenderMaterial.textureTransforms` gives each map of
a layered material its own 2×3 `KHR_texture_transform` matrix at the end of
`LayerInfo`, read through `MapUv`, so maps that disagree draw right and an
animation pointer can move one offset. The common case, one transform shared by
every map, is still baked into the mesh's coordinates and costs nothing; every
other stage expands `MapUv` to the plain coordinate and compiles to what it did.

**Two lobes that are arithmetic only.** `RenderSettings.energyCompensation`
(false) adds back the light a single GGX bounce loses: the direct specular is
scaled by 1 + f0(1/E - 1), with E the single-scattering albedo the split-sum fit
already gives, and the environment's specular gains Fdez-Agüera's
multiple-scattering term, so a rough gold sphere is as bright as a polished one.
`RenderSettings.diffuseModel` is `DiffuseModel.lambert` by default, or
`DiffuseModel.eon`, the energy-preserving Oren-Nayar lobe of Portsmouth, Kutz
and Hill (2024), rough by the material's roughness, which keeps a rough
dielectric's rim bright and stops it reading as plastic. Both switches ride in
spare lanes of `FragInfo`, so no block offset moved, and neither costs a
sampler.

---

## 7. The backend contract

`flutter3d_hardware` is the interface a backend implements and the engine draws
through. Five packages implement it: `flutter3d_impeller` over `flutter_gpu`,
`flutter3d_webgl` over WebGL2, `flutter3d_webgpu` over WebGPU, `flutter3d_cpu`,
a software rasteriser with no GPU, no driver and no shading language under it,
and `flutter3d_wgpu` over wgpu-native, which holds two devices. Its compute
sidecar draws nothing and runs kernels beside a device that does; `WgpuDrawing`,
since 1.0.0-rc.3, draws the engine's WGSL on Vulkan, Direct3D 12 or Metal and
shows its frame by copy, and `flutter3d_app` tries it first on Windows and
after Impeller on Linux.

The software one is not a toy. It gives an independently written reference set
of golden images, and it is what lets rendering run in CI with no graphics card.
Agreement between two independent implementations is evidence; agreement of one
with itself is a tautology.

`flutter3d_app` chooses one for a build through a conditional import on
`dart.library.js_interop`; in a browser it tries WebGPU first and falls back to
WebGL2. Every application stands on that package, the editor included, so a
tool with no web build resolves the web backends too; the conditional import is
what keeps a native build from compiling them.

### 7.1 What is promised

Changing any of these breaks a backend, and that is the bar for changing them.

**From 1.0 the list below is the snapshot.** `packages/flutter3d_hardware/api/flutter3d_hardware.api`
records every public symbol and signature of the package, and a structure rule
fails on any difference until the snapshot is regenerated, which is where a semver
decision gets made (see the package README, "Capabilities and stability"). The
1.0 surface adds capabilities as one typed answer — `features` (a
`DeviceFeatures` set of `DeviceFeature` constants), `limits` and
`textureFormatSupport` — and the rest of what WebGPU and WebGL2 can do:
descriptor-made textures of every shape, general and mapped buffers, a
`TransferEncoder`, storage textures, indirect and multi-draws, query sets and
render bundles. Every call a feature gates throws `UnsupportedCapabilityException` on a
device without it. The pre-1.0 `supportsX` getters are gone: each is a
`DeviceFeature` asked of `features`.

- **`GraphicsDevice` — every member.** What formats it prefers, what it can do,
  how a pass is opened, how geometry and textures arrive. Not how a finished
  frame reaches the screen — that is the engine's `DeviceRegistry`
  (`addBackend`/`open` for the backends, `addPresenter`/`presenterFor` for
  what shows their frames, typed by the registry's presenter parameter, so
  `flutter3d_app`'s is a `DeviceRegistry<FramePresenter>` and a presenter of
  another type is refused where it is added), which each backend package adds itself to
  (`registerGpuBackend(registry)` and its siblings) rather than
  `presentFrame` in `flutter3d_app` checking the concrete type of a
  `GraphicsDevice` it cannot know statically (`GraphicsDevice` cannot be
  `sealed`: its five implementations live in five different packages). One
  registry per engine, not a process-wide list: `platformDevices()` makes one
  with this platform's backends, and every addition is a `Registration`.
  **`GraphicsDevice` is an `abstract base class`** with a body for every
  member a feature gates (it throws `UnsupportedCapabilityException`), and a backend
  `extends` it; so do `ComputeEncoder` and `TransferEncoder`, and
  `PassEncoder` is an `abstract base mixin class`. Each backend is its own
  package on a caret range of this one, and a member added in a 1.x minor
  arrives with its default body, so no backend published before it breaks;
  the backend overrides it once it has the feature. The encoders follow
  the same rule: every member of `PassEncoder`, `ComputeEncoder` and
  `TransferEncoder` a `DeviceFeature` gates has a body that throws
  `UnsupportedCapabilityException` naming it (`drawIndexed` with both bases zero is
  `draw`, alpha to coverage is ignored). `backend.dart`, the library a
  backend imports, is held to the same semver as the contract.
- **One request.** A backend is opened through a `DeviceRegistry`, which
  hands its opener one `DeviceRequest`: the surface size, the features and
  limits the device must have, a power preference, whether the API's
  validation layer is wanted and a label (HAL.md "Opening a device"). Each
  backend's own `open` still takes the size; WebGPU and the wgpu sidecar
  also take the request and pass its power preference and label to the API
  (the sidecar its validation flag too), and with no request ask for the
  API's default adapter. `openDevice` is sugar over a registry's `open`.
- **Who owns a handle.** Every handle a device makes has one owner, who ends
  it with `dispose` once. A second `dispose` asserts in a debug build, and a
  backend calls `debugCheckLive` (`backend.dart`) before it binds, draws
  from, copies or reads a handle, so a debug build names the call that used
  a disposed one; the three GPU backends and `FakePass` check at every bind.
  The device's own `dispose` ends every handle it made. `FakeBackend`
  counts the handles a test made and did not give back (`liveHandles`). A
  `ShaderHandle` is the exception: the library hands one stage to every
  caller, so its `dispose` gives back a reference. The contract is written
  on `GraphicsDevice`.
- **`CommandEncoder` and `PassEncoder`.** The split is deliberate: `PassEncoder`
  is the recording half without `submit`, so handing a contributor an
  already-submitted pass is a type error rather than a comment warning about one.
- **`RenderPassDescriptor`, `ColorTarget`, `DepthTarget`, `ScreenRect`,
  `BlendState`, `StencilState`.** `DepthTarget` says how its stencil is loaded,
  stored and cleared; `StencilState` is flutter_gpu's `StencilConfig` with
  eight-bit masks, `StencilState.disabled` is what every pass starts with, and
  `StencilState.narrowReference` is where the eight bits of a *reference* are
  decided — once, rather than once per backend, which is how a software
  rasteriser came to wrap what GL clamps. A descriptor's `label` names the
  pass to a GPU debugger and to `gpuTimings`, and `DepthTarget.loadAction`
  and `storeAction` (clear and don't-care by default, which is what every pass
  did before) let a later pass test against depth an earlier one stored.
- **`ShaderHandle.kept` and `ShaderHandle.layouts`, `UniformBlock` and
  `PassEncoder.bindBlock`.** The first two carry what a compiled stage kept and
  the layout of each of its blocks ([§2](#2-the-constraints-that-shape-the-design)),
  and are null for a stage from an application's own bundle. `UniformBlock` is
  the base of the classes `flutter3d_shaders` generates, one per block with a
  preallocated `Float32List` per member, and `bindBlock` binds one with only the
  members that stage's layout has. `bindUniformBlock` and its map are unchanged.
- **`StorageBuffer`, `ComputePipelineHandle` and `ComputeEncoder`**, the compute
  shape of [§7.6](#76-compute).
- **`TraceEvent`**, in `package:flutter3d_hardware/trace.dart`, an
  `abstract base class` with a variant for every call of the contract,
  compute included; open, so a call a minor adds brings its event without
  breaking a switch over the others. `Recorded`, what tests assert against,
  is an `abstract base class` for the same reason.
- **Handles** — `TextureHandle`, `GeometryBuffer`, `ShaderHandle`,
  `PipelineHandle`, `ShaderLibrary`. A handle carries a description and an opaque
  backend object. `TextureHandle` deliberately has no `==`: the pool lends by
  identity and the frame releases by identity, and value equality would break both.
- **`ShaderBundle`, `ShaderBundleException` and `LoadedShaderLibrary`** — a bundle
  that arrives as bytes, the one exception a device answers when it will not load
  it, and the library it answers when it will. `GraphicsDevice.loadShaders` takes
  the bytes; the library's `refresh` reparses new bytes in place and **keeps the
  identity of every handle already handed out**, which is the promise the
  renderer's held vertex stages rest on, and which the conformance suite checks
  by `identical`. A loaded library lives as long as the device — there is no
  release, and `loadShaders` says why — so an application whose shaders change
  loads one bundle and refreshes it. **A stage is the library's**, and
  `ShaderHandle.dispose` gives one caller's reference back: the library forgets
  the handle (WebGL deletes the shader object), the next lookup answers a new
  one, and pipelines already linked keep drawing. A sampler is a value;
  `GraphicsDevice.releaseSampler` drops the object WebGPU or Impeller keeps for
  a description and does nothing elsewhere.
- **Debug groups and labels.** `pushDebugGroup`, `popDebugGroup`,
  `insertDebugMarker` and `GraphicsDevice.setLabel` reach the API on WebGPU.
  WebGL2 has no `KHR_debug`, so no browser tool sees them there; that backend
  keeps them for its own messages (a refused call names the open group, an
  undrawable target its labels). On every backend `RecordingDevice` writes
  them into the trace and a replay hands them back.
- **`createPipelineAsync` on WebGPU** records the stage pair and builds it,
  through `createRenderPipelineAsync`, in each draw state the device has
  already built a pipeline in, so a draw in one of those finds it ready; the
  rest stays the lazy per-state path. `createComputePipelineAsync` builds the
  whole pipeline asynchronously. The other backends link in the calling turn.
- **The 3 enums in `formats.dart`, and `TextureFormat`**, an open set
  of constants since 1.0 (a format a later minor adds must not break a
  `switch`), plus `SamplerDescriptor`, `RenderTargetDescriptor`, `TextureAllocator` and
  `RenderTargetPool`. Their value names are load-bearing beyond the package:
  the Impeller translation asserts each maps to the flutter_gpu value of the
  *same name*, which catches a mapping that swapped two entries. That argument
  reaches the format, `WindingOrder` and `CompareFunction`; `DepthRange` and
  `FramebufferOrigin` describe the machine rather than a flutter_gpu type, so
  nothing maps them. They are promised for the other reason — §7.2 has the engine
  ask `depthRange` and `framebufferOrigin` before it projects or reads a frame
  back, and a query is worth nothing if its answers can be renamed underneath it.
- **`PassState` and the `setState` extension**, which no backend implements
  anything for. `setState` is statically dispatched over `PassEncoder` and built
  only from types already listed, so a backend gets it free and cannot get it
  wrong. It exists for a Vulkan-shaped backend that must accumulate rasteriser
  state and look a pipeline up at `draw()`, and needs something hashable to
  accumulate into. Its fields are optional as a semantic, not a convenience: unset
  means *emit nothing*, because what an omitted call means differs per backend.

### 7.2 Semantics a signature cannot show

A backend that gets one of these wrong compiles and draws the wrong thing.

- **A clear covers the whole attachment**, whatever the viewport or scissor say.
  GL does not give this for free — `clearBufferfv` respects `SCISSOR_TEST`.
- **Rectangles are stated from the top left**, matching where row zero of a render
  target is. A backend whose framebuffer origin is at the bottom flips them; the
  engine will not.
- **`readPixels` returns rows from the top**, independently and for the same
  reason: a caller cannot tell which way round it was handed pixels, and a golden
  compared against a mirrored frame fails as though rendering broke.
- **A sampler a shader declares must be bound.** Leaving one unbound is a native
  crash with no Dart frame on at least one backend, so the engine binds a stand-in
  rather than nothing. Since 0.8.0 a declared slot a draw leaves unbound is
  also named, in `debugDrainErrors` on WebGL2 and WebGPU and in
  `FakeBackend.bindingViolations` on the VM, and is never served another draw's
  resource. `bindPipeline` forgets every binding on every backend, the same
  pipeline bound again included, so a bind one draw missed cannot be covered by
  the draw before it: the software rasteriser kept them, and drew a plausible
  picture through a missing bind that Metal failed on.
- **`bindUniformBlock` and `bindTexture` return false for a slot the stage does
  not have**, which is ordinary: a compiler drops a block nothing reads. The
  question is asked of the stage, never of the program, and a backend with no
  reflection answers true. Until 0.8.0 `bindTexture` returned nothing and each
  backend answered a missing sampler its own way (Impeller threw, WebGL2 and
  WebGPU did nothing, the software rasteriser bound it), so one caller's mistake
  showed on one backend and nowhere else. A block that exists
  *without* a member the caller named is an error: the two ends then disagree about
  its shape, and zeros are a plausible-looking value for most of what goes through
  there.
- **A null `sampler` means `SamplerDescriptor.linearRepeat`**, not the constructor's
  own defaults, which are nearest and clamp. Taking the constructor defaults draws
  hard seams where the other backends draw soft ones — about two percent of every
  textured golden, looking exactly like a filtering bug.
- **`GeometryUsage` is not a hint.** WebGL binds a buffer to its target for life,
  and a buffer uploaded as vertices can never be bound as indices; the attempt is
  an `INVALID_OPERATION`, the draw is dropped, and the frame comes back the clear
  colour with nothing logged.
- **A pass leaves the vertex attributes it enabled switched on**, and a backend
  built on a context rather than a command buffer has to put them back itself.
  This is context state: it outlives the encoder, the pass and the frame. A stage
  with more attributes than the next one leaves the extras on with no buffer under
  them, which in WebGL2 is another `INVALID_OPERATION` and another dropped draw.
  The sky found it — eight attributes against a mesh's five and a post stage's
  none — and the symptom was not a missing sky but an entirely black frame,
  because the composite that puts the picture on screen was one of the draws
  being dropped. A shader that declares its attribute locations rather than
  leaving them to the linker is the other half: an interleaved vertex written in
  one order and read back in whatever order reflection happened to return is a
  layout nobody stated.
- **`setDepthWrite(false)` means depth writes are off**, on all four backends,
  since SDK 3.47. Before that flutter_gpu's native setter ignored its argument, and
  the software backend mirrored the bug deliberately: an honest implementation put
  the particle scenes five to ten percent away from the hardware one, and a gap
  that size is loud enough to hide a real regression behind. The rule outlives the
  bug — **when a backend must choose between being right and being comparable,
  comparable wins**, and the choice earns a test that fails the day it stops being
  necessary.
- **A readback returns the frame before.** `readback` hands back a texture — or
  a region of it — as the passes *submitted before the call* left it, and does
  not wait for the GPU: the hardware backends queue the copy and resolve when
  the queue reports it done, so the answer arrives a frame or two later. A
  backend that copied when the driver got round to it would hand an exposure
  meter the frame *after*. What cannot be read — tile memory, a multisampled
  target, a cube, a region past the edge, and any format but the two linear
  eight-bit RGBA layouts (`readbackFormats`) — is refused with an
  `ArgumentError` by `readbackRegionOf`, once, for all four. The format is
  refused rather than converted because the bytes are promised to be the same
  everywhere and a half-float target was three answers on three backends: on
  WebGL2 a `readPixels` the context rejects, a pack buffer still at zeros and a
  future completing successfully with a black picture. **The sRGB twins are
  refused for the same reason and were not, at first**: eight bits per channel
  is the wrong test, since flutter_gpu reads an encoded texture through
  `toByteData` and may hand back the linear values it stands for where WebGL2
  hands back what is stored. Two of the four admitted formats were a promise
  nothing checked and no caller made — every readback target the engine
  declares is `r8g8b8a8UNormInt` — so the set is the two that a copy can be
  honest about. The check is `a readback
  returns the frame before`, which also hands over the device's own
  `hdrColorFormat` and expects the refusal, and its shader-tier twin holds a
  region of a drawn picture to its rows from the top.
- **A pass starts with the stencil test off, on both faces**, whatever the pass
  before it set — the same rule as the viewport and the scissor, and for the same
  backend: on WebGL the stencil setters are context state. A caller that turns
  the test on says `setStencil(StencilState.disabled)` when it is done. The test
  is meaningful only against a depth attachment whose format
  `TextureFormatStencil.hasStencil` says carries one, and **a discarded fragment
  writes no stencil**, whichever of the three operations it earned — which is why
  a draw that exists to mark the stencil blends with `BlendState.keepDestination`
  rather than discarding, and why the software rasteriser runs the fragment stage
  before applying an operation a failing fragment would otherwise have earned.
- **A pass starts with counter-clockwise faces in front**, which is what
  decides which of a `setStencil`'s two faces a triangle takes before anything
  calls `setWindingOrder`. flutter_gpu starts clockwise, so the Impeller
  backend sets it when the pass opens.
- **Ask before requesting what a backend may not have** — `DeviceFeature.wireframe`,
  `DeviceFeature.offscreenMultisample`, `DeviceFeature.stencil`, `depthRange`, `framebufferOrigin`, `hdrColorFormat`,
  `preferredSampleCount`, `DeviceFeature.manualMipmaps`, `textureFormatSupport`,
  `maxAnisotropy`, `DeviceFeature.renderToMipLevel`, `maxColorAttachments`,
  `DeviceFeature.compute`, `DeviceFeature.gpuTimestamps`, `DeviceFeature.float32Filterable`,
  `DeviceFeature.independentBlend`, `hdrOutputFormats`, and the storage mode, sample count,
  type and format a `TextureHandle` carries before asking `readback` for it. A
  backend refuses loudly rather than substituting something that looks similar.
  `setBlend`'s attachment index is honoured where `DeviceFeature.independentBlend` is
  true and ignored elsewhere, attachment zero taking the state, so a caller
  that wants two attachments blended differently sets attachment zero first and
  the others after it, and draws the same pass on all four backends. A depth
  another pass loads must have been stored, and cannot be
  `StorageMode.deviceTransient`, which on Apple GPUs has no memory to load from.
  `DeviceFeature.renderToMipLevel` is the one that splits a single backend by platform:
  flutter_gpu attaches a cube face everywhere and a mip level below the base
  only on Metal and Vulkan, and the renderer builds a probe's chain where it
  can and no probe where it cannot.
- **A colour attachment names a face and a level**, and a pass's initial
  viewport covers the *level*: a 64-pixel cube at level two is sixteen across.
  The software rasteriser writes into the array that face and level own; GL
  attaches a face target and a level; Impeller a slice and a mip index. And on
  GL the mip filter lives on the minification filter, so a sampler that says
  nothing about levels reads the base whatever level a shader named —
  `MipFilter.linear` is what `LINEAR_MIPMAP_LINEAR` is spelled as here.
 `loadShaders`
  is the same rule from the other side: there is nothing to ask first, so the
  refusal *is* the answer — `ShaderBundleException`, naming the bundle, for bytes
  that are not one, a section the backend has none of, a compiled section from
  another SDK, or a stage the software backend has no Dart for. **Never an
  empty library**, which would fail at the first draw naming a stage rather
  than the file to rebuild. The one backend that compiles nothing answers a
  bundle's names with the stages it already has, and that is the honest version
  of "loaded" there.
- **`SamplerDescriptor.anisotropy` above the device's `maxAnisotropy` is clamped,
  never refused.** The one exception to the rule above, and a deliberate one:
  the field is documented as "ask for sixteen anywhere", so a backend lowers
  the number to what it has — flutter_gpu inside its own bind, WebGL2 before
  `texParameterf` because the value is texture state and a number above the
  extension's ceiling is `INVALID_VALUE`, the software rasteriser by answering
  one and taking one tap. Above one it sits on a trilinear sampler only, which
  the constructor asserts; the taps are taken across the chain and flutter_gpu
  refuses them on a nearest filter. The conformance check asks for twice what
  the device answers, which is above every ceiling, and reads a texel back.


**Outside the promise**, because nothing beyond the package should depend on it:
everything in `flutter3d`'s `src/` past what `flutter3d.dart` exports;
`FrameResources` internals; and the compiled bundle's format and location, which
is one backend's build output.

### 7.3 What the interface cannot abstract

**Shader names.** The engine asks for entry points — `MeshVertex`, `Pbr`,
`Composite` — and for uniform blocks and members by name, and every backend ships
a bundle answering to them. `flutter3d_shaders` holds the GLSL and
`requiredShaders` the names, pinned to the build manifest by a test, which makes
that one list rather than three. A backend can be written against the interface;
its bundle must be written against the GLSL.

Member names are the sharp edge and fail silently in both directions: a shader
asking for a member nobody wrote gets zeros, and a caller naming a member the
block lacks is an error. The engine's own stages bind through classes generated
from `impellerc`'s reflection (`typed_blocks.dart`), and a project's materials
get the same at build time: `flutter3d_build` reflects each material's fragment
stage, holds the material language's std140 layout of its blocks to the
compiler's, and writes `lib/uniform_blocks.g.dart`, a `UniformBlock` class per
block. A committed copy that names a member the stage no longer has fails the
build with the member and the closest one the stage has.

This is also the limit on extensions. An application that builds its own bundle
can add a lighting model, because `LightingModel` is a value class — and since
`GraphicsDevice.loadShaders`, the bundle need not be an asset: a `.f3dshaders`
file packs one compiled section per backend behind a header naming the stages,
and `Renderer.create(materials:)` layers the loaded library over the engine's.
What has not changed is the other direction — a stage still has to exist in
*some* bundle for *this* backend, and the software rasteriser's version of that
is a Dart stage handed to its device under the same name.

### 7.4 Three rules a fragment stage keeps

**Y points the other way on WebGL2.** WebGL2 counts rows from the bottom
(`FramebufferOrigin.bottomLeft`); Impeller, WebGPU and the software rasteriser
count them from the top. Flip for patterns, never for lookups: a screen-space
pattern (dither, grain, a kernel's rotation) reads `FragCoordFromTop(rows)`, so
it lands on the same pixels everywhere, while a lookup of a texture the same
backend drew at this pixel (the surface buffer's depth, the scene color copy)
reads `gl_FragCoord` unchanged, because that texture was drawn into the same
rows. Flipping the lookup reads the mirrored row: the velocity pass did so
until 0.8.0 and discarded nearly every fragment on WebGL2. Velocity is a
difference of the backend's own texture coordinates, so its green changes sign
between the two kinds and only the raw debug view shows it. Every place the
difference appears is tabled in the site's backend guide, "Which way Y points".

**A fragment stage declares exactly the outputs its target has.** The scene pass
carries one colour attachment when nothing reads the surface buffer and two when
something does. Declaring the wrong number kills the process inside Metal, and
when it survives long enough to draw, every uniform the stage reads is rubbish.
Nothing above the driver reports anything.

**A uniform block reaches every pipeline except the sky's, on Impeller.** Bound
with the same call every mesh and post stage uses, in the same pass, with
reflection reporting the right size and offsets, the sky's blocks never arrive.
The sky is therefore fed through vertex attributes and the varyings built from
them. This is measured off recorded frames rather than assumed.

### 7.5 Conformance

`flutter3d_conformance` is the suite every backend passes, split in two tiers.
`coreChecks` covers clears, uploads and readback — everything a new backend can
ask before its first compiled shader — and `shaderChecks` is the rest. The split
matters because a backend that believed a suite claiming to need no shaders would
meet failures it could do nothing about.

The suite runs headless against the software backend, in Chrome
(`flutter test --platform chrome`) against WebGL2 and WebGPU, and
`packages/flutter3d_impeller/tool/conformance.sh` runs it on a live GPU and
returns an exit code — all four backends, the same list. Since 0.8.0 `conformanceChecks` also takes in
`computeChecks`, which decline where `DeviceFeature.compute` is false, and a device
answering `DeviceFeature.float32Filterable` with true is held to both halves of it, a
bilinear tap between float texels and a float target that renders and samples
back, while one answering false declines. The fuzzer of [§13](#13-how-correctness-is-held) ships in the
same package.

Since 1.0 it also takes in `capabilityChecks`, which hold a device to its own
report in both directions: every `DeviceFeature` it lists has to pass a minimal
call, every one it does not list has to refuse that call with
`UnsupportedCapabilityException` naming it. What needs a purpose-built stage to probe is named in
`unprobedFeatures` with the reason rather than passed in silence.

### 7.6 Compute

**Compute has a shape in the contract and two backends behind it.**
`DeviceFeature.compute` says whether the rest works. `createBuffer` with
`BufferUsage.standardStorage` (plus `hostReadable` for `readBuffer`; since
1.0 the one way to make a storage buffer, where `createStorageBuffer` was a
second call for the same thing), `createComputePipeline` from a stage of the
device's library, and `beginComputePass`, which opens a `ComputeEncoder`
(`bindPipeline`, `bindStorageBuffer`, `bindUniformBlock`, `dispatch`,
`submit`), follow the render pass's rules: a binding the stage does not declare
answers false, and `bindPipeline` forgets every binding. WebGPU runs it over
its own compute pipelines, a bind group layout per group a stage names, and
reads a buffer back through a mappable staging buffer. The software rasteriser
runs a stage through `CpuStage.compute`, whose Dart mirror is handed a whole
workgroup and runs the phases between barriers across all its invocations,
which is what a barrier means; a dispatch finishes before it returns. Impeller
and WebGL2 do not list the feature and throw `UnsupportedCapabilityException` from the creators:
flutter_gpu has no compute pipeline yet, and WebGL2 has no compute stage.

Compute stages have a manifest of their own, `flutter3d.compute.json`, which
neither impellerc nor the WebGL2 generator reads, so neither of their pipelines
changed. WebGPU compiles it through the same glslang and naga into
`engine_compute_shaders.dart`, which CI holds fresh, and `computeShaders`
lists its names. `PrefixSum`, an inclusive scan of 1024 integers in one
workgroup of 256, is the one stage so far, chosen because every output depends
on every input before it, and the conformance suite holds it to i(i+1)/2. The
renderer dispatches nothing yet.

**`FieldPass` is the compute-shaped path every backend has.** It holds two
render targets of one spec and steps a field by drawing a full-screen kernel
from the current one into the other and swapping, texture coordinates paired
with clip space the way the renderer's own full-screen passes pair them, so a
field is not turned over each step on a backend whose row zero is at the bottom.
A conformance check steps a decay kernel three times in each float format the
device renders to and reads the value back through a vertex stage: 0.425 is
right, and 0.3 means the target clamped to one. The irradiance field's GPU
update is its first engine user ([§6.3](#63-lights)).

---

## 8. Assets and formats

### 8.1 Model decoding

glTF 2.0 / GLB, Wavefront OBJ, STL and the engine's own `.f3d` — four decoders,
each a `ModelDecoder` like any an application adds, made in one place
(`builtInModelDecoder`) and found by one table of suffixes
(`builtInModelExtensions`) that the drop target and the converter read too —
all produce one `ModelDocument` — surfaces, `SurfaceMaterial`s, `EncodedImage`s,
a node hierarchy, skins, animations and `warnings`. That is what makes
`ModelAsset.fromDocument()` the single upload path, with mesh and image
deduplication written once. STL carries none of the rest — no materials, no
hierarchy, no skins — so its own document is the plainest any decoder here
produces, one surface named by the file and nothing else set.

The glTF layer depends on neither flutter_gpu, `dart:io` nor `dart:ui`: external
files arrive through an `AssetUriResolver` callback and images are handed back
still encoded. That is what makes it testable with no GPU and no Flutter binding,
and usable from an isolate.

Materials are normalised to metal-rough, because that is what glTF defines and
what the shaders implement. OBJ predates PBR, so its parameters are **explicitly
approximated** — `Kd` becomes base colour, the Phong exponent `Ns` becomes
roughness — and the approximation is documented where it happens rather than
hidden. Non-fatal problems land in `warnings` and are surfaced rather than logged,
so a skipped primitive or an ignored extension explains a model that looks odd but
still loaded.

**0.8.0 reads four glTF extensions it used to refuse when required and ignore
otherwise**, besides the material layers of [§6.4](#64-layers-and-lobes-past-metal-rough).
`KHR_materials_variants` becomes `ModelDocument.variants` and a per-surface
`variantMaterials` map; `ModelInstance.selectVariant(name)` changes which
material each mesh node points at, so two instances sharing materials can wear
two variants at once, and `ModelAsset` binds every variant's material at upload
so their textures are on the device before the first switch.
`KHR_animation_pointer` channels are resolved once at load into
`AnimationPointer` tracks on a material's base colour, emissive strength,
roughness, metallic or texture offset, or a light's colour or intensity, and
play through an `AnimationPointerSink` such as the instance's `PointerTargets`.
`KHR_texture_transform` is accepted as required once a material's maps can
read a transform each. And `KHR_gaussian_splatting` primitives load as splat
clouds on their nodes ([§4.12](#412-gaussian-splats)), following the ratified
text.

Decoding runs on a background isolate. File reads stay on the UI isolate and
sibling files are requested back over a port. This does not make decoding faster;
it removes the jank, and no native code would help — a native call from the UI
isolate blocks it exactly the same way.

### 8.2 `.f3d`

The engine's own container, written by hand rather than with flatbuffers: the
schema is small and fixed, and a dependency would buy nothing a section directory
does not. Vertex and index arrays are stored exactly as `MeshData` holds them, so
loading builds typed-data views over the file rather than copies — every blob
entry is 4-byte aligned precisely so those views are legal. A reader skips a
section kind it does not know.

That rule is how 0.8.0 grew the format without a new version. Five section
kinds arrived: 22, a record per material of its layers; 23, the variants; 24,
the animation pointer tracks, in a section of their own so an older reader
skips them rather than refusing an unknown track path; 25, the impostors,
written only when a file has one; and 26, the cluster tables, written only when
a mesh has one. A file with none of them is the bytes it was, and a reader from
before 0.8.0 loads the same model less what the new sections carried: a split
mesh drawn whole, a node's levels ending at its coarsest mesh.

Two formats of 0.8.0 sit beside it with layouts of their own: a `.f3dsplat` is
a paged splat tree, a header and a node table before the pages ([§4.12](#412-gaussian-splats)), and a
`.f3dtrace` is a recorded frame ([§13](#13-how-correctness-is-held)).

The reason it exists is measured: the same teapot takes **4.54 ms as OBJ against
1.1 µs as `.f3d`**, and the two render pixel for pixel identically. That is about
360×, and it is a property of the format rather than of the parser — one is binary,
the other is text split by a regular expression and run through `double.tryParse`.

### 8.3 `.fmat`

A material is a file, not part of a model. A look — a studio's brushed steel, the
water on level three — is authored once and worn by many meshes, and glTF cannot
say that: it writes the material into every file that uses it, so changing the
steel means re-exporting every model made of it.

`.fmat` is text JSON, because it is a few hundred bytes an artist edits between two
runs of the game and that should be visible in a diff. Inside is a
`SurfaceMaterial` — the same vocabulary every model decoder produces — plus the
three things a material inside a model cannot have: images by path, the
application's own shader, and the parameters that shader reads.

The shader is named by a `LightingModel` rather than by a string, because the name
is only half the contract: the flags say what the compiled shader actually binds,
and the flag defaults fall the safe way.

Texture paths are interned into an indexed list at decode time, so a consumer
uploads images without knowing which format they came from and an image used by two
slots is uploaded once.

### 8.4 Textures and caching

PNG and JPEG through `dart:ui`, uploaded as RGBA8, which is what every texture
this repository ships costs: a 2048² one is 16 MB however small its file was.
That is a statement about the assets rather than about the engine.
`TextureFormat` names the BC, ETC2 and ASTC families,
`GraphicsDevice.textureFormatSupport` answers for each of them per backend, and
a KTX2 that arrives carrying blocks those answers allow goes to the device as
blocks. `dart run flutter3d_build:convert --textures` produces them, with
the BC1, BC3, ETC2 and ASTC encoders under `formats/ktx2/encode/`;
[§15](#15-limits) has what is still refused.

Mip chains are built on the CPU by `MipChain.build` and every backend uploads
the same bytes, because WebGL2 has `glGenerateMipmap`, Impeller has nothing of the
kind, and a chain generated per backend is two of them agreeing by accident. Ask
`DeviceFeature.manualMipmaps` first: a hand-built chain samples as **black** on OpenGL ES 2
without `GL_APPLE_texture_max_level`.

A chain is not a memory saving — it costs a third more — it is an aliasing fix.

`ResourceCache` reference-counts loaded assets. Loading is asynchronous; there are
no priorities and no cancellation.

### 8.5 Levels and saves

The level format is versioned JSON, validated before a run, and refuses to read
documents from the future. The validator reports a specific problem with a
coordinate — `LevelIssue(severity, message, where)` — rather than "the file is
broken". Rules about a level *as a whole*, such as "exactly one start", belong to a
particular game rather than to the format, so the game passes them in as a list.
The package contains no monsters, no weapons and no furniture, and holds no opinion
about whether the game has any.

**Every format reads its past, and only the future is refused.** From 1.0 a
1.x engine opens every file a 1.x build wrote. The policy covers `.f3d`,
`.fmat`, `.f3dmat`, `.f3dsplat`, `.f3dtrace`, `.f3dproj`, the level, its
visibility table and lightmap, a save, a `.f3drun`, a share bundle, a
telemetry upload and a racing track. Each reader takes every version from 1
up to the one it writes. A newer file is refused with a sentence naming the
version to update to. A change in what an existing field means bumps the
version and adds a step to the reader's migration list, so an older file is
lifted one version at a time before a field is read. The JSON formats keep a
list of those steps; the binary ones branch on the file's version inside the
record that changed, which keeps `.f3d`'s views over the bytes. Most lists
are empty, because most formats are still at the version they shipped
with. The ones that moved are `.f3drun` ([§9.4](#94-replays)), the data
plugin document (version 4: `scripts` read as `expressions` from 2, a
phase filed under the plugin from 3) and the
level, at version 5. Level format 5 writes a light's intensity in candela,
or lux for the sun, where it was a pre-1.0 unitless multiple (the lift from
4 multiplies by that unit, 5 790.58, and a light that never named its
strength keeps meaning the same one); spells `behaviors`, `behavior` and
`texelsPerMeter`; reads the fog's and a light's colour as a `LinearColor`
at double precision; holds `world` as a `WorldPropertiesPatch` and
`renderSettings` as a `RenderSettingsPatch`, each written back as it was
read; and lets a document carry `geoOrigin` and `physicalMaterial`, kept as
written until a reader fills them. None of that is an edit of a level, so
the digest is taken over the body as format 4 spelled it, and every level
in the repository, and every run recorded against one, keeps its hash.
Unknown fields survive
where a format has a place for them: a level's keys go back out through its
write-through, a save's fields pass through `Snapshot` untouched, and an
unknown `.f3d` or `.f3dproj` section is skipped by its directory.

`.f3dmat` had no version until 1.0. A source may now open with `f3dmat 1`,
and a file without that line is version 1, which is every material written
before it. Each version a reader opens has a fixture under the package's
`test/fixtures/v<N>/`, minted once and never re-minted. The structure rule
`every versioned format has a fixture for each version it reads` counts them
against each reader's constant, and it fails on a `!=` against the current
version.

Shader bundles are not documents but build artifacts, so they are rebuilt
rather than migrated. `flutter3d_build` puts the F3SB container version, the
WebGPU and material section versions and the language version in the stamp
it keys its material cache on, so an update that moves any of them rebuilds
every bundle on the next build. A bundle the runtime still cannot read is
refused with `ShaderBundleException.stale` set, which tells the caller a
rebuild cures it, as distinct from bytes that were never a bundle. The
`.f3d` asset cache works the same way: an entry records `f3dVersion` and
`assetPipelineVersion`, and a mismatch reconverts the source.

**A snapshot is one mechanism, not three.** A save, a replication packet and the
input to a determinism test are the same state snapshot in three uses; keeping
three separate mechanisms correct costs three times as much as one. The format is
versioned with the same refusal to read the future, and the level format's tests
carry over unchanged.

**The physics core's snapshot is a format, not a memory dump.** Until 1.0.0,
`NativeWorld.snapshot()` was the C structs as they lay in memory, read back
only by a build whose struct sizes all matched, so any change to the core
orphaned every save. From 1.0.0 `f3d_snapshot.c` writes the world field by
field, little-endian, with each number's width explicit. A header gives the
format's major and minor, the writer's ABI and the width of a real, and then
come sections, one per subsystem (bodies, heat, fire, lumps, wind, events,
contacts, hulls, meshes, joints, compounds, vehicles, multibodies, water,
spray, bubbles). Each section carries an id, a version and a length, and
each list carries its record size. A reader skips sections it does not know,
passes over fields added after its version at the end of a section or a
record, migrates an earlier section version by that version's defaults, and
refuses another major. Within 1.x a section and a record only grow at the
end. Snapshots from before 1.0.0 are refused, not migrated. The encoding
reads the world; it never steps it, so a restored world still steps to the
bits of the original. `csrc/tests/test_snapshot.c` checks that for every
table the world keeps, byte for byte, and synthesises the older and newer
forms it has to read.

A save is the level *and* the snapshot together. A snapshot stores metres, and
another level's metres are arithmetically meaningful and physically meaningless —
restoring one into the wrong level puts the player inside a wall — so `SaveFile`
refuses to hand out a snapshot without a level name.

**A demo is a save plus a tape.** `Demo` is a level, a snapshot and an
`InputTape` — where the run started and every step's intent after — and
because a step reaches for no clock and no loose dice (§9.3) the same three
reproduce the run exactly. The dungeon records every run through
`EngineLoop.recorders` and writes the last one as `demo.json` when it ends,
either way, so the file that reproduces a bug exists before anybody thinks to
ask for it. `apps/flutter3d_demo_dungeon/test/demo_test.dart` plays six hundred
steps of the shipped crypt, monsters and all, through the document as a string
and back, and holds the two snapshots byte-equal. **That test found the tape
dropping slot requests**: positions, dice and a dead monster all agreed, and the
replay arrived holding the pistol where the player had switched to the shotgun.

**A rewind buffer is a demo with its middle kept.** `RewindBuffer` holds one
snapshot a second and a tape entry a step for the last `history` seconds and
forgets the rest, so a moment in the recent past is a keyframe and the entries
to play forward from it. **Attached to the loop** (`RewindBuffer.attach`), it
records the loop's input and keeps the loop's own capture as each keyframe, so
a rewind restores every part of the state through `EngineLoop.rewindTo` — the
world, the genre's run, a plugin's part — and a `RunTimeline` over the loop
replays through the loop's own steps. The dungeon's kill camera restores the state three
seconds before a death and plays the tape through the ordinary step, sounds and
all, with the camera standing back from the body; then puts the death back.
Three things had to be held for that to work, and each is named where it is
done: the restored state says the game is being played and the run session
must not announce a new level on seeing it; the devices write into the same
`InputState` the tape does and are muted while it plays, the tape lifting the
mute for its own writes; and the buffer is detached from the loop so the
replay is not recorded into the run's history. A crypt snapshot is 1.6 KB as
JSON, measured by the test that holds a rewind to any moment byte-equal to
the snapshot the game wrote there.

**A breach changes the mesh and the collision together, or it is a picture
of a hole.** The dungeon's walls are boxes, and a box minus a box is at most
six boxes, so a rocket's hole is arithmetic rather than mesh surgery:
`subtractBox` in `flutter3d_sim` cuts a brush into the slabs either side of
the hole, and `Breaches` keeps the level's current brush list, swaps the
colliders of the brushes a hole cut for the colliders of what is left, and
bumps a version. The bridge sees the version move and builds the batches
again from the cut brushes — all of them, since a batch is a material's worth
of the whole level — and drops the visibility table, which was baked from
walls without holes in them. The snapshot carries the holes, six numbers
each, not the brushes: restoring puts the original colliders back and replays
the holes in order, which is also how a demo with a rocket in it arrives at
the same walls. The navigation grid keeps its walls; a monster does not learn
a new route through a breach, which is a limit and not a bug.

**A lightmap is the light the walls throw on each other, baked, and it costs
no new vertex layout.** A brush face is a rectangle with its own two axes,
so its unwrap is itself: `LightmapLayout.plan` packs every visible face onto
shelves at a stated density, computed from the level alone on both sides —
the baker and the geometry — so the sidecar carries pixels and a hash and no
table to go stale. `LightmapBaker` gathers rather than solving form factors:
each texel sends cosine-weighted rays through the level's own collision
world and averages `albedo × E` at what they hit, a bounce at a time, seeded
by the texel's index so two bakes are the same bytes. The direct light stays
dynamic by default and the map holds the bounces, RGBM in RGBA8. The second
coordinate rides in the colour attribute: `mesh_lightmapped.vert` is the
standard layout read with `color.xy` as a place in the atlas and the tint
held at white, a fourth vertex stage rather than a fourth layout, and every
lit model adds `albedo × lightmap` beside its ambient with a one-texel black
bound where a material has none, so nothing branches and every picture
without a map is the bytes it was. The crypt bakes in twelve seconds of CPU
at four texels a metre; `lightmapped-room` is a golden in all four sets.

Not in it: a ramp's slope points at a reserved texel holding the level's
average bounce; a spot light bakes as a point, since the level format
carries no cone; a textured material reflects a mid grey, since the bake
reads no texture; and a breach drops the map with the visibility table.

### 8.6 Writers

Every writer takes the same `ModelDocument` every decoder in [§8.1](#81-model-decoding)
produces, the symmetry that makes exporting a model no different in kind from
loading one: `GltfWriter`, `ObjWriter`, `StlWriter`, `F3dWriter` and `UsdzWriter`
all live in `flutter3d_core`'s formats library, next to the decoders rather than behind the Flutter shell,
so an MCP server can export a GLB with no Flutter SDK in the process.

**A writer is a `ModelWriter` value, and the list is `builtInModelWriters`.**
Choosing one was a `switch` in three places — the engine's `encodeModel`, the
modeller's export menu, the MCP server's `export` — with three different lists,
and the engine could write STL while an agent could not. Now each of them looks
a writer up by name or suffix in one list, and an application that ships its own
format appends to it. A writer this package can also read back is a
`CheckedModelWriter`, which is what `exportChecked` round-trips; `.usdz` is not
one, because nothing here reads it, and saying so in the type is better than a
`readBack` that throws.

**`GltfWriter` is the one every other writer is measured against**, because it
is the one format that can hold everything a document carries: hierarchy,
materials, images, skins, animation and morph targets. It writes the extensions
the loader already reads back — `KHR_lights_punctual`, `KHR_materials_unlit`,
`KHR_texture_basisu` when an image's own KTX2 header says Basis Universal — and
names each as `extensionsRequired` only when a reader with no support for it
would have nothing to fall back to.

**`ObjWriter` and `StlWriter` have no hierarchy to write**, so a surface's own
transform is baked into its positions before anything else happens — the same
bake either one does, since STL has no per-object transform slot either and OBJ
groups rather than nests. STL goes further: no materials, no shared vertices
between facets, one flat list regardless of how many surfaces the document had.

**`F3dWriter` is `.f3d`'s own writer** ([§8.2](#82-f3d)), the format symmetric
with its own loader by construction — vertex and index arrays written exactly
as `MeshData` holds them, section by section, so the 360× a project's own read
already measures for a mesh chunk holds for a written model too.

**`UsdzWriter` is a spike, not a fifth feature-complete writer.** Geometry only,
one `Mesh` prim a surface, no materials and no hierarchy past that — Quick Look
support is the question a spike answers before anything commits to the rest.

**`ExportReport` asks two different questions of one write, and keeps them
apart.** `writerWarnings` is what a writer already knew it was dropping while
writing — a skin OBJ has no record for, a second surface STL has no boundary
for; `differences` is what `compareModelDocuments` finds by reading the file
back and comparing it against what went in, which is what catches a rounding
bug or an off-by-one index nobody predicted. A clean `differences` list with
warnings in it is a writer working as documented; differences with no warning
to explain them is a writer with a real bug.

### 8.7 The project file and three undo models

**A format of the modeller's own, because glTF is the way out and not the way
back.** Nowhere in a glTF is there room for the profile a project is being
built against, for the parameters a cylinder still knows itself by, or for a
modifier stack — round-tripping through glTF would mean a cylinder that comes
back as a bag of triangles, with "set segments to 48" a sentence nothing can
answer any more. So `.f3dproj` is its own format, and glTF (or OBJ, or STL, or
`.usdz`) is what a project turns into on the way out, through the writers in
[§8.6](#86-writers).

**The container is `.f3d`'s, deliberately reused rather than reinvented.** A
magic, a version, a 16-byte header, a directory of sections each on a four-byte
boundary, and a section kind the reader does not know stepped over rather than
refused — the same rule for the same reason: somebody opening a project a
newer build wrote should get their objects back, missing only what the new
section carried, and the version only moves when an existing record's own
meaning changes. Eight section kinds exist today: the manifest; edited-mesh
and imported-mesh tables; the blob those two tables address; an image table;
a per-section checksum table; the undo stack itself; and a second image table
for the images only a kept step still samples.

**The manifest and the blob split on bulk, not on importance.** A material is a
dozen numbers and five texture slots, small enough to read in a diff, so it is
JSON in the manifest; the PNG it samples is a hundred kilobytes, so it is bytes
in the blob. A skeleton's joints and a clip's own tracks are the identical
shape of small, structured data, so they sit in the manifest beside the
materials rather than earning a section of their own. Every edited mesh is one
chunk `EditMesh.toBytes` already writes, so there is exactly one half-edge
encoding in the whole repository, read the same way whether it came from a
live document or from history.

**Three undo models answer three different questions, and none of them is the
other two done differently.**

- **A mesh's own journal** (`flutter3d_mesh`) rolls one `EditMesh` back a step
  at a time through `JournaledFloats`/`JournaledInts` over its flat arrays —
  cheap because it is a record of what changed rather than a second copy of
  the mesh: a measured 2% of a full copy against 92–100% for the
  copy-on-write chunks it replaced, on a selection scattered enough to touch
  nearly every one.
- **`ModelHistory` rolls a whole project back** a `HistoryStep` at a time,
  keeping the document as it was rather than asking a command to know how to
  take itself back — the same document-not-reversal choice [§8.5](#85-levels-and-saves)
  makes for a snapshot. `ModelProject` is a value that shares whatever a step
  did not touch, so this is affordable on its own; where a step also edited a
  mesh, `HistoryStep.meshSteps` names how many journal steps that one
  `EditMesh` took, and undo rolls both back together — a document swap and a
  journal roll, one step of each, not two undo stacks disagreeing about how
  far back they are. `amend` — the operation card's slider re-running the
  top step with a new number — rolls that step's meshes back before it runs
  the replacement, or it would extrude on top of the extrusion it is
  adjusting; and a refused mesh command abandons its open journal step
  rather than pushing and popping one, because pushing clears the redo a
  document-level redo is still counting on.
- **A reopened file's own history needs neither.** Every step the file's
  `history` section carries names its own `EditMesh` for that moment, and
  that is work the writer does rather than a property it gets for free: a
  mesh command edits its mesh in place, so the step before an extrusion holds
  the very instance the live project does. `writeProject` walks the kept
  steps newest first, rolls each mesh's journal back by the step's
  `meshSteps` before writing that step's `before`, and deduplicates a chunk
  by the mesh *and* how far it had been rolled back — two moments with the
  same geometry share a chunk, the moments either side of an extrusion do
  not — then rolls every journal forward again before it returns. The tables
  a step changed (materials, images, skeletons, clips, the profile, `nextId`)
  go beside it wherever they differ from the state after it, so a step that
  touched none of them costs its objects and nothing more. `ModelHistory.withSteps`
  reading that back is therefore a swap of which `ModelProject` is current
  and nothing else: the copy a live journal would have paid for is paid once,
  at write time.

### 8.8 Assets per device class

**One source, a file per class, one of them read.** A manifest that names
`classes: [phone, web, desktop]`, or maps a class to its own `lods`, `impostor`,
`impostorCell`, `maxTextureSide` and `lightDifference`, makes the build write
`model.phone.f3d`, `model.web.f3d` and `model.desktop.f3d`, each with its own
level-of-detail chain, impostor and largest texture side. The presets are
`DeviceClassBudget.phone` (levels at 0.5, 0.25 and 0.1, an impostor cell of 32,
`TextureBudget.mobile`), `DeviceClassBudget.web` (0.5 and 0.25, an impostor,
`TextureBudget.web`) and `DeviceClassBudget.desktop` (the rule's own chain,
`TextureBudget.desktop`). The hook carries the phone and desktop files on a
native target and the web files on a build with no code configuration, which
is how a web build calls it, and still writes the single `.f3d` whenever a
carried class has no file of its own, so the loader's fallback always finds
one. `lights --optimize --classes` does the same for a level: a
`crypt.phone.json` beside `crypt.json`, its light set optimised to that
class's tolerance, sharing the visibility table and the lightmap.

At run time the class is picked once
([§4.11](#411-budgets-tables-and-device-classes)) and set as
`assetDeviceClass`. `loadModelAsset` and `LevelLoader.load` read the class's
file first and the plain one when there is none, at the cost of one missed read.
With no class picked, the default, the loader reads what 0.7 read, and a
manifest without `classes:` builds what it built before, to the same cache
key.

---

## 9. The simulation layer

### 9.1 The loop

A fixed step for the simulation, a variable one for rendering, and interpolation at
draw time (`InterpolatedVector3`, `InterpolatedAngle`).

`EngineLoop` owns three decisions that have no other home (they were the
0.x `GameLoop`'s, which is gone in 1.0.0):

- look input is not consumed if no step ran this frame, or mouse movement is lost
  on a fast monitor;
- look input is divided evenly between the N steps of a frame, or the camera
  stutters;
- `beginStep`/`endStep` bracket every step, so a latch fires exactly once — without
  it one click is three shots.

Pause stops the clock rather than accumulating time it later throws away.

**`EngineLoop` owns the whole frame**, which the 0.x `GameLoop` never did: it ran
the steps, and each game wrote the rest of its frame by hand. One call a
frame now runs:

1. input, with the look spread over the frame's steps;
2. the fixed steps, each through the step phases `input`, `movers`,
   `physics`, `fields`, `rules` and `publish` (`fields` was `elements` until
   1.0.0-rc.1, and a loop still finds it by that name);
3. the post-step, which hands the frame channel its events;
4. the frame phases `animate`, `audio`, `camera`, `render` and `ui`.

Games and plugins add phases between these and systems inside them, ordered
by named `after`/`before` constraints and sorted at a step boundary. Where
the constraints leave a choice, registration order decides: the
application's registrations first, then each plugin's in install order. A
cycle is an error that names the systems in it.

Time is handled in four ways.

- **The step rate is the world's** (`WorldTiming`), as gravity is. `dt` is
  one step of it.
- **The clock is a source the loop is given.** `EngineLoop.time` is a
  `TimeSource`: `realTime`, `scaled` by a factor, a `log`'s timestamps one
  gap a frame, or `manual`, moved by hand. It decides how many simulated
  seconds a frame drawn by `frameAtVsync` brings, and `FrameCadence` asks it
  for the seconds of a refresh it draws, so a laboratory at a tenth of real
  speed draws every refresh and steps a tenth as often. The fixed step is
  the world's whatever the clock is. Without a cadence, `frameAtVsync` hands
  the frame its clock's time. `Flutter3dView.time` and `Scene3D.time` hand
  the view's loop a source; null is `TimeSource.realTime`.
- **The time scale** changes how many steps a real second runs, never `dt`.
  A slowed run therefore arrives where a fast one does.
- **Lost time is announced.** A frame that owes more steps than the policy
  allows publishes a `TimeLost` on the frame channel, and so does a frame
  longer than the longest the loop accepts. `CatchUp.within` carries a
  bounded debt into the next frames instead of dropping it.

Plugins are switched only at a step boundary. The loop journals each change
with its step (plugins, step rate, time scale), a run file carries the
journal, and a replay schedules it. `resetClock` forgets the time a level
spent loading, which happened in no game.

**State goes one way.** The loop's `snapshots` hold every part of the
state: the loop's world first, then each genre's run under its plugin id
(`GenrePlugin` adds it, capturing the run's own `save`), a physics world's
floating origin (`carryWithOrigin`, restored before the bodies written in it),
a data plugin's Wasm memory, and whatever part a plugin adds. `rewindTo`, a
rollback, the double-step check, a rewind buffer (`RewindBuffer.attach`), the
run timeline, a replay test and the conformance harness all capture and
restore through it, and a rewind that would restore nothing refuses. A run's
own snapshot — a tape's start, its checkpoints — goes through the same path
as the genre's part (`loopStateOf`, `runStateOf`), which is what keeps every
recorded tape replaying.

**The view reads published state.** A step publishes, once anything reads
it, a `PublishedState`: the published components of the loop's world and of
each world a genre adds (`PublishedWorlds`), positions as `WorldPosition`,
and the steps' events encoded by their codecs, so a step event is declared
with one. A frame phase reads `LoopContext.published`, and `LoopContext.world`
throws there; a view asks a question by name (`SimulationHandle.ask`); and
`ActorVisuals` draws a run's actors from the published rows. That is the
shape a simulation in another isolate keeps.

**An instrument reads through the same door.** A `Probe` is a component: an
entity carrying one is read at the end of every step, after the `publish`
phase's systems, and its `ProbeReading` reaches the view as
`PublishedState.probes` and is written on the run's tape. A gauge or a chart
reads that and never the world. The probe is part of the state; what it reads
is not changed by reading.

**Every game runs on it.** Each demo builds an `EngineLoop`, installs its
genre's plugin and registers its own work as systems: what came before the
genre's step goes in `input`, the genre's step is the plugin's system in
`physics`, the elements step in `fields`, and what read the step (a demo
checkpoint, the events drained, the interpolation pushed) goes in
`publish`. Frame work moved into the frame phases in the order it had.

| Game | Step order now | Its recorded runs |
|---|---|---|
| Platformer | `input` aim and keyframe, `physics` `platformer.step`, `fields` the level's water and fire, `publish` react | re-recorded: the elements moved from inside the genre step, before the runner, to after it, and the snapshot keeps them under `parts` |
| Dungeon | `input` weapon and keyframe, `physics` `shooter.step` between the rp-06 timer's two systems, `publish` the rest | replay as they were |
| Racing | `input` drivers, pit stop and keyframe, `physics` `racing.step`, `publish` checkpoint, events, ghost | replay as they were |
| Strategy | `input` restock, `physics` `strategy.step` (the bots, the match, `afterStep`), `publish` record and prune | replay as they were, now with a pose record |
| Hollow, Reef, Water, sandbox | controls in `input`, world in `physics`, elements in `fields`, the game's rules in `rules` | nothing recorded; a fixed `dt` instead of the frame's, so the feel moved slightly |
| Flame (`HasFixedStep`) | `input` followers and step starts, `rules` `fixedUpdate`, the stepped components and, opted in, Flame's collisions, `publish` step ends | River and the arcade record nothing |

The arcade's rules, which ran in Flame's variable `update`, are its
`fixedUpdate` now. River opts into `HasFixedStepCollisions`, so its hitboxes
are tested once a step instead of once a frame.

### 9.2 Step order

`WorldStep` holds the order the world is stepped in, as **named phases the game
calls** rather than one `run(dt)`:

**Movers first**, so a crate falling onto a lift that moved this step lands on
where the lift is now. **`reindex` before the bodies** — recorded as an argument
rather than a measurement, and no test pretends otherwise. **`clearKinematicDeltas`
after the bodies**, which is tested: a platform moving *sideways* carries its
passenger only through the delta, and clearing it early leaves the player standing
while the floor departs. **`update` before `publish`**: overlaps dispatch inside
`update` and report through flags, and `publish` is what asks the machinery what it
did — without it every consequence read out of those events silently never happens
while the world goes on changing. A step that reaches the end without publishing
trips a debug assert.

The phases are named and the game calls them in order because the constraint is not
the class's to settle: the platformer steps its actors **before** `reindex`, so the
index catches them and a sweep does not find a patrol in last step's place; the
shooter steps its actors **after everything**, so a monster reacts to where the
player just got to. Both are good arguments, and a single `run` would have picked
one silently.

### 9.3 Determinism

No step reaches for the system clock, and no step takes randomness from anywhere
but an explicitly passed `GameRandom` — a generator whose state is a number that
can be written down and restored. The generator is a required parameter with no
default, because a documented trap is still a trap and what makes this one
avoidable is that there is no way not to notice it.

Three things hold the rule, and none does another's work:

- **the scan** — "a step reaches for no clock and no loose dice" in
  `tool/structure.dart`. It fails on the *next* `Random()` or `DateTime.now()` at
  the moment it is written and names the file; it cannot say whether a simulation
  actually diverges. It covers every package and, since step 8 of
  `tasks/0.9-plugins.md`, every application but the tools and the showcase
  (`notARepeatedApp`); a demo's file that only draws says so in an exemption
  with its reason, and the files the scan found inside a step are listed in
  that plan to be moved onto `Portable`;
- **behavioural tests** — each game's own, because the step belongs to the game;
  they will not say where the leak is;
- **`determinism_test.dart`** — about what the first two stand on;
- **`parity_test.dart`** — about whether the same tape is the same run on a
  *different machine*, which is a different question and had never been asked;
- **the double-step check** — `EngineLoop(determinismCheck:)`, in a debug build
  only. Each checked step runs from a snapshot, the snapshot goes back, and the
  step runs again with a digest after every system; the first system whose two
  digests differ is named in a `StepDivergence`, with the plugin that added it.
  It answers the question the others cannot: *which* of forty systems read
  something it should not have;
- **`flutter3d_lints`** — the same rules for code outside this repository: an
  analysis server plugin a plugin's author enables in `analysis_options.yaml`.
  Its rules are resolved rather than read as text, and a test holds their list
  of functions to the scan's.

#### Determinism across platforms, measured

This section used to say that floating point in the VM and in a browser "need
not agree bit for bit", and to conclude from that that determinism here was for
tests and replays and not for anything over a network. The premise was true as
a statement about what is guaranteed and it had never been *measured*, and a
conclusion drawn from an unmeasured premise is where a whole design gets ruled
out for nothing.

It is measured now. The answer is not the one the old text asserted and not the
opposite of it either, and the difference between the two measurements is the
part worth carrying.

**The primitives.** Twelve `dart:math` functions, twenty thousand arguments
apiece, digested and compared across three environments: the Dart VM and Chrome
on macOS-arm64, and both again on ubuntu-x64 in CI:

| Function | Same bits everywhere it has been asked |
|---|---|
| `sqrt` | yes |
| `pow`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `log` | **no** |

Exactly one function is portable, and the specification is the reason it may be:
IEEE 754 requires `sqrt` to be correctly rounded. Every transcendental differs,
and so does every combination of them. There is nothing portable to build a
substitute out of.

**`pow` was on the first row for five days**, and the third machine took it off.
Two libms agreed on it at the one exponent asked about, which was enough to read
as a property of `pow` and was only a property of those two libms; ubuntu answers
a different digest in both of its environments. That is the table working rather
than breaking — a row gained an answer, and it gained it in a test rather than in
somebody's replayed run. `packages/flutter3d_sim/test/parity_test.dart` carries
every digest beside the ones it disagrees with, and is the authority this section
is written from.

**The simulations.** A thousand steps digested every twenty-five:

| Scenario | Checkpoints matching |
|---|---|
| Character controller through a room of brushes | **40 of 40** |
| `SphereVehicle` on flat ground, scripted driver, on the host libm | 17 of 40, first divergence at step 75 |
| The same drive, once the tyre curve ran on `Portable` | **40 of 40**, on all four environments |

The middle row is the finding and the last one is what was done about it. Two
libms disagree on a small fraction of arguments; whether a run diverges is a
question about which arguments *that* run reaches. Walking reaches almost no
transcendental. Driving is made of them — `tan` in the bicycle-model steering,
`atan` twice a step per tyre in the Pacejka curve, `atan2` for the slip angle,
`tan` again in the coefficient the curve is built from — which is why the car
was the counter-example and why it is the best confirmation now that not one of
its recorded digests had to change.

**A correction, kept because the shape of the mistake recurs.** The first
version of the primitives table sampled twelve hand-picked arguments and
reported eight of ten functions portable, with `sin(x) / cos(x)` and
`atan2(x, 1)` as portable substitutes for the two that were not. All of it was
an artefact of the sample size. The substitution went into the vehicle before a
wider sweep took it back out — it does cut the car's disagreement from
twenty-three checkpoints to one, which is a large effect and not a fix, because
a change justified by "it diverges less often" has failures that are rarer and
no less real. **A test of where two implementations agree will report that they
agree.**

**What this settles for a verifying server.** The two ways out were a run
replayed on the platform it was played on, or a step that stops calling
functions whose answers are a property of the machine. The second one is
written: `Portable`, in `flutter3d_foundation/lib/src/portable_math.dart`, answers
the ten names the scan refuses — `sin`, `cos`, `tan`, `asin`, `acos`, `atan`,
`atan2`, `exp`, `log`, `pow`, plus `sinCos` for the pair a call site wants
together — out of `+`, `-`, `*`, `/`, `sqrt`, comparison and the bytes of a
double, every one of which Dart pins to IEEE 754. Two platforms running it
cannot disagree because there is nothing left for them to disagree about, which
holds for platforms nobody has measured as well. What it does not promise is the
last bit against `dart:math`: these are minimax polynomials accurate to a couple
of units in the last place, and `portable_math_test.dart` holds that bound.
`a step asks no machine for an answer` is the rule that keeps the call sites,
and the racing game's own parity test is what it bought — twenty-three
disagreeing checkpoints of forty, then none. The checkpoints are still how a
mismatch is localised, and a mismatch is a quarantine somebody looks at rather
than a verdict.

Two things this does **not** say. Linux has now answered and did not agree: on
2026-09-07 `tool/ci.sh`'s ubuntu-x64 machines asked the same question of the
same bytes and differed in eleven rows under the VM and two under Chrome (run
34121423137). Those answers are recorded rather than the question being
silenced, which is why the group is green again. And it is the character
controller and the arcade vehicle, not the rigid-body solver, whose divergence
nobody has measured.

The digest is `StateDigest`, and it is 32-bit FNV-1a arrived at by a route a
browser can walk: the multiply is done in halves so that no intermediate passes
2^53, numbers go in as the eight bytes of their double rather than as text, and
map keys are sorted so that the order a restore wrote its fields in cannot read
as a divergence. `DigestTrace` takes the checkpoints and names the first one two
runs disagree at, which is what turns "the replay diverged" into an interval to
bisect.

### 9.4 Replays

`InputTape` stores a seed and one entry per fixed step. An entry holds
**transitions** — what was pressed and what was released — plus the axes and
analogue readings, which transitions cannot express and are therefore written every
step. The tape's size is proportional to what the player did, not to how long they
played.

It is a tape of intents, not of poses. The racing game's ghost is the second kind
and is right to be, since it survives the simulation changing underneath it; a tape
of intents does not survive that and must not — one that still arrived at the same
place after the physics changed would be a recording of nothing.

One tape covers three things: a replay at a few bytes a second; a bug that happens
once in a thousand steps, reproduced from a file attached to a report; and a test
that plays a whole level and asserts where it ended.

**From 1.0 a run carries both kinds** (decision 9 of `tasks/1.0-stability.md`):

- **The simulation's version.** `Demo.simulation` is a `SimulationVersion`
  (in `flutter3d_plugin_api`, which a network hello and a plugin's manifest
  both reach, and imported from there): the engine's number
  (`SimulationVersion.engineVersion`), the genre's
  (`platformerSimulationVersion`, `racingSimulationVersion`,
  `shooterSimulationVersion`, `strategySimulationVersion`), the numbers of
  any genres played beside it (`otherGenres`) and every simulation plugin's. A patch never
  changes the simulation. A minor that changes how anything moves bumps the
  number that owns the change. A run written before the numbers existed is
  read as version 1, the simulation 1.0.0 shipped.
- **An honest refusal.** `Demo.refusalOn` compares the run's number with the
  build's. A tape from another simulation is refused before a step is
  played, with a sentence that names both numbers and says whether to update
  (`ReplayException`). The alternative was replaying it into a divergence at
  the first checkpoint, which reads like a bug in the simulation. The game's
  replays (`replayDemoOnLoop`, `rewindBufferFromDemo`) take the build's
  `simulation` and refuse. Both play through the loop: the file's start, the
  run's own snapshot, is restored as the run's part of the loop's snapshots
  (a genre's plugin id), and each checkpoint is digested from that part. So does `flutter3d_sim_mcp`'s `verify`,
  for a game whose `HeadlessGame.simulation` names one.
- **A pose record beside the tape.** `Demo.poses` is a `PoseRecord`: each
  named body's place and quaternion every few steps (four by default),
  rounded to a millimetre, an absent body written as one null. Nothing in it
  is simulated, so it plays on every build. The tools fall back to it when
  the tape is refused. The platformer's ghost races the runner's track from
  it (`PoseRecord.track` gives the racing ghost's `GhostTape`, drawn by the same
  `GhostPlayback`), and the editor's run page and `f3drun_info` say what it holds.

The strategy genre's `MatchDemo` carries the same two fields. Its format 1
was refused outright, because it predates the map's water and fires in a
match. It now opens through a migrator that tags it with that older
simulation (`MatchDemo.preWaterSimulation`, strategy 0), and only its tape
is refused.

Both fields are additive, so `Demo.formatVersion` stays 3. Older versions
reach the current one through `Demo`'s migrator chain, and
`packages/flutter3d_sim/test/fixtures/v<N>/run.f3drun` holds one file per
version the reader accepts.

### 9.5 Entities

An ECS carries entity state: creation and destruction, components added at run
time, queries by component set. The transform hierarchy stays in the scene graph.

**Every component is serialisable**, and that is the condition the ECS exists for
rather than a feature beside it: a world snapshot, delta compression and
client-side correction all need the state enumerable in one place rather than
spread across lists the systems own.

### 9.6 Events

**One typed bus with two channels**, owned by the loop. For a long time
this section said there would be no bus. A shared bus recreates at the
subsystem level the mistake an untyped "who is this" field makes at the
object level: the sender does not know the receiver, the type is lost, and
debugging turns into a hunt for a subscriber. That argument still holds,
and the bus is built around it. Events are classes (`BusEvent`), a
subscriber names the class it wants, and the order subscribers are called
in is fixed: the application's first, then each plugin's in install order,
never a hash map's.

- **The step channel** is collected during a fixed step and handed out at
  the step's end, on the same turn, and not through a `Stream`: an event
  delivered between two steps lets a listener change the world in a gap no
  replay reproduces. A step subscriber is part of the
  simulation and is run again on a rollback.
- **The frame channel** carries sound, particles and the interface. It
  receives each step's events once. A step run again on a rollback or a
  scrub is marked `resimulated`. The frame channel reconciles that step's
  events by step, sequence number and digest with what it already showed.
  It shows only what is new, and `onRetracted` hears what the correction
  took back. Machine facts such as `TimeLost` go only on this channel,
  because the step channel is digested and a faster machine would digest
  differently.

**Each step's events are digested**: the name, the declared codec's version
and what the codec encodes, or, for an event declared without a codec, the
fields it writes in `digestInto`. Every genre event is declared with a
codec. `Demo` carries the digests as an `EventTrace`, so a
replay that parts from its recording is caught at the step whose events
differ, not only at the next state checkpoint.

The listeners publish here as well. `ElementsListener.toBus` and
`RenderListener.toBus` make listeners whose callbacks publish typed events
(`ElementCaught`, `ElementWetted`, `FrameDrawn`, `FramePassSkipped` and the
rest), so the `listener` fields stay as thin adapters onto the bus. The
elements' world events are one type, `ElementEvent`, whose kind is a
`NativeEventKind`. The core's kinds stay closed. A plugin element registers
its own kinds in `ElementEventKinds`, with codes from
`NativeEventKind.firstPluginCode` up, and a name or code claimed twice is
refused with both claimants named.

The typed per-step lists inside a step stay where they are:
`ActorSystem.died`, `ProjectileSystem.detonations` and
`MechanismWorld.events`. They are wiring between the parts of one genre's
step, synchronous and typed. What a step tells the game goes only onto the
bus. A genre's simulation publishes each `GameEvent` onto the bus it was
handed (`publishTo`) at the moment it happens, so the step channel holds the
step's events in the order they happened, and a game reads them with `onStep`,
`onFrame`, or at the step's end from `StepEventSummary.events`. A simulation
stepped by hand, without a loop, publishes onto a `DirectBus`, which hands
each event out as it is published. Until rc.1 the genres also kept a drained
buffer, `GameEvents`, beside the bus; it is gone.

### 9.7 Level logic is data

Level logic is expressed as data. Mechanisms — doors, lifts, buttons,
triggers — compose through signals, and the format is versioned and validated
before the run.

This section used to say there would be no embedded language at all, because
"in AOT Dart an interpreter means FFI, which breaks the web". That was wrong
about interpreters: one written in Dart needs no FFI and runs in a browser like
any other Dart. What decided it in 0.9 was size and determinism, not FFI, and
the answer differs by kind ([§12.1](#121-plugins)):

- **Wasm** is in. A module is stepped by a Dart interpreter of the 32-bit
  integer half of WebAssembly, small enough to own, metered by fuel and the
  same on every platform.
- **Interpreted Dart** is out. It was an interface, `ScriptRuntime`, with no
  runtime ever shipped: the one candidate, `dart_eval`, depends on an
  analyzer this workspace cannot resolve beside its own, and would ship a
  compiler to every player to run what a build could have compiled. The
  seam was removed in 1.0.0-rc.1, and the **expression language** takes its
  place: a data plugin's `expressions` are rules over declared world fields,
  evaluated deterministically without a compiler in the game. This build
  reads them and refuses, by name, to install a plugin that brings one: the
  evaluator is not wired into the data plugin yet, and a simulation missing
  one of its rules would replay as another simulation.

What is still lost is hot reload of gameplay logic written in Dart without a
rebuild, partly compensated by Flutter's own hot reload, and now by a Wasm
module or a data plugin loaded while the game runs.

### 9.8 Navigation

A grid of standing places baked from the brushes, not a navmesh: the format
has no slopes, so a navmesh over axis-aligned boxes would be a pipeline whose
output is the rectangles that could have been rasterised directly. One flow
field per class of body, swept from the player, because nothing targets
anything else and thirty searches would compute thirty prefixes of one tree.
Baked from the brushes rather than the collision world so that a door's
position at load is not frozen into the architecture.

**A jump link is the move the grid cannot express.** The walk is a rise of at
most a step and a drop of at most a fall; a pit and a ledge are outside it,
and a field over the grid alone stands a platformer's enemy at the first edge.
`bakeJumpLinks` scans from every edge cell in eight directions across the
cells the walk refuses to the first cell it would accept as a landing, and
writes the rise and the gap on the link. A `JumpReach` — jump speed, gravity,
running speed — says what a body clears, from the later root of the flight,
and a field filters the baked links by its own body's reach with that body's
width added to every gap, since a link is measured centre to centre and a body
stops a radius short of each edge. The sweep relaxes a link backwards from its
landing to its take-off at its distance plus two cells, so a walk of equal
length wins; `ActorSystem` jumps through the controller's buffered request
when the body stands on the take-off cell, which is the same rule the player's
jump plays by. Not modelled, and stated: headroom along the arc, moving
platforms, a run-up longer than the take-off cell. The platformer's `Hunter`
is the brain built on it, and a test runs a real body over a real three-metre
pit and asks whether it arrived.

### 9.9 Two machines, and the versions they check

Rollback and lockstep (`flame_multiplayer`, `flutter3d_net`) work only when
both machines compute the same step from the same frames, and §9.3 is about
two machines running one build. Two builds are a different question, and the
answer is checked before a step is run rather than discovered a few seconds
into a race.

- **The protocol, major and minor.** `WireHello.currentProtocolMajor` and
  `currentProtocolMinor`. Within a major the protocol only grows: a minor
  adds messages and optional fields and never changes or removes one a lower
  minor sends. Two machines of one major play together whatever their
  minors, on the lower of the two (`sharedMinor`). Another major is refused.
- **The simulation version, exactly.** A game's own number: a patch never
  changes what a step computes, and a minor that does bumps it. Two
  machines on different simulation versions are refused, whichever is
  newer, because there is no older step to fall back to.
- **Where it is checked.** `PeerRoom`'s hello carries both, beside what the
  machine says it plays, and a machine that cannot be played with is not
  met: `refusal` is a sentence naming the version to update to, the room
  answers once so the other side hears the same, and its channels pass
  nothing from the refused machine. A hello from before versions reads as
  protocol 0.0 and is refused like any other major. The relay asks the same
  of a room, a party and a match through `protocol=` and `simulation=` in
  the address: another major or another simulation version is closed with
  that reason, and matchmaking keys on the simulation version, so strangers
  are matched only between builds that compute the same step.

---

## 10. Physics

`flutter3d_physics` is pure Dart with no Flutter dependency.

**Shapes:** box, sphere, capsule, wedge and heightfield. Raycast, shape cast and
overlap queries, filtered by layers and masks. Triangle meshes are absent.

**A shape of a caller's own is a `CustomShape`**, or any class that extends
`CollisionShape`, an `abstract base class` since 1.0.0-rc.1 rather than a
sealed one: every pair method defaults to the GJK walk, ground to the
field's prisms, a ray to the bounding box and inertia to the solid box, so a
convex shape that says its bounds, planes and support meets everything, and
the native core hulls any such shape from its support points. `CustomShape`
is a convex solid described by its support function. Overlaps go
through a GJK walk over the two shapes' supports, exact and deterministic; a
sweep and a ray take its bounding box unless it overrides `expandedPlanes` and
`raycast` with its real faces. A backend with the `ShapePhysics` capability
turns it into its core's own hull, sampled in `customShapeSamples`
directions.

The wedge is a box with one edge cut away — a ramp — and it is a *shape* rather
than a brush the loader tilts because a level document has no rotation in it and
because a solid that collided as its bounding box would be a wall a player stands
on top of, which nothing in a test would have said. Its steepness is its own
proportions and its uphill direction is one of four, so a slope stays something a
level author reads off the sizes they typed. `CollisionShape.expandedPlanes` is
what makes it affordable: the wedge answers with five real faces, and every
sweep and query the world already had reads it through that.

**The heightfield is the first shape that is not convex**, and it is what a game
played on ground rather than in rooms stands on. A field of samples is a surface
with dents in it, and no intersection of half-spaces has a dent, so the plane
walk every query rests on cannot describe one solid — it describes several.
`CollisionShape.partsIn` is that door: a query names the box it cares about, the
shape hands back the convex pieces near it, and the walk runs once per piece.
Each piece is one triangle of the surface extended downwards into a prism, so a
sweep against ground is the same closed-form arithmetic as a sweep against a
brush, several times over. It costs four times a brush for one sweep and nearly
seven times for a whole step of a walking body; `tool/ground_cost.dart` holds
the measurement.

**Where two triangles meet is not a surface**, and saying so is the whole
difficulty. Each prism ends in a vertical face that the next prism continues
through, and a body sliding across the join enters that face: it is stopped dead
by a wall nobody drew, or shoved sideways out of the hillside by the next
depenetration. `CollisionShape.partSeams` names those faces and the world
refuses to report a contact on one. Nothing is lost by refusing, because a field
of samples has no vertical walls to begin with — a cliff is a very steep
triangle, and its *top* face is real.

That non-axis normal is a change to what a sweep can report. It was one of the
six axes for as long as every shape offered its bounding box; a ramp broke that
and ground breaks it everywhere. Reading `normal.y` against a walkable limit is
still exactly right; treating the vector as an axis and a sign is not, and
nothing in this repository did.

**The samples are copied in rather than shared.** The simulation's level format
carries a field of heights of its own, and the simulation depends on this
package — so this package cannot look at it without making a circle out of a
line. A caller hands over the same `Float32List`, and the two describe one
surface because they split each quad along the same diagonal.

**The character controller is capsule-based and kinematic**, with steps, sliding
and coyote time. It is deliberately not rewritten as a rigid body: a player driven
by forces is a player who slides, and every shooter and platformer that feels good
drives its character kinematically and meets the dynamics through explicit
impulses.

**Rigid bodies** carry mass, gravity, impulses, pushing, rest and sleep, without
rotation. Angular momentum, inertia and joints are absent; when they arrive the
route is a **port** of a solver rather than a binding, because a port is readable
and keeps the web.

The reason there is a solver here at all rather than a dependency is not solver
quality but the **second world**. Every Dart physics library brings its own world,
shapes and broadphase, while the character controller, the doors, the navigation
bake and the snapshot all live in `CollisionWorld`. Two worlds obliged to agree
about where the walls are is exactly the class of failure this repository removes
systematically. An FFI binding to a mature C solver would break the web.

**Layers live in the game package, not the physics one.** A collision world that
knows what a monster is cannot be given to a game that has none. Physics holds the
rule — two colliders meet when each is in the other's mask — plus `Layers.all`, and
the game supplies the names.

---

## 11. Input, audio and UI

### 11.1 Input

`InputState` does not know where an action came from. Actions are logical, with
latches and axes; one `ActionMap` maps sources to actions — buttons, composites,
sticks and the mouse's motion, many sources to one — and is shared by every
device and the settings screen, so rebinding happens at run time and persists
in the settings file.

**`GameAction` is an open value class with equality by name**, not an enum, so a
genre adds `dash` or `reload` without editing the engine. Equality by name rather
than by reference is a save-file requirement: the config stores names, and an
action read back from a file has to be the same action.

**Held is a count, not a bit.** `W` and the up arrow pressed together and one
released must not stop the player.

**Magnitude belongs to the action rather than to a second input type.**
`InputState.magnitude` gives 0.42 from a trigger and 1.0 from a key, and the simulation
never learns which it was. `clearMagnitude` exists because a device that fell
silent holding zero would otherwise shadow the keyboard until a restart.

**Everything is bound, and a half-axis keeps its magnitude.** A stick is a
`DualAxisBinding` to walking, looking or a game's own two-number action; a
stick's direction bound as a button (`pad:axis.leftStickX-`) presses its action
past a threshold and gives it how far the stick is pushed, so steering through
a pair of actions is not made digital. A numbered slot is an action too
(`SlotActions`). What a genre starts from is its defaults
(`PadInput.addDefaultsTo`, `addDrivingDefaultsTo`), and a player can move any of
it.

`pad_input` covers web, Android, macOS and iOS. The rule the package is built
around is that **the native part decides nothing**: it reports which device is
connected and which axes that device admits to, forwards events, and says when the
application backgrounds. Every decision is in Dart and under test, because that is
where the difficulty is — a trigger sits on either `AXIS_LTRIGGER` or `AXIS_BRAKE`,
a d-pad is sometimes a hat axis and sometimes keys, and in the second case Flutter
delivers it indistinguishably from the keyboard, so `pad:dpad.up` is deliberately
not emitted for it rather than putting a falsehood in the player's config.

**Button names are physical positions** (`face.south`, not `a`), because the string
goes into a config read years later, possibly on another gamepad: Xbox calls the
bottom button `A`, PlayStation calls it cross, Nintendo swaps `A` and `B`.

macOS and iOS share one Swift source, since `GameController.framework` is the same
on both; the only difference is that Apple counts a stick axis positive upwards
while Android, the browser and this package count it downwards, and the sign is
flipped in Dart, once, under a test.

`flutter3d_pointer_lock` supplies relative mouse movement, which Flutter surfaces on no
desktop platform and does not surface in a browser either. A method channel on
each native platform (macOS, Windows through Raw Input, Linux through an X11
grab, Android through `requestPointerCapture`, an iPad through
`prefersPointerLocked`), and the browser's own Pointer Lock API through static
interop, chosen by conditional export the way `pad_input` chooses its gamepad. Three rules
matter. A `reset` on construction, because a plugin outlives a hot restart and
would otherwise strand the cursor with nothing left to ask for it back. Focus loss
must **release** rather than pause, or a hidden cursor ends up over another
application's window. And in a browser the capture must be asked for inside the
handler of the press that prompted it: `requestPointerLock` is refused without a
user gesture behind it, a refusal arrives as an event rather than as an exception,
and a backend that assumed success would leave a game believing it holds a pointer
it does not.

`TouchControls` writes into the same `InputState` a key does. `Playing` answers
three separate questions — can the pointer be captured, where does camera rotation
come from, does the player have fingers instead of a keyboard — and it now asks
each of them of the thing that knows. **`kIsWeb` was the wrong question twice
over**, and both answers were wrong for a year: a desktop browser can capture a
pointer, and the web build of a first-person game was being dragged around like a
phone; a phone in a browser has fingers, and the same guard hid the on-screen
stick from every player who opened a demo on one. So capture is asked of
`PointerLockPlatform.instance.isSupported` — which also fixes Windows and Linux,
where the old platform list claimed a capture the plugin has no native side for
and then turned off drag-look, leaving a camera that could not move at all — and
fingers are asked of `defaultTargetPlatform`, which reports a mobile browser as
`android` or `iOS`.

### 11.2 Audio

Loading and streaming music, 3D positioning with attenuation and panning, voice
limits and priorities, and mix buses. `AudioBus` is an open value class like
`GameAction`, and a bus is spent when a voice is issued rather than when it is
chosen. No Doppler.

**A wall makes a sound quieter and duller, and both come from one number.**
`AudioScene.occlusion` is a callback the game supplies, because the walls are
the game's; the bridge's `SoundOcclusion` answers it by walking the ray from
the source to the ear through the level's collision world, letting every
obstacle it meets take half, down to a floor that keeps a distant torch from
switching off as the player rounds a corner. Thickness is not measured — a ray
that begins inside a box is not stopped by that box, so every wall counts once
however thick — and the answer is pure, so a replay sounds the way the run
did. The share that got through goes to the backend as the gain; one minus it
goes beside it as a *muffle*, which the SoLoud backend turns into a low-pass
cutoff per voice, geometric between 16 kHz open and 600 Hz through a wall,
because hearing is geometric. The dungeon had a wall test since its first
commit and it was yes-or-no: a torch behind a door and a torch three rooms
away were the same torch.

### 11.3 UI

Flutter. Unicode, DPI scaling, layout containers and world-space panels all come
free, so no immediate-mode debug UI toolkit is needed for either the overlays or
the editor.

Screen state — level loading, pause, settings, rebinding, run state — lives in
BLoC, which is what makes it reachable from a test. The boundary is drawn
explicitly: **the simulation step does not go through BLoC**, nor does the camera,
the particles or the scene. State per step would be an allocation and a widget
rebuild sixty times a second, and keeping the frame rate away from the fixed step
is what the game layer is for.

**The automap is the navigation grid, remembered.** A brush level already has
its map: every cell an agent can stand in is floor, and the grid was baked from
the brushes for the monsters before anybody thought of drawing it. `Automap`
in `flutter3d_sim` adds the memory — which cells the player has been near —
and it reveals by *walking*, a flood from the player's cell across cells an
agent could step between, so a wall stops the reveal the way it stops the
player and the room behind it stays dark until the door is opened. Walls are
the cells the walk could not enter, not the cells nobody can stand in: the
grid calls the roof walkable, because a wall's column has one standing place
and it is the top of the ceiling under open sky, so "unwalkable" would miss
every wall of every room with a ceiling. A map pickup floods without a radius
from where the player stands, which is also what keeps the roof and the
sealed rooms off the map. What was seen is in the snapshot as runs of bits —
the crypt's bitset would be four kilobytes however little was seen — and
`AutomapView` in `flutter3d_game` paints it, centred on the player and
turned to face the way they do. The dungeon shows it on M and keeps the fight
running underneath.

---

## 12. Extension points

### 12.1 Plugins

**One unit for everything outside the kernel: `Flutter3dPlugin`**, in
`flutter3d_plugin_api`. That package has its own API version and no
dependencies. A plugin has a manifest and an `install(host)`.

The manifest declares:

- an id, which is also the namespace for the plugin's tools;
- the plugin API version the plugin was written against;
- its dependencies;
- the backends it runs on;
- whether it touches the simulation or only the view;
- its permissions.

`install` registers what the plugin adds through the `PluginHost`'s
registries. These belong to one engine instance, and nothing is global.

- **The kernel's registries** are the loop (phases and systems,
  [§9.1](#91-the-loop)) and the bus (event types and subscriptions,
  [§9.6](#96-events)).
- **The rest are typed slots** that the owning package fills as it is
  opened: render steps, decoders, entity kinds, the editor, MCP tools. A
  plugin looks one up by type and is refused by name when the engine has
  none.

`PluginManager` is the host. It refuses a plugin for another major, or for a
newer minor, with a sentence. It installs in dependency order, with ties in
the given order, and names the plugins in a dependency cycle. It tracks every
registration a plugin makes, so switching the plugin off withdraws them.

**Switching happens at a step boundary, and is written down.** `enable`,
`disable` and `reorder` are checked when asked; disabling a dependency of an
enabled plugin throws and names the dependent. The change itself is made
before the next step and journalled with that step, and a replay makes it
at the same step. A plugin that declares `touches: view` may not add to a
step phase or subscribe to the step channel. Its switches therefore change
nothing a replay checks, and a run file that holds only such switches
stays readable by older builds.

**Discovery.** A package marks itself `flutter3d_plugins: plugin:
<import>#<Class>` in its pubspec, or gives a list of those. The key was
`flutter3d:` before 1.0, which drew a warning from `pub publish`;
discovery still reads it, and warns, until 2.0 (decision D). A package of
several libraries may mark each library instead, a map from the library to
the classes it declares, which is how `flutter3d_post` names the plugins of
its six families; all three forms read the same. The build hook
(`flutter3d_build`) writes `lib/plugins.g.dart` from the application's own
dependency graph, not from the whole workspace, as `installedPlugins`, a
`PluginGroup`. A list passed in code overrides it.

**The application picks, in a plugin group's words.** A `PluginGroup`
(`flutter3d_plugin_api`) holds plugins in install order, one per id, and
is adjusted without mutation: `set` replaces the member with a plugin's id
or appends it, `add` appends and refuses a duplicate, `without<T>()` and
`withoutId` remove. A member a later release drops is not an error to
`set` or remove, so an application that adjusts a group survives the group
changing. The pubspec speaks the same words under the same key: `without:`
drops a package, a library (`flutter3d_post/motion.dart`) or one class
(`…/style.dart#ToonLightingAddon`), `set:` constructs one class with the
arguments written, and `with:` adds a class no dependency marks. So
depending on `flutter3d_post` does not have to install all twenty-three
effects. A `without:` entry that matches nothing, or a `with:` the group
already holds, is a warning, since a misspelt exclusion would otherwise
leave the plugin in without a word; any other key is warned about too.
`flutter3d migrate` renames the pre-1.0 `exclude:` to `without:` and says
what to write for `include:`, which a group has no word for. Code adjusts
the generated group the same way (`installedPlugins.without<FogAddon>()`),
and `PluginManager.installGroup` installs one in its order.

**Built to grow.** The registries, the host and the loop context are `base`
classes, so a member added later arrives with a default. Kinds that may grow
are open value classes rather than enums ([§13.1](#131-the-published-enum-boundary)).
A manifest read from a document keeps the keys it does not know.

**A plugin is told what its simulation promises.** `PluginHost.profile` is
a `SimulationProfile`, an open final class with wire names and
capabilities: `deterministic` is bit-exact, `accurate` uses double
precision and adaptive steps. A host is `deterministic` unless it says
otherwise (`PluginManager(profile:)`). Code asks the capability
(`isBitExact`) rather than comparing against `deterministic`, so a profile
added later fits without touching the callers.

#### Genres and elements as plugins

**The four genres are plugins.** `PlatformerPlugin`, `ShooterPlugin`,
`RacingPlugin` and `StrategyPlugin` each have a manifest (the package's name
as id, the current plugin API, `touches: simulation`, no permissions) and an
`install` that:

- adds the genre's step as one system in `physics` (`platformer.step` and
  so on). The genre's own order stays inside it, the shooter's
  `ShooterPhases` among it, because every recorded run rests on that order;
- declares the genre's own events with their codecs, under names prefixed
  with the genre, and the events every genre shares (`actor.hurt`,
  `actor.died`, `sequence.signal`) when no genre before it has;
- adds its entity kinds to `EntityKinds`, the level format's filling of the
  `EntityKindRegistry` slot. The format's shared kinds are left to the
  application;
- points the attached simulation's events at the bus (`publishEvents`, the
  simulation's `publishTo`). A level swaps the simulation; the plugin stays,
  and the old run stops publishing.

A genre carries a `HeadlessGame` for the simulation's MCP server where it
can: the shooter's and the platformer's, and racing's, given a track spline.
Strategy has none, because a tool drives a game through a stick and asks
where one body stands, and a strategy has neither.

Genres combine. `combined_genres_test.dart` installs the platformer, racing
and strategy into one loop: their step systems, event names and kinds share
the engine's registries, and each switches off alone.

**An element is a hook over the world.** `ElementHook` in `flutter3d_elements`
reads and writes the world's fields (heat, water, wind, forces, through
`ElementFields`) in a step phase of its own, `elements.<id>`, between
`fields` and `rules`. Its arithmetic is `Portable`'s. It has its own view,
updated once a frame, and its own `save` and `restore` for the snapshot.
`installElement` puts one into a loop, and `ElementPlugin` makes one a
plugin under its author's package name, which files a bare hook id in
that namespace (`frost` in `acme_frost` steps in `acme_frost.frost`). `Elements`' own fire and water are two such hooks, and its update
makes the same calls in the same order it did. `ElementsSteps` keeps its
switches for fire, water and sound and gains one per element id, declared
in `ElementSwitches`, so a plugin element can be switched off like the
built-in ones while the world steps the same.

#### Render anchors and open render steps

**Every pass the engine draws has a named anchor before it and one after
it.** `RenderAnchor` lives in `flutter3d_plugin_api`, since it is only
names: fifty of them in frame order, from `beforeShadows` through
`afterCaptures`, `beforeOpaque`, `afterDecals`, `beforeTransparent`,
`afterScene`, around each post step, `beforeTonemap` and `afterTonemap`, to
`beforePresent`. Between `beforeX` and `afterX` stand the engine's passes for
`X`. Between `afterX` and the next `beforeY` nothing stands, so a node at
`afterX` runs before a node at `beforeY`. An anchor stays when its passes are
switched off or move into an addon. The scene pass draws the opaque half and
the sky in one render pass, so no node runs between those two. There is no
depth prepass to anchor around.

**One schedule for the engine and for plugins.** The frame graph's
registration order is its version chain: a node reads the versions the
nodes registered before it left. `Renderer._compileFrameGraph` therefore
builds a row of slots, each anchor followed by the engine passes that stand
after it. It places every node in a slot and registers the row left to right.
The engine's passes are entered as stages, each pass constrained after the
one before it. A plugin's nodes are entered at their anchors. In every slot
`orderByConstraints` sorts them, the same sort phases, systems and plugins
use. At one anchor the order is: the nodes registered in a `FramePhase`
(`overlay` is `afterScene`, `present` is `beforePresent`), as they were
added; then the application's nodes added through `RendererSteps`; then
each plugin's by install rank. `after`/`before` move nodes within that.
With nothing placed, this is exactly the order the method used to write by
hand. `flutter3d_cpu/test/render_anchors_test.dart` holds 244 frames to the
order recorded before the change: the passes that ran, the passes left out
in registration order, and every skip with its reason.

**`RendererSteps` fills the `RenderStepRegistry` slot.** The renderer owns
one (`Renderer.renderSteps`), and the engine hands it to the plugin host as
one of its registries (`EngineLoop(registries: [renderer.renderSteps])`). A
plugin asks for `host.registry<RendererSteps>()` and gets a view scoped to
itself. It has two calls:

- `addStep(RenderStep)` makes a step one of the renderer's;
- `addNode(node, at: anchor, step:, after:, before:)` places a pass.

A name of the engine's own passes is refused, and so is a name already used.
The registry is read at every compile, so what a plugin adds or withdraws at
a step boundary is in the next frame.

**`RenderStep` is open.** A plugin defines `const RenderStep(name, passes:,
needs:)` and gets what the thirty built-in steps get:

- `without` and `only` switch it, given the renderer's added steps as
  `also`;
- a step it needs takes it down. An added step is on only while its needs
  are, and `RenderStep.switchedOffIn` reports it as switched off when one of
  them was, whether or not the settings were told about it;
- `FrameResult.skipped` names it, and the passes it owns, with
  `PassSkip.switchedOff`.

A step with no setting of its own is switched by being in
`RenderSettings.stepsOff`, because a plugin cannot add a field to the
settings. A step that keeps a setting elsewhere gives `switchOff` and `isOn`.
A node added with a `step` is wrapped so it is inactive while the step is
off, and counts as the step's pass for the report.

**An addon can be the switch of a step the kernel draws.**
`RendererSteps.provide(step)` takes a built-in or added step as a plugin's
own. While the plugin is on, nothing changes. When its registrations are
cancelled the step is *withdrawn*: `render`, `planFrame` and `renderPost`
draw every frame `RenderSettings.without` the withdrawn steps (and what
needs them), and `FrameResult.skipped` reports them switched off. A step
nobody provides is drawn as its settings say, which is the 1.0 promise:
with no addon installed the renderer draws what it always drew, and with
the `standard` preset installed, too. While nothing is withdrawn the
settings object is passed through unchanged, so the frame is the same
object for object. `RenderStepAddon` is a view plugin that provides a list
of steps, and the six post-processing families of `flutter3d_post` are
twenty-two of them:

| Library of `flutter3d_post` | Steps it provides |
|---|---|
| `light.dart` | bloom, lens flare, auto exposure, local exposure, colour grade, lens distortion, vignette and grain |
| `shading.dart` | ambient occlusion, contact shadows |
| `reflections.dart` | reflections, planar reflections, reflection probes |
| `atmosphere.dart` | fog, volumetric fog, light shafts, and `sky`, a step of its own |
| `motion.dart` | depth of field, motion blur, temporal anti-aliasing |
| `style.dart` | high contrast, viewport shading, and `outlines`, a step of its own |

The kernel keeps shadows, caustics, the irradiance update, render textures,
decals, the hi-z occlusion, tone mapping, the spatial upscale, edge
smoothing and sharpening, all of which have no provider. The passes of the
provided steps are still drawn by the renderer at their anchors.
`tasks/1.0-addons.md` says, pass by pass, why each one has not moved yet
and what has to be public first.

**An addon owns its settings through a typed slot.** A `SettingsSlot<T>`
is a stable id, the defaults and an optional JSON codec.
`RenderSettings.extension(slot)` reads it and `withExtension(slot, value)`
writes it; the values of slots that are not fields live in
`RenderSettings.extensions`, which `copyWith` keeps, compares by value and
writes by id, keeping as written an id no installed addon knows. A
third-party addon defines its settings class and slot in its own package,
lists the slot in `RenderStepAddon.settings` so `RendererSteps.settings`
names it, and reads it from its steps: the kernel does not change. The
built-in types are slots too (`SettingsSlot.bloom` and sixteen more), read
and written through their fields, and still defined in `flutter3d_core`,
because the passes read them as fields and a field typed by an addon's
class would make the kernel depend on its addon. The key is an id rather
than a `Type`, since a runtime type is minified on the web and a level's
`renderSettings` section is read by other builds.

**A lighting model is registered like a step.** `LightingModels` is the
open registry a material's shader name is resolved against: the built-in
models and every model a plugin registered. It is one table for the
process, not one per engine, because a material file is read before any
renderer exists; registrations are counted, and a built-in name can only be
registered as the built-in model. `LightingModelAddon` registers its models
through `RendererSteps.addLightingModel` and hands the renderer their stages
through `RendererSteps.addMaterials`, a bundle compiled from a `.f3dmat`
with `light` and composite hooks or prebuilt per backend.
`flutter3d_post`'s `ToonLightingAddon` (in `style.dart`) is the first: `toonLighting`
is the same constant as `LightingModel.toon`, which stays in `builtIn` for
1.x because the `Toon` stages are still compiled into the engine bundles.

**The game parts are addons too, and most of them are libraries** — of
`flutter3d_game_kit` and `flutter3d_game_ui`, one each. Photo mode, capture, the screens, HUD pieces, touch controls, the ghost, the world
past the simulated part, the ragdoll, wrecks, seeded levels and party
sessions are widgets and classes a game composes. Three are also view
plugins on the bus's frame channel: `ReactionsPlugin` (reactions),
`SoundtrackPlugin` (the cue sheet) and `SpokenEvents` (access, events said
to a screen reader). None of the three carries a `flutter3d_plugins:`
marker, because each needs the game's own table and discovery builds a
plugin with no arguments. A resimulated event is not reacted to, played or
said twice. The demos keep what is theirs in thin adapters: which event
shows what, the cue lists, the genre's actions on the touch layout.

#### The other slots: a plugin brings everything

**Every slot is filled like the render one.** A type in the package that
knows what is registered extends the slot: a root the application uses, and
a view per plugin that shares its store, tracks each registration with the
plugin's scope and orders by install rank. Nothing in
`flutter3d_plugin_api` had to change for it; the slots only name who fills
them.

- **Decoders.** `ModelDecoders` (`flutter3d_core` formats) takes model
  decoders and asset-source schemes; `Decoders` (`flutter3d`) extends it with
  material decoders. Decoders still travel on the request, for the isolate
  reason in §12.2: `withDecoders(request)` appends the registered ones after
  the request's own, so a per-request list keeps working and keeps
  precedence. `AssetSources` maps a `scheme:` prefix to a factory, which is
  how a path in a level reaches an archive or a cache a plugin brings
  (`loadModelByPath(path, decoders:)`); any other path goes to the caller's
  fallback as before.
- **Entity kinds.** `EntityKinds` (`flutter3d_sim`); its `registry()` is the
  `EntityRegistry` a level is validated and spawned against, and two owners
  of one type name are refused by name.
- **Behaviour trees.** `BehaviorKindsRegistry` (`flutter3d_sim`, no slot
  needed) adds leaves, considerations and now composites. A composite is a
  `BehaviorComposite` that keeps no state; it ticks its children through
  `BehaviorChildren` and remembers through its node's memory on the board,
  so it is in every snapshot. The six built-in composites are unchanged and
  their names cannot be taken.
- **The editor.** `EditorPieces` (`flutter3d_editor_core`) takes commands,
  components and palette entries. Commands: `DocumentCommand` is sealed over
  two families, the built-in `EditorCommand` (still sealed, so its switches
  stay exhaustive) and `PluginCommand`, which a plugin extends and reads back
  through a `CommandReader` by name; `EditorHistory.run` takes either, so a
  plugin's command is one step of undo like any other. Components: an
  `EditorComponent` is a section of the inspector keyed by its kind, with the
  fields it knows and their defaults, for a piece and optionally some entity
  types. The editor's own sections are `builtInComponents` and go through
  the same `inspectorSections`; a plugin's sit before the last, catch-all
  section. Palette: a `PaletteEntry` offers an entity type whether or not the
  level has one, and what it places starts with the entry's properties.
- **MCP tools.** `McpTools` (`flutter3d_plugin_api`'s light `tools.dart`,
  re-exported by `flutter3d_mcp`'s `kit.dart`, so a plugin that brings tools
  depends on no server) publishes a plugin's tool
  as `<namespace>.<tool>`, the plugin's id up to its first dot. Every
  `ToolTableServer` takes it as
  `projectTools` and registers those tools after its own, behind the same
  brake and argument check, keeping them in step as plugins are switched
  (the client is told the list changed). A plugin tool that would shadow a
  server's own tool or alias is not offered. `ProjectMcpServer` is the one
  project server for a project that runs no other. The existing servers'
  snapshots are built without project tools and do not move; a plugin's
  tools are snapshotted and versioned by the package that brings them.

**Two extension points are not registries**, because they do not live in an
engine instance:

- **Build steps.** A `BuildStep` (`flutter3d_build`) names its inputs and
  outputs for the hook and places itself with `after`/`before` among the
  built-in `models`, `materials` and `plugins`, which run through the same
  scheduler. A plugin package exports its steps and the application's hook
  names them: `build(args, buildAssetsWith([WindBaker()]))`. `buildAssets`
  is `buildAssetsWith(const [])` and builds exactly what it did.
- **Forces and joints.** `NativeForceFields` on a physics world runs each
  `NativeForceField` once per step, before the core steps, in the order they
  were added: it reads bodies and adds forces and torques, in `Portable`
  math, with no clock but the step count, and saves its state with the
  world's (`NativeDynamics` writes a `fields` key only when a field exists,
  so saves without one are byte for byte what they were). `NativeSpring` is
  the built-in example, a damped spring that can break. `NativeJointType`
  stays closed in C: a joint of a game's own is a force field here, and a
  heavy law goes to Wasm.

#### Plugins loaded at run time

**Three kinds of plugin are read while the game runs**, in
`flutter3d_plugin_runtime`. Each is a `Flutter3dPlugin` with a manifest,
installed through the same host, switched at a step boundary and journalled
like a compiled one.

- **Data plugins.** A `.f3dplugin` document (`DataPluginDocument`, JSON,
  `"format": "f3d.plugin"`, version 4, with a fixture at each version)
  declares loop phases (added as `<id>.<name>`, and an `after`, `before` or
  system `phase` naming one of the document's own resolved the same way),
  events (`<id>.<name>`, published as
  `PluginDataEvent`), Wasm systems and expression systems
  (`ExpressionSystemSpec`), and carries sections the packages that own them
  read through the plugin API's `DataSectionRegistry`: entity kinds
  (`flutter3d_sim`'s `entityKindsSection` and `DataEntityKind`: required
  properties and an optional trigger or solid box — a genre's rules in the
  one form they already are data), materials in the material language and
  render steps (`flutter3d_core`'s `renderDataSections`), effects
  (`flutter3d_particles`) and physical materials (`flutter3d_matter`). The
  runtime itself depends on the plugin API alone, so a server that replays
  a run with a data plugin in it resolves without the render core, the
  simulation, the shaders, the physics or the hardware. A section no
  registered reader takes is kept as written and named in
  `DataPlugin.notes`. Version 3 has `expressions` in place of version 2's
  `scripts`; a version-2 `scripts` entry is read as an expression system
  with its `source` kept. `DataPluginLoader` reads the document and every
  file it names before anything is installed, so `install` stays
  synchronous.
- **Wasm modules.** Step systems under Wasm plugin ABI 1 (`wasmPluginAbi`),
  numbered apart from the plugin API. The exports are `f3d_abi` and
  `f3d_step(step, dt)`. The imports are four, all from `f3d`: `field_len`,
  `field_get`, `field_set` and `publish`. Fields and events are named by
  index in the module's declaration, and nothing else is reachable, I/O
  included. Values are `i32` only: a float's last bit and a 64-bit integer's
  exactness both differ between the VM, a browser and a server, so a module
  using either is refused when it is read, and the world's numbers cross as
  Q16.16 (`Fixed16`), converted exactly everywhere. Fuel is counted in
  instructions, so a module that runs out traps at the same instruction in
  every replay. A trap latches the system off and publishes `WasmTrapped`,
  and the latch is part of the saved state.
- **Expression systems.** A step system written in the expression language
  (`expressions` in the document, a source file or the text in place), held
  to a Wasm module's rules: named `<plugin id>.<system>` in a step phase,
  the world reached only through the fields it declares it reads and
  writes, only its plugin's declared events published. This build reads
  them and refuses to install a plugin that brings one until the evaluator
  is wired in. Interpreted Dart (`ScriptRuntime`, `ScriptProgram`,
  `ScriptContext`) was the seam before 1.0 and is removed.

**Which Wasm runtime, and why an interpreter.** A pure Dart interpreter of
the integer half of WebAssembly turned out small: about 1,500 lines with its
decoder and validator, which resolves every branch to a jump when the module
is read. It runs on every platform, the browser included, and it is the
runtime replays are held to, because it meters fuel and call depth and gives
one answer everywhere. The browser's own WebAssembly
(`browserWasmRuntime()`, through `dart:js_interop`) is offered on the web.
It refuses the same modules and holds the memory limit through the maximum
a module must declare, but it cannot count fuel, so a module that loops for
ever hangs the page.

**Why no Dart interpreter ships.** `dart_eval` (0.8.5, BSD-3-Clause,
maintained) was the candidate. Its compiler depends on `analyzer ^8`, and
this workspace resolves one lock file around analyzer 13, which `tool/api`
reads the API with, so it cannot be added without splitting the workspace.
It would also ship a compiler and the analyzer behind it to every player, to
run what a build could have compiled. No runtime ever shipped, so the seam
was removed rather than frozen into 1.0: what a script was for, a
deterministic rule over declared world fields, is what an expression says.

**Permissions are enforced where access is handed out** (decision 6).
`PluginGrants` is what the application allows. A permission a run-time
plugin declares and is not granted refuses the plugin before any file is
read. The loader classifies every path a document names: inside the plugin's
directory it is read from its `PluginSource` with no permission; a URL needs
`network` and the application's `fetch`; an absolute path, a `file:` URL or
a climb out with `..` needs `files` and the application's `readFile`. A Wasm
module has no import that reaches either door and a script is handed none,
so the loader is all the reach a data plugin has.

**Shaders compiled at run time, where the backend compiles at run time**
(decisions 4 and 15). `RuntimeShaders` is a registry the application hands
the engine with the device's `loadShaders` and the renderer's
`addMaterials`:

| Backend | A material in the material language | A raw full-screen stage |
|---|---|---|
| CPU | its source, evaluated by the software device | off |
| WebGL2 | GLSL ES 3.00, translated against the engine's headers | GLSL ES 3.00 |
| WebGPU | off: WGSL is made by glslang and naga in the build | off |
| Impeller | off: `impellerc` compiles ahead of time | off |

Off is a switch, not an error: the reason is in `RuntimeShaders.statuses`, a
step that is off is reported in `FrameResult.skipped`, and the rest of the
plugin installs. A render step written in the material language waits for
its full-screen stages.

#### Tools for plugin authors

- **`flutter3d_lints`**, an analysis server plugin with four rules for code a
  step runs: `step_reads_no_clock`, `step_takes_seeded_random`,
  `step_uses_portable_math` and `step_prefixes_dart_math`. They mirror the
  structure scan's two determinism rules, resolved rather than read as text,
  and a test holds the two lists of functions together. This repository is
  held by the scan, which runs before `pub get`; a third party enables the
  plugin in `analysis_options.yaml`. Two more rules in the same plugin,
  `flutter3d_migrate` and `flutter3d_migrate_by_hand`, carry the migration
  table: the first with a quick fix, the second with the guide's sentence.
- **The double-step check** in `EngineLoop`, in a debug build only. It names
  the plugin whose system made two runs of one step differ ([§9.3](#93-determinism)).
- **The structure scans cover `apps/`.** A demo is where a step is written
  first. The tools and the showcase are excused by name, a demo file that
  only draws says so with its reason, and the files the scan found inside a
  step are listed in `tasks/0.9-plugins.md` to move onto `Portable`.
- **Conformance and a badge.** `package:flutter3d_conformance/plugins.dart`
  runs 9 checks. *Manifest*: the id, the API version, the permissions,
  the budget, and a round trip through JSON. *Switch*: off at a step
  boundary returns the loop and the bus to what they were without it, and
  on brings it back. *Names*: every system, phase, event, field and
  subsystem the plugin adds is in its namespace. *Determinism*: every step
  run twice from one state, and two fresh runs compared step by step.
  *Backends*: on each declared backend, and off with a reason on one it does
  not declare. *Budget*: step time and events per step under what
  `extra['budget']` declares. *Materials*: the physical materials it
  declares, under its id, with sources and SI values in range, gone again
  when it is switched off. *Render*: whether it places nodes in the frame,
  and if it does, the render checks join its badge. *Lifecycle*: thirty
  frames and a switch off and on with no fault naming it, since a
  quarantined system or node stops no loop. The number is
  `pluginChecks` in `plugin_checks.dart`, and a structure rule holds this
  sentence to it. A plugin earns the
  badge when every check passes on every declared backend, with a world
  given to determinism and a budget declared and kept.
- **A template.** `dart run flutter3d_build:create plugin --kind <kind>
  --name <name>`, with one of ten plugin kinds (`render-step`, `effect`,
  `genre`, `element`, `tool`, `material`, `compute`, `codec`, `editor`,
  `data`) or `backend`, writes a package with its plugin class, the
  `flutter3d_plugins:` marker discovery reads, the `flutter3d-plugin`
  topic, a budget, a unit test and a conformance test, and the lints
  plugin: the import rules for every kind, the determinism rules for the
  three that step (`genre`, `element`, `data`).
- **Tools for an agent.** `dart run flutter3d_build:plugin_mcp` starts the
  plugin author's MCP server: `plugin.create`, `plugin.conformance` (which
  runs the plugin's conformance test and reads it check by check) and
  `plugin.report` (the marker, each check, and whether it earns the badge).
  The skill `flutter3d-build-authoring-a-plugin` ships in `flutter3d_build`.
- **The catalogue.** The site's plugin page lists packages on pub.dev with
  the `flutter3d-plugin` topic, read at build time from a committed cache
  (`site/content/reference/plugins.json`) that `npm run plugins` refreshes and
  `--offline` rebuilds from the tree alone. The engine's own genres and
  addons are listed beside them.

### 12.2 The boundaries before plugins

Three boundaries let an application add what the engine does not ship, without
editing it. They are deliberately different shapes, because what they carry
differs. Each becomes a typed registry on the plugin host as it is opened.

**`ModelDecoder` — reading geometry.** Asynchronous, and it must be sendable: a
model is decoded on a background isolate, and the decoder list travels *on the
request* because statics are not shared between isolates. A registry filled at
startup would be empty in the isolate that does the reading — it would pass a test
that decoded on the main isolate and fail in the application.

**`MaterialDecoder` — reading looks.** Synchronous. A material is a few hundred
bytes of text, there is nothing to move off the frame, and there is no reason to
inherit the sendable constraint.

Both lists are consulted **before** the built-in readers, so an application can
replace a format the engine ships as well as add one it does not.

**`addSystem` — behaviour.** A game adds a rule to the step that the genre
package never heard of, as a system of the engine's loop: each genre's
simulation takes `addSystem(name, phase, system, {settings})`, a `SystemSettings` of `after`, `before`, `reads` and `writes`, with the
loop's `LoopPhase`, `LoopSystem` and `Registration`, and hands the system a
`LoopContext`, the loop's own with the genre's phase when the plugin steps the
run, or one of the run's own when it is stepped by hand. One registry, one
context and one ordering rule serve the engine's systems, a plugin's and a
game's. A genre's moments are `LoopPhase.step` constants named for it
(`ShooterPhases.afterWeapons` is `shooter.afterWeapons`), with a `begin` and an
`end` of each genre's own, because "after the weapons fired" is a sentence
about one genre and an enum would mean editing the shared package the day a
genre wanted its own phase. Until 1.0.0-rc.1 this was a second registry,
`StepSystems` with `StepPhase` and `StepContext`; it is gone.

Phases are **announced by the genre rather than imposed by the registry**, for the
reason `WorldStep` gives, and they are announced unconditionally — a phase that
exists only on levels that happen to have doors is a phase nobody can rely on. A
phase the genre does not announce, or a system name used twice, is refused.

Order within a phase is part of the contract: a system runs inside the step, so two
runs of one tape must call the same systems in the same order, or determinism is
gone. Systems run in registration order, moved only by named `after` and `before`
constraints — the rule `EngineLoop` orders its own systems by, through the same
`orderByConstraints` — and never by whatever a hash map returns.

Beyond the three: `ModelWriter` is the write side of `ModelDecoder` (§8.6);
`HeadlessGame` is what a tool that plays a level blind asks of a genre — start a
run, step it, read it back, the buttons an agent may hold — so the simulation's
MCP server and its playtests name no genre and a host hands one in;
`SimulationBakeRequest` is what the modeller needs of a solver it bakes into a
cache, so a new one is a class rather than a branch; `PassContributor` extends a render pass,
`LightingModel` is open to an application that builds its own shader bundle —
shipped as an asset or loaded from bytes through `GraphicsDevice.loadShaders`,
and refreshed in place while the application runs — and `EntityKind` catalogues
are injected rather than fixed, so a level format validates against whatever
entities a game defines. 0.8.0 adds two smaller ones: a `PassContributor` can
draw into the reactive mask through `encodeReactive` and is handed the lights a
mesh of its bounds would get, and `DeviceClassMemory` keeps the chosen device
class wherever the application keeps its settings, since the engine names no
storage.

---

## 13. How correctness is held

| | |
|---|---|
| Style | `dart format` |
| Analysis | `flutter analyze` clean across the workspace, no warnings |
| Unit tests | **17794 tests** across 66 packages and 17 applications |
| Structure rules | 182, `dart run tool/structure.dart`, the first CI step |
| CI | GitHub Actions over `tool/ci.sh`, on `ubuntu-latest`, with no graphics card |

### 13.1 The published-enum boundary

**An enum in a published package is a promise the value list is finished.**
Every `switch` anybody outside this repository writes against it is
exhaustive, so adding a value later breaks every one of them — the same
breaking change as removing a method, spelled as an addition. `qa-06`'s own
policy, enforced by `tool/structure.dart`'s "an enum in a published package is
machinery or is not an enum" rule: a top-level `enum` in a package's `lib/`
either has a one-sentence reason in `tool/structure/repository.dart`'s own
`boundaryEnumExempt` table, or it is refused.

**The alternative is `LightingModel`'s own shape** — a `final class` with
`static const` instances — or a `sealed`/`abstract base class` hierarchy,
neither of which the scan can find at all: closed by something other than an
enum's own fixed value list is not the promise this rule is about, and a
skeleton of either shape proves the rule quiet rather than merely absent of
complaint (`tool/structure/detectors.dart`'s own `proveDetectorsWork`, run
before every scan, carries that proof as a fixture rather than a claim).

*Machinery* is what stays an enum: a closed set that belongs to this
repository, not to whatever a caller builds on top of it. A few of the
current exemptions, out of the full table in `tool/structure/repository.dart`:

| Enum | Package | Why it stays closed |
|---|---|---|
| `WindingOrder` | `flutter3d_hardware` | clockwise or counter-clockwise: the two orientations a triangle has |
| `FramebufferOrigin` | `flutter3d_hardware` | whether row zero is the top or the bottom: the sign of the y axis |
| `TextureChannel` | `flutter3d_model_core` | r, g, b and a: the four channels of an RGBA colour |
| `GltfPrimitiveMode` | `flutter3d_core` | glTF 2.0's seven primitive modes, numbered by the format; a file naming an eighth is not glTF 2.0 |

A tier, a kind or a level is not on that list however small it is today.
`ElementLevel`, `TransformPivot`, `ProfileTarget` and the severity of an
`Issue` (`flutter3d_foundation`'s `Severity`, which was `flutter3d_mesh`'s
`IssueSeverity`) were enums here once and are classes with constants now; the first three
are recorded in the same file's `openedSets`.

A value a caller *does* need to extend — a game's own weapon, a level's own
material parameter — is the case `doc/boundary-0.5.0.md` worked through for
0.5.0's own release: an open value class, not a closed enum, every time the
set belongs to whoever builds on the package rather than to the package
itself.

**Golden render tests.** 130 scenes against **four complete independent
reference sets** — Impeller, the software rasteriser, WebGL2 and WebGPU — each
held to zero differing pixels against its own set, with a per-channel tolerance
of 8.
Each backend records its own because a shared set would need one tolerance doing
two jobs: "did this backend change" and "do two backends still agree" are
different questions, and a tolerance wide enough for the second stops watching
the first.

**The fourth set spent a while as a number rather than a set, and the difference
mattered.** While WebGPU had 42 of the 43 scenes recorded, this paragraph said so
with a count instead of calling it a set, because a partial set cannot say a
picture regressed — it can only say some pictures exist. The stragglers were held
back one at a time, each for a reason worth keeping: the pair built around the
cube atlas, where the backend drew one of two row assignments and a reference
would have been one toss of that coin; `probe-car`, where the mirrored ball came
back black because render-to-mip was refused; and `loaded-shader`, where the
packers wrote no WGSL for a bundle to carry. All of them are recorded now.

`flutter3d_webgl`'s browser stand is what records it: `tool/golden_web.sh` takes
`--backend=webgpu`, writes into `flutter3d_webgpu/test/goldens`, and serves the
whole suite from **one** build for either browser backend, because the scene and
the backend are both query parameters on the page rather than defines on the
compile. That is the whole saving of the stand — a define per backend would have
spent it on a single word — and `--no-build` is what makes recording a second
backend cheap rather than a repeat of the first.

The agreeing is then measured with no device at all, over the committed sets:
`flutter3d_cpu/test/cross_backend_test.dart` for the software backend and
`flutter3d_webgl/test/cross_backend_test.dart` for the browser one. Those run in
CI; recording needs the hardware, and for the browser set that means
`flutter3d_webgl/tool/golden_web.sh`, which builds the example for the web,
serves it, and drives Chrome once per scene — a page cannot open a file or write
one, so it fetches its reference over HTTP and posts back what it drew.

**The browser set is recorded when a branch lands, not beside it**, because
that script holds one fixed port for the whole of its run and two of them
cannot share a machine. So a branch that adds a scene commits the Impeller and
software references and names the missing third in `_provisional` in
`flutter3d_webgl/test/cross_backend_test.dart`: the comparison is skipped with
that reason printed rather than quietly absent, and the moment the PNG appears
the check fails until the name comes out and the provisional budget is replaced
by the measurement. The set is empty today, which is its ordinary state; five
scenes passed through it at the merge that recorded this set.

**What the third set found on the day it was recorded.** Six scenes disagreed by
whole percents rather than by a silhouette's worth, and one of the six turned out
to be a shader that drew nothing at all: `lighting-unlit` came back as an empty
frame, because the translated stage declared a `PointShadow` uniform block the
engine correctly never binds, and WebGL2 discards every draw with an active block
that has no buffer under it. The declaration is guarded at the header now and the
scene sits at 0.13% with the rest.

A second was the same kind of thing. `particles-mesh` was 19%, and the mesh
particles were never the problem: the checkerboard cube behind them came back a
flat average of itself, because the engine's only instanced draw left a vertex
attribute divisor set and the next frame's mesh read one texture coordinate for
a whole quad. Divisors are put back when a draw ends now, rather than when a
caller remembers to ask.

**None remain.** The last four went together in two fixes, and both are worth
carrying to a fourth backend because neither was visible as a wrong picture in
the thing being tested.

`bloom-sphere` at 7% and `debug-overlay` at 2.5% were one bug: the full-screen
triangle pairs clip positions with texture coordinates directly, so on a backend
whose row zero is at the bottom every full-screen pass turns its input over. One
pass that reads the frame and writes the frame survives that; the bloom chain is
a threshold, a ladder down and a ladder back — an odd number of passes however it
is configured — so the glow was composited mirrored about the middle of the
frame, which is exactly where every scene in the golden set keeps its subject.

`view-model-point-shadow`, `cube-shadow-mover` and `cube-shadow-lit` were the
point-shadow lookup, and the instrument was the problem. The cube atlas is stored
bottom-up on this backend, so a light in slot zero is drawn into the row the
shader would call three and the picture inside that tile is upside down as well;
turning the whole atlas over in the lookup fixes the row and the tile together.
Read that beside the three scenes that were **exactly zero** throughout —
`cube-shadow`, `cube-shadow-many` and `cube-shadow-crowded` composite the atlas
rather than light with it, a composite is a full-screen pass, and a full-screen
pass turned its input over. The view built to check the atlas cancelled the very
error it was pointed at and agreed with Impeller to the pixel for six sessions.

What holds it now is `flutter3d_webgl/test/cross_backend_test.dart`: a budget per
scene, all forty-three of them between 0.01% and 0.70%, measured rather than
rounded — a budget far above what was observed has stopped watching. A scene
this backend has yet to record carries a provisional ceiling instead, and says
so; there are none today.

**Every new test is written by breaking what it covers**, and the mutation is named
in the test's comment. This is not a ritual: the rule regularly finds tests that
cannot fail — one reading a single pixel, one that never built the pipeline it
claimed to check, one asserting a neighbouring class's guarantee. Two Dart-specific
traps recur and are worth naming: two `const` expressions are canonicalised into
one object, so value equality cannot be checked with them, and a harness that
releases a button every step never tests what holding it does.

**Documents are compared against the tree.** The test count, the structure-rule
count and the publishing order each have a scan, because a number in prose is a
number nobody recounts — the test count said "1230 tests in 12 packages" when there
were nearly three thousand. What a scan catches is not a wrong number but a
document quietly describing the repository of a year ago.

**A frame can be kept as a file and drawn again anywhere.**
`package:flutter3d_hardware/trace.dart` holds `RecordingDevice`, which wraps any
`GraphicsDevice`, passes every call through and keeps it as a `TraceEvent`,
with resources named by the order they were created in and every payload
copied. `Trace` writes and reads `.f3dtrace`, a JSON header of events and one
blob, and `replayTrace` issues a trace against another device and collects what
it reads back. Every parity fixture recorded on the software rasteriser,
written, read back and replayed on a fresh one draws the same bytes.
`TraceEvent` is a hierarchy of its own beside `Recorded`, which tests assert
against and which is lossy on purpose (a vertex binding records a count, not the
buffer), so it cannot be replayed. It is a separate library because an
application draws without it, and a recording costs a copy of every upload and
uniform block for as long as the events are kept. A recording of the first frames of the macOS pacing run showed they linked
almost nothing and spent their time capturing reflection probes, which is what
`Renderer.warmUp` now does before play.

**Programs nobody wrote are drawn against rewrites of themselves.**
`generateFuzzProgram` turns a seed into a program of draws over the probe stages
every bundle ships, with viewports, scissors, blending and depth chosen at
random. The oracle is the program against itself: each `FuzzTransform`
(`SplitDraw`, `SwapDisjointDraws`, `FoldPowerOfTwo`) rewrites it into one that
must draw the same bytes, exactly in IEEE 754, and `shrinkFinding` cuts a
difference down to the draws that still show it. `FuzzRandom` is Park and
Miller's generator, whose products stay below 2^53, so a seed is the same
program on the VM and in a browser. Two hundred seeds run on the software
rasteriser, and fifty on each of WebGL2 and WebGPU in Chrome, compared against
it by `fuzzDifference` and held to 2% of pixels. The first browser run put four
of the fifty 16 to 26% apart, and both causes were in the software rasteriser,
the reference: it clipped a triangle to the scissor where there was one and to
the viewport only where there was not, and blending read back a negative value
where a GPU would have stored nought. Neither showed in the engine's own
frames, whose passes set viewport and scissor to one rectangle and never blend
subtractively.

**Some frames are meant to differ a little everywhere.** `flutter3d_testing`
carries LDR-FLIP, ported line for line from the reference C++ and held to the
error maps that implementation publishes, and `expectMatchesGolden(flipBudget:)`
replaces the share of differing pixels with the mean FLIP error. A lower render
scale moves nearly every pixel a little and looks almost the same, and a count
of moved pixels cannot say how much worse such a frame looks; the quality
tables of [§4.11](#411-budgets-tables-and-device-classes) are ranked by it for
the same reason.

**Generated files are diffed.** Anything produced by a tool is regenerated in CI
and compared with `git diff --exit-code`, and the shader bundle — which is
gitignored — is checked by freshness against its sources instead.

**`flutter3d_testing`** renders a scene through the software backend and compares
it against a reference image, so a game built on the engine gets pixel regression
tests on a machine with no display. Its tolerance defaults to zero: the same scene
drawn twice is the same bytes twice, and a test that allows a few pixels of drift
is a test that has stopped watching.

**What CI does not run:** the Impeller half of the golden set, which needs a
device and runs from `tool/golden.sh` on a machine with a GPU; and most of the
performance budgets. One is run: a macOS job plays a recorded run through
`tool/pacing.sh` and fails on any frame over 50 ms
([§14](#14-performance-characteristics)). The same command on a phone is a
step somebody takes by hand before a release.

---

## 14. Performance characteristics

Compiled through `dart compile exe` — the same AOT pipeline a release build uses.
Frame budget: 16.6 ms at 60 Hz, 8.3 ms at 120 Hz.

The per-frame rows were re-measured on **2026-09-04, Dart 3.13.0 AOT, Apple M3
Pro, macOS 27**, three runs with a spread under 5%, from
`tool/bench/bench_frame_math.dart`. That suite has its own `main` because the
aggregate `tool/bench/bench.dart` no longer AOT-compiles: it pulls in the
geometry and asset benchmarks, those reach `MeshGeometry` and through it the
hardware layer, and `GraphicsDevice` names a Flutter type — so the whole binary
fails on `FilterQuality isn't a type` and takes the numbers down with it. The
loading and navigation rows are from the last run that did compile, and are
marked as such: a measurement nobody can re-run is a measurement nobody can
contradict, which is the argument for splitting the suite rather than for
trusting the rows.

| Operation | Time | Per unit |
|---|---|---|
| OBJ teapot, full load with smooth normals | 5.39 ms † | 2387 ns/triangle |
| GLB `BoxTextured`, full load | 14.8 µs † | — |
| `SphereShape.build`, 33k vertices | 888 µs † | 26.8 ns/vertex |
| `MeshData.transformed` | 545 µs † | 16.4 ns/vertex |
| Frustum cull, 50k bounding spheres | 0.69 ms | 13.8 ns/object |
| Sort 50k draws, closure comparator | 11.2 ms | 224 ns |
| Sort 50k draws, `sortPackedKeys` | 1.00 ms | 20.1 ns |
| Sort 40 draws (what a plain scene reaches) | 2.7 µs | — |
| Compose 50k world matrices | 0.73 ms | 14.6 ns/node |
| Navigation wave on a cell change | 0.65 ms † | on `crypt.json` |
| Navigation mesh bake at load | 73 ms † | 55×96 cells |

† From the aggregate suite, before it stopped compiling ahead of time. Not
re-measured on the date above.

Two of these numbers are the reason parts of the architecture look the way they do.

**Sorting 50k draws takes 11.2 ms with a closure comparator** — two thirds of a
frame — and looks like the ideal candidate for native code. A radix sort **in the
same Dart** brings it to 1.00 ms. The problem was asymptotics and data layout, not
the language, and a naive comparison sort in C would be slower than a radix sort in
Dart. Packing the payload into the key and handing the result to `Int64List.sort`
gets 10.4 ms, which is the measurement that settles which half of the change did
the work: it was the algorithm, not the boxing.

**A binary format is 360× faster than text**, which no parser rewrite closes. That
is why `.f3d` exists.

Everything else already fits: 13.8 ns per culled object and 14.6 ns per node are
numbers Dart AOT handles fine, because `Float32List` and `Int64List` compile to
plain memory access with no boxing. A realistic gain from rewriting such loops in C
is 2–4× through SIMD, not an order of magnitude — so **none of these loops was
moved to native code**. The native code the project does link through FFI is a
library or a core of its own: the physics core in C (`flutter3d_physics_native`, which
also runs as WebAssembly in the browser), wgpu-native for compute and for
drawing on Direct3D 12 and Vulkan (`flutter3d_wgpu`), SoLoud for audio
(`flutter_soloud`), Rapier (`flutter3d_physics_rapier`) and GLFW for a window
without Flutter (`flutter3d_window`). Native code also
costs a signed dylib per platform, a build per Android ABI, two debugging
toolchains, and `SIGSEGV`s with no Dart stack; and it does not cure jank, since a
native call from the UI isolate blocks it exactly as Dart does.

**A rolling reflection probe costs the racing frame two milliseconds of build on
Impeller and one in Chrome.** Measured with `FrameTimingLog`
(`--dart-define=FLUTTER3D_TIMINGS=true`, profile builds) on the player's car —
one sixty-four-pixel face a frame and the chain refiltered — against the same
frame with the probe switched off (`FLUTTER3D_PLAYER_PROBE=false`), over the
same span of race time: on macOS (Apple M3 Pro, Metal) the build half goes from
4.7 to 7.0 ms and the raster half stays at 0.2; in Chrome (WebAssembly,
960×540) from 16.2 to 17.2 ms in both halves. The cost is the walk, not the
pixels: a face is every mesh in the scene encoded again from another point, and
thirty filter passes into a cube no wider than sixty-four are the small part. A
kept probe pays it once.

**Frame pacing is measured frame by frame, and a spike fails the run.**
`tool/pacing.sh` plays a recorded run through the renderer, a simulation step
and a draw a frame, and times each frame from the step to the GPU finishing it
(`replayPacing` in `flutter3d_testing`), with the CPU and GPU halves serialised,
which errs long and pins each spike to the frame that caused it. It writes the
median, the 99th percentile, the worst frame and every frame over 50 ms, three
sixty-hertz budgets, into `doc/pacing/<label>.md`. A frame rate would hide the
one stop a player notices. The committed macOS report, taken on 2026-09-25 at
`9c3a1ab3` with a profile build at 1280×720 through Impeller, plays the shooter
sample three times: 660 frames, a median of 8.26 ms, a 99th percentile of
12.25 ms, the worst 12.49 ms, none over 50. The run before `Renderer.warmUp`
learnt to capture every probe and fill the target pool had the first three
frames of play at 104 to 127 ms. The host was far busier then (a load average of
19.74 at the start against 5.86), which is most of why the median also fell from
25.83 ms; the first frames are what the change was about. No phone report is
committed yet.

---

## 15. Limits

What the architecture does not provide, and why.

**No runtime shader compilation**, and therefore no material graph in the running
game. A designer-facing graph is possible in an editor that generates permutations
into a bundle.

**No compute on Impeller or WebGL2**, and therefore no GPU particles, GPU
skinning, GPU culling or indirect draw anywhere. The contract has compute and
two backends run it ([§7.6](#76-compute)); a frame that has to draw the same on
all four cannot lean on it until flutter_gpu offers compute pipelines.

**No buffer readback on flutter_gpu.** SDK 3.47 has `copyTextureToBuffer`, and
no way for Dart to read the `DeviceBuffer` it fills — `overwrite` and `flush` go
one way. So `GraphicsDevice.readback` copies texture to texture into a pooled
staging texture on that backend and takes the bytes off it through the one route
there is, `asImage().toByteData()`, once `submit`'s completion callback says the
copy ran. It keeps both halves of the contract and costs a staging texture per
readback in flight; a `DeviceBuffer` that could be read would make it a copy
and a `Uint8List`.

**No compressed texture in an asset this engine ships**, so every texture in
the three games still costs its uncompressed size — but one that arrives is
read and, where the device samples it, uploaded as it is.
`texture_upload.dart` sniffs KTX2 before `dart:ui` ever sees the bytes.
Basis Universal/ETC1S transcodes to plain RGBA8 on an isolate, mip chain and
alpha slice included (`flutter3d_samples/assets/ktx2/`, three files held
level by level against the encoder's own unpack); a file carrying its own
BC, ETC2 or ASTC blocks goes to the device as those blocks after
`GraphicsDevice.textureFormatSupport` has said yes — flutter_gpu's
per-family capability on Impeller, the context's extensions on WebGL2, a
constant no on the software rasteriser, which samples raw texels and always
will. A no is a texture left out with a sentence in the model's warnings or
the level's issues, never a guess. A conformance check draws one hand-built
BC1 and one ETC2 block on every backend that claims the family and reads
the colour back, which is the first time an Impeller compressed upload was
drawn rather than only allocated. Still refused by name: UASTC, Zstandard
and ZLIB supercompression, arrays, cube maps, 3D textures. The engine's own
pipeline makes what it reads: `dart run flutter3d_build:convert --textures`
writes BC1, BC3 and ETC2 into KTX2, and an ETC2 image with alpha is left as
it arrived, because the EAC alpha block is not encoded.

**A material hint describes a control and refuses nothing.** `MaterialHintKind`
— a range, a colour of three or four channels, a texture path with the suffixes
this engine decodes, an enumeration, and the plain fallback — says how a value
should be *shown*, and `builtInMaterialHints` answers for the fields every
material has while a `.fmat` carries `MaterialDocument.hints` for the parameters
only somebody's own shader knows about. What it deliberately does not do is
constrain: a hint of `0..1` does not make `readFmat` clamp a roughness of 1.5,
because the number in the file is what the shader receives and a reader that
tidied it up would be changing what the engine draws to suit an editor's slider.
Every golden picture here was rendered from the numbers the files actually
carry. So a `.fmat` still has no schema and nothing validates one; the hints buy
a panel that shows a colour as a swatch instead of as four boxes, and that is
the whole of what they were for. The one consumer today is
`apps/flutter3d_editor/lib/src/material_panel.dart`.

**Morph targets are drawn on the GPU, and a pose layer can now add rather
than replace.** A file's targets are read into `MeshData.morphTargets`, packed by
`MorphTexture` into an `r32g32b32a32Float` texture — one column a vertex, three
rows a target: positions, normals, tangents — uploaded once with the mesh, and
sampled by the vertex stage through `lib/morph.glsl`. `MorphState` holds the
weights on the *node* rather than on the geometry, so two copies of one model
wear different expressions from one upload, and a weights track reaches it
through `MorphSink`: an optional second list on `AnimationPlayer`, index-aligned
with the targets it already has, rather than a fourth setter on
`AnimationTarget` — that is an `abstract interface class` in a published
package, and a weight belongs to the mesh a node draws rather than to the node's
placement. The rest weights a glTF node or mesh names are read, and `.f3d`
carries both the deltas and the weights in sections of their own, so a build
that predates them skips both and reads the same file as a model in its base
shape. `MorphBlend` still exists and still blends on the host: the software
rasteriser's own transcription is checked against it, and a tool that wants the
deformed vertices — a raycast, an exporter — has nowhere else to ask.

**A bounding box is told what an expression reaches.** A mesh's bounds describe
its base vertices and a morphed vertex is somewhere else, so a face that opens
its jaw past that box is culled while it is on screen and its shadow leaves the
cascade fitted to it — the trap skinning has and closes with
`MeshNode.skinReach`. `MorphState.reach` is the same closure: the sum over
targets of the absolute weight times how far that target moves the vertex it
moves most, measured once per target when the deltas are packed. The sum rather
than the largest, because two shapes at half strength reach further than either
alone, and the absolute weight because glTF permits a negative one. It cost a
whole model to find: a cube whose target slid it twelve metres drew nothing at
all with the camera pointed where it lands.

**A ray still hits the shape before the stage moved it.** `Raycaster`
intersects CPU geometry, which is the bind pose and the base shape, so picking
a morphed face finds its jaw shut. That is written down in `Raycaster` rather
than fixed, because fixing it means a deformed copy of every mesh per cast, and
`MorphBlend` is the tool for the caller that needs one. The bounding volumes do
follow, so a deformed model is still a candidate and still culled correctly.

**A batch can wear a face per copy.** `InstancedMeshNode.setMorphWeights` gives
one instance its own weights, read in the vertex stage from a second texture by
`gl_InstanceIndex` — one row a slot, two texels across, since eight weights are
two `vec4`s. Not in the instance record, which is where it obviously belongs
and where it would cost thirty-two bytes an instance to every batch in every
game that morphs nothing: the record's size is part of the instanced vertex
layout. The trade the texture makes instead is that a weight changed is a
texture rebuilt — `GraphicsDevice` creates a texture with its contents and has
no update — so a crowd whose faces *differ* costs nothing per frame and a crowd
whose faces *move* pays per frame. `InstancedMeshNode` rebuilds only when a
weight actually changed, which is the same skip `MorphBlend` makes.

The layout is why it is a texture. The `in` declarations of `mesh.vert` *are*
the vertex layout, one layout for every model, so deltas as attributes would
mean a second layout and a second vertex shader for each of six lighting models.
A texture costs one sampler and no layout — which was only an option because a
vertex stage can sample one, measured on all four backends by
`checkVertexTextureSampling` rather than assumed. impellerc aborts on
`texelFetch` in a vertex stage, so the shader reads texel centres with
`texture()` and is handed the texel size in its uniform.

Additive blending **of a pose** — a delta over a reference pose, which is what
recoil and lean want — needs a reference frame per clip, and glTF has no
standard place to say which frame that is. So the clip carries it:
`AnimationClip.referenceSeconds` names a moment rather than holding a pose,
because the reference is a frame of the clip in almost every case and sampling
it there needs no second structure. `AnimationLayer.blend` then picks how the
layer meets the base, and the delta is taken in whatever way undoes itself at
nothing: a difference for a translation, a ratio for a scale, `base · delta`
for a rotation. Null is the ordinary value and means the clip is not additive,
which is what every clip read from a file has — guessing at frame zero would
work for most exports and silently ruin the rest, so a layer asking to add over
such a clip overrides instead. Morph *weights* are a different
matter and were additive already: a weight is a number from nought, so a layer
has a reference frame without anybody naming one. So a layer adds its weights
to the base's, scaled by the layer's own weight and bounded at one — a wince
over a shout rather than instead of half of it — while a crossfade mixes them
the way it mixes a translation, because a fade is a transition between whole
performances and a layer is a second thing happening at once. A file whose own
track asks for a weight above one still gets it; the ceiling belongs to the sum
a layer makes.

What is *there* is a crossfade and layers. `AnimationPlayer.crossFadeTo` moves
the whole skeleton from one clip to another, keeping the outgoing clip playing
while it goes, and `AnimationPlayer.layers` puts a clip over the joints an
`AnimationMask` names while the base keeps running — an upper body that reloads
while the legs walk. The mask is a set of node indices rather than a walk up a
parent chain, because `AnimationTarget` is three setters and no hierarchy: the
animation layer is reached from the asset decoders, and a dependency on
`SceneNode` would drag `RenderMaterial` and the renderer behind it into
everything that reads a glTF file. `ModelDocument.maskUnder` does the walking, where the
hierarchy already is.

This paragraph said "no animation blending or crossfade" until 2026-09-07. The
crossfade had been there since the first commit, with its own test file and
three callers.

A state machine that decides *which* clip is still absent and still belongs to
the game layer rather than to the engine.

**No shadows past `ShadowSettings.viewDistance`**, which defaults to sixty
metres. The directional light's cascades fit the view up to that distance and
nothing beyond it casts — a level whose far end matters visually wants the
number raised, and pays for it in texels.

**The web backend draws all 130 golden scenes the way Impeller does**,
between 0.01% and 0.42% of pixels differing by more than 8 per channel — the
silhouette's worth of disagreement two rasterisers always have. Two of those
numbers fell when the minification filter learned to read a sampler's
`mipFilter`: `particles-textured`, the one scene whose subject is a mip chain,
went from a tenth of a percent to nothing at all. Six scenes were
in whole percents and every one of them was this backend drawing something else;
[§13](#13-how-correctness-is-held) keeps what each turned out to be, because in
all six the picture was wrong in a place nothing was looking.

Custom materials and fog still have no web comparison at all: they are drawn
there, and nobody has checked they are drawn the same. That gap is worth stating for
what closing part of it produced — three new parity fixtures found the sky
blacking out every frame, and a reference set of thirty-two found a lighting
model drawing nothing.

**`flutter3d_webgpu` draws, and two of its capabilities answer no on
purpose.** It implements the same `GraphicsDevice` the other three do, over
`navigator.gpu`: a device opens, a pass records, every one of the engine's
stages compiles, and `flutter3d_conformance` answers **41 of 41 in Chrome** —
against a live adapter, run as a test rather than as an application, which is the
arrangement WebGL2 already had and Impeller cannot have. Two of those
thirty-three pass by *refusing*, and each refusal is a capability the device
declares false rather than a check that was quietly skipped:

- **`DeviceFeature.blendConstant`.** OpenGL, Metal and Vulkan all split the blend
  constant into a colour form and an alpha form and `BlendFactor` mirrors that
  split; WebGPU has `"constant"` and `"one-minus-constant"` and nothing else, so
  `BlendFactor.blendAlpha` in the colour equation is a term the hardware
  interface can ask for and this API cannot form. Nothing in the engine, the
  games or the site builds a blend constant, so the contract is untouched.
- **`DeviceFeature.wireframe`.** WebGPU has no polygon fill mode at all. A wireframe
  here would be line primitives and an index buffer built for them, which is the
  renderer's decision to make and not a backend's — the same answer WebGL2 gives
  for the same reason.
**Three capabilities left that list, and between them they are the clearest
statement in this repository of how a refusal goes wrong.**

`textureFormatSupport` answered false for every block-compressed format, on the
argument that a WebGPU device gets exactly the features it asked for and this one
asked for none of the three compression families — which was true, and was a
description of the device's own request rather than of the API. The families are
asked for now: `create` reads `adapter.features`, requests the intersection, and
the capability answers from `gpuDevice.features` — what was *granted*, which is
not always what was asked for. The order matters and is the whole trap:
`requestDevice` handed a feature the adapter does not carry rejects the promise
rather than answering with a lesser device, so a constant list of wants is a game
that does not start on the first machine missing one. Uploading a compressed
level is then block arithmetic rather than texel arithmetic — `writeTexture`'s
`bytesPerRow` is a row of blocks and `rowsPerImage` counts block rows — and
`flutter3d_conformance`'s `a compressed format it supports samples its colour
back` stops declining itself and draws a block of each family. Three of the
engine's formats stay false whatever adapter it runs on: `a8UNormInt`, which
WebGPU dropped in favour of `r8unorm` plus a swizzle, and the two HDR ASTC
layouts, which no WebGPU feature exposes at all.

`readPixels` answered null for anything but the two eight-bit RGBA layouts, and
the contract names it as *the* way to read a float target back — `readback`
refuses one above every backend and its message says so. WebGPU has no
format-converting readback: `copyTextureToBuffer` hands over the bytes as stored,
where `glReadPixels` converts. So a float target is drawn into an eight-bit one
by a full-screen `textureLoad` pass and the copy is made from that, at the cost
of a pass and an allocation per call. Nothing in `flutter3d_conformance` asks for
this on any backend — every readback in that suite is `r8g8b8a8UNormInt` — and a
check added there would fail on WebGL2 today, where `readPixels(RGBA,
UNSIGNED_BYTE)` of an RGBA16F attachment is an `INVALID_OPERATION` that leaves a
pack buffer of zeros and a future completing successfully with a black picture.
The promise is witnessed in `webgpu_draw_test.dart` for now, and the WebGL2 hole
is written down rather than papered over.

`createCubeRenderTarget` answered null for a while on the argument that a cube a
probe can draw into is only useful beside a chain it can filter into, so the two
should arrive together — and the conformance suite disagreed, because
`DeviceFeature.cubeTextures` answering true is read as a promise that *a pass can name
a face*, not merely that a sampler can read one. The backend failed that check
rather than declining it, which is exactly the difference: a declared capability
is the only thing that separates a limit from a gap wearing a refusal's clothes.
Six array layers and a view per face was the whole of the fix.

`DeviceFeature.renderToMipLevel` then went on answering false beside the cube it had been
paired with, and that is the other failure mode: a refusal that outlives its
reason, which nobody goes looking behind. Lifting it took no code. WebGPU has no
`generateMipmap`, and the engine never asks a device for one — `DeviceFeature.manualMipmaps`
is about uploading a chain built on the host, and a reflection probe convolves
its own chain in `Renderer._prefilterProbe`, one full-screen pass per face and
level. A colour target naming a face and a level is `baseArrayLayer` and
`baseMipLevel` on an ordinary 2D view here, which `WebGpuTexture.attachmentView`
had always made, and the pass's initial viewport comes from that view and so
covers the level rather than the texture without arithmetic. The picture is what
settled it: `probe-car` records through this backend and lands on Impeller's
reference at 0 of 172800 pixels, worst channel 0. The two conformance checks the
capability gates had been declining themselves from the inside all along — one
allocating a single level and asking only about the face, the other returning
before it drew — so the suite's 41 of 41 never moved when they started asking the
whole question. A count that cannot move is not a count that can be read.

**An ordinary web build still opens WebGL2, and that is a decision about bundle
size rather than about WebGPU.** Which backend a browser hands out cannot be a
compile-time question the way web-or-native is: whether `navigator.gpu` exists,
and whether the adapter behind it is blocklisted on this machine's driver, is
knowable only by trying — and trying means the WebGPU device is reachable code,
which means dart2js ships it. So the probe sits behind a define,
`FLUTTER3D_WEBGPU`. It has been on by default since 1.0.0, when WebGPU's golden
set held every scene. `--dart-define=FLUTTER3D_WEBGPU=false` folds the branch
away, and a build that asks for that carries one backend instead of two. **The price is measured**, on
`apps/flutter3d_demo_strategy` with `flutter build web --release`: 2,529,865
bytes of `main.dart.js` with the flag off against 2,906,514 with it on —
**376,649 bytes, 14.9%**, and 368 KiB over the whole of `build/web`. That is the
device, its encoder, its pipeline cache and its WGSL arriving in a bundle that
will never open them. The default is WebGL2 because WebGL2 is the browser backend
three shipped games have been looked at on and the one whose reference set is
recorded; a probe switched on for everybody would change what those games draw
and charge each of them the bytes, and neither is a change to make on somebody
else's behalf. A build that wants it says so in one flag, and the engine's own
example takes the same answer from `?backend=webgpu` in the URL — a query
parameter rather than a define, because the browser golden stand's whole saving
is one dart2js run serving 130 scenes and both browser backends.

**`flutter3d_shaders` is one text and no two backends take it the same way.**
Impeller compiles the GLSL with `impellerc`; the WebGL2 generator translates it
to GLSL ES 3.00; the software rasteriser transcribes it into Dart by hand, which
is why that backend is a second opinion and not a witness to a GLSL edit. WebGPU
can do none of those: WGSL is a different language and a browser will not take
SPIR-V. So
`flutter3d_webgpu/tool/generate_shaders.dart` reads the same manifest the other
two generators read, edits each stage's **declarations**, and hands the result to
`glslangValidator -V --auto-map-locations` and then to
`naga --keep-coordinate-space`. All 78 stages of 0.8.0 come out, and all 78 go back in
through `naga --input-kind wgsl`, which is a different question from whether naga
could write them. `tool/ci.sh` regenerates the table and diffs it, so a stale
table or a different compiler on the machine is a failed build rather than a
wrong picture.

Two consequences follow from there being no link step. The reflection is
**written by the packer** rather than read back out of the module: a
`GPUShaderModule` cannot be asked what it declares and a pipeline layout has to
state it, so the bundle's fourth section carries attributes by name, location and
format, uniform blocks by name, group, binding, size and member offsets, and
samplers by name and the two bindings each takes — the file version of exactly
the record `WebGlProgram` builds after a link. And a **varying's location is
decided across the manifest instead of inside a file**: two modules are compiled
apart and joined by location alone, so a shader that declared a varying of its
own before its include would shift one side of a pair and not the other, and draw
the wrong picture with nothing to say so. Locations are a function of the name,
grouped into families by which names ever appear together, because there are
twenty varyings and sixteen locations; the velocity stages of 0.8.0 are the
fifth family, and the widest is still eight.

**Three traps this road had in it**, written here rather than in a commit
message, because all three cost a day and none of them announces itself.

**naga turns a vertex stage over unless told not to.** Without
`--keep-coordinate-space`, naga 30.0.1 appends `gl_Position.y =
-(gl_Position.y)` to every vertex entry point. Nothing fails: the WGSL compiles,
the pipeline builds, the frame comes back, and every scene is upside down. It is
a test now rather than a memory.

**naga will not read a combined sampler.** `uniform sampler2D tex` compiles to
SPIR-V that `spirv-val` accepts and naga refuses with `invalid id %14`, naming
neither a file nor a construct. The cure is in the declarations only — a
`texture2D`, a `sampler` and a `#define` that puts them back together — so every
call site passes through the macro untouched.

**WGSL requires uniform control flow for `textureSample`, and a browser reports
one error per module.** Six of the engine's fragment stages — `Pbr`,
`BlinnPhong`, `Lambert`, `Toon`, `Reflections` and `Ssao` — sampled under a
branch the four invocations of a quad need not take together: a light the surface
faces away from, a cascade that does not contain the fragment, a ray that has
already left the frame, a tangent too degenerate to build a frame from. naga
accepted all six and round-tripped them, so the shader pipeline was green while
the browser refused them, and the refusal surfaced at the first pipeline built
from one as `invalid due to a previous error`, naming no line — and only the
first, because `getCompilationInfo` stops at one error a module, so fixing one
stage reveals the next rather than clearing the count. The cure was in the GLSL
and it was two cures chosen per site: the single-level render targets a lit scene
reads under a branch are read with `textureLod` at level zero, which is the level
an implicit derivative was selecting anyway, and the normal map — which carries a
real mip chain, so pinning a level there would have changed the picture — has its
sample hoisted above the branch. `open_test.dart` now asserts that *nothing* is
refused, as an absence rather than a count, so a stage that reacquires the fault
fails instead of raising a number.

That last cure edits GLSL all four backends read, which is the one change in this
work whose blast radius is wider than its own package — **and both witnesses have
now spoken.** The two sets that come from a backend which compiles or translates
the text, Impeller's and WebGL2's, were compared scene by scene against the
references recorded before the edit: forty-two of the forty-three match at zero
differing pixels in each. The software rasteriser's set matched too and was never
the proof, because `flutter3d_cpu` draws from hand-written Dart transcriptions and
says so at the head of its own files — a backend that never reads the text cannot
be a witness to a change in it.

The forty-third, `cube-shadow-crowded`, differs in both sets by the same 1.534% of
the frame, and the same pixels: a row of the point-shadow atlas that used to come
back empty now holds three silhouettes. It is not this edit. Swapping the
generated shader table back to the version from before the edit reproduces the
difference exactly, and the two backends' outputs agree with each other byte for
byte while both disagree with the reference — which is what a stale reference looks
like, and not what a shader change looks like. What moved it is the per-object
light lists: their own commit records that "a shadowing lamp written down ninth
was allocated a row, never described, and cast nothing", and describing that row
is what fills it. The two GPU references were not re-recorded then.

A run reports 2.915% there now, and 0.779% on `cube-shadow-many` beside it, and
the second cause is worth telling apart from the first. The demo used to draw a
golden's opening frames before the model had landed, so the cube atlas handed its
rows out while every point light was still stacked at the origin and then kept
them — an incumbent holds the row it has. Which frame the load landed on was a
race, won consistently on the desktop and in WebGL2 and only usually in WebGPU,
which is why that backend drew one of two pictures for the pair above and had no
reference for either. The demo now holds a golden's surface back until the
scene it names is staged, both are drawn one way on every backend, and the WebGPU
set records them. What the two numbers above measure is those two sets' pictures
being older than that fix — 1346 pixels on one scene and 5037 on the other, the
second of which is this stale row plus the arrangement — and a pass of
`flutter3d/tool/golden.sh --update` and `flutter3d_webgl/tool/golden_web.sh
--update` over the two names takes both to zero.

**Occlusion culling and TAA exist, and both are off by default.** A brush level
has the precomputed visibility of [§4.6](#46-precomputed-visibility); any other
scene is culled by the frustum alone unless `RenderSettings.occlusion` asks for
the depth tests of [§4.7](#47-occlusion-by-depth), which this paragraph used to
say did not exist.

The antialiasing has a hole in it, because of what the screen-space effects
require: filling the surface buffer turns MSAA off for the whole scene pass
(the average of two octahedral normals is the encoding of no normal), so
switching on ambient occlusion, reflections, contact shadows or viewport shading
switches off the multisampling of the entire frame, and `FrameResult` says so in
`antiAliasing.msaaDeclined`. A frame with glass, or with weighted blended
transparency, draws one sample a pixel for its own reasons
([§4.10](#410-glass-and-transparency)). Two things can go in its place. The
post-pass FXAA of `AntiAliasSettings` (`post/fxaa.frag`) softens an edge it
finds in the finished picture and cannot recover a wire or a railing thinner
than a pixel. The temporal resolve of [§4.8](#48-the-frame-over-time) can,
over sixteen jittered frames, at the cost of a velocity pass and two histories.

Ambient occlusion and reflections are off by default and are pinned by a
picture on every backend: `ambient-occlusion-corner` and `screen-space-reflections` are golden
scenes in all four sets, and the cross-backend budgets over them are what
caught the surface buffer storing a depth its format could not hold. This
paragraph said for months that neither had a golden scene, which stopped being
true before it stopped being written down.

**No convex hulls or triangle-mesh collision shapes**, and no joints. Ground
closed half of that: `CollisionHeightfield` is a field of triangles a body can
walk on, with the seams between them filtered so it does not catch on them, and
the machinery it needed — `CollisionShape.partsIn` and `partSeams`, a shape
handing back the convex pieces near a query and naming which of their faces are
joins rather than surfaces — is exactly the machinery a general mesh wants. What
a mesh needs on top is a spatial index *inside* the shape: a heightfield is
already a grid and knows which triangles are under a box by arithmetic, and a
mesh with arbitrary triangles has to be asked. That index has not been written
and no measurement of it exists here.

**A body walks off the edge of a field of ground.** The rim's faces are real
rather than seams, but a body resting a millimetre above the surface is outside
every prism, so nothing stops it going over the side. Ground ends where its
samples end, and a game that needs a fence puts one there.

**No asset hot reload**, and no console or cvars. Logging and crash reporting
closed in 1.0.0-rc.1: `EngineLog` (`flutter3d_foundation`) gathers what an engine
says about itself at a `LogLevel`, an open set with wire names, for whoever
listens, and hands an error nothing caught to every reporter registered with
`onCrash`. It is an instance per engine and reads no clock unless one is handed
in, because the simulation stands on that package. `Flutter3dView(log:)` hands
it one; it hears the device, the software fallback, losses and warm-up failures,
and an error thrown by a frame callback or the loop reaches the crash reporters
before Flutter sees it. Shaders are the half of hot reload which closed: the editor takes a
`.f3dshaders` bundle on `--dart-define=shaders=`, polls its modification time and
refreshes the loaded library in place — `LoadedShaderLibrary` keeps the identity
of every handle already handed out, so the renderer relinks its pipelines on the
next frame and nothing has to be rebuilt. A bundle that will not load keeps the
previous shaders and says so in the bar, which is the ordinary case in an editing
loop. See `apps/flutter3d_editor/lib/src/shader_watch.dart`.

**Two headless programs edit a level, and neither is a linter.**
`flutter3d_editor_core` is the editor's document layer as plain Dart (open a
level, select in it, nudge it, undo, validate it, write it back, turn a template
into a project, build its scene, add a room from a seed) and still has no
`bin/` of its own. The programs stand on it from outside: `flutter3d_mcp`'s
`editor_mcp`, the server an agent speaks to, and `dart run flutter3d_build:lights --optimize`,
which gives a level fewer lights and refuses to overwrite a generated one. A
level linter for CI and a service that checks an uploaded level are still
unwritten, and either is a dependency and a `main` rather than an argument
about which application owns the code, which is what it was while those files
sat in `apps/`.

Two of the editor's own files did not follow and are the shape of what a
headless core cannot do: `fly_camera.dart` needs a renderer to have a camera at
all, and `documents.dart` is `dart:io` — choosing a path, reading it, writing it
back atomically. Reading a disk is the half where a crash loses somebody's work,
and it stays with the program that has a window to apologise in.

**No asset streaming**, no load priorities and no cancellation. Streaming is only
needed for open worlds, and there is no such scenario here. The one exception is
a Gaussian splat capture, whose `.f3dsplat` pages arrive through a byte-range
reader as the cut needs them ([§4.12](#412-gaussian-splats)).

**A profiler by pass, with GPU timestamps only on WebGPU.** Every pass carries its
frame graph node's name as its label and sits in a `Timeline` span of that name,
so an external profiler now sees which part of a frame a Dart call belongs to,
and `FramePass` reports each node's CPU time. `gpuMicros` is filled from
timestamps only where the device lists `DeviceFeature.gpuTimestamps`: WebGPU,
where the adapter grants `timestamp-query`, up to 64 labelled passes a frame, a
frame or two late. flutter_gpu has no timer query, so Impeller times each
labelled pass from its submission to the queue's completion callback, puts the
span on the Dart timeline as `GPU <label>` with its frame, where DevTools and
Perfetto show it, and hands each finished frame's spans to whoever listens on
`gpuTimings`. It does not list `gpuTimestamps`: such a span includes the wait
behind earlier passes. Several entries in
[§14](#14-performance-characteristics) are still per-subsystem; the per-frame
number there comes from `tool/pacing.sh`.

**No `GpuImageSurface`**, and that is a measurement rather than a preference.
flutter_gpu 3.47 added a presentable surface — `createImageSurface`,
`acquireNextFrame`, `present`, `currentImage` — whose stated job is the one the
renderer's ring of finished frames does by hand: keep a texture out of rotation
while Flutter is still reading it. `packages/flutter3d_impeller/tool/surface_probe.sh`
puts the same clear-only pass through both arrangements for 240 frames at
1280×800, with Flutter drawing every frame, and reads what each costs. On the
UI thread they are the same, and the spread between runs is wider than the
gap between paths: 95–105 µs a frame for the whole step on every path,
125–160 µs at the 95th percentile, 30–35 µs to mint the image (`asImage()`
against `currentImage`), 8.3 ms between frames either way, which is the
display period. The worst single frames — a 9 ms step, one 51 ms gap — landed
in the phase that ran first, before the window had settled, and not in one
path rather than the other; the report prints the worst of every run so that
stays visible.
There is no copy on either path and no latency: the image is a wrapper over
the texture in both.

Memory differs, and what the probe has is two points on a scale rather than a
figure for this engine. At four megabytes of short-lived allocation per frame
— the churn path, a rate chosen to turn the young generation over at the
display's pace — the pool peaks at five textures, about twenty megabytes. Run
with no allocation at all the same surface reaches forty-seven, some 180 MB.
The like-for-like ring is two textures, about eight megabytes, run without the
churn; nothing in it waits for a collector, so it has no reason to move with
the allocation rate, but that is the mechanism talking and not a second run.

No rate between those two was run, so where a real frame would sit is a
question this probe does not answer — and the convenient guess is the wrong
way round. Four megabytes a frame is a lot of garbage; this repository's own
style rule exists to keep a frame from making any (hot-loop buffers reused,
`final` by default, accumulators through language expressions), so a frame
that renders a scene should sit nearer the no-allocation end than the churn
one. The forty-seven is worth keeping for the same reason it is worth
distrusting as a prediction: it isolates the mechanism. The surface counts a
texture as reusable only when nothing but its own records hold it, and among
the holders are the native halves of the Dart `Texture`, `RenderPass` and
`CommandBuffer` every frame makes, which die when the collector gets to them.
The pool is paced by the garbage collector, not by the display. So the memory
the engine would pay is five textures against two at best and more than that
if its frames allocate as little as they are written to — and either way it
is not what decides this.

The comparison is two-against-five rather than one-against-five because the
two sides do not promise the same thing. The plain ring holds one texture:
its callback fires when the *renderer's* GPU work is done, which is before
Flutter has read the image. The surface holds a texture until Flutter has let
go as well, so the probe runs a third variant — a ring that keeps the
presented frame out of rotation for one frame more — and that one costs two
textures for the surface's guarantee. The one-texture figure buys less.

The rest of the questions have plain answers. `resize` throws while a frame is
acquired; under the same allocation churn the pool around a resize goes
3 → 2 → 3, so nothing of the old size is accumulating. The earlier reading of
that phase, taken before it churned, was 27 → 26 → 56 — 26 old plus 30 new,
nothing let go — and said only that nothing had been collected yet, which is
why the churn is there. `present` works through a trailing empty command
buffer, so a backend with one pass per buffer could have used it.
`GpuPresentStatus` is not measured and cannot be: in this SDK
`GpuImageSurfaceFrame.present` ends with `return GpuPresentStatus.success;`,
so the value is pinned in the Dart wrapper rather than read from the engine —
the answer to "what does `outOfDate` do on resize" is read off the source, not
off a run. Reading the API rather than running it, the shape would fit
`SceneSurface` unchanged — `presentFrame` still returns a widget — but the
renderer's final target would have to come from the device per frame, a
`TextureHandle` per acquire rather than one per texture, and `readPixels` on a
presented frame would have to go through `currentImage`, since `present`
invalidates the texture it was given. That is a contract change bought with
three more textures at the one churn rate measured, more if a frame allocates
less, and no frame that gets faster, which is the verdict.

What the probe also says about the ring is written at `_ldrFrames`: a texture
goes back into rotation when the renderer's GPU work is done, which is not
when the compositor's is. The probe does not see the compositor's read; it
sees one display period between a clear and the next, with the read landing
somewhere inside it. Its readback is no evidence about that read either: one
frame per path, the last, taken out of the texture the probe owns rather than
out of the composite, so what it says is that the image handed to Flutter
wraps the texture the path drew. A torn composite is not a thing it could
come back wrong on. Its phases share one
process and `GpuImageSurface` has no `dispose` here, so the later phases run
on top of the pools the earlier ones left — a confound that can only push a
later count up, which is the direction that would have hidden the churn
finding rather than made it. The probe stays so the numbers can be taken again
on a flutter_gpu whose surface counts references some other way; that is the
first thing that would answer the ring's gap properly.

**One thread per simulation, which may be another isolate.** Dart isolates do
not share memory, so moving the step to a thread is a message protocol and a copy
of the frame's state rather than a flag. That protocol exists:
`Flutter3dView(loop: LoopSettings(simulation: SimulationPlacement.isolate(factory)))`
builds the loop in an isolate of its own from a top-level factory, steps it once a
frame by the frame's time (`IsolateSimulation.update`), so it pauses with the
view, and draws what it publishes; the game reads the same
`Flutter3dEngine.simulation` handle inline or not. On the web there is no isolate
a package can spawn, so the same factory's loop runs in this isolate. Within one
simulation the step is still single-threaded.

**An agent editing a level sees it flat, and cannot join a session somebody
else has open.** `flutter3d_mcp:editor_mcp` is a `dart run` process holding one
document, and both of its limits follow from that. It draws through the
software rasteriser: the level's scene is built by `LevelScene` in
`flutter3d_editor_core`, the Flutter-free half of what `LevelLoader` used to do
alone, and rendered on a `CpuDevice` at 320×200. What it cannot do is decode
the level's textures, since `LevelLoader` decodes them through `dart:ui`, so
`screenshot` shows every brush in its material's colour, with a small box at
each light and entity. `report` asks the same frame for its object ids
(`Renderer.captureObjectIds`, the pick pass read back whole) with the level
built one draw per brush, and says for every brush, light and entity how many
pixels it owns, where, how far away, and which pieces own the pixels its box
would fill with their ray entering first — so "the torch is hidden by brush 3"
is a pixel count after the depth test, not a guess from boxes. What a recipe
builds is missing from the picture for now: `screenshot`, `report` and
`optimizeLights` read the document's own brushes and lights, and a room added
with `generate` is kept as its recipe.

The second limit is a design decision rather than a platform's. A socket into a
running editor — an agent and a person watching one level change together — is
the arrangement that would be worth having, and it is a much harder program: two
writers on one undo stack, a selection that has to mean something to both, and a
test that needs a device before it can assert anything. What exists is the half
that a plain `dart test` can hold still: one process, one document, deterministic
text out, and a suite that drives the real protocol over a pair of in-memory
streams.

**A strategy match is written down as orders, and that tape is not `Demo`'s.**
`OrderTape` holds a seed, the starting `Snapshot`, and one list of orders per
step with the index as the step number, so a match replays exactly the way the
crypt's `InputTape` does — `match_test.dart` plays the shipped map to a finish
and holds the result to the bit. The arithmetic is written out a second time
rather than shared, because `Demo` types its `tape` field as `InputTape` and
calls `InputTape.fromJson` by name: making it generic would change a class three
shipped genres read, so that a fourth could put something in it none of them can
play. What *is* shared is the failure — `DemoFormatException` says the same
three sentences about the same three broken documents, so a reader that opens
both kinds catches one type. A tape of orders rather than of positions is the
whole point: a recording of where everybody walked would keep playing after the
crowd's separation changed underneath it, and would therefore be a recording of
nothing.

**The fight cost no new mechanism, and its limits are the ones that saved.** A
unit's kind is `UnitType`, a row of numbers a worker, a soldier and a tank
differ in rather than a subclass apiece, so the walk asks how fast, the fight
asks how hard and how far, and a kind travels in a document as its own numbers —
a tape recorded against one balance cannot silently replay against another. An
attack order is a target in a field beside the goal, so the walk that already
descends a flow field follows a retreating enemy without knowing what a target
is, and the shooting reuses the spatial hash the shove was already building,
because the measurement this package was designed against leaves no room for a
pass of everybody against everybody. What is absent follows from the same
budget: sight is a radius rather than a line of sight, so a ridge hides nothing
— line of sight over a heightfield is a ray per cell per source, the one cost
here that grows with the crowd *and* with the map. `FogOfWar` keeps explored and
visible apart on a four-metre lattice of its own, coarser than the two-metre
navigation grid, because fog is looked at rather than walked on.

---

## 16. Distribution

**Published on 2026-08-29**: every package of that day — twenty-three of them —
went to pub.dev at 0.4.0 under the
[pleion.dev](https://pub.dev/publishers/pleion.dev/packages) publisher, and
`flutter3d_sim` followed when the simulation was split out of the game layer.
`publish_to: none` — "the one line between prepared and on the
internet" — came out of the packages that day; the workspace root, the
applications and the example apps keep theirs, being repository-only by design.

**From 1.0.0 what a release may change is read off a file, not argued.**
Every published package commits `api/<package>.api`, the surface `tool/api`
parses out of its public libraries: each declaration with its modifiers and
member signatures, the annotations that restrict a caller, and every re-export
of a sibling with the names it admits, so a whole-package re-export such as
`flutter3d_game`'s of `flutter3d` is visible as one. Three structure rules
hold it (CONTRIBUTING.md, "The API is a snapshot"): the file is what the
source makes; a change since the newest `vX.Y.Z` tag is versioned as what it
is, a break with a major bump and a `**Breaking:**` entry naming it in the
CHANGELOG; and every `@Deprecated` names the version it came in, the major
it goes in, and its replacement. `tool/publish_check.sh` adds
`dart_apitool` against pub.dev where it is installed. The snapshots in the
tree are the pre-1.0 baseline and move with the 1.0 work; the one tagged
`v1.0.0` is the first promise. Tags are ordered as semver orders versions,
so `v1.0.0` is newer than the `v1.0.0-rc.1` before it, and a pre-release
promises nothing: any later version may follow one, though a break since it
still needs its `**Breaking:**` entry.

**The tools an agent or an editor calls are held the same way.** A package
with an MCP server commits `api/<package>.mcp`: each server's name, the schema
version it announces, its aliases, and every tool's name, first sentence and
input schema, one line per argument. A package that registers VM service
extensions or posts game events commits `api/<package>.vm`: each
`ext.flutter3d.*` name with the parameter keys its handler reads, the keys
it answers with, and the old names it still answers to, and each
`flutter3d.<kind>` event. `tool/api`'s `schema_snapshot` writes both — the
plain Dart servers (the three of `flutter3d_mcp` and the plugin author's of
`flutter3d_build`) by building them and reading their tool lists back,
`flutter3d_sim_mcp`'s two by reading their tool lists out of source, since a
package that needs Flutter cannot be built under `dart run`, and the
extensions by parsing `flutter3d_plugin_api`, `flutter3d_game` and
`flutter3d_app`. At 1.0.0 that is 257 tools over 6 servers (79 in the
editor's, 154 in the modeller's, 13 and 6 in the simulation's and the
diagnostics', 4 in the plugin author's, 1 in the project server; every
editor and modeller tool says whether it only reads or destroys, and the
shape of what it answers), 45 extensions and one event. Every server's schema version starts at 1.0.0 with
the first stable release. Two structure rules hold it as the
API's two hold theirs (CONTRIBUTING.md, "Tools for agents are a contract
too"), with `tool/structure/schema.dart` as the classifier: a tool gone or
renamed without an alias, a new required argument, an argument removed or
retyped, or a schema narrowed is a break; a new tool or optional argument is
an addition. A break needs a major of the package and of the server's own
schema version, which `ToolTableServer` announces in `serverInfo` beside the
package version, so a host can tell whether the tool list it cached still
holds. A renamed tool keeps its old name through `ToolTableServer.aliases`
until the next major: listed with the new tool's schema and a deprecation
note, and dispatched to the new tool.

**1.0.0 is the shelf the tree carries now, and the first under strict
semver.** It goes out first as a release candidate: the packages are
`1.0.0-rc.1` and ask for `^1.0.0-rc.1` of their siblings, a constraint that
admits the final 1.0.0 as well, so it stays when 1.0.0 follows
([`tasks/1.0-publish.md`](tasks/1.0-publish.md)). The candidate already keeps
the promise; 1.0.0 adds a CHANGELOG section above the candidate's with what
changed since. The release was prepared as 0.9.0 and renumbered on 2026-10-08
([`tasks/1.0-stability.md`](tasks/1.0-stability.md)), so no 0.9.0 was ever
published and the CHANGELOG sections written for it are the 1.0.0-rc.1 ones. It
moves the whole shelf for the reason 0.8.0 gave: `flutter3d_hardware` gives
`PassEncoder.draw` a window of the bound indices and every `PassEncoder`
`setAlphaToCoverage`, so every implementation of the interface changes with it.
From here a minor adds and only a major breaks, and the interface packages
(`flutter3d_plugin_api`, `flutter3d_hardware`, the format schemas) keep numbers
of their own that break more rarely than the engine's. `flutter3d_plugin_api`
starts its line at 1.0.0; `flutter3d_hardware` starts on the shelf's number.
Every published pubspec says which `platforms:` it runs on, and
[`SUPPORT.md`](SUPPORT.md) is the platform × backend matrix and the policy for
which releases get fixes. Three go out for the first time:
`flutter3d_physics_native`, which `flutter3d_sim_mcp` depends on,
`flutter3d_voxel` and `flutter3d_editor_play`, the first two from a 0.1.0 and
the third from a 0.8.0 that never left the workspace. `flame_flutter3d` and
`flame_flutter3d_audio`, which ran ahead of the shelf to 0.8.5 and 0.8.4, come
back to it.

**0.8.0 was the shelf before it, and it fixed the hardware contract for the
whole 0.8 line.** Every package but `pad_input` and `pointer_lock` (published
as `flutter3d_pointer_lock` from 0.4.3 on) was 0.8.0 and asked for `^0.8.0` of its siblings, because `PassEncoder.bindTexture`
returns `bool` and every implementation of the interface changed with it.
`GraphicsDevice`, `PassEncoder` and `CommandEncoder` are interfaces the backend
packages implement on a caret range, so a member added in a patch would break
every backend published before it: a cycle's members go into its minor,
answered conservatively where the work behind them is large, and a patch is
only allowed to turn an answer on.

**0.7.0 was the shelf before that.** Thirty-four
of the thirty-seven packages of the day were 0.7.0 and every constraint one of
them put on another was `^0.7.0`. What changed since 0.6.0 is which packages there are, more
than what is in them: seven were folded into others, four names that pub.dev has
at 0.6.0 no longer have code behind them (`flutter3d_backend`,
`flutter3d_screens`, `flutter3d_session`, `flutter3d_bridge`) and are marked
`discontinued` with a `replaced_by` on the day of publication, and fourteen go
out for the first time. [`doc/boundary-0.7.0.md`](doc/boundary-0.7.0.md) is the
account of all of it, import line by import line.

Four of the fourteen carried 0.1.0, 0.1.1 or 0.3.0 and take 0.7.0 with the rest,
for the reason the next paragraph gives for 0.6.0: a constraint has to cover what
the sibling declares, twelve packages had `^0.1.0` on `flutter3d_core`, and a
shelf at four numbers names no combination anything ever resolved.

**Prepared and published are two days, on purpose.** `rel-06`, the publication,
is held behind `rel-16`, five to ten people walking the modeller's tutorial
against a clock, and the owner kept that gate on 2026-09-19. The modeller goes to
`models.pleion.dev` first, because that is where the cohort walks it; the tiers
below go out after, and the tag `v0.7.0` is put on the commit that was published
rather than on the one that was ready.

**0.6.0 was the shelf, not the list of packages that happened to change**, and
the reason is mechanical before it is aesthetic. `every package agrees about
versions with the workspace` requires a constraint to *cover* what the sibling
declares, and `^0.5.2` does not reach 0.6.0 — so a single package moving forces
every dependent to edit its pubspec, and an edited pubspec is a new version by
definition. The cascade from the seven whose shipped content changed reaches
fifteen of the twenty-five, and the two editor packages go out regardless,
having never gone out at all. Sparing the remaining eight would leave the shelf
standing at four different numbers, none of which names a combination anything
ever resolved, since the workspace resolves once against one lock file.
Twenty-five packages therefore carry 0.6.0, and the number means the tree.

**What each of the twenty-five is actually carrying**, measured by unpacking
what pub.dev holds and comparing it file by file rather than by reading the log:
three go up for the first time — `flutter3d_webgpu`, `flutter3d_editor_core` and
`flutter3d_editor_mcp`. Of the twenty-one that have been up before, four ship
changed library code (`flutter3d_backend`, which can try WebGPU on a browser
when a build asks; `flutter3d_conformance`, whose device factory may now answer
with a future; `flutter3d_shaders`, where six samples under a branch name their
mip level; `flutter3d_webgl`, whose generated table follows them), three ship
changed material that is not library code (`flutter3d`'s demo, its golden
script and two reference pictures; `flutter3d_cpu`'s two pictures;
`flutter3d_game_racing`'s determinism note), and fourteen are byte for byte what
pub.dev already has and move so that one number names one tree.

**`flutter3d_game_strategy` sat out 0.6.0 and goes out with 0.7.0.** Its
stockpile and its delivery count were lists of exactly two, one per side, so its
types encoded how many sides a game may have. That was fixed before 0.6.0 and
the package was held for its own acceptance, which made it the entry showing
that being in the publishing order and being published are different things. It
is one of the thirteen now.

**Four packages keep lines of their own, and it is not an oversight.**
`pad_input` and `flutter3d_pointer_lock` are plugins this repository vendors:
neither names a sibling in its pubspec, and nothing in either is built against
an engine release. The second was published as `pointer_lock` up to 0.4.2+2
and took the engine's prefix at 0.4.3, so that its name says what it was
built for. They go from 0.4 to 0.5.0 for Windows and Linux, a feature on
their own line, and their dependents ask for `^0.5.0`. `flame_multiplayer`
names no package at all and `flame_multiplayer_dashwire` only it: the first
takes 0.2.0 for parties of more than two, the second 0.1.1 because its
constraint on the first moved. `flutter3d_samples` kept a line of its own until
0.7.1 and has carried the shelf's number since.

- **Licence: MIT**, `Copyright (c) 2026 Dmitrii Zolotov`. One `LICENSE` at the root
  and a copy in every package, because pub wants the file inside the archive.
- `LICENSE`, `CHANGELOG.md`, `README.md`, `repository:` and `homepage:` in all
  65 packages, the unpublished ones included — `pub publish
  --dry-run` is what `tool/publish_check.sh` asks of every one of them, so a
  package is ready on the day it is written rather than on release day.
- **`dart format` is a CI step**, second in the order and reported by
  `tool/ci.sh`. It was this document's claimed style for a year with nothing
  checking it, and 637 files of 874 did not match — Dart 3.7 changed the
  formatter and a repository nobody reformats stays in the old shape. `pana`
  scores formatting, so this is a published package's grade as well as a
  reader's diff.
- **Sibling dependencies are version constraints, not paths.** `pub publish`
  refuses a path dependency, and a workspace resolves `flutter3d_hardware: ^0.1.0`
  from the checkout anyway, so one line works for both a developer and the server.
- `tool/publish_check.sh` runs `pub publish --dry-run` for every package (it
  removes and restores a `publish_to` line where one exists, from the days when
  every pubspec carried one), so a package that loses its licence or grows a
  path dependency is caught on the day rather than on release day.

**The order, used on the day**, is the runtime dependency graph in layers
(Must 7 of [`tasks/1.0-arch-review.md`](tasks/1.0-arch-review.md)). A
package stands one layer past the deepest package in its `dependencies:`, so
everything it needs at run time is on pub.dev before it is uploaded; within a
step, the packages go in the order written, which puts a dev dependency in
the same step first. A step is a turn of the upload, not a layer: the
layers of `packageLayers` (`tool/structure/layers.dart`) say where a package
is meant to stand, the steps only that nothing is uploaded before what it
needs, so the two numberings differ for many packages and neither is the
other's:

1. `flutter3d_foundation`, `flutter3d_lints`, `flutter3d_samples`,
   `pad_input`, `flutter3d_pointer_lock`
2. `flutter3d_hardware`, `flutter3d_plugin_api`, `flutter3d_hub`
3. `flutter3d_matter`, `flutter3d_shaders`, `flutter3d_fields`
4. `flutter3d_core`, `flutter3d_audio_core`, `flutter3d_cpu`,
   `flutter3d_impeller`, `flutter3d_physics`, `flutter3d_webgl`,
   `flutter3d_webgpu`, `flutter3d_wgpu`
5. `flutter3d_audio`, `flutter3d_sim`, `flutter3d_physics_rapier`
6. `flutter3d_build_hooks`, `flutter3d_camera`, `flutter3d_conformance`,
   `flutter3d_editor_play`, `flutter3d_editor_widgets`,
   `flutter3d_education`, `flutter3d_level_scene`, `flutter3d_mesh`,
   `flutter3d`, `flutter3d_net`, `flutter3d_particles`,
   `flutter3d_physics_native`, `flutter3d_post`, `flutter3d_voxel`,
   `flutter3d_window`
7. `flutter3d_editor_core`, `flutter3d_elements`,
   `flutter3d_game_platformer`, `flutter3d_game_racing`,
   `flutter3d_game_shooter`, `flutter3d_model_core`, `flutter3d_net_webrtc`,
   `flutter3d_plugin_runtime`, `flutter3d_app`, `flutter3d_testing`,
   `flutter3d_conformance_render`, `flutter3d_education_lti`,
   `flutter3d_viewer_kit`
8. `flutter3d_effects`, `flutter3d_game`,
   `flutter3d_game_kit`, `flutter3d_game_strategy`, `flutter3d_mcp`,
   `flutter3d_stereo`, `flutter3d_openxr`
9. `flutter3d_build`, `flutter3d_game_physics`, `flutter3d_game_ui`,
   `flutter3d_sim_mcp`
10. `flame_multiplayer`, `flame_flutter3d`
11. `flame_multiplayer_dashwire`, `flame_flutter3d_audio`
12. Not published (`publish_to: none`), and never a dependency of the above,
    not even a dev dependency: `flutter3d_demo_content`

The structure rule `the publishing order names every package` derives the
same thing from the pubspecs and fails when the list disagrees: a package in
a layer no later than something it needs at run time, a dev dependency
published after its package without a reason, or a published package naming
the unpublished one. **The Flame bridges go up last**, after every engine
package, and no engine package names one, not even as a dev dependency: a
bridge is numbered after Flame (SUPPORT.md, "Versions"), so a release of
Flame moves the bridges and holds nothing of the engine back. The same rule
holds both. The layers were tiers chosen by hand until 1.0.0-rc.1,
and the hand had put `flutter3d_plugin_api` after packages that need it and
left three tiers depending on themselves.

**Eleven dev dependencies are published after the package that names
them**, each listed with its reason in `devDependencyPublishedLater`
(`tool/structure/repository.dart`). They are tests that prove two packages
work together, written in the lower one because the higher may not depend on
it: the software backend renders a modeller's project and an ember
(`flutter3d_model_core`, `flutter3d_mesh`, `flutter3d_particles`); the two
browser backends drive the engine (`flutter3d`); and `flutter3d_app` draws terrain
through `flutter3d_testing`, which needs the app at run time; the post
addons' render checks run through `flutter3d_conformance_render`. Four more
came with `flutter3d_matter`: the simulation stands on the physics, which
stands on the material catalogue, so the contract suite (which checks a
plugin through the simulation) and the audio core's loop test reach above
the backends and the audio core. The three backend tests that read the
core went off the list when the liquid meshes moved to the effects: the
core needs no physics, stands in the backends' layer, and goes first in
it. WebGPU's runtime-material test went off it in 1.0.0-rc.1, when the
plugin runtime stopped compiling materials itself and the core's
`materialsSection` took them. `pub publish` is not
affected, since it resolves a dev dependency inside the workspace; pana is,
until the later package is up, and scores again on its next analysis.
`flutter3d_demo_content` is no package's dev dependency any more: the
shooter's roster tests and the simulation server's playtests, which are
written against it, live in its own `test/shooter/` and `test/sim_mcp/`,
because pana resolves a dev dependency against pub.dev.

A few positions say something about the design. `flutter3d_foundation` is
alone under everything that names the engine: the exceptions, the positions,
the colour, the file envelope and the portable maths, over `vector_math` and
nothing else, so the plugin contract (L1) and the hardware layer (L1) stand
on it side by side and neither needs the other. `flutter3d_matter` (L2) is
what a world is made of, read by the physics, the audio core and the
particles, none of which needs the others to know what the air is.
`flutter3d_core` is in L3, beside the backends and ahead of `flutter3d` in
L5, which is the whole point of it existing: it names the hardware
vocabulary, the shaders' names and `vector_math`, and the engine, the mesh
and the build hooks depend on it for `MeshData` and the documents a decoder
produces. It names no physics: the liquid meshes it used to build are the
effects'. `flutter3d_elements` (L6) is the elements' simulation with nothing
that draws under it, and `flutter3d_effects` (L7) the views over it.
`flutter3d_mcp` is in L7 with nothing of the Flutter half under it, because
the modeller's and the level editor's servers are published packages that
happen to have a `bin/`; `flutter3d_build` is one layer behind it for the
plugin author's server, and `flutter3d_effects` compiles its materials
through `flutter3d_build_hooks` in L5, not through the build tool, so a game
resolves no MCP server through the effects. None of the game-layer packages
depends on a genre, which the genre rule holds.

**The applications are not packages.** `apps/` keeps its path dependencies: four
demo games, two editors and three lesson viewers are things to clone, not things
to depend on.

**Most packages have no `example/`.** pub scores a package higher with one, and an
example nobody runs is worse than none. `packages/pad_input/example` exists because
its tests are the only ones that drive the tool a controller is accepted with; the
rest are demonstrated by `apps/`.
