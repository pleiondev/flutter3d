---
description: A 3D engine on Flutter GPU, a game layer on top of it, and six games built from both, four genres and two Flame games drawn in 3D.
---

<p class="hero-kicker">A 3D engine on Flutter GPU</p>

# Six games, one engine, no edits in between

flutter3d is a renderer, a game layer, and six games built on them: a shooter, a platformer, a racing game and a strategy game, each with a genre package of its own, and two Flame games drawn in 3D, Meteor Yard and River Sortie. The platformer and the racer were built without changing a line in the shooter's engine packages.

It is a game engine first. The same fixed step, probes and time source carry a virtual laboratory or a device's digital twin, and `flutter3d_education` carries a lesson into a learning platform over LTI 1.3: [laboratories and lessons](/education/) has the pendulum and the chemistry bench.

**Playable right now, in this browser:** [the shooter](/shooter/demo/) · [the platformer](/platformer/demo/) · [the racing game](/racing/demo/) · [the strategy game](/strategy/demo/) · [Meteor Yard](/arcade/demo/) and [River Sortie](/river/demo/), two Flame games drawn in 3D. **Or try every capability, one page each, with live controls:** [the showcase](/showcase/). **What changed in each release**, with a link to the page that shows it: [the changelog](/changelog/).

<div class="frameband">
  <p class="frameband-label"><span>One frame, as this engine encodes it</span><span>one command buffer per pass</span></p>
  <div class="frameband-track">
    <div class="pass hdr"><b>shadow</b><span>3 cascades<br>linear depth</span></div>
    <div class="pass hdr"><b>opaque</b><span>sorted by<br>pipeline</span></div>
    <div class="pass hdr"><b>transparent</b><span>back to front<br>no depth write</span></div>
    <div class="pass hdr"><b>bloom</b><span>half-size chain<br>blur between</span></div>
    <div class="pass ldr"><b>composite</b><span>tonemap<br>exposure, sRGB</span></div>
    <div class="pass ldr"><b>overlay</b><span>debug lines<br>view model</span></div>
  </div>
  <p class="frameband-foot">The first four render into <code>r16g16b16a16Float</code>. Metal allows one open encoder per command buffer and flutter_gpu cannot end a render pass, so each pass gets its own command buffer, submitted in order.</p>
</div>

## Status

| | |
|---|---|
| Platforms | macOS and the browser are supported and exercised; Android is played on a real handset (Impeller Vulkan, touch controls), and a Galaxy A55 plays three demos every night; iOS runs clean in the simulator on Metal; CI builds for Windows, where nobody has played a game yet, and runs every suite on Linux, where a game draws through the software rasteriser. [SUPPORT](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md) has the table |
| Published | All 65 packages go to [pub.dev](https://pub.dev/publishers/pleion.dev/packages). They go out together as the release candidate `1.0.0-rc.3`, the two platform plugins included, so any `^1.0.0-rc.3` resolves against every other and admits 1.0.0 when it follows. Four whose signatures carry pre-1.0 types (`flame_multiplayer_dashwire`, `flutter3d_lints`, `flutter3d_editor_play`, `flutter3d_education_lti`) carry the same number outside the 1.0 promise. Until 1.0.0, pub.dev's default is still 0.8.x, so ask for the constraint by name |
| Stability | Strict semver from 1.0.0, and the candidate already keeps it: every public name is in a committed snapshot, and a break waits for a major. [What 1.0 is](/reference/what-1.0-is/) |

## Where to start

<ul class="cards">
  <li><a href="/quickstart/">
    <span class="card-kind">15 minutes</span>
    <h3>Quickstart</h3>
    <p>A new Flutter app, two packages from pub.dev, and a model on screen that you can turn.</p>
  </a></li>
  <li><a href="https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook">
    <span class="card-kind">Recipes</span>
    <h3>Cookbook</h3>
    <p>Thirty-six tasks, one file each: a GLB with a buy button, a level with physics, a twin fed by REST, a pendulum with a slider.</p>
  </a></li>
  <li><a href="/education/">
    <span class="card-kind">Laboratories</span>
    <h3>Labs and lessons</h3>
    <p>A pendulum timed against its series, a chemistry bench, and lessons a learning platform launches over LTI.</p>
  </a></li>
  <li><a href="/first-project/">
    <span class="card-kind">An afternoon</span>
    <h3>Your first project</h3>
    <p>Scaffold one from the editor's template, run it, edit its level, change how it feels.</p>
  </a></li>
  <li><a href="/core/">
    <span class="card-kind">Engine</span>
    <h3>Core</h3>
    <p>The renderer, the scene graph, geometry, assets, the fixed step and collision.</p>
  </a></li>
  <li><a href="/modeler/">
    <span class="card-kind">Tool · in progress</span>
    <h3>Modeler</h3>
    <p>Import, clean up, rig, pose and light a model: ten modes over one document of commands, which an agent can drive through the same doors a person uses.</p>
  </a></li>
  <li><a href="/shooter/demo/">
    <span class="card-kind">Genre · playable</span>
    <h3>Shooter</h3>
    <p>Weapons, hitscan and projectiles, monsters that path around corners, an inventory, locked doors.</p>
  </a></li>
  <li><a href="/platformer/demo/">
    <span class="card-kind">Genre · playable</span>
    <h3>Platformer</h3>
    <p>A double jump with coyote time, wall slides, ice and conveyors, springs, checkpoints.</p>
  </a></li>
  <li><a href="/racing/demo/">
    <span class="card-kind">Genre · playable</span>
    <h3>Racing</h3>
    <p>A track as a measured curve, a tire that falls away past its peak, laps that cannot be cheated, AI drivers and ghosts.</p>
  </a></li>
  <li><a href="/strategy/demo/">
    <span class="card-kind">Genre · playable</span>
    <h3>Strategy</h3>
    <p>A crowd on a hillside, fog that belongs to one side, a pointer answered by pixel, and a bot that gives its orders through the same handles you do.</p>
  </a></li>
  <li><a href="/arcade/demo/">
    <span class="card-kind">Flame · playable</span>
    <h3>Meteor Yard</h3>
    <p>A Flame game over a 3D yard: one clock, 3D contacts as Flame collisions, Flame's joystick, and bots to ram head on.</p>
  </a></li>
  <li><a href="/river/demo/">
    <span class="card-kind">Flame · playable</span>
    <h3>River Sortie</h3>
    <p>A jet up a river that never ends, after River Raid: five levels with a task each, targets that sink, spin down or go up in flames, and cartridge-style sound.</p>
  </a></li>
</ul>

All six run in a browser, on WebGPU where the browser hands out an adapter and on WebGL2 where it does not, and are embedded on their demo pages. The racing game was the holdout, at well under a frame a second for months, and [its demo page keeps the hunt](/racing/demo/). The cost turned out to be a cube shadow atlas sized from the sun's setting: four hundred megabytes of texture on a platform with less, which no reduction in frame size could touch.

## An agent in two minutes

The level editor and the model editor are MCP servers, plain Dart over stdio, one document per process. Add `flutter3d_mcp` to a project with `flutter pub add dev:flutter3d_mcp:^1.0.0-rc.3`, and give your agent's host the two servers:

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

A project path that does not exist yet starts a fresh one, so the first thing to ask for can be a model. The model editor's `view.render` tool hands the agent a picture of what it did, and an edit made by an agent lands in the same undo history as one made by hand.

## The package split

66 packages in all. The diagram shows the ones an application stands on, and each boundary in it is a rule that a check enforces.

```mermaid
flowchart TB
  subgraph app["applications"]
    dungeon["apps/flutter3d_demo_dungeon<br>the shooter"]
    platformer["apps/flutter3d_demo_platformer<br>the platformer"]
    racing["apps/flutter3d_demo_racing<br>the racing game"]
    editor["apps/flutter3d_editor<br>the level editor"]
    gameSeed["flutter3d_game/example<br>the game scaffold"]
  end

  subgraph genre["genres: vocabulary"]
    shooter["flutter3d_game_shooter<br>weapons, monsters, inventory"]
    plat["flutter3d_game_platformer<br>runner, springs, surfaces"]
    race["flutter3d_game_racing<br>track, car, tire, lap"]
  end

  subgraph layer["the application layer"]
    appLayer["flutter3d_app<br>backend choice, surface, level loading, storage"]
    game["flutter3d_game<br>input, the run, the screens, actor visuals"]
  end

  subgraph draw["drawing"]
    f3d["flutter3d<br>renderer, scene, assets"]
    gfx["flutter3d_hardware<br><b>the HAL</b>"]
    impeller["flutter3d_impeller<br>flutter_gpu"]
    webgl["flutter3d_webgl<br>WebGL2"]
    cpu["flutter3d_cpu<br>software"]
  end

  subgraph sim["simulating, no GPU"]
    simp["flutter3d_sim<br>step, input, levels, actors, ECS<br><i>no Flutter at all</i>"]
    physics["flutter3d_physics<br>shapes, sweeps, controller"]
  end

  dungeon --> shooter & game
  platformer --> plat & game
  racing --> race & game
  editor --> appLayer
  gameSeed --> game
  shooter --> simp
  plat --> simp
  race --> simp
  game --> appLayer
  appLayer --> f3d & simp
  f3d --> gfx
  impeller --> gfx
  webgl --> gfx
  cpu --> gfx
  simp --> physics
```

The rest are left out of the diagram on purpose, because none of them changes what an app may know. Three of them are worth naming: `pad_input` and `flutter3d_pointer_lock` are gamepad and mouse capture, read once per frame by `flutter3d_game`, and `flutter3d_conformance` is test-only: it is what a backend has to pass before it can appear in the table below. `flutter3d_app` makes one decision of its own, which device to open (web or native at compile time, and which backend on each side at run time), so the conditional import an app needs is written once and not per project. [Assembling an application](/core/session/) walks through all of it with the real code that uses them. The rules the diagram states live outside any package, in `tool/structure.dart`: 179 checks that read source text and run before a build.

Three of those rules hold the picture up:

- **`flutter3d_game` does not depend on `flutter3d`.** Simulation, input and collision say nothing about how a frame is drawn. That is what lets the failures which never show up in a screenshot be reached from a plain unit test: a collision that passes through a wall once in a thousand steps, a jump that is a different height on a faster monitor, a press swallowed at a low frame rate.
- **A genre is a package.** `flutter3d_game_shooter` holds what only a shooter wants, so a platformer inherits none of its vocabulary. Two rules check it: no package outside a genre may import one, and none may *say* a genre word, because `oneWay`, `ammo` and `lapTime` import nothing and are the same leak.
- **The engine names no graphics API.** `flutter3d` is written against a hardware abstraction layer, `flutter3d_hardware`, and five backends implement it. The check runs in both directions: the engine may not name `flutter_gpu`, and the layer may not name Flutter.

The application layer exists because the first two rules leave nowhere else for one mapping to live. Level geometry has to become mesh nodes and an actor has to get a visual, while the game rules must not learn what a mesh is and the renderer must not learn what a monster is. `flutter3d_app` loads a level into a scene and `flutter3d_game` gives actors and fixtures their visuals, so those two packages are the only ones allowed to know both sides.

## One HAL, five backends

The renderer talks to a hardware abstraction layer and never to a graphics API. Five packages implement that layer; `flutter3d_wgpu` also carries the compute sidecar beside Impeller.

| Backend | Runs on | Status |
|---|---|---|
| `flutter3d_impeller` | `flutter_gpu`: Metal on Apple platforms, Vulkan elsewhere, OpenGL ES where Vulkan is missing | Complete for drawing. Every game ships on it. No compute until the supported Flutter stable carries flutter_gpu's compute pass |
| `flutter3d_webgl` | WebGL2, in the browser | The fallback where a browser hands out no WebGPU adapter. Runs all six games, slower, and the four genre games at a fixed resolution. The racing game was the holdout for months and drives now; the cost was a cube shadow atlas sized from the sun's setting, not the frame |
| `flutter3d_cpu` | Nothing. It rasterises in Dart | Complete for the golden set. A dev dependency of every game, `flutter3d_app`'s last resort, and the last place a compute step can run |
| `flutter3d_webgpu` | WebGPU, in a browser that has an adapter | The browser default. Draws, computes, and answers the whole conformance suite against a live device, naming each capability it declines |
| `flutter3d_wgpu` | wgpu-native: Vulkan on Linux and Android, Direct3D 12 on Windows, Metal on Apple platforms | Since rc.3 it draws as well as computes: offered on Linux and Windows after Impeller, with a golden set of its own recorded on Metal and both eyes in one pass where the application builds it with multiview |

`flutter3d_conformance` is the suite a backend has to pass before it belongs in this table: clears that cover the whole attachment, upload and readback row order, HDR renderability, shader stage linking. It runs against all four, including Impeller through `packages/flutter3d_impeller/tool/conformance.sh`, which is what the harness for Impeller has to be, since Flutter GPU requires Impeller and a headless `flutter test` cannot give it one. WebGPU is the opposite case and the easiest of the four: Chrome has a real WebGPU device inside `flutter test`, so the suite is an ordinary test file there.

`flutter3d_app`, the assembly-layer package, picks which of these an application gets. It tries Impeller first on every native build and only reaches for the CPU backend at runtime, if Impeller throws. In a browser it tries WebGPU first and opens WebGL2 where no adapter is handed out; `--dart-define=FLUTTER3D_WEBGPU=false` builds WebGL2 alone. A compute step is placed the same way, by `ComputeExecutors`: on the drawing device when it computes (WebGPU), on the `flutter3d_wgpu` sidecar beside Impeller on a native build, and on the CPU last, with the frame told where it ran. [Assembling an application](/core/session/) documents those fallbacks.

<div class="why">
<p><strong>WebGPU is the browser default, and leaving it out is a number.</strong> Whether <code>navigator.gpu</code> hands out an adapter depends on the browser, the driver and the machine's blocklist, so finding out means trying, and code that can try is code dart2js ships. Measured on the strategy demo, <code>flutter build web --release</code> writes 2,529,865 bytes of <code>main.dart.js</code> with WebGL2 alone and 2,906,514 with both: <strong>376,649 bytes, 14.9%</strong>, for a second backend a build may never open. WebGPU became the default once its golden set held every scene the other backends hold, so the probe changes nothing a game draws. A game served where WebGL2 is all its players have can still save the bytes with <code>--dart-define=FLUTTER3D_WEBGPU=false</code>.</p>
</div>

An application names a backend in its pubspec and hands the device to `Renderer.create`. Moving between backends is that line and one constructor call.

Each backend exists for a different reason. Impeller is the production one. WebGL2 answers whether the HAL is a real seam or only a description of Impeller, because a fake backend can only show that an interface is callable, never that it is implementable. The CPU rasteriser shares no driver, shading language or command buffer with either of the others, so agreement with it means more than agreement between two GPU backends would. WebGPU is the first one whose *shaders* are not the same text (WGSL instead of GLSL, translated by a second toolchain), which asks a different question again: whether the shader half of the contract is a seam too.

[How the HAL is put together](/core/architecture/#the-hal) · [Writing a backend](/core/backends/)

## What is in the box

| | |
|---|---|
| Rendering | Six built-in lighting models as pre-built shaders, and a plugin's own models and materials compiled from `.f3dmat` when the app builds. HDR pipeline with tone mapping and exposure, bloom from a half-size chain, cascaded directional shadows with PCF, point-light shadows with a static half baked once, instanced batches, precomputed visibility and baked lightmaps with bounces for brush levels, screen-space reflections, fog, 4× MSAA, wireframe (Impeller only: the WebGL and software backends decline it, and the frame says so through `FrameResult.wireframeDeclined`) |
| Geometry | Surfaces of revolution as the base generator, `MeshData` and `MeshBuilder`, custom vertex layouts, tangent generation with Lengyel's method |
| Assets | glTF 2.0 / GLB, Wavefront OBJ, and `.f3d`, the engine's own container. Decoding on a background isolate, a reference-counted cache |
| Animation | All three glTF interpolations, skinning with 64 joint matrices, an `AnimationPlayer` with crossfades, transport and once/loop/ping-pong |
| Scene | Version-stamped nodes, a BVH shared by culling and picking, LOD groups by screen coverage, orbit and follow cameras, CPU raycasting |
| Simulation | A fixed step with interpolation, device-agnostic input with latched edges, a level format with a validator, holes blown in its walls, mechanisms, actors and brains, a navigation grid with flow fields and an automap drawn from it, an ECS, snapshots, demos that replay a run exactly, a rewind buffer for a kill camera |
| Compute | One `ComputeStep` in the frame graph, its kernel written once in the kernel language (a material's `compute` block is lowered to it) and run where the hardware layer puts it: on the drawing device, on the `flutter3d_wgpu` sidecar over wgpu-native, or on the CPU, and the conformance kernels give the same bytes on each. Nothing above the hardware layer chooses among them. The physics core's water, particles, debris, cloth and fluid tank run the same way, as compute workloads with the core as their fallback. Skinning runs as a kernel, and on WebGPU so does a point cloud's sort |
| Input | Gamepad through `pad_input` on macOS, iOS, Web and Android, and on Windows through XInput and Linux through its joystick devices, which CI builds and nobody has held a controller to yet, read as a per-frame snapshot; mouse capture for FPS-style cameras through `flutter3d_pointer_lock` on macOS, Windows, Linux under X11 and in a browser through the Pointer Lock API; on-screen touch controls in `flutter3d_game` |
| Physics | In Dart, overlap, sweeps and rays over a uniform-grid broadphase and a character controller that walks, jumps, climbs a step and rides a lift. In C through `flutter3d_physics_native`, natively and as WebAssembly in the browser: rigid bodies that turn, stack and sleep, joints and ragdolls, vehicles, continuous collision and triangle meshes |
| Driving | A track as a spline with width, camber and surface bands, a sphere-and-frame vehicle, a tire curve with a friction circle, lap counting through checkpoints, AI drivers and ghost tapes |
| Extras | A pooled particle system that draws in one call, positional audio with attenuation, panning, voice limiting, and occlusion through the level's walls that muffles a sound as well as quietening it |

## What it does not do

- **No runtime shader compilation.** Shaders, a plugin's materials and compute kernels included, are compiled into a bundle when the app builds, so a material graph assembled while the game runs is not possible. Every lighting model is a separate pre-built shader and every shader is a separate pipeline.
- **No compute on Impeller itself yet.** `flutter_gpu` on the supported Flutter stable has no compute pipeline (flutter/flutter#193805 adds it; the backend reports it at run time in `upstreamFeatures`), so on a native build a compute step runs on the `flutter3d_wgpu` sidecar beside Impeller, or on the CPU, and what it computed reaches the frame through a copy in host memory, because `flutter_gpu` cannot make a texture over a native handle. Impeller's OpenGL ES path also cannot render into a mip level above 0, and the device says so by leaving `DeviceFeature.renderToMipLevel` out of its features.
- **No flanking or squads among the shooter's monsters.** Navigation, over a grid with flow fields or a navmesh baked from the level, gets an agent to where it is going; it does not work its way around you.
- **Basis Universal textures unpack to RGBA8.** ETC1S and UASTC are both read, with or without Zstandard, but as pixels: neither is repacked into the BC, ETC2 or ASTC blocks a device samples, so a Basis texture costs four bytes a texel once loaded. A KTX2 file's own BC, ETC2 and ASTC blocks do upload as they are where the device samples them. Draco-compressed geometry is decoded.
