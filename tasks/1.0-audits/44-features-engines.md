# 44. Features against other engines (4.3Z, 2026-10-19)

A read-only audit of what flutter3d has and lacks, in four areas: rendering,
the game layer, the tools, and the platforms with XR. It is measured against
Godot 4.x, Bevy (0.16 and later), jMonkeyEngine 3.7, Panda3D 1.10 and
Unreal Engine 5, at the tree of branch 4.3Z (`143a77cba`), before
1.0.0-rc.2. Audits 41–43 measured the shape of three surfaces; this one
measures what is behind them. Its question for each gap is the one the
freeze asks: can it arrive in a 1.x minor as an addition, or does the 1.0
contract need a seam for it now?

The evidence is the committed snapshots (`packages/<pkg>/api/<pkg>.api`,
cited `<pkg>.api:N` without the `flutter3d_` prefix), the sources, the
plans and the earlier audits: 14 (the inventory of 2026-10-09), 15 (what
applications ask for; its demand levels are kept, **Б** baseline, **Ч**
frequent, **П** advanced) and 12 (the engines' patterns). The engine links
for the gaps were searched for this audit; the links for what flutter3d
already has are the engines' standard pages, given so a reader can compare,
and were not all reopened. No code was changed and no suite was run.

Severity, as in 41–43:
- **SEAM**: a shape 1.0 would freeze without room for the feature, so it is
  decided before rc.2.
- **GAP**: missing, additive under the 1.0 contract; a candidate for rc.3 or
  a 1.x minor, with a priority.
- **NOTE**: a stale line, a doc, or a decision worth one sentence.

Priorities for a GAP: **P1** rc.3 (cheap, asked for, or needed by an rc.3
row), **P2** rc.3 if the step has room, else 1.1, **P3** a 1.x minor.

## Verdict

**flutter3d has every baseline feature of the five engines and most of the
frequent ones; no gap found here needs a break to add.** It is level with
Godot 4 in rendering and ahead of jMonkeyEngine and Panda3D. At the game
layer it is ahead of Bevy, jMonkeyEngine and Panda3D and close to Godot:
navigation with crowds, behaviour trees with utility scoring, rollback,
saves with migrations, widgets on 3D surfaces and accessibility are all
there. In the tools it has three things none of the five has in one place:
deterministic replay with time travel and replay under new code, a frame
debugger over the VM service, and about 240 versioned MCP tools (Unreal's
MCP is experimental in 5.8). On platforms and XR it has the contract and
the web; native drawing on Windows DX12 and Linux, the headsets and the
phones' measurements are rc.3 rows already.

The gaps are of three kinds:

- **Advanced rendering at scale:** dynamic GI, HLOD, an FFT ocean,
  volumetric clouds, GPU particles with sub-emitters and scene collision,
  terrain clipmaps and editing. All are new nodes, settings or steps on
  open hooks. They are P3 except the cheap ends (box-projected probes,
  sub-emitters, depth collision).
- **The game layer between the kits and the network:** authored off-mesh
  links and carved obstacles, entity replication with RPCs and interest
  management, content localization, gameplay captions and HUD widgets that
  follow an actor. Each is an addition on a concrete class or an open set.
- **The editor and the profilers:** no split viewport, no terrain or
  foliage painting in the level editor, no shader node graph, no asset
  identity beyond the path, thin GPU, memory and network profiling, and a
  build manifest that gives an importer plugin no options.

**No gap needs a break to add, and the seams it needs are settled in
rc.2.** Every candidate below was checked against the type it would touch:
the sets it grows are open classes, the hooks it extends take contexts or
are concrete, the formats keep unknown keys. Eight shapes were found that a
minor could only work around with a second member beside a frozen one;
they are fixed in rc.2 (§5), and one CONTRACTS sentence on throwing loop
systems is recommended beside them.

## 1. Rendering

| Feature | flutter3d | Evidence | Engines | Demand | Gap, size, priority |
|---|---|---|---|---|---|
| Baked lightmaps | has for level brushes; partial for glTF meshes (no UV2 unwrap or baker of its own) | `RenderMaterial.lightmap` core.api:4429, `PipelineGeometry.lightmapped` :4071; `Lightmap` sim.api:1855; the `lightmap` CLI command | Godot `LightmapGI` ([docs](https://docs.godotengine.org/en/stable/tutorials/3d/global_illumination/introduction_to_global_illumination.html)); UE5 Lightmass; jME and Panda3D through outside bakers | Ч (15:25) | UV2 unwrap and a mesh baker, M, P3 |
| Light probes, irradiance volume | has, updated on the GPU | `IrradianceField` core.api:2408 | Godot, Bevy, UE5 | Ч | — |
| Dynamic GI (SDFGI, VoxelGI, Lumen) | lacks | inventory 14:45 | Godot; UE5 Lumen ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/lumen-global-illumination-and-reflections-in-unreal-engine)); Bevy Solari, experimental ([0.17](https://bevy.org/news/bevy-0-17/)) | П (15:26) | L+, P3: a `RenderNode` writing the existing `indirect` material input (core.api:6272); needs compute on Impeller first |
| SSGI | has, as SSIL | `AmbientOcclusionMethod.ssil` core.api:153 | Godot, UE5 | П | — |
| Reflection probes | has, spherical only: no box projection, no blend volumes | `ReflectionProbeNode` core.api:4336 | Godot box projection, jME `LightProbe`, UE5 | Ч | box projection and blending, S–M, **P1** (configurators and interiors) |
| SSR, planar reflections | has; SSR polish is wave 4.5's 5I | `ReflectionSettings` core.api:4354, `PlanarReflectorNode` :4162 | Godot, UE5, Bevy, jME | Ч | — |
| Distance and height fog | has; linear mode and sky blend in 5I | `FogSettings` core.api:1750 | all five | Б | — |
| Volumetric fog, light shafts | has, global only | `VolumetricFogSettings` core.api:5959, `LightShaftSettings` :2581 | Godot `FogVolume` ([docs](https://docs.godotengine.org/en/stable/tutorials/3d/volumetric_fog.html)), Bevy, UE5 | П | local fog volumes, M, P2 |
| Decals | has | `DecalNode` core.api:1173 | Godot, Bevy ([0.16](https://bevy.org/news/bevy-0-16/)), UE5 | Ч | — |
| Mesh LOD, cross-fade, generated LODs, impostors | has | `LodGroup` core.api:2713, `LodPolicy.select(LodContext)` :2738, `--lods`, `ImpostorNode` :2354 | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html)), UE5 | Ч | — |
| HLOD | lacks | inventory 14:68 | UE5 ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/world-partition---hierarchical-level-of-detail-in-unreal-engine)); Godot visibility ranges | Ч (15:43) | M, P3 (with the streaming scheduler of ROADMAP 1.4) |
| GPU instancing | has | `InstancedMeshNode` core.api:2372 | all five | Б | — |
| Indirect and multi-draw | in the HAL with refusing defaults; not verified that the renderer uses them | hardware.api:927-937 | Bevy (0.16), UE5 | Ч | measure first, S, **P1**; GPU-driven culling L, P3 |
| Terrain | partial: `Heightfield`, `HeightfieldTiles` (sim.api:1368-1400); no clipmaps, no run-time editing; layers and grass are 5C/5D | — | jME TerraMonkey ([docs](https://wiki.jmonkeyengine.org/docs/3.3/core/terrain/terrain.html)), Panda3D `ShaderTerrainMesh` ([docs](https://docs.panda3d.org/1.10/cpp/reference/panda3d.core.ShaderTerrainMesh)), UE5 Landscape | Ч (15:183) | run-time editing M, P2; clipmaps L, P3 |
| Water | partial: shallow-water simulation, optics, caustics; no FFT ocean, no foam | `LiquidView` effects.api:201, `WaterBody` elements.api:386 | UE5 Water, jME `WaterFilter` | П (15:41) | L, P3 |
| CPU particles | has, with plane collision and a versioned effect document | particles.api:176-390 | all five | Б | — |
| GPU particles, sub-emitters, scene collision | partial: `ParticleCloudWorkload` compute (particles.api:194); trails are 5D | — | Godot collision ([docs](https://docs.godotengine.org/en/stable/tutorials/3d/particles/collision.html)), Bevy Hanabi (outside), UE5 Niagara | Ч (15:39) | sub-emitters S–M, **P1**; depth-buffer collision M, P2; the GPU path L, P3 (after kernel language 3). `floatsPerInstance = 8` (particles.api:369) fixes `writeInstances`' layout, so richer data is a new method, not a change |
| Bloom, tonemapping, LUT, exposure, DoF, motion blur, AO, AA | has; polish in 5I | core.api:664, 5732, 1215, 3615, 153, 1433; post.api:28-58 | all five | Б/Ч | an FSR1-class spatial upscaler, M, P3 |
| Shadows: cascades, PCF, PCSS, EVSM, contact | has | `ShadowSettings` core.api:5150, `ShadowTechnique` :5196 | all five | Б/Ч | per-light settings are 4.4C; the hooks' context is rc.2's (§5.1) |
| Occlusion culling | has: software and Hi-Z, off by default | core.api:3719-3747 | Bevy, Godot, UE5 | Ч | the query object is rc.2's (§5.2) |
| Area lights | has, rectangles by LTC; no shadow, no widget, no disc or tube | `LightType.area` foundation.api:316; `renderer_light_list.dart:148` | UE5, Bevy | Ч (15:18) | shadow and widget are 4.4C; disc and tube M, P2 |
| Sky and atmosphere | has; no volumetric clouds | core.api:5300, 4012, 602 | Bevy, Godot, UE5 | Ч | clouds L, P3 |
| Order-independent transparency | has, weighted blended | `TransparencyMode` core.api:5753 | UE5 (experimental), Bevy | П | — |

Why every row is additive: the only enums in core's snapshot are the glTF
types and `ShadowCasterFaces` (core.api:2203-2259, 5068), and there are no
sealed types; rendering kinds are open classes; settings are final classes
with `copyWith`; new HAL members ship with refusing defaults, and mesh
shaders, ray query, bindless and async compute are reserved
(hardware.api:415-476).

## 2. The game layer

| Feature | flutter3d | Evidence | Engines | Demand | Gap, size, priority |
|---|---|---|---|---|---|
| Navmesh bake and rebake, A* with area costs, flow fields | has | `NavMesh.bake/bakeLevel/rebake/route` sim.api:2158-2214, `NavGrid` :2114, `FlowField` :1120; voxel bake voxel.api:57 | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/navigation/navigation_using_navigationmeshes.html)), UE5 ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/basic-navigation-in-unreal-engine)), Panda3D PandAI; Bevy and jME outside only | Б (15:67) | — |
| Crowds and avoidance | has, RVO-style | `Avoidance` sim.api:240-252 | Godot agents, UE5 Detour and Mass | Ч | — |
| Off-mesh links | partial: jump links found by the bake only | `NavMeshLink` sim.api:2192; `bake(jumps:)` :2187 | Godot `NavigationLink3D` ([docs](https://docs.godotengine.org/en/stable/tutorials/navigation/navigation_using_navigationlinks.html)), UE5 `NavLinkProxy` | Ч | authored links (ladders, doors, teleports), S–M, **P1** |
| Dynamic obstacles | partial: a region is rebaked | `rebake` sim.api:2161 | Godot obstacles ([docs](https://docs.godotengine.org/en/stable/tutorials/navigation/navigation_using_navigationobstacles.html)), UE5 | Ч | carving and avoidance obstacles, M, P2 |
| Behaviour trees, utility AI | has | `BehaviorTree.read` sim.api:345, `BehaviorKinds` :301; `TreeBrain` game_shooter.api:581 | UE5 ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/behavior-trees-in-unreal-engine)); the others have none in the core | Ч (14:147) | — |
| Perception, steering | partial: sight and hearing; seek and turn | `ActorSystem.canSee/hear/steer*` sim.api:183-214, `Brain.onNoise` :407 | UE5 AI Perception, Panda3D PandAI | Ч (15:102) | memory and teams in perception M, P2; flocking, arrive, pursue S, P2 |
| Rollback and prediction | has | `RollbackSession` net.api:182, `PredictingClient` flame_multiplayer.api:67 | UE5 Network Prediction (experimental); Bevy outside (ggrs, lightyear) | Ч | the held input is rc.2's (§5.3) |
| Replication, RPCs, interest management | partial: whole-state snapshots, tagged channels, an observer filter | `AuthorityServer` flame_multiplayer.api:7, `PeerRoom.channel` net.api:132, `ObserverFilter` :65 | Godot `MultiplayerSynchronizer` ([docs](https://docs.godotengine.org/en/stable/classes/class_multiplayersynchronizer.html)) and RPCs, UE5 replication and Iris, Panda3D distributed objects | Ч (15:84) | per-entity replication L, P3; RPC M, P3; `encodeFor:` interest M, P3; the wire negotiates minors (net.api:276-291) |
| Lobby, matchmaking, relay | has | `findParty`/`joinParty` net.api:303-309, the relay, WebRTC | UE5 Online Services | Ч | — |
| Saves: slots, versions, migrations, cloud | has | `SaveSchema`/`SaveMigration`/`SaveRecord` sim.api:2657-2700; game.api:276-320, 905-950 | Godot, UE5 | Б | — |
| Widgets on 3D surfaces | has, interactive | `WidgetSurfacePipeline.dispatchAtUv` app.api:770-794 | Godot viewports, UE5 Widget Component | Ч | — |
| HUD widgets following an actor | partial: screen-space bars only | `HealthBar` game_shooter.api:14 | UE5 Widget Component (screen space) | Ч | a widget anchored to a node with occlusion and clamping, S, **P1** |
| Localization of content | partial: the engine's own strings in two languages | game_ui.api:237; `SubtitleCue.text` sim.api:3005 | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/i18n/internationalizing_games.html)), UE5 | Ч (14:200) | string tables keyed in levels and cues, read through Flutter's locale, M, **P1** (TextNode lands in rc.3) |
| Text in 3D, right to left | lacks; `TextNode` is 5B | — | Godot `Label3D` ([docs](https://docs.godotengine.org/en/stable/classes/class_label3d.html)) | Ч | in 5B; its acceptance should name bidi |
| Accessibility | has | `SceneSemantics` app.api:588-604, `Accommodations` game.api:7, `ColorVision` core.api:880, `FlashLimit`, `SpokenEvents` game_ui.api:9, 35 | UE5 screen readers, Bevy `bevy_a11y` | Ч (15:122) | — |
| Captions | partial: cutscenes only | camera.api:285, game_ui.api:203 | UE5 | Ч | gameplay captions from sound cues, S, **P1** |
| Input: rebinding, gamepad, touch | has | game.api:799-804, pad_input.api:15, game_ui.api:649-717 | all five | Б | — |
| Spatial audio, occlusion | has; no HRTF | `SpatialRenderer` audio_core.api:323, `SoundOcclusion` game.api:1022 | Godot, UE5, jME, Panda3D | Ч (15:69) | HRTF M, P3 |
| Scripting | Wasm plugins and data plugins | plugin_runtime.api:185-288 | GDScript, Blueprints, Python | Ч | hot reload of modules is 4.4D |
| Dialogue and quests | lacks | — | UE5; Godot outside (Dialogic) | low | L, P3, as an outside package |
| Animation: graph, state machine, blend spaces, IK, root motion | has, driven only by the game layer | core.api:178-518; game.api:129 | Godot `AnimationTree`, Bevy `AnimationGraph`, UE5 Anim Blueprints | Б | below the game layer is 4.4A |
| Retargeting | partial: offline only | model_core.api:1896-1918 | UE5 IK Rig ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/ik-rig-animation-retargeting-in-unreal-engine)), Godot at import | Ч (15:59) | at run time M, P2 |
| Character controller, vehicles | has | physics.api:43; `VehicleController` game_racing.api:388-568 | Godot, UE5, jME and Panda3D through Bullet | Б | — |
| Ragdoll | partial: on the native backend only | physics_native.api:825 | Godot, UE5 | Ч | on the Dart backend M, P3 |
| Joints | has; motors are 4.4B | physics.api:625-662 | all five | Ч | 4.4B: the motor setter has a default body |
| Soft bodies | partial: cloth only | physics.api:100-153 | Godot `SoftBody3D`, jME ([docs](https://wiki.jmonkeyengine.org/docs/3.4/physics/control/softbody.html)), Panda3D Bullet | П (15:65) | L, P3 |

## 3. Tools

| Feature | flutter3d | Evidence | Engines | Demand | Gap, size, priority |
|---|---|---|---|---|---|
| Scene editing, inspector, gizmos, undo, prefabs, play in the editor | has | `EditorGizmo.marksFor(GizmoContext)` editor_core.api:211, `InspectorSection` :458, `editor_history.dart`, prefabs :76-867, `flutter3d_editor_play` | Godot, UE5, jME SDK; Bevy outside (bevy-inspector-egui) | Б | — |
| Split viewports | lacks in the editor | — | Godot, UE5 | Ч (modeller review :248) | M, P2 |
| Terrain sculpt and paint in the editor | lacks; brushes exist in the modeller | `editor_menus.dart:124` (a menu hook) | jME terrain editor ([docs](https://wiki.jmonkeyengine.org/docs/3.3/sdk/terrain_editor.html)), UE5 Landscape ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/landscape-outdoor-terrain-in-unreal-engine)), Godot outside (Terrain3D) | Ч (15:183) | L, P2, after 5C/5D; foliage painting M, P3 |
| Animation timeline | partial: the modeller's and the editor's cutscene preview | `timeline_panel.dart`, `cutscene_preview.dart` | Godot, UE5 | Ч | M, P3 |
| Material or shader graph | partial: a texture graph in the modeller; no shader graph | model_core `texture_graph.dart:262-282` | Godot visual shaders ([docs](https://docs.godotengine.org/en/stable/tutorials/shaders/visual_shaders.html)), UE5 Material Editor, jME shader nodes | Ч (15:15) | L+, P3, on `.f3dmat` |
| Visual scripting | none, by choice | — | UE5 Blueprints; Godot removed its own ([note](https://godotengine.org/article/godot-4-will-discontinue-visual-scripting/)) | — | not planned |
| Import: glTF, OBJ, STL, KTX2 with UASTC and Zstd | has | `gltf_loader.dart`, `obj_loader.dart`, `stl_loader.dart`, `uastc_decoder.dart`, `ktx2/zstd.dart` | all five | Б | a Basis encoder S, P2 |
| FBX, USD | through outside tools: FBX2glTF or Blender; `.usda` read, binary through `usdcat` | `convert/external.dart:67-170`, `convert/usd_input.dart` | Godot ufbx, UE5 Interchange ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/importing-assets-using-interchange-in-unreal-engine)) | Ч (15:77) | a native FBX reader L+, P3 |
| Import options per file, reimport | partial: hash cache, glob rules with a closed key set | `flutter3d_build/lib/src/manifest.dart:456-466`; `ImportRequest` editor_core.api:444 | Godot `.import`, Bevy `.meta` ([assets](https://docs.rs/bevy/latest/bevy/asset/index.html)), UE5 | Ч | settled in rc.2 (§5.5); importers reading it, S, **P1** |
| Asset identity beyond the path | lacks | paths everywhere; GUIDs only read from Unity (`unity_yaml.dart:153-202`) | Godot `uid://`, UE5 | П | L, P3; the identity sentence is rc.2's (§5.6) |
| CPU profiling, trace | has, through Timeline spans | `FramePass.micros` core.api:1938 | Panda3D PStats ([docs](https://docs.panda3d.org/1.11/cpp/optimization/pstats/index)), Bevy, UE5 Insights ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-insights-in-unreal-engine)) | Ч (15:48) | Perfetto export stays 1.x (rc.1 plan) |
| GPU, memory and network profiling | partial: GPU time where timestamp queries exist; `render.memory`; `RollbackStats` | core.api:1945, net.api:212 | UE5, Godot, Panda3D | Ч | M each, P2 |
| Frame debugger | has, over the VM service | `render.capture/draw/passOutput/readPixel/scanNan/graph`; `FrameCapture` core.api:1781 | UE5 with RenderDoc, Godot partly | — | — |
| Physics debug draw | partial: no collider or contact overlay | `DebugDraw` core.api:1069-1100 | Godot, UE5, jME, Bevy outside | Ч | colliders and contacts, S, **P1** |
| Live world inspector | partial: `render.pick`, `state.snapshot`; no scene-tree extension | sim_mcp.mcp:123 | Godot remote tree, Bevy Remote Protocol ([docs](https://docs.rs/bevy_remote)), UE5 | Ч (15:86) | a VM extension and MCP tool for the scene tree and its properties, M, **P1** |
| Replay and time travel | has; unique beside UE5's Rewind Debugger | `timeline.scrubTo/branchHere/replayUnderNewCode` game.vm:21-65 | UE5 only | — | — |
| Hot reload | has for code, materials in debug, levels by patch | `hot_swap.dart`, `shader_watch.dart`, `level.apply/patch` | Godot, Bevy file watcher, UE5 | Ч (15:81) | the file-change loop is 4.4D |
| Export presets, size reports, signing | partial: `play.build` targets, signing for the editor only, no size breakdown | `build_assets.dart:32` | Godot export presets ([docs](https://docs.godotengine.org/en/stable/tutorials/export/exporting_projects.html)), Panda3D ([docs](https://docs.panda3d.org/1.10/python/distribution/index)), UE5 | — | size breakdown S, **P1** (P5 reads it); presets M, P3 |
| Agent tooling (MCP) | has, about 240 tools with versioned schemas | `packages/*/api/*.mcp` | UE5 5.8 experimental; Bevy outside (bevy_brp_mcp); Godot outside | — | audit 39's R9 and R11 open |

## 4. Platforms and XR

| Feature | flutter3d | Evidence | Engines | Demand | Gap, size, priority |
|---|---|---|---|---|---|
| Consoles | lacks; blocked by the runtime (no Flutter embedder, no Dart port), not by the API: the HAL admits an outside backend with its own shader section (HAL.md:6-7, 868-870), the core and the simulation are plain Dart | inventory 14:244 | Godot through W4 Games ([docs](https://docs.godotengine.org/en/4.5/tutorials/platform/consoles.html)); UE5 under NDA; Bevy, jME, Panda3D none | none recorded | L+, P3 |
| OpenXR, WebXR | contract (3X); implementations are 5X and 5G | `XrSession` app.api:964-979, 14 capabilities :818-837 | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/xr/index.html)), UE5 ([docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/developing-for-head-mounted-experiences-with-openxr-in-unreal-engine)); Bevy outside (bevy_oxr), Panda3D outside, jME's own deprecated | Ч (15:92) | in 4.5 |
| Phone AR (ARKit, ARCore), visionOS | lacks; the seam is 3X's | `xr_session.dart:2` | UE5 handheld AR; Godot visionOS flat only ([docs](https://docs.godotengine.org/en/4.5/tutorials/export/exporting_for_visionos.html)) | Б for AR (15:208) | L+ each, P3 (decided 2026-10-10: 1.x minors) |
| Passthrough, hands, foveation | partial: capabilities and 26 hand joints; `variableRateShading` reserved | app.api:828-834, sim.api:3342-3372, hardware.api:495 | Godot, UE5 | Ч | with 5X: blend mode S, foveation M, P2 |
| Multiview in the scene pass | partial: side by side and a copy | plan step 3.4 | Godot, UE5 | Ч | in 4.5 (5G/5X) |
| Web: WebGPU and WebGL2, Wasm | has | SUPPORT.md:38, 110-124 | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html)), Bevy | Б | — |
| Web threads | partial: the physics core only | `memory_web.dart`, `web_threads_test.dart` | Godot 4.3+ | — | M, P3 |
| Web size and streaming | partial: chunked streaming and paged splats only | inventory 14:170 | Godot, UE5 | Ч (15:80) | M, P3 |
| Life cycle, device loss | has | `flutter3d_view.dart:1096-1099`; `DeviceSettings.onDeviceLost/Restored` app.api:54-62; `DeviceLossReason` open | all five | Б | node hook is 4.4G |
| Thermal adaptation | partial: `AdaptiveQuality` reads frame time only; `QualityContext` has no thermal reading | core.api:104-114, 4249-4255 | UE5 with Android ADPF ([docs](https://developer.android.com/games/engines/unreal/unreal-adpf)); Godot none | Ч (15:246) | thermal headroom (ADPF, `ProcessInfo.thermalState`) into `QualityContext`, M, **P1** (the phone proofs are rc.3) |
| Battery | lacks beyond `PowerPreference.lowPower` | hardware.api:1088 | UE5 device profiles | — | low-power mode into the cadence, S, P2 |
| Texture compression | has: ASTC, ETC2, BC encode and read | flutter3d.api:718-790, hardware.api:1472-1494; `TextureFamily` has no ASTC (build.api:279) | Godot ([docs](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html)), UE5 | Б (15:82) | ASTC in `TextureFamily`, S, **P1** |
| Haptics | partial: phone and XR; gamepad rumble not public | game_kit.api:97-105, app.api:897-979 | UE5, Godot | Ч | S, P2 |
| Frame pacing, variable refresh | partial | `FramePacing`, `PacingPolicy` core.api:1927, 3820; `FrameCadence.refreshRate` sim.api:1146 | UE5 with Swappy | Ч | measured by R0.1; tuning follows the numbers |
| Memory | has budgets and reports; no texture streaming | `MemoryBudget` core.api:3159, `MemoryReport` :3200 | UE5 texture streaming | Ч (15:201) | M–L, P3 |
| Windows DX12, Linux GPU, embedded | partial: Impeller's Vulkan best effort on Windows, CPU on Linux | SUPPORT.md:36-37, 76-99 | Godot, Bevy, UE5 | Ч | 5W's wgpu drawing covers DX12 and Vulkan |
| tvOS | lacks | — | UE5 | — | P3 |

## 5. Seams settled in rc.2

Each shape below is a SEAM in the weak sense: a later minor could add a
second member beside it, but that leaves two ways to do one thing for the
life of 1.x, while the fix now is a sentence or a small shape. Decided
2026-10-19: all of them are fixed in rc.2 by the fix agents of the
engines' audits, and the rc.3 plan builds on them rather than repeating
them.

1. **`ShadowTechnique.kernelFor/prefilterFor/cascadesFor` take
   `ShadowSettings`** (core.api:5196), while the producer hooks take
   `ShadowProducerContext`. Per-light shadows and the area light's shadow
   (rc.3, 4.4C) need the light and the view. Fix: a growing context holding
   the settings. The same finding as audit 43 B1.
2. **`OcclusionTest.mayBeVisible(Aabb3)`** (core.api:3745) takes a bare
   box. The test is made per view by `OcclusionBuffer.prepare`
   (core.api:2284), so stereo is not blocked today, but nothing richer can
   reach it. Fix: a query object.
3. **`flame_multiplayer`'s step callbacks cannot tell a held input from a
   fresh one.** `AuthorityServer.applyAndStep`,
   `PartyTapeWatcher.applyAndStep` and `PredictingClient.predict` take bare
   maps (flame_multiplayer.api:16, 53, 75), and `stepOnce` re-feeds a
   player's last frame when nothing arrived (`party.dart:392-404`), with no
   step number. The allowlist reason (`repository.dart:2659`, "a codec")
   covers the map's shape, not the missing facts. Fix: a step context with
   the step and each player's input status.
4. **`CloudSaveStore.fetch(String slot)`** (game.api:309) beside
   `put(CloudPutRequest)`. Fix: a request object, as `put` has.
5. **The build manifest's rule keys are a closed set**
   (`flutter3d_build/lib/src/manifest.dart:456-466`), so an importer plugin
   gets no per-glob options. Fix: `<pluginId>.<option>` keys, as the
   top-level `shaders:` already accepts plugin names under their id
   (`manifest.dart:308, 331`), and an `options` map on `ImportRequest`
   (editor_core.api:444) and the build's decode context.
6. **Paths are asset identity everywhere**, and nothing says so. Fix: a
   CONTRACTS sentence that a path is the identity in 1.x and a stable id
   may be added beside it, so a GUID database stays additive.
7. **`FramePresenter` is a function type** (app.api:180); it cannot gain a
   parameter, and an HDR or wide-gamut presenter
   (`DeviceFeature.presenterColorSpaces`, hardware.api:459) needs the
   colour space at present time. Fix: one present request object.
8. **The XR driver sends layer kinds without asking the session.**
   `XrDriver` adds quad and cylinder panel layers
   (`flutter3d_app/lib/src/xr/xr_driver.dart:337-341`) without checking the
   `quadLayers`/`cylinderLayers` capabilities, and `XrLayer` is
   `abstract final` with a wildcard switch, so a layer kind added in 1.x
   would reach a session written against 1.0 (ARKit and visionOS sessions
   are expected outside the repository). Fix: the check, and the sentence
   in the XR contract.

One more is recommended and is not on that list. **A throwing loop system
has no written behaviour.** rc.3's 4.4G quarantines a frame-phase system
and keeps a step-phase one loud, but CONTRACTS describes quarantine for
render nodes only (CONTRACTS:490). Without audit 43 R4's sentence in rc.2,
rc.3 changes behaviour no document described, in a release that promises
to be additive. Size S.

## 6. NOTEs

- **N1.** Inventory 14:20 says UASTC and Zstd KTX2 are refused; both decode
  now (`uastc_decoder.dart`, `ktx2/zstd.dart`). Correct the line.
- **N2.** Whether the renderer draws through `multiDrawIndirect` where the
  device has it is not verified. It decides whether "thousands of units"
  (15:105) is tuning or an L row.
- **N3.** `particles.api:369` fixes eight floats per instance for
  `writeInstances`. Richer particle data is a new method, which is fine;
  say it in the doc so nobody widens the constant.
- **N4.** 5B's acceptance should name right-to-left text, because the
  localization candidate builds on `TextNode`.

## 7. Candidates for rc.3

From the tables, by priority. **P1** enters `1.0-rc3-plan.md` step 4.6;
**P2** is there as the step's second half, taken if room; **P3** waits for
a 1.x minor.

| # | Candidate | Area | Size | Priority |
|---|---|---|---|---|
| F1 | Box-projected reflection probes with blend volumes | rendering | S–M | P1 |
| F2 | Sub-emitters for particles | rendering | S–M | P1 |
| F3 | Measure multi-draw indirect in the renderer (N2) — measured 2026-12-07, `doc/parity/instancing.md`: no MDI in the renderer; 20 000 instanced cubes at 11 draws and 7.3 ms on M3 Pro/wgpu, 5 000 separate nodes at 3 454 draws and 209 ms; decision: instancing, no GPU-culling row | rendering | S | P1 |
| F4 | Authored off-mesh links | game | S–M | P1 |
| F5 | HUD widgets anchored to a node | game | S | P1 |
| F6 | Gameplay captions from sound cues | game | S | P1 |
| F7 | Content localization: string tables in levels and cues | game | M | P1 |
| F8 | The genre kits read rc.2's step context for held and dropped inputs | game | S | P1 |
| F9 | Collider and contact debug draw | tools | S | P1 |
| F10 | Scene-tree inspector over the VM service and MCP | tools | M | P1 |
| F11 | The importers read rc.2's plugin options; the sample importer uses one | tools | S | P1 |
| F12 | A size breakdown in the asset build report | tools | S | P1 |
| F13 | Thermal headroom in `QualityContext` | platforms | M | P1 |
| F14 | ASTC in `TextureFamily` | platforms | S | P1 |
| F15 | Local fog volumes | rendering | M | P2 |
| F16 | Particle collision against the depth buffer | rendering | M | P2 |
| F17 | Run-time terrain editing | rendering | M | P2 |
| F18 | Disc and tube area lights | rendering | M | P2 |
| F19 | Carved obstacles on the navmesh | game | M | P2 |
| F20 | Perception memory and teams; flocking, arrive, pursue | game | M | P2 |
| F21 | Retargeting at run time | game | M | P2 |
| F22 | Split viewports in the editor | tools | M | P2 |
| F23 | Terrain sculpt and paint in the editor | tools | L | P2 |
| F24 | GPU, memory and network panels | tools | M each | P2 |
| F25 | A Basis encoder | tools | S | P2 |
| F26 | Low-power mode into the cadence; public gamepad rumble | platforms | S | P2 |
| F27 | Passthrough blend mode and foveation with 5X | platforms | S, M | P2 |
| — | Dynamic GI, HLOD, FFT ocean, volumetric clouds, GPU particles, terrain clipmaps, an upscaler, replication and RPCs and interest management, HRTF, soft bodies, Dart ragdolls, dialogue, a shader graph, a native FBX reader, a GUID asset database, export presets, web threads and streaming, texture streaming, phone AR, visionOS, tvOS, consoles | all | L–L+ | P3 |
