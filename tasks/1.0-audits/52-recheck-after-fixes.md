# 52: the rc.3 surface after the 4.7 fixes, against 1.0.0-rc.2

Audit 4.7e, read-only, of R3 at `c080b54dc` (HEAD, not pushed) against `v1.0.0-rc.2` (`50b3e6a89`). The range is `16c1a28ef..c080b54dc`, the commit audit 49 names as its base, so it covers the 4.7 fixes for audits 46 to 49 and the later commits up to the floor change (`c080b54dc`, Flutter 3.47.0 for every package).

**Method.** `git log` and `git diff --name-status 16c1a28ef..HEAD -- 'packages/*/api/*.api'` list 43 changed snapshots. Each was diffed against `tool/api/baseline/v1.0.0-rc.2/<package>.api`. Removed lines were paired with their new forms. Where a snapshot elides a value (`= …`), the growth of that value was checked against the rc.2 source at `50b3e6a89` and the HEAD source, not the snapshot. A line that differs only by an elision hash was set aside. Every non-addition was then looked up in `packages/flutter3d_build/lib/migrations/1.0.0-rc.2_to_rc.3.yaml` and in the rc.3 section of its package's CHANGELOG.md. `flutter3d_effects` is left out, as the brief says, and is not in the changed list. `api_against_pub.sh`, the structure rules and the tests were not run, and no build was run.

## Verdict

There are 8 blockers. Five are non-additions that lack a migration entry or a Breaking line (B1 to B5). Three are shapes that would freeze badly (B6 to B8): one carried over from 46-12, two new in rc.3. The four audits' earlier blockers are fixed at HEAD, except for one member of 46-12 (see below).

## Blockers

| # | Where | What | Fix |
|---|---|---|---|
| B1 | `packages/flutter3d_core/lib/src/engine/render/render_step.dart:127` (`RenderStep.values`); `render_settings.dart` (`RenderSettings.passOrder`) | `RenderStep.values` and `passOrder` gain `eyeDome` and `'eye dome'`. The core CHANGELOG has a Breaking line for it, but the migration table has no entry. | Entry `core-RenderStep-values` (kind none) in the rc.2 to rc.3 table, with the Breaking line kept. |
| B2 | `packages/flutter3d_core/lib/src/engine/render/render_settings.dart:253` (`ReflectionDebugView.values`) | `values` grows by `hitPoint`, `steps` and `polish`. Breaking line present, no migration entry. | Entry `core-ReflectionDebugView-values` (kind none). |
| B3 | `packages/flutter3d_shaders/CHANGELOG.md` (rc.3 Breaking lines); the shader snapshot | `requiredShaders`, `stageBindings` and `uniformBlocks` gain the `Point` and `EyeDome` stages. `uniformBlocks` for `FogSkyInfo` gains `sun` and `look`. The Breaking lines exist; the table has no entry for any of them. The values are elided in the snapshot, so the structure rule cannot see the growth (the same case as 49 B1). | One entry per symbol (`shaders-requiredShaders`, `shaders-stageBindings`, `shaders-uniformBlocks`, kind none). |
| B4 | `packages/flutter3d_hardware/lib/src/capabilities.dart:89` (`DeviceFeature`, values at about line 902) | `DeviceFeature.values` grows from 87 to 90 by `fragmentDepth`, `bindingSets` and `multiviewMultisample`. No migration entry and no Breaking line. A switch over the set, or a copy of `values`, is affected. | Entry `hardware-DeviceFeature-values` and a Breaking line under flutter3d_hardware's rc.3 heading. |
| B5 | `packages/flutter3d_hardware/lib/src/sharing.dart:39` (`NativeHandleKind`, values at about line 135) | `NativeHandleKind.values` grows from 11 to 13 by `dmaBuf` and `eglImage`. No migration entry and no Breaking line. | Entry `hardware-NativeHandleKind-values` and a Breaking line. |
| B6 | `packages/flutter3d_openxr/lib/src/openxr_runtime.dart:918` (`OpenXrRuntime.destroySwapchain(int swapchain)`) | 46-12 is only partly fixed. `OpenXrRuntime` is `abstract base class` and extendable. Every other member the audit named now takes a request object (`createSwapchain(OpenXrSwapchainCreate)`, `acquireImage(OpenXrImageAcquire)`, `endFrame(OpenXrFrameEnd)`), but `destroySwapchain` still takes a bare `int`. | `destroySwapchain(OpenXrSwapchainRef swapchain)`, as `swapchainFence` already takes, or a request object. |
| B7 | `packages/flutter3d_hub/lib/src/hub_client.dart:113` (`HubClient.fetch`, `onProgress`) | New in rc.3 (not in the rc.2 baseline). `onProgress` is `void Function(int received, int? total)?`: a slot callback with positional arguments and no context. A progress field such as a rate or a stage would need a fourth positional argument. | `void Function(HubProgress progress)?`, with `HubProgress {received, total}` as a final class. |
| B8 | `packages/flutter3d_core/lib/src/engine/assets/cell_streamer.dart:71-72` (`required this.cellsWithin`, `required this.distanceTo`) | New in rc.3 with `CellStreamer`. `cellsWithin(WorldPosition center, double radius)` and `distanceTo(K cell, WorldPosition from)` are hooks with two positional arguments and no context. Audit 49 covered `onEnter` and `onLeave` but not these. | One context each, for example `CellQuery {center, radius}` and `CellDistance {cell, from}`, as `CellChange` does. |

## Checked and additive

Removed lines that are optional members added to an existing constructor or method, checked by pairing each removed line with its new form. These need no entry: `ReflectionProbeNode(box:)`, `ReflectionSettings.copyWith(fadeStart, ...)`, `ParticleEffect(subEmitters:)`, `Light3D` and its named constructors (`shadow:`, `areaShape`, `width`, `height`), `Mesh3D(semanticsLabel:)`, `Model3D(animationMachine:, time:, parts:, morphs:, controller:, asset:, rootMotion:)`, `Flutter3dView` and `Scene3D` (the new `view` and `device` defaults), `HotSwapReport` (`compiled`, `levels`, `pipelines`), `loadMaterial(readSource:, ...)`, `Registration watch(...)`, `DeviceError(subject:)`, `RenderPassDescriptor(viewTransforms:)`, `FakeBackend(extensions)`, `DeviceFeature` and the other hardware constructors, `EditorSession(importSettings:)`, `EditorEvents.events`, `NavMesh.bake*`, `NavMeshLink(kind:, cost:)`, `EngineLoop` and `setSettings`, `PbrShader with CpuScreenDerivatives`, `WebGpuDevice with PlatformTextures<JSObject>`, `RendererSteps with PluginFaultSource`, `ViewSettings`, `CameraViewSettings`, `EditorViewports`, `TerrainBrush` and the other new editor classes, `ValueTracer`, `ViewAngle`, `ViewportLayout`, `TerrainTool`, `CellStreamer` constructor (except B8).

Growth of a value that was already covered by an entry and a Breaking line: `LightingModel.values` (`core-LightingModel-values`), `PhotoAlpha.values` (`core-PhotoAlpha-values`), `TextureFamily.values` (`build-TextureFamily-values`), `ShaderStageNeed.values` and `engine` (`shaders-ShaderStageNeed-values`, `-engine`), `KernelBindingKind.values` (`shaders-KernelBindingKind-values`), `XrCapability.values` (`app-XrCapability-values`), `RenderProjectView.values` (`model_core-RenderProjectView`), `shadingAddons` (`post-shadingAddons`), `RigidBody.inverseMass`, `EffectDocument.formatVersion`, `EngineLoop.time`, `JointMotor`, `WebGpuSectionStages`, `ModelInstance`, `vmSchemaVersion`, `reservedKeys`, `engineNamespaces`, `pluginCheckNames`, `cliCommands`, `simFormats`, and the version constants.

Elided values checked against source and found unchanged: `DebugView.values`, `RenderAnchor.values`, `TextureFormat.values`, `BlendFactor.values`, `GamepadButton.values` and `known`, `PadButton.values` and `known`, `NativeEventKind.coreKinds`, `Unit.named`, `ExpressionBuiltin.all`, `SettingsSlot.builtIn`, `XrHandJoint.values`, `flutter3d_game_racing` `eventNames`, and the f3d reader's `known` set.

Formats: `f3d.pipeline` (`when`, `offWhen`) has the `f3d.pipeline.when` requirement (the fixture check from 49 note 7 was not redone). `f3dmat` is at 5. `f3d.levelCells` is a FormatSpec (`level_cells.dart:418`) and is registered in `simFormats`. `f3d.inputTape` gained the `externalInputs` requirement (`f3d.inputTape.externalInputs`), which an rc.2 reader refuses rather than misreads, the same as the pipeline requirement.

## 46-49 blockers at HEAD

- 46-1 fixed. Entry `core-LightingModel-values` and the core Breaking bullet "three open lists grow" name `LightingModel.values`.
- 46-2 fixed. Entry `sim-simFormats`, and the sim Breaking line "simFormats gains two formats" covers `ruleFormat` and `f3d.levelCells`.
- 46-3 fixed. `packages/flutter3d_core/lib/src/engine/scene/text_atlas.dart:222`: `rasterize(TextRasterRequest request)`.
- 46-4 fixed. `packages/flutter3d_app/lib/src/model/root_motion.dart:52-60`: `RootMotion.callback` hands a `RootMotionDelta` (class at line 8).
- 46-5 fixed. `packages/flutter3d_app/lib/src/declarative/orbit_controller.dart:157-158`: `flyTo({WorldPosition? target})`.
- 46-6 fixed. `packages/flutter3d_app/lib/src/declarative/scene_widgets_input.dart:631`: `onEnd` takes `Drag3DEnd`, a class at line 638.
- 46-7 fixed. `packages/flutter3d_viewer_kit/lib/src/transform_gizmo.dart:52` and `:89`: `TransformGizmoSpace` and `TransformGizmoAxis` are final classes with constants, as `TransformGizmoMode` is at line 11.
- 46-8 fixed. `packages/flutter3d_core/lib/src/engine/scene/billboard_node.dart:177`: `faceView(BillboardView view)`.
- 46-9 fixed. `packages/flutter3d_app/lib/src/declarative/scene_widgets.dart:1591` and `packages/flutter3d_core/lib/src/engine/assets/model_loader.dart:73`: `onLoadState` takes `AssetLoadTransition<String>`.
- 46-10 fixed. `packages/flutter3d_app/lib/src/viewer/model_viewer.dart:260` (`ViewerArButton`) and `viewer_ar.dart:52` (`ViewerArLaunch` with `route`).
- 46-11 fixed. `packages/flutter3d_app/lib/src/hot_swap/hot_swap_documents.dart:9-18`: `MaterialSourceCompileRequest`, and `LevelRebuildRequest` in the same library.
- 46-12 partly fixed. Every member named except `OpenXrRuntime.destroySwapchain(int)` (`openxr_runtime.dart:918`). Now B6.
- 46-13 fixed. `packages/flutter3d_core/lib/src/engine/render/render_settings.dart:32` hides `ClipUniforms` from the export. `clipping.dart:257` makes `maxPlanes` a getter documented as a floor.
- 46-14 fixed. `packages/flutter3d_game_kit/api/flutter3d_game_kit.api:32`: `build(ChunkGridBuild request)`; `ChunkBuild` at `packages/flame_flutter3d/lib/src/world/chunk_streamer.dart:86`.
- 47b-1 removed. The WGSL texture dimension type is no longer in `flutter3d_wgpu` (no `WgslTextureDimension` declaration anywhere in HEAD). The wgpu CHANGELOG still describes it at line 126 (see Notes).
- 47b-2 fixed. `packages/flutter3d_wgpu/lib/flutter3d_wgpu.dart:121-131`: `WgpuDrawing.open({required DeviceRequest request, ...})`, with no `width` or `height`.
- 47b-3 fixed. `packages/flutter3d_app/lib/src/xr/web_xr_session_web.dart:1223-1227`: `device.extension<WebGlXrCanvas>()` and `<WebGpuXrCanvas>()`.
- 48 B1 fixed. Entry `conformance-pluginCheckNames` and the Breaking line in flutter3d_conformance.
- 48 B2 fixed. Entry `build-cliCommands`.
- 48 B3 and B4 are 46-1 and 46-2, fixed as above.
- 48 B5 fixed. `EditorEventFault` is gone. `packages/flutter3d_editor_core/lib/src/editor_events.dart:74` reports `PluginFaulted` with `PluginFaultKind.listener`.
- 48 B6 fixed. `packages/flutter3d_plugin_api/lib/src/editor.dart:823`: `final String? path` on the base `EditorEvent`.
- 49 B1 is 46-1, fixed. 49 B2 is 48 B2, fixed.
- 49 B3 fixed. `packages/flutter3d_core/lib/src/engine/assets/cell_streamer.dart:121` and `:127`: `onEnter` and `onLeave` take `CellChange<K, V>`; `CellChangeReason` at line 392. (`cellsWithin` and `distanceTo` are B8.)
- 49 B4 fixed. `packages/flutter3d_build/lib/src/manifest.dart:701-702`: `ImportSettingsLookup` takes `ImportSettingsQuery`. The mcp typedef is at `packages/flutter3d_mcp/lib/src/kit/import_settings.dart:9-10`.
- 49 B5 fixed. `packages/flutter3d_sim/lib/src/level/level_cells.dart:418` declares `f3d.levelCells`, and `packages/flutter3d_sim/lib/src/sim_formats.dart` lists `LevelCellManifest.format`. The fixture and the round-trip test were not checked.
- 49 B6 fixed. `packages/flutter3d_game_ui/lib/src/l10n/game_strings.dart:66-85`: entries that are not objects and rows that are not text go to `unknown` and are written back. The `strings` key in the level reference was not checked.
- 49 B7 fixed. `packages/flutter3d_core/lib/src/engine/animation/graph/animation_graph_json.dart:173-185`: `keepGoals` merges and keeps every other key.

## Notes, not blockers

1. `flutter3d_mcp` `onPlaying(void Function(bool running) hear)` is a positional single-value listener. It is not a blocker, because it is a plain state flag, but a play-session context would be cheaper before 1.0.
2. Read hooks that take no argument: `LevelBytesSource`, `PipelineBytesSource`, `MaterialSourceRead`. They are consistent with rc.2's `Model3D.load` shape (46 note 1), but a read that needs the backend or the request would need a new parameter. Leave, and say so in CONTRACTS.
3. `ResourceCache` (`categoryOf`), `ModelAssetCache` (`load(String source)`), `CellStreamer` (`priorityOf(double distance)`), `ValueTracer.readFloats` (synchronous, 46 note 3) and `jointOf(int node)` are single-argument hooks. Fine for now; each would move with a context if it grows.
4. `packages/flutter3d_wgpu/CHANGELOG.md:126` says `WgslTextureDimension` is a final class with constants, `values`, `name` and `byName`. No such declaration exists at HEAD. Either the CHANGELOG line is stale, or the type moved under another name. Fix the line or the reference before 1.0.
5. `physics_native`: `FLUTTER3D_PHYSICS` changed meaning (a table of backends, with an error for an unregistered name). It is a Breaking line with no entry, but it is a behaviour and environment change, not a snapshot non-addition, so it is not counted here. It probably wants its own entry.
6. `shaders`: the metal-rough highlight widening is a behaviour change with a Breaking line and no entry. Same reasoning as note 5.
7. Required fields and parameters that block growth were checked only in the added lines that take function types or are new classes. A full pass over every `required` in the rc.3 diff was not done.

## Resolution (2026-12-08, the same evening)

- B1 to B5: entries `core-RenderStep-values`, `core-ReflectionDebugView-values`, `shaders-requiredShaders`, `shaders-stageBindings`, `shaders-uniformBlocks`, `hardware-DeviceFeature-values` and `hardware-NativeHandleKind-values` (kind none), and two Breaking lines under flutter3d_hardware's rc.3 heading; the table regenerated.
- B6: `OpenXrRuntime.destroySwapchain(OpenXrSwapchainRef)`, as `swapchainFence` takes; the fake and the native runtime, the session and the swapchain follow.
- B7 and B8 are not blockers. Both are listed in `hookParametersAllowed` (`tool/structure/repository.dart`) with a reason this audit did not read: `HubTransportRequest.onProgress` has the shape of `AssetRead`'s own progress callback, and `CellStreamer.cellsWithin` and `distanceTo` are pure queries shaped to take `WorldCellGrid`'s methods as tear-offs. Giving the hub a `HubProgress` alone would have made the two progress callbacks of rc.3 disagree.
- The wgpu CHANGELOG names `WebGpuTextureDimension` now.
- `tool/api_against_pub.sh` on `c080b54dc`: every comparable package reports "every break against 1.0.0-rc.2 is owed"; `flutter3d_openxr` and `flutter3d_physics_rapier` are not on pub.dev yet. It does not see a list value grow, which is why B1 to B5 needed this audit.
