# 33. The public API, rechecked a third time (2026-10-18)

Branch `1.0.0` at `c4961e843`, read-only. This repeats audit 25 over the
tree after 4.3N, 4.3J and 4.3U. The subject is the same as there: the 62
committed snapshots (`packages/*/api/*.api`, 135 public libraries, 3,605
type names), the barrels, and `tool/structure` with its tables. Counts
come from `rg` over the snapshots. `dart run tool/structure.dart` was run
once (1 min 48 s): 151 of 152 rules hold, and the one that fails is the
build break in B1. Decisions are cited by their number in
`1.0-readiness-review.md` §6.

## Verdict

**The API is close to freezable, but the tree at HEAD does not build.**
The last commit (`0cbf33a63`, "Gravity on the physics page falls down")
also carries a half-finished record-to-class change. It calls six record
typedefs of `flutter3d_shaders` as if they were constructors, so
`flutter3d_core`, `flutter3d_build` and `flutter3d_build_hooks` fail to
compile. That is B1, and it comes first.

On the contract itself, audit 25 is closed almost everywhere, and almost
every fix is held by a rule:

- the 139 record results are classes with `==`;
- the five implementable types are `base`, or listed with a reason;
- built-in render names are `f3d.`, with a rule;
- GPU nodes use `dispose`;
- every `*Settings` class has `==`;
- `late final` setters are gone;
- `BackendId` exists;
- no backend throws `UnsupportedError`;
- the doc lint is an error everywhere;
- `RenderView` and `LicenseEntry` are renamed;
- the deprecation rule refuses x.0.0;
- open sets have `values` and `byName`.

What is left is a band of small breaks. Each is cheap now and a major
later. Most sit where a decision landed in the code but its rule reads a
narrower shape than the decision did:

- the listener-slot rule reads only types named `…Listener`;
- the records rule reads results, not parameters;
- the teardown rule exempts two platform plugins by a "0.x" reason that
  decision 190 made false.

| # | Blocker | Fix in one line | Touches |
|---|---|---|---|
| B1 | HEAD does not compile: six record typedefs are called as constructors | Finish the conversion (final classes with `==`, `recordToClass` migrations, entries out of `recordInResultAllowed`) or revert the hunks | shaders `glsl_to_wgsl.dart`, `wgsl_section.dart`, `bundle_varyings.dart`; the 10 call-site files |
| B2 | Eight mutable callback slots, and two subscriptions answering a `VoidCallback` (decision 176) | `Registration on…(…)` / `add…`; widen `listenerProblemsIn` to any mutable `Function` field | sim, core, game, flame, audio_core, `naming.dart:788` |
| B3 | `pad_input` and `flutter3d_pointer_lock` keep `Future<void> dispose()` on a stale "0.x" exemption (decisions 182, 190) | `close()`/`closeInstance()`; rename `onStateChanged`/`onSupportChanged`; or name both outside the promise in SUPPORT | pad_input, pointer_lock, `repository.dart:4016-4024` |
| B4 | Three record typedefs with optional fields are still allowed as "fixed tuples" (B1 of 25, remainder) | `CommandTarget`, `DescribedElement` and `Held` become final classes | mcp, model_core, audio_core, `repository.dart:3836-3846` |
| B5 | Records in public parameters, against decision 63's "no records in public signatures" | Joint limit, softness, motor and spring become classes; amend 63 to "results" for the pairs that cannot grow | physics_native `native_world.dart:2792-2970` |
| B6 | `BodyPose.rotation` against decision 173's body dialect | `orientation`, with a migration | sim `pose_record.dart:11` |
| B7 | `ShaderStageNeed.stagesFor` is still public, against decision 43 (S11 of 25) | Make it private, or move it to `internal.dart` | shaders `stage_need.dart:128` |
| B8 | `overrideSharedDeviceOpener` takes the old `({width, height})` opener, against decision 84 | Take a `BackendOpener` (`DeviceRequest`) | flame_flutter3d `testing.dart` |

## Audit 25, finding by finding

| 25 | Status today | Evidence |
|---|---|---|
| B1 records as results | **fixed, with a residue (B4 here)** | `_recordResultsPending` is gone. `recordInResultAllowed` (`repository.dart:3820`) takes typedefs only, 44 of them, and refuses `Type.member`. `createProject → Answer`, `selectPlugins → PluginSelection`, `callGameExtension → GameExtensionReply`, `tryResolve → ResolvedPath`, `readTransforms → NativeTransformBlock`, each with `==`. `LightSample` is a class (cpu.api:152). `CommandTarget`, `DescribedElement` and `Held` remain, with optional fields under a "fixed" reason (`:3836`, `:3838`, `:3845`) |
| B2 implementable types | **fixed** | `Bridged3d`, `Drawn3d` and `StepFollower` are `abstract base mixin class` (flame.api:116, 221, 637). `LightEmitter` is `base mixin class` (particles.api:161). `StepClock` is `abstract mixin class` with every member bodied, the only entry in `interfaceClassAllowed` (`repository.dart:2028`). `_isInterfaceClass` reads non-`base` mixin classes (`api.dart:2127-2132`) |
| B3 pre-1.0 third-party types | **closed by decision 190** | All four packages are `1.0.0-rc.1` and named outside the promise in SUPPORT.md:233-240; their `thirdPartyTypeAllowed` reasons say so (`repository.dart:3721-3765`). `flutter3d_lints:CompilationUnit` (`:3761`) lacks the sentence (NOTE) |
| B4 built-in names without `f3d.` | **fixed** | `RenderAnchor._('f3d.after_shadows')` (plugin_api `render.dart:70`), `ResourceId('f3d.hdr_color')` (`frame_plan.dart:49`), the v2 fixture `f3d.before_shadows`. Rule: "a render name carries its namespace, f3d. for the engine" (`detectors.dart:7014`) |
| S1 `release()` on GPU nodes | **fixed** | `FrameGraphNode.dispose()` (core.api:1893). `release` is in `teardownVerbs` (`naming.dart:330`). The `release()`s left are `ResourceHandle`, `SceneTurn`, a lock and a capture, all allowlisted |
| S2 `==` on settings | **fixed** | All 62 `*Settings` classes and `ViewportRect` (core.api:5905) have `==`. Rule: "a settings class compares every field it holds" |
| S3 public `late final` | **fixed** | `_noPublicLateFinals` (`rules.dart:9220`). The `late final x;` lines left are in private classes (`render_checks.dart:175`, `behaviour_tree.dart:446`) or `publish_to: none` demo content |
| S4 `BackendId` | **fixed as decided (72)** | `extension type const BackendId(String name) implements String` with five constants and `values` (hardware.api:45-51), and `GraphicsDevice.backendId` (`:676`). Parameters stay `String`, as 25 allowed. NOTE below on `MaterialCompiler.backend` |
| S5 `UnsupportedError` as a refusal | **fixed** | 0 in the five backends' and hardware's `lib/`; 105 left repo-wide (was 207), on unreachable arms. Rule at `rules.dart:73` |
| S6 doc comments | **fixed** | `public_member_api_docs: error` (`analysis_options.yaml:45`); every package includes the root options. Rule: "every tree is held to the doc-comment rule" |
| S7 one concept, several names | **mostly fixed** | `onSceneCreated` gone, refused in `refusedSpellings` (`naming.dart:520`). `tick` gone. A `double` time says `Seconds` (99 members), and settings take `Duration` (4.3J). `yfov` became `fieldOfView`. Open: `znear`/`zfar` on the two glTF cameras (core.api:3482, 3503); `Outcome` still generic (model_core `command.dart:86`). Both are NOTEs |
| S8 `Matrix4` | **fixed as decided (75)** | The facade exports `Matrix4` (`flutter3d.dart:1063-1072`). `hide_flutter_matrix4` is in lints. The quickstart says so (`quickstart.md:156`), and so does CONTRACTS:63-69 |
| S9 Flutter-name collisions | **fixed** | `CameraView`, `LicenseSection` and `AssetBuildManifest`; `nameCollisionAllowed` keeps only `dart:ui`/`dart:io` clashes (`repository.dart:2831`) |
| S10 deprecation inside x.0.0 | **fixed** | `deprecationProblem` refuses `Deprecated in X.0.0` (`api.dart:2021-2025`). 0 deprecations |
| S11 loose entry points | **partly** | `WgpuSidecar.open({backend, fallbackAdapter})` is named now (wgpu.api:28). `stagesFor` is still public (B7). `PeerWire` now has three listeners: `listen`, `listenBytes`, `listenFrom` (net.api:160-162; NOTE) |
| L1 open sets | **fixed** | `openSetShapePending` holds only `Unit`, with a reason (`repository.dart:3891`) |
| L2 internal imports | **fixed** | `avoid_engine_internal_imports` (lints `import_scan.dart:124`) |
| L3 result types | **open (RC2)** | `RunStatus` (game.api:864) and `StrategyOrder` (strategy.api:325) are still `abstract final`; the 9 sealed types are unchanged |
| L4 static namespaces | **kept, as decided** | 142 `abstract final class` (was 92) |
| L5 singletons | **fixed** | `processWideSingletons` (`repository.dart:4186`) and its rule |
| L6 `List` vs `Iterable` | **open (RC2)** | No rule and no CONTRACTS sentence |

The "rules that cannot see" table of audit 25 is closed row by row. The
interface rule reads mixin classes, `release` is a teardown verb, the
record and deprecation rules are tightened, and decision 23 has its rule.
**Three new blind spots** take their place: B2, B3 and B5.

## Decisions 63–82 and 171–190 against the tree

| Decision | Status | Evidence |
|---|---|---|
| 63 records → classes; no records in public signatures | **partial** | Results done. Records in parameters are exempt by the rule's own doc ("A parameter's record is the caller's to build", `naming.dart:1139-1140`): see B5 |
| 64, 65 base types, the mixin rule | holds | See B2 of 25 above |
| 66 → 190 numbers | holds | Every pubspec is `1.0.0-rc.1`. The `verbAllowed` reasons still call pad_input and pointer_lock "0.x" (B3) |
| 67 `f3d.` built-ins, v2 with alias | holds | `f3d.pipeline` v1, v2 and v3 fixtures; rule present |
| 68, 143 `<ns>.name`, `__` | **holds for plugins; built-ins stay bare** | `LightingModel.name` (`lighting_model.dart:278`) gives `acme_ink.Ink` but `Pbr` for built-ins (`:633-635`), while anchors are `f3d.`. Two conventions for "the engine's own" on the wire (NOTE: amend 68's text) |
| 69–75, 78–82 | hold | See the table above |
| 76 `onCreated` | holds | `Flutter3dView.onCreated`, `Material3D.onCreated` (app.api:162, 362) |
| 77 time vocabulary | holds | `timeVocabularyIn` (`naming.dart:2187`) and the Duration rule. `FrameSpan` keeps mutable `Duration from/to` inside the simulation (sim.api:1157; NOTE) |
| 171, 188, 189 vector ownership | not re-audited here | Audit 32's domain |
| 173 one body dialect | **partial** | `RigidBody` has `applyForce`, `applyTorque`, `applyImpulse` and `orientation` (physics.api:1022-1044). `BodyPose.rotation` (sim.api:397) is a body's pose in a save (B6) |
| 174, 175 renames | hold | `CharacterBody`, `RigidBodyComponent`, `GhostRecorder`/`GhostTape`/`GhostPlayback` |
| 176 listener slots go | **partial** | Rule present, but it reads `…Listener` types only (`naming.dart:788`); eight slots remain (B2) |
| 177, 179, 180, 181, 184, 185 | hold | Rules present; `SaveFile.read → SaveRead` (sim.api:2677); `shiftOrigin(WorldPosition)` on all five owners |
| 182 `dispose` sync, `close` awaited | **partial** | Rule (`naming.dart:409-423`), but three `Future<void> dispose()` stand by exemption (B3). Seven sync `void close()` (lti, net, cpu, game) are allowed; the decision's text implies `close` is the awaited verb (NOTE) |
| 183 `register`→`add`, `settings` | holds | 0 `Registration register…`. `options` is left only on wire keys and on choice lists (`EnumField.options`), each listed |

## Blockers in detail

**B1. The tree at HEAD does not compile.**
Commit `0cbf33a63` replaced record literals with calls such as
`PackedStage(wgsl: …, prepared: …)` and `BundleStageSource(file: …)`. But
`PackedStage`, `BundleStageSource`, `PreparedMember`, `PreparedBlock`,
`PreparedSampler` (and `PreparedAttribute` beside them) are still record
typedefs:

- `flutter3d_shaders/lib/src/wgsl_section.dart:80`;
- `bundle_varyings.dart:23`;
- `glsl_to_wgsl.dart:106-124`.

The broken call sites are in `lib/`:

- `flutter3d_core/lib/src/data_plugin/material_wgsl.dart:291, 351, 421, 466, 473`;
- `flutter3d_build/lib/src/shader_build.dart:655`;
- `flutter3d_build_hooks/lib/src/material_compile.dart:530, 553`.

More are in the webgpu tools and in tests of shaders, webgpu, core and
hardware: 10 files in all. The structure run fails "every MCP tool and VM
extension is the snapshot its package commits", because `api_snapshot`
cannot build. The commit message describes only the physics page.
*Fix:* finish what was started. Make the six typedefs `final class`es
with `==` and `recordToClass` migrations, delete their
`recordInResultAllowed` entries (`repository.dart:3830-3866`), and
regenerate the shaders snapshot. The other way is to revert the 13 code
hunks. Then re-run 4.3Z's analyze on the range.

**B2. Callback slots and closure-returning subscriptions (decision 176).**
These are public mutable `Function?` fields that hold one subscriber and
lose the previous one:

- `Actor.onDamage` (sim `actor.dart:123`);
- `Breaches.onHole` and `onRestore` (`breaches.dart:154, 159`);
- `PagedSplatOctree.onPage` (`splat_paged.dart:81`);
- `Renderer.debugLines` (`renderer.dart:733`);
- `RunSession.onChanged` (game `run_session.dart:59`);
- `HasFlutter3d.redrawer3d` (flame `has_flutter3d.dart:168`).

`SpatialQuery.occlusion` (audio_core `spatial.dart:42`) is a strategy,
not an event. It may stay with a reason in `listenerSlotAllowed`.
`replayAfterHotSwap` returns a `VoidCallback` (game
`replay_after_swap.dart:29`), and so does `captureToolEvents` (game
`testing.dart:17`), where the rule wants a `Registration`. The rule
(`listenerProblemsIn`, `naming.dart:788`) flags only fields whose type
ends in `Listener`.

*Fix:* turn each slot into `Registration onX(handler)` (or `add…`), or
into a `final` constructor argument where one owner is meant. Return
`Registration` from both functions. Widen the detector to any non-final
public field of a `Function` type, and add a negative fixture.

**B3. Two 1.0 plugins end with an awaited `dispose`.**
`Gamepad.dispose`, `GamepadPlatform.dispose` and `PointerLock.dispose`
answer `Future<void>`, and so do `Gamepad.disposeInstance` and
`PointerLock.disposeInstance` (pad_input.api:17, 22, 27;
pointer_lock.api:12, 20). They pass the decision-182 rule only through
`verbAllowed` entries whose reason is "a 0.x platform plugin, outside the
1.0 set" (`repository.dart:4016-4024`). Since decision 190 both are
`1.0.0-rc.1`, and SUPPORT.md:229-231 keeps them inside the promise. In
the same package, `PointerLock.onStateChanged` and `onSupportChanged`
(pointer_lock.api:16-17) are the only `Stream` getters in the tree named
like callbacks, while their own platform says `stateChanges` and
`supportChanges`.

*Fix:* `Future<void> close()` and `closeInstance()`, and `stateChanges`
and `supportChanges`, with migrations; then delete the three exemptions.
The other way is to add both packages to SUPPORT's "outside the 1.0
promise" paragraph and correct the reasons.

**B4. Three typedefs whose fields show they will grow.**

- `CommandTarget = ({int? object, String? level, List<int>? elements, List<int>? objects})` (mcp.api:170);
- `DescribedElement = ({int id, Vector3 at, Vector3? normal, double? area, double? length})` (model_core.api:622);
- `Held = ({int key, Vector3 at, double gain, double rate})` (audio_core.api:156).

Each is listed as a fixed tuple. Optional fields are the sign of a shape
that already grew once. Audit 25 named these. `BehaviorPathStep` and
`QualityScene` are borderline in the same way.
*Fix:* `final class` with `==` and a `recordToClass` migration for the
three; reword or convert the two borderline ones.

**B5. Records in parameters.**

- `NativeWorld.setJointLimits(…, ({double lower, double upper})?)`;
- `setJointLimitSoftness(({double stiffness, double ratio})?)`;
- `setJointMotor(({double speed, double maxForce})?)`;
- `setJointSpring(({double hertz, double damping})?)`

These are at physics_native.api:1053-1057. A record cannot gain a field,
so a motor that later wants a target or a mode is a break for every
caller who wrote the literal. The pairs `({int layer, int mask})?
collides` (elements.api:204, 211; effects.api:44, 57) and the
`ModelInstance(drawn:)` and `qualityTablesSource` parameters are fixed
pairs or tooling.
*Fix:* make the four joint records `final class`es (`JointLimits`,
`JointSoftness`, `JointMotor`, `JointSpring`). Amend decision 63 to say
records stay legal in parameters only for pairs listed with a reason, and
let the records rule read parameters against such a list.

**B6. `BodyPose.rotation`.** A body's saved pose (sim
`pose_record.dart:11`, sim.api:395-399) says `rotation`, where
`RigidPose`, `RigidBody` and the native core say `orientation`.
`refusedSpellings` (`naming.dart:514`) reserves `rotation` for scene
nodes. *Fix:* rename the field to `orientation`, with a migration. The
save's key can stay as it is, since it is a value of the codec.

**B7. `ShaderStageNeed.stagesFor`** (shaders.api:358,
`stage_need.dart:128`) is public, although decision 43 says it is not
API. Removing it later is a break. *Fix:* make it private, or move it to
`flutter3d_shaders/internal.dart`.

**B8. The Flame test hook takes the pre-`DeviceRequest` opener.**
`overrideSharedDeviceOpener(Future<GraphicsDevice> Function({required int
width, required int height}) open)` (flame.api:756) is in a public
`testing.dart`. Every other opener is `BackendOpener = … Function(DeviceRequest)`
(hardware.api:53). *Fix:* take a `BackendOpener`.

## RC2: additive

| Item | Fix | Touches |
|---|---|---|
| L3 of 25: `RunStatus` and `StrategyOrder` are `abstract final` while the other results are `sealed` | Make them `sealed`; no code with a default arm breaks | game, game_strategy |
| L6 of 25: `List` vs `Iterable`, live vs snapshot | One CONTRACTS paragraph, then a rule on getters | docs, tool/structure |
| The device classes' own `open` methods take `width`/`height` and no `DeviceRequest`, while the registry's opener takes one (webgpu.api:85, webgl.api:62, impeller.api:53, wgpu.api:28) | An optional `DeviceRequest? request` on each | four backends |

## NOTE: cosmetic

| Item | Evidence | Fix |
|---|---|---|
| `3D` in the widgets, `3d` in the Flame bridge | `Model3D`, `Particles3D` (app) vs `Model3dComponent`, `Particles3dComponent`, `Bridged3d` (flame), plus `Texture3DField`, `texture3D`, `open3d`, `camera3d` | Decide once; at least write the convention in CONTRACTS ("widgets `3D`, Flame components `3d`"). This is the last cheap moment to unify |
| Generic result names | `Outcome` (model_core `command.dart:86`, 36 `hide Outcome` lines in the modeller); `Answer` (mcp `answers.dart:21`) | `CommandOutcome`, `ToolAnswer`, with migrations, or leave them as they are |
| Two names for the backend | `GraphicsDevice.backendId` (`BackendId`) beside `MaterialCompiler.backend` and the backends' compilers (`String`; webgl.api:87, webgpu.api:13, impeller.api:72, cpu.api:772) and `PluginManifest.backends` (`Set<String>`) | Return `BackendId` from `MaterialCompiler.backend` now, before implementers pin `String` |
| Where fakes live | `FakeBackend`, … in `testing.dart`; `FakeXrSession` in `xr_testing.dart`; `ScriptedMouseCapture`, `ScriptedGamepad`, `ScriptedPointerLock`, `ScriptedHeadTracker` and `InMemoryDeviceClassMemory` in main libraries. `InMemory…` beside `Memory…` | One sentence in the testing guide (`Memory` is a working store, `Scripted` is driven by a test, `Fake` stands in for a device); rename `InMemoryDeviceClassMemory` |
| glTF camera words | `znear`/`zfar` (core.api:3482-3505) beside `near`/`far` (41 uses) | `near`/`far`, or a reason in `spellingAllowed` (glTF's own words) |
| Built-in lighting models carry no `f3d.` while built-in render names do | `lighting_model.dart:278, 633-635` | Amend decision 68's text to "no dot means the engine", which the code already does |
| `PeerWire` has three ways in | net.api:160-162 | Document which to use, or fold `listen(Map)` into `listenFrom` |
| `FrameSpan.from`/`to` are mutable `Duration` fields in the simulation | sim.api:1157-1160 | `final`, seconds as `double`, as decision 77 says for the simulation |
| A sync `close()` beside the decision's awaited `close()` | lti.api:17, 106, 186; net.api:62, 256; cpu.api:859; game.api:618 | Write "a connection's or writer's `close` may be synchronous" into decision 182's text |
| A British word on the wire | `OriginPlacement.boundsCenter` writes `'boundsCentre'` (model_core.api:1330) | Write `boundsCenter`, and keep reading the old word |
| `writeFileAtomicallySync`, `writeBytesAtomicallySync` in the main app library | app.api:1219, 1223 | Move them to a tooling library, or leave them with a reason |
| Extension-type fields | `NativeBody(int raw)` and `NativeJoint(int raw)` beside `NativeHull(int id)` and four other `id`s (physics_native.api) | One word |
| `MaterialCatalog.watch(… added)` is the only `watch` subscription | matter.api:169 | `onAdded`, or leave it |
| A third-party entry without the outside-promise sentence | `flutter3d_lints:CompilationUnit` (`repository.dart:3761`) | Add the sentence |

## What is good and should stay

- **Modifiers.** 3,414 `final`, 212 `abstract base` and 53 `abstract base
  mixin` classes, 59 `base`, 0 plain classes. 17 enums and 9 sealed types,
  all in `closedForGood` with reasons.
- **No duplicate type names** across the 62 snapshots. Acronyms are
  written as words throughout (`Xr`, `Gpu`, `Gltf`, `Lod`, `Mcp`). There
  are no `get…` methods and no `k` constants.
- **Most fixes have a rule with a negative fixture.** The exemption
  tables shrank or emptied: `interfaceClassAllowed` 1,
  `openSetShapePending` 1, `listenerSlotAllowed` 1, `nameCollisionAllowed`
  5, `plainClassAllowed` 0.
- **Settings are values.** All 62 have `==` and `copyWith`, and take time
  as `Duration`. `Flutter3dView` is grouped into four settings objects.
- **Exceptions.** One root, `…Exception` naming. Three `…Error` types for
  programmer errors (`FrameGraphError`, `DeterminismError`,
  `ComputeFallbackError`).
- **Built-in names on the wire are namespaced**, a rule holds them, and
  the old v1 names still read.
