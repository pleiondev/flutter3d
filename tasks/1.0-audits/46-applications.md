# 46. The application API against 1.0.0-rc.2 (4.7a, 2026-10-25)

A read-only audit of the application surface that rc.3 added: 4.4A (animation below the game), 4.4B (physics), 4.4C (light and shadow), 4.4D (time and assets), 4.4J1/J2 (the application layer) and wave 4.5's viewer (5A), text and points (5B), terrain and grass (5C/5D), viewer kit (5E), rules and assessment (5F), and XR (5G, 5X). It compares every touched package's public API with `1.0.0-rc.2` and walks audit 45's 32 applications again against the tree. The tree is R3 at `16c1a28ef`. No code was changed and no suite was run.

**Method.** I compared each package's `packages/<pkg>/api/<pkg>.api` with `tool/api/baseline/v1.0.0-rc.2/<pkg>.api` using a script that pairs each removed member with its successor. It counts a constructor, method or function as additive when every old parameter is still there unchanged and every new one is optional. Each removal the script could not pair was then read in the sources and checked against `packages/flutter3d_build/lib/migrations/1.0.0-rc.2_to_rc.3.yaml` and the rc.3 heading of each CHANGELOG. I did not run `dart-apitool` (`tool/api_against_pub.sh`). 4.7Z should run it once, since it resolves types and this text pass does not.

The decisions already made are not reopened here: PickResult stays mesh-only with a separate contributor result, and the clip block is folded into FragInfo.

## 1. Non-additions against rc.2

| Package | Member | Entry in the table | Breaking: line | Verdict |
|---|---|---|---|---|
| flutter3d_core | `LightingModel.values` gains subsurface, cloth, hair, terrainLayers, grass, shadowCatcher | none | none | **blocker 46-1** |
| flutter3d_sim | `simFormats` gains `ruleFormat` | none | none | **blocker 46-2** |
| flutter3d_sim | `EngineLoop.time` field → getter and setter | `sim-EngineLoop-time` | yes | ok |
| flutter3d_sim | `EngineLoop.frame` quarantines frame-phase throws | `sim-EngineLoop-frame-quarantine` | yes | ok |
| flutter3d_physics | `RigidBody.inverseMass` final field → getter | `physics-RigidBody-inverseMass` | yes | ok |
| flutter3d_physics_native | `JointMotor` moved to flutter3d_physics, re-exported | `physics_native-JointMotor` | yes | ok |
| flutter3d_core | `PipelineNode.keys` gains `when` (4.8E; outside this scope) | `core-PipelineNode-keys` | yes | ok |
| flutter3d_core | `materialLanguageVersion` 4 → 5 (4.6H; outside this scope) | `core-materialLanguageVersion-5` | yes | ok |
| flutter3d_core | `RendererSteps … with PluginFaultSource` | — | — | a mixin added to a final class; additive |

Every other removed line in flutter3d_app (25), flutter3d_core, flutter3d_sim, flutter3d, flutter3d_game, flutter3d_physics, flutter3d_education, flutter3d_game_ui and flutter3d_testing is a constructor, function or export line that grew only optional parameters or names. Examples: Light3D gains `shadow`, `width` and `height`. Mesh3D and Model3D gain onHover, onLongPress and semanticsLabel. Flutter3dView gains onTap. capturePhotoImage and savePhoto gain `alpha`. HotSwap.loadMaterial gains `readSource` and `compileSource`. The RigidBody constructor gains `kinematic`, `frictionCombine` and `restitutionCombine`. flutter3d_viewer_kit and flutter3d_openxr are new packages and have no baseline.

## 2. New shapes that would freeze badly (blockers 46-3 to 46-14)

Each one is new in rc.3, so its fix needs no migration entry.

| # | Where | What | Fix |
|---|---|---|---|
| 46-3 | `flutter3d_core/lib/src/engine/scene/text_atlas.dart:189-198` | `TextRasterizer.rasterize(text, style, direction)`: a hook with no context on a class outsiders extend; locale, wrap width, text scale and font features would each be a fourth positional parameter. | `rasterize(TextRasterRequest request)` with a const final `TextRasterRequest {text, style, direction}`. |
| 46-4 | `flutter3d_app/lib/src/model/root_motion.dart:35-48` | `RootMotion.callback(void Function(Vector3 delta))`: no rotation, seconds or clip can ever be handed over. | `void Function(RootMotionDelta delta)` with `{translation, rotation, seconds}`. |
| 46-5 | `flutter3d_app/lib/src/declarative/orbit_controller.dart:103, 131-132` | `flyTo({Vector3? target})` beside a `WorldPosition get target`: `c.flyTo(target: c.target)` does not compile, and a Vector3 world place contradicts CONTRACTS. | `flyTo({WorldPosition? target})`, converted to scene space inside the state. |
| 46-6 | `flutter3d_app/lib/src/declarative/scene_widgets_input.dart:620-621` | `Drag3D.onEnd: VoidCallback?` cannot tell a lift from a cancel and carries no release velocity. | `void Function(Drag3DEnd end)?` with `{localPosition, velocity, canceled}`. |
| 46-7 | `flutter3d_viewer_kit/lib/src/transform_gizmo.dart:49, 58` | `TransformGizmoSpace` and `TransformGizmoAxis` are closed Dart enums for sets that will grow (plane handles, a screen ring, a parent or view space). | Open constant classes like `TransformGizmoMode`. |
| 46-8 | `flutter3d_core/lib/src/engine/scene/billboard_node.dart:152` | `BillboardNode.faceView(camera, {viewportWidth, viewportHeight})` is an overridable hook called per card per view; an eye for multiview would add a parameter. | `@nonVirtual`, or `faceView(BillboardView view)`. |
| 46-9 | `flutter3d_app/lib/src/declarative/scene_widgets.dart:1568`; `flutter3d_core/lib/src/engine/assets/model_loader.dart:72` | `onLoadState: void Function(AssetLoadState)?` hands only the state, though the cache already publishes `AssetLoadTransition<K>`. | `void Function(AssetLoadTransition<String> transition)?`, keyed by the source. |
| 46-10 | `flutter3d_app/lib/src/viewer/model_viewer.dart:252-253`; `viewer_ar.dart:49` | The AR button builder gets only an opener and the launcher only a Uri; neither learns the route. | `ViewerArButton {route, open}`, `ViewerArLaunch {uri, route, title}`, an open `ViewerArRoute`. |
| 46-11 | `flutter3d_app/lib/src/hot_swap/hot_swap_documents.dart:9-22` | `MaterialSourceCompile` and `LevelRebuild` typedefs with no context. | One request object each. |
| 46-12 | `flutter3d_openxr/lib/src/openxr_runtime.dart:672-691` | Five members of the extendable `OpenXrRuntime` take positional ints, one already with a bolted-on parameter. | Request objects, as `createSwapchain` and `endFrame` take. |
| 46-13 | `flutter3d_core/lib/src/engine/render/clipping.dart:202, 265` | `ClipUniforms`, the raw clip block layout, is public, and `ClippingSettings.maxPlanes` is a const whose raising would be a value change. | Move `ClipUniforms` behind the renderer; make `maxPlanes` a floor or a getter. |
| 46-14 | `flutter3d_game_kit/lib/src/world/chunk_grid.dart:23` | `ChunkGrid.build: C Function(ChunkCell cell)`, while its sibling `drop` takes a context. | `C Function(ChunkGridBuild request)`. |

## 3. Shapes checked and found sound

- **4.4A**: `onMarker` on AnimationPlayer and AnimationGraph reuses `PassedMarker`, with `clip` added as an optional field. `Model3D(time:, animationGraph:, animationMachine:, controller:, rootMotion:)` is fine; only RootMotion's callback is a problem (46-4).
- **4.4B**: `QueryFilter` is a final class taken by all four queries. `CombineRule` is an open constant class. `JointPhysics.setMotor(JointMotorChange)` takes a request and refuses by default. `motorTypes` is a set.
- **4.4C**: `LightShadow` (all fields nullable, with copyWith), `AreaLightShape` and `TextureColorSpace` are open constant classes. `Light3D.area` is fine.
- **4.4D**: `AssetLoadState` is open, with `isSettled`. `AssetLoadTransition<K>`, `ResourceCache.loadStates` and `reportLoadState` are fine. `VirtualTime` and `LoopVirtualTime` are fine. `ModelAssetCache(load:)` mirrors rc.2's `ResourceCache.load: Future<V> Function(K)`, and a loader reports through the cache, so it is consistent.
- **4.4J1**: `Anchored3D`, `AnchorLeader3D`, `Part3D`, `Hover3D` with an open `Hover3DPhase` (an exit carries the last hit), `Scene3DGestures.claimDrag(Tap3D)`, `Scene3D(semantics:)` and `Spatial3D.semanticsLabel` are fine.
- **4.4J2**: `Flutter3dScope` and `Flutter3dScopeData`, `ModelAssetCache`, `Flutter3dEngine.requestFrame` and `hitTest`, `Flutter3dView(onTap:)`, and `PhotoAlpha` (open, opaque by default) on capturePhoto, capturePhotoImage, savePhoto and PhotoRows are fine.
- **5A**: `ModelViewer3D` and its controller (built on OrbitCamera3DController, not a second controller), `ModelViewerProgress` and `ModelViewerTap` are fine. `ViewerEnvironment` has a private constructor plus a `.sky` constructor, so a source constructor can be added. `NetworkAssetSource.sourceFactory(scheme:)` and `NetworkAssetCache` are fine. `VideoTexture` with `VideoFrame.twoPlane` and `threePlane`, and open `VideoLayout` and `YuvMatrix`, are fine.
- **5B**: `TextNode`, `TextAtlas` (final; its methods take optional named parameters), `TextNodeStyle`, open `TextDirection3D` and `TextNodeAlign`, `SpriteNode`, open `BillboardMode`, `PointCloudNode` and `.live`, `PointHit` and `Raycaster.intersectPoints`, open `PointSizing`, `ClipPlane`, `ClipBox` and `ClippingSettings` are fine.
- **5C/5D**: `LightingModel.terrainLayers` and `grass`, `GrassField`, `GrassGround`, `GrassSettings` and `RibbonTrail` are fine.
- **5E**: `Measurement` is `abstract final`. That is a closed hierarchy, but going from abstract final to abstract base is additive later (the room the plan already keeps for AnimationGoal). Open MeasureMode and SnapKind, `LengthUnit` (public constructor), `Snapper`, `NavCube` and `ViewBookmark` are fine.
- **5F**: Rule, RuleBook, RuleDocument, RuleTripped, RuleCleared and RuleAcknowledged are fine. `RuleSeverity.byName` keeps a later build's unknown severity by name at alarm rank, which is forward-compatible. `CheckSession` and `CheckAttempt` use String answers, consistent with rc.2's `CheckQuestion`.
- **5G/5X**: `XrSession.hitTest(XrHitTestRequest)` is on the base class with a refusing default and `XrCapability.hitTest`, as decided. `XrHit` is fine. `OpenXrSession` takes OpenXrSettings. `OpenXrLayerSubmit` is closed, and that is covered by rc.2's sentence on layer kinds the driver reports.

## 4. Audit 45's 32 applications against R3

| App | rc.2 (audit 45) | R3 | What rc.3 gave it | What is left |
|---|---|---|---|---|
| A1 E-commerce viewer | with workarounds | **yes** | ModelViewer3D, Flutter3dScope with per-placement web presenters, NetworkAssetSource, variant/parts, ViewerAr, PhotoAlpha, fromHdr, ShadowCatcher3D | 46-10's AR hooks |
| A2 Room planner | with workarounds; no for AR | **yes**; no for AR | TransformGizmo, Snapper, claimDrag, Anchored3D, shadow catcher | phone AR (1.x); 46-6 for fling/cancel |
| A3 Car configurator | with workarounds | **yes** | fromHdr, environment rotation and intensity, shareMaterials, backdrop, shadow catcher | `pbrLayeredFull` not landed (d8, AWKWARD) |
| A4 Jewellery and watches | with workarounds; no for diamonds | same | material language 5 (reflect, refract) | cube and LOD sampling (1.x) |
| A5 Real-estate tour | with workarounds | with workarounds | ranged network source, VideoTexture | PanoramaNode (1.x) |
| A6 Garment try-on | with workarounds; no live drape | same | morphs by name | ClothObstacle has no rotation (1.x) |
| A7 Packaging designer | with workarounds | **yes** | PhotoAlpha.keep, WidgetTexture(displayReferred:) | WidgetTexture.into not landed (AWKWARD) |
| A8 Slicer preview | with workarounds; no for toolpath | **yes** | LineSetNode, MeshNode.drawRange, glTF lines | — |
| B1 CAD/BIM | with workarounds | **yes** | instance picking, clip box and planes, viewer kit, Linux GPU through wgpu | compact vertices (1.x), EdgeSettings not landed |
| B2 Molecular | with workarounds | **yes** | instance picking, LineSetNode | surfaces on the CPU (AWKWARD) |
| B3 Medical imaging | no | no | Linux GPU | volumes (1.x) |
| B4 GIS / city | no | no | ranged decode (rc.2) | globe, 3D Tiles (1.x) |
| B5 Factory twin | yes | yes | RuleBook, Anchored3D alarms, onRequest drawing | R0.11 desktop soak |
| B6 Robotics | no (Linux) | **with workarounds** | wgpu on Linux presented by copy, live points, lines | URDF/ROS outside core |
| B7 CFD/FEM | with workarounds | with workarounds | Linux GPU | colormap (4.6H P2) not landed; scalar attribute (1.x) |
| B8 Planetarium | with workarounds | **yes** (non-AR) | points, TextNode, billboards, sprites | phone AR sky (1.x) |
| C1 3D data dashboard | with workarounds | **yes** | scope shares a device, instance picking, hover | colormap via LUT texture |
| C2 Anatomy atlas | with workarounds | **yes** | Anchored3D, semantics, parts, clipping | — |
| C3 School lab | yes | yes | rules, CheckSession, VirtualTime | LTI deep linking (1.x) |
| C4 AR textbook | no | no | hitTest on the XR base | image tracking (1.x) |
| C5 Presentations | with workarounds | with workarounds | PhotoAlpha | FrameSequence not landed, so no video export |
| C6 Architecture sketching | with workarounds | **yes** | TransformGizmo, Snapper, NavCube | Camera3D(viewport:) not landed (AWKWARD) |
| C7 Point clouds and splats | with workarounds; no measuring | **yes** for points | PointHit, MeasureTool | splat pick waits on the contributor result |
| C8 Museum collection | yes | yes | ModelViewer3D | — |
| D1 Avatar creator | with workarounds | with workarounds | morph names, PhotoAlpha stills, camera VideoTexture | 8 active morphs (a17 not landed) |
| D2 Video editor | with workarounds | with workarounds | two-plane VideoTexture converting on the GPU, PhotoAlpha | encoders, FrameSequence |
| D3 Music visualizer | yes | yes | material time, globals, atan2 | no audio spectrum |
| D4 Fitness coach | with workarounds | with workarounds | LookAtGoal, SpringBoneGoal | AnimationGoal still abstract final |
| D5 Smart-home | yes | yes | requestFrame, hover, semantics | — |
| D6 Indoor wayfinding | with workarounds | **yes** (non-AR) | LineSetNode route, Anchored3D | polyline dash (d7) not landed |
| D7 Automotive cluster | no | no | wgpu Linux on the desktop | zero-copy, flutter-pi (1.x) |
| D8 3D stickers | with workarounds | **yes** | scope shares a device and an asset, PhotoAlpha | pipeline cache (1.x) |

**Totals.** rc.2 was 5 yes, 22 with workarounds and 5 no. R3 is 20 yes, 8 with workarounds and 4 no (B3, B4, C4, D7). B6 leaves "no" through wgpu on Linux. The four "no" verdicts are all on 1.x items the plan names, each with its room under 1.0.

## 5. Hand-back text for integration's files

The migration entries `core-LightingModel-values` and `sim-simFormats-rule`, the core CHANGELOG's "three open lists grow" bullet and the sim CHANGELOG's line. The blockers' fixes 46-3 to 46-14 change types that are new in rc.3. They need no table entry, only a refreshed api snapshot.

## 6. Seen in passing, for 4.7b–d (not counted here)

Hooks without a context outside this scope:
- `EnvironmentSource.load(Future<EnvironmentCube> Function(GraphicsDevice))` (4.6G).
- `CellStreamer`'s `cellsWithin`, `distanceTo`, `priorityOf`, `onEnter` and `onLeave` (4.8I).
- `ValueTracer.readFloats(TextureHandle)` (4.8D).
- `VirtualTime.onChange(void Function())`. This one is minor.

`TextureColorSpace.assign` and `of` keep a texture's colour space beside the handle. HAL.md says a frame's colour space is a field added to `TextureDescriptor`. 4.7b should check that the two agree.

The viewer kit's persisted `ViewBookmark.target`, `SectionPlane.point` and `SectionBox` are float32 `Vector3`s. That is fine below the floating origin's range. An optional `origin` field in their JSON keeps the room for large models, additively.

## Hardware not proven (notDone)

Nothing in this audit needs hardware. Re-walking the applications assumes R0.1, R0.9, R0.10 and R0.11 come in within their thresholds; their verdicts for phones, Chromebooks and desktops on a soak rest on those reports.

## Resolved at integration (4.7Z, 2026-10-25)

- 46-1, 46-2: entries `core-LightingModel-values` and `sim-simFormats` (the latter also covering `f3d.levelCells`) in the rc.2→rc.3 table; one Breaking line each in the core and sim CHANGELOGs.
- 46-3 to 46-12, 46-14: row fix-4.7a. 46-8 took option (b), `faceView(BillboardView)`. `ViewerArButton.open` became `press` and `TransformGizmoSpace.world` became `scene` at integration, to keep the naming rules.
- 46-13: done at integration. `ClipUniforms` is hidden behind the renderer (`export 'clipping.dart' hide ClipUniforms`), and `ClippingSettings.maxPlanes` is a getter documented as a floor.
- `tool/api_against_pub.sh` was run at integration against `1.0.0-rc.2` for every package.
