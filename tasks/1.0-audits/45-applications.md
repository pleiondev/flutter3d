# 45. Applications against the 1.0 surface (4.3Z, 2026-10-20)

A read-only audit of what 32 non-game applications need from flutter3d 1.0
and whether the public surface serves it. Four groups of eight were
designed on paper (who uses the app, its platforms, its screens, its data
sizes, what is live) and every need was walked through the real API at the
tree of branch 4.3Z (`6b3c7a2ec`), the candidate for 1.0.0-rc.2. Audits 15
and 41–44 were read first and are not repeated; a need that a row of
`1.0-rc3-plan.md` (or a wave-4.5 row of `1.0-rc1-plan.md:699-711`, which
rc.3 keeps) already plans is written "scheduled: rc.3 row X" and is not
counted as missing. No code was changed and no suite was run.

The evidence is the committed snapshots (`packages/<pkg>/api/<pkg>.api`,
cited `<pkg>.api:N` without the `flutter3d_` prefix), the sources
(`path:line`, under `packages/` unless it says otherwise), CONTRACTS,
HAL.md and the site. Every citation in §1 and §3 was re-read in the tree
for this summary; where a group's citation was off, the corrected one is
given. The four group notes are not committed; their finding ids are kept
in brackets (`[A A-5]`, `[B A1]`, `[C A2]`, `[D A5]`) so the row-level
tables can be traced.

Ratings per need:
- **OK**: served cleanly.
- **AWKWARD**: possible, with glue, a fight with a default or a reach into
  a lower layer.
- **GAP**: missing, additive to add later.
- **SEAM**: missing, and the 1.0 shape would make adding it later a break
  or leave a second member beside a frozen one (44's weak sense). Decided
  before rc.2.
- **SCHED**: missing today, planned by a named rc.3 row.
- **NOTE**: a stale line, a doc, a decision worth one sentence.

Priorities for a GAP, as in 44: **P1** rc.3, **P2** rc.3 if the step has
room, else 1.1, **P3** a 1.x minor. Sizes: **S** a day, **M** two or three,
**L** a week.

## The applications

App ids are the group letter and the number. "Yes" means it ships with
ordinary glue; "with workarounds" means it ships but the team writes a
layer the engine should own; "no" means the core of the app cannot be built
on 1.0.

| App | Sketch | OK | AWK | GAP | SEAM | SCHED | Verdict, top blocker |
|---|---|---|---|---|---|---|---|
| **A1** E-commerce viewer | shop app, phone and mobile web; one GLB of 20–150 k triangles from a CDN, variants, AR launch, a grid of live cards | 6 | 3 | 2 | 1 | 5 | with workarounds: one device per view breaks a product grid on the web at ~16 contexts |
| **A2** Room planner | iPad and desktop; a room shell from a 2D plan, 10–80 items, drag and snap, AR placement | 9 | 2 | 4 | 0 | 3 | with workarounds; no for the AR half (phone AR is 1.x) |
| **A3** Car configurator | desktop web and kiosks; 1.5–5 M triangles, 150–300 materials, studio HDRI | 8 | 5 | 5 | 0 | 2 | with workarounds; not showroom quality: eight-bit IBL with no rotation |
| **A4** Jewellery and watches | iOS and web; pavé, gems, macro loupe | 7 | 4 | 3 | 0 | 0 | with workarounds for watches; no for diamonds: no gem shader in the portable language |
| **A5** Real-estate tour | web first; 10–40 panoramas of 4–8 K, a dollhouse mesh or splat | 5 | 5 | 2 | 0 | 4 | with workarounds; no for a tiled-panorama tour |
| **A6** Garment try-on | phones; skinned avatar with morphs, garments, drape on pose | 6 | 3 | 2 | 0 | 1 | with workarounds; no live drape: cloth cannot collide with a posed body |
| **A7** Packaging designer | desktop; a live Flutter-canvas label on a box, cut-out stills, GLB/USDZ export | 6 | 3 | 3 | 0 | 1 | with workarounds: stills are always opaque |
| **A8** Slicer preview | desktop and web; parts of up to 5 M triangles, toolpaths of 1–30 M segments | 6 | 3 | 5 | 0 | 2 | with workarounds; no for a full toolpath: no lines node with per-vertex colour and draw range |
| **B1** CAD/BIM viewer | desktop, web, iPad; 2–20 M triangles in 5–200 k objects | 9 | 7 | 2 | 1 | 3 | with workarounds: no instance picking; 64-byte vertices plus host copy |
| **B2** Molecular viewer | tablets, web; 1 k–500 k atoms as instances, surfaces, trajectories | 8 | 3 | 3 | 1 | 1 | with workarounds: instance picking; surfaces extracted on the CPU by the app |
| **B3** Medical imaging | workstations, web PACS, iPad; CT of 512² × 300–1000 int16 | 7 | 4 | 4 | 1 | 0 | **no** for volume rendering: no loops or 3D sampling in the language, no 3D textures on Impeller |
| **B4** GIS / city | web first; 3D Tiles, DEM tiles, street to 500 km | 6 | 4 | 3 | 0 | 2 | **no** for a globe or 3D Tiles: no tile streaming, no globe frame |
| **B5** Factory twin | wall PCs 24/7, tablets; 500–5000 machines, telemetry at 1–10 Hz | 8 | 5 | 0 | 1 | 1 | yes: rules and anchored alarms are rc.3 work |
| **B6** Robotics | Ubuntu with ROS 2, macOS, web; URDF, lidar at 10–20 Hz | 7 | 2 | 3 | 1 | 2 | **no** on Linux: no GPU drawing there |
| **B7** CFD/FEM results | Windows and Linux desktops; 1–20 M triangles, fields per node | 3 | 8 | 3 | 0 | 1 | with workarounds: no scalar attribute or colormap path; isosurfaces extracted on the CPU by the app, field slices out |
| **B8** Planetarium | phones, web, a dome; 1 M stars, real scale, AR sky | 7 | 5 | 2 | 1 | 1 | with workarounds: points and labels arrive with 5B |
| **C1** 3D data dashboard | browser first; 10–50 k bars, 200 k points, live data | 7 | 6 | 2 | 1 | 1 | with workarounds: several charts on one web page each open a device |
| **C2** Anatomy atlas | tablets offline; 3–6 M triangles in 1500 named meshes | 8 | 4 | 1 | 0 | 3 | with workarounds: anchored labels only in a game package |
| **C3** School lab | Chromebooks, Windows, iPad; LTI 1.3, deterministic replays | 10 | 4 | 2 | 0 | 0 | yes: LTI Deep Linking missing |
| **C4** AR textbook | phones; image tracking on a printed page | 5 | 1 | 2 | 0 | 6 | **no**: no image tracking, no camera image on `XrFrame` |
| **C5** Presentations | macOS, Windows, iPad, web; 3D on slides, video export | 7 | 4 | 2 | 0 | 1 | with workarounds: no video export |
| **C6** Architecture sketching | desktop, iPad, web; 2000 walls, booleans, undo | 9 | 3 | 1 | 0 | 2 | with workarounds: no gizmo outside the level editor |
| **C7** Point clouds and splats | desktop, web; 10–100 M points, 1–20 M splats | 7 | 1 | 4 | 0 | 3 | with workarounds for viewing; no for measuring: no pick on points or splats |
| **C8** Museum collection | phones, kiosks for weeks, web; 300 scans | 6 | 4 | 0 | 0 | 6 | yes: most of the viewer is rc.3's 5A |
| **D1** Avatar creator | phones; 52 blendshapes, outfits, sticker export | 5 | 5 | 5 | 0 | — | with workarounds: 8 morph targets, and none past 8192 vertices |
| **D2** Video editor | desktop, iPad; 3D titles over video, frame-exact export | 5 | 5 | 4 | 1 | — | with workarounds: video in by host copy, opaque eight-bit capture |
| **D3** Music visualizer | phones, desktop, web, 120 Hz; FFT-driven shaders | 6 | 5 | 2 | 1 | — | yes: no audio analysis, no built-in time |
| **D4** Fitness coach | phones; 33 landmarks drive a skinned avatar | 6 | 4 | 2 | 0 | — | with workarounds: no landmark solver, goals cannot be written |
| **D5** Smart-home controller | wall tablet always on; tap to toggle, idle most of the day | 5 | 5 | 2 | 1 | — | yes: draw-on-demand is a bool |
| **D6** Indoor wayfinding | phones, web kiosks; 1–3 M triangles over floors, a route | 7 | 4 | 2 | 0 | — | with workarounds, no AR |
| **D7** Automotive cluster | embedded Linux, Mali-class GPU, 1920×720 | 6 | 1 | 4 | 0 | — | **no**: no GPU drawing or zero-copy presentation on Linux |
| **D8** 3D stickers and widgets | phones; 10–30 live stickers in a list, home-screen stills | 5 | 5 | 2 | 0 | — | with workarounds: nothing shared across views |

Group D rated a scheduled need by what the tree does today and named the
row in the cell; its scheduled needs are inside its AWKWARD and GAP
columns (3 of its 23 GAPs are rc.3 rows, 2 are decided 1.x items).

| Group | Needs | OK | AWKWARD | GAP | SEAM | SCHED |
|---|---|---|---|---|---|---|
| A commerce and product | 126 | 53 | 28 | 26 | 1 | 18 |
| B engineering and science | 130 | 55 | 38 | 20 | 6 | 11 |
| C data, education, productivity | 123 | 59 | 27 | 14 | 1 | 22 |
| D media, social, devices | 105 | 45 | 34 | 23 | 3 | (inside) |
| **All 32** | **484** | **212** (44%) | **127** (26%) | **83** (17%) | **11** (2%) | **51** (11%) |

Verdicts: **5 yes** (B5, C3, C8, D3, D5), **22 with workarounds**, **5 no**
(B3, B4, B6, C4, D7). The eleven SEAM rows are six shapes; three more were
raised in the groups' cross-app sections. §1 takes all nine.

Corrected 2026-10-20: group B rated isosurfaces a GAP in three apps (B2's
molecular surface, B3's segmentation surface, B7's isosurfaces) and B7's
verdict called them "out". The tree has no isosurface extractor (no
marching cubes, marching tetrahedra or surface nets; the "marching" in the
sources is the ray marching of SSAO and fog), but an application can
extract one on the CPU from a `HostField` into a `MeshGeometry` and update
it with `DeviceMesh.overwriteVertices` or `MeshNode.mesh =`. That is
AWKWARD, app-side work, not a missing capability; only live isosurfaces
from 3D fields on the GPU need compute and 3D textures (b5, 1.x). The
three rows are AWKWARD now, which moves group B to 38 AWKWARD and 20 GAP
and the whole to 127 and 83; no verdict changes class.

## Verdict

**The rendering core carries what product, science and data apps ask for;
the layer between `Scene3D` and an application team is thin, and that is
where most AWKWARD rows are.** Every `KHR_materials_*` layer is drawn,
Draco, meshopt and KTX2 decode, splats page and sort on the GPU, the
floating origin and reversed Z cover a city and a solar system, accessible
semantics and deterministic replays exist. What a team writes by hand on
1.0, app after app: a camera it can command (14 apps), a widget that
follows a 3D point (19 apps, while rc.3's F5 builds one in a game package),
one device and one asset shared across many views (11 apps; on the web
each view is its own canvas and context), picking that names an instance
(8 apps), hover, a transparent frame or still, drawing on demand, and the
declarative layer's second step (a variant, a part's visibility, a
material's layers).

Below the app layer the gaps are platform and language: no GPU drawing on
Linux (6 apps, three of them "no"), no 3D textures or compute on Impeller,
no 16-bit integer formats, no float readback, video in by host copy; and
a material language with no time, no arrays, no loops, no 3D sampling and
sixteen built-ins, so volumes, gems and visualizers sit outside the
one-source promise. Five bugs were found on the way (§3).

**Each of the nine seam candidates gets a change in rc.2, and seven of
the changes are sentences.** The two shapes are one result class for
picking (additive) and one row object for `capturePhoto` (a break of four
files). The sentences cover `https:`, on-demand drawing, the instance
record, the vertex-layout rule, `FieldTransform`, hover and the output
alpha; the instance record turned out not to be a seam, since CONTRACTS
already freezes it (§1). Everything in §2 is additive under rc.2.

## 1. Seam decisions before rc.2

Each entry: the evidence (re-checked), the smallest change that keeps the
room, its kind, its size, and a recommendation.

**S1. Picking answers a bare node.** [B A1, C A2] Apps B1, B2, B5, B6, B8,
C1, C7 (and B7's glyphs).
Evidence: `Future<MeshNode?> pickPixel(double u, double v)`
(core.api:4666); `HitResult` has node, point, normal, uv, triangle,
distance and `approximate`, no instance (core.api:2323-2333); the ray test
boxes an instanced batch (`flutter3d_core/lib/src/engine/scene/raycaster_hit_tests.dart:23-35`;
the groups cited a wrong directory); the GPU pass "answers as the batch"
(`renderer.dart:3229`). `HitResult` is a final class, so its
`instanceIndex` is additive at any time; what freezes is `pickPixel`'s
return type, and an instance, a depth, a world point or a contributor
would come out of a second method beside it.
Smallest change: final `PickRequest` and `PickResult` classes and
`Renderer.pick(PickRequest) → Future<PickResult?>` now, carrying `node`
only; `pickPixel` stays as a shorthand documented as `pick(...).node`.
rc.3 adds `instance`, `depth`, `position`, `contributor` as fields.
Kind: additive (the shorthand keeps the 43 calls in 14 files compiling).
Size S. **Recommendation: do now.** Changing `pickPixel`'s return type
instead would also work but is a break with a fix rule for the same
result.

**S2. Nobody owns `https:`.** [A A-1] Apps A1, A5, C2, C7, C8, D8.
Evidence: `AssetSources.reservedSchemes` keeps `http` and `https` from
plugins as schemes "the platform and the engine read themselves",
**frozen at 1.0.0** (`flutter3d_core/lib/src/formats/model_decoders.dart:43-60`,
core.api:597); no engine source registers either (the only `'https'`
tests in sources are the plugin runtime's remote-module refusals,
`flutter3d_plugin_runtime/lib/src/data/data_plugin.dart:816`,
`wasm/system.dart:249`); the application's view takes any scheme and
`addSource` throws `NameTakenException` on a taken one
(`model_decoders.dart:203-230`). rc.3's 5A reads "a model from the
network … through `ModelDecoders.addSource`" (`1.0-rc1-plan.md:699`). If
5A or a minor registers a default `https` source, every rc.2 app that
registered its own stops at start.
Smallest change: a CONTRACTS sentence: the engine never adds a source for
`http`/`https` to the shared table; it ships a network source class the
application registers, and the viewer uses its own instance without
registering it. Kind: a sentence. Size S. **Recommendation: sentence
now**, and 5A builds a public `NetworkAssetSource` (§2 a9).

**S3. `ViewSettings.continuous` is a bool.** [D A5, B A3] Apps B1, B2, B3,
B5, B7, B8, C1, D3, D5, D8.
Evidence: `final bool continuous` (app.api:740), "False draws a frame only
when the view is built again … and steps nothing between"
(`flutter3d_app/lib/src/view/view_settings.dart:236-240`);
`Flutter3dEngine` has no request-a-frame member. An orbit settling, a tile
landing or a one-second fade needs the app to flip the bool. A third
policy later is a second field beside the frozen one.
Smallest change: keep the bool, and write in its doc now that `false`
draws "when the view is built again or a frame is requested; a minor may
add reasons to draw (an orbit settling, an upload landing) without a new
field". rc.3 adds `Flutter3dEngine.requestFrame()` and has the orbit and
the loaders request while they move. Kind: a sentence now, additive later.
Size S. The alternative, an open `FrameDemand` class replacing the bool,
is a break of 31 call sites with a fix rule, S. **Recommendation: the
sentence now**; `FrameDemand` only if Dmitrii wants the policies named in
1.0.

**S4. `capturePhoto`'s sink is a positional callback.** [D A7] Apps D1,
D2, A3, A7, D8.
Evidence: `required FutureOr<void> Function(Uint8List rgba, int top, int
rows) onRows` (core.api:6107); alpha is forced to 255
(`flutter3d_core/lib/src/engine/render/photo_capture.dart:539-545`). A
format (16-bit, float), a frame index or an alpha mode cannot reach the
callback; rc.3's own recheck names "a slot callback" as a shape that
freezes badly (`1.0-rc3-plan.md:267-269`).
Smallest change: `onRows: FutureOr<void> Function(PhotoRows rows)`, a
final class with `bytes`, `top`, `count`, `width` (later `format`,
`alpha`). The alpha option itself (`capturePhoto(alpha:)`) is a named
parameter and additive later (§2 a7). Kind: breaking, four files call
`capturePhoto`. Size S. **Recommendation: do now.**

**S5. `InstancedMeshNode.floatsPerInstance` is a `static const`.** [D A6,
C D4] Apps D3, D6, D8, C1.
Evidence: `static const int floatsPerInstance = 20`, `strideInBytes`
(core.api:2395-2396); the engine's rule for a number a minor may raise is
a getter (`flutter3d_core/lib/src/engine/scene/light_node.dart:44-47`).
But the record is already frozen by CONTRACTS: the instanced half reads
"the instance's rows, colour and four numbers" and "these layouts are
frozen within 1.x" (CONTRACTS:1070-1081), and `instanceData` exposes the
raw floats. A getter would not make a wider record possible.
Smallest change: the doc sentence 44 N3 asked for on particles: the record
is fixed for 1.x, and more per-instance data arrives as a second buffer
with its own stride (a new member). Size S. **Recommendation: not a seam
after all; the sentence now.**

**S6. CONTRACTS forbids any compact vertex in 1.x as written.** [B E3]
Apps B1, B3, B4, B7.
Evidence: "These layouts are frozen within 1.x: a stage built against 1.0
reads the same attributes at the same places, **every attribute 32-bit
floats of its input's width**" (CONTRACTS:1077-1085); every drawn vertex
is the 64-byte standard layout and `DeviceMesh.upload` keeps a host copy
by default (core.api:1280), so 10 M vertices cost about 640 MB on the GPU
and as much on the host. The sentence is read as covering any layout.
Smallest change: scope it: "the four layouts above do not change; a minor
may add a further layout (a compact vertex) as a new stage variant a
material opts into, of which hooks are told through their context".
`DeviceMesh.layout` with a `standard` default is then additive. Size S,
docs. **Recommendation: sentence now**; the compact layout is P3 (L).

**S7. `FieldTransform` has one spacing and no orientation.** [B A9] Apps
B3, B7.
Evidence: `const FieldTransform({this.origin, this.cellSize = 1.0})`
(fields.api:108-120); DICOM and solver grids are anisotropic and
oriented. 41 non-test files read `cellSize`. Added later, per-axis
spacing would be silently mis-sampled by every 1.0 reader of `cellSize`.
Smallest change: a sentence on `cellSize` now: it is the spacing on all
three axes; a minor may add per-axis spacing and an orientation, and
`cellSize` then throws for a transform that has them, so a 1.0 reader
fails loudly. The members (`spacing`, `orientation`, two optional
document keys) come with the volume work. Size S. **Recommendation:
sentence now, members later** (P3 with volumes; S whenever).

**S8. `Tap3D` promises hover in the wrong place.** [C A5] Apps C1, C6, C7,
C8, D5, D6.
Evidence: "Hover, a drag, the pointer's pressure would each be a field
here, not a parameter added to every handler written against 1.0"
(`flutter3d_app/lib/src/declarative/scene_widgets_input.dart:215-217`).
Delivered as written, every `onTap` written against 1.0 would start
receiving hovers.
Smallest change: rewrite it: "a minor adds what a tap carries here
(pressure, buttons, the device kind); hover and drag arrive through
callbacks of their own". Size S. **Recommendation: sentence now**;
`onHover(Hover3D)` in rc.3 (§2 a6).

**S9. A view's output alpha has no contract.** [D A1, D H4, A N-4] Apps
A1, A7, D1, D2, D4, D6, D8, B8.
Evidence: capture forces opaque (S4's line); the composite keeps the
scene's alpha (`flutter3d_shaders/shaders/post/composite.frag:684`); the
`clearColor` doc says nothing about it (`flutter3d_app/lib/src/declarative/scene_widgets.dart:211-213`);
no test sets a clear alpha of 0. Product pages, stickers and camera
overlays depend on it (audit 15:257), and whatever rc.2 happens to do
becomes what people rely on. The presenter is a function type that gains
no parameter in 1.x and learns the colour space from the frame's
`TextureDescriptor` (HAL.md:66-73, `3551db003`); the alpha mode belongs
beside it.
Smallest change: check a clear alpha of 0 on the four presenters, then
one CONTRACTS sentence on what a view with alpha below 1 shows (straight
or premultiplied), and that the alpha mode travels on the frame's
descriptor beside its colour space. Size S plus one golden per backend.
**Recommendation: do now.**

Checked and **not seams**:
- **`EduDataSource` is the general feed** (sim.api:831, 2648, 618) [B A8].
  A `typedef DataSource = EduDataSource` is additive in any minor. NOTE,
  P2, S.
- **XR hit test, camera image, image tracking, plane polygons** [A A-12,
  C A9]. `XrCapability` is open, `XrFrame` and `XrSessionRequest` take
  optional fields and `XrSession` is a base class whose non-core members
  have bodies (app.api:971-993); all additive. One guidance line for rc.3:
  5G puts `hitTest` on `XrSession` with a refusing default and a
  capability, not on `WebXrSession` alone (`1.0-rc1-plan.md:705`), or a
  later base member collides with it.
- **`ModelDecodeContext` hands the whole file** (core.api:3374-3378) [B C1]
  and **`PassContributor` cannot answer a pick** [B C4]: a final context
  gains members, and a member with a body on an abstract base is additive.
- **NOTE: `1.0-rc3-plan.md:248` is stale.** It lists "`FramePresenter`
  takes one present request" among the seams done in rc.2; the tree keeps
  the function type (app.api:187) by the decision written in HAL.md:66-73
  (`3551db003`). Correct the plan line. [C E3]

## 2. Recommendations by surface

Ranked within each surface by the number of apps that hit them.

### (a) Application API

| # | Finding | Sev. | Pri. | Apps | Evidence | Proposal | Kind, size |
|---|---|---|---|---|---|---|---|
| a1 | **No widget follows a 3D point outside the game layer** [A A-4, B A7, C A4, D A11] | GAP | **P1** | 19: A1–A5, B1, B4, B5, B6, B8, C2–C5, C8, D4–D7 | apps call `projectPoint` (core.api:6461) in `onFrame` and raycast for occlusion; F5 builds the widget in `flutter3d_game_ui` (`1.0-rc3-plan.md:209`), and 5A builds hotspots inside `ModelViewer3D` (`1.0-rc1-plan.md:699`): two implementations, neither reachable from `Scene3D` | `Anchored3D({SceneNode? node, WorldPosition? position, Widget child, Offset offset, bool occlude, bool clamp, leader})` in `flutter3d_app` as a `Scene3D` child; F5's HUD and 5A's hotspots wrap it | additive, S–M |
| a2 | **`OrbitCamera3D` is a start position, not a controller** [A A-5, D A3] | AWKWARD | **P1** | 14: A1–A8, B4, D1, D4–D7 | "a rebuild with other numbers does not put it back" (`scene_widgets_input.dart:12-18`); no pan, auto-rotate, pitch or yaw limits, `enabled`; `animateTo({yaw, pitch, seconds})` only (core.api:3817); `Scene3D` hands every drag to the last orbit | `OrbitCamera3D(controller:)` with `OrbitCamera3DController` (`frame(Aabb3)`, `flyTo({target, distance, yaw, pitch, duration})`, `reset()`, `autoRotate`, `enabled`); `minPitch`/`maxPitch`/yaw limits, pan; `animateTo` gains `target` and `distance`; `Scene3D(gestures:)` lets a hit claim a drag first. **The same controller in 5A**, not a second one | additive, M |
| a3 | **Many views share nothing** [A A-3, C A3, D A2] | GAP | **P1** | 11: A1, A2, A5, C1, C5, C8, D1, D2, D4, D5, D8 | each `Flutter3dView` opens a device at 1280×720 and a `Renderer` unless borrowed (`flutter3d_app/lib/src/view/flutter3d_view.dart:563-588`) and warms up by default (app.api:733); on the web a presenter blits into `device.canvas` and returns one `HtmlElementView` (`flutter3d_webgl/lib/src/webgl_frame_presenter.dart:44-67`), so a device shows in one widget and a page meets the browser's cap on live contexts; `Model3D` owns and disposes its asset (`scene_widgets.dart:1103-1110`); whether one `Renderer` or `Scene` may serve two live views is written nowhere | `Flutter3dScope` (an inherited widget) holding a device, a renderer, a `ModelAssetCache` reference-counted over `ResourceCache` (core.api:4746) and one frame driver with a shared cap; `Flutter3dView` with default `DeviceSettings` reads it; `Model3D(asset:)`; a CONTRACTS sentence on sharing a renderer and a scene; on the web, presenters that own a canvas per placement (WebGPU: a context per canvas; WebGL2: copy into per-view `ImageBitmapRenderingContext`s). Document today's web limit in `site/content/core/session.md` now | additive, M (scope) + M (web presenters) |
| a4 | **Declarative layer stops at the first configuration** [A A-6, C A10, D A4, B A4] | AWKWARD | **P1** for variant, parts and layers; P2 rest | 12: A1, A3, A4, B1, B5, B6, B7, C2, C8, D1, D2, D5 | `Model3D` has `animation`, `playing`, `speed` and nothing else (app.api:422-433); `Material3D` takes no `extensions:` (app.api:349-369); `ModelInstance`'s slot table is private; a picked node does not lead back to its document node | `Model3D(variant:, parts: Map<String, Part3D>, morphs: Map<String, double>, time:, shareMaterials:)`, `Part3D(visible, tint, outline, layerMask)`; `Material3D(extensions:)`; `Environment3D(source:, rotation:, intensity:)`; `ModelInstance.materialNamed`, `indexOf(SceneNode)`, `extrasOf(SceneNode)`; `MorphState.setWeight(String, double)` | additive, S each |
| a5 | **Picking: instances and contributors** (after S1) [B A1, C A2, B C4] | GAP | **P1** instances; P2 contributors | 8: B1, B2, B5, B6, B7, B8, C1, C7 | S1's evidence; `ObjectIdFrame` ids nodes (core.api:3725-3733); splats and contributors are never hit | `HitResult.instanceIndex`, `ObjectIdFrame.instanceAt(x, y)`, a per-instance ray test over `readTransform`; `PickResult.depth`/`position` (needs b5); `PassContributor.hitTest(LocalRay)` and `encodePick` with null defaults | additive, M |
| a6 | **Hover and long press** (after S8) [C A5, D A10] | GAP | **P1** | 6: C1, C6, C7, C8, D5, D6 | `Mesh3D`/`Model3D` take `onTap` only (app.api:401-433) | `onHover(Hover3D)` (enter, move, exit, the `HitResult`) and `onLongPress(Tap3D)` | additive, S |
| a7 | **Transparent output and cut-out stills** (after S4, S9) [A A-13, D A1] | GAP | **P1** | 9: A1, A3, A7, B8, D1, D2, D4, D6, D8 | S4, S9 | `capturePhoto(alpha: PhotoAlpha.keep)` (an open class, default `opaque`), the same on `savePhoto`; alpha from coverage before tone mapping, a premultiplied PNG | additive, S–M |
| a8 | **Drawing on demand** (after S3) [B A3, D A5] | AWKWARD | **P1** | 10: B1, B2, B3, B5, B7, B8, C1, D3, D5, D8 | S3 | `Flutter3dEngine.requestFrame()`; the orbit's damping and the loaders request while they move | additive, S |
| a9 | **A public network source** (after S2) [A A-2, C A13] | SCHED in part (5A, 5J) | **P1** as a shape | 6: A1, A5, C2, C7, C8, D8 | no HTTP `AssetSource` ships (core.api:580-598) | 5A or 5J exports `NetworkAssetSource(Uri, {headers, cache})` with `AssetRead` progress, byte ranges (for `SplatRangeReader`), cancel, ETag revalidation and relative glTF URIs, rather than keeping it inside the viewer | additive, M |
| a10 | **An imperative view has no hit entry** [B A2] | GAP | **P1** | 5: B1, B3, B5, B6, B7 | `Flutter3dView` has no tap callback (app.api:143-165) | `Flutter3dView(onTap: void Function(Tap3D))`, `Flutter3dEngine.hitTest(Offset) → Tap3D?` | additive, S |
| a11 | **Accessibility stops at `SceneSemantics`** [C A4, D A9] | GAP | **P1** | 7: C1, C2, C3, C8, D3, D5, D8 | the app recomputes `semanticObjectsFor` on every camera move (app.api:604-609, 1112); reduce motion is read only in `flutter3d_game` (`flutter3d_game/lib/src/config/accommodations.dart:45`); `FlashLimit` is in `game_ui` (game_ui.api:9) | `Scene3D(semantics: true)` announcing children with a new `semanticsLabel:` on `Mesh3D`/`Model3D`, refreshed on camera change; `Model3D` and `Particles3D` honour `MediaQuery.disableAnimations` | additive, S |
| a12 | **Gizmo and snapping outside the editors** [A A-7, B A12, C A6] | GAP | P2 (in 5E) | 9: A2, A7, A8, B1, B6, B7, C5, C6, C8 | `EditorGizmo` and `GizmoContext` are bound to a `Level` (editor_core.api:211-215, 390-399); the modeller's handles and snapping are app code | `TransformGizmo` over any `SceneNode` (translate, rotate, scale, local or world, snapping increments, drawn through `MeshOverlay`, core.api:3322) and a `Snapper` over `MeshPicker`/`Raycaster`, in 5E's `flutter3d_viewer_kit` with a NavCube | additive, M |
| a13 | **Outside 3D widgets cannot be written** [C A1, C C2] | GAP | P2 | 6: C1, C2, C5, C6, C7, C8 | `_Scene3DScope` and `_SpatialState` are private (`scene_widgets.dart:483-543`); `Mesh3D` takes a `MeshGeometry` only | public `Spatial3DState<W extends Spatial3D, N extends SceneNode>` with `createNode(Spatial3DContext)` and `updateNode(N, W? old)`; `Instanced3D`, `Polyline3D` on it | additive, M |
| a14 | **Frame sequences and video export** [C A7, D R2] | GAP | P2 | 5: C1, C5, C8, D1, D2 | the app steps `ManualTime`, renders and reads back per frame; capture sets temporal AA and motion blur aside (`photo_capture.dart:384-401`) | `FrameSequence` (scene, camera, size, rate, `ManualTime` → `Stream<CapturedImage>`); `capturePhoto(shutter:)` averaging sub-frames; encoders outside | additive, M |
| a15 | **`Scene3D` draws through one camera** [C A11] | AWKWARD | P2 | 3: C2, C5, C6 | "it draws through the `Camera3D` built last" (`scene_widgets.dart:1100-1103`) | `Camera3D(viewport:, priority:, layerMask:)`, opt-in | additive, S–M |
| a16 | **A configured instance cannot be exported** [A A-9] | GAP | P2 | 3: A1, A3, A7 | writers take a `ModelDocument` (core.api:6205-6213, 5870) | `ModelInstance.toDocument({source})` applying variant, visibility and material scalars | additive, M |
| a17 | **Morph targets: 8 active** (the 8192-vertex part is bug 1) [D A8] | GAP | P2 | 3: D1, D8, A6 | `MorphTexture.pack(mesh, {limit = 8})` (`flutter3d_core/lib/src/geometry/morph_texture.dart:55`), `maxMorphTargets` a getter (`instanced_mesh_node.dart:386-387`) | blend up to 8 nonzero targets out of any number, chosen per draw | additive, M |
| a18 | **Live label textures copy per edit** [A A-16] | AWKWARD | P2 | 2: A4, A7 | `WidgetTexture.draw` makes a new texture each call (app.api:801-805) | `WidgetTexture.into(TextureHandle, {mips})`, a GPU copy on Impeller where flutter_gpu allows | additive, S–M |
| a19 | **The engine's strings are English and Russian** [C A12] | NOTE | P2 | 2: C3, C8 | app.api:105, 121 | document a `Flutter3dAppLocalizations` subclass, or let the delegate take an app's table | S |
| a20 | Smaller asks, one app each | GAP | P3 | D4: `AnimationGoal` is `abstract final` (core.api:219), so an app writes no goal; D3: no spectrum in `flutter3d_audio` though `flutter_soloud` has one (audio.api:7-27); D7: `DeviceClass` has phone, web, desktop only (core.api:1244-1253); A6: `ClothObstacle` has no rotation (physics.api:129-132); C3: LTI deep linking (`LtiMessageType`, education_lti.api:108-115, open); C6: `editInIsolate` runs on the UI thread on the web (`flutter3d_mesh/lib/src/isolate_run.dart:17-21`) | each additive, S–M |

### (b) HAL and the backends

| # | Finding | Sev. | Pri. | Apps | Evidence | Proposal | Kind, size |
|---|---|---|---|---|---|---|---|
| b1 | **No GPU drawing or zero-copy presentation on Linux** [B B4, D H2] | GAP | **P1** for the acceptance line and the constants | 6: B1, B3, B5, B6, B7, D7 | Linux Impeller "No" in all three columns (SUPPORT.md:37); "a Linux game draws through the CPU backend unless its runner turns Flutter GPU on" (SUPPORT.md:101-109); 5W names "Vulkan or Metal elsewhere" and no Linux presenter (`1.0-rc1-plan.md:707`); `NativeHandleKind` has no dma-buf or EGLImage (hardware.api:875-891) | name Linux in 5W's acceptance with a presenter (a Flutter external texture over a dma-buf) and a conformance tier; `NativeHandleKind.dmaBuf` and `eglImage` | additive, S (constants), L (inside 5W) |
| b2 | **Video and camera frames reach the GPU as RGBA by host copy** [D H1] | SCHED (5A), shape P1 | **P1** | 5: D1, D2, D4, D6, A5 | `overwriteTexture(…, ByteData rgba, …)` (hardware.api:720); Impeller refuses `importTexture` (`flutter3d_impeller/lib/src/gpu_device.dart:1225`); `textureExternalOES` "has no call site at all" (`flutter3d_hardware/lib/src/formats.dart:66`) | 5A's `VideoTexture` takes two planes (`r8UNormInt` + `r8g8UNormInt`) and converts on the GPU; `PlatformTextures<HTMLVideoElement>` on WebGL2 and WebGPU | additive, M |
| b3 | **No 16-bit integer single-channel formats** [B B2] | GAP | P2 | 3: B3, B4, B7 | `TextureFormat` has `r16Float` (hardware.api:1502), exact only to 2048, no `r16UInt/r16SInt/r16UNorm` | the three formats with fixed indices, `textureFormatSupport`, a conformance check | additive, S per backend |
| b4 | **Readback is eight-bit colour only** [C B1] | GAP | P2 | 3: C7, C1, B1 | `readbackFormats = {r8g8b8a8UNormInt, b8g8r8a8UNormInt}` (hardware.api:1757) | `DeviceFeature.floatReadback`, `depthReadback`; `readback` of `r32Float` and depth where reported | additive, S–M |
| b5 | **3D textures and compute on Impeller** [B B1] | GAP (upstream) | P3 | 4: B3, B7, C2, B2 | HAL.md:1158 and :1201 (columns cpu, webgl, webgpu, impeller, wgpu: `texture3D` yes, yes, yes, no, no; `compute` yes, no, yes, no, yes) | file `texture3D` with 5L's `ComputePass` proposal; a `VolumeAtlas` that tiles 3D into 2D for one stage on every backend | additive, M |
| b6 | **No pipeline cache, no startup number** [D H3] | GAP | P2 | 2: D7, D8 | no snapshot names a pipeline cache; `ViewSettings.warmUp` compiles at every start | `DeviceRequest(pipelineCache: ByteData?)` and `GraphicsDevice.pipelineCacheData()` with refusing defaults; a time-to-first-frame row in R0 | additive, M; R0 row S |
| b7 | **WebGPU points are one pixel** [B B3] | NOTE | P1 (docs) | 2: B6, B8 | `PrimitiveType.point`, `DeviceFeature.pointPrimitives` | say so beside HAL.md's feature table, so 5B and plugins draw quads | S |

### (c) Plugin API

The 32 apps ask little of it: none needs the ECS, the bus or the loop
systems to ship [D P3, C C1]. What they ask:

| # | Finding | Sev. | Pri. | Apps | Evidence | Proposal | Kind, size |
|---|---|---|---|---|---|---|---|
| c1 | **A decoder is handed the whole file** [B C1] | AWKWARD | P2 | 5: B1, B3, B4, B6, C7 | `ModelDecodeContext({bytes, request, resolveUri})` (core.api:3374-3378) | `ModelDecodeContext.read(AssetByteRange)` and `progress` | additive, S |
| c2 | **`ModelDocument` grows by defaulted getters** [B C2, B A5] | NOTE | — | B1, B6, B7, B8, A8 | `splats` arrived that way (core.api:3400-3419) | carry `lines` (and later `volumes`) the same way; **never a topology field on `MeshData`**, which a 1.0 `ModelWriter` or `SkinningHook` would read as triangles | — |
| c3 | **A full-screen step cannot read its last output** [D P2] | AWKWARD | P3 | 2: D3, D2 | a `fullscreen` stage reads `scene` and `sceneDepth` (site `material-language.md:196`) | `FullscreenEffect(history: true)` binding `previous` | additive, S |
| c4 | `ModelFormat` is a final class of constants with a public constructor (core.api:3421-3431) [A A-19] | NOTE | — | A8 | — | good shape: a 3MF plugin names its format without core | — |

### (d) Material API and the material language

Each item below is a version-5 addition under "How the material language
grows" (CONTRACTS:950-1005), so older files keep compiling. Taken
together they are one row.

| # | Finding | Sev. | Pri. | Apps | Evidence | Proposal | Kind, size |
|---|---|---|---|---|---|---|---|
| d1 | **The vertex block cannot face the camera** [B D2, C D2, D M3] | AWKWARD | **P1** | 6: B7, B8, C1, C7, C8, D6 | inputs are `position`, `objectNormal`, `world`, `normal`, `uv`, `color`, `origin`, `instance`; "It cannot sample a texture" (site `material-language.md:144-155`) | inputs `cameraPosition`, `cameraRight`, `cameraUp`, `viewport` | additive, S |
| d2 | **Sixteen built-ins** [A A-15] | GAP | **P1** | 3: A3, A4, A7 (and bug 5) | `dot` … `cos`; "`exp` and `atan2` join when a version of the material language says so" (`flutter3d_core/lib/src/formats/material_language/material_ast.dart:629-654`) | `exp`, `atan2`, `reflect`, `refract`, `cross` | additive, S |
| d3 | **No built-in time and no globals** [D M1] | GAP | P2 | 5: D3, D2, D5, D8, C1 | no clock among the inputs (`material_ast.dart:150-170`); the reference's own first example declares `uniform float time` | `time`, `deltaTime`, `frame`, `fragCoord`; a `globals { … }` block bound once a frame from a `SettingsSlot` | additive, M |
| d4 | **Data colours** [B D3, C row 1.12] | AWKWARD | P2 | 4: B3, B4, B7, C1 | a LUT is the material's own texture; exact colour needs `forMeasurement()`, which also turns off edge smoothing (`render_settings.dart:2870-2887`) | `colormap(lut, value, lo, hi)`; `RenderSettings.dataColors()` (exposure 1, tone map, bloom and auto exposure off, AA kept) | additive, S |
| d5 | **No scalar attribute** [B D2] | AWKWARD | P2 | 2: B7, B4 | the vertex layouts are frozen float32 (S6) | after S6's sentence, a `scalar` attribute through a new layout variant | additive, M |
| d6 | **No uniform arrays** [D M2] | GAP | P2 | 1: D3 | none in `formats/material_language/` | fixed-length std140 arrays; until then the reference says "a texture through `writeTexture`" | additive, M |
| d7 | **Polyline material is closed** [D M3] | AWKWARD | P2 | 2: D6, D4 | `RenderMaterial.polyline` has width and viewport only (core.api:4495) | `dash`, `gap`, `flowSpeed` (the texcoord already carries metres) | additive, S |
| d8 | **Three glTF layer textures are kept and not drawn** [A A-14] | AWKWARD | P2 | 2: A3, A4 | clearcoat normal, anisotropy, specular and iridescence textures "are kept for export and not drawn" (`site/content/core/rendering.md:774`) | `pbrLayeredFull`, chosen by `withLayers` when such a texture is present, on 16-sampler devices | additive, M |
| d9 | **No loops, no 3D sampling** [B D1, C D1] | GAP | P3 | 5: B3, B7, C2, B4, A4 | "anything a material must not do: sample a texture nobody binds, loop, or write a global" (site `material-language.md:7`); `sampler3D` reserved | a counted `for` with a constant bound; `texture3d name;` gated on `DeviceFeature.texture3D` (b5) | additive, M–L |
| d10 | **No cube or LOD sampling, no environment input, no scene colour behind** [A A-15] | GAP | P3 | 3: A3, A4, A7 | `textureLod` and `scene_texture` reserved | `sampleCube`, `environment(dir, roughness)`, `sceneColor` in translucent surfaces | additive, M |
| d11 | **A material cannot write depth** [B D4] | GAP | P3 | 3: B2, B6, B8 | — | `out depth` with the early-z cost written down | additive, M |
| d12 | The reference does not say which space `normal` and `view` are in [A N-2] | NOTE | P1 | A8 | site `material-language.md:70` | one sentence | S |

### (e) Shaders, render passes, lighting

| # | Finding | Sev. | Pri. | Apps | Evidence | Proposal | Kind, size |
|---|---|---|---|---|---|---|---|
| e1 | **Lines and points as data** [A A-21, B A5, B A6] | GAP | **P1** draw range and live points; P2 lines node | 8: A8, B1, B6, B7, B8, C1, D6, A2 | `LineStripNode` is one strip, one colour, one width (core.api:2680-2690); no draw range on `MeshNode`/`DeviceMesh` though the HAL has `IndexWindow`; glTF lines are dropped (bug 3); 5B's `PointCloudNode` reads PLY and LAS and names no writable buffer | `MeshNode.drawRange` (first index, count); `PointCloudNode.live(capacity)` with `write(positions, {colors, offset})`, drawn as quads, in 5B; `LineSetNode` (per-vertex colour, width in px or metres, GPU expansion) beside 5B's points; `ModelDocument.lines` | additive, S + S + M |
| e2 | **Clip planes for apps** (5B) [A A-20, B E4] | SCHED, acceptance | **P1** | 7: A2, A5, A8, B1, B3, B4, B7 | 5B reads "clip planes as a renderer setting with the material-level discard and the gizmo hook" (`1.0-rc1-plan.md:700`); caps, boxes and picking are not named | 5B's acceptance names N planes and a box, per-node opt-out, `Raycaster`/`pick` honouring the planes, and either section caps (stencil) or `ClipPlane.cap` as a stated 1.x addition | additive, M |
| e3 | **Image-based light is eight-bit, host-convolved, fixed** [A A-8] | GAP | **P1** | 5: A1, A3, A4, A5, A7 | `EnvironmentMap` builds RGBA8, "a sun four hundred times brighter than the sky around it clamps to white" (`flutter3d_core/lib/src/engine/render/environment_map.dart:238-245`); no rotation or intensity on `Scene.environment` (core.api:4864-4900) | `EnvironmentMap.fromHdr(device, HdrImage, {size, levels})` filtered on the device as a probe is; `Scene.environmentRotation`, `environmentIntensity`; `equirectToCubeFaces(bilinear:)` | additive, M |
| e4 | **Custom stages on every backend** [B E1, C E1] | GAP | P2 | 8: A4, B2, B3, B4, B7, C1, C2, C7 | the hook compiles `.f3dmat` only; a `.f3dshaders` bundle is packed "inside this repository" by `flutter3d_webgl/tool/pack_shaders.dart` (`site/content/core/rendering.md:842`) | a `draw` kind (vertex and fragment bodies, declared attributes and instance data), or `assets_src/**/*.f3dstage` against the shader ABI, compiled by the same hook | additive, M |
| e5 | **Surface-buffer depth precision** (the range is bug 4) [B E2] | AWKWARD | P2 | 3: B1, B4, B8 | edges, AO, fog, decals, DoF, `sceneDepth` read it | an r32Float depth target where `float32Renderable` | additive, M |
| e6 | **A camera or video plate behind the scene** [D R1] | AWKWARD | P2 | 5: D1, D2, D4, D6, B8 | a `FullscreenEffect` at `afterOpaque` testing `sceneDepth` against "a million where nothing was drawn" | `SkySettings(backdrop: TextureHandle?, backdropFit:)`; phone AR needs it too | additive, S |
| e7 | **No shadow catcher** [A A-10] | GAP | P2 | 3: A1, A2, A3 | the language reads no shadow factor apart from `lit` | `LightingModel.shadowCatcher` and `ShadowCatcher3D` | additive, S–M |
| e8 | **`SceneEncodeRequest` draws all or nothing** [A A-22] | GAP | P2 | 2: A4, A8 | no mask, subset, cull or stage override (core.api:4942-4949) | optional `layerMask`, `meshes`, `cullMode`, `overrideStage` | additive, S |
| e9 | **Feature edges are a look of the editor and accessibility** [B row 1.14] | AWKWARD | P2 | 2: B1, C6 | `ViewportShading.outline`, `HighContrastSettings.depthEdge/normalEdge` (core.api:5958, 2306), read from the half-float depth | an `EdgeSettings` in `RenderSettings` independent of the looks; or glTF lines once e1 lands | additive, S |
| e10 | **Panoramas as content** [A A-17] | GAP | P3 | 1: A5 | one `SkySettings.cubemap`; `equirectToCubeFaces` nearest-texel by design (`environment_map.dart:109-117`) | `PanoramaNode` (tiled, blend, yaw) on `RenderStepAddon`, or outside | additive, M |

## 3. Bugs found

Separate from features; each may change behaviour where the contract
already says what is right (`1.0-rc3-plan.md:38-40`).

1. **Morphs vanish on a mesh past 8192 vertices.** `MorphTexture.pack`
   makes the texture one texel per vertex wide (`final width =
   mesh.vertexCount`, `flutter3d_core/lib/src/geometry/morph_texture.dart:60`)
   while `maxTextureDimension2D` defaults to 8192 (hardware.api:518); the
   upload throws, and the loader warns and draws the base shape
   (`flutter3d/lib/src/engine/assets/model_asset.dart:334-346`). An ARKit
   head of 10 k vertices loads expressionless. Fix: wrap the deltas into
   rows at the device limit and address them by `vertex % width`,
   `vertex ~/ width` in `lib/morph.glsl` and the CPU stage. S. (The
   8-target cap beside it is a stated limit, a17.) [D A8]
2. **The web canvas is 1280×720 whatever the layout.** `Flutter3dView`
   opens every device at 1280×720 (`flutter3d_app/lib/src/view/flutter3d_view.dart:567-569`)
   and `fixedResolution` is true on the web (`flutter3d_app/lib/src/backend_web.dart:22-42`),
   whose doc says "what size is the application's", but the view gives the
   application no knob short of opening its own device; a 2560×1440 window
   shows a stretched 720p frame, and a resize keeps it. Fix:
   `DeviceSettings.canvasSize` (fixed, or layout × DPR with a cap), and on
   WebGPU, which copies into its canvas, a reconfigure on resize. S–M.
   Apps A3, A5, A7, A8. [A A-11]
3. **glTF lines and points are dropped silently.**
   `flutter3d_core/lib/src/formats/gltf/gltf_primitive_mode.dart:99-103`
   returns no indices for `points`, `lines`, `lineLoop`, `lineStrip`; CAD
   exports carry edges that way. Fix now: a load warning naming the
   primitive (S); then `ModelDocument.lines` and e1 (M). Apps B1, A8.
   [B A5]
4. **Depth effects stop at 65 km, and no document says so.** The surface
   buffer is allocated in `hdrFormat` (`flutter3d_core/lib/src/engine/render/renderer.dart:3463`),
   r16g16b16a16Float on every backend (`flutter3d_impeller/lib/src/gpu_device.dart:451`
   and the three others), and its `a` is "depth along the view axis in
   metres" (CONTRACTS:1215, `flutter3d_plugin_api/API.md:888`): it caps at
   65 504 m and steps 8 m at 10 km. Fix now: the range in both tables (S);
   the precision option is e5. Apps B1, B4, B8. [B E2]
5. **Two examples in the material-language reference do not compile.**
   `site/content/reference/material-language.md:173, 190` call `exp`,
   which is not among the sixteen built-ins (`material_ast.dart:629-636`).
   Fix: rewrite them for version 4 or add `exp` in version 5 (d2), and a
   test that compiles every `f3dmat` block of the reference. S. [A N-1]
6. **`DeviceMesh.overwriteVertices` leaves the picking copy stale.** It
   writes the device buffer and grows the box but never touches
   `source` (`flutter3d_core/lib/src/engine/geometry/device_mesh.dart:231-281`),
   so a tap after a reshape hits the old surface; the node's bounds cache
   compares the mesh by identity and needs `markBoundsDirty` by hand. Fix:
   write the overwritten positions into `source` when it is kept, and let
   `MeshNode` compare `mesh.version`, which the call already bumps. S.
   Apps C1, C6. [C A8]

NOTEs beside them: `flutter3d_matter`'s README does not say in its first
line that it is the physical-materials catalogue, not the Matter
smart-home protocol [D app 5]; the pick and velocity passes keep the
engine's vertex stages, documented (site `material-language.md:155`), so
glyphs moved in a vertex block are picked where they were not drawn,
which the raycaster's and `ObjectIdFrame`'s docs should repeat [C D3];
on the web a click gives the platform view the keyboard focus
(`site/content/strategy/demo.md:18`), which strands a keyboard-only user
[C row 3.10]; no web size is measured for a viewer-only app [A N-5].

## 4. Extension packages outside core

Merged from the four groups; each names the apps and the core seam or
addition it needs.

| Package | What | Apps | Needs in core |
|---|---|---|---|
| `flutter3d_viewer_kit` (5E) | also a `TransformGizmo`, a `Snapper`, a NavCube, BCF viewpoints, a section-cap UI | A2, A7, A8, B1, B6, B7, C5, C6, C8 | a12, S1, e2 |
| `flutter3d_annotations` | anchored labels with leader lines and decluttering, hotspots, callouts, a semantics bridge | C2, C4, C5, C8, B4 | a1, a11 |
| `flutter3d_charts` | bars, scatter, surfaces, axes, legends, colormaps, hover, transitions | C1, C3, B7 | a13, a5, a6, d1, d4 |
| `flutter3d_media_export` | GIF, APNG, animated WebP; H.264/HEVC through AVAssetWriter, MediaCodec, WebCodecs, ffmpeg | C1, C5, C8, D1, D2, D8 | S4, a7, a14 |
| `flutter3d_video` | `VideoTexture` adapters (`video_player`, `camera`, `media_kit`), biplanar upload, web video elements | D1, D2, D4, D6, A5 | b2 |
| `flutter3d_arkit`, `flutter3d_arcore` | `XrSession`s with hit test, image tracking, face blendshapes and the camera feed | A2, A4, A6, C4, D1, D6 | XR shapes (§1 "not seams"), e6 |
| `flutter3d_studio` | HDRI presets, shadow catcher, turntable, camera bookmarks, cut-out stills, softbox rigs | A1, A3, A4, A7 | e3, e7, a7, a2 |
| `flutter3d_commerce` | variant chips bound to an instance, rules and price hooks, AR handoff of the configured instance | A1, A3, A4 | a16, 5A's launch |
| `flutter3d_network` (or in `flutter3d_app`) | `NetworkAssetSource` with ETag cache, ranges, CDN signing hooks | A1, A5, C7, C8, D8 | S2, a9 |
| `flutter3d_volume`, `flutter3d_dicom` | ray-march contributor with transfer functions and MPR; DICOM series into an anisotropic field | B3, B7, C2 | S7, b3, b5, d9, e4 |
| `flutter3d_isosurface` | marching cubes or dual contouring over `HostField`, on the CPU into a `MeshGeometry`, later through `ComputeStep` | B2, B3, B7 | nothing for the CPU path (`MeshBuilder`, `overwriteVertices`, `mesh =`; bug 6's fix); the GPU path needs b5 |
| `flutter3d_tiles`, `flutter3d_geo` | 3D Tiles 1.1, quantized mesh, WMTS, screen-space-error LOD; an ECEF globe and GeoJSON | B4, C7 | c1, b3; `GeoOrigin.frame` beyond `enu` (matter.api:122) |
| `flutter3d_pointcloud_formats` | LAZ, E57, COPC into 5B's `PointCloudNode`; attribute colouring | C7, B6 | e1 |
| `flutter3d_ifc`, `flutter3d_step` | web-ifc over FFI or Wasm, OCCT tessellation, property sets into `extras` | B1 | c1, a4 (`extrasOf`) |
| `flutter3d_molecule` | PDB, mmCIF, BinaryCIF; ball-and-stick, cartoon, SES | B2 | a5, d11 |
| `flutter3d_urdf`, `flutter3d_ros` | URDF and COLLADA; rosbridge or Foxglove, PointCloud2, TF, bag replay | B6 | e1, b1 |
| `flutter3d_fields_io`, `flutter3d_colormaps` | VTK, VTU, EnSight, CGNS readers; perceptual LUTs and a legend | B7, B3, B4, C1 | d4, d5 |
| `flutter3d_mqtt`, `flutter3d_opcua` | feed adapters into `ProbeReading` with quality | B5, D5 | `DataSource` typedef (NOTE) |
| `flutter3d_astro`, `flutter3d_attitude` | ephemerides, catalogues, sidereal time; a `HeadTracker` with true north on iOS and Android, outside the stereo package | B8, B4 | e6 |
| `flutter3d_print` | 3MF read and write, self-intersection and wall checks, a toolpath layer view | A8 | e1, c4 |
| `flutter3d_tour` | `PanoramaNode`, room graph with transitions, floor-plan overlay | A5 | e10, a2 |
| `flutter3d_room`, `flutter3d_indoor` | room shells from a plan; IMDF and GeoJSON floors, a routing graph, a blue dot, route styling | A2, D6, D5 | d7, a12 |
| `flutter3d_fashion`, `flutter3d_face`, `flutter3d_pose` | garment-to-avatar binding and body capsules; ARKit-52 and MediaPipe name tables; landmarks to joint rotations | A6, D1, D4, D8 | a17, a4 (`morphs:`), an open goal base (a20) |
| `flutter3d_gems` | a faceted-gem `LightingModelAddon` with a back-face pass | A4 | e8, d10 |
| `flutter3d_label` | live canvas textures with dirty-rect upload, dieline helpers | A7 | a18 |
| `flutter3d_audio_analysis` | FFT bands, onsets and beats into a bands texture or globals | D3, D2 | d3, a20 |
| `flutter3d_text3d` | TTF and OTF outlines, extruded and bevelled text | D2, D6, D7 | — |
| `flutter3d_home_widgets` | headless CPU rendering in a background isolate for WidgetKit and Glance | D8, D5 | a recipe for `CpuDevice` (cpu.api:710-716) |
| `flutter3d_embedded` | flutter-pi and elinux presenters over dma-buf, a persistent pipeline cache, a startup probe | D7 | b1, b6 |
| `flutter3d_lms` | SCORM and cmi5 packaging, LTI deep linking and roles | C3, C4 | a20 (`LtiMessageType` is open) |

## 5. What this changes in the rc.3 plan

**Into "Seams done in rc.2"** (§1): `Renderer.pick(PickRequest)` with
`PickResult` (S1); `capturePhoto`'s `PhotoRows` (S4); the output-alpha
check and sentence (S9); and five sentences: `https:` is never the
engine's in the shared table (S2), `continuous: false` draws on rebuild or
request (S3), the instance record is fixed for 1.x (S5), the vertex-layout
rule is scoped to its four layouts (S6), `cellSize` throws for an
anisotropic transform (S7), hover arrives through its own callback (S8).
Correct the `FramePresenter` line at `1.0-rc3-plan.md:248`.

**A new step-4.4 row, before 4.5, so that 5A and 4.6B build on it:**
**4.4J, the application layer** (`flutter3d_app` `declarative/` and
`view/` outside 4.4A's, 4.4D's, 4.4G's and 4.4I's files): `Anchored3D`
(a1), the orbit controller (a2), `Flutter3dScope` (a3), `Model3D(variant:,
parts:)` and `Material3D(extensions:)` (a4), `HitResult.instanceIndex` and
the instance pick (a5), `onHover`/`onLongPress` (a6), `capturePhoto(alpha:)`
(a7), `requestFrame` (a8), `Flutter3dView(onTap:)` (a10), `Scene3D(semantics:)`
and reduce motion (a11). L. The P2 items of (a) are its second half.

**Moves:** F5's anchored widget moves from 4.6B's `flutter3d_game_ui` to
4.4J's `Anchored3D`, and 4.6B's F5 becomes the HUD skin over it
(`1.0-rc3-plan.md:209`). 5A takes 4.4J's controller for `ModelViewer3D`'s
limits and auto-rotate and its anchored widget for hotspots, and exports
the network source (a9) instead of keeping it inside the viewer.

**Acceptance lines for rows already planned:** 5A, the two-plane video
path and web video import (b2); 5B, e2's list, `PointCloudNode.live`
(e1), right-to-left text (44 N4), quads for points on WebGPU (b7); 5G,
`hitTest` on `XrSession`'s base; 5W, Linux named with a presenter and
the `dmaBuf`/`eglImage` constants (b1); 5E, the gizmo, the snapper and a
NavCube (a12); R0, a time-to-first-frame row (b6).

**New P1 rows of step 4.6:** the six bugs of §3 (S–M together, may enter
at any point); material language 5's cheap half (d1, d2, d12) and
`MeshNode.drawRange` (e1); HDR environment maps with rotation (e3).
**P2**, each row's second half: the rest of (a), b3, b4, b6, c1, d3–d8,
e4–e9.

**Left to 1.x on purpose:** volumes end to end (d9, b5 upstream, e4, the
packages; ROADMAP 1.3 already places them), phone AR sessions (decided
2026-10-10), 3D Tiles and the globe frame, the compact vertex layout
(after S6), `out depth`, cube sampling and scene colour, panoramas, live
isosurfaces from 3D fields on the GPU, cloth on posed bodies, writable
animation goals, video encoders, and every package in §4.
