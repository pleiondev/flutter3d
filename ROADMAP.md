# Roadmap

Revised 2026-10-25, for the 1.0.0-rc.2 tree.

This file is rewritten at every candidate and at every release, and a
structure rule fails when the version it names is not the one the packages
carry. What has already shipped is not here: it is in each package's
`CHANGELOG.md`, beside the version that carries it. This file is the part
that has not happened yet, and one paragraph on where the tree stands.

The working plan behind it is
[`tasks/1.0-rc3-plan.md`](tasks/1.0-rc3-plan.md), and the seams 1.x is
built on are [`tasks/1.0-seams.md`](tasks/1.0-seams.md). If this file and
the plan disagree, the plan was revised later and this file is wrong.

## Where it stands

`1.0.0-rc.2` is on pub.dev: 61 packages, tagged `v1.0.0-rc.2` on
2026-10-24. Everything a user can write against it is the 1.0 contract,
and a break between it and the next candidate comes only with its entry in
the migration table and a **Breaking:** line in its package's change log.
The tree is still at `1.0.0-rc.2` and holds 64 packages to publish: the
viewer kit, OpenXR and the Rapier backend joined them for rc.3. Until
1.0.0 a prerelease is never pub.dev's default, so a constraint asks for it
by name.

## 1.0.0-rc.3: breadth

1.0.0 follows rc.3, never rc.2. In the tree now: `ModelViewer3D` with a
network source and AR, video and camera textures; text, billboards,
sprites, point clouds and clip planes; the subsurface, cloth and hair
models, ground in layers and grass; reverb, ribbon trails and grass
fields; the viewer kit; rules and checked questions for lessons; WebXR and
OpenXR; drawing through wgpu-native on Linux and Windows; Rapier; the post
effects' second half; the hub's client and `vendor`; plugins in a stock
editor; kernel language 3; HDR environments, a shadow catcher and a
backdrop; off-mesh links, a HUD and captions; ASTC, the thermal reading and
rumble; specular anti-aliasing, bloom without fireflies, orthographic
fits, a shockwave, colour-vision simulation, display-referred surfaces,
the depth, stall and NaN diagnostics, conditional pipelines, the parity
probe and `flutter3d render`, contact sounds, spring bones and streamed
cells; box-projected probes with blend volumes, sub-emitters, tube and
disc lights and a quality policy that reads the heat; the collision
overlay, the scene inspector over the VM service and MCP, and the build's
size report; split viewports and terrain sculpting and painting in the
level editor; instance picking; material language 5; line sets and draw
ranges; the clip planes' GPU half and eye-dome lighting; two-plane video
on the GPU and a browser's `<video>` element through `PlatformTextures`;
reflections at a lower resolution, an effect that reads its last frame and
a node mask for custom passes; Rapier in the browser; MSAA and indirect
draws on the wgpu drawing device.

The tag waits for:

- **What rc.3 still has to land**: its proofs. The additive recheck is
  done. Multiview in the scene pass (`RenderSettings.multiview`, off by
  default) and the occlusion pass over the environment's depth
  (`EnvironmentOcclusionNode`, fed by WebXR depth sensing) are in and
  proven headless; they wait on Quest, WebXR and ARCore.
- **Green.** The full local `tool/ci.sh` and the forge's jobs, and seven
  green nights.
- **Proof on hardware** (R0, all of it), and the new looks recorded on the
  four backends.
- **Published.** 64 packages in the layer order with `^1.0.0-rc.3`.

## 1.0.0

rc.3 green, and the model hub's server ready, because the cookbook and the
site load models from it and a 1.0.0 with the hub "coming soon" is worse
than one without it. The server's list: immutable versions, a public mirror
whose address is in the 1.0 client, `Cache-Control: immutable`, CORS and a
rate limit, a quota, sign-in to upload, a report button, terms of use and a
DMCA procedure, and a licence field on publishing. If the list is not done,
the tag waits.

From 1.0.0 the packages follow strict semver, and [SUPPORT.md](SUPPORT.md)
says which releases get fixes and for how long. They share a major.minor:
a minor or a major moves all of them, and a patch goes only to the package
that needs it, so a repair for a new `flutter_gpu` is `flutter3d_impeller`
1.0.1 beside the rest at 1.0.0.

## 1.x

Each minor moves the whole shelf, adds and breaks nothing: its API diff has additions only, the
default `SimulationVersion` stays, goldens stay or the old look sits behind
a setting, conformance passes on four backends, and the outside sample
plugin builds.

- **1.1**: adoption. The cookbook grows, the time to a first scene goes
  down, and projects we did not write are the measure. Beside it, what rc.3
  left with its room kept:
  - **Video and XR.** Adapters for `video_player`, `camera` and
    `media_kit` in an outside `flutter3d_video`; XR controls reaching a
    game whose simulation runs in an isolate. OpenXR's zero-copy swapchain import, which needs a
    backend that imports a `VkImage`; foveation, anchors, planes, scene
    mesh, light estimation, depth occlusion on OpenXR and ARCore (WebXR
    has it in rc.3), per-eye occlusion, multisampled multiview, and eye gaze; WebXR's DOM
    overlay, light estimation and layers; a zero-copy WebXR layer.
  - **The viewers.** The modeller, the share page, the gallery and the MCP
    render on `ModelViewer3D`; section caps (`ClipPlane.cap`) and shadows
    that follow a cut; eye-dome lighting per pixel, so meshes and other
    clouds shade a cloud; BCF viewpoints; `EdgeSettings`, screen-space
    feature edges independent of the looks; the `.f3d` writer writing lines
    back, as the glTF writer does from rc.3.
  - **The renderer.** Bent normals and specular occlusion, a depth-mip
    chain for the occlusion pass, linear fog with sky blend and sun
    in-scatter, SMAA's diagonal search and the shadow map as an input to a
    custom pass; local fog volumes (boxes and spheres of density in the
    volumetric fog's march); particles colliding with the depth buffer, on
    the depth readback; batching draws that differ only in their material's
    numbers (about 9 µs per unbatched draw today, measured by
    `flutter3d_core/tool/bench_draw_submission.dart`; no GPU-driven culling
    is needed); an r32Float surface depth where float32 is renderable; a
    `depthGap` debug channel; float and depth readback in the HAL, so the
    NaN tracer checks on every backend and `PickResult.depth` and
    `position` can be read; the section cut and the meshes in front applied
    to a contributor's pick (`PassContributor.hitTest` answers from rc.3,
    uncut and unoccluded), particles answering it, and `SceneEncodeRequest` with a
    layer mask, a mesh list, a cull mode and an override stage; 16-bit
    integer single-channel formats; eight active morph targets chosen per
    draw out of any number.
  - **The material language.** Fixed-length std140 uniform arrays;
    `dash`, `gap` and `flowSpeed` on the polyline material;
    `pbrLayeredFull` drawing the three kept glTF layer textures on
    sixteen-sampler devices.
  - **The backends.** One Dart layer over `webgpu.h` for the wgpu and WebGPU
    encoders; compute, multi-draw-indirect, queries and bundles on the wgpu
    drawing device; float images on the wgpu sidecar and shared-memory
    atomics in the kernel language; rumble on Windows and Linux; low-power
    mode on Android.
  - **Physics and games.** Carved navmesh obstacles, perception memory and
    teams; sounding contacts on every demo; run-time retargeting of a clip
    onto another skeleton; a `flutter3d cells` command over the build's
    `writeLevelCells`; sub-emitters written in an `.f3dfx` effect.
  - **Tools.** GPU, memory and network panels in the inspector; a Basis
    encoder; a plugin's model decoder handed its import settings in the
    build; a scene inspector in `flutter3d_sim_mcp`; `parityFrame`
    registered by `Scene3D` and `Flutter3dView` themselves.
  - **Editors and lessons.** The stock editor drawing a data plugin's node;
    undo for terrain paint, a splat-map field on the level's heightfield
    and a field-UV option on `HeightfieldGeometry`, terrain and viewport
    commands for agents, and a cut plane for an indoor level's plan; a
    lesson's questions in the headset viewer.
- **1.2**: living materials, where wetting and heat change a surface's look
  and mass. Physics-driven audio is not on this list any more: it ships in
  1.0.0-rc.3, where `flutter3d_game_physics`' `contacts.dart` turns contact
  events into impact, scrape and roll sounds through a table of materials,
  the same on every replay.
- **1.3**: volumetrics fed by simulation fields, and a heat, steam and light
  laboratory in `flutter3d_education`.
- **1.4 and later**: probe GI, a streaming scheduler and character
  animation, when people ask for them.

Trace export in the Chrome and Perfetto format is additive and lands in
whichever minor is ready for it. New world properties (humidity, ozone,
salinity) arrive one at a time, each with the code that reads it.

## Not in 1.x

- **A `vector_math_64` scene layer**, for scenes that need doubles. Decided
  for 2.0, because it changes types every application touches.
- **A digital-twin package of our own.** A twin is built outside the engine
  against its hooks; the example in this repository shows how.
- **Research without a date**, kept in 0.x packages so it cannot break the
  1.x contract: granular media, coupled heat, fluid and structure, reaction
  kinetics, inverse physics, Gaussian-splat hybrids. Virtualized geometry
  waits until `flutter_gpu` has compute and indirect draws.

## How this file changes

It is rewritten when a candidate or a release is tagged, and when a
decision moves an item between the sections above. Every item is then in
one of four places: shipped and gone to a changelog, still planned, moved
to a later release, or moved to *Not in 1.x* with the sentence that says
why. I would rather say an item slipped than let it disappear without a
word.
