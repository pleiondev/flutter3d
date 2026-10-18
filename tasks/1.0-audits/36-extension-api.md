# 36. The extension API, rechecked (read-only audit, 2026-10-18)

This audit reads branch `1.0.0` at `c4961e843`, after waves 4.3G, 4.3H, 4.3I, 4.3R and 4.3U. It repeats audit 28 (`28-extension-api.md`, at `9f4312f64`) on today's tree and checks the work against decisions 111–125, 130–131, 143–147, 151, 160 and 183–187 (`tasks/1.0-readiness-review.md` §6) and the plan's rows 4.3G, 4.3H, 4.3I, 4.3R and 4.3U (`tasks/1.0-rc1-plan.md:553-632`). It is step 4.3.6. After it, rc.1's scope freezes.

Abbreviations, as in audit 28:

| Short | Path |
|---|---|
| **P** | `packages/flutter3d_plugin_api/lib/src` |
| **R** | `packages/flutter3d_core/lib/src/engine/render` |
| **F** | `packages/flutter3d_core/lib/src/formats` |
| **PR** | `packages/flutter3d_plugin_runtime/lib/src` |
| **API.md** | `packages/flutter3d_plugin_api/API.md` |

No tests, analyzers or builds were run. Claims were checked by reading code with `rg`, `fd` and Read. Where a claim is inferred from code rather than read end to end, it says so.

Classes:
- **BLOCKER**: changing it after the tag breaks a caller, a catcher or a saved document, so it must be fixed before rc.1.
- **RC2**: additive, or a bug fix that does not change a frozen shape. It can wait. Under the freeze, the bugs among these still enter.
- **NOTE**: cosmetic, or docs.

## Verdict

Wave 4.3 closed audit 28's three blockers:
- Registration is synchronous, with `PassSkip.pending` and `ready(host)`.
- Lighting models are `<ns>.Name`, compiled as `<ns>__Name`.
- `FrameGraphBuilder.place` is wired.

It also closed most of the SHOULD list:
- A throwing node is quarantined and the frame is drawn.
- A throwing `install` is held off with a reason.
- Nodes run per view with the right `viewIndex`.
- Codecs, plugin shader needs, the plugin bundle and backend compilers reach the build and the loaders.
- Takeovers need `replaces` and a permission.
- Policies are registrations that chain.
- Remote Wasm needs a `sha256`.
- Render checks count toward the badge.
- Ten template kinds compile in CI.

The Wasm render ABI 3 exists in the shape decisions 145–147 asked for. The kernel is in better shape than at audit 28.

**Five blockers remain. Each is cheap, and each is a shape or contract that the tag would freeze:**
1. Decision 114 is half done. Seven registries in `flutter3d_sim`, `EditorPieces` and `EditorPanels` still refuse a taken name with `ArgumentError`. Their frozen abstract docs promise it, and `NameTakenException`'s own doc says that never happens.
2. The frame graph snapshot (`f3d.frameGraph` v1, exported from both facades) throws on a `PassSkip` it does not know, although `PassSkip` is an open set meant to grow. Its `owner` holds a display string, not the plugin id.
3. The `.f3dplugin` `vertexLayouts` section is read, validated and then ignored. A 1.x minor that gives it meaning changes what existing plugins draw.
4. `FrameGraphError extends Error` is thrown for problems a plugin's data causes, so no well-behaved catcher handles it.
5. `standardVertices` is still a public top-level function of `flutter3d_core`.

**One acceptance gap is not a shape blocker.** The plan's acceptance requires "a Wasm render node passes conformance on four backends" (`1.0-rc1-plan.md:653`). It runs only on the recording fake, and only `render.nodes` is checked.

The wave also introduced bugs:
- a placement cache that never retries;
- a snapshot that never carries the owner it declares;
- a throwing `uninstall` that drops a batch of plugin changes and their journal;
- `command.run`, which still reaches plugin commands without the `tools` permission.

These are RC2 by class, but they are bugs and may enter after the freeze.

## Blockers

| # | Finding | Where | Fix | Touches |
|---|---|---|---|---|
| B1 | Duplicate names refused with `ArgumentError`, against D114 and against `NameTakenException`'s doc ("never as an `ArgumentError`", P/registration.dart:10-16) | `EngineLoop` phases and systems `flutter3d_sim/lib/src/loop/engine_loop.dart:1237,1287`; events `event_bus.dart:139`; components `ecs/ecs_world.dart:559`; snapshot parts `ecs/snapshots.dart:90`; fields and subsystems `loop/subsystems.dart:49,164`; `EditorPieces` commands, components, palette, gizmos, importers `flutter3d_editor_core/lib/src/editor_pieces.dart:379,512,563,936`; panels `flutter3d_editor_widgets/lib/src/editor_panels.dart:183`. Frozen docs say `ArgumentError`: P/loop.dart:295,321, P/events.dart:271, P/ecs.dart:335,623 | Throw `NameTakenException(name, what:, owner:)` in each; fold `EditorPieces._refuseTaken` (:933) into `_refuseTakenName` (:767); fix the five doc lines. Extend the structure rule to flag a duplicate-name `ArgumentError` in any `PluginRegistry` subclass | sim (loop, ecs, events, subsystems), plugin_api docs, editor_core, editor_widgets, tool/structure |
| B2 | Snapshot v1 cannot grow with `PassSkip`, and `owner` is the wrong key | `SkippedPassSnapshot._read` throws `FormatException` on an unknown reason (R/frame_graph_snapshot.dart:216-224), while `PassSkip` is open (R/frame_graph.dart:452-458, ten values to :546). `owner` is `NodeFailure.owner`, a sentence (`plugin "acme.glow"`), not `NodeFailure.plugin` (frame_graph.dart:403-431). Exported from `flutter3d.dart:215` and `flutter3d_game.dart:348`; not described as a contract or as not frozen anywhere in `docs/` or CONTRACTS | Read an unknown reason as a reason kept by name (for example `PassSkip.byName(n) ?? PassSkip.unknown(n)`, or a `reasonName` string beside the typed field). Add `plugin` (the id) beside `owner`. Write the envelope into CONTRACTS with "readers keep unknown reasons and keys" | core render (`frame_graph*.dart`), `docs/CONTRACTS.md`, the snapshot test |
| B3 | `vertexLayouts` is a section with no consumer | `install` is empty: "nothing of the engine's takes a plugin's layout by name yet" (`flutter3d_core/lib/src/data_plugin/render_sections.dart:870-876`); read and validated at :847-856 | Refuse the key until it has a consumer ("reserved for 1.x"), or wire it to `MeshVertexLayouts` now. Accepting and ignoring it freezes a no-op that a minor would turn into a picture change | core `data_plugin/render_sections.dart`, API.md §"Data plugins", the sample |
| B4 | `FrameGraphError extends Error` | R/frame_graph.dart:606, thrown seven times in `frame_graph_compile.dart` for graph shapes and undeclared reads a plugin's node supplies | Make it an `Exception`; `PluginException` when the compile can name the node's plugin. Changing the supertype after the tag changes what every `on Exception` sees | core render, `api/flutter3d_core.api` |
| B5 | Leaked helper `standardVertices` | `flutter3d_core.api:6514`; defined R/render_hooks.dart:242, exported through `flutter3d_core.dart:133` with only `RenderHooksInternals` hidden | Make it private or `hide` it in the facade | core render, the api snapshot |

## 1. Audit 28's findings today

### Blockers of audit 28

| # (28) | Finding | Today | Evidence |
|---|---|---|---|
| 1 | Asynchronous registrations under a synchronous `install` | **fixed** | `addComputeStep`, `addWorkload`, `addFieldUpload`, `placeSkinningHook` return `Registration` at once (R/renderer_steps.dart:383,425,470,511); the node is added at :235 and followed at :252-270; `PassSkip.pending` (R/frame_graph.dart:536) is used by compile (frame_graph_compile.dart:618); `ready(PluginHost)` (P/manifest.dart:658) is called after install (P/manager.dart:575), and a throwing `ready` switches the plugin and its dependents off (:282-306). A registration after the plugin ended is cancelled (:620-627). Leftovers are in RC2-1 and RC2-2 below |
| 2 | Lighting-model names `<ns>_Name` | **fixed** | `name` derives `<ns>.Name` from `shaderName` (F/lighting_model.dart:278-282); `shaderNameOf` (:287); `__` refused in ids (P/manifest.dart:486-489) and in model names (F/lighting_model.dart:720-744); old words read through `named` (:683-687, D130). See RC2-12 and N-4 for edges |
| 3 | `FrameGraphBuilder.place` unwired | **fixed, no conformance** | `placer: _placements.placer` (R/renderer.dart:4571), `_FramePlacements` (R/renderer_steps.dart:1270-1311); tests `flutter3d_cpu/test/compute_wiring_test.dart:76-79`, `flutter3d_core/test/engine/frame_graph_builder_test.dart:184`. No render check calls `place` (render_checks.dart:116-129). There is a new caching bug (RC2-3) |

### SHOULD items of audit 28

| # (28) | Finding | Today | Evidence |
|---|---|---|---|
| 4 | Fault isolation in the frame | **partly fixed** | A per-node catch (R/renderer.dart:6289-6306); `NodeFailure` names owner and plugin (R/frame_graph.dart:403-431); unbound kept resources get a blank (renderer.dart:6301-6306); debug reports through `FlutterError.reportError` in `SceneSurface` (`flutter3d_app/lib/src/surface/scene_surface.dart:248-263`); test `flutter3d_core/test/engine/node_quarantine_test.dart:251`. Open: no `PluginFaulted` event, `PluginStatus` untouched, loop systems not isolated (no catch in `engine_loop.dart`), a compile-time `FrameGraphError` from a plugin node still loses every frame (RC2-4) |
| 5 | `installAll` aborts on one throwing `install` | **fixed** for install (P/manager.dart:216-261). **Open for `uninstall`**: `_Entry.uninstall` is try/finally (:583-592); in `applyPending` `_requests` is cleared at :433 before the loop and `_journal.addAll` at :437 is skipped, so the rest of the batch is lost and applied changes are not journalled (RC2-5) |
| 6 | `placeSkinningHook` refuses outside plugins | **partly fixed** | Named `<namespace>.skinning_<n>` from the scope (R/renderer_steps.dart:512-519). Still no scoped test (`flutter3d_cpu/test/skinning_hook_test.dart` is unscoped). `<n>` is renderer-wide `_store.sequence`, so a plugin cannot list the name in `PluginRenderPoints.nodes`, and `render.nodes` refuses unnamed nodes (render_checks.dart:365-382). A skinning plugin likely fails its own conformance (inferred; RC2-6) |
| 7 | `viewIndex` never set | **fixed** | `ViewRuns.perView` default (R/render_node.dart:292-339); the renderer loops views (R/renderer.dart:6247-6287); test `frame_views_test.dart:179`. No two-view conformance check (render_checks.dart:240 renders one view) |
| 8 | Texture codecs never consulted | **mostly fixed** | Passed at `level_loader.dart:545,900`, `model_asset.dart:275`, `material_loader.dart:191,395`, `hot_swap.dart:240,258,359`, `scene_widgets.dart:1268`. Missed: `EnvironmentMap.fromEncoded` has no `codecs` (R/environment_map.dart:325-331; called at `hot_swap.dart:500`); the project template loads with no decoders, codecs or models (`flutter3d_build/lib/src/project_kinds.dart:225-228`) (RC2-7) |
| 9 | Plugin shader needs dropped | **fixed** | `_resolvePluginNeeds` refuses a dotted need with no stage, naming the package (`flutter3d_build/lib/src/shader_build.dart:797-822`); bare unknown needs refused (`plugin_discovery.dart:706-718`, P/manifest.dart:326-330) |
| 10 | No production code loads the plugin bundle | **fixed for Dart plugins** | `Flutter3dView` loads `pluginMaterialAssetFor` per model and calls `addMaterials` (`flutter3d_app/lib/src/view/flutter3d_view.dart:718-765`). The `Registration` from :755 is dropped (RC2-8). `RuntimeShaders` is still constructed nowhere in production, so a data plugin with materials fails with "hand one to the engine" (`data_plugin/render_sections.dart:541-551`) (RC2-9) |
| 11 | Unchecked takeovers | **fixed, one gap** | `provide` needs a declared step and `PluginPermission.replace` (R/renderer_steps.dart:697-705,1079-1113); `addMaterials` confined (:814-828,1130-1142); `removeContributor` owner-only (:627-637); `FrameResources.declare` namespaced (R/frame_resources.dart:264-284). Gap: two plugins may both list `Pbr` in `replacesStages`; the last library wins silently (RC2-10) |
| 12 | Editor commands reach agents without `tools` | **partly fixed** | `shareCommands` offers only commands with `offersTools`, and an unhinted one counts as `destroys` (`flutter3d_mcp/lib/src/editor/plugin_commands.dart:45,62`; `editor_pieces.dart:971-975`). **Bypass:** the tool `command.run` runs any plugin command by name with no permission check (`flutter3d_mcp/lib/src/editor/editor_tools.dart:1051-1094`), hinted `writes` (`editor_server.dart:44`) (RC2-11) |
| 13 | Policies as settings fields | **fixed** | `RenderHooks.add*` return `Registration` and chain by rank and sequence, `null` passing on (R/render_hooks.dart:384-475,537-543,590-593); shadow-technique names namespaced (:489-513). The application's own `FramePacing.policy` / `AdaptiveQuality` policy is asked first, by design (:1-11,429-445) (N-7) |
| 14 | LOD last-wins, sort first-wins | **fixed** | Chains as above (`_LodChain` :626) |
| 15 | Duplicate names are `ArgumentError` | **partly fixed** | `NameTakenException` (P/registration.dart:18) in RendererSteps, LightTypes, RenderHooks, LightingModels, TextureCodecs, ModelDecoders, MaterialCompilerRegistry, McpTools, data sections, the manager, and editor menus, toolbar and tool modes. Not elsewhere: **B1** |
| 16 | Wasm render ABI not implemented | **fixed in shape, not in acceptance** | See §3 |
| 17 | Render conformance outside the badge | **fixed** | `plugin.render` (`flutter3d_conformance/lib/src/plugins/plugin_checks.dart:29,737-809`); `earnsBadge` needs the required checks on `cpu` and fails on any failed `render.*` (`lib/plugins.dart:147-176`); `render.drawList`, `.lod`, `.skinning`, `.compute`, `.codec` (`flutter3d_conformance_render/lib/src/render_checks.dart:116-129`); the CPU run on every PR (`tool/ci.sh:537-542`, `ci.yml:11`). Gap: only nodes trigger the requirement (plugin_checks.dart:782-790) (RC2-13) |
| 18 | Templates | **fixed** | Eleven `PluginKind`s (`flutter3d_build/lib/src/plugin_template.dart:41-128`); `tool/compile_plugin_kinds.sh` analyses and tests ten from `tool/ci.sh:563-564`, and `backend` through `examples/flutter3d_backend_null`. The `data`/`wasm` kind is a step module only (:114-121) (RC2-14) |
| 19 | Readers ignore plugin lighting models | **partly fixed** | `.shipped` only as the null fallback (`material_commands.dart:238`, `project_format.dart:2538`, `lighting_json.dart:31,54,108`). Callers passing nothing: `apps/flutter3d_modeler/lib/src/opening.dart:102`, the modeller's `bin/export.dart:75`, `SetMaterialField` from JSON (`command.dart:1030-1034`). D131 is enforced in `.fmat` (F/fmat/fmat.dart:121-137) and `.f3d` (F/f3d/f3d_loader.dart:203-210,288-294), not in `.f3dproj` (RC2-15) |
| 20 | `MaterialCompilerRegistry` not given to the build | **fixed** | `discoveredCompilers` (`shader_build.dart:322-323`, `build_steps.dart:386`, `backend_compilers.dart:35`); the null backend declares `flutter3d_backend:` and is tested (`shader_build_test.dart:321-395`) |
| 21 | Remote Wasm without integrity | **fixed** | `wasmIntegrityRefusal` (PR/wasm/system.dart:236-281) for `wasm` and `wasmRender` (PR/data/data_plugin.dart:745-756). Plain `http:` counts as remote; other remote resources a section names (an `.f3dmat`) are not pinned (RC2-16) |
| 22 | Leaked `standardVertices` | **open** | **B5** |
| 23 | Stale docs | **partly fixed** | Fixed: API.md:778 lists `addWorkload` as synchronous; `site/content/reference/plugins.md:32` says eight checks. Open: the README registries table (`flutter3d_plugin_api/README.md:158-165`) still omits `RendererSteps`, `LightingModels`, `TextureCodecs`, `RuntimeShaders`, `LightTypes`, `RenderHooks`; `material-language.md:66` still says "must be a slot the engine binds" (N-1) |

### LATER items of audit 28

| # (28) | Item | Today |
|---|---|---|
| 24 | Custom vertex attributes | Open; the data section that names them is **B3** |
| 25 | Plugin expressions in the material language | Open; `parseMaterial` takes no hook (F/material_language/material_parser.dart:241) |
| 26 | Graph-created buffers; document reads/writes checked | Open; `ResourceDesc` is texture-only (R/resource_desc.dart:143-175) |
| 27 | Plugin light types in the engine's PBR loop | **Done through D123** (`lighttype` in `.f3dmat` 3, `F3dLightTypeHook` in `pbr.glsl:668-690`, `surface.glsl:582-665`, WebGL, CPU). An unhooked plugin light still adds nothing; a hooked one is always lit as a point (RC2-17). `maxLights` 8 is fixed by D156 |
| 28 | Data sections; expression systems | `lightTypes` and `lodTables` consumed (`render_sections.dart:764-785,957-972`); `vertexLayouts` not (**B3**); expression systems still refused at install (PR/data/data_plugin.dart:919-929) |
| 29 | Wasm with f32 | Done for render modules only (PR/wasm/module.dart:543-544,572), as D146 says |
| 30 | Manifest device-feature requirements | Open; `backends` only (P/manifest.dart:294) |
| 31 | Editor plugins in a stock editor; menus | Menus, toolbar and tool modes done (§4); stock-editor loading is rc.2 (D69) |
| 32 | `install` re-run on hot reload | Open; `flutter3d_app/lib/src/hot_swap/hot_swap.dart` never calls `install` |
| 33 | System reads/writes | Done by 4.3R (§5) |
| 34 | One decoder registry | Done by subtyping: `Decoders extends ModelDecoders` (`packages/flutter3d/lib/src/engine/assets/decoders.dart:29`) |

## 2. The hooks, as context objects

API.md:310-348 holds the one-context-object rule, and every hook audit 28 listed takes one. Two shape notes:
- **`DrawListContext` is still one shared mutable object per renderer.** Its `late` fields are refilled per mesh (R/render_hooks.dart:38-58,552-568). There is no material or bounds accessor. `LodContext` (:82-103) has no node or mesh. Members can be added in 1.x, but a hook that keeps the context past the call sees it change. API.md should say "valid only during the call" (N-3).
- **API.md's hook table is incomplete.** It omits `LodPolicy`/`LodContext`, `PacingPolicy`/`PacingContext`, `QualityPolicy`/`QualityContext`, the shadow producers, `EditorToolMode` and the Wasm render node. Some of these appear only in the render-steps row at API.md:837 (N-2).

## 3. The Wasm render ABI 3 (4.3I)

| Decision | State | Evidence |
|---|---|---|
| D146 step vs render module by declaration, checked at decode | done | `WasmModuleKind` (PR/wasm/abi.dart:72-111); `wasmRender` decoded as `render` everywhere (PR/data/data_plugin.dart:788-797); one module under both sections refused (:548-557); f32 only in render modules (PR/wasm/module.dart:543-544,572); ABI < 3 render module refused (abi.dart:131-135); test `example/test/acme_pulse_test.dart:115-124` |
| D145 own instance, outside save and digest | done | `wasm/render.dart:122-125,149-158`; save and digest cover `_wasmSystems` only (data_plugin.dart:977-993,1090-1092); test `acme_pulse_test.dart:159` |
| D147 scalar imports, `(ptr, len)`, resources by index | done, narrow | Imports `param`, `param_floats`, `draw()`, `time`, `view_size`, `light_code`; exports `f3d_abi`, `f3d_render_node(frame, view)` (abi.dart:148-184,341-462; signatures `module.dart:177-185`). The only indexed resources are parameters and lights; `draw()` takes no arguments; there are no textures, meshes or buffers. Further imports arrive under a new ABI number, which is additive |
| A trap | done | The node latches and is quarantined as `PassSkip.failed` (render.dart:126-130,182-203; R/renderer.dart:6532-6546); test `acme_pulse_test.dart:166-181` |
| Fuel | partly | `fuelPerFrame` 200 000 (abi.dart:205,227); `browserWasmRuntime` counts no fuel (`wasm/js_runtime_web.dart:148`), so a runaway render node in a browser has no per-frame cap, and neither CONTRACTS nor API.md says so (RC2-18) |
| ABI frozen in docs | done | `docs/CONTRACTS.md:524-560`, API.md:1235-1262 |
| ABI snapshot | partly | `flutter3d_plugin_runtime/api/wasm_abi.vocabulary` and base `tool/api/abi_base/wasm_abi.vocabulary` record names and the ABI each arrived in, **not signatures** (`tool/wasm_vocabulary.dart:45-57`). A change to `param`'s arity passes the rule. This should be fixed before the tag records the base (D149) (RC2-19) |
| Sample | done | `example/plugin/acme_pulse.f3dplugin` with `pulse.wat`, `pulse.wasm`, `pulse.f3dmat` |
| **Conformance on four backends (acceptance, rc1-plan:653)** | **not met** | Only on the recording fake, label `'fake, data'`, only `render.nodes` (`example/test/render_conformance_test.dart:142-184`; the comment at :148-152 says the CPU picture needs `flutter3d_app`'s compiler). The GPU harness `example/gpu/` never names the pulse. The committed report has `"badge": null` (`example/flutter3d_plugin_runtime_example.conformance.json:8`) |

One counter numbers both module kinds: a step module of ABI 3 is one of ABI 2 (abi.dart:38-43). That is acceptable, but CONTRACTS should say that an addition to either kind moves the number for both (N-5).

## 4. The editor API (4.3I, D124's API half)

- **Menus, toolbar and tool modes exist.** `EditorMenuItem`, `EditorToolbarItem` and `EditorToolMode` (`flutter3d_editor_core/lib/src/editor_menus.dart:102-286`) are added through `addMenuItem`, `addToolbarItem` and `addToolMode`, with namespaced names and `NameTakenException` (`editor_pieces.dart:767-902`).
- **The new API is undocumented.** It appears in neither API.md (§"The editor and MCP tools", :1029-1134) nor `site/content/reference/plugins.md` (N-2).
- **"Typed panel commands" are a name and a map.**
  - `EditorPanelContext.runCommand(EditorCommandValue)` (`flutter3d_editor_widgets/lib/src/editor_panels.dart:90`) calls `toJson()`.
  - `EditorCommandValue` is `name` plus `Map` (`flutter3d_plugin_api/lib/editor.dart:777-794`).
  - Menu and toolbar items take `command: String` and `arguments: Map` (`editor_menus.dart:128-132,170-174`).
  - A typed overload can be added in 1.x, so this is RC2-20. It is not what D124 promised.
- `EditorRegistry` is still an empty `abstract base` marker (`editor_pieces.dart:142-145`).
- The data plugins' `editor` section has hints only, with no menus or tool modes (`editor_section.dart:13-74`).

## 5. System reads and writes, the frame graph snapshot, uniform blocks, device loss (4.3R)

- **`reads:`/`writes:`** are `List<String>` with empty defaults on `LoopRegistry.addSystem` (P/loop.dart:306-331), matched in `EngineLoop` (`engine_loop.dart:1178-1195,1468-1496`).
  - Declaring nothing means "never checked" (`flutter3d_sim/lib/src/loop/system_access.dart:7-9,42-43,130-134`). The tag freezes that default: turning it into "touches everything" later would fail working programs. Write it into CONTRACTS as the rule (N-6).
  - The check is a debug `assert` at the first step after a change (`engine_loop.dart:1133-1141`); `unorderedAccess()`/`validateOrder()` answer it in release (:1406-1422). Only step phases are checked.
  - The message names systems, phase and state, **not the owning plugins**, although `_System` holds its scope (:1308) (RC2-21).
  - **Wasm systems cannot declare.** `installWasmSystem` passes no `reads`/`writes` (PR/wasm/system.dart:618-624), although `WasmFieldSpec` says which fields it writes. A Wasm system racing a Dart system on one field passes silently (RC2-22).
  - Conformance never calls `unorderedAccess` (RC2-22).
- **The frame graph snapshot.**
  - `FrameGraphSnapshot`, `FrameGraphPassSnapshot` and `SkippedPassSnapshot` are in R/frame_graph_snapshot.dart:18,163,206. The envelope is `f3d.frameGraph` v1, and newer versions are refused (:30-62). It is read by `ext.flutter3d.render.graph` (`flutter3d_app/lib/src/diagnostics/render_extensions.dart:233-251`) and the MCP tool `render_graph` (`editor_tools.dart:285-294`).
  - Its shape problems are **B2**.
  - **Bug:** the snapshot is built from `CompiledFrameGraph.skipped` (:281-307), but compile creates its `SkippedPass` without a `failure` (`frame_graph_compile.dart:602`). Only `FrameResult.skipped` gets one (R/renderer.dart:6533-6547). `owner` and `error` are therefore always null in snapshots, and no test covers them (RC2-23).
  - Mermaid shows `name (reason)` only (:120).
- **Typed uniform blocks** (`flutter3d_build/lib/src/uniform_blocks.dart`) cover D21 plugin blocks in principle (:128-139,349-355). They are generated only for a package depending on `flutter3d:` (`material_build.dart:305-310`), and the plugin template depends on `flutter3d_plugin_api`/`flutter3d_core` (`plugin_template.dart:341-362`). A plugin's own `.f3dmat` gets neither the classes nor the check (RC2-24). Only fragment stages are covered.
- **Device loss.**
  - `DeviceResources` (R/device_resources.dart:30,115) says a plugin "registers it there", but `PluginHost` (P/host.dart:40-78) and `RendererSteps` give a plugin no route to it, and no node type has a restore hook.
  - `Flutter3dView._recover` reinstalls every plugin (`flutter3d_view.dart:901-937`). A borrowed renderer, or a direct `Renderer.recoverFromLoss`, leaves a plugin node's GPU state stale (RC2-25).
- **Check counts.**
  - Eight plugin checks in `plugin_checks.dart:21-30`, `ARCHITECTURE.md:3595`, `flutter3d_conformance/README.md:44` and `plugins.md:32`.
  - API.md:1322-1324 lists seven names and omits `plugin.render`. The rule `_conformanceCheckCount` (`tool/structure/rules.dart:4038-4191`) does not read that list or `plugins.md`'s wording, and its doc says "five" (:4030) (N-1).

## 6. Fakes and seams (4.3U), as they meet plugins

- **All 14 fakes are `final class … extends <seam>`, with no `implements`.** The rule checks this (`rules.dart:8150-8160`). `flutter3d_testing` is snapshotted, so they freeze.
- **Rule 151 covers only seams with `Future`/`Stream` members or a platform interface** (`tool/structure/api.dart:2145-2158`).
  - `AssetSource`, `GraphicsDevice` and `PluginSource` have fakes (`tool/structure/repository.dart:1955-1977`).
  - `ModelDecoder`, `TextureCodec`, `ComputeStep`, `Flutter3dPlugin` and `EditorImporter` are in `edgesWithoutFakes` with sound reasons (:1985-2013).
- **A plugin author has no public test kit for the host.**
  - There is no public `PluginHost` or scoped-registry fake; the only host is private `_Host` (P/manager.dart:639).
  - Nineteen test files hand-roll `_Loop extends LoopRegistry`, and each had to add `reads`/`writes` when 4.3R landed. This is the one place where `abstract base` did not protect a subclass: a parameter added to an abstract method breaks overriders.
  - A `PluginTestHost` in `flutter3d_testing`, or a documented "install into a real `EngineLoop` with `PluginHarness`" recipe, is additive (RC2-26).
- **`site/content/reference/testing-a-game.md` says nothing about testing a plugin.**
  - Line 119 ("do not write a second fake") sits against :136 ("a class of your own that `extends` the seam").
  - Line 126's "a `base` seam can gain members with a default body" is true only of members that have one (N-8).

## 7. New findings, by class

### RC2

| # | Finding | Fix | Touches |
|---|---|---|---|
| RC2-1 | A placement that fails asynchronously reaches only `skipped`, never `nodeFailures`, the log, `FlutterError.reportError` or `PluginStatus` (R/renderer_steps.dart:262; R/renderer.dart:6215,6297,6532-6540) | Record the failure in `nodeFailures` on the frame it lands, and set the plugin's status reason | core render, plugin_api manager |
| RC2-2 | `ComputeStep` has no `dispose`; only `WorkloadStep` has one (R/compute_step.dart:548). A placement that lands after cancel may keep its stages (unverified) | `dispose` releases what `prepare` loaded; the late arrival is dropped | core render |
| RC2-3 | **Bug:** `_FramePlacements._byNode` caches by node name, is never pruned, and keeps `answer=null` after a throw (R/renderer_steps.dart:1293-1305). A node re-added with the same request is reported `unsupported` for good, against R/frame_graph.dart:398-399 (inferred) | Key by registration, drop on cancel, and do not cache a throw | core render, a test |
| RC2-4 | A compile-time `FrameGraphError` caused by a plugin node loses every frame; there is no `PluginFaulted` event; loop systems are not isolated | Quarantine the offending node at compile as at execute; publish a fault event; frame-phase systems isolated, step phases loud | core render, sim loop, plugin_api |
| RC2-5 | **Bug:** a throwing `uninstall` aborts `applyPending` after `_requests.clear()` (P/manager.dart:433-437,583-592). The batch is lost and the journal misses applied changes, so the replay diverges | Catch per change, record the error in `PluginStatus`, and always journal what was applied | plugin_api manager, a test |
| RC2-6 | Skinning node name is `<ns>.skinning_<n>` with a renderer-wide `n` (R/renderer_steps.dart:512-519), unknowable to `PluginRenderPoints.nodes`; no scoped test | Name it from the hook (`<ns>.skinning.<hookName>`) or let `render.nodes` accept a declared prefix; add a scoped test | core render, conformance_render |
| RC2-7 | Codecs missed by `EnvironmentMap.fromEncoded` (R/environment_map.dart:325-331) and the project template (`project_kinds.dart:225-228`); `codecs:` is optional everywhere, so forgetting it compiles | Add `codecs:`; the template passes the view's registries | core, build |
| RC2-8 | `Flutter3dView` drops the `Registration` from `addMaterials` (`flutter3d_view.dart:755`), so stages outlive a disabled plugin | Track it in the plugin's scope | app |
| RC2-9 | `RuntimeShaders` is constructed nowhere in production, and its lighting model goes to a private store, not `LightingModels` (`runtime_shaders.dart:671-673,721-723`). A data plugin's `acme.Ink` does not resolve in `.fmat`, and D131 refuses it | `Flutter3dView` builds one per renderer; models register in `LightingModels`; fix the doc example at :589 | core data_plugin, app |
| RC2-10 | Two plugins may claim one stage in `replacesStages`; the last wins silently | `NameTakenException` naming both | core render |
| RC2-11 | **Permission bypass:** MCP `command.run` runs any plugin command without `tools` and without its hints (`editor_tools.dart:1051-1094`) | Apply `offersTools` and the command's hints in `command.run` as in `shareCommands` | mcp |
| RC2-12 | A plugin id may contain `-` (P/manifest.dart:311), giving the shader identifier `acme-ink__Ink` (unverified at compile). `materialStageIn` accepts a leading `_` (`material_namespace.dart:19-26`) | Map `-` in `shaderNameOf`, refuse a leading `_` there too; a test with a hyphenated id | core formats, shaders |
| RC2-13 | The render requirement is triggered only by nodes (plugin_checks.dart:782-790); a plugin with only a LOD policy, codec or draw-list hook is not held to `render.*` | Trigger on any `RenderHooks`/`TextureCodecs` registration | conformance |
| RC2-14 | The `data`/`wasm` template makes a step module only | Add `--kind wasm-render` from the pulse sample | build templates |
| RC2-15 | D131 not enforced in `.f3dproj`; three readers pass no models (`opening.dart:102`, `bin/export.dart:75`, `command.dart:1030-1034`); the build's `_modelNeeds` swallows the refusal and drops a file's engine needs (`shader_build.dart:269-274`, inferred) | Pass the engine's models; `requires` in the project format; the build reads with the discovered models | model_core, modeler, build |
| RC2-16 | Plain `http:` modules accepted with a hash; remote non-Wasm resources unpinned | Refuse `http:` outside debug; `sha256` on every remote resource of a `.f3dplugin` | plugin_runtime |
| RC2-17 | A hooked plugin light is always lit as a point (`type = 1.0`, `surface.glsl:649`); the section's `base` is ignored. WGSL at run time refuses every lit material (`material_wgsl.dart:26-29,77-89`), and the build-time WebGPU path for `lighttype` is unverified | Pass `base` through; add a WebGPU `render.lightType` check | shaders, core, conformance_render |
| RC2-18 | The browser Wasm runtime counts no fuel (`js_runtime_web.dart:148`), so a render node has no cap there | Say so in CONTRACTS and API.md; a wall-clock guard that quarantines | plugin_runtime, docs |
| RC2-19 | The ABI vocabulary has no signatures (`tool/wasm_vocabulary.dart:45-57`) | Record each import's and export's signature before the tag records the base (D149) | tool, plugin_runtime api |
| RC2-20 | Panel, menu and toolbar commands are `name` plus `Map`, not typed (D124) | A typed `EditorCommand<T>` overload beside the map | editor_core, editor_widgets, plugin_api editor.dart |
| RC2-21 | The unordered-pair message omits the plugins | Add the owner to `SystemAccess` | sim |
| RC2-22 | Wasm systems declare no reads or writes; conformance does not run the check | Map `WasmFieldSpec` to `reads`/`writes`; add `plugin.order` or fold it into `determinism` | plugin_runtime, conformance |
| RC2-23 | **Bug:** snapshot `owner`/`error` always null (compile's `SkippedPass` has no `failure`, `frame_graph_compile.dart:602`) | Hand compile the failures, not names; a test | core render |
| RC2-24 | Typed uniform blocks are not generated or checked for plugin packages | Run the generator for any package with the `flutter3d_plugins:` marker | build |
| RC2-25 | Plugin nodes have no device-loss route | `RendererSteps.deviceResources` (scoped) or `FrameGraphNode.restored()` with an empty body | core render |
| RC2-26 | No public plugin test host | `PluginTestHost` in `flutter3d_testing`, or the `PluginHarness` recipe in the guide | testing, site |
| RC2-27 | No conformance for `place` or for a node in two views | `render.place`, `render.views` | conformance_render |
| RC2-28 | `ComponentRegistry.register` is the last `register` after D183 (`flutter3d_plugin_api.api:179`). Its exemption reason says it "is not an entry a `Registration` takes back" (`tool/structure/repository.dart:4012-4015`), but it returns one | Rename to `add` now, which is cheap, or correct the exemption's reason | plugin_api, sim, tool/structure |

### NOTE

| # | Finding | Fix |
|---|---|---|
| N-1 | Stale docs: `flutter3d_plugin_api/README.md:158-165` registries; `material-language.md:66`; API.md:1322-1324 seven check names; `flutter3d_plugin_runtime/README.md:131-133` (Impeller "turns each one off") and :136-163 ("`i32` only", no render modules); `abi.dart:268,290` and `data_plugin.dart:732` ("ABI 1", "four imports"); `rules.dart:4030` "five" | Correct each; extend `_conformanceCheckCount` to API.md's list |
| N-2 | API.md's hook table misses policies, shadow producers, the editor tool mode and the Wasm render node; menus, toolbar and tool modes are undocumented | Add rows and an editor subsection |
| N-3 | `DrawListContext` is reused across meshes | Say "valid during the call" in its doc and API.md |
| N-4 | Built-in models are bare (`Pbr`) while every other built-in is `f3d.`; `lighting_json.dart:25` handles an `f3d.` model that `named` (:676-679) never returns. The D130 alias may be ambiguous (`acme`+`ink_Glow` vs `acme_ink`+`Glow`, first in map order wins, :683-686) | Say in CONTRACTS that bare model names are the engine's; refuse an ambiguous old word, naming both |
| N-5 | Step and render modules share one ABI counter | One sentence in CONTRACTS |
| N-6 | "Declares nothing, never checked" is the frozen default | One sentence in CONTRACTS |
| N-7 | Two ordered entrances for pacing and quality (`Renderer.pacing` field R/renderer.dart:696, `FramePacing.policy`, `AdaptiveQuality`), and `LodGroup.select(policy:)` (`lod_group.dart:251`) | Documented order is fine; list the application entrance beside the plugin one in API.md |
| N-8 | `testing-a-game.md:119` vs :136; :126 overstates `base` growth | Reword |
| N-9 | Leftover "Breaking in 1.0.0-rc.1" notes (R/renderer_steps.dart:381,423,468,506); `render_node.dart:303` ("a frame with no camera") against `renderer.dart:5572-5574`; `frame_graph_compile.dart:610` order comment | Remove or correct |
| N-10 | `FullscreenEffect.overlay/.present` keep the raw `uniforms` map beside the typed `parameters` (R/fullscreen_effect.dart:56,189,196) | Document `parameters` as the way and `uniforms` as the escape |
| N-11 | `release(GraphicsDevice)` in `cluster_draws.dart:276` and `identity_indices.dart:52` slips the teardown-verb rule, which matches only a parameterless `release()` (`tool/structure/naming.dart:318-341`) | Widen the rule, or rename if public |

## 8. What is good

- **The lifecycle is now honest.** Every registration returns at once. Late loads are `pending`, a late arrival after disable is cancelled, `ready` has a defined failure, and `installAll` holds a broken plugin off without taking the rest down.
- **A throwing node no longer costs the frame.** `NodeFailure` names the plugin, the node stays out until it is placed again, and a trapped Wasm node goes the same way.
- **The Wasm render ABI is small and sound.** It runs in an instance of its own outside save and digest, has scalar imports and declared resources, f32 only where the declaration allows it, and a sample with tests.
- **The build closes its loops.** Plugin shader needs are refused by package, backend compilers come from dependencies, and the view loads the plugin bundle.
- **Templates and the badge are real.** Ten kinds compile in CI, render checks gate the badge, and check names follow one rule.
- **4.3U's fakes extend their seams, and a rule holds them.** The simulation core stays `final` and is tested for real.
