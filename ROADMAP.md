# Roadmap

Revised 2026-10-26, for the 1.0.0-rc.3 tree.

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
and a break between it and rc.3 comes only with its entry in the
`1.0.0-rc.2_to_rc.3` migration table and a **Breaking:** line in its
package's change log.

The tree carries `1.0.0-rc.3`: 64 packages, the viewer kit, OpenXR and the
Rapier backend new among them, every version, sibling floor, constraint the
tools write and the migration table's `to:` moved to it. It is not on
pub.dev yet, so the published candidate is still rc.2, and a project asks
for whichever it wants by name: until 1.0.0 a prerelease is never pub.dev's
default.

## 1.0.0-rc.3: breadth

1.0.0 follows rc.4, never rc.2. In the rc.3 tree: `ModelViewer3D` with a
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
cells; box-projected probes with blend volumes, sub-emitters (written in
an `.f3dfx` too), tube and disc lights as widgets and a quality policy
that reads the heat in a real view; local fog volumes and particles
colliding with the depth readback; the collision overlay, the scene
inspector over the VM service and MCP, and the build's size report; GPU,
memory and network panels in the inspector, a Basis Universal encoder in
the asset build, a plugin's model decoder handed its import settings in
the build, and an entity inspector in the simulation's MCP server; split
viewports, a cut plane and terrain sculpting and painting with undo in
the level editor, and terrain and viewport commands for agents; instance
picking, and a pick's depth and position, contributor hits held to the
cut and the meshes in front, and particles and overlays answering them;
`SceneEncodeRequest` with a layer mask, a mesh list, a cull mode and an
override material; material language 5 with uniform arrays; patterned
polylines and `pbrLayeredFull`; line sets and draw ranges, feature edges
and a scene's line sets written through `sceneToModelDocument`; the clip
planes' GPU half and eye-dome lighting; two-plane video on the GPU and a
browser's `<video>` element through `PlatformTextures`; reflections at a
lower resolution, an effect that reads its last frame and a node mask for
custom passes; Rapier in the browser; MSAA and indirect draws on the wgpu
drawing device, which has a golden set of its own, and both eyes in one
pass on it where the application builds wgpu-native with multiview; a
registry of physics backends; glTF extension readers a plugin registers,
with every vendor's extension block kept; and the model hub's server and
its static mirror.

The tag waits for:

- **What rc.3 still has to land**: its proofs. The additive recheck is
  done and the version is moved. Multiview in the scene pass
  (`RenderSettings.multiview`, off by default) and the occlusion pass over
  the environment's depth (`EnvironmentOcclusionNode`, fed by WebXR depth
  sensing) are in and proven headless; they wait on Quest, WebXR and
  ARCore.
- **Green.** The full local `tool/ci.sh` and the forge's jobs, and seven
  green nights.
- **Proof on hardware**: of R0, frame pacing, the soaks and the Windows
  session; and the new looks recorded on the five backends.
- **Published.** 64 packages in the layer order with `^1.0.0-rc.3`.

## 1.0.0-rc.4: the phones

The rest of R0 gates a fourth candidate: the phone matrix (R0.4, and R0.9
on phones) and the Chromebook run. rc.4 changes no API that rc.3 published
unless one of those runs finds a bug the contract already names.

## 1.0.0

rc.3 green, and the model hub's server ready, because the cookbook and the
site load models from it and a 1.0.0 with the hub "coming soon" is worse
than one without it. The server's list: immutable versions, a public mirror
whose address is in the 1.0 client, `Cache-Control: immutable`, CORS and a
rate limit, a quota, sign-in to upload, a report button, terms of use and a
DMCA procedure, and a licence field on publishing. If the list is not done,
the tag waits. Built in rc.3 (`cloud/server/lib/src/hub/`): immutable
versions, the byte-copy mirror tool, `Cache-Control: immutable` on files,
CORS, a rate limit, a quota, sign-in to upload, a licence field. The report endpoint and its moderator
listing, and the hub's section of the content policy, are in the tree. Still
to do: deploying the server and the mirror, and the button in the clients.

From 1.0.0 the packages follow strict semver, and [SUPPORT.md](SUPPORT.md)
says which releases get fixes and for how long. They share a major.minor:
a minor or a major moves all of them, and a patch goes only to the package
that needs it, so a repair for a new `flutter_gpu` is `flutter3d_impeller`
1.0.1 beside the rest at 1.0.0.

## 1.x

Each minor moves the whole shelf, adds and breaks nothing: its API diff has additions only, the
default `SimulationVersion` stays, goldens stay or the old look sits behind
a setting, conformance passes on five backends (Impeller, the software
rasteriser, WebGL2, WebGPU and the wgpu drawing device), each golden set
holds against its own references, and the outside sample plugin builds.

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
    clouds shade a cloud; BCF viewpoints; the `.f3d` writer writing lines
    back, as the glTF writer does from rc.3.
  - **The renderer.** Bent normals and specular occlusion, a depth-mip
    chain for the occlusion pass, linear fog with sky blend and sun
    in-scatter, SMAA's diagonal search and the shadow map as an input to a
    custom pass; batching draws that differ only in their material's
    numbers (about 9 µs per unbatched draw today, measured by
    `flutter3d_core/tool/bench_draw_submission.dart`; no GPU-driven culling
    is needed); an r32Float surface depth where float32 is renderable; a
    `depthGap` debug channel; float and depth readback in the HAL, so the
    NaN tracer checks on every backend; 16-bit integer single-channel
    formats; eight active morph targets chosen per draw out of any number.
  - **The backends.** One Dart layer over `webgpu.h` for the wgpu and WebGPU
    encoders; compute, multi-draw-indirect, queries and bundles on the wgpu
    drawing device; float images on the wgpu sidecar and shared-memory
    atomics in the kernel language; rumble on Windows and Linux; low-power
    mode on Android. Impeller compute and 2D texture arrays once the Flutter
    floor carries flutter/flutter#193805 and #190036:
    `GpuRenderBackend.upstreamFeatures` already reports them at run time,
    and `ComputeEncoder` maps onto the merged ComputePass and binding sets
    with no HAL change. Impeller multiview, once flutter_gpu has array
    textures (native multiview is wgpu's until then).
  - **Shapes kept with their room.** A public `Spatial3DState`,
    `Camera3D(viewport:, priority:, layerMask:)`, `FrameSequence`,
    `WidgetTexture.into` and `ModelInstance.toDocument`.
  - **Physics and games.** Carved navmesh obstacles, perception memory and
    teams; sounding contacts on every demo; run-time retargeting of a clip
    onto another skeleton; a `flutter3d cells` command over the build's
    `writeLevelCells`.
  - **Tools.** `parityFrame` registered by `Scene3D` and `Flutter3dView`
    themselves.
  - **Editors and lessons.** The stock editor drawing a data plugin's node,
    and a lesson's questions in the headset viewer.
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
  waits until the supported Flutter stable carries `flutter_gpu`'s compute
  pass (flutter/flutter#193805, merged 2026-10-26) and an indirect draw.

## How this file changes

It is rewritten when a candidate or a release is tagged, and when a
decision moves an item between the sections above. Every item is then in
one of four places: shipped and gone to a changelog, still planned, moved
to a later release, or moved to *Not in 1.x* with the sentence that says
why. I would rather say an item slipped than let it disappear without a
word.
