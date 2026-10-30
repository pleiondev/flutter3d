# 51. Impeller and Flutter GPU upstream, 2026-01-30 .. 2026-10-30, read against Flutter 3.47

*Read-only audit, 2026-10-30. Sources: `gh` over flutter/flutter (labels
`e: impeller`, `team-fluttergpu`, `flutter-gpu`, every commit under
`engine/src/flutter/lib/gpu`), `gh api compare` against the 3.47.x and
3.50.0-0.x tags, and `lib/gpu/lib/src/*.dart` fetched at `3.47.9` and at
`master`. The repository has no `team-impeller` or `team-gpu` label; the labels
above are the real ones.*

## Release facts this audit stands on

- **3.47.0 was tagged 2026-08-11. The latest patch is 3.47.9 (2026-10-29).**
  `flutter-3.47-candidate.0` branched from master at `6cbdfac0` on 2026-07-08.
  Every master PR merged up to that day is in 3.47; nothing merged after it is,
  unless it was cherry-picked.
- **Cherry-picks into 3.47 that matter here:** [#190684](https://github.com/flutter/flutter/pull/190684)
  (Flutter GPU switch for Linux and Windows release builds, 3.47.1 via #190872),
  [#190112](https://github.com/flutter/flutter/pull/190112) (impellerc crash on
  Unicode paths on Windows, 3.47.1 via #191276),
  [#191808](https://github.com/flutter/flutter/pull/191808) (PowerVR B-series
  back to GLES, 3.47.3 via #191903).
- **The 3.50 beta (3.50.0-0.3.pre) branched at `0e4dea42` on 2026-10-12.**
  Everything merged on master between 2026-07-08 and 2026-10-12 is in it.
- **Master only, in no pre-release yet:** compute ([#193805](https://github.com/flutter/flutter/pull/193805), 10-26),
  one pass at a time with `RenderPass.end()` ([#194167](https://github.com/flutter/flutter/pull/194167), 10-20),
  parallel GLES linking ([#194022](https://github.com/flutter/flutter/pull/194022)),
  the GLES sampler-state cache ([#193922](https://github.com/flutter/flutter/pull/193922)).
  On the quarterly rhythm these reach stable with 3.53, not 3.50.
- **The CI pin is 3.47.0, not 3.47.9.** The three cherry-picks above are not in
  what CI runs.

## What changed upstream, by area

Almost nothing landed between February and April ([#183986](https://github.com/flutter/flutter/pull/183986),
[#183428](https://github.com/flutter/flutter/pull/183428)). The work runs May to October.

### Breaking changes to the experimental API (all between 3.44 and 3.47)

- [#187192](https://github.com/flutter/flutter/pull/187192): vertex and index counts move from `bindVertexBuffer`/`bindIndexBuffer` to `draw(n)`/`drawIndexed(n)`.
- [#187716](https://github.com/flutter/flutter/pull/187716): `ShaderLibrary.fromAsset` returns a `Future`.
- [#187281](https://github.com/flutter/flutter/pull/187281): `texture.bytesPerTexel` becomes `format.bytesPerBlock`.
- [#187069](https://github.com/flutter/flutter/pull/187069): the `b10g10r10XR` formats go.
- [#187686](https://github.com/flutter/flutter/pull/187686) with [#186556](https://github.com/flutter/flutter/pull/186556): `TextureCoordinateSystem` goes; GLES offscreen targets are now top-down like Metal and Vulkan, flipped in the vertex stage. [#187316](https://github.com/flutter/flutter/pull/187316) adds `IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED` for shaders that must serve both.
- [#187289](https://github.com/flutter/flutter/pull/187289): `Texture.overwrite` is deprecated for `CommandBuffer.copyBufferToTexture`.

### Draw path and pipeline state

- **In 3.47:** instancing ([#186653](https://github.com/flutter/flutter/pull/186653), [#187359](https://github.com/flutter/flutter/pull/187359), [#187313](https://github.com/flutter/flutter/pull/187313)); custom vertex layouts and several vertex buffers ([#186310](https://github.com/flutter/flutter/pull/186310)); `setDepthWriteEnable(false)` finally works ([#188715](https://github.com/flutter/flutter/pull/188715)); Vulkan honours viewport x, y and depth range ([#185886](https://github.com/flutter/flutter/pull/185886)).
- **3.50 beta:** bind by cached reflection index ([#189820](https://github.com/flutter/flutter/pull/189820)), Dart errors for bad pipelines and a memoized per-draw pipeline ([#189899](https://github.com/flutter/flutter/pull/189899)), redundant state setters ignored ([#190379](https://github.com/flutter/flutter/pull/190379)). Together about 7-12% CPU at ~10k draws. Reusable binding sets, four slots, one call per material ([#190400](https://github.com/flutter/flutter/pull/190400)). GLES pass-state dedup ([#193427](https://github.com/flutter/flutter/pull/193427)).
- **Master:** `RenderPass.end()` and several render passes per command buffer on Metal ([#194167](https://github.com/flutter/flutter/pull/194167)).

### Textures, formats and render targets

- **In 3.47:** mip chains and per-(mip, slice) upload ([#185890](https://github.com/flutter/flutter/pull/185890), GLES [#186302](https://github.com/flutter/flutter/pull/186302)); sampling hand-uploaded mips ([#187729](https://github.com/flutter/flutter/pull/187729)); rendering into a mip level or cube face ([#187685](https://github.com/flutter/flutter/pull/187685), [#187470](https://github.com/flutter/flutter/pull/187470)); blits and texture-to-buffer copies in the command buffer ([#187289](https://github.com/flutter/flutter/pull/187289)); BC, ETC2, ASTC LDR and HDR with family queries ([#187077](https://github.com/flutter/flutter/pull/187077), [#187281](https://github.com/flutter/flutter/pull/187281), [#187715](https://github.com/flutter/flutter/pull/187715)); `r32Float` ([#187069](https://github.com/flutter/flutter/pull/187069)); anisotropy and `maxSamplerAnisotropy` ([#188056](https://github.com/flutter/flutter/pull/188056)); zero-copy `Texture.fromImage` ([#188605](https://github.com/flutter/flutter/pull/188605)); `GpuImageSurface` ([#187358](https://github.com/flutter/flutter/pull/187358)).
- **3.50 beta:** 2D texture arrays ([#188778](https://github.com/flutter/flutter/pull/188778) HAL, [#190036](https://github.com/flutter/flutter/pull/190036) Flutter GPU; false on GLES for now); Vulkan finally requests the compression features, so ETC2/ASTC/BC queries stop returning false on Vulkan ([#189303](https://github.com/flutter/flutter/pull/189303)); the Adreno mip workaround narrowed to blit-generated chains ([#190186](https://github.com/flutter/flutter/pull/190186)).

### Shaders and tooling

- **In 3.47:** `ShaderLibrary.fromBytes` and `reinitializeFromBytes` ([#188596](https://github.com/flutter/flutter/pull/188596)); in-place reload and shader hot reload ([#186793](https://github.com/flutter/flutter/pull/186793), [#187654](https://github.com/flutter/flutter/pull/187654)); `IMPELLER_TARGET_*` defines in bundles ([#187081](https://github.com/flutter/flutter/pull/187081)); a depfile in bundle mode ([#186341](https://github.com/flutter/flutter/pull/186341)); namespaced user entrypoints ([#186332](https://github.com/flutter/flutter/pull/186332)); GLES uniform metadata and block names ([#185879](https://github.com/flutter/flutter/pull/185879), [#186394](https://github.com/flutter/flutter/pull/186394)); bundle verification ([#188252](https://github.com/flutter/flutter/pull/188252), [#187878](https://github.com/flutter/flutter/pull/187878)).
- **3.50 beta:** impellerc warns on a fragment shader with samplers and an early return, which crashes ANGLE to D3D11 ([#191969](https://github.com/flutter/flutter/pull/191969)).
- **Master:** bundle format v3 with storage buffers and workgroup size ([#193805](https://github.com/flutter/flutter/pull/193805)).

### Compute

- **In 3.47, HAL only:** `ComputePass::Compute(x, y, z)` means workgroup counts everywhere and Metal honours `local_size` ([#188601](https://github.com/flutter/flutter/pull/188601)).
- **Master:** `createComputePipeline`, `ComputePass`, storage buffers, binding sets, `supportsCompute`, the compute limits, `minimumStorageBufferByteAlignment` ([#193805](https://github.com/flutter/flutter/pull/193805)). Throws on GLES.

### Correctness and threading

- **In 3.47:** the GLES buffer-upload race ([#187932](https://github.com/flutter/flutter/pull/187932)); GLES submit before the first frame ([#187293](https://github.com/flutter/flutter/pull/187293)); TextureGLES leaks ([#187216](https://github.com/flutter/flutter/pull/187216)); Pixel 10 compression exhaustion ([#187586](https://github.com/flutter/flutter/pull/187586)); the Vulkan fence crash ([#187761](https://github.com/flutter/flutter/pull/187761)).
- **3.50 beta:** Metal crash on dead-code-eliminated samplers and UBOs ([#190040](https://github.com/flutter/flutter/pull/190040)); the ANGLE combined texture-unit limit, which aborted skinned meshes on Windows ([#189332](https://github.com/flutter/flutter/pull/189332)); mutexes on the Metal pipeline maps and the sampler caches of all three backends, the UI-thread vs raster-thread crashes ([#193722](https://github.com/flutter/flutter/pull/193722), [#193738](https://github.com/flutter/flutter/pull/193738)); Mali texture rebinding ([#192158](https://github.com/flutter/flutter/pull/192158)); Impeller's own HostBuffer reuse only after GPU completion ([#188965](https://github.com/flutter/flutter/pull/188965)); Metal upload waits moved off the hot path ([#190445](https://github.com/flutter/flutter/pull/190445)).

### Embedders

- **In 3.47:** `--enable-flutter-gpu` reaches the Android engine ([#186298](https://github.com/flutter/flutter/pull/186298)). **3.47.1:** `fl_dart_project_set_enable_flutter_gpu` and `DartProject::set_enable_flutter_gpu` ([#190684](https://github.com/flutter/flutter/pull/190684)); without them a release desktop build cannot turn Flutter GPU on.

## 3.47 against master, at a glance

| Capability | 3.47.x | 3.50 beta | master |
|---|---|---|---|
| Instancing, vertex layouts, mips, render-to-mip/face, blits, compression API, anisotropy, `fromImage`, `fromBytes` | yes | yes | yes |
| Vulkan compressed formats report as supported | no | yes | yes |
| Cached reflection indices, memoized pipeline | no | yes | yes |
| Binding sets | no | yes | yes |
| 2D texture arrays | no | yes (not GLES) | yes |
| Metal DCE, ANGLE texture units, Adreno mips, thread races fixed | no | yes | yes |
| Several render passes per command buffer on Metal | no | no | yes |
| Compute, storage buffers | no | no | yes (not GLES) |
| Source mip/slice in texture-to-texture copy, base vertex, first index, indirect, blend constant, depth bias, write mask, timestamp queries, buffer read or map, dispose, device loss, debug labels, backend name, texture limits | no | no | no |

## What flutter3d already holds

**flutter3d_impeller already calls 3.47-only API.** `drawIndexed(count, instanceCount:)`,
`ShaderLibrary.fromBytes`, `Texture.fromImage`, `maxSamplerAnisotropy`,
`copyBufferToTexture` and `VertexLayout` all landed between 3.44 and 3.47
(`gpu_command_encoder.dart`, `gpu_loaded_shaders.dart`, `gpu_device.dart`,
`gpu_formats_geometry.dart`). The package cannot compile against flutter_gpu
3.44, so its declared `flutter: '>=3.44.0'` is not true for it today. The
`floor` job (`ci.yml:255`) runs analysis on 3.44.0; either it is red on this
package or the package is not in what it analyses. This needs checking before
any recommendation below, because SUPPORT.md's own rule ("the patch raises
`flutter3d_impeller`'s own Flutter floor") already says what to do: the
package's floor is 3.47.

**The run-time probe is the right mechanism and needs no change of shape.**
`FlutterGpuReach.probe` (`gpu_upstream.dart`) already asks by dynamic call
for `supportsCompute`, `doesSupportTextureArrays` and `TextureType.texture2DArray`,
and puts the answers in `upstreamFeatures`, never in `features`. Everything in
part (c) below extends that probe.

**Three references are stale.** `flutter3d_hardware/lib/src/compute.dart:10`
(#188480, #188474), `compute_placement.dart:52` (#188474) and
`flutter3d_impeller/CHANGELOG.md:298` (#188480). #188474 is still the open
compute umbrella; the PR that delivers compute is #193805. #188480 should be
replaced by #193805.

**Texture arrays are not in 3.47.** #190036 merged 2026-09-24, eleven weeks
after the cut, and was not cherry-picked. The code's assumption is correct.

## Recommendations

Priority: P1 do before 1.0, P2 soon after, P3 when convenient. Effort: S under
a day, M a few days, L a week or more.

### (a) Adopt now on 3.47

**A1. Pin CI to the newest 3.47 patch, and name the patch floor for desktop.** P1, S.
- *What:* move CI from 3.47.0 to 3.47.9 (`ci.yml`, `SUPPORT.md:403`). Say in
  SUPPORT that Linux and Windows release builds need 3.47.1+ and
  `fl_dart_project_set_enable_flutter_gpu(project, TRUE)` /
  `DartProject::set_enable_flutter_gpu(true)` in the runner; put the call in
  the desktop templates and examples.
- *Detect:* nothing at run time; this is a build fact. A release desktop build
  without it fails at `GpuContext` creation, which the device already reports.
- *Unlocks:* shipping release builds on Linux and Windows at all (#190871 is
  the user-facing report). Also impellerc on non-ASCII paths on Windows, and
  PowerVR B-series devices on GLES instead of a broken Vulkan.
- *Risk:* none; same minor.

**A2. Implement `uniformBuffers` with `bindUniform(slot, BufferView)` over a DeviceBuffer.** P1, S.
- *What:* `RenderPass.bindUniform` in 3.47 takes any `BufferView`; it routes
  through `DeviceBuffer._bindAsUniform` and does not care whether the view came
  from a `HostBuffer`. Add the `bindUniformBuffer` override in
  `gpu_command_encoder.dart` next to the emplace path at line 826, check the
  offset against `minimumUniformByteAlignment`, and list `uniformBuffers` in
  `features` (`flutter3d_hardware/lib/src/capabilities.dart:674-681`, HAL.md
  table).
- *Detect:* none needed; the call has existed since before 3.44.
- *Unlocks:* persistent per-material and per-light UBOs without re-emplacing
  every frame, so less HostBuffer traffic and fewer crossings of the leaky
  block boundary (B3). One more conformance row passes.
- *Risk:* low. The buffer must be `hostVisible` to be written with `overwrite`;
  a `devicePrivate` buffer filled by `copyBufferToTexture` cannot be, so write
  through a host-visible one.

**A3. Raise `flutter3d_impeller`'s floor to 3.47, as a patch-level exception SUPPORT already allows.** P1, S.
- *What:* set `flutter: '>=3.47.0'` in `packages/flutter3d_impeller/pubspec.yaml`,
  note it in its CHANGELOG, and leave every other package at 3.44. Either keep
  the 3.44 `floor` job for the rest and exclude this package explicitly, or
  move the whole workspace (decision D1).
- *Unlocks:* honesty about what compiles; lets A2, A4 and A5 use 3.47 API
  without shims.
- *Risk:* a structure rule holds every package on the same floor; it needs a
  named exception for this one package.

**A4. Lift the texture-to-texture destination restriction only where upstream allows it, and say why the rest stays.** P3, S.
- *What:* in 3.47 and on master, `TextureDestinationRegion._validate` refuses
  any non-zero mip or slice on either side, so flutter3d's "level 0, slice 0"
  refusal in `gpu_transfer_encoder.dart` is upstream's rule, not ours. Keep it,
  and point the refusal text at an upstream issue (D-list, E6).
- *Unlocks:* nothing yet; prevents a well-meant change that would throw.

**A5. Fence the 3.47 bugs that crash, since their fixes are 3.50.** P1, M.
- *Metal, dead-code-eliminated resources (#190040).* On 3.47 a fragment sampler
  or UBO that the compiler removes crashes the AGX driver in
  `setFragmentTexture`. Add a check at bundle build
  (`shader_bundle_build.dart`): read impellerc's reflection for every stage and
  fail the build when a declared sampler or block has no Metal binding. A
  structure rule over `lib/*.glsl` is the cheaper half.
- *ANGLE/D3D11, combined texture units (#189332).* On GLES report
  `maxSampledTexturesPerShaderStage` so vertex plus fragment stay within 16, and
  have the skinning path that samples in the vertex stage count against it
  (`gpu_capabilities.dart:207-279`).
- *Windows, early return with samplers (#191969, #190809).* Add a structure
  rule that rejects a fragment shader with both a `sampler` and a `return`
  before the end of `main`. impellerc only warns from 3.50.
- *Thread races (#193722, #193738).* flutter_gpu looks pipelines and samplers
  up on the UI thread while Impeller's raster thread inserts. flutter3d cannot
  remove the race, but can shrink the window: build every pipeline at load,
  not at the first draw (GLES links lazily anyway, `gpu_pipeline.dart`), and
  keep the set of distinct `SamplerOptions` small and fixed so the cache stops
  growing after warm-up. SUPPORT should name the crash and 3.50 as its fix.
- *Unlocks:* the three crash classes users would otherwise meet first on
  3.47: Metal on a shader variant with an unused input, skinned meshes on
  Windows, AA-ish shaders on Windows.
- *Risk:* the bundle check reads impellerc reflection, whose format moves with
  the SDK; it is already tied to the SDK token.

**A6. Treat Vulkan compressed textures as absent on 3.47, on purpose.** P2, S.
- *What:* on 3.47 Vulkan never enabled `textureCompressionETC2/ASTC_LDR/BC`, so
  `doesSupportTextureCompression` answers false (#189303). Make sure the KTX2
  path transcodes to RGBA8 there instead of to a format the probe-by-allocation
  path might accept, and say so in SUPPORT next to the format table
  (`gpu_capabilities.dart:297-449`).
- *Unlocks:* predictable memory on Android Vulkan; on 3.50 the same code starts
  getting ASTC/ETC2 with no change.

**A7. Use `IMPELLER_TARGET_*` defines where shaders branch per backend.** P3, S.
- *What:* bundles get `IMPELLER_TARGET_OPENGLES` and friends since #187081. The
  vertex-index attribute (`gpu_vertex_index.dart`) still has to be in the layout
  on GLES, but the shader side can read `gl_VertexIndex` on Metal and Vulkan
  and the attribute only under `IMPELLER_TARGET_OPENGLES`, instead of feeding
  the attribute everywhere.
- *Unlocks:* one fewer vertex stream on Metal and Vulkan for effects that need
  the index.

### (b) Upstream fixes that let flutter3d drop a workaround

**B1. On 3.47: nothing to drop that is not already dropped.** The 3.47 fixes
flutter3d leans on (`setDepthWriteEnable`, hand-uploaded mips, the Vulkan
viewport, GLES uniforms, the GLES Y-flip) are already used without workarounds;
`flutter3d_impeller/lib` names neither `coordinateSystem` nor
`IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED`. A manual GLES UV flip inside the
shaders was not searched for and is worth one `rg` before 1.0.

**B2. On 3.50: delete the crash fences of A5 behind the SDK token.** P2, S.
When the floor reaches 3.50, the bundle check for DCE'd resources (#190040), the
16-unit cap (#189332), the Adreno caveat (#190186), and the race note
(#193722, #193738) can go. Keep the early-return rule: #191969 only warns.

**B3. HostBuffer: both workarounds wait on our own #192398, which is still open.** P1 to chase, S.
`host_buffer_grid.dart` and the HostBuffer recreation in `gpu_device.dart:436-484`
work around #186526 (emplace can return a range past the block end; the
overflow branch also returns a view of `blockLengthInBytes`, not of the write)
and #192392 (a crossing allocates a new block every frame and never reuses
it). The Dart `HostBuffer` on master is unchanged in both respects; only the
alignment changed. Rebase #192398 onto master, and ping once. Separately, the
Dart `HostBuffer` still assumes four frames in flight; Impeller fixed the same
assumption in its own C++ HostBuffer (#188965) because heavy macOS workloads
overran it. flutter3d's grid makes it more likely to cross blocks, not less;
note the hazard and file it with #192398 (E2).

**B4. On 3.50: cached slots and binding sets make part of `gpu_uniform_layout.dart` redundant.** P3, M.
#189820 caches the reflection index inside `UniformSlot`; flutter3d's own
per-stage slot cache stays correct but stops buying anything. Keep it until the
floor moves; then bind materials with `createBindingSet` / `bindSet` (C2).

**B5. On 3.53 (master today): drop one-command-buffer-per-pass.** P2, M.
With #194167 a command buffer records passes one after another and Metal is no
longer limited to one. If the frame graph submits one command buffer per pass
to avoid #191829, it can submit one per frame. Detect with a dynamic check for
`RenderPass.end`.

### (c) Prepare for 3.50 behind run-time detection

The single floor stays as decided: these are probed with `FlutterGpuReach`,
reported in `upstreamFeatures`, and moved into `features` only when the floor
carries them.

**C1. Texture arrays (#190036, 3.50 beta).** P1, M. Extend the probe to
`createTexture(..., layerCount:)`; when present, report `maxTextureArrayLayers`
from the device (or a conservative 256 until #195224 gives a number), allow
`ColorAttachment.slice` into a layer, and list `textureArrays`. False on GLES.
*Unlocks:* shadow cascades and decals in one texture, terrain splat layers,
and XR eyes as two layers, which is the prerequisite for multiview (ROADMAP 1.1).

**C2. Binding sets (#190400, 3.50 beta).** P2, M. Probe
`GpuContext.createBindingSet`. Build one set per material at upload and bind it
with `bindSet`; keep the per-binding path for GLES-only gaps and for 3.47.
*Unlocks:* CPU time on scenes with many draws; the upstream numbers are 7-12%
from #189820 alone, more with sets.

**C3. Compute and storage buffers (#193805, master).** P2, L. The probe already
asks for `supportsCompute`. Add `maxComputeWorkgroupSize`, `maxComputeWorkgroupCount`,
`maxComputeSharedMemorySizeInBytes` and `minimumStorageBufferByteAlignment` to
it, and prepare the bundle builder for format v3 (storage buffers, workgroup
size). Do not plan for it on 3.50: it is in no 3.50 pre-release. False on GLES.
*Unlocks:* GPU splat sorting, GPU culling, particles, and the path to
virtualized geometry, all of which go to the wgpu sidecar today.

**C4. `RenderPass.end` (#194167, master).** P3, S. Probe the method, see B5.

**C5. Vulkan compression (#189303, 3.50 beta).** P3, S. Nothing to code; A6's
fallback stops triggering. Add a golden on Android Vulkan once 3.50 is in CI.

### (d) Upstream gaps still open: file or track

Already filed by us and open (`doc/upstream.md`): #192392 / PR #192398
(HostBuffer), #192397 / PR #192475 (blend constant), #192538 / PR #192539
(Vulkan framebuffer cache keyed on colour), #192535 / PR #192536 (depth-only
target), #192396 (bindings survive `bindPipeline`), #192449 (sample depth).

Filed by others, open, and worth linking from flutter3d's refusals:

| Gap in flutter3d | Upstream | Priority |
|---|---|---|
| No dispose for Texture/DeviceBuffer (SUPPORT.md:430 says "to be filed") | [#191867](https://github.com/flutter/flutter/issues/191867) | P1: link it now, do not file a duplicate |
| Indirect draw | [#190398](https://github.com/flutter/flutter/issues/190398) | P2 track |
| Timestamp queries (`gpuTimings` is CPU time) | [#190404](https://github.com/flutter/flutter/issues/190404) | P2 track |
| Readback (`copyTextureToBuffer` lands in an unreadable buffer) | [#193870](https://github.com/flutter/flutter/issues/193870) | P1 track |
| Buffer-to-buffer copy | [#193376](https://github.com/flutter/flutter/issues/193376) | P2 track |
| Texture size limits (hard-coded 8192/4096) | [#195224](https://github.com/flutter/flutter/issues/195224) | P2 track |
| GLSL ES 3.00 bundle variant (would end the `f3d_vertex_index` attribute and give `gl_FragDepth` on GLES 3) | [#193370](https://github.com/flutter/flutter/issues/193370) | P1 track |
| Two colour attachments abort on GLES (why MRT is inferred, not probed) | [#194171](https://github.com/flutter/flutter/issues/194171) | P1 track |
| Every colour attachment gets attachment 0's format | [#194154](https://github.com/flutter/flutter/issues/194154) | P1: check flutter3d's MRT with mixed formats on Metal/Vulkan |
| Vulkan uploads visible only to the fragment stage (vertex-stage texture fetch, skinning) | [#193371](https://github.com/flutter/flutter/issues/193371) | P1 track |
| Vulkan `LoadAction.load` clears after an earlier clear pass | [#193804](https://github.com/flutter/flutter/issues/193804) | P2 track |
| Adreno device loss when a depth pass is sampled by the next pass in one command buffer | [#195250](https://github.com/flutter/flutter/issues/195250) | P2 track |
| GLES pipeline map unlocked (the Metal twin is fixed) | [#193745](https://github.com/flutter/flutter/issues/193745) | P1 track |
| Pipeline warm-up crash on Android GLES; deadlock with no onscreen surface | [#191866](https://github.com/flutter/flutter/issues/191866), [#193890](https://github.com/flutter/flutter/issues/193890) | P2 track |
| Async pipeline creation | [#194118](https://github.com/flutter/flutter/issues/194118) | P2 track |
| Push constants | [#190403](https://github.com/flutter/flutter/issues/190403) | P3 track |
| 3D textures, r16 formats | [#195222](https://github.com/flutter/flutter/issues/195222), [#195223](https://github.com/flutter/flutter/issues/195223) | P3 track |
| `defaultColorFormat` is `unknown` with wide gamut on Metal | [#194156](https://github.com/flutter/flutter/issues/194156) | P2 track |
| `DeviceBuffer.flush()` default flushes SIZE_MAX | [#194152](https://github.com/flutter/flutter/issues/194152) | P2: always pass a range |
| `GpuImageSurface` pool never shrinks | [#193775](https://github.com/flutter/flutter/issues/193775) | P3, only if we adopt the surface |

Not filed by anyone that I found, and worth filing as small, separate issues
(the ledger's rule: crash reports move, capability requests do not, so lead
each with the concrete failure flutter3d hits):

- **E1. Device-lost signal** on `GpuContext`. P2. Ties to SUPPORT.md:439.
- **E2. Dart `HostBuffer` assumes four frames in flight**, the twin of #188965. P2. Attach to #192398.
- **E3. Backend identity** (`GpuContext.backend`). P2. flutter3d infers GLES from `doesSupportFramebufferRenderMipmap` in at least four places.
- **E4. Fixed-function gaps as one issue:** depth bias, colour write mask, min/max blend, dual-source, alpha-to-coverage, sample mask, `depthReadOnly`. P3.
- **E5. Sampler compare, LOD clamp, border colour** in `SamplerOptions`. P2: compare samplers are what shadow PCF needs once #192449 lands.
- **E6. Source and destination mip/slice in `copyTextureToTexture`**, and `firstIndex` / `baseVertex` / `firstInstance` on `drawIndexed`. P3.
- **E7. Debug labels and groups** on passes and command buffers. P3.

## Floor decisions for Dmitrii

1. **`flutter3d_impeller` already needs 3.47.** Raise its floor alone (SUPPORT's
   exception) or the whole workspace. Recommended: the package alone now, the
   workspace when 3.50 stable is taken into CI.
2. **Which 3.47 patch.** Recommended: CI on 3.47.9, SUPPORT naming 3.47.1 as the
   least patch for desktop release builds.
3. **3.50 adoption.** Recommended: texture arrays and binding sets behind the
   probe in 1.x minors; the floor moves to 3.50 in the first minor after 3.50
   stable lands in CI.
4. **Compute on Impeller.** Recommended: keep the wgpu sidecar as the compute
   path through 3.50; plan for Impeller compute at the 3.53 floor.
