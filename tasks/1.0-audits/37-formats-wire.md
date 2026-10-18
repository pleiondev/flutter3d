# 37. Formats and wire, rechecked (2026-10-18)

This audit reads the working tree of branch `1.0.0` at `c4961e843`. It repeats audit 29 (`29-formats-wire.md`, at `da3b09a6e`) over today's tree, after waves 4.3W and 4.3F (decisions 127–142), the HAL wave 4.3C, the Wasm render ABI 4.3I, the fluids 4.3P, and the renames of 4.3B, 4.3N and 4.3J (decisions 173–185, the time vocabulary and `Duration` in settings). It covers:

- `.f3d` and its sections;
- `f3d.pipeline`, the project format and the material files;
- saves, including `SaveRead`;
- replays and tapes;
- the network wire;
- native ABIs and platform channels;
- whether serialised keys survived the renames.

No code was changed and no suite was run. A claim with a line number was read in the code. The network, saves and native parts were read by delegated readers and spot-checked at the lines cited (`wire_hello.dart:36-46`, the tag `v1.0.0-rc.1`, `project_format.dart`).

Severity, as the plan's step 4.3.6 asks:
- **BLOCKER**: changing it after 1.0 is a break, so it must be fixed before rc.1.
- **RC2**: additive, so it can wait. A bug in this class may still enter rc.1 as a bug.
- **NOTE**: cosmetic.

Abbreviations are as in audit 29:

| Short | Path |
|---|---|
| **F** | `packages/flutter3d_core/lib/src/formats` |
| **S** | `packages/flutter3d_sim/lib/src` |
| **MC** | `packages/flutter3d_model_core/lib/src` |
| **N** | `packages/flutter3d_net/lib/src` |
| **FM** | `packages/flame_multiplayer/lib/src` |
| **PN** | `packages/flutter3d_physics_native` |

## Verdict

**The files can be frozen, with two exceptions in the project format. The wire can be frozen once the protocol number stops meaning two things.**

Audit 29's two blockers are fixed in shape:
- the party, baton and feed messages travel under `f3d`;
- the relay's messages are under `f3d`, and it stamps `from`.

Most of the 22 "before rc.1" findings are closed with a fixture, a test or a structure rule:
- `.f3d` defines every flag bit and has a fuzz test;
- every section kind is in a committed fixture, which a rule reads;
- `f3d.pipeline` is at v2, and the v1 fixture is untouched;
- the native snapshot has committed f32 and f64 bytes;
- WebRTC opens two channels;
- replays check the full `simulationVersion`;
- saves keep `requires`;
- component rows keep their unread keys.

**No serialised key changed spelling in the renames.** Every quoted key removed from a `lib/` file since `da3b09a6e` was traced. Each one is either re-added in the same place or is an intended protocol-3.1 or shader-ABI change. The codec ids `body` and `physical` survived `CharacterBody` and `RigidBodyComponent` (`flutter3d_game/.../actor_components.dart:120, :165`). `yfov` survived `fieldOfView`. `sourceTime` and `receivedTime` survived `…Seconds` (`S/input/readings.dart:221-222`). No `Duration` setting is persisted: `SettingKey<T>` takes `double`, `int`, `bool` or `String` only (`flutter3d_game/lib/src/config/game_config.dart:20-24`). No existing fixture was modified or deleted.

Three things would be regretted after the freeze:

1. **Protocol 3.0 means two incompatible wires** (new finding A). The published `1.0.0-rc.1` (tag `v1.0.0-rc.1`, `flutter3d_net` with no `publish_to: none`) speaks 3.0 with the bare relay and party shapes. Today's tree speaks 3.1 under `f3d`. The hello lets any two minors of one major play.
2. **`.f3dproj` writes back unknown sections regardless of safe-to-copy** (new finding B). CONTRACTS says all 32 flag bits mean the same in both containers.
3. **`.f3dproj` names a plugin's lighting model by its shader identifier and opens it without the plugin as "unset"** (new finding C). A save then loses the model, against decision 131.

## Blockers

| # | What | Fix | Files |
|---|---|---|---|
| A | Protocol 3.0 (published, bare shapes) and 3.1 (`f3d`-tagged) share a major, so `WireHello.refusal` lets them play and they misread each other. The relay accepts a 3.0 client, which then times out instead of being refused. `wire_hello.dart:44-46` says 3.0 "never left a pre-release", but 45 packages did go to pub.dev. | Refuse minor 0 of major 3 in `refusal` and in the relay's `protocol=` check, with a sentence naming 3.1. Write the floor into CONTRACTS "The network wire". The alternative is protocol 4.0 with the base and `fixtures/wire/v4` re-recorded. | `N/wire_hello.dart`, `flutter3d_net/bin/relay.dart`, `docs/CONTRACTS.md`, `flutter3d_net` CHANGELOG |
| B | `writeProject` writes back every unknown section (`MC/project_format.dart:917`). The `.f3dproj` code never mentions `safeToCopy`. CONTRACTS:459-466 says safe-to-copy holds "in every 1.x reader" of both containers: a writer whose tables changed drops an unflagged unknown section. A 1.0 editor that deletes a mesh keeps a 1.1 section that indexes meshes, and that behaviour ships in every 1.0 binary. | Choose one before rc.1. Either `writeProject` keeps an unknown section only when it is flagged `safeToCopy` or the project's known sections are byte-identical to what was read. Or CONTRACTS says that a project's unknown sections are always copied, so a 1.x project section must not index another section unless it is must-understand. | `MC/project_format.dart`, `MC/project.dart`, `docs/CONTRACTS.md` |
| C | The project's writer stores `model.shaderName` (`acme_ink__Ink`, `MC/project_format.dart:2140-2141`). `.fmat` and `.f3d` write `model.name` (`acme_ink.Ink`, `F/fmat/lighting_json.dart`, `writeLightingJson`). The reader turns an unknown model into "opened as unset" with a warning (`:2527-2551`), and the next save drops it. Decision 131 says a material naming a plugin's model requires that plugin, but CONTRACTS:407-411 lists only `.fmat` and `.f3d`. | Write `model.name`; `LightingModels.named` already reads both words. In `readProject`, refuse with the plugin's name when `lightingPluginOf` of a material's word (or the namespace before `__`) is not in `lightingPluginsIn(lightingModels)`, as `F3dDocument.parse` does (`F/f3d/f3d_loader.dart:203-212`). Add `.f3dproj` to the CONTRACTS sentence, with a test. | `MC/project_format.dart`, `docs/CONTRACTS.md`, `flutter3d_model_core/test` |

## 1. Audit 29's findings, today

| 29 # | Subject | Now | Evidence | Open part, class |
|---|---|---|---|---|
| 1 | `flame_multiplayer` bare, no hello | **fixed**, with gaps | `{"f3d":"party","event":…}` at `FM/party.dart:34-60`; baton `baton_stream.dart:124`; feed `peer_feed.dart:63`; protocol minor 1 (`N/wire_hello.dart:64`); hello required at `party.dart:138, :249-258, :369-379, :528`; rule `_wireMessagesUnderTheKey` (`tool/structure/rules.dart:4664`) | 37-1 and finding A |
| 2 | relay control not under `f3d` | **fixed** in shape, forgeable | welcome, full, left at `bin/relay.dart:381-447`; route `:481-490`; `from` stamped `:460-492`; the client reads `protocol` (`party_join.dart:240-260`) | 37-2 |
| 3 | CONTRACTS says the wire is snapshotted | **partly** | `api/flutter3d_net.wire` and base `tool/api/wire_base/`; rule `rules.dart:740-779`; 13 goldens parsed by `wire_snapshot_test.dart:58-81`; CONTRACTS:377-381, :488-498 | 37-3 |
| 4 | decisions 67 and 68 rename words in files | **fixed** | `f3d.pipeline` v2 with `_engineWords` (`F/pipeline_document.dart:13-77`); v1 fixture unchanged since `7d617accf`, v2 fixture added; plugin `pipeline:` sections lifted through `engineWordFor` (`flutter3d_core/lib/src/data_plugin/render_sections.dart:609`); old `<ns>_Name` words read through `LightingModels.named` (`F/lighting_model.dart:637-689`) | NOTE 37-12 |
| 5 | unknown lighting model opens as another | **fixed for `.fmat` and `.f3d`** | `.fmat` writes and checks `requires` (`F/fmat/fmat.dart:115-136, :321-326`); `.f3d` derives `requires` from section 32 and refuses (`F/f3d/f3d_loader.dart:203-212, :292-294`); `lighting_plugin_requires_test.dart` | `.f3dproj` is still open: **BLOCKER C** |
| 6 | sections without fixtures | **fixed** | `test/fixtures/v2/everything.f3d`; `MC` fixtures `v2/history.f3dproj` and `v3/workshop.f3dproj`; a rule reads every `F3dSection` and `ProjectSection` constant from the fixtures' directories (`rules.dart:674-684`, `repository.dart:1581-1604`) | — |
| 7 | `.f3dproj` drops unknown sections | **fixed**, but see B | kept in `ModelProject.unknownSections` (`MC/project_format.dart:1080-1125`, written back at `:917`); v3 directory with flags and entry size (`:115`, `:939-987`); v3 only when a section is flagged | **BLOCKER B** |
| 8 | hostile `.f3d` header, undefined flags | **fixed** | `entryBytes` capped at 256 (`F/f3d/f3d_format.dart:190`, `f3d_loader.dart:133-138`); the bound is divided, not multiplied (`:142`); every bit defined (`f3d_format.dart:192-228`, CONTRACTS:459-470); unknown high bits refused (`f3d_loader.dart:179-189`); `F3dWriter.carrying` honours `safeToCopy` (`f3d_writer.dart:109`); `test/formats/f3d_fuzz_test.dart` | — |
| 9 | native snapshot without 1.0 bytes | **fixed** | `PN/test/fixtures/v1/world.f32.snapshot` and `world.f64.snapshot`, with a vehicle and a multibody (`csrc/tests/full_world.h:97-116`), stepped 120 times to digests (`test/snapshot_fixture_test.dart:58-96`, `csrc/tests/test_snapshot_fixture.c:35, :41`); in `versionedFormats` (`repository.dart:1753-1770`); `shared_scene_test.dart:17-19` says "do not update" | — |
| 10 | unknown keys only at the top level | **fixed** (decision 136) | `FormatDocument.nestedUnknownIn` and `writeNested` (`flutter3d_foundation/lib/src/formats.dart:392-403`); pipeline nodes (`F/pipeline_document.dart:184-198`); plugin phases, events and systems; CONTRACTS:425-435 narrowed | — |
| 11 | WebRTC ignores `reliable` | **fixed** | `f3d.reliable` and `f3d.unreliable` with `maxRetransmits: 0` (`flutter3d_net_webrtc/lib/src/webrtc_signal.dart:24-59`); signalling `{"f3d":"signal","v":1}` (`:115-123`), read without throwing (`:166-204`) | NOTE 37-13 |
| 12 | HAL decisions change what a trace records | **partly** | the trace stays v2 and carries the new values additively: 6-number viewport, kind word on clear (`flutter3d_hardware/lib/src/trace/trace_values.dart:105-160`). `bindUniformBuffer`, `setDepthBias` and the new `PassState` setters are listed as unrecorded (`recording_device.dart:986-1057`), not recorded. Replay still throws `StateError` (`trace.dart:211, :219, :319, :378, :462`) | 37-5 |
| 13 | net hostile input | **mostly open** | observer slot reuse **fixed** (`relay.dart:129-136`); the rest open (37-4) | 37-4 |
| 14 | four packages still at `1.0.0-rc.1` | **superseded** by decision 190 | every package is at `1.0.0-rc.1`; the four are outside the promise by SUPPORT (`SUPPORT.md:233-235`) | NOTE 37-14 |
| 15 | wgpu ABI held by nothing | **open** | `F3D_WGPU_ABI_VERSION 3` (`flutter3d_wgpu/csrc/f3d_wgpu.h:30`) = `wgpuAbiVersion` (`lib/src/wgpu_bindings.dart:14`), bumped correctly for 4.3S's adapter report; no test reads the header; no threading or Metal-pointer sentence (`f3d_wgpu.h:84-86, :117-118`); unknown binding kind → storage texture (`f3d_wgpu.c:738-742`); silent `calloc` failure (`:373-374`) | RC2 37-6 |
| 16 | platform channels | **fixed** but for one bullet | `MissingPluginException` caught everywhere (`pointer_lock_method_channel.dart:125-149`, `platform_cloud_saves.dart:114-121`, `head_tracker.dart:133`); `pad_input/test/native_sources_test.dart`; `dev.flutter3d/cloud_saves` (`platform_cloud_saves.dart:67`); rules `channelNamesOutsideNamespaceIn` and `unguardedPlatformCallsIn` (`tool/structure/detectors.dart:7115, :7136`); `packages/pointer_lock` gone | the stereo channel's native name is held by nothing (`flutter3d_stereo/lib/src/head_tracker.dart:104` against `HeadSensorPlugin.kt:42`): RC2 37-6 |
| 17 | `f3d.rule` reserved in prose only | **open** | no check in `FormatRegistry.add` (`flutter3d_plugin_api/lib/src/formats.dart`) | RC2 |
| 18 | host-endian views | **open** | no `Endian.host` guard in `F/f3d/` | RC2 |
| 19 | paint blend falls back silently | **open** | `MC/project_format.dart:3693-3695` (`firstWhere … orElse: normal`, reading `.name` of a Dart enum) | RC2 |
| 20 | non-finite numbers on write | **open** | no CONTRACTS sentence | NOTE |
| 21 | no writer golden | **open** | — | RC2 |
| 22 | ABI checked after `world_create`; no arm64 lane | **open** | `PN/lib/src/native_world.dart:2194-2205`; `.github/workflows/ci.yml` has no arm64 job | RC2 |
| 24 | saves forget `requires` | **fixed**, remainder open | `S/save/save_record.dart:126`; `flutter3d_game/lib/src/run/run_part.dart:37-42`; `S/loop/genre_plugin.dart:186-191`; refusal names the plugin (`S/ecs/snapshots.dart:183-196`). Unregistered component ids and parts are still skipped silently (`S/ecs/ecs_world.dart:398, :430`; `snapshots.dart:199-201`) | NOTE |
| 25 | `1e999` escapes | **fixed** in the envelope | `FormatSpec.wholeNumber` checks `isFinite` (`formats.dart:175-177, :209`); `SaveRecord` and `componentVersions` guarded. Left: `slot` and `seed` (`S/input/input_tape.dart:82, :353`) and `stepOf` (`S/save/demo.dart:374`) | RC2 37-8 |
| 26 | replays checked against the base | **fixed** | `InputTapePlayback(demo, simulation:)` checks it itself (`S/input/input_tape.dart:585-591`), raw tapes via `.tape` (`:597`); timeline and recording use `simulationVersion` (`demo_timeline.dart:51-54`, `demo_recording.dart:341-344`); `MatchDemo.checkSimulation` called (`order_tape.dart:134`) | NOTE: three helpers skip the check when `simulation` is null, as documented (`resimulation.dart:157-182`, `replay_golden.dart:62`, `replay_pacing.dart:164`) |
| 27 | telemetry drops replay fields | **fixed** | `S/telemetry/telemetry_upload.dart:182-204`; consent pattern-matched (`:85`); chunked bodies stop at the limit (`cloud/server/lib/src/http/telemetry_routes.dart:38-49`) | — |
| 28 | `run_part` writes version 1 | **fixed** | `run_part.dart:39` | — |
| 29 | hostile save-side input; cloud saves overwrite a newer file | **mostly open** | tape casts (`input_tape.dart:61-95, :337-343`), and `Demo._read` catches only `Flutter3dFormatException` (`demo.dart:524`); ghosts (`flutter3d_game_kit/.../best_run.dart:159-163`, racing `ghost.dart:71-75`); trace header with no length check (`trace.dart:57`); voxel `assert` (`voxel_world.dart:80, :109`); `f3d.cloudSaves` writes over a newer document on `consent()` (`save_sync.dart:186-189, :208-211`) | RC2 37-8, 37-9 |
| 30 | `EffectDocument` `is! int`; colour-vision ordinal | **open** | `flutter3d_particles/lib/src/effect_document.dart:426`; `color_vision_setting.dart:14-16`, `color_vision.dart:64` | RC2 |
| 31 | parts nobody registers | **open** | `ragdoll_corpses.dart:178`, `burning_wrecks.dart:280`, no opt-in sentence | NOTE |
| 32 | component rows drop unknown fields | **fixed** (decision 140) | `S/ecs/ecs_world.dart:313-323, :516-529`; `unreadIn` default (`flutter3d_plugin_api/lib/src/ecs.dart:143-151`) | NOTE: resources do not keep theirs (`ecs_world.dart:339`) |
| 33 | `SnapshotFields.enumOf` | **fixed** by documentation | `S/save/snapshot.dart:236-253`, with no caller in the repository | — |
| 34 | `_GenrePart.restore` silent on a null run | **open**, documented | `S/loop/genre_plugin.dart:328-330, :352` | NOTE |

## 2. New findings

### RC2

**37-1. Baton and feed frames arrive before any hello.** Decision 186 lets `BatonStream` and `PeerFeed` rely on the `PeerRoom` channel's hello. But `PeerRoom._hear` delivers channel frames before the room has met the sender; it blocks them only after a refusal (`N/peer_room.dart:166-172`). That contradicts `FM/baton_stream.dart:44-46`. *Fix:* hold channel frames from an unmet machine in a bounded buffer until `hasMet`, or drop them. Files: `N/peer_room.dart`, a test.

**37-2. A peer can forge the relay's own events.** The relay forwards any JSON object with `from` added. A peer that sends `{"f3d":"relay","event":"left","slot":0}` reaches the others, and `party_join.dart:271-274` acts on `full` and `left` without checking. *Fix:* the relay drops inbound messages whose `f3d` is `relay`, and the client ignores a relay event carrying `from`. Files: `flutter3d_net/bin/relay.dart` (`_signed`), `N/party_join.dart`.

**37-3. The wire snapshot misses half the wire.**
- `party.*`, `baton`, `feed` (flame_multiplayer) and `signal` (WebRTC) are not in `api/flutter3d_net.wire` and have no goldens. So CONTRACTS:490 ("every message the engine puts on a peer wire") is not yet true.
- Only top-level keys are listed. A rename inside the hello's `protocol`, the `SimulationVersion` keys, the rollback `frames` map or the observer's `input` passes the rule.
- The code's sends are not checked for `observe.step`, `route` or `party.envelope`.
- The rule lets a minor add a *required* key.

*Fix:* add the four blocks and their goldens, plus a send test in flame_multiplayer and webrtc. Snapshot one nested level. Mark keys optional or required. All of this is additive, but it should land before the 1.0 base is recorded, so the base holds it. Files: `flutter3d_net/api/flutter3d_net.wire`, `tool/api/wire_base/`, `test/fixtures/wire/v3/`, `flame_multiplayer/test`, `flutter3d_net_webrtc/test`.

**37-4. Network hostile input** (audit 29 #13, still open):
- **The relay can be killed.** `{"f3d":"route","to":-1}` reaches `room.at(-1)` and throws `RangeError` inside an unguarded `onData` (`relay.dart:139-140, :424`). There is still no `onError` on `socket.listen` (`:267, :410`).
- The relay has no message-size limit, no rate limit and no per-client cap on codes (`_maxCodes = 4096`, `:153, :176`). It also accepts a missing `protocol=` query (`:531`), which the snapshot marks required.
- `_same` is shallow (`N/rollback_session.dart:490-492`). `'hello'` is reserved only by an `assert` (`N/peer_room.dart:112`).
- NaN or Infinity throws out of `send()` (`websocket_transport.dart:84`, `webrtc_transport.dart:216`, `dashwire_wire.dart:48`).
- The observer: `SimulationVersion.fromJson` and `as` casts throw (`N/observer.dart:177, :380, :385, :411, :417`), and it takes `start` from any sender.
- flame_multiplayer: the buffers are unbounded (`baton_stream.dart:137`, `party.dart:269, :382-388, :499`). `PredictingClient` takes a snapshot from any sender (`party.dart:526-536`). Casts throw out of the listener (`party.dart:271, :536`).

*Fix:* the relay's crash first, with a guarded `onData`, a bounds check on `to` and an `onError`. Then caps like `maxStepsAhead`, an `authority` slot on the party classes, and the format's own exception in the observer. All of these are bug fixes.

**37-5. The trace records fewer calls than the HAL now has.** `bindUniformBuffer`, `setDepthBias` and the `PassState` setters are listed as unrecorded, not recorded (`recording_device.dart:986-1057`). So a trace of a frame that uses them is honest but cannot be replayed. Also:
- `clearColorFromJson` meets an unknown kind word with `byName` returning null (`trace_values.dart:132-137`);
- a short file throws `RangeError` at `getUint32(8)` (`trace.dart:57`).

*Fix:* trace v3 records the new calls, with a fixture; v2 still reads. Malformed input gives `TraceFormatException`. Files: `flutter3d_hardware/lib/src/trace/`, `test/fixtures/v3/`.

**37-6. Native leftovers.**
- **wgpu:** an ABI test that reads `F3D_WGPU_ABI_VERSION` and the exported names from the header and compares them with the Dart side, as `PN/test/bindings_test.dart` does; two header sentences (threading, the Metal pointer's lifetime); refuse an unknown binding kind; report the failed `calloc`.
- **Physics:** check the ABI before `f3d_world_create` (`native_world.dart:2194-2205`), and add an arm64 digest lane.
- **The liquid lanes library:** its version 7 (`csrc/lanes/f3d_liquid_lanes.c:89`) and `_expectedVersion` (`lib/src/liquid_lanes_native.dart:165`) are held by no test. A mismatch silently falls back to Dart.
- **The stereo channel:** a test that reads `HeadSensorPlugin.kt`.

**37-7. Liquids are not saved, and nothing says so.**
- 4.3P put the liquid state in Dart: `ParticleFluid`, `Puddle`, `Wetting` and `FluidAir` in `flutter3d_physics/lib/src/fluid/`. None of them has a snapshot or `toJson`.
- `NativeLiquid` holds nothing between steps (`PN/lib/src/native_liquid.dart:20`).
- The physics snapshot is unchanged (minor 0, 17 sections, `f3d_snapshot.c:51, :1103-1121`), so the committed bytes still open.

A rollback or a restored save with liquids drifts silently. *Fix:* say it now in CONTRACTS and `site/content/core/liquids.md` ("liquids are rebuilt on load, not saved"). Add the save in 1.x as a snapshot section with `since_minor` 1 or as a snapshot part.

**37-8. A save the reader could not read is written over or deleted.** `SaveRead` is sound to freeze:
- it is `sealed`, with `SaveFound` and `SaveNotRead(reason, {newer})` (`S/save/save_record.dart:149-186`);
- `SaveFile.parse` never throws (`save_file.dart:134-150`).

What callers do with it loses data:
- `RunSession.begin` turns a missing-plugin refusal in `restoreInto` into `RunFailed`, then calls `saves.clear()` (`flutter3d_game/lib/src/run/run_session.dart:174-188`).
- A `newer` save reads as no record, and the next `save()` overwrites it. `SaveFile.writeRecord` has no newer-guard (`save_file.dart:166-177`), though its doc says such a save is "left alone" (`:118-120`).
- `SaveSync._sync` takes the remote over a newer local save (`save_sync.dart:265, :338`).
- `BestRun.load` deletes a ghost file on any exception, a newer version included (`flutter3d_game_kit/.../best_run.dart:98-101`).

*Fix:* `SaveFile` remembers a `newer` read and refuses `writeRecord`. `begin` clears only on a missing level. `SaveSync` treats a local `SaveNotRead(newer: true)` as refused. `BestRun` keeps the file. A `missing` field on `SaveNotRead`, or a typed restore refusal carrying the names, is additive on a `final` class. These are bugs and may enter rc.1.

**37-9. Envelopes that still drop or overwrite.**
- The outer `SaveRecord` is not enveloped and drops unknown top-level keys (`save_record.dart:65-71`).
- The ghosts are not `FormatDocument`s (`best_run.dart:157-164`, racing `ghost.dart:69-77`).
- `f3d.cloudSaves` overwrites a newer document on `consent()` and drops unknown keys on `withdraw()` (`save_sync.dart:186-217`).

*Fix:* add an `unknown` map to `SaveRecord`. Read the ghosts through `FormatSpec.read` and `FormatDocument.unknownIn`. Refuse to write `cloudSaves` over a newer document, as `SaveSlots._keep` does (`save_file.dart:354`). This is additive in code, but every file a 1.0 build rewrites before it lands loses what a later minor added.

**37-10. `.f3dplugin` gained sections at version 4.** `wasmRender` (ABI 3) and `sha256` on a remote module arrived without a version bump or a `requires` (`flutter3d_plugin_runtime/lib/src/data/data_plugin.dart:534-535, :631`; `wasm/system.dart:236`). The `v4/glow.f3dplugin` fixture, minted before them, holds neither. The published rc.1 reader keeps `wasmRender` as an unknown key and runs the plugin without its render nodes. It also loads a remote module without checking `sha256`. No 1.0 reader is affected. *Fix:* a second v4 fixture holding `wasmRender` and `sha256`, opened by a test. Optionally, a plugin with a render module or a pinned remote module lists `wasm.render` or `wasm.sha256` in `requires`, so an older reader refuses.

**37-11. Version mismatches are not typed.** The hello's `refusal` string, the relay's close reason (cut to 123 bytes) and the `StateError` on a bad welcome are three free-text reports that no UI can switch on. *Fix:* a stable `reason` code beside each one. That is additive, but it is cheapest while the 3.1 shapes are being touched for finding A.

### NOTE

**37-12. Stale fixture references.** `F/pipeline_document.dart:207` and `flutter3d_core/lib/src/engine/render/renderer.dart:4137` still call the standard pipeline `test/fixtures/v1/standard.pipeline.json`. The engine's frame is now the v2 file.

**37-13. WebRTC's async signalling listener** (`webrtc_transport.dart:157-187`) lets a bad SDP from `setRemoteDescription` escape as an unhandled async error. It should fail `ready`. In a browser the unreliable channel still retransmits, which CONTRACTS:500-503 says.

**37-14. The decisions disagree on the platform plugins.**
- Decision 137 says `pad_input` and `flutter3d_pointer_lock` "stay 0.x". Decision 190 and the pubspecs put them at `1.0.0-rc.1`, inside the promise (`SUPPORT.md:229-231`).
- `pointer_lock_method_channel.dart:139-140` and `tool/structure/detectors.dart:7129` still say "pins at `^0.5.0`".

*Fix:* add an "amended by 190" line to 137, and correct the two comments.

**37-15. Dashwire's leading `0` byte** before raw bytes (`flame_multiplayer_dashwire/lib/src/dashwire_wire.dart:39, :57-66`) is a framing rule outside `f3d` and outside the snapshot. The package is outside the promise by SUPPORT, so its README should say this.

**37-16. A 32-bit digest decides that two saves are one.** `resolveSaves` treats equal `StateDigest`s as the same save (`save_record.dart:252`; FNV-1a 32 at `S/save/state_digest.dart:95`). A collision loses a run silently. Compare `step` as well, or say in CONTRACTS that the width belongs to each file and may widen.

**37-17. Component codecs throw `TypeError`.** They still read with `as num?` casts (for example `actor_components.dart:155-157`), so a hostile row throws `TypeError` out of restore rather than `SnapshotFormatException`. Also, `Storage.read` answers null on a permission error (`storage.dart:46-48`), so `SaveFile.read`'s "null only for absent" is not quite true.

## 3. What the rules see now

- **Section fixtures.** Every `F3dSection` and `ProjectSection` constant is read from a committed fixture's directory (`rules.dart:674-684`). Audit 29 §5's blind spot is closed.
- **Wire keys.** `_wireMessagesUnderTheKey` and the wire-base rule (`rules.dart:740-779, :4664`) hold top-level keys for `flutter3d_net` alone. Nested keys, and flame_multiplayer's and WebRTC's messages, are not in the snapshot (37-3).
- **Channel names and `MissingPluginException`** have rules (`detectors.dart:7115, :7136`).
- **Nothing reads a flag's meaning across containers.** That is how `.f3dproj` came to ignore safe-to-copy while CONTRACTS applies it to both (B).
- **Nothing holds a lighting-model word to one spelling across `.fmat`, `.f3d` and `.f3dproj`.** That is how the project kept `shaderName` (C).

## 4. What is good

- **The renames left the files alone.** Every renamed member that is serialised kept its key, and the commits say so (`786695497`: "Serialized keys are unchanged").
- **`.f3d` is now a container with every bit defined.** It has a capped and divided directory bound, a seeded fuzz test, `safeToCopy` honoured by `F3dWriter.carrying`, and an everything-fixture that a rule reads.
- **Decision 67 landed the way a format should change.** It is a v2, a mechanical lift (`engineWordFor`), an untouched v1 fixture, and plugin sections lifted at read.
- **The native snapshot is the strictest file in the repository.** It has committed bytes in both precisions, digests checked from C and Dart, and a failure message that forbids re-minting.
- **Replays refuse the wrong simulation in the playback itself.** A raw-tape constructor is named for tests.
