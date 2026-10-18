# Compute in the hardware layer, rechecked (branch 1.0.0, 2026-10-18)

Agent notes for step 4.3.6. I read the code and changed none of it. Every line reference is against `c4961e843`. This repeats audit 27 (`27-hal-compute.md`, against `9f4312f64`) and measures the tree against decisions 99–110 and 144 of the readiness review, and against the 4.3P row and the decisions of 2026-10-17 in the plan.

## Verdict

4.3E did what decisions 99–107 asked. Of audit 27's thirteen SHOULD findings, nine are fixed, three are partly fixed and one is still open. The requirement replaced the placement (`ComputeRequirement`, `ComputeNeeds`, HAL.md:745-755, 812-818). The CPU keeps queue order. Fallbacks are reported. The portable profile is enforced at placement. `FrameCompute` owns and disposes what it opens. Material compute goes through the rule. The performance list is in. Each of these has a structure rule or a test behind it.

What 4.3P added on top, `ComputePlacement.nativeSimd` and `NativeLanes`, is where the new problems are. I found **three blockers**:

- The bit-exact promise is false for `sin`, `cos` and `pow`. The CPU executor computes them with `dart:math`, which differs between the VM, dart2js, wasm and the operating systems' libm. HAL.md, the kernel guide and the requirement's dartdoc all say the opposite. Fixing it after 1.0 changes the bytes of a bit-exact run.
- `FrameCompute.placeHosted` answers `null` both for "the host code runs it" and for "the native lanes run it". It drops `passedOver` in both cases. Its caller has to redo the rule to find out which one runs. The return type freezes with 1.0.
- `KernelLiquid.native` is a public static that hands anyone the lanes without asking the hardware layer. That is the choice HAL.md says nothing above the layer can make, and the placement rule does not see it.

All three are small changes in about six files.

**Open questions from the brief, answered.**
- *Kernels on WebGPU.* The four conformance kernels and the tolerance kernels run there. Workloads run there through `WorkloadStep`, but no browser test covers that path (S10 is still open).
- *The liquids on WebGPU.* They never run there. `FluidSolver` steps synchronously, so `placeKernelLiquid` requires `synchronousReadback` (`liquid_kernel_placement.dart:54-60`), which WebGPU does not have.
- *The liquids on the sidecar.* They run there when the run is not bit-exact and the app registered it. The rule tries the sidecar ahead of the lanes, so each of the six loops pays a blocking readback.
- *Who uses the placed liquid at all.* No production world does. `placeKernelLiquid` is called only from tests. Worlds get `NativeLiquid` (`native_physics.dart:104`) or `DartFluid`. The plan's 4.3P sentence "so `deterministic` gets the portable CPU kernel's bytes on every target" therefore describes an opt-in that nothing opts into (N5).

| # | Blocker | Fix | Files |
|---|---|---|---|
| B1 | The Dart translation computes `sin`, `cos` and `pow` with `dart:math` (`kernel_dart.dart:604, 622-623`). `bitExact` says these are "computed the one way every machine computes them" on that translation (`compute_requirement.dart:39-45`, HAL.md:748-751, `docs/kernels.md:100-105`, `kernel_tolerance_checks.dart:5-7`). The VM, dart2js and wasm do not compute them the same way: the readiness review §2.1 item 2 is the same hole. | Use `Portable.sin`, `Portable.cos` and `Portable.pow` from `flutter3d_foundation` (the shaders package already depends on it) before rounding to f32. Pin the translation's bytes with a fixture of hex results run on the VM and in the browser. | `flutter3d_shaders/lib/src/kernel/kernel_dart.dart`, its test, a conformance fixture |
| B2 | `placeHosted` returns `Future<PlacedWork<T>?>` (`compute_placement.dart:679-718`). `null` means either the host code or the lanes, and carries no `passedOver`. The fallback report names "its own host code" when work has both host code and lanes, while the doc says the lanes run (`:704-711` against `:669-676`). The liquid re-derives the rule's answer from `profile.isBitExact` (`liquid_kernel_placement.dart:76-81`, `liquid_kernels.dart:426`). | Return a non-null `final class HostedWork<T>`: `site` (null off device), `onLanes`, `loaded`, `passedOver`. That is an outcome, not a placement, as `ComputeSite` is. Fix the report string, update the three callers, and update HAL.md:738-741. | `flutter3d_hardware/lib/src/compute_placement.dart`, `HAL.md`; `flutter3d_core/…/compute_step.dart:483-501`; `material_kernel.dart:159-166`; `flutter3d_effects/lib/src/liquid_kernel_placement.dart` |
| B3 | `KernelLiquid.native({profile})` is public and exported (`liquid_kernels.dart:419-433`, `flutter3d_physics_native.dart:14`). It gives the lanes to anyone who calls it, ahead of every GPU, without `FrameCompute`. HAL.md:731-733 freezes that this cannot happen, and `_placementBehindHardware` matches only names (`rules.dart:4738-4742`). Removing it after 1.0 is a break. | Take it out of the public surface. Either build the lanes from B2's answer (`KernelLiquid.onLanes(HostedWork)`) or mark the constructor `@internal` for `flutter3d_effects`. Add `KernelLiquid.native` to the rule's names, with a negative fixture. | `flutter3d_physics_native/lib/src/liquid_kernels.dart`, `liquid_kernel_placement.dart`, `tool/structure/rules.dart`, a detector fixture |

## 1. Audit 27's findings today

| 27 | Finding | Status | Evidence at `c4961e843` |
|---|---|---|---|
| S1 | Writes and dispatches reach the CPU in another order | **Fixed** | `_Recorder` holds writes and flushes them before the first dispatch (`compute_step.dart:800-903`). The CPU encoder runs dispatches at `submit` (`cpu_compute_encoder.dart:17-18, 262`). The rule is written for every encoder (`compute.dart:13-18`, HAL.md:682-692). |
| S2 | Compute devices and pipeline caches never disposed | **Fixed** (one new leak, N3) | `FrameCompute.dispose` releases `cached` and disposes the sidecar and CPU executors. It is called on loss (`compute_placement.dart:611-621, 864-886`), and every backend emits `DeviceLoss` on dispose. `WorkloadStep` keeps its kernels and pipelines in `frame.cached` (`compute_step.dart:446-465`). `_noStaticComputeCaches` holds the files to this (`rules.dart:4932`). |
| S3 | Silent CPU fallback | **Fixed** | `PassedOver`, `ComputeFallback`, `ComputeFallbackError`, `FrameCompute.strict`, the timeline event and the log line (`compute_placement.dart:440-519, 588-608, 754-771`). |
| S4 | Material compute and splat sort bypass the rule | **Fixed** | `MaterialComputeKernel.place` goes through `placeHosted(hasHost: true)` with the bake as host code (`material_kernel.dart:149-166`). The splat sort goes through `placeOnFrame`, frame device only by design, and its header says so (`splat_sort_gpu.dart:18-26`). The pass rule is `_computePassesBehindHardware` (`rules.dart:4864`). |
| S5 | Portable limits not enforced | **Fixed** | `PortableComputeProfile` (128 invocations, 8 buffers) is applied per device through `ComputeNeeds.unmetOn` (`compute_requirement.dart:121-137, 213-258`). `checkStorageBinding` and `checkDispatch` run in every encoder, held by `_computeEncodersCheck` (`rules.dart:5001`). The sidecar's limits are explained as WebGPU's defaults (HAL.md:806-810, `wgpu_device.dart:207-221`). See N8 for the parser's 256. |
| S6 | Per-frame allocations in WebGPU compute | **Fixed** | Uniforms go through the device's ring (`webgpu_compute.dart:528`). Readback goes through `WebGpuStagingPool` (`:829-860`). |
| S7 | Sidecar readback synchronous | **Fixed** | Async map polled on later turns, a staging pool and a bind-group cache (`wgpu_device.dart:11-17`, `f3d_wgpu.c:801-857`). The error scope remains only around kernel creation (`f3d_wgpu.c:712, 785`). |
| S8 | No kernel guide or sample | **Fixed** | `docs/kernels.md`; `HeatGlow` in `examples/outside_plugin/lib/outside_plugin.dart`; `FakeBackend(compute: true)` (`testing_fake_compute.dart`); rule `_kernelGuideAndSample`. Doc errors in N7. |
| S9 | Sidecar validation loose | **Partly fixed** | `_drawsNothing` is now a typed `refuseResource` (`wgpu_device.dart:253-263`). Still open: `createBuffer` never calls `descriptor.checkFeatures`, so it accepts `indirect` and `vertex` (`:516-538`; WebGPU and the CPU call it at `webgpu_device.dart:2459`, `cpu_device.dart:1182`). `bindStorageTexture` still ignores `access` and `mipLevel` while the device does not list `readWriteStorageTextures` (`:1053-1072`). |
| S10 | Test gaps; `standInForGpu` public | **Partly fixed** | The knob moved to `flutter3d_cpu/testing.dart:111-120`, with rule `_testKnobsInTesting`. Indirect dispatch is now compared byte for byte (`output_resource_checks.dart:238-276`). Still missing: a `WorkloadStep` test in a browser (no WebGPU test names a workload), a conformance check for atomics, and one for compute writing an index or indirect buffer that a draw then reads. |
| S11 | Determinism needs a policy | **Fixed in shape, wrong in one fact** | `ComputeRequirement.bitExact`, `kernelTolerances` and `kernelToleranceChecks` exist, and HAL.md:812-818 is reworded. But B1: the Dart translation is not the same on every machine for `sin`, `cos` and `pow`. |
| S12 | Workload texture bindings fail differently per backend | **Open** | `_Recorder.flush` still binds only `buffer` bindings (`compute_step.dart:896-899`), and nothing refuses a workload kernel that declares `texture` or `image`. The sidecar throws `StateError` at dispatch (`wgpu_device.dart:1080-1087`). WebGPU reports a validation error later. |
| S13 | Stale words | **Partly fixed** | `compute.dart:1-18` is corrected and states the visibility rule, and the splat header is corrected. Still stale: `webgpu_compute.dart:5-9` says no stage declares textures, but kernel stages do. |

**LATER items.** L1–L4 (kernel language 3, per-binding formats, a public `atomic`, f16 and subgroups) are D65, rc.2. `KernelBinding.textureFormat` is still fixed to rgba8 (`compute_kernel.dart:191`), and the public binding still has no `atomic`. L5: `bindUniformBuffer` landed on `PassEncoder` (`command_encoder.dart:629`) but not on `ComputeEncoder`. Adding it with a refusing default goes with kernel language 3. L6–L9 are unchanged and additive.

## 2. Backend × compute feature, the rows that moved

The table in audit 27 §2 stands except for these rows.

| Feature | WebGPU | CPU | wgpu sidecar |
|---|---|---|---|
| Range binding, offset alignment | checked | **checked** (`checkStorageBinding`) | **checked** |
| Dispatch size | **checked** (`checkDispatch`) | **checked** | **checked** |
| `readBuffer` | async, pooled staging | sync | **async map**, pooled; `readBufferSync` waits |
| Buffer usage checked at `createBuffer` | Y | Y | **no** (S9) |
| Storage texture `access` / mip | Y | Y | **ignored** (S9) |
| Tolerance kernels (`/`, `sqrt`, `sin`, `cos`, `pow`) | in `computeChecks` | identical by construction | in `computeChecks` (`sidecar_test.dart`) |
| Native lanes (`nativeSimd`) | — | — | — (native CPU only, via `NativeLanes`; never in the browser) |
| Registered by the default app | (drawing device) | native only (`backend_native.dart:50`) | not registered (opt-in `registerWgpuSidecar`) |

## 3. New findings

### BLOCKER

B1–B3 above.

### RC2 (additive)

**R1. The default web registry has no CPU executor.** `platformDevices()` on the web registers WebGL2 and WebGPU but no `cpuComputeDevice` (`flutter3d_app/lib/src/backend_web.dart:91-110`), so the rule's "then the CPU, which every machine has" (`compute_placement.dart:43-46`) is not true there. On a WebGL2 frame every `ComputeStep` is unsupported. On a WebGPU frame, a `bitExact` step whose kernels divide is refused outright, because its only exact executor is missing. *Fix:* register the CPU compute device in `backend_web.dart` behind the same kind of define as WebGPU, with its byte cost measured. Otherwise, say in HAL.md and SUPPORT that the web has no CPU executor by default.

**R2. A refusal for an unmet requirement says "its kernel did not load there".** When every device is passed over by `ComputeNeeds.unmetOn`, `executors.place` gives `kernelRefused` (`compute_placement.dart:319-321`). Nothing was loaded. *Fix:* add `ComputeRefusalReason.requirementUnmet` (the set is open) and give it when every candidate was passed over unasked.

**R3. A `NativeLanes` has no way in through `ComputeWorkload`.** Only a direct `placeHosted` call can bring lanes. `WorkloadStep` passes none (`compute_step.dart:485-490`), and `ComputeWorkload` has no member for them (`compute_workload.dart:160-220`), although `NativeLanes` says "any work may bring lanes" (`compute_requirement.dart:178`). *Fix:* add `NativeLanes? get lanes => null` to `ComputeWorkload`, and have `WorkloadStep` pass it on.

**R4. `ComputePlacementRequest` cannot state requirements.** `placeComputeRequest` places with `kernelNeeds(request.kernels)` and no requirements (`compute_step.dart:308-382`). A frame-graph node that is not a `ComputeStep` cannot ask for `bitExact` or `beyondPortableProfile`. *Fix:* add an optional `requirements` field (default empty) that is part of `==`.

**R5. Hand-written `ComputeNeeds`.** `kernelNeeds` is hidden from `flutter3d_core`'s export (`flutter3d_core.dart:93-98`). The liquid therefore writes `invocationsPerWorkgroup: 64, storageBuffersPerStage: 7, inexactOperations: {'/', 'sqrt'}` by hand (`liquid_kernel_placement.dart:67-74`), and that drifts as soon as a kernel changes. *Fix:* export a `ComputeNeeds.ofKernels(kernels, requirements)` from `flutter3d_shaders/kernel.dart` (or the core facade) and use it in the liquid.

**R6. The placed liquid keeps pipelines and buffers that nothing releases.** `_KernelLoops` holds `_buffers` and `_pipelines` (`liquid_kernel_placement.dart:126-128`), outside `FrameCompute.cached`. `KernelLiquid` has no `dispose`. After `FrameCompute.dispose` closes the sidecar, the next step throws "the wgpu sidecar was disposed". This is decision 104 again, for the one piece of compute that bypasses `cached`. *Fix:* load the bundle and pipelines through `compute.cached(...)` and add `FluidSolver.dispose()` with an empty default body.

**R7. A sidecar beats the lanes for work that reads back every call.** The rule puts GPUs ahead of the lanes (`compute_placement.dart:687-693`), so with `registerWgpuSidecar` a non-bit-exact liquid pays six blocking `readBufferSync` calls each substep (`liquid_kernel_placement.dart:185-188`). `site/content/core/liquids.md:121` says that "a native executor takes them instead". *Fix:* add a requirement such as `ComputeRequirement.sameTurn` (open set) that passes over devices beside the frame for work that reads back synchronously. Correct the liquids page.

**R8. A `MaskedDevice` loses the frame's compute.** `FrameCompute.of(mask)` is a fresh instance keyed on the mask, while the registry attached compute to `inner` (`masked_device.dart:107-178`; `compute_placement.dart:577-578`). Masking `compute` to exercise the CPU fallback therefore gives `noExecutor` unless the test calls `DeviceRegistry.adopt(mask)`. *Fix:* document `adopt` in the mask's dartdoc and HAL.md, or have `FrameCompute.of` look through a mask to `inner`'s executors.

**R9. S9, S10 and S12 leftovers.** Call `descriptor.checkFeatures` and refuse `readWrite` and `mipLevel != 0` in the sidecar (`wgpu_device.dart:516, 1053`). Add a browser `WorkloadStep` test, an atomics check and a compute-to-draw check to `flutter3d_conformance`. Refuse a workload kernel that declares a `texture` or `image` when `WorkloadStep` parses it.

**R10. `addComputeDevice` takes any placement.** `ComputePlacement.device` or `nativeSimd` is stored and then never opened (`device_registry.dart:443-451, 480-484`). *Fix:* assert `sidecar` or `cpu`, and refuse others with an `ArgumentError` naming them.

### NOTE

**N1. `values` and the try order disagree, and the frozen sentence omits the fourth value.** `ComputePlacement`'s class doc says `values` "is also the order a step is placed in" (`compute_placement.dart:43-46`), but `nativeSimd` is last in `values` and is tried before `cpu` (`:72, 79-87`). HAL.md:812-818 freezes "the placement order of the three existing values" and says nothing of where `nativeSimd` stands, against host code or the CPU executor. *Fix:* correct the class doc. State in the frozen paragraph that the lanes come after the GPUs, ahead of the CPU executor and ahead of host code.

**N2. Two names for the lanes.** `KernelLiquid.nativeBackend` is `'its own host code'` (`liquid_kernels.dart:436`), while the rule's report says `'its native lanes (nativeSimd)'` (`compute_placement.dart:709`). *Fix:* make it `'its native lanes'`.

**N3. A dead refusal reason.** `ComputeRefusalReason.placementUnavailable` is "never given" (`compute_placement.dart:146-150`). It is published in 1.0.0-rc.1, so keep it, but mark it `@Deprecated` with versions under the deprecation rule.

**N4. Stale words.**
- `compute_kernel.dart:24-26` says placement is "decided per frame"; it is decided at `prepare`.
- `compute_workload.dart:8` says the workload's kernels are `kernel 1`.
- `webgpu_compute.dart:5-9` (S13).
- `kernel_tolerance_checks.dart:5-7` says the Dart translation "computes every operation one way on every machine" (B1).

**N5. 4.3P's own records disagree with the tree.**
- `1.0-progress.json:78` still says `4.3P` is `todo`, although its commits are in (`fd7e4fa41`, `58749ab00`, `460c34755`, …).
- The plan row and the liquids page say the liquids run "through the compute placement", but no `lib/` calls `placeKernelLiquid`. The showcase picks `NativeLiquid` or `DartFluid` directly (`apps/flutter3d_showcase/lib/pages/physics_particles/liquids.dart:98-112`).
- *Fix:* mark the row done. Either wire `placeKernelLiquid` into one shipped path (the chemistry bench) or say on the liquids page that it is opt-in.
- Also note that the solver is placed against a drawing device's `FrameCompute`, which a simulation in `SimulationPlacement.isolate` does not have.

**N6. The material language promises 256 invocations.** `material-language.md:214` and `material_parser.dart:1316-1337` allow 256, and `kernel_parser.dart:461-464` allows 256. The portable profile is 128, and a `.f3dmat compute` stage has no way to declare `beyondPortableProfile`. A 16×16 stage therefore parses, is passed over on every GPU, and bakes on the host. *Fix:* say so on the page. Have the material compiler warn past 128. Kernel language 3 can lower the cap.

**N7. Errors in `docs/kernels.md`.**
- `:29-31` says a source without `kernel <N>` "is read as the current version". `kernel_version.dart` says version 1 (`kernelLanguageFirstVersion`).
- The page does not mention `NativeLanes`.
- `:100-105` repeats B1's claim.

**N8. A frame-device kernel can exceed the portable profile with no requirement.** `placeOnFrame` asks nothing of `ComputeNeeds`. The splat sort's stages are GLSL and not subject to the profile, which is fine today. When they move to the kernel language (decision 109), route them through `ComputeNeeds` too.

## 4. What is good

- **The requirement is a fact, not a choice.** `ComputeNeeds.unmetOn` passes a device over with a sentence and never loads work there (`compute_requirement.dart:121-137`, `compute_placement.dart:724-752`). `computePlacementOf` stays in `testing.dart`.
- **Queue semantics are written once and held on every executor**, by the recorder and by the CPU encoder running its dispatches at `submit`.
- **Fallback is visible three ways and strict where it should be.** A `CapabilityException` still falls back quietly, which is the right line between a machine's answer and a bug.
- **Ownership is done properly.** One `Expando` keyed by device is the only static, it is listed with its reason (`rules.dart:4914-4918`), and its values are released through `cached`'s `release`.
- **Four structure rules lock in what 4.3E fixed**, each with a mutation stated in its doc (`rules.dart:4737-5036`).
- **The lanes are honest about their tolerance.** `KernelLiquid.nativeTolerance` is stated, explained and tested against the CPU kernel, and the lanes are refused under `bitExact`. The core's deterministic flags (`-ffp-contract=off`, `-fno-fast-math`) are kept apart from the lanes' `-O3` build (`hook/build.dart:62-86`).
