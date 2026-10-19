# 42. The HAL against other engines' graphics layers (4.3Z, 2026-10-19)

A read-only audit of `flutter3d_hardware` and its five backends at
`369635159` (branch 4.3Z, `integ-43z`), before 1.0.0-rc.2. It asks one
question: can the layer freeze? It measures the layer against the graphics
abstraction layers of engines in five languages. Audit 34 compared it with
the four explicit APIs and flutter_gpu, so this audit does not repeat that
work. It starts from 34's state: N1 (`separateStencilMasks`), N2
(`exactIntegerClear` and the clear-kind check), N3 (`bindUniformBuffer`
with named ranges) and N4 (`Flutter3dView` listens on `errors`) have all
landed (`0af783207`, `58a7a4326`, `f7f1f7360`, `945cf8f69`). Findings that
34 already left open as RC2 (L4 readback by level, L9 pipeline cache, N5–N11)
are not repeated here.

No code was changed and no suite was run. The tools were rg, fd, Read,
WebFetch and WebSearch. Paths under `packages/flutter3d_hardware/lib/src/`
are given by file name alone.

Severity:
- **BLOCKER**: only a major could change it after 1.0, so it is fixed before
  rc.2.
- **RC3**: additive.
- **NOTE**: cosmetic, or a doc.

## Verdict

The HAL's shape is right for growth. It is better placed than most of the
layers it is compared with here:
- jMonkeyEngine's `Renderer` is a Java interface, and `default` methods
  cover only debug groups.
- LibGDX grows by a ladder of interfaces (`GL20`, `GL30`, `GL31`, `GL32`).
- wgpu, NVRHI and Diligent break their trait or struct shapes in most
  releases.

flutter3d instead uses base classes with refusing bodies, descriptors that
gain fields, open classes for every growing set, reserved features, and an
honesty check. This lets a backend outside the repository survive every
1.x minor, and none of the comparison engines promises that.

Three things should still change before the freeze. One is a callback that
contradicts a rule the tree adopted this morning. One is a growth promise
that has no hook behind it. One is a pair of spellings that become
permanent at 1.0.

| # | Severity | Finding | Fix | Migration |
|---|---|---|---|---|
| B1 | **BLOCKER** | `GraphicsDevice.onGpuTimings(listener?)` is a single-listener slot that replaces the previous listener (`graphics_device.dart:552`). The renderer takes it (`flutter3d_core/…/renderer.dart:3333`), so an app or profiler that sets it silently takes the renderer's timings, or loses its own on the next renderer. Backends override it (webgpu `:631`, impeller `:230`, cpu `:384`), so its signature freezes. | `Stream<GpuFrameTimings> get gpuTimings` with an empty default, like `lost` and `errors`. Remove `onGpuTimings`. | manual (slot → stream), with a migration entry |
| B2 | **BLOCKER** | `PipelineDescriptor`, `ComputePipelineDescriptor` and `RenderBundleDescriptor` have no `checkFeatures` (`pipeline_descriptor.dart:20-29, 80-88`; `resources.dart:745`). Their docs promise that "a field that needs a capability is refused through the feature it names rather than ignored". A backend that overrides `createPipelineFrom` (which HAL.md invites it to do) has no call through which a later field could reach it, so it silently ignores specialisation constants, a mesh stage or a bundle's view mask. | Add an empty `checkFeatures(features, backend:)` to the three descriptors. Call it from the default bodies (`graphics_device.dart:841-885`, `createRenderBundleEncoder`). Add a structure rule that every override calls it, as one already holds `checkStorageBinding`. | additive now; impossible to retrofit later |
| B3 | **BLOCKER** (cheap) | `WorkloadRecorder` spells the HAL's words another way. It has `readBack`/`readBackRange` (`compute_workload.dart:151, 158`), where the device has `readback`, `readbackFormats` and `readbackConverts`. Its `dispatch(String kernel, int x, {int y, int z})` (`:142`) takes y and z as named arguments, while `ComputeEncoder.dispatch(int x, [int y, int z])` (`compute.dart:231`), `dispatchIndirectArguments` and `checkDispatch` take them positionally. | Rename the two methods to `readback` and `readbackRange`, and make `y` and `z` positional optional. There are 31 call sites in the tree. | rename, parameters |
| R1 | RC3 | There is no `endFrame`, and `beginFrame()` takes nothing (`graphics_device.dart:417`). | `endFrame()` with a no-op default, and a `FrameInfo` member beside it if wanted. | — |
| R2 | RC3 (fix now) | `readBuffer`'s default refuses with `compute` (`graphics_device.dart:568`), but WebGL2 reads buffers without compute (`webgl_device.dart:309`). | Refuse with `buffers`. | behaviour of a default |
| R3 | RC3 | Late errors have no scope and no subject. `DeviceError` names an `operation` string, but not the handle or pipeline it concerns. | `DeviceError` fields with defaults, and an error scope as members with defaults. | — |
| R4 | RC3 | `DeviceRegistry.addBackend(String name, …)` and `backendNames` key backends by a display name, not by `BackendId` (`device_registry.dart`). | `addBackend(…, id:)` with a default, plus `openById`. | — |
| R5 | RC3 | When readback by level (34's L4) arrives, it will be the third way to name a region of a texture. | Give the new member `TextureCopyLocation` plus an extent. | — |
| N1–N7 | NOTE | Doc contradictions and spellings, listed in §5. | | |

## 1. What a backend from outside implements, compared

| Layer | How an implementation grows | What breaks an outside implementation |
|---|---|---|
| **flutter3d** | `abstract base class` with 24 bodiless members on `GraphicsDevice` and 20 on `PassEncoder`. Everything else has a body that refuses by a feature. Descriptors gain fields, and open classes gain constants. | Only a new bodiless member, which the stability table forbids. |
| wgpu 30.0.1 (Rust): `wgpu-hal` `Device`/`CommandEncoder` traits, and `wgpu::Device` above them ([docs.rs/wgpu](https://docs.rs/wgpu/latest/wgpu/struct.Device.html)) | Semver majors about four times a year. Descriptor structs are filled with `..Default::default()`. | Every major. The trait has no stability promise, and wgpu-core is the one implementor that counts. |
| Bevy (Rust) | `RenderDevice` wraps `wgpu::Device`, and there is no layer of its own. | It inherits every wgpu break, and each Bevy release carries a wgpu migration. |
| gogpu/wgpu (Go, [github.com/gogpu/wgpu](https://github.com/gogpu/wgpu)) | A WebGPU implementation in Go with an internal HAL. | Pre-1.0 and internal. |
| g3n `gls` (Go, [pkg.go.dev/github.com/g3n/engine/gls](https://pkg.go.dev/github.com/g3n/engine/gls)) | A concrete OpenGL state cache, with no interface to implement. | Not a seam. |
| wgpu-py / pygfx (Python, [wgpu-py docs](https://wgpu-py.readthedocs.io/en/stable/wgpu.html)) | Follows the WebGPU spec. pygfx's renderer is written against wgpu-py, and wgpu-py is the only backend. | Not a seam. |
| ModernGL (Python) | A concrete OpenGL context. | Not a seam. |
| bgfx (C++, [bgfx API](https://bkaradzic.github.io/bgfx/bgfx.html)) | `RendererContextI`, internal to the library. Users get handles and `Encoder::setState(uint64_t)` per draw. | Renderers are in-tree only. |
| Diligent (C++) | COM-like interfaces (`IRenderDevice`, `IDeviceContext`) with an interface version. | In-tree backends. Structs grow with a version macro. |
| The Forge (C++) | Function tables per API, in-tree. | Not a seam. |
| sokol_gfx (C, [sokol_gfx.h](https://raw.githubusercontent.com/floooh/sokol/master/sokol_gfx.h)) | A single header with a backend per `#define`. `sg_query_features`/`sg_query_limits`. | In-tree. The header's change log lists breaking changes. |
| Filament `DriverAPI` (C++, [DriverAPI.inc](https://github.com/google/filament/blob/main/filament/backend/include/private/backend/DriverAPI.inc)) | A macro-declared command list that every driver implements. | Every new command is a new pure method for all drivers, in-tree. |
| NVRHI (C++, [nvrhi.h](https://raw.githubusercontent.com/NVIDIA-RTX/NVRHI/main/include/nvrhi/nvrhi.h)) | `IDevice`/`ICommandList` with D3D11, D3D12 and Vulkan in-tree. Features are queried with `queryFeatureSupport`. | In-tree. |
| jMonkeyEngine 3.7 (Java, [Renderer](https://javadoc.jmonkeyengine.org/v3.7.0-stable/com/jme3/renderer/Renderer.html)) | `public interface Renderer`. Only `pushDebugGroup` and `popDebugGroup` are `default`. Caps are an `EnumSet<Caps>`. | Every method added to the interface breaks `NullRenderer` and every outside renderer. |
| LibGDX (Java) | A ladder of `GL20`, `GL30`, `GL31` and `GL32` interfaces, each extending the last. | The rung is the version. Capability is "which interface is non-null". |
| LWJGL (Java) | Bindings, not an abstraction. | — |

None of the comparison layers promises an outside implementation that it
will survive a minor. flutter3d does, and it backs the promise with rules
(HAL.md:92-128). That is why a gap in that promise matters here more than
it would elsewhere, and it is the reason for B2.

## 2. The axes the brief names

| Axis | flutter3d | Others | Freeze-safe? |
|---|---|---|---|
| **Resource lifetimes** | One owner and one `dispose` per handle, with deferred destruction by `onFrameComplete` (HAL.md:927-952). | wgpu: `Drop` and internal tracking. Filament: `destroyX(handle)` commands. sokol: an explicit alloc/init/valid/failed state machine. NVRHI: reference counting plus `runGarbageCollection`. | Yes. Naming is asymmetric (N3). |
| **Sync vs async readback** | `readback`, `readBuffer` and `mapBuffer` are `Future`s. Synchronous reads are a mixin (`SynchronousBufferReadback`) behind a feature, and the doc steers them to tests. | wgpu: `map_async` + `poll`. wgpu-py: `_async` vs `_sync` suffixes, with `_sync` marked "not portable". Filament: `readPixels` with a callback. jME: `readFrameBuffer` synchronous, RGBA8 only. ModernGL: synchronous `read()`. | Yes. flutter3d's choice is wgpu-py's, written as a type. |
| **Feature/limit negotiation** | `DeviceRequest` (required features, limits by name, power, validation). The device reports everything it has. `MaskedDevice` narrows the report for portability tests. | WebGPU/wgpu: only what was requested is enabled. Diligent: tri-state `DEVICE_FEATURE_STATE_{DISABLED,ENABLED,OPTIONAL}`. sokol: query only. NVRHI: per-feature query. jME: `EnumSet`. | Yes. "Optional" can come as a `DeviceRequest` field. |
| **Errors and device loss** | `lost` and `errors` are streams of open-class reasons and kinds (WebGPU's `destroyed`/`unknown`, `validation`/`out-of-memory`/`internal`, plus `shader-compile`). `beginFrame` never throws. | wgpu 30: `on_uncaptured_error(handler)`, `push_error_scope(filter) -> guard`, `set_device_lost_callback`. wgpu-py: raises where it can and logs the rest. | Yes. Scopes are additive (R3). |
| **Frame boundaries** | `beginFrame()`, `onFrameComplete`, and no end. | Filament: `beginFrame(ns, refresh, frameId)` and `endFrame(frameId)`. bgfx: `frame()` returns the frame number. sokol: `sg_commit()`. Diligent: `FinishFrame()`. | Additive (R1). |
| **Pipeline state** | A stage pair plus a layout. Raster, blend and depth state live on the pass. A PSO backend looks up at `draw` with `PassState` as the key. | bgfx (`setState` per draw) and Filament (`PipelineState` per `draw`) work the same way. wgpu, sokol, NVRHI and Diligent bake state and formats into the pipeline. | Yes. Warm-up is 34's L9. |
| **Compute and its placement** | The same `GraphicsDevice` type. Placement is decided only in this layer (audit 35). | wgpu, Diligent and NVRHI: compute on the same device or queue, and placement is the app's choice. | Yes. The naming in B3 is the open point. |
| **Multiview** | `RenderPassDescriptor.viewMask` plus a `ViewPasses` fallback. The pipeline does not know the view count, so a PSO backend keys on the pass. | wgpu: `RenderPipelineDescriptor.multiview_mask` and `RenderBundleEncoderDescriptor.multiview` ([docs.rs](https://docs.rs/wgpu/latest/wgpu/struct.RenderBundleEncoderDescriptor.html)). D3D12 and Metal: view instancing and amplification in the PSO. | Passes, yes. **Bundles, no**: `RenderBundleDescriptor` has no view mask and no check hook (B2). |
| **Bindless / argument buffers** | Reserved `bindlessResources`. `StageBindings` grows by fields. Handles are made by `wrap…`, which can gain named parameters. | NVRHI: `BindlessLayoutDesc` and descriptor tables. Diligent: resource arrays in SRBs. The Forge: descriptor sets with update frequency. wgpu: binding arrays behind features. | Not precluded. It needs a new handle type and encoder members with defaults. Nothing frozen assumes slots are bounded. |

## 3. The blockers in detail

**B1. `onGpuTimings` is the last slot.** `1081e2065` ("Every slot is a
subscription") turned every function-holding field and setter into a method
that answers a `Registration`. The rule it added (`listenerProblemsIn`,
`tool/structure/naming.dart:906-960`) reads setters and fields. It does not
read a method whose one parameter is a nullable function and whose doc
says "Sets where … null stops them". That is a setter written as a method,
and `GraphicsDevice.onGpuTimings` is one. The renderer subscribes at
`renderer.dart:3333`.

Every other device event (`lost`, `errors`, `FrameCompute.fallbacks`) is a
`Stream`. wgpu's `on_uncaptured_error` also replaces the previous handler,
but wgpu breaks every quarter and can change that. flutter3d's backends
override this member, so once frozen it stays.

Fix: `Stream<GpuFrameTimings> get gpuTimings`, with an empty default and a
broadcast stream in webgpu and impeller. The renderer listens. Widen the
listener rule to catch `void name(void Function(...)? x)` members whose doc
says "Sets", or list `onFrameComplete` (one-shot, owned by the caller) as
the one allowed exception.

**B2. The growth promise for pipelines has no hook.**
`pipeline_descriptor.dart:7-12, 24-27` and HAL.md:536-550 promise that
every later pipeline input (specialisation constants, a cache blob, a
pass-state hint, "another kind of stage") arrives as a descriptor field. They
also promise that "a backend written before a field existed … a field that
needs a capability is refused through the feature it names rather than
ignored".

That holds for a backend that overrides only `createPipeline`, because a
minor can put the refusal into the default `createPipelineFrom`. It does not
hold for a backend that overrides `createPipelineFrom`, which the same doc
invites "to read a field `createPipeline` has no room for" (a Vulkan backend
reading `label` at creation, for example). That backend calls nothing in the
HAL that a minor could teach about the new field. The descriptors the HAL
already treats this way (`TextureDescriptor`, `BufferDescriptor`,
`SamplerDescriptor`, `RenderPassDescriptor`, `PassViewport`, `BlendState`,
`DepthBias`) each carry `checkFeatures`, and HAL.md:500-502 explains why.
The pipeline and bundle descriptors were left out.

The bundle case already has a concrete future field. wgpu carries
`multiview` on `RenderBundleEncoderDescriptor`, and D3D12 and Metal need the
view count in the PSO. When flutter3d adds `viewMask` to
`RenderBundleDescriptor`, a 1.0 backend with both `multiview` and
`renderBundles` would record a bundle without it and execute it in a
multiview pass. WebGL2 does exactly that today without a check, which is
harmless only because it relinks programs per pass.

Elsewhere this is solved with versioned or chained structs that an
implementation refuses when it does not know them: WebGPU's unknown `sType`
in a chain is a validation error, and D3D12's pipeline-state stream
subobjects are refused by type. flutter3d's equivalent is a `checkFeatures`
that 1.0 backends call and a minor fills in.

Fix:
- Add `checkFeatures(DeviceFeatures, {required String backend})` with an
  empty body to `PipelineDescriptor`, `ComputePipelineDescriptor` and
  `RenderBundleDescriptor`.
- Call it in the four default `…From` bodies and in every backend's
  `createRenderBundleEncoder`.
- Add a structure rule that an override of a `…From` member calls it.

`BufferLayout` (`vertex_layout_spec.dart:267`; a future step rate),
`TextureCopyLocation` (`transfer.dart:27`; a future aspect, see the "names
no aspect" note at `:55`) and `IndexedDraw` (`resources.dart:685`) are the
same shape at lower risk. Give them the same empty hook in the same change
if it is cheap.

**B3. Two spellings of two HAL words in one package.** The HAL spells the
word `readback` throughout (`readback`, `readbackFormats`,
`readbackConverts`, `readbackRegionOf`, `TraceReadback`). `WorkloadRecorder`
spells it `readBack` and `readBackRange` (`compute_workload.dart:151-166`).

`dispatch` takes `(int x, [int y = 1, int z = 1])` on `ComputeEncoder`
(`compute.dart:231`), on `dispatchIndirectArguments` and, as `x, y, z`, on
`checkDispatch`. `WorkloadRecorder.dispatch` takes `(String kernel, int x,
{int y = 1, int z = 1})` (`compute_workload.dart:142`).

`WorkloadRecorder` is implemented only by the engine (`_Recorder`,
`flutter3d_core/…/compute_step.dart:805`), but every workload calls it (31
`readBack`/`readBackRange` call sites outside tests). After 1.0 a rename is
a major, which is why this is a blocker even though it is cosmetic in
effect. The one-spelling rule (`refusedSpellingsIn`) did not catch it,
because neither spelling is on its list. Add `readBack` to that list.

## 4. RC3 in detail

- **R1. Frame end.** There is no frame end and no frame id. A backend over
  Vulkan or Metal that batches submissions learns the frame is over only
  at the next `beginFrame` or from its presenter. Filament's `endFrame`,
  bgfx's `frame()`, sokol's `sg_commit` and Diligent's `FinishFrame` all
  give a driver that point. Add `void endFrame() {}` and have the renderer
  call it after the last pass. Because `beginFrame` cannot gain a
  parameter, a frame id or target time would arrive as
  `beginFrameWith(FrameInfo)` with a default that calls `beginFrame()`.
  Decide the name now, even if the member comes later.
- **R2. The wrong feature for `readBuffer`.** HAL.md:197 states that
  `readBuffer` refuses with `compute`, and HAL.md:244 freezes the meaning
  of every default. A backend with `buffers` but no compute is told it
  lacks compute, and WebGL2 overrides the member for that reason. Change
  the default and HAL.md:197 to `buffers` before the freeze. It is a
  one-line change.
- **R3. Error scopes.** wgpu 30's `push_error_scope(filter) -> ErrorScopeGuard`
  lets a tool attribute a validation error to the call that caused it.
  flutter3d's `errors` stream is global. Add `DeviceError.subject` (the
  handle or label) as a field with a default, and an error scope as a
  member pair with defaults.
- **R4. Registry and `BackendId`.** `BackendId` (4.3X2) is how compilers,
  manifests and `RuntimeShaders` match a backend, but the registry still
  takes `addBackend(String name, …)` with a free-form name ('Vulkan' in
  HAL.md:1735). Add an optional `id:` and `openById` later.
- **R5. Region shapes.** The HAL now names part of a texture three ways:
  `ScreenRect` (readback, `overwriteTexture`), `TextureRegion`
  (`writeTexture`), and `TextureCopyLocation` plus width and height
  (copies). wgpu has one, `TexelCopyTextureInfo` plus `Extent3d`. The
  frozen members stay, but the readback-by-level member that 34's L4 will
  add should take `TextureCopyLocation` and an extent rather than a fourth
  shape.

## 5. NOTEs

- **N1.** HAL.md:182 lists `String get backendId`, but the snapshot has
  `BackendId get backendId` (`graphics_device.dart:763`).
- **N2.** HAL.md:5 still says "one of its four backends", while HAL.md:85
  says five. Audit 34 noted this and it is still open.
- **N3.** Creators and releasers do not pair up:
  - `createBuffer` pairs with `releaseStorageBuffer`, and `uploadGeometry`
    with `releaseGeometry`.
  - `releaseSampler(SamplerDescriptor)` releases a value rather than a
    handle.

  These are frozen once overridden. Accept them, and say so in HAL.md's
  resource table.
- **N4.** `backend:` means two things. On every `checkFeatures`, on
  `DeviceFeatures.require` and on the exceptions it is the display name
  (HAL.md:1527 passes `backendName`). On `MaterialCompiler.backend` it is
  the `BackendId`. It is cosmetic and permanent: rename the first to
  `backendName:` now, or write down that both meanings stand.
- **N5.** GPU time comes in two units. `GpuPassTiming.micros` is in µs and
  `readQueryResults` is in ns. Both are allowed by the units rule, and both
  should be stated in one line of HAL.md's Queries section.
- **N6.** A doc contradicts a type. "Another kind of stage" and "mesh
  stages" are promised as `PipelineDescriptor` fields (HAL.md:542-543,
  `pipeline_descriptor.dart:9`), but `vertex` and `fragment` are required
  and non-null.
  - wgpu 30 has a separate `create_mesh_pipeline(&MeshPipelineDescriptor)`
    and an optional `fragment` for depth-only pipelines.
  - Write that a mesh pipeline arrives as its own descriptor and member, and
    that a depth-only pipeline uses an empty fragment stage. The growth
    table row "Draws" says the same.
- **N7.** Audit 34's parameter-name note is still open:
  `ComputeEncoder`/`bindBlock` use `stage`/`name`/`block`, while
  `PassEncoder` uses `shader`/`slot`/`blockName`.

## 6. What is good

- **Its growth story is better than the comparison layers'.** It is the
  only layer here that lets an implementation outside the repository
  survive a minor, and it backs this with rules rather than prose.
  jMonkeyEngine's interface `Renderer` and LibGDX's interface ladder are the
  pattern it avoids.
- **Readback is asynchronous by type, with the synchronous form behind a
  mixin and a feature.** This is the lesson wgpu-py wrote into its `_sync`
  suffix, applied as a type.
- **`lost` and `errors` mirror WebGPU's reasons and kinds as open
  classes.** A second `dispose` is harmless, and every backend reports
  `destroyed` for its own dispose. wgpu, for comparison, has dropped and
  renamed `DeviceLostReason` values between majors.
- **Pass-level state with `PassState` as the PSO key** is the bgfx and
  Filament model. It keeps the frozen pipeline signature small, and
  multiview works without a pipeline field.
- **Nothing frozen precludes bindless or argument buffers.** Bindings are
  by name, `StageBindings` grows, handles are built by `wrap…` functions
  that can gain named parameters, and the feature is reserved.
