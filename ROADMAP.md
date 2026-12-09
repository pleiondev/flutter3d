# Roadmap

Revised 2026-12-09, for the `1.0.0-rc.4` tree.

This file is rewritten at every candidate and at every release, and a
structure rule fails when the version it names is not the one the packages
carry. What has already shipped is not here: it is in each package's
`CHANGELOG.md`, beside the version that carries it. This file is the part
that has not happened yet, and one paragraph on where the tree stands.

The working plan behind it is kept in the project's tracker, not in the
repository; the wgpu part of it is
[`tasks/rc4-wgpu-standalone.md`](tasks/rc4-wgpu-standalone.md), and the
seams 1.x is built on are [`tasks/1.0-seams.md`](tasks/1.0-seams.md).

## Where it stands

`1.0.0-rc.3` is on pub.dev: 64 packages, tagged `v1.0.0-rc.3` and
published on 2026-12-09. A project that wants it asks for `^1.0.0-rc.3` by
name, because until 1.0.0 a prerelease is never pub.dev's default.

The tree carries `1.0.0-rc.4`: 65 packages, `flutter3d_window` the new one.
Every version, sibling floor and constraint the tools write has moved to it,
and each package's change log opens with a `1.0.0-rc.4` section. The
migration table from rc.3 to rc.4 is open and its `to:` is not chosen yet.
Nothing of rc.4 is on pub.dev.

## 1.0.0-rc.4: the freeze passes

rc.4 breaks API, and I would rather say so here than have somebody find it
in a failed `pub upgrade`. Breaking changes are allowed in rc.4 and rc.5
and nowhere after them. What breaks so far:

- **The floors.** Every package asks for Flutter 3.50.0 and Dart 3.14.0;
  rc.3 asked for 3.47.0 and 3.12.0. A project on an older Flutter has to
  move to take rc.4.
- **Four closed sets are open now.** `CloudFetch` and `CloudPut` were a
  yes, a no and an unknown, and the stores behind them already answer more
  than that (a conflict, a write accepted before it is kept), so they are
  `abstract final` instead of sealed. `GridHeading` and `ShadowCasterFaces`
  are classes with constants instead of enums, so a minor can add diagonal
  steps to one and a value that follows each material's side to the other;
  their `index` is gone. A `switch` over any of the four now ends with a
  wildcard. The other 25 closed sets were checked again and stay closed,
  each with its reason written beside it.

Each of these has a **Breaking:** line in its package's change log, and
the four open sets have entries in the rc.3 to rc.4 migration table.

Already in the tree:

- **wgpu without Flutter.** A scene runs in a window of its own with
  `dart run`: `flutter3d_window` is plain Dart over GLFW, and the wgpu
  drawing device presents into the window's surface. It runs on macOS
  today. The device itself got what wgpu has and it lacked: storage in
  render stages, occlusion queries, render bundles, indirect dispatch and
  the rest of that list. Its conformance run went from 16 declined checks
  to 7, and the ones left are things wgpu-native does not have.
- **Compute on Impeller, behind a flag.** With the `impellerCompute` user
  define, the build hook compiles the engine's compute stages for
  Impeller where the SDK's `flutter_gpu` has the compute pass. Today that
  means Flutter beta. On stable the same pubspec builds without them, and
  nothing about it is promised on stable yet.
- **visionOS as an iPad app.** An iOS build of the engine installs and
  draws through Impeller in the visionOS simulator. No headset has run it.
  tvOS does not run the engine: Flutter has no tvOS target.
- **The contracts written down before they freeze.** The build contract
  (hook keys, asset paths, CLI flags) is a snapshot that a structure rule
  compares. A base class implemented outside the engine gains a member only
  with a body. The version rules for after 1.0 are in
  [SUPPORT.md](SUPPORT.md). The Flame bridges are numbered after Flame
  instead of with the engine.
- **The Flutter boundary.** Every package is either plain Dart or a named
  Flutter adapter, and the 26 packages that resolve Flutter are counted with
  what each one takes from it. The plan for moving the rest off Flutter is
  written; none of it is started.

The tag waits for:

- **The rest of the freeze passes.** Privatizing symbols nobody outside
  uses, cutting the MCP tool list down before it freezes, reference tapes
  that hold the `SimulationVersion`, `flutter3d migrate` rewriting files on
  disk, one `.f3dmat` extension, a `.fscene` converter, and the second step
  off Flutter: plain signatures and the app and game layers split.
- **Room in the HAL.** An opaque bind group handle, 16-bit and normalized
  vertex formats, reserved capability flags, texture arrays and binding
  sets on Impeller, and polyfills for mipmap generation and 3D textures
  where `flutter_gpu` has none.
- **Additive contracts.** Units as a public type, experiment fields with
  numeric answers, a run bundle that names the engine version and its
  inputs, and game contracts for balance data, animation events,
  achievements and consent.
- **wgpu on the other platforms.** The window on Linux and Windows, Vulkan
  and Direct3D 12 frames held to Impeller, and green Linux (lavapipe) and
  Windows (WARP) jobs.
- **Proof on hardware.** The phone matrix, rollback between eight phones
  over Wi-Fi, time to first frame on phones, the Chromebook run, a day-long
  run on Windows and in Chrome, and a night on Flutter beta.
- **Green and published.** The full local `tool/ci.sh`, the forge's jobs,
  and 65 packages uploaded in layer order with `^1.0.0-rc.4`.

## 1.0.0-rc.5

The last candidate, and the last place an API may break. It carries what
was decided on 2026-12-07 and is too big for rc.4: parallax occlusion,
2D in a scene through the Flame bridge, probe GI and ray-traced GI, tvOS
and visionOS as platforms of their own, a host that draws a frame without
Flutter, and an adapter from `flutter3d_physics` to an outside
`PhysicsSimulation` contract. Before it is tagged, three to five projects
we did not write check the API.

## 1.0.0

After rc.5 comes a hold: two weeks with no change in any `.api` snapshot
and seven green nights. Then 1.0.0, with the model hub's server ready,
because the cookbook and the site load models from it and a 1.0.0 with the
hub "coming soon" is worse than one without it. The server's list:
immutable versions, a public mirror whose address is in the 1.0 client,
`Cache-Control: immutable`, CORS and a rate limit, a quota, sign-in to
upload, a report button, terms of use and a DMCA procedure, and a licence
field on publishing. If the list is not done, the tag waits. Built in
`cloud/server/lib/src/hub/`: immutable versions, the byte-copy mirror tool,
`Cache-Control: immutable` on files, CORS, a rate limit, a quota, sign-in to
upload, a licence field, the report endpoint and its moderator listing, and
the hub's section of the content policy. Still to do: deploying the server
and the mirror, and the button in the clients.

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
    mode on Android. Impeller compute without the
    `impellerCompute` flag, and 2D texture arrays, once the Flutter floor
    carries flutter/flutter#193805 and #190036 on stable. Impeller multiview, once flutter_gpu has array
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
