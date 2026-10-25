# 49: the feature candidates and the formats' new fields, against 1.0.0-rc.2

Audit 4.7d, read-only, of R3 at `16c1a28ef` (worktree rc3) against `v1.0.0-rc.2` (`50b3e6a89`). The scope is 4.6A–I and 4.8A–I as landed, plus every format that gained an optional field without a version move.

**Method.** The committed snapshots `packages/<p>/api/<p>.api`, last regenerated at `4220af1e9`, with no `lib/` change after it, were compared line by line with `tool/api/baseline/v1.0.0-rc.2/<p>.api`. Every removed line was paired with its new form. Every new public type in the scope packages was read in the snapshot, and its source where the shape was in doubt. Each format reader whose version did not move was checked for three things: a version key, unknown keys kept and written back, and a fixture. `api_against_pub.sh`, the structure rules and the tests were not run (the row's rules forbid it).

**Two decisions were taken as given.** `PickResult` stays mesh-only, with a separate contributor result (another row). The clip block is being folded into `FragInfo`.

## Verdict

There are 7 blockers. Two are non-additions with no migration entry and no **Breaking:** line: B1 and B2. Five are new shapes that would freeze badly: B3 to B7. Everything else in scope is additive and shaped to grow.

## Blockers

| # | Where | What | Fix |
|---|---|---|---|
| B1 | `flutter3d_core/lib/src/formats/lighting_model.dart:627` | `LightingModel.values` gains `subsurface`, `cloth`, `hair`, `terrainLayers`, `grass` (4.5) and `shadowCatcher` (4.6G/A7). There is no entry and no Breaking line, unlike `PhotoAlpha`, `TextureFamily`, `ShaderStageNeed` and `KernelBindingKind`. The snapshot elides the value (`= …`, over 160 characters), so the structure rule cannot see the growth. | Entry `core-LightingModel-values` (kind none) and a Breaking line under core's rc.3 heading. |
| B2 | `flutter3d_build/lib/src/cli_contract.dart:104-118` | `cliCommands` gains `pipeline` and `render` in the middle of the list (114-115): `decode-worker`, `doctor` and `help` each move two places. There is no entry and no Breaking line; rc.1 and rc.2 each wrote one for this. The value is elided, so the rule misses it. | Entry `build-cliCommands` (kind none) and a Breaking line. |
| B3 | `flutter3d_core/lib/src/engine/assets/cell_streamer.dart:77-78,121,126` | `onEnter` and `onLeave` are `void Function(K cell, V value)?`: slot callbacks with positional arguments and no context. `onLeave` fires both for walking away and for `dispose()`, and the game cannot tell which, so it snapshots a cell at teardown as if it had been left. A reason, the viewer and the step cannot be added later. | One context each: `CellChange<K, V>{cell, value, viewer, distance, reason}`, with `CellChangeReason` as an open set (`entered`, `outOfRange`, `disposed`). The class is new in rc.3, so no migration is needed. |
| B4 | `flutter3d_mcp/lib/src/editor/editor_session.dart:36`; `flutter3d_build/lib/src/manifest.dart:697-711` | `ImportSettingsLookup = Map<String, Object?> Function(String path, String plugin)`: a host-implemented hook with positional strings. Platform- or family-dependent settings (ASTC lands in the same release) would need a second typedef. | `typedef ImportSettingsLookup = Map<String, Object?> Function(ImportSettingsQuery query)` with `ImportSettingsQuery{path, plugin}` and room for more. `manifestImportSettings` returns the typedef. New in rc.3. |
| B5 | `flutter3d_sim/lib/src/level/level_cells.dart:333-431` | `<level>.cells.json` (`LevelCellManifest`) has no version, drops unknown keys at the top and in `grid`, uses the id `flutter3d.levelCells` outside the `f3d.` namespace, has no `FormatSpec`, is not in `simFormats` and has no fixture. | A FormatDocument with `FormatSpec(id: 'f3d.levelCells', version: 1, suffixes: ['.cells.json'])`, unknown keys kept (top and `grid`), registered in `simFormats`, plus a v1 fixture with extra keys and a byte round-trip test. |
| B6 | `flutter3d_game_ui/lib/src/l10n/game_strings.dart:45-79` | The level's `strings` table `{lang: {key: words}}` throws on any entry that is not an object of strings. A 1.1 that adds a `fallback`, a format number or plural rows makes a 1.0 game refuse the level. `strings` is a top-level key of f3d.level that the format never declared. | Keep non-object entries and non-string rows instead of throwing, with `GameStrings.unknown` written back and plurals falling back. Declare `strings` as an optional f3d.level field owned by game_ui (level reference and CONTRACTS). |
| B7 | `flutter3d_core/lib/src/engine/animation/graph/animation_graph_json.dart:129-172` | `animationGoals` in glTF extras: `decodeGoals` reads only `springs`, and `keepGoals` replaces the graph's object. A later goal kind kept there is lost on a 1.0 save. | Merge in `keepGoals`: keep the graph's other keys and the graphs not passed. Test with `animationGoals.walk.looks`. |

## Checked and additive (no action)

The removed snapshot lines in scope are all optional members added to an existing signature or constructor: `AdaptiveQuality.recordFrame(thermalPressure:, passes:)`, `QualityContext(thermalPressure, passes, stepsShed)`, `ReflectionProbeNode(box:)`, `ParticleEffect(subEmitters:)`, `PickResult(instance:)`, `ObjectIdFrame(instances:)`, `DebugDraw.buildForScene(highlightedInstances:)`, `RenderSettings(highlightedInstances:, specularAntiAliasing:, clipping:)`, `BloomSettings`, `OrthographicProjection(width, fit, pixelsPerUnit, zoom, offsetX/Y)` plus named constructors, `CameraViewSettings(pipeline, tags, eye)`, `RendererSteps.settingsFor(facts:)`, `equirectToCubeFaces(bilinear:)`, `uploadRgba8(colorSpace:)`, `PipelineStall(materialName, node)`, `NavMesh.bake/bakeLevel/bakeLevelFor(offMeshLinks:, triangles:)`, `NavMeshLink(kind, cost)`, `SpokenEvents(captions, speak)`, `AssetBuildReport(sizes:)`, `EditorSession`/`serveEditorMcp(importSettings:)`.

These already have their entries and Breaking lines: `specularAntiAliasing` on by default (A6), `PhotoAlpha.glow`, `PipelineNode.keys` + `when`, `TextureFamily.astc`, `materialLanguageVersion` 5, `editorMcpSchemaVersion` 1.4.0, `ShaderStageNeed`/`KernelBindingKind`/`kernelLanguageVersion`.

New sets are open (a class with constants, `values`, `byName`): `OrthographicFit`, `BackdropFit`, `AreaLightShape`, `SubEmitterTrigger`, `ThermalState`, `PlayerHand`, `DroppedHand`, `ContactCueKind`, `ValueFault`, `AssetLoadState`, `TerrainTool`, `ViewAngle`, `ViewportLayout`.

Hooks take one context: `GamepadPlatform.rumble(PadRumbleContext)` has a default body answering false, so a 1.0 backend compiles. `QualityPolicy.choose(QualityContext)` takes its new readings on the context. The sub-classes `SpringBoneGoal` and `LookAtGoal` sit under `abstract final class AnimationGoal`, which is not sealed, so no switch over it is exhaustive.

Formats:

- **`f3d.pipeline`**: `when` and `offWhen` are optional fields of v2. An rc.2 reader keeps both as unknown and writes them back. A condition key unknown to 1.0 makes the condition not hold, is kept, and is tested (`pipeline_conditions_test.dart`).
- **`f3dmat 5`**: every v4 source reads as before; v5 fixtures were added.
- **f3d.level**: off-mesh links are `nav_link` entities through the existing entity mechanism, with tolerant validation.
- **glTF**: `ModelDocument.lines` is a defaulted getter, and `F3dWriter` names dropped lines in its warning.
- **`flutter3d_assets.yaml`**: `astc` and the `<plugin>.<option>` keys.

## Notes, not blockers

1. **`EnvironmentSource.load(Future<EnvironmentCube> Function(GraphicsDevice device))`** (`flutter3d_app`) passes a bare device rather than a context. It mirrors rc.2's frozen `Model3D.load` (same shape), so it stays consistent. If integration wants loaders to take a context, both move together in 1.1 beside the old ones.
2. **`.f3dfx` cannot hold sub-emitters.** `effect_document.dart` has no `subEmitters` key, so a firework written as data has no trail or burst, and the doc's claim that "an effect is the `ParticleEffect` a game would have written in Dart" no longer holds. It is addable later as an optional key (1.0 keeps unknown keys), but the shipped demos must build it in Dart. Suggested ROADMAP 1.1 line: "`.f3dfx` `subEmitters`".
3. **`ValueTracer.readFloats` is synchronous**, so a trace works on the software backend only, as documented. An async readback for GPU backends would be a new optional member.
4. **`checkPipeline(document, profile, {tier, tags, eye})`** takes the facts as separate parameters while its result carries `PipelineFacts`. A `PipelineFacts? facts` parameter would grow with the facts. Additive either way.
5. **`DeviceReadings.instance`** is a static settable global. It is acceptable as the platform seam, but CONTRACTS should say that it is one per process and that tests set it.
6. **`AssetSize.kinds`** is a const list of four fixed kinds with fields to match. A fifth kind (audio, shaders) grows the list and needs an entry like B1's. The `byKind` map is the open form readers should use.
7. **The `f3d.pipeline` v2 fixture** (`test/fixtures/v2/standard.pipeline.json`) holds no `when` or `offWhen`. A v2 fixture with both would put the new fields under the shared fixture round-trip, not only under the unit test.
8. **Outside 4.7d's scope, for 4.7a/c:** `simFormats` grew with 5F's `ruleFormat` and has no entry. `BothSidesShade` in `flutter3d_cpu` is a six-positional-argument typedef from 4.5.

## Hardware

None. This is a read-only API and format audit.

## Resolved at integration (4.7Z, 2026-10-25)

- B1, B2: entries `core-LightingModel-values` and `build-cliCommands` in the rc.2→rc.3 table, with one Breaking line each; `sim-simFormats` covers both the rule format and the cell manifest.
- B3 to B7: row fix-4.7d. CONTRACTS now declares `f3d.levelCells` and the level's `strings` key; the site's data-formats table gained the `f3d.levelCells` row from the generator.
- Note 2: the ROADMAP's 1.1 list names sub-emitters in an `.f3dfx` effect.
- Still open, not blockers: notes 1, 3, 4, 5, 6 and 7, and `BothSidesShade`'s shape.
