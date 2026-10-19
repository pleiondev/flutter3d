# 43. The extension API against other engines (read-only audit, 2026-10-19)

This audit reads branch 4.3Z at `369635159` (`/Volumes/Creator SSD/flutter3d-wt/integ-43z`), the integrated state before `1.0.0-rc.2`. It covers what a third party extends:

- `flutter3d_plugin_api`: the plugin, manifest, host, registries, loop, bus, components, snapshots, data sections and the render program;
- the render points in `flutter3d_core`: nodes, steps, contributors, lit models, light types, shadows, decals, draw lists, LOD, skinning, compute and codecs;
- `flutter3d_plugin_runtime`: `.f3dplugin`, the Wasm ABI and `RuntimeShaders`;
- the editor extension points in `flutter3d_editor_core` and `flutter3d_editor_widgets`;
- the plugin conformance suite and badge, and the discovery marker.

It measures them against Bevy and Fyrox (Rust), Kaiju and Ebitengine (Go), Panda3D and Blender (Python), Godot, Unreal and O3DE (C++), and jMonkeyEngine (Java).

It builds on audit 28 and audit 36 (`tasks/1.0-audits/28-extension-api.md`, `36-extension-api.md`) and does not repeat what they closed. Audit 40's N8 (`*Addon` beside `*Plugin`) is not repeated either.

Abbreviations, as in audits 28 and 36:

| Short | Path |
|---|---|
| **P** | `packages/flutter3d_plugin_api/lib/src` |
| **R** | `packages/flutter3d_core/lib/src/engine/render` |
| **PR** | `packages/flutter3d_plugin_runtime/lib/src` |
| **API.md** | `packages/flutter3d_plugin_api/API.md` |
| **REPO** | `tool/structure/repository.dart` |

No tests, analyzers or builds were run. The snapshots under each package's `api/` are taken as the public surface. Every other claim was checked by reading the code with `rg` and Read. Where a claim is inferred rather than read, it says so.

Classes:
- **BLOCKER**: only a major could change it after 1.0, so it must be fixed before rc.2.
- **RC3**: additive.
- **NOTE**: docs, or cosmetic.

## Verdict

**The extension surface is close to freezable.** It is better shaped than most of the engines it is compared with:
- One host and scoped registries that withdraw everything when a plugin is switched off.
- Switching only at step boundaries, journalled.
- A plugin API number with a policy and a rule that moves it.
- A hook-context rule held by the snapshots.
- An open `PassSkip`.
- A Wasm ABI whose imports are versioned one by one.
- A conformance badge pinned to a suite version.

None of Bevy, Godot, Unreal, O3DE or jME has all of these.

**Audit 36's five blockers are closed:**
- Duplicate names throw `NameTakenException` in the loop, the bus, the ECS and the editor.
- The frame graph snapshot keeps an unknown reason as `reasonName` and carries `plugin`.
- `vertexLayouts` is refused as reserved (PR/data/data_sections.dart:54).
- `FrameGraphException extends PluginException`.
- `standardVertices` is private.

**Six blockers remain. Each is small, and each is a shape the tag would freeze:**
1. **The one-context rule has a hole.** It counts any engine type as a context, so `ShadowTechnique.kernelFor/prefilterFor/cascadesFor` take `ShadowSettings` and `PassContributor.boundsFor` takes `CameraView`. These are application value types that cannot grow for the hook.
2. **`RendererSteps.addContributor` is the one registration that does not return a `Registration`.** It hands back the contributor, and teardown is a separate `removeContributor` that returns a `bool`.
3. **`RenderHooks.addSkinningHook` is public and does nothing.** By its own doc, a hook added there "does not skin". The working entrance is `RendererSteps.placeSkinningHook`.
4. **One concept has two parameter names.** The render step that switches a node is `step:` on `addNode` and `owner:` on `addComputeStep` and `addFieldUpload`, while `owner` elsewhere is a display string.
5. **`ComponentRegistry.register` is the last `register` (audit 36 RC2-28).** Its exemption reason in REPO is false.
6. **API.md promises something the plan does not keep.** It says a registry grows only by members with default bodies, "so a test double written against 1.0 keeps compiling". REPO's reason for `LoopRegistry` says its calls grow by named parameters, which breaks every subclass, and 4.3R already broke 16 test doubles that way. A user has no fake to use instead.

The comparison found no capability that every engine exposes, that flutter3d cannot express, and that would need a break to add. Optional dependencies, conflicts, device-feature requirements, run conditions and system sets, an editor event surface, a device-loss hook and a plugin fault event are all additive. Each needs no new case in a closed set and no new parameter on a hook, provided blocker 6 is decided as proposed.

## Findings by severity

| # | Severity | Finding | Where | Migration |
|---|---|---|---|---|
| B1 | BLOCKER | Hooks handed an engine value, not a context; the rule counts any engine type as a context | R/shadow_technique.dart:339,347,351; R/contributor_registry.dart:70; `tool/structure/rules.dart:8595` | parameters (implementors: manual) |
| B2 | BLOCKER | `addContributor` returns `T`; teardown is `removeContributor → bool` | R/renderer_steps.dart:611,627 | manual (return type) |
| B3 | BLOCKER | `RenderHooks.addSkinningHook` registers a hook that never skins | R/render_hooks.dart:457-462 | manual (to `placeSkinningHook`) |
| B4 | BLOCKER | `step:` vs `owner:` for the same argument; `owner` also a display string | R/renderer_steps.dart:225,386,473; R/frame_graph.dart:421 | parameters (rename) |
| B5 | BLOCKER | `ComponentRegistry.register`, exempted for a reason that is false | P/ecs.dart:336; REPO:4041-4044 | rename |
| B6 | BLOCKER | API.md promises test doubles survive minors; the allowlist plans named parameters on abstract registry methods; no public fake | API.md:306-308; REPO:2384-2385; 16 test files `extends LoopRegistry` | none (docs + additive fake) |
| R1 | RC3 | Wasm systems declare no `reads`/`writes`; conformance never runs the unordered check (audit 36 RC2-22, open) | PR/wasm/system.dart:619-625 | — |
| R2 | RC3 | CONTRACTS says a render module's fuel is counted per frame; the browser runtime counts none (audit 36 RC2-18, open) | `docs/CONTRACTS.md:597`; PR/wasm/js_runtime_web.dart:54,148 | — |
| R3 | RC3 | Manifest: no optional dependencies, conflicts, or device-feature requirements | P/manifest.dart:294 | — |
| R4 | RC3 | Faults: a compile-time `FrameGraphException` still loses every frame; loop systems are not isolated; no fault event (audit 36 RC2-4, open) | R/renderer.dart (no catch of `FrameGraphException`); `flutter3d_sim/lib/src/loop/engine_loop.dart` | — |
| R5 | RC3 | No device-loss hook for plugin nodes (audit 36 RC2-25, open) | `FrameGraphNode`, `PluginHost` | — |
| R6 | RC3 | The editor has no event surface (selection, open, save) for a plugin | `flutter3d_editor_core` `EditorPieces.listen` only | — |
| R7 | RC3 | The Wasm vocabulary records names, not signatures, and the bases are about to be re-recorded (audit 36 RC2-19, open) | `tool/api/abi_base/wasm_abi.vocabulary` | — |
| R8 | RC3 | The backend names `backends` and `PluginHost.backend` take are written nowhere, before rc.3 adds wgpu drawing | P/manifest.dart:294,468; API.md:127 | — |
| N1–N8 | NOTE | See §4 | | |

## 1. Audit 36's blockers today

| # (36) | Today | Evidence |
|---|---|---|
| B1 duplicate names | **fixed** | `NameTakenException` at `engine_loop.dart:1242,1290`; the `ArgumentError`s left (:1252, :1299, `editor_pieces.dart:244-260`, `editor_panels.dart:164-171`, `subsystems.dart:42,134,188`) are malformed names or unknown phases, not taken ones |
| B2 snapshot growth | **fixed in shape** | `reasonName` and `PassSkip.byName` (R/frame_graph_snapshot.dart:254); the contract is in `docs/CONTRACTS.md:482-505`. `owner`/`plugin` are still null in snapshots (RC2-23, recorded as left in `1.0-rc1-plan.md:671-672`) |
| B3 `vertexLayouts` | **fixed** | `DataSections.reservedKeys` (PR/data/data_sections.dart:54); test `data_plugin_test.dart:278-297` |
| B4 `FrameGraphError` | **fixed** | `final class FrameGraphException extends PluginException` (`flutter3d_core.api:1869`) |
| B5 `standardVertices` | **fixed** | `_standardVertices` (R/render_hooks.dart:242) |

Of audit 36's RC2 list, these are still open and matter for this comparison:
- RC2-3 (`_byNode` at R/renderer_steps.dart:1274);
- RC2-4, RC2-18, RC2-19, RC2-22 and RC2-25, which are R4, R2, R7, R1 and R5 below;
- RC2-26, which is part of B6.

## 2. The comparison, by concern

| Concern | flutter3d | Rust | Go | Python | C++ | Java |
|---|---|---|---|---|---|---|
| Lifecycle | `install` (sync), `ready(host)` (async), `uninstall`; registrations cancelled newest first | Bevy 0.20 `Plugin`: `build`, `ready`, `finish`, `cleanup`, `name`, `is_unique` ([docs.rs](https://docs.rs/bevy/latest/bevy/app/trait.Plugin.html)). Fyrox 1.0.1 `Plugin`: `register`, `init`, `on_deinit`, `update`, `on_graphics_context_initialized/destroyed`, `on_game_error`, each handed a `PluginContext` ([docs.rs](https://docs.rs/fyrox/latest/fyrox/plugin/trait.Plugin.html)) | Ebitengine v2: `Game` grows by optional interfaces (`FinalScreenDrawer` since v2.5, `LayoutFer`) ([pkg.go.dev](https://pkg.go.dev/github.com/hajimehoshi/ebiten/v2)). Kaiju: "editor plugins (via Go)", compiled in ([README](https://cdn.jsdelivr.net/gh/kaijuengine/kaiju@master/README.md)) | Blender 4.2+ extensions: `register`/`unregister` | Unreal `IModuleInterface::StartupModule/ShutdownModule`; Godot `EditorPlugin._enter_tree/_exit_tree` | jME `AppState.initialize/cleanup/onEnable/onDisable` |
| Versioning across minors | `PluginApiVersion(major, minor)`: an older minor installs, a newer one is refused; the rule moves `current`; the Wasm ABI number with per-import "since" | Bevy: none; every 0.x minor breaks, with a migration guide | Ebitengine: optional interfaces instead of interface growth | Blender `blender_version_min`/`max` ([manual 5.2](https://docs.blender.org/manual/en/latest/advanced/extensions/getting_started.html)) | Godot `compatibility_minimum` (4.1+) and `compatibility_maximum` (4.3+) ([docs](https://docs.godotengine.org/en/latest/engine_details/engine_api/gdextension/gdextension_file.html)); O3DE `compatible_engines`, `engine_api_dependencies` ([gem.json](https://docs.o3de.org/docs/user-guide/programming/gems/manifest/)); Unreal binary plugins rebuilt per engine version | jME `SceneProcessor` is an interface with abstract `setProfiler`; later additions (`rescale`) are `default` methods ([javadoc 3.6](https://javadoc.jmonkeyengine.org/v3.6.0-alpha2/com/jme3/post/SceneProcessor.html)) |
| Dependencies and order | `dependsOn` with ranges; topological order; `reorder`; systems and nodes `after`/`before` by name | Bevy `PluginGroup` `set`/`disable`/`add_before`; systems `.after()`, `.before()`, `.run_if()`, system sets | — | Panda3D `taskMgr.add(..., sort=, priority=)`, the task object as context | Unreal `.uplugin` `Plugins` dependencies, modules by `Type` and `LoadingPhase` ([UE 5.8](https://dev.epicgames.com/documentation/en-us/unreal-engine/plugins-in-unreal-engine)); O3DE `dependencies` with version specifiers | jME `AppStateManager` attach order |
| Render extension | anchors, `RenderNode` with `setup(FrameGraphBuilder)`/`execute(RenderFrame)`, `f3d.pipeline`, contributors, hooks | Bevy render graph nodes and edges by label | — | — | Godot 4.7 `CompositorEffect._render_callback(effect_callback_type, render_data)`, experimental ([docs](https://docs.godotengine.org/en/stable/classes/class_compositoreffect.html)); Unreal RDG passes and `ISceneViewExtension`; O3DE Atom pass templates and pass requests | jME `SceneProcessor`, `Filter` |
| Permissions | `PluginPermission` (`network`, `files`, `tools`, `replace`), an open set | — | — | Blender `[permissions]`: `files`, `network`, `clipboard`, `camera`, `microphone`, **each with a one-line reason** | — | — |
| Fault isolation | node quarantined at execute; Wasm traps latched | Fyrox `on_game_error` | — | Blender reports a failed `register` and leaves the add-on off | — | — |
| Device loss | the view reinstalls plugins; nothing for a borrowed renderer | Fyrox `on_graphics_context_destroyed/initialized` | — | — | — | — |
| Conformance | `pluginCheckNames`, `earnsBadge`, suite `'1.0'` | none | none | none | none | none |

### What the other engines learned to regret, and whether flutter3d repeats it

- **An abstract member added to a hook breaks every implementor.**
  - jME's `SceneProcessor` is an interface, and its `setProfiler` is abstract, so implementations had to add it. Its later additions are `default` methods.
  - Ebitengine never grows `Game`; it adds optional interfaces instead.
  - flutter3d's `abstract base` hooks take members with default bodies (API.md:1415-1417). It does not repeat this for hooks, but does for registries (B6).
- **A hook whose parameter list grows.**
  - Godot's `_render_callback` takes `(int, RenderData)`.
  - Fyrox's `on_ui_message` takes a context, a message and a handle.
  - Unreal's `ISceneViewExtension` methods have changed their parameters between 5.x releases, from `FRHICommandListImmediate&` to `FRDGBuilder&`, with deprecated overloads kept beside them. This is from memory; it was not re-read for this audit.
  - flutter3d's one-context rule is the answer to all three. B1 is the place where it slips.
- **A registration that does nothing.** This is audit 28's `place`, and B3 is the same kind of thing.
- **Two entrances for one thing.** Bevy kept `add_system` beside `add_systems` for a release before removing it. B3 and N3 are flutter3d's cases.

## 3. Blockers

### B1. Hooks handed an engine value that is not a context

**Where.**
- `ShadowTechnique` is the hook `RenderHooks.addShadowTechnique` registers (R/render_hooks.dart:489). Two of its methods take a context: `shadowMapProducer(ShadowProducerContext)` and `cubeAtlasProducer(ShadowProducerContext)` (R/shadow_technique.dart:370). Three take the application's settings value:
  - `kernelFor(ShadowSettings settings)` (:339, abstract);
  - `prefilterFor(ShadowSettings settings)` (:347);
  - `cascadesFor(ShadowSettings settings)` (:351).
- `PassContributor.boundsFor(CameraView view)` (R/contributor_registry.dart:70) sits beside `encode(ContributorFrame)`.
- `ComputeStep.prepare(GraphicsDevice device)` (R/compute_step.dart:175) is overridable and takes the raw device.

**Why it passes the rule.** `_hooksTakeNoBareValue` (`tool/structure/rules.dart:8776`) refuses a number, a string, a map, a list or bytes, but takes any type of the engine's own as a context ("a hook whose one parameter is a type of the engine's own grows by that type's members"). `ShadowSettings`, `CameraView` and `GraphicsDevice` are engine types. They are not the hook's to grow:
- a member added to `ShadowSettings` so that `kernelFor` can learn the light, the cascade, the device's features or the quality row becomes an application setting;
- a member added to `GraphicsDevice` becomes part of the HAL.

The rule's own mutation comment names `ShadowTechnique.kernelFor` as a hook (`rules.dart:8595`).

**Other engines.** Fyrox hands every `Plugin` method a `PluginContext`. Bevy's render nodes take a `RenderContext` and a query. Godot shows the opposite case: `CompositorEffect._render_callback(effect_callback_type: int, render_data: RenderData)` passes a bare enum beside its context.

**Why it is a break later.** Changing `kernelFor(ShadowSettings)` to `kernelFor(ShadowKernelContext)` breaks every technique outside the repository.

**Fix.**
- Give the three `ShadowTechnique` methods one `ShadowTechniqueContext` (`settings`, plus room for the light and the device's features). `ShadowProducerContext` may serve if it carries `settings`.
- Give `boundsFor` a `ContributorBounds` (`view`, `viewIndex`).
- Mark `ComputeStep.prepare` `@nonVirtual`, or hand it a context (which also gives RC2-25 a place for `deviceResources`).
- Narrow the rule: a single parameter passes only if its type is a context the engine makes for the call (a name ending in `Context`, `Frame`, `Request`, `Probe`, `Builder`, `Call`, or listed), not any engine type.

**Migration:** parameters, manual for implementors. The three built-in techniques and two contributors change in the tree.

### B2. `addContributor` returns the contributor, not a `Registration`

**Where.** `T addContributor<T extends PassContributor>(T contributor)` (R/renderer_steps.dart:611) and `bool removeContributor(PassContributor)` (:627).
- Every other `add*` on `RendererSteps`, `RenderHooks`, `LightTypes`, `TextureCodecs`, `EditorPieces` and `EditorPanels` returns a `Registration` that takes the entry back.
- The scope tracks a private `Registration` (:616), so a plugin works.
- The application gets a second teardown verb with a `bool` answer instead.

**Other engines.** Bevy and Godot pair add with remove by handle. jME pairs `addProcessor` with `removeProcessor`, the shape flutter3d left behind with `Registration`.

**Why it is a break later.** The return type is frozen, and audit 33 B2 widened the rule for callback slots, not for this.

**Fix.** Return `Registration`. Keep `removeContributor` until the next major, deprecated, or drop it now. Make the "`add*` returns `Registration`" rule cover generic returns.

**Migration:** manual. Callers that chain on the returned contributor keep their own reference.

### B3. `RenderHooks.addSkinningHook` registers a hook that never skins

**Where.** R/render_hooks.dart:457-462: "**A listed hook does not skin by being listed**: it skins once `RendererSteps.placeSkinningHook` has placed it". `placeSkinningHook` (R/renderer_steps.dart:511) lists the hook itself.

This is a frozen public method whose only effect is to put a hook in a list that tools read. An author who finds `addSkinningHook` beside `addLodPolicy` and `addDrawListHook`, which do work, gets a silent no-op. This is the trap audit 28 found in `FrameGraphBuilder.place`.

**Fix.** Remove `addSkinningHook` from the public surface, keeping the `skinningHooks` getter. Alternatively make it do what `placeSkinningHook` does and drop the other, so that a hook has one entrance.

**Migration:** manual (`renderer.renderSteps.placeSkinningHook(hook)`).

### B4. `step:` and `owner:` for one argument

**Where.**
- `addNode(RenderNode node, {RenderAnchor? at, RenderStep? step, …})` (R/renderer_steps.dart:225).
- `addComputeStep(ComputeStep step, {RenderAnchor? at, RenderStep? owner, …})` (:386).
- `addFieldUpload(FieldUpload upload, {…, RenderStep? owner, …})` (:473).

All three mean "the render step that switches this node off". `owner` elsewhere means something else: `NodeFailure.owner` is "worded for a person" (R/frame_graph.dart:421, CONTRACTS:493), and `NameTakenException.owner` is the holder of a name. `addComputeStep` cannot say `step:` because its positional parameter is already called `step`.

**Fix.** Use one name, `switchedBy:` (or `step:` with the positional renamed `computeStep`), on all three.

**Migration:** parameters (a named-argument rename `dart fix` can carry).

### B5. `ComponentRegistry.register`

**Where.** P/ecs.dart:336. The `verbAllowed` exemption (REPO:4041-4044) says it is "not an entry a `Registration` takes back, and it answers nothing". Both are false: the snapshot has `Registration register<T>(ComponentCodec<T> codec, {bool published})`, and `exclude` beside it returns one too.

D183 renamed `register` to `add` on eight registries. This is the ninth. Bevy's `register_type` is a different case, a reflection registry with no handle. Audit 36 called this RC2-28 and "cheap". By this audit's test it is a blocker: a rename after the tag is a break.

**Fix.** Rename it `add`, with a `fix_data.yaml` entry, and delete the exemption.

**Migration:** rename.

### B6. Registries: the growth promise and the growth plan disagree

**Where.**
- API.md:306-308: "Every registry and the host are `base` classes: a member added in a minor arrives with a default body, so a test double written against 1.0 keeps compiling."
- `hookParametersAllowed['LoopRegistry']` (REPO:2384-2385): "it grows by a member with a default, **and its calls by named parameters a caller may leave out**". `EventRegistry` and `ComponentRegistry` follow "for LoopRegistry's reason" (:2314, :2352).
- A named parameter added to an abstract method breaks every override. 4.3R did exactly that with `reads:`/`writes:`, and 16 test files outside `flutter3d_sim` still declare `extends LoopRegistry` (`rg -l "extends LoopRegistry"`, every one under `test/`).
- There is no public fake host or registry (audit 36 RC2-26), so an outside author writes the same double.

**What grows here elsewhere.** Bevy's systems gained run conditions, system sets and ambiguity labels. Each arrived as a combinator on the system config value (`.run_if()`, `.in_set()`), not as a parameter of `add_systems`. flutter3d has none of these yet. Each would arrive as a named parameter of `addSystem`, which is the break API.md says will not happen.

**Why it is a blocker.** The sentence in API.md is a promise in the frozen document, and the plan in REPO breaks it at the first such minor.

**Fix (recommended).**
- Say in API.md and CONTRACTS that the registries in `flutter3d_plugin_api` are implemented by the engine. A subclass outside the repository is not covered by semver. Their calls grow by optional named parameters.
- Ship `PluginTestHost`, with fake `LoopRegistry`, `EventRegistry` and `ComponentRegistry`, in `flutter3d_testing` (snapshotted and kept compiling by the engine). Point API.md and `testing-a-game.md` at it.

The alternative, a spec object (`addSystem(SystemSpec)`), breaks every caller now and buys nothing the fake does not.

**Migration:** none for callers. For test doubles, "use `PluginTestHost`".

## 4. RC3 and NOTE

### RC3 (additive; bugs among them may enter under the freeze)

- **R1. Wasm systems declare nothing.** `installWasmSystem` calls `addSystem` without `reads`/`writes` (PR/wasm/system.dart:619-625), although `WasmFieldSpec.writable` says what a module writes. Map the field specs to `reads`/`writes`, and run `unorderedAccess` in `plugin.determinism`.
- **R2. A contract sentence the browser does not keep.** CONTRACTS:597 says a render module's "fuel is counted per frame". `browserWasmRuntime` has `isMetered => false` (PR/wasm/js_runtime_web.dart:54) and `fuelUsed => 0` (:148). Write the exception into CONTRACTS now. Add a wall-clock guard that quarantines the node.
- **R3. Manifest relations beyond `dependsOn`.**
  - Unreal marks a plugin dependency optional.
  - O3DE gives `dependencies` version specifiers, `compatible_engines` and `engine_api_dependencies`, and system components have provided, required and incompatible services.
  - Blender gives each permission a reason.
  - flutter3d has `dependsOn` with ranges only (P/manifest.dart).

  `optionalDependsOn`, `conflicts`, `requires` (device features: compute, 3D textures, MRT count, audit 28 L30) and permission reasons are new manifest keys. They are additive: a 1.0 engine refuses a plugin whose `apiVersion` is newer, and a 1.0 reader keeps an unknown key in `extra`.
- **R4. Fault surface.**
  - The renderer still has no catch for a `FrameGraphException` at compile, so a plugin node with a bad declaration loses every frame.
  - `engine_loop.dart` catches nothing around a system.
  - There is no `PluginFaulted` event (Fyrox has `on_game_error`).

  The isolation is behaviour and the event is a new `BusEvent`. Decide now, and write into CONTRACTS, that frame-phase systems will be quarantined while step-phase systems keep failing loudly, so that 1.1 does not change a documented behaviour.
- **R5. Device loss.** Fyrox gives a plugin `on_graphics_context_destroyed/initialized`. flutter3d reinstalls every plugin from `Flutter3dView._recover`, but a borrowed renderer leaves plugin nodes stale (audit 36 RC2-25). Add `FrameGraphNode.restored(…)` with a default body, or a scoped `RendererSteps.deviceResources`.
- **R6. Editor events.** Godot's `EditorPlugin` has `_handles`, `_edit`, `_make_visible` and the `scene_saved` signal, and Blender has `bpy.app.handlers` (`load_post`, `save_pre`). A flutter3d editor plugin sees the selection only inside a panel's builder (`EditorPanelContext.selection`), and `EditorPieces.listen` reports registry changes only. Add an editor event registry (selection, document opened, saved, closed). Loading plugins into a stock editor is rc.3 by D69.
- **R7. Signatures in the Wasm vocabulary.** The base is re-recorded from the `v1.0.0-rc.1` tag (plan, decisions of 2026-10-19), and `wasm_abi.vocabulary` still records only `wasm import f3d param 3`, with no arity. A changed import signature passes the rule. Record the signatures before the base, or the base freezes the gap until 2.0.
- **R8. Backend names.** `PluginManifest.backends` and `PluginHost.backend` are free strings, and API.md:127 says "the backends it runs on" without naming them. The frozen part is "the meaning of a manifest field" (API.md:1419). rc.3 adds drawing through wgpu-native, which is WebGPU's API on DX12, Vulkan or Metal. Write the list of names (`impeller`, `webgl2`, `webgpu`, `cpu`, and what wgpu reports) and whether the native API is a separate field before rc.3 makes the choice for you.

### NOTE

- **N1.** `RenderFrame.placement` is `Object?` (R/render_node.dart:244), and `FramePlacer.place` answers `Object?` with a `pending` sentinel. A typed getter can come later. Say in API.md that the untyped one stays.
- **N2.** `FrameGraphNode` declares resources twice: the `reads`/`writes`/`keeps` getters and `setup(FrameGraphBuilder)`. Unreal's RDG and Bevy's nodes have one route each. Say which is the way and that the getters are the shorthand.
- **N3. Names in two shapes.**
  - Some registrations take the name as an argument: `EditorPieces.addGizmo(String written, …)`, `addImporter(String, …)`, `addToolMode(String, …)`, `addCommand(String, …)`, `LoopRegistry.addSystem(String, …)`.
  - Others read it from the value: `addMenuItem(item)`, `addPanel(panel)`, `TextureCodecs.add(codec)`, `addShadowTechnique(technique)`.
  - `DrawListHook`, `LodPolicy`, `PacingPolicy`, `QualityPolicy` and `PassContributor` have no name at all, so a failure or a diagnostic can name only their plugin.

  An optional `String get name` with a default is additive. Write the rule for which shape a new registration uses.
- **N4.** `EditorToolbarItem` is a two-case sum written as nullable `command`/`toolMode` fields. A third kind would be a third nullable field that existing readers do not check.
- **N5.** `registerFlutter3dExtension` is exported from `flutter3d_plugin_api`. It checks only the `ext.flutter3d.` prefix, so a plugin can register outside its namespace and outside its scope, beside the scoped `VmExtensions` (P/vm_extensions.dart:92). Say in API.md that plugins use `VmExtensions`, or move the function to an engine-only library.
- **N6.** The badge needs the render checks on `cpu` only (`renderBadgeBackend`, `flutter3d_conformance/lib/plugins.dart:180`). That matches the decided acceptance, but `plugins.md` should say "on the CPU backend" so that the badge does not read as four backends.
- **N7.** `FrameContext.device` hands a node the whole `GraphicsDevice`, so declared reads and writes are not enforced, only compiled. rc.3's `ValidatingDevice` can check use against declarations without a shape change. Say so in API.md rather than imply enforcement.
- **N8.** Two sentences from audit 36 are still missing from CONTRACTS: N-6 ("a system that declares no reads or writes is never checked") and N-5 (one ABI counter for step and render modules).

## 5. What is good

- **Lifecycle and teardown are symmetric everywhere except B2.** Scoped registries track every `Registration`, cancel newest first, and cancel a late arrival after disable. `ready` has a defined failure. This is Bevy's `build`/`ready`/`finish` with a teardown Bevy does not have.
- **The version story is better than Godot's or Unreal's.**
  - A plugin API number has a written policy and a rule that moves it.
  - Snapshots per package.
  - The Wasm ABI with "since" on every import, as GDExtension's interface functions are looked up by name.
  - `.f3dplugin` keeps unknown keys and refuses reserved ones.
- **The one-context rule exists and is enforced from snapshots.** The engines compared either have no such rule (Godot `_render_callback`, Fyrox `on_ui_message`) or learned it late (jME's `default` methods). B1 is a hole in it, not a missing rule.
- **Order and dependencies are declarative.** Phases and systems by name, nodes by anchor and name, plugins by dependency ranges with cycles named. Bevy's ordering is the only one in the comparison as expressive, and it pays with breaking minors.
- **Conformance and the badge pinned to a suite version are unique in the comparison.**
- **Permissions are an open set and enforced** for run-time plugins and MCP tools, close to Blender 4.2's model.
