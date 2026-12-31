# flutter3d

An independent implementation of a 3D engine on Flutter GPU, a game engine on
top of it, and six games built from both: four of different genres and two
Flame games drawn in 3D. The games are there because building them is the
only honest test that the engine is one. flutter3d is not a fork, a binding or
a wrapper around another engine, and it is not affiliated with Google or the
Flutter team.

It is a game engine first. The same fixed step, probes and time source carry
a virtual laboratory or a device's digital twin, and
[`flutter3d_education`](packages/flutter3d_education) carries a lesson into a
learning platform over LTI 1.3.

[![CI](https://github.com/pleiondev/flutter3d/actions/workflows/ci.yml/badge.svg)](https://github.com/pleiondev/flutter3d/actions/workflows/ci.yml)
[![nightly, Linux](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/pleiondev/flutter3d/badges/nightly.json)](https://github.com/pleiondev/flutter3d/actions/workflows/nightly.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

On pub.dev: 65 packages, published by
[pleion.dev](https://pub.dev/publishers/pleion.dev/packages). An application
that draws starts with two of them,
[`flutter3d`](https://pub.dev/packages/flutter3d), the engine, and
[`flutter3d_app`](https://pub.dev/packages/flutter3d_app), the view and the
widgets that run it. A game starts with
[`flutter3d_game`](https://pub.dev/packages/flutter3d_game) instead: it is
the one facade, re-exporting the renderer, the view and what a first game
uses of the simulation, the physics and the audio. All 65 packages carry
one number and go out together as the release candidate `1.0.0-rc.3`, so ask
for `^1.0.0-rc.3`: that resolves against every other and admits 1.0.0
itself, which follows. `1.0.0-rc.1` went up on 2026-10-14 with 45 of them,
the build tool not among them, so it is not one to start from; `1.0.0-rc.2`
went up on 2026-10-24 with 61, and a project on it moves with
`flutter3d migrate`. Until 1.0.0
pub.dev keeps 0.8.x as the default, and a plain `flutter pub add flutter3d`
brings 0.8.5. From 1.0.0
they follow strict semver, and the candidate already does: a break waits
for a major, and [SUPPORT.md](SUPPORT.md) says which platforms, backends and
releases are supported.
[`flutter3d_plugin_api`](https://pub.dev/packages/flutter3d_plugin_api) is on
the candidate too, with an API version of its own that breaks more rarely
still, and so are the two platform plugins,
[`pad_input`](https://pub.dev/packages/pad_input) and
[`flutter3d_pointer_lock`](https://pub.dev/packages/flutter3d_pointer_lock),
though neither names a sibling. Four carry the engine's
number and are outside the 1.0 promise, because their signatures carry
types of packages that are themselves before 1.0 or break once a year:
`flame_multiplayer_dashwire` (dashwire), `flutter3d_lints` (the analyzer),
`flutter3d_editor_play` (`vm_service`) and `flutter3d_education_lti`
(pointycastle). To work on the engine itself,
see [Running](#running), [CONTRIBUTING.md](CONTRIBUTING.md) and
[SECURITY.md](SECURITY.md).

The documentation at <https://flutter3d.pleion.dev> has the
[quickstart](https://flutter3d.pleion.dev/quickstart/), guides, tutorials
for three of the four genres, a page for
[laboratories and lessons](https://flutter3d.pleion.dev/education/), and the
generated API reference. [`examples/cookbook`](examples/cookbook) is
thirty-six tasks, one file each. The model editor runs in a browser at
<https://models.pleion.dev>, with its own
[tutorial](https://models.pleion.dev/learn/modeler/).

## A first scene from pub.dev

```bash
flutter create my_scene && cd my_scene
flutter pub add flutter3d:^1.0.0-rc.3 flutter3d_app:^1.0.0-rc.3
flutter pub add dev:flutter3d_build:^1.0.0-rc.3
dart run flutter3d_build:init   # the build hook, the assets line, .gitignore
flutter clean
```

Then a `Scene3D` with a `Model3D` from `assets_src/`, and the two Info.plist
keys on macOS and iOS. The
[quickstart](https://flutter3d.pleion.dev/quickstart/) walks through it, and
what to do after `flutter upgrade`.

**One material type.** In code a surface is drawn with a `RenderMaterial`,
and in a widget tree it is a `Material3D`, which makes one and changes it in
place. Other types in the engine have *material* in their names; the
[glossary](https://flutter3d.pleion.dev/reference/glossary/#materials) says
what each is for and why an application does not draw with any of them.

## An agent in two minutes

The level editor and the model editor are MCP servers too, plain Dart over
stdio, one document per process. Add the package to your project:

```bash
flutter pub add dev:flutter3d_mcp:^1.0.0-rc.3
```

and give your agent's host the two servers:

```json
{
  "mcpServers": {
    "flutter3d-level": {
      "command": "dart",
      "args": ["run", "flutter3d_mcp:editor_mcp", "assets/levels/first.json"]
    },
    "flutter3d-model": {
      "command": "dart",
      "args": ["run", "flutter3d_mcp:model_mcp", "assets_src/crate.f3dproj"]
    }
  }
}
```

A project path that does not exist yet starts a fresh one, so the first
thing to ask for can be "a crate with rounded edges". The model editor's
`view.render` tool hands the agent a picture of what it did, and every edit
either one makes lands in the same undo history a person's would. The
tools are listed in the
[`flutter3d_mcp` README](packages/flutter3d_mcp/README.md).

## What is here

| Package | What it is |
|---|---|
| [`packages/flutter3d`](packages/flutter3d) | The renderer: scene graph, glTF/OBJ/`.f3d` loading, six lighting models, shadows, bloom, skinning, BVH culling, picking. [README](packages/flutter3d/README.md) |
| [`packages/flutter3d_game`](packages/flutter3d_game) | What a game adds to an application: input that has forgotten which device it came from, the run being played, the settings and save screens, and actors and fixtures drawn. [README](packages/flutter3d_game/README.md) |
| [`packages/flutter3d_physics`](packages/flutter3d_physics) | Collision shapes, a broadphase, queries, a character controller and an XPBD cloth solver. Plain Dart, with neither Flutter nor the renderer behind it |
| [`packages/flutter3d_physics_rapier`](packages/flutter3d_physics_rapier) | Rapier as a physics backend: the same bodies, queries, joints and combine rules as `flutter3d_physics`, stepped by rapier3d through `dart:ffi` and held to the same backend checks. Native platforms; the browser is 1.1. [README](packages/flutter3d_physics_rapier/README.md) |
| [`packages/flutter3d_physics_native`](packages/flutter3d_physics_native) | The physics core in C11: rigid bodies, contacts, joints, heat, fire and water stepped natively through `dart:ffi`, and in the browser as WebAssembly built from the same sources. `flutter3d_physics` is its reference |
| [`packages/flutter3d_matter`](packages/flutter3d_matter) | What a world is made of: its gravity, air and wind, the catalogue of physical materials (each number citing its source) and the constants of nature. The physics, the audio and the particles read it; none needs the others to know what the air is. Plain Dart |
| [`packages/flutter3d_game_shooter`](packages/flutter3d_game_shooter) | One genre: monsters, weapons, an inventory, the step order that ties them together, and the weapon held in the hands |
| [`packages/flutter3d_game_platformer`](packages/flutter3d_game_platformer) | A second genre, and the instrument that tests the first: a runner who jumps twice, coins, hazards and checkpoints |
| [`packages/flutter3d_audio`](packages/flutter3d_audio) | Positional audio: attenuation, panning and voice limiting, with a pluggable backend |
| [`packages/flutter3d_audio_core`](packages/flutter3d_audio_core) | The same audio without a backend: attenuation, panning, occlusion and voice limiting, the mixer's buses, and the sounds a game describes. `flutter3d_audio` re-exports it and adds the SoLoud backend. Plain Dart |
| [`packages/pad_input`](packages/pad_input) | A gamepad, read as a snapshot once per frame. Button names are physical positions, because they end up in a player's config file; the web backend is pure Dart. [README](packages/pad_input/README.md) |
| [`packages/flutter3d_pointer_lock`](packages/flutter3d_pointer_lock) | Relative mouse deltas: a method channel on macOS, Windows and Linux under X11, the browser's own Pointer Lock API on the web. Flutter surfaces neither |
| [`packages/flutter3d_samples`](packages/flutter3d_samples) | The Khronos test models, as fixtures rather than as the engine's own assets, so a game built on it carries the decoders and not the 4.1 MB they were checked against |
| [`packages/flutter3d_core`](packages/flutter3d_core) | The renderer with no Flutter SDK behind it, and two libraries it draws from that import on their own: `geometry.dart` (vertex layouts, mesh data, shape generators, tangents, morph targets, ray intersections) and `formats.dart` (`ModelDocument` and its materials, glTF/GLB, OBJ, STL, USDZ, `.f3d`, `.fmat`, and an FBX decoder that refuses with a reason). Plain Dart, so a modeller's document layer or a tool an agent starts can read a mesh or a `.glb` without a window |
| [`packages/flutter3d_hardware`](packages/flutter3d_hardware) | The abstraction over graphics APIs: a device, an encoder, a pass. Its vocabulary is its own and names no API, so a fourth backend changes no user code. Plain Dart |
| [`packages/flutter3d_impeller`](packages/flutter3d_impeller) | The native backend, over `flutter_gpu`: Metal on Apple platforms, Vulkan elsewhere, OpenGL ES where Vulkan is missing. Also where the shader build lives |
| [`packages/flutter3d_webgl`](packages/flutter3d_webgl) | The web backend, over WebGL2. What an ordinary browser build draws through |
| [`packages/flutter3d_webgpu`](packages/flutter3d_webgpu) | The second web backend, over WebGPU. The only one whose shaders are not the same text the others read: its WGSL is translated from the same GLSL through `glslangValidator` and `naga`. A browser build tries it first and falls back to WebGL2; `--dart-define=FLUTTER3D_WEBGPU=false` builds WebGL2 alone. [README](packages/flutter3d_webgpu/README.md) |
| [`packages/flutter3d_cpu`](packages/flutter3d_cpu) | A software rasteriser, built for testing rather than teaching. It gives a second, independent set of reference images and lets the renderer be tested in CI with no GPU |
| [`packages/flutter3d_wgpu`](packages/flutter3d_wgpu) | wgpu-native through `dart:ffi`, as two devices: the compute sidecar, which computes and draws nothing, so a frame's compute step runs on a GPU when the drawing device has no compute; and `WgpuDrawing` (since 1.0.0-rc.3), which draws the engine's WGSL on Vulkan, Direct3D 12 or Metal and shows its frame by copy in a Flutter image. `flutter3d_app` tries it first on Windows and after Impeller on Linux. [README](packages/flutter3d_wgpu/README.md) |
| [`packages/flutter3d_window`](packages/flutter3d_window) | A scene in a window of its own, in plain Dart: GLFW through `dart:ffi` for the window, its keys, mouse and gamepads, and the wgpu device drawing into it. `runWindowed` runs the renderer, the fixed-step loop and the input until the window closes; `dart run` starts it, no Flutter. macOS so far. [README](packages/flutter3d_window/README.md) |
| [`packages/flutter3d_testing`](packages/flutter3d_testing) | Pixel regression tests for a game built on this engine, with no GPU: draw a frame through the software backend and hold it to a reference image. Nothing else on this platform can do it without a real device |
| [`packages/flutter3d_conformance`](packages/flutter3d_conformance) | The contract every backend must pass, as runnable checks rather than a document |
| [`packages/flutter3d_conformance_render`](packages/flutter3d_conformance_render) | A plugin's points in the frame, drawn through the renderer on a backend and checked |
| [`packages/flutter3d_hub`](packages/flutter3d_hub) | A model on models.pleion.dev named in code: the reference `<uuid>@<n>` with an optional checksum, the refusals, the cache policy and the server protocol. Plain Dart; the client that downloads arrives on top of it |
| [`packages/flutter3d_shaders`](packages/flutter3d_shaders) | The GLSL, and the headers an extension package includes |
| [`packages/flutter3d_particles`](packages/flutter3d_particles) | One pool, one draw call, whatever is in it. Plain Dart, so a model can bake a particle system with no window |
| [`packages/flutter3d_elements`](packages/flutter3d_elements) | Water, fire and bodies in the native physics core's world, stepped with nothing that draws them: flames held to bodies until they catch, waters poured over a ground, the game's objects followed in, and plugin elements over the world's heat, water, wind and forces. A server replays it with no renderer; `flutter3d_effects` draws it. Plain Dart |
| [`packages/flutter3d_effects`](packages/flutter3d_effects) | The elements' water and fire, drawn: a lit water surface, a waterfall with its spray, bubbles and froth, flames, smoke, embers and firelight, and a liquid in a vessel |
| [`packages/flutter3d_fields`](packages/flutter3d_fields) | One contract for a 3D grid of quantities the simulation, the renderer and the audio share, and for a solver that says what it reads and writes before it runs. Plain Dart |
| [`packages/flutter3d_openxr`](packages/flutter3d_openxr) | OpenXR on a headset: an `XrSession` over the OpenXR loader for Quest, Android XR and Pico, and SteamVR or Monado on the desktop, with its own C shim and build hook. Built and tested headless; the frame reaches the headset by a copy through host memory. [README](packages/flutter3d_openxr/README.md) |
| [`packages/flutter3d_stereo`](packages/flutter3d_stereo) | Two eyes and a head: the rig, the widget that draws a pair into one frame, and the settings a pair can have. A phone in a holder today, a headset when there is one |
| [`packages/flutter3d_app`](packages/flutter3d_app) | What every application repeats: which of the five backends `openDevice()` opens, the frame surface and clock, widgets in the scene, a level loaded into a scene, and storage |
| [`packages/flutter3d_game_racing`](packages/flutter3d_game_racing) | A third genre: a car simulated as a sphere, a circuit read from a spline, lap timing and a ghost |
| [`packages/flutter3d_game_strategy`](packages/flutter3d_game_strategy) | A fourth genre, and the first without a protagonist: ground made of samples, a crowd that takes orders and shoves itself apart, flow fields shared by destination, an economy, a fight, fog a side has to walk into, and a policy that plays a side without a mouse |
| [`packages/flutter3d_level_scene`](packages/flutter3d_level_scene) | A level document turned into a scene: brushes into meshes, the level's materials, lights, probes, decals, mirrors and screens into nodes. The application's level loader and the editor both stand on it. Plain Dart |
| [`packages/flutter3d_editor_core`](packages/flutter3d_editor_core) | The level editor with the editor taken out: the document being selected in, nudged, undone and written back, the handles a pointer hits, the palette a level builds out of itself, and the project a template becomes. Plain Dart, so a linter or a service can depend on it |
| [`packages/flutter3d_editor_play`](packages/flutter3d_editor_play) | Play from a level editor: the game a level belongs to run with `flutter run --machine`, reloaded, restarted and stopped, and handed a level saved while it runs without starting over |
| [`packages/flutter3d_mcp`](packages/flutter3d_mcp) | The editors offered to an agent over MCP on stdio, one document per process: the level editor's own commands (`editor.dart`, `dart run flutter3d_mcp:editor_mcp`), the modeller's — 154 tools, `view.render` among them, which hands the agent a picture of what it did (`model.dart`, `:model_mcp`) — and the kit every server here shares (`kit.dart`): a tool paired with its handler, answers that refuse without failing, and a loopback HTTP transport. Plain Dart |
| [`packages/flutter3d_editor_widgets`](packages/flutter3d_editor_widgets) | The controls the modeller and the level editor share instead of each keeping a copy: number, colour, range, enum and texture fields and the row they assemble into, over one theme |
| [`packages/flutter3d_mesh`](packages/flutter3d_mesh) | The mesh a modeller edits, with the topology still in it: faces of any valency, half-edges that know their twin, and the operations that change them. Plain Dart. [README](packages/flutter3d_mesh/README.md) |
| [`packages/flutter3d_model_core`](packages/flutter3d_model_core) | The headless half of the model editor: the project of objects, the sealed command every edit is one of, the history that takes them back, what it refuses to export, and the rig algorithms it runs: bone-name mapping, retargeting with a foot lock, automatic skin weights |
| [`packages/flutter3d_sim_mcp`](packages/flutter3d_sim_mcp) | A level an agent can play without seeing it, and a second server that says why a frame is wrong: one pixel's HDR value, the passes that ran, a scan for NaN |
| [`packages/flutter3d_plugin_api`](packages/flutter3d_plugin_api) | What a plugin is written against: its manifest, the host and its registries, the loop's phases, the event bus and what a step publishes. Its own API version, over `flutter3d_foundation` alone |
| [`packages/flutter3d_foundation`](packages/flutter3d_foundation) | The values every package speaks, under all of them: the exception roots, `WorldPosition`, `LinearColor`, the file envelope, `Registration` and the portable maths a step calls. Depends on `vector_math` and nothing else |
| [`packages/flutter3d_plugin_runtime`](packages/flutter3d_plugin_runtime) | Plugins loaded while a game runs: data plugins read from a `.f3dplugin` document, and sandboxed Wasm modules on a deterministic interpreter, held to the permissions the application granted |
| [`packages/flutter3d_lints`](packages/flutter3d_lints) | Analyzer rules for code inside a fixed step, for code outside this repository: no wall clock, no unseeded `Random`, no `dart:math` transcendental where `Portable` gives one answer everywhere |
| [`packages/flutter3d_post`](packages/flutter3d_post) | Post-processing as plugins, one library per family: `light`, `shading`, `reflections`, `atmosphere`, `motion` and `style`. Each effect is the switch of its own render step, and `standard.dart` installs all six and leaves the frame exactly as it was |
| [`packages/flutter3d_game_kit`](packages/flutter3d_game_kit), [`flutter3d_game_physics`](packages/flutter3d_game_physics), [`flutter3d_game_ui`](packages/flutter3d_game_ui), [`flutter3d_camera`](packages/flutter3d_camera) | The parts of the demos another game would use, a library each. Gameplay: reactions, the soundtrack, the ghost, seeded levels and the world; and, apart because they build the native physics core, the ragdoll, wrecks, party sessions and the elements heard. Around the game: photo mode, capture, screens, the HUD, touch and access. And the virtual cameras the genres' own cameras are presets of. The demos use them and keep only what is theirs |
| [`packages/flutter3d_sim`](packages/flutter3d_sim) | The simulation with no Flutter in it: `EngineLoop` and its event bus, the fixed step, the level format, entities, navigation, saves, replays and the portable arithmetic that makes a run reproduce on another machine |
| [`packages/flutter3d_net`](packages/flutter3d_net), [`flutter3d_net_webrtc`](packages/flutter3d_net_webrtc) | Rollback netcode for two peers over `flutter3d_sim`, with the network behind one interface, and that interface over a WebRTC data channel |
| [`packages/flutter3d_build`](packages/flutter3d_build), [`flutter3d_build_hooks`](packages/flutter3d_build_hooks) | The build hook: model and texture sources converted into what the engine loads, on every build, with a content-hash cache, and `lib/plugins.g.dart` written from the dependencies that are plugins. A package's own hook compiles its materials through `flutter3d_build_hooks`, which brings none of the rest |
| [`packages/flutter3d_education`](packages/flutter3d_education) | Virtual laboratory simulations a server can replay with no Flutter SDK, the pendulum the first (`lab.dart`), the experiment document and a lesson's steps. The chemistry bench is its example. Plain Dart |
| [`packages/flutter3d_education_lti`](packages/flutter3d_education_lti) | LTI 1.3 launch and xAPI reporting for a lesson in a learning platform: OIDC login, `id_token` checked against the platform's keys, grades back, statements out. A package of its own, so what reads an experiment carries no cryptography. Plain Dart |
| [`packages/flutter3d_viewer_kit`](packages/flutter3d_viewer_kit) | A product, BIM or CAD viewer's tools over a scene: measurements that snap to corners and edges, an exploded view, an element tree that hides and isolates, sections, camera bookmarks, a transform gizmo and a navigation cube. Plain Dart. [README](packages/flutter3d_viewer_kit/README.md) |
| [`packages/flutter3d_voxel`](packages/flutter3d_voxel) | A world of blocks: chunks over a seeded terrain, edits saved as deltas against the seed, greedy meshes to draw, greedy boxes to collide with on either physics backend, and a navigation mesh baked again only where an edit landed. Plain Dart. [README](packages/flutter3d_voxel/README.md) |
| [`packages/flame_flutter3d`](packages/flame_flutter3d), [`flame_flutter3d_audio`](packages/flame_flutter3d_audio) | A bridge to the Flame engine: Flame draws its layer and flutter3d its own, with transforms, lifecycle, physics contacts, input and actors kept in step between them; and the audio scene as a Flame component |
| [`packages/flame_multiplayer`](packages/flame_multiplayer), [`flame_multiplayer_dashwire`](packages/flame_multiplayer_dashwire) | Play over a network for a game: rooms of two to eight, rollback in step, an authoritative server with predicting clients, turns, ghosts and spectators from the tape; and a dashwire connection as its wire |
| [`packages/flutter3d_demo_content`](packages/flutter3d_demo_content) | What the demo games are made of and the engine is not: the shooter's roster, crypt and staging, and the strategy map's water, fire and stones. Not published |
| [`apps/flutter3d_demo_dungeon`](apps/flutter3d_demo_dungeon) | The shooter, and a headless test that plays it to the exit. Desktop, web, Android and iOS |
| [`apps/flutter3d_demo_platformer`](apps/flutter3d_demo_platformer) | The second game: third person, two jumps and a dash, and no line of the engine changed to allow it. Desktop, web, Android and iOS |
| [`apps/flutter3d_demo_racing`](apps/flutter3d_demo_racing) | The third game: a circuit, three rivals and the lap you drove before, drawn beside the one you are driving |
| [`apps/flutter3d_demo_strategy`](apps/flutter3d_demo_strategy) | A map, two sides and a match played to a finish, with a headless test that plays the recording back. Desktop, web, Android and iOS |
| [`apps/flutter3d_demo_arcade`](apps/flutter3d_demo_arcade) | Meteor Yard: a top-down ship over a 3D yard, with Flame drawing the ship and the bots and every bridge in `flame_flutter3d` doing real work at once |
| [`apps/flutter3d_demo_river`](apps/flutter3d_demo_river) | River Sortie: a jet up a river that never ends, a Flame game from end to end with flutter3d drawing it and doing nothing else. macOS, web, Android and iOS |
| [`apps/flutter3d_demo_sandbox`](apps/flutter3d_demo_sandbox) | A first-person sandbox on `flutter3d_voxel`: walk the hills, dig a block out, put one back from a hotbar of four, and find the world as you left it on the next launch |
| [`apps/flutter3d_demo_hollow`](apps/flutter3d_demo_hollow) | Cobble Hollow, a stone-age valley: a car on stone rollers, a long-necked crane at the quarry, a river over a waterfall into a lagoon with rafts on it, and a volcano whose red-hot bombs lodge in the thatch and set the village alight. Desktop, web, Android and iOS |
| [`apps/flutter3d_demo_reef`](apps/flutter3d_demo_reef) | Wreck Reef, a dive: a reef and a sunken ship under a sea lit through its own surface, a current, air that runs out faster the deeper the breath, and finds brought up by bags of air that swell as they rise. Desktop, web, Android and iOS |
| [`apps/flutter3d_editor`](apps/flutter3d_editor) | A level editor that reads the same documents the games do, and writes projects from templates |
| [`apps/flutter3d_modeler`](apps/flutter3d_modeler) | The model editor: mesh editing, materials and a texture graph, UV, sculpting, retopology, texture painting, rigging and animation, simulation and LOD over one project document, with undo that records who made each change. On macOS and in a browser, where it is <https://models.pleion.dev> |
| [`apps/flutter3d_lesson_viewer`](apps/flutter3d_lesson_viewer), [`flutter3d_stereo_lesson_viewer`](apps/flutter3d_stereo_lesson_viewer), [`flutter3d_lab_pendulum`](apps/flutter3d_lab_pendulum) | The lessons: a level document with steps in it, played flat or as a stereo pair, and the pendulum laboratory a student runs |
| [`apps/flutter3d_lab_incident`](apps/flutter3d_lab_incident) | A recorded incident on an operator's own panel: a `DataSourceTrace` an engineer scrubs between named moments, replayed from a recording rather than read from a live feed |
| [`apps/flutter3d_showcase`](apps/flutter3d_showcase) | Every capability of the engine on a page of its own, with the version it appeared in, a guide that builds it and the source that runs. Its web build is <https://flutter3d.pleion.dev/showcase/> |
| [`apps/flutter3d_playground`](apps/flutter3d_playground) | A level or a prefab document typed as JSON and drawn beside the text as it changes, with what stops it drawing said under it. The site's [playground](https://flutter3d.pleion.dev/playground/) |
| [`packages/flutter3d_app/example`](packages/flutter3d_app/example) | The smallest application on the engine: a lit cube you can turn. What a project that is not a game starts from |
| [`packages/flutter3d_game/example`](packages/flutter3d_game/example) | A level you can walk around, with no genre in it: what a new game starts as, and the source the editor's templates are generated from |
| [`packages/flutter3d/example`](packages/flutter3d/example) | The engine's own demo: a model browser with every feature switchable |

The package boundaries carry weight. `flutter3d_sim` depends on neither
`flutter3d` nor Flutter, because simulation, input and collision have nothing to
say about how a frame is drawn. The same cut runs the other way, and a genre is
a package too. `flutter3d_game_shooter` holds what only a shooter wants, so a
platformer or a racing game inherits none of its vocabulary, and three of the
scans in `tool/structure.dart` enforce that rather than leaving it to habit.
This split is what lets a plain unit test reach the parts that fail quietly: a
collision that passes through a wall once in a thousand steps, a jump that is a
different height on a faster monitor, a press swallowed at a low frame rate.
`flutter3d_app` is where a level meets the renderer for any application, and
`flutter3d_game` is where a game's simulation does; an application supplies only
what its own game looks like. No other package hands on another's API to save
an import: a file that names `CollisionWorld` is in a package that depends on
`flutter3d_physics`, or on the facade, and `tool/structure.dart` checks that
too.

## Coming from 0.8

From 0.8 to this release the API changed in 3306 places, 387 of them left
to you; 392 are backend internals no application called. One command does the rest:

```bash
dart pub global activate flutter3d_build 1.0.0-rc.4
dart pub global activate flutter3d_lints 1.0.0-rc.4
dart pub global run flutter3d_build:migrate --dry-run path/to/your_game
```

It moves your constraints, runs `dart fix` with the fix data every package
ships, and applies the rewrites that need the resolved code. Whatever needs a
decision from you gets a TODO with a link. The
[migration guide](https://flutter3d.pleion.dev/reference/migrating-to-1.0/)
lists every change and how each one is carried out.

## Running

A [pub workspace](https://dart.dev/tools/pub/workspaces), so one resolve covers
everything:

```bash
flutter pub get

# The games build their own shader bundle through hook/build.dart, as any
# project `flutter3d init` set up does. This one is the bundle
# flutter3d_impeller ships for an application without the hook; it is
# gitignored, tied to the SDK that built it, and the structure rules refuse it
# when it is older than a shader. Run it after a Flutter upgrade or a shader
# edit.
(cd packages/flutter3d_impeller && ./tool/build_shaders.sh)

# The second bundle: the one the engine demo loads at runtime rather than links.
# The demo's pubspec declares it as an asset, so without this the demo and the
# golden set stop at "No file or variants found for asset" before anything runs.
(cd packages/flutter3d/example && ./tool/build_shaders.sh)

# The shooter
(cd apps/flutter3d_demo_dungeon && flutter run -d macos)

# The platformer
(cd apps/flutter3d_demo_platformer && flutter run -d macos)

# The racing game
(cd apps/flutter3d_demo_racing && flutter run -d macos)

# The engine demo
(cd packages/flutter3d/example && flutter run -d macos)
```

In a browser it is the same command with a different device. The hook writes
the bundle's WebGL2 section for the browser to compile, and its WebGPU section
where `glslangValidator` and `naga` are installed. A browser build tries WebGPU first and falls back to WebGL2 where the browser
has no adapter to give. WebGPU became the default in 1.0.0, once its golden set
held every scene the other backends hold. A build that wants WebGL2 alone
passes `--dart-define=FLUTTER3D_WEBGPU=false`. That saves the 376,649 bytes of
`main.dart.js`, measured on the strategy demo, that carrying both backends
costs.

```bash
(cd apps/flutter3d_demo_dungeon && flutter run -d chrome)

# What the demos are published as (site/tool/demos.sh): WebAssembly with the
# JavaScript beside it, which the bootstrap picks where WasmGC is missing.
# The tests compile with dart2js, so tool/web_demo_check.py opens the shipped
# build in a browser and fails on what its first frames throw.
(cd apps/flutter3d_demo_dungeon && flutter build web --wasm --release)
python3 tool/web_demo_check.py --build apps/flutter3d_demo_dungeon/build/web
```

Flutter GPU and Impeller are enabled per application through `Info.plist`,
so every app in this repository sets `FLTEnableFlutterGPU` and
`FLTEnableImpeller` for itself. A new one that skips them still opens, and
draws through the software rasteriser under a banner saying the GPU backend
would not start; `flutter3d doctor` names the key that is missing. Neither
setting means anything to a browser build.

## Tests

```bash
tool/ci.sh          # everything a machine can check: shaders, analyze, all tests
```

Or one package at a time:

```bash
(cd packages/flutter3d_game && flutter test)
(cd packages/flutter3d_physics && dart test)   # plain Dart, no Flutter needed
```

There are 17793 tests across 66 packages and 17 applications. The
only ones that need a GPU are the Impeller half of the golden set. The other
half is rendered by the software backend, which is what makes 130 scenes
checkable in a headless run. The wgpu drawing device is checked headless
too, on Linux through Mesa's lavapipe (Mesa 26 or later): its contract
suite, and its golden set held per scene to Impeller's
(`flutter3d_app/test/wgpu_parity_test.dart`), in the refchain host's `test`
stage ([.refchain/README.md](.refchain/README.md)).

Several steps run in a browser. `flutter test --platform chrome` covers the two
web backends, `flutter3d_app`'s browser half and the browser half of
`flutter3d_pointer_lock`, and one step compiles a game to WebAssembly, since a platform
counts as supported here only if its build actually runs. The WebGPU backend
gets something from this that no other backend does: Chrome has a real WebGPU
device inside `flutter test`, so the WebGPU conformance run is a test rather
than an application somebody watches.

[ARCHITECTURE.md](ARCHITECTURE.md), section 13, describes how the tests are
written: three complete independent golden sets rather than one, a fourth
part-recorded for WebGPU, and why every new test is written by breaking the
thing it covers.

## Channel

The repository builds on Flutter 3.50 stable (every package asks for 3.50.0
or newer, and CI runs 3.50.2), and the list of what that
channel costs has kept getting shorter. Mip levels and instancing both arrived,
and both are now used: a mip chain is built on the CPU and uploaded level by
level because `flutter_gpu` has no `generateMipmap`, and instanced draws carry
mesh particles. Rendering into a mip level came with them. `ColorTarget.mipLevel`
names a face and a level, and the environment map is prefiltered through it.
Compressed pixel formats are here too: the BC, ETC2 and ASTC families are in
`TextureFormat`, every backend answers `supportsTextureFormat` for itself, and
a KTX2 that arrives is read. `dart run flutter3d_build:convert` writes them:
`--textures bc` gives BC1, or BC3 where there is alpha, `etc2` gives ETC2,
and `universal` and `auto` choose per device family; the ASTC encoder is in
`flutter3d_core` beside them.

One entry is left on the list: compute passes, and with them GPU particles,
GPU skinning, GPU culling and indirect draw. It is recorded in
[ARCHITECTURE.md](ARCHITECTURE.md), section 2, and it is still the reason
several things are built the way they are rather than the obvious way.

The upgrade also fixed `setDepthWrite(false)`, which did nothing until 3.47.
Before that, additive particles occluded each other on two backends out of
three, and the software backend mirrored the bug on purpose so the two would
stay comparable. `ARCHITECTURE.md` §7 keeps that story because the lesson still
applies.

### Editing a shader

A stale bundle fails with `failed to bind texture`, not with a shader behaving
oddly. The renderer binds a slot that the new GLSL declares and the compiled
binary has not got, and binding a slot a compiled shader does not have takes
the frame down. The message names nothing that leads back to the file that was
edited.

So `dart run tool/structure.dart` checks it: one of its 182 rules compares
the bundle against the sources it was built from and says which of them are
newer. The rule skips when there is no bundle at all, which is every fresh
checkout and every CI run. `impellerc` is not there to build one, and a rule
demanding it would be red on the machines least able to do anything about it.

Both web backends work the other way and need no such rule: their translations
are checked in, and CI regenerates each and fails on the diff. The WebGPU
translation takes a longer route, from the same GLSL through `glslangValidator`
and then `naga` into WGSL, so the diff also catches a different compiler on the
machine.

## Skills for whatever is writing the code

30 of the 65 published packages ship agent skills: what each one's API is for,
the mistakes it has already paid for, and the boundaries a scan holds it to. A project that depends
on any of them installs the ones it wants:

```bash
dart run skills@ get          # reads the skills/ of every dependency
```

They travel in the published archive, so an agent working in your game reads
them where it looks rather than out of a version-stamped pub cache directory it
has no way to name. Each skill directory is named for the package it comes from,
which the [`skills`](https://pub.dev/packages/skills) CLI requires and a
structure rule here checks. A skill directory named otherwise is installed for
nobody, and nothing reports it.

## Contributing

The conventions here differ from the usual ones. Tests are written by breaking
the thing they cover, architecture is held by scans rather than by review, and
levels, models and templates are generated rather than edited. All of it is in
[CONTRIBUTING.md](CONTRIBUTING.md), and `bash tool/ci.sh` is the contract.

- [CONTRIBUTING.md](CONTRIBUTING.md): how to build, test and send a change
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md): Contributor Covenant 2.1
- [SUPPORT.md](SUPPORT.md#where-to-ask-and-when-to-expect-an-answer): where to ask,
  and a first answer within three working days
- [SECURITY.md](SECURITY.md): report privately, not in an issue
- [ARCHITECTURE.md](ARCHITECTURE.md): how the system is put together, and why

## Licence

MIT. See [LICENSE](LICENSE).

Third-party material keeps its own terms. [LICENSES.md](LICENSES.md) lists
all of it, and the `LICENSES.md` beside each asset records its author,
source, licence and what was changed. Most of it is CC0 or a test fixture no
application ships. Three things do reach a built application, and that file
says what an application that ships them owes.
