# Audit 48: the extension API after 4.4F–I, 5K and 5L (4.7c)

Read-only audit, 2026-10-25, tree `R3` at `16c1a28ef` in `flutter3d.worktrees/rc3`,
against the tag `v1.0.0-rc.2`. Scope: `flutter3d_plugin_api`, `flutter3d_plugin_runtime`,
`flutter3d_build` (manifest, doctor, plugin.report), `flutter3d_conformance` (plugin
checks), `flutter3d_sim` (loop systems), `flutter3d_core` (render nodes, renderer steps,
the device-loss path, compute), `flutter3d_app` (view plugin options, recovery),
`flutter3d_editor_core`, `flutter3d_editor_widgets`, `flutter3d_mcp` (editor),
`flutter3d_shaders` (kernel language 3), `flutter3d_testing`. Method: the `api/*.api`
snapshot diff of each package, every removed line paired with what replaced it, and the
`lib/` diff of the files behind each new shape. These are not re-raised, because they are
already decided: PickResult stays mesh-only, with a separate result for contributors; the
clip block (`ClipInfoBlock`) is being folded into FragInfo.

## Blockers

| # | Where | What | Fix |
|---|---|---|---|
| B1 | `flutter3d_conformance/lib/plugins.dart:113` | `pluginCheckNames` gains `plugin.lifecycle`, and the `conformant@1.0` badge now asks for it. No table entry, no **Breaking:** line. | Entry `conformance-pluginCheckNames` (kind none) and a Breaking line. |
| B2 | `flutter3d_build/lib/src/cli_contract.dart:114-115` | `cliCommands` gains `pipeline` and `render` in the middle of the list, so `decode-worker`, `doctor` and `help` move. No entry, no Breaking line. | Entry `build-cliCommands` and a Breaking line, or append the two before `help`. |
| B3 | `flutter3d_core/lib/src/formats/lighting_model.dart:639-644` | `LightingModel.values` gains six models. No entry, no Breaking line. Outside 4.7c's packages, found in the core diff. | Entry `core-LightingModel-values` and a Breaking line. |
| B4 | `flutter3d_sim/lib/src/sim_formats.dart:29` | `simFormats` gains `ruleFormat`. No entry, no Breaking line. Outside 4.7c's packages. | Entry `sim-simFormats` and a Breaking line. |
| B5 | `flutter3d_editor_core/lib/src/editor_events.dart:12, :73` | `EditorEventFault` and `EditorEvents.onFault` are a second fault type beside `PluginFaulted`. An editor plugin's failure never reaches the bus or `plugin.lifecycle`. | Remove `EditorEventFault`. `EditorEvents with PluginFaultSource`, reporting `PluginFaulted(kind: PluginFaultKind.listener, subject: event.name, quarantined: false)`. Add `PluginFaultKind.listener`. |
| B6 | `flutter3d_plugin_api/lib/editor.dart:816, :819` | `EditorEvent.path` is required and non-null on the open root, so a 1.x event about the project or the editor cannot be expressed. | `final String? path` on the root; each document event narrows it with `String get path => super.path!`; `toJson` drops a null path. |

## Non-additions against rc.2 that already have an entry and a Breaking line

- `PluginManifest.reservedKeys` is empty: entry `plugin_api-PluginManifest-reservedKeys`, plus a plugin_api Breaking line.
- `editorMcpSchemaVersion` is `'1.4.0'`: entry `mcp-editorMcpSchemaVersion-1.4`, plus an mcp Breaking line.
- `kernelLanguageVersion` is 3, and `KernelBindingKind.values` gains `uniform`: two entries, plus a shaders Breaking line.
- `materialLanguageVersion` is 5: entry, plus a core Breaking line.
- `EngineLoop.frame` quarantines a throwing frame-phase system, and `EngineLoop.time` is a getter and setter: two entries, plus sim Breaking lines.

## Additive, checked, and shaped to grow

- **The manifest (4.4F).** `optionalDependsOn`, `conflicts`, `requires`
  (`PluginRequirement`, open through `feature`, `limit` and `parse`), `permissionReasons`
  and `nativeApis` are optional constructor fields with defaults. `PluginStatus.refusedBy`
  is an open String, and `PluginDevice` is a final class with optional fields.
  `reservedKeys` being empty at 1.0 is safe: a 1.x key arrives with a higher
  `PluginApiVersion` minor, and `refusalOn` already refuses a plugin that asks for a newer
  minor. Integration has to keep `PluginApiVersion.current` at 1.0 for 1.0.0 and bump the
  minor with the first 1.x key.
- **The life cycle (4.4G).** `RenderNode.restored(RestoredContext)` has an empty default
  body and takes a final context object. Every placed node is a `RenderNode`, so leaving
  `FrameGraphNode` out is no gap. `_SteppedNode` is built per frame, so `restored` reaches
  the original node. `_WhenNode` forwards it. `PluginFaulted` and the open
  `PluginFaultKind` are fine. `PluginFaultSource` is a base mixin.
  `SystemSettings.runIf` and `inSet` are fields with defaults, so `addSystem` does not
  change. `configureSet` takes its own `SystemSetSettings` and has a refusing default for
  registries outside the engine. `RunCondition` takes `LoopContext`. `TestLoop`,
  `TestSystem` and `TestSystemSet` grow with them.
- **Editor events (4.4H).** There is one `listen(EditorEvent)` plus convenience `on*`
  members with bodies, so a new event is a new class and a new member arrives with a
  body. Every event is a final class, so a member added later (a veto or a contribution on
  `EditorDocumentSaving`) is additive. Apart from B5 and B6 the shape holds.
- **Option B (4.4I).** `Flutter3dEngine.runtimeShaders` is an addition. The explicit
  parameter still wins.
- **Loading plugins into a stock editor (5K).** `ProjectPluginLoader`, `ProjectPlugins`
  (open lists `notes` and `uncompiled`), `MarkedPlugin`, `wasmAbiHash`,
  `withWasmAbiHash` and `wasmAbiHashSection` are all additions.
- **Kernel language 3 (5L).** `KernelInputs.uniforms`, `KernelUniformBlock`,
  `KernelUniformMember`, `ComputeKernel.inexactOperations` and the engine kernels are
  additions on final classes.
- **Reachability.** `flutter3d` and `flutter3d_game` re-export every new plugin_api name
  that a game author touches.

## Should be fixed in 4.7Z, not blockers (all additive)

1. **No host hands a `PluginDevice`, so `requires` and `nativeApis` are never enforced
   outside `PluginManager` tests.** `EngineLoop` builds its `PluginManager` without
   `device:` (`flutter3d_sim/lib/src/loop/engine_loop.dart:179-194`) and has no parameter
   for one. `Flutter3dView` opens the device before it builds the loop
   (`flutter3d_app/lib/src/view/flutter3d_view.dart:747`, `:802-811`), so the fix is
   additive. Add `EngineLoop(pluginDevice:)`, forwarded to the manager. The view builds
   it from the open device: `DeviceFeature.name` for each feature, `DeviceLimits.toMap()`,
   and the native API where the backend reports one. Test: a plugin that requires
   `compute` is switched off under a bare view on a device without compute, with
   `refusedBy` `requires`. The 4.4F acceptance currently holds only at the manager level.
2. **Plugins can add things through `RendererSteps` other than nodes, and none of them
   is told about a restore or quarantined:** `addContributor` (`PassContributor`),
   `addWorkload`, `addFieldUpload`, and skinning hooks. `PassContributor` and
   `SkinningHook` are `abstract base`, so a `restored(RestoredContext)` with an empty
   default body can come in a minor. CONTRACTS should say now that only nodes are
   restored in 1.0.
3. **`EditorSelectedPiece.index` is a required `int`** (`editor.dart:843`, `:849`). A
   selection that is not an index into one of the document's lists (a brush face, a
   terrain region, a child of a prefab) would have to invent one. It is not listed as a
   blocker because `kind` is open and `id` is optional, but if integration agrees with
   B6, make `index` nullable at the same time.
4. **`EditorDocumentSaving` listeners are `void` and run synchronously.** The doc should
   say a returned Future is not awaited, so that a later `waitFor(Future)` or `veto` on
   the event can come in as a member without changing what a listener means.
5. **`KernelUniformBlock.pack(Map<String, Float32List>)` packs integer members from
   floats,** which is exact only up to 2^24. A typed `packValues` can come later; the doc
   should state the limit now.

## Hardware not exercised

None is needed for a read-only audit. This audit ran no tests.

## Resolved at integration (4.7Z, 2026-10-25)

- B1–B4: entries `conformance-pluginCheckNames`, `build-cliCommands`,
  `core-LightingModel-values` and `sim-simFormats` in the rc.2→rc.3 table, with one
  Breaking line each (rows fix-4.7c and fix-4.7d wrote the lines; integration kept one
  of each).
- B5, B6: row fix-4.7c. The loop also hears fault sources among its registries'
  companions, so the editor's events reach the bus.
- Item 2 above: CONTRACTS now says only render nodes are told of a restore in 1.0.
- Still open, not blockers: item 1 (`EngineLoop(pluginDevice:)` and the view handing
  one), item 3 (`EditorSelectedPiece.index` nullable), item 4 (the saving listener's
  doc) and item 5 (the 2^24 limit in `KernelUniformBlock.pack`'s doc).
