## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **Breaking: `TextureType.values` grows by `texture2DArray`**,
  flutter_gpu's value from Flutter 3.50, at the end of the list; every type
  before keeps its name, and a handle still says an array with
  `TextureDimension.d2Array`. The set is open, so a switch over it already
  has a default; a copy of the list adds it.
- **`BackendChoice.computeExecutors` says where a device's frames
  compute**: the executors the registry opened beside it, in the order the
  rule tries them, each with its placement, and `describe()` ends with
  "computes on device (WebGPU), then cpu (the software rasteriser)". It
  fills in when a frame first asks for compute, as `computePassedOver`
  does, so a bug report names the device the kernels ran on.
- **A registry says why each backend was rejected**: `DeviceReport` lists
  every candidate `DeviceRegistry` tried, in order, each chosen or
  rejected with a `Rejected` per reason — its `RejectionKind` (`refused`,
  `missingFeature`, `limitShortfall`, `unknownLimit`, `wrongBackend`) and
  the feature or limit it names. A registry that opens nothing puts it on
  `DeviceUnavailableException.report`; one that opens a device keeps it as
  `BackendChoice.report`. `DeviceRequest.rejectionsOf` gives the shortfalls
  as values, and `checkSatisfiedBy` throws with a report of the one device.
  `toJson()` is what a support report attaches. Additive: `refusals` and
  the messages are as they were.
- **`DeviceCaches`: what a backend keeps to reuse, as a
  `DeviceExtension`.** Each `DeviceCacheLine` names a cache, how many
  objects it holds and their bytes where the backend knows; `lines` asks
  the backend each time it is read. `Renderer.memoryReport` lists them
  under `MemoryCategory.caches`, and a wrapper hands the extension on with
  the rest.


## 1.0.0-rc.3

- **Breaking: `DeviceFeature.values` grows by three features.**
  `fragmentDepth`, `bindingSets` and `multiviewMultisample` join the end
  of the list, and every feature before keeps its name. The set is open,
  so a switch over it already has a default; a copy of the list adds them.
- **Breaking: `NativeHandleKind.values` grows by two kinds.** `dmaBuf` and
  `eglImage` join the end of the list, and every kind before keeps its
  name; a copy of the list adds them.
- **`DeviceFeature.bindingSets` is reserved**: a material's uniform
  ranges and textures made once into one set and bound with one call,
  named before the freeze so the minor that adds the calls gates them by
  it. Impeller reports it in `upstreamFeatures` where the running Flutter
  has flutter_gpu's binding sets.
- **HAL.md's backend skeleton takes a dotted id**, `my_vulkan.vulkan`,
  as an outside backend must: an undotted id is the engine's.
- **`FakeBackend` answers none for `TextureFormat.unknown`**, as every
  backend does, so the conformance suite's question about it holds on the
  fake too.
- **A wrapped device is shown by its backend's presenter.**
  `GraphicsDevice.presented` (this device by default) is the device whose
  frames a presenter shows; `ValidatingDevice`, `MaskedDevice` and
  `RecordingDevice` answer their inner device's. `presenterFor` asks each
  presenter about the device and then about `presented`, so a validator an
  opener returned opens and is shown; a presenter that needs the backend's
  class reads `device.presented`. `addPresenterWhere(accepts, presenter)`
  keys a presenter on a test of the device, for a backend told by an
  extension rather than an exported type.
- **The declared-use checks are an extension.** `ValidatingDevice` lists
  `DeclaredUseChecks` (`hardware.declaredUse`) ahead of its inner device's
  extensions, so a caller holding a recorder or a mask around the
  validator reaches `pushDeclared` and `popDeclared` with
  `device.extension<DeclaredUseChecks>()`.
- **`DeviceExtension` says how an extension is named and made.** A
  backend extends it (it is `abstract base`, so `implements` does not
  compile outside), and names it `<backend id>.<facility>` or, outside
  the engine, `<package>.<facility>`; `hardware.` is the HAL's own.
- **The multiview docs name who has it.** `DeviceFeature.multiview` and
  `DeviceLimits.maxMultiviewViews` said no device had it; WebGL2 with
  `OVR_multiview2`, wgpu built with its `multiview` user define and the
  software rasteriser on request do, and Impeller cannot.
- **`DeviceFeature.fragmentDepth` says whether a fragment stage writes its
  own depth.** A shader-language feature, like `shaderF16`: no call is
  gated by it, and it tells a caller which of two ways to draw. Every
  backend lists it but Impeller's OpenGL ES path, whose GLSL ES 1.00 has no
  `gl_FragDepth`. `FakeBackend` lists it; a test of the other path takes
  it away through `MaskedDevice`.
- **One recorded draw can land in every view.**
  `RenderPassDescriptor.viewTransforms` gives each view of a `viewMask` a
  clip-space matrix the device applies to the position a vertex stage
  writes, so a draw encoded with the first view's matrices lands in each
  layer where that view would have put it; `viewTransformFor` reads one
  back. `checkFeatures` refuses transforms without a mask or not sixteen
  numbers for each of its views, and `forView` carries none.
- **A platform image copies into a texture it already has.**
  `PlatformTextures.overwriteFromPlatformImage(target, image, copy:)`
  copies the image's current picture into a 2D RGBA8 texture on the GPU,
  top row first on every backend, so a video's frames reach one texture a
  frame at a time without a trip through host memory. `PlatformImageCopy`
  says where (a mip level, a corner) and whether alpha is premultiplied:
  an option a minor adds is a field there, not a second member. It refuses
  by default, so a backend written against 1.0.0-rc.2 compiles and says it
  cannot.
- **A platform image is asked what it is.** On the web every DOM image is
  a `JSObject` at run time, so a type argument cannot tell a video from a
  bitmap. `PlatformTextures.platformImageKinds` lists the
  `PlatformImageKind`s a device takes (an open set: `htmlVideoElement`
  today) and `takesPlatformImage(image)` answers for one object; both
  default to "the type decides", so Impeller and a backend written against
  1.0.0-rc.2 answer as before.
- **A device hears where a frame ends.** `GraphicsDevice.endFrame()` does
  nothing by default and is called by the renderer after a frame's last
  pass, and after a frame that threw. `beginFrameWith(DeviceFrameInfo)`
  carries the frame's number (and a target present time, when a caller
  knows it); its default calls `beginFrame`, so a backend written against
  1.0.0-rc.2 rotates what it rotated. `DeviceFrameInfo`, not `FrameInfo`,
  which `flutter3d_app` publishes about a frame shown.
- **A late refusal says what it concerns, and a scope says which call made
  it.** `DeviceError.subject` is the handle (or label) the refused call
  made, null where the backend cannot say. `pushErrorScope(DeviceErrorFilter)`
  and `popErrorScope()` bracket calls as WebGPU's scopes do; the default
  catches what arrives on `errors` while a scope is open. `DeviceErrorFilter`
  is an open set: `validation` (which admits `shaderCompile`),
  `outOfMemory`, `internal`.
- **A level or a layer reads back on its own.** `readbackLevel` takes a
  `TextureCopyLocation` and an extent, the copies' shape, and answers the
  texture's own texels: the base level through `readback`, any other level
  or layer through a copy into a buffer, refused by `bufferTextureCopy`
  where a device has none. A float format is refused by `floatReadback` and
  a depth format by `depthReadback`, both still reserved.
  `checkReadbackLevel` and `floatReadbackFormats` are the rules a backend
  that overrides it asks.
- **The mask and the recorder forward all of it**, and `FakeBackend` counts
  `endedFrames` and keeps `frameInfos`.
- **A device can be held to the contract it implements.**
  `ValidatingDevice(inner, {onViolation})` wraps any device and checks each
  call before it reaches the backend: a handle given back or made by
  another device, a frame whose ends do not match, a pass, error scope or
  declaration left open at `endFrame`, a call after `submit`, a draw with
  no pipeline or nothing to count, a write outside what it writes. Between
  `pushDeclared` and `popDeclared` it checks a user's reads and writes
  against what it declared, which is what a frame-graph node's `reads` and
  `writes` mean and what nothing enforced before. Each rule is a `HalRule`;
  a break is a `HalContractViolation`, thrown, or handed to `onViolation`
  and kept in `violations`.
- **What a backend offers beyond the HAL is reached by type.**
  `extensions` lists a backend's `DeviceExtension`s and `extension<T>()`
  answers the one of that type, through a mask, a recorder or a validator,
  where a cast to the backend's class stopped at the first wrapper.
  `FakeBackend(extensions:)` takes a list for a test.
- **A Linux frame's memory has its kinds.** `NativeHandleKind.dmaBuf` and
  `eglImage` are named for a zero-copy Linux presenter; no backend takes
  them yet.
- **A device says why it is the one it is.** `BackendChoice.of(device)`
  answers, for a device a `DeviceRegistry` opened, the backends tried and
  passed over before it (`passedOver`), the compute devices that would not
  start beside it (`computePassedOver`, filled in as frames ask), and the
  adapters its own backend skipped (`adaptersPassedOver`, from an
  `AdaptersPassedOver` extension the backend publishes), each a
  `BackendPassedOver` with its reason; `describe()` is the one line a bug
  report wants.
- **Breaking: an additive draw no longer makes its pixels opaque.**
  `BlendState.additive` keeps the attachment's alpha (source alpha factor
  zero, destination one) instead of summing it like the colour, so a glow
  or a particle drawn over a transparent target or overlay leaves the alpha
  it found. Every backend translates the factors as given, so all of them
  change together. A pass that wants the alphas summed, as a weighted
  accumulation does, names a `BlendState` of four ones.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the layer answers to Direct3D 12 as well,
and says what each device lacks.** A back face's stencil masks, an exact
integer clear, strips, points, 32-bit indices and the blend constant are
features a device has or lacks. A refusal that arrives late is a
`DeviceError`, GPU timings are a stream, and a backend is named by a
`BackendId`. An opener takes one `DeviceRequest`, a clear colour is a
`ClearColor` and the viewport a `PassViewport`. Compute belongs to the
engine instance, and where it runs is this layer's decision. Openers of
your own and `GraphicsDevice.backendId` are changed by hand; `dart fix`
and `migrate` rewrite the rest.

- **Breaking: a backend is added under its id alone.**
  `addBackend(name, open, id:)` is `addBackend(id, open)`, and
  `backendNames` is `backendIds`. The id was derived from the display name
  when not given, so the software rasteriser, added as `the software
  rasteriser`, was not `cpu` here and `openById(BackendId.cpu)` could not
  find it. Each backend's registration passes its own constant now.
- **`openById` holds a device to the id it asked for.** A device whose
  `backendId` is not the one it was added under is disposed and counted as
  that backend's refusal, so a tool that asked for `webgl` is never handed
  another backend's device.
- **Breaking: the registry reports through an `IssueSink`.** `open`,
  `openFor`, `openById` and `adopt` take `onIssue` where they took
  `onFallback`, and `computeExecutors` where it took `onRefused`: a
  `void Function(String)` could not grow a severity without breaking every
  sink. Each refusal is an `Issue` at `Severity.warning`. A closure is
  rewritten by hand.
- **`ComputeRefusalReason.placementUnavailable` is kept for old switches,
  and nothing gives it.** It stays in `values` and `byName` through 1.x, so
  a `switch` written against 1.0.0-rc.1 compiles.
- **A copy location, an indexed draw and a buffer layout can be asked
  for features.** `TextureCopyLocation`, `IndexedDraw` and `BufferLayout`
  gain `checkFeatures(features, backend:)`, empty at 1.0, which every
  backend here calls where it takes one (the copies, `drawIndexed`,
  `multiDraw`, and `PipelineDescriptor.checkFeatures` for each buffer of
  its layout); a structure rule holds them to it. A field a minor adds
  with its feature (an aspect on a copy, a half-float vertex format) is
  then refused by a backend written before it rather than ignored. An
  outside backend owes the same calls.
- **`RecordingDevice` forwards the whole contract.** `isSoftware`,
  `shareableKinds`, texture and buffer export and import, every fence
  call, `releaseComputePipeline` and `releaseRenderBundle` reach the device
  it wraps instead of the base class's defaults, so a recorder over the
  software rasteriser says it is software and compute is placed as it
  would be without the recorder. The calls a trace has no event for are
  named in `unrecorded`; a structure rule holds `MaskedDevice`,
  `RecordingDevice` and their encoders to every member of the snapshot.
- **Float and depth readback have their names, and `readback` stays
  RGBA8.** `DeviceFeature.floatReadback` and `depthReadback` are reserved:
  the readback by level a minor adds, taking a `TextureCopyLocation` and an
  extent and refusing by default, is gated by them. The docs had promised
  more formats through `readback` itself, which converts every format to
  RGBA8 and always will in 1.x.
- **A compute pass names its parameters as a render pass does.**
  `ComputeEncoder`'s binding methods take `shader`, `slot` (for
  `bindTexture`) and `blockName` where they took `stage`, `name` and
  `block`, the spelling `PassEncoder` uses. They are positional, so callers
  and overriders compile unchanged; an override that keeps the old names
  meets only the `avoid_renaming_method_parameters` lint.
- **A backend says a storage buffer's host access with `usage:` alone.**
  Every backend here stopped passing `wrapStorageBuffer(hostReadable:)`
  beside the usage; the bool stays for 1.x, read only when `usage` is
  absent, and `StorageBuffer.hostReadable` is still read from the usage.
- **The layer no longer depends on `vector_math`.** No type of it has been
  in the contract since `ClearColor` became doubles, and the dependency
  outlived the last import. A package that reached `vector_math` only
  through this one declares its own.
- **Breaking: GPU timings are a stream.** `GraphicsDevice.gpuTimings`
  (new) carries each frame's `GpuFrameTimings` to every listener, empty by
  default; `onGpuTimings(listener)` is gone, on `RecordingDevice` and
  `MaskedDevice` too. It held one listener and replaced it, so a profiler
  that set it took the renderer's timings, and the renderer's next device
  took the profiler's. `device.onGpuTimings(f)` is
  `device.gpuTimings.listen(f)`; a backend overrides the getter, measuring
  while something listens.
- **Pipeline and bundle descriptors have `checkFeatures`.**
  `PipelineDescriptor`, `ComputePipelineDescriptor` and
  `RenderBundleDescriptor` gain it, asking nothing yet; the default
  `createPipelineFrom`, `createComputePipelineFrom` and their async twins
  call it, and a backend's own override of those or of
  `createRenderBundleEncoder` calls it too. It is how a field a minor adds
  with its feature reaches a backend written before it, which would
  otherwise build the pipeline or record the bundle without it.
- **Breaking: `WorkloadRecorder` spells `readback`, and takes y and z
  positionally.** `readBack` and `readBackRange` are `readback` and
  `readbackRange`, the device's word; `dispatch(kernel, x, y, z)` takes y
  and z as `ComputeEncoder.dispatch` does, where they were named.
- **`readBuffer` is refused as `buffers`, not `compute`**, by a device that
  does not override it: reading a buffer back needs buffers, and a device
  with them and no compute was told it lacked compute.
- **A registry matches a backend by its `BackendId`.**
  `DeviceRegistry.addBackend` takes an `id:` (the name in lower case when
  not given), `backendIds` lists them in `backendNames`' order, and
  `openById` opens the backends added under one id. The name stays what a
  person reads in a refusal.
- **Breaking: a backend is named by a `BackendId`.**
  `GraphicsDevice.backendId` and `RecordingDevice.backendId` answers a
  `BackendId`, an extension type over the same string, so a read compiles
  and compares as before; a backend of your own overrides it with `const
  BackendId('name')`.
- **Breaking: `ComputePlacement` gains `nativeSimd`, work's own native
  lanes.** `ComputePlacement.values` ends with it, so code that listed the
  three devices from `values` reads a fourth. Work that brings its own code on the processor's vector
  lanes hands `FrameCompute.placeHosted` a `NativeLanes` (new), stating
  how far from the CPU kernel the lanes land (`tolerance`); the rule runs
  them after the GPUs and ahead of the CPU executor, refuses them under
  `ComputeRequirement.bitExact` (`NativeLanes.admits`). It is no device: `ComputeExecutors.place` never
  lands a step there, and a refusal names only the three devices. The
  liquid's pair loops are the first work with lanes.
- **`placeHosted` says which code runs the work.** It answers a
  `HostedWork` (new): a `site` and the `loaded` work there, or with no
  site, `onLanes` for the work's native lanes and otherwise its host code,
  and `passedOver` in every case. It answered a `PlacedWork` or null,
  where null meant either the lanes or the host code and dropped the
  devices passed over; work with both was reported as falling back to its
  host code while the lanes ran it.
- **Direct3D 12 is the fourth standard the HAL answers to**, beside
  Vulkan, Metal and WebGPU. HAL.md's new "The reference standards" maps
  the vocabulary and every `DeviceFeature` onto it, and each feature a
  change adds says how it maps; a structure rule fails on a feature
  without its row. Nothing frozen had to change for it.
- **`workGraphs` and `samplerFeedback` are reserved**: Direct3D 12's, which
  the other three standards lack, named before the freeze so a minor can
  give each its calls.
- **The Direct3D 12 handle kinds.** `NativeHandleKind.d3d12SharedResource`
  and `d3d12SharedFence` (new), and `isFence` (new) to tell a fence kind
  from memory; a share never picks a fence kind for a texture or a buffer.
  `checkNativeImport` (new, in `backend.dart`) is what a backend's imports
  call: a kind the device does not list, or memory handed in as a fence, is
  refused by name rather than read as the nearest kind it does list. No
  backend takes the new kinds yet, and every one refuses them.
- **The `d3d12` bundle section is reserved** (`ShaderBundle.d3d12Section`,
  new). Nothing writes it yet.
- **A feature mask over a live device.** `MaskedDevice` (new, in
  `testing.dart`) wraps any device and answers as if it lacked the
  features a test names: the report, the limits and format answers they
  carry, and a refusal by name from every call they gate. A fallback branch
  runs on the machine at hand; the honesty check passes through it on the
  software rasteriser with each feature masked in turn.
- **A platform image becomes a texture without a copy, where the device
  can.** `PlatformTextures<I>` (new) is a device mixin asked with `is`, the
  `EncodedImageUpload` pattern, with the platform's image as a type
  parameter so this layer names no Flutter: `textureFromPlatformImage`
  wraps the image's own GPU texture, and its body refuses with a
  `DeviceResourceException` so a backend overrides what it can and a member
  a minor adds (a video frame, a camera image) reaches an old backend as a
  refusal. Impeller is one for `dart:ui`'s `Image`.
- **A second `dispose` does nothing**, as `GraphicsDevice.dispose` now
  says: no throw and no second loss on `lost`, on every backend, so a
  renderer and the owner that opened the device can both let go of it.
  HAL.md says it under "Lifetime", and the conformance suite checks it.
- **HAL.md tells where 1.0's features are checked by their output**: the
  two new tiers, `featureOutputChecks` and `drawnOutputChecks`, and the
  `outputChecks` table of which check holds each feature. WebGL2's
  `gpuTimestamps` and `multiview` rows follow the backend.
- **A workload states a requirement, and the layer meets it.**
  `ComputeRequirement` (new, an open set) is what a piece of compute cannot
  do without: `bitExact`, the same bytes on every machine for a replay or a
  rollback, and `beyondPortableProfile`. `ComputeWorkload.requirements` says
  it (none by default), `ComputeNeeds` (new) carries it with the size of the
  work's kernels to `FrameCompute.place` and `placeHosted`, and the rule
  passes over a device that does not meet it, saying why. Nothing above the
  layer still names a placement; HAL.md's frozen sentence now says so.
- **Exact, and within a declared tolerance.** The integers and f32 `+`,
  `-`, `*` are the same bits on every placement; `/`, `sqrt`, `sin`, `cos`
  and `pow` carry a `KernelTolerance` in `kernelTolerances` (new), WGSL's
  own accuracy rounded up, which conformance holds every device to against
  the Dart translation. `ulpsBetween` (new) counts the units between two
  f32 values.
- **The portable kernel profile.** `PortableComputeProfile` (new): 128
  invocations a workgroup and 8 storage buffers a kernel, what Vulkan and
  OpenGL ES 3.1 guarantee. Work past it is refused on every device unless
  it declares `beyondPortableProfile`, and is then held to each device's
  `DeviceLimits`.
- **Every encoder checks its ranges and its dispatches.**
  `checkStorageBinding` and `checkDispatch` (new, in `backend.dart`) refuse
  a storage offset off `minStorageBufferOffsetAlignment` and a dispatch
  past `maxComputeWorkgroupsPerDimension` with a `RangeError` at the call,
  on every backend, where WebGPU drained a validation error later and the
  CPU ran it.
- **A fallback is reported, and a test stops at it.** A kernel that fails
  on a device and runs elsewhere is a `ComputeFallback` (new) on
  `FrameCompute.fallbacks`, a `compute fallback` event on the timeline and
  a `flutter3d.compute` log line, with the reason; `PlacedWork.passedOver`
  lists each `PassedOver` (new) device. Where assertions are on —
  tests, debug builds, conformance — it throws `ComputeFallbackError`
  instead (`FrameCompute.strict`); a `CapabilityException` falls back
  quietly either way.
- **Compute belongs to the engine instance and goes with it.**
  `FrameCompute` disposes the sidecar and the CPU device it opened, and
  every value `FrameCompute.cached` (new) keeps, when its drawing device is
  lost or disposed, or on `FrameCompute.dispose`; a device adopted again
  lets go of its old compute. A key holds one type of value: asked for
  another, `cached` refuses with a `StateError` naming both, where a cast
  failed inside it.
- **The one door to a compute pass above the layer.**
  `ComputeSite.beginPass` (new) opens the pass on the site the rule placed,
  and `FrameCompute.placeOnFrame` (new) answers at once for work only the
  drawing device can run. A structure rule holds every `lib/` outside the
  layer and the backends to opening passes there.
- **A range read back.** `WorkloadRecorder.readBackRange` (new, with a
  default body) reads a range of a workload's buffer, so a few counters of
  a large state do not copy the state.
- **Compute in the fake.** `FakeBackend(compute: true)` reports compute,
  makes compute pipelines and opens a `FakeComputePass` (new) that records
  every bind and dispatch after the checks a real encoder makes, in
  `FakeBackend.computePasses`.
- **Breaking: an opener takes one `DeviceRequest`.** `BackendOpener` and
  `ComputeOpener` were functions of a width and a height, and of nothing;
  a parameter added later would have made every backend's opener
  unassignable. Each takes a `DeviceRequest` now (new): the size, and
  `requiredFeatures`, `requiredLimits` (by `DeviceLimits.toMap` name),
  `powerPreference` (`PowerPreference`, new), `validation` and `label`, each
  defaulted. `DeviceRegistry.openFor` (new) opens for a request, `open`
  keeps its width and height, and the registry holds every device an opener
  answers to `DeviceRequest.checkSatisfiedBy`, disposing one that falls
  short and trying the next backend. A backend's own `open` keeps its
  shape; its registration hands it the request's size.
- **Breaking: a clear colour is a `ClearColor`.** `ColorTarget.clearValue`
  and `TraceColorTarget.clearValue` were a `vector_math` `Vector4`: mutable
  inside an immutable descriptor, the one third-party type in the
  contract, and float32, so an integer target cleared exactly only up to
  2^24. `ClearColor` (new) is immutable doubles in three kinds
  (`ClearColorKind`: `float`, `uint`, `sint`), `channels` reads them back,
  and `ClearColor.fromLinear` takes a `LinearColor`. A trace writes a float
  clear as the four numbers it always did.
- **A clear is of its target's kind, and an exact integer clear is a
  feature.** `RenderPassDescriptor.checkFeatures` throws an
  `ArgumentError` for a colour attachment cleared with a `ClearColor` of
  another kind than its format's (a float clear on an `r32UInt` target did
  nothing on WebGL2 and was converted elsewhere), and refuses an integer
  clear with a channel past 2^24 without `DeviceFeature.exactIntegerClear`
  (new). The software rasteriser, WebGL2 and WebGPU list it; Impeller
  clears through four float32s and refuses such a clear, where it used to
  clear to the nearest float.
- **Breaking: the viewport is a `PassViewport`.** `PassEncoder.setViewport`,
  `FakePass.setViewport`, `PassState.viewport` and its `copyWith`,
  `RecordedViewport` and `TraceSetViewport` took a `ScreenRect` of whole
  pixels with the depth range fixed at `[0, 1]`. `PassViewport` (new) is a
  rectangle in doubles with a `minDepth`..`maxDepth` window range;
  `PassViewport.ofRect` is the viewport over a `ScreenRect`'s pixels, and a
  rectangle off whole pixels needs `DeviceFeature.fractionalViewport` (new),
  asked through `PassViewport.checkFeatures`. `RecordedViewport.rect` reads
  the rectangle in whole pixels; `TraceSetViewport.viewport` replaces its
  `rect`. The scissor stays a `ScreenRect`.
- **Strips, points and 32-bit indices are capabilities.**
  `DeviceFeature.primitiveStrips`, `pointPrimitives` and `indexUint32`
  (new) name what every backend had been assumed to have, before a 1.0
  backend accepts the calls without listing them. Primitive restart is
  always on for strips: an all-ones index (`IndexTypeFeatures.restartIndex`)
  ends one. `PrimitiveTypeFeatures.checkFeatures` and
  `IndexTypeFeatures.checkFeatures` (new) are what a backend calls from
  `setPrimitiveType` and the index binds.
- **The blend constant is two features.** `DeviceFeature.blendConstant`
  is the setter and the colour pair, which WebGPU has;
  `DeviceFeature.blendConstantAlpha` (new) is the alpha pair, which it has
  not. `BlendState.checkFeatures` asks for the second after the first, and
  `BlendState.usesBlendAlpha` (new) says when.
- **A refusal that arrives late is a `DeviceError`.** `GraphicsDevice.errors`
  (new, empty by default) carries what an API refused after the call
  returned, as a `DeviceError` (`kind`, a `DeviceErrorKind`; `operation`;
  `message`; the typed `exception`); a fatal one is a `DeviceLoss` instead.
  `beginFrame` never throws a deferred error. `RecordingDevice` forwards its
  inner device's, and `FakeBackend.reportError` (new) reports one; the
  fake's `dispose` reports `DeviceLossReason.destroyed` on `lost`.
- **A back face's stencil masks are a feature.**
  `DeviceFeature.separateStencilMasks` (new) is listed by the software
  rasteriser and Impeller, which state a mask pair per face; WebGL drops
  every draw whose faces differ in their masks, so WebGL2 does not list it.
  `StencilState.checkFaces` (new) is what a backend's `setStencil` calls:
  without the feature, a back face whose read or write mask differs from
  the front's is refused by name. WebGPU has one pair for both faces and
  refuses it, where it used to draw the back face with the front's masks.
  Breaking for outside backends that draw a stencil: list the feature or
  call the check.
- **A buffer range binds as a uniform block.**
  `PassEncoder.bindUniformBuffer(shader, blockName, buffer, {offsetInBytes,
  sizeInBytes})` (new) refuses by `DeviceFeature.uniformBuffers` (new)
  until a backend overrides it. The range is named as every other range
  binding's is, a null size is the rest of the buffer, and it covers at
  least the block's declared size, which the backend rounds up where its
  API needs it.
- **`PassState` has a field for every setter.** `colorWriteMask` with its
  `colorWriteMaskAttachment`, `depthBias`, `depthClamp` and
  `alphaToCoverage` (new) are carried, compared and emitted by `setState`.
- **`overwriteTexture`'s refusals are typed**: a format outside
  `readbackFormats` or a level above zero is a `DeviceResourceException`
  (the fake's too), where the doc said `UnsupportedError`.
- **The fake device can fail a frame halfway.**
  `FakeBackend.onBeginRenderPass` (new) is called with each render pass
  before it opens, and what it throws `beginRenderPass` throws: a test
  makes a frame fail on the engine's side after the passes it wants to
  have run.
- **Breaking: results that were records are final classes.** `FakeBackend`,
  `cappedImageSize`, `encodedImageSize` and `indexWindow` answered or held a
  record, which can never gain a field. Each answers a final class now, with
  the record's field names (a positional `$1` has a name of its own), `==`
  and `hashCode`. A field read compiles as before; a destructuring pattern
  names the class, and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `TraceGeometryRange` is a final class.** It was a record
  typedef, which can never gain a field; it keeps `buffer`, `offset` and
  `length` and gains `==` and `hashCode`. A field read compiles as before;
  a record literal becomes `TraceGeometryRange(...)`.
- **Breaking: where compute runs is this package's alone.** A step no
  longer demands a placement: `ComputeExecutors.place` takes no `demand`,
  and `ComputePlacementException` has none to report (its constructor
  takes none and `demand` is gone). `ComputeRefusalReason.placementUnavailable`
  stays, so a `switch` written against 1.0.0-rc.1 compiles, and no refusal
  gives it. Nothing above this layer, nor any backend, used a demand but
  the engine's own steps and their tests, which now configure the devices
  they build instead.
- **`FrameCompute` and `ComputeSite` (new) are how the engine asks.**
  `FrameCompute.of(device)` is the compute of frames drawn on a device: the
  device itself, and the sidecar and CPU device of the `DeviceRegistry`
  that opened it, opened the first time a frame needs them.
  `place` loads a step's work on each in the rule's order and answers the
  `ComputeSite` it landed on — the device to encode on, and whether that is
  the frame's — never a placement; `placeHosted` is the workload rule for
  work with host code of its own; `placeStorage` puts a field's buffer.
  `DeviceRegistry.open` attaches its compute to every device it opens, and
  `DeviceRegistry.adopt` (new) to a device opened another way. A test reads
  where a site is through `computePlacementOf` in `testing.dart`.
- **A simulation hands its compute over as kernels and buffers.**
  `ComputeWorkload` (new) is a step described once — its kernels in the
  kernel language, the `WorkloadBuffer`s they bind, what a frame records
  with a `WorkloadRecorder` (writes, dispatches, reads back), and whether
  it has an implementation of its own on the host — and the engine places
  it, telling it the outcome as a `WorkloadBinding` (`isOnHost`, its
  `site`, the drawn buffers). The rule is `ComputeExecutors.placeWorkload`:
  the drawing device's compute, then the sidecar
  (`ComputeExecutors.aheadOfHost`), then the workload's own host code,
  then the CPU executor. A physics core's fluid runs on WebGPU, on the wgpu
  sidecar or on the core itself without a branch of its own on which.
- **A device says whether it is software.** `GraphicsDevice.isSoftware`
  (new, false by default) is true for a device that does its work on the
  CPU; the workload rule keeps a workload with host code off one, and
  `ComputeExecutors.workloadCandidates` lists where the rule may put a
  workload, in order.

## 1.0.0-rc.1

- **A pipeline is built from a descriptor.** `PipelineDescriptor` (`vertex`,
  `fragment`, `layout`, `label`) and `ComputePipelineDescriptor` (`shader`,
  `label`) are final classes, and `GraphicsDevice.createPipelineFrom`,
  `createPipelineFromAsync`, `createComputePipelineFrom` and
  `createComputePipelineFromAsync` take them, with default bodies over the
  parameter forms, so a backend written before them builds the same
  pipeline either way. A member a backend overrides cannot gain a parameter
  within a major; every pipeline input after 1.0 lands as a descriptor
  field. `RecordingDevice` records the descriptor forms, label included,
  and the replay builds through them.
- **Breaking: a border colour applies on `clampToBorder` axes only.**
  `SamplerAddressMode.clampToBorder` is new; `SamplerDescriptor.borderColor`
  is the colour those axes read (transparent black when null) and an axis
  clamped to the edge ignores it. `checkFeatures` asks for
  `samplerBorderColor` when an axis clamps to the border
  (`clampsToBorder`), never for a colour no axis uses.
  `effectiveBorderColor` is the colour a border axis reads.
- **Breaking: `TraceColorTarget` and `TraceDepthTarget` are final classes**
  where they were records, with `ColorTarget`'s and `DepthTarget`'s
  defaults, and carry `layer`, and the depth target's `mipLevel`, `layer`,
  `face`, `depthReadOnly` and `stencilReadOnly`. A record literal becomes a
  constructor call. `TraceCreateTexture.spec` is a `TextureDescriptor`: a
  texture of any shape is recorded with its dimension, layers, levels,
  usage and label, and a pool's target still reads back as a
  `RenderTargetDescriptor`. A trace without the new keys reads as it did.
- **`.f3dtrace` is format version 2.** The keys above change what a replay
  draws, so a trace that carries them says a version an older reader
  refuses rather than replays wrong. A version 1 trace is lifted unchanged
  (absent keys read as their defaults); `test/fixtures/v2/frame.f3dtrace`
  holds a layered pass, a read-only depth and an array texture.
- **Breaking: `StencilFace` is gone.** No member of the HAL took it; which
  face a stencil state is for is `PassEncoder.setStencil`'s two parameters.
- **A pass over the attachment limit is a `DeviceResourceException`**
  (operation `beginRenderPass`) from `checkAttachmentLimit`, where it was an
  untyped `UnsupportedError`.
- **`DeviceLossReason.byName`** reads a logged reason back.
- **A pipeline-statistics set's stride is frozen**: the five counters, in
  `PipelineStatistic.values` order, for all of 1.x; `createQuerySet`'s doc
  names `pipelineStatisticsQuery`.
- **A handle says its shape once.** `TextureHandle.type` and
  `sliceCount` are read from `dimension`, and `StorageBuffer.hostReadable`
  from `usage`; `wrapTexture(type:)` and `wrapStorageBuffer(hostReadable:)`
  are still read when the newer field is absent, and throw an
  `ArgumentError` when the two disagree.
- **A 1D texture and a depth-bias clamp have their features.**
  `DeviceFeature.texture1D` and `DeviceFeature.depthBiasClamp`;
  `TextureDescriptor.checkFeatures` asks for the first, and the new
  `DepthBias.checkFeatures(features, backend:)` for `depthBias` and, for a
  non-zero clamp, the second. Both shapes were refused untyped before.
- **A release may come while submitted work still reads the handle.**
  `GraphicsDevice` states it for every `release…` member and `dispose`: the
  device defers destruction until the work is done, and `releaseTexture`'s
  doc no longer says the opposite.
- **The defaults name their own feature.** `readQueryResults` refuses the
  feature of the set's type (a timestamp set no longer names occlusion), and
  `beginTransferPass` opens a pass whose copies refuse by their features
  rather than refusing `bufferCopy` itself.
- **A recording says it did not trace a multiview pass.** A view mask is
  listed in `RecordingDevice.unrecorded` instead of traced as one view.
- **`GraphicsDevice.backendId`: one name a backend is matched by.**
  `backendName` is for people ("WebGL2", "the software rasteriser"); the
  id is what a `MaterialCompiler`'s `backend` and a plugin manifest give,
  compared exactly: `cpu`, `webgl`, `webgpu` and `impeller` for the
  engine's four, and the name in lower case by default for any other.
- **A descriptor says which features its fields need.**
  `SamplerDescriptor`, `BlendState`, `TextureDescriptor` and
  `BufferDescriptor` gain `checkFeatures(features, backend:)`, as
  `RenderPassDescriptor` had: a backend asks the descriptor at its
  entrance instead of mapping fields to features by hand, so a field a
  minor adds with its feature is refused by a backend written before it
  rather than ignored. Each feature is asked for alone: a comparison
  sampler no longer needs `samplerLodClamp` on the reference null backend
  and in the `--kind backend` template, which asked for it for any
  extended sampler.
- **A stage has a kind, and the bundle writes it.** `ShaderStageKind`
  (`vertex`, `fragment`, `compute`) is an open class, so mesh, task and
  ray stages can be added in a minor. `ShaderBundleStage` takes `kind:`
  beside `fragment:`, which is now derived from it. F3SB version 2 writes a
  stage's kind as its code, where version 1 wrote 1 for a fragment stage
  and 0 for any other, so a 1.0 reader took a compute stage for a vertex
  one; a version 1 bundle still reads as it did, and a kind code this
  reader does not know is refused as stale.
- **Breaking: `StageBindings` and `UniformMemberLayout` are classes.** Both
  were records, and a record cannot gain a field, so no binding kind
  (storage buffers, storage textures) and no array stride could be added
  to them in a minor. The fields and their names are the same; a literal
  `(blocks: …, samplers: …)` becomes `StageBindings(blocks: …, samplers:
  …)`, each field defaulting to empty, and `UniformMemberLayout.elements`
  defaults to one. Both compare by value, as the records did.
- **Breaking: `TraceDraw` and `RecordedCall` take named arguments.**
  `TraceDraw(pass, instanceCount:, firstIndex:, indexCount:)` and
  `RecordedCall(name, arguments:)`: an optional positional list can never
  grow by a named argument.
- **`RecordingDevice` forwards `createPipelineAsync` and
  `createComputePipelineAsync`** to the device it records, so a device that
  links off the thread still does under the recorder; the pipeline enters
  the trace when its link completes.
- **`DeviceFeature.viewportBeyondTarget`**: `setViewport` takes a
  rectangle that starts outside the target and reaches past it, and draws
  what falls on the target. The software rasteriser and WebGL2 list it;
  WebGPU, whose viewport must lie inside the attachment, and Impeller do
  not. Appended to `DeviceFeature.values`.
- **A pipeline the driver will not build skips its draws instead of
  failing the frame.** `PipelineRefusedException`, a `ResourceException` with an
  open `PipelineRefusalReason` (`compile`, `link`, `unsupportedFormat`,
  `deviceLost`, `other`), is reported to the device's new
  `GraphicsDevice.pipelineRefusals` rather than thrown from
  `PassEncoder.draw` or `createPipeline`. The draw is skipped, the backend
  builds the pipeline again at its next use, and after
  `PipelineRefusals.maxBuilds` (three) failed builds it stops trying. Each
  refusal is told once, through `PipelineRefusals.drain`. A lazily linking
  OpenGL ES driver refused one pair at the first draw, and that one pair
  failed every frame. The record has a default body, so a backend from
  outside this repository compiles as before and reports nothing until it
  calls `report`. `FakeBackend` takes `refusingPipelines` and
  `refusedBuilds` to play such a driver.
- **Compute has a placement (for outside backends).** `ComputePlacement`
  (`device`, `sidecar`, `cpu`), `ComputeExecutor` and `ComputeExecutors`
  name where a compute step runs and decide it: the drawing device's own
  compute, then a compute-only sidecar, then the CPU; a step that demands a
  placement runs there or is refused with `ComputePlacementException` and an
  open `ComputeRefusalReason`. `DeviceRegistry.addComputeDevice` and
  `computeExecutors` are how a backend offers a sidecar or a CPU device and
  how an engine opens them. A kernel travels in a bundle's new
  `ShaderBundle.kernelSection` (`encodeKernelSection`,
  `decodeKernelSection`), its `.f3dmat compute` source by stage name, and
  each device with compute translates it as it loads it.
- **Multiview in the contract (for outside backends).**
  `DeviceFeature.multiview`, `DeviceLimits.maxMultiviewViews` and
  `RenderPassDescriptor.viewMask`: one pass draws several views into the
  layers of an array target. No backend has it yet, so a masked pass is
  refused by `checkFeatures` with the feature named, and `ViewPasses.draw`
  draws the views one pass each through `RenderPassDescriptor.forView`.
- **Sharing between devices (for outside backends).** `SharedTexture` and
  `SharedBuffer` hand one device's writes to another: without a copy where
  both export and import a common `NativeHandleKind` and share a
  `GpuFence`, through host memory otherwise, which is what every backend
  does today. `GraphicsDevice` gains `shareableKinds`, `exportTexture`,
  `importTexture`, `exportBuffer`, `importBuffer`, `createFence`,
  `signalFence`, `waitFence`, `exportFence`, `importFence` and
  `releaseFence`, each refusing by default under
  `DeviceFeature.sharedTextures`, `sharedBuffers` or `sharedFences`;
  `wrapFence` is in `backend.dart`. Zero copy demanded where it is missing
  is `SharingException`, saying which half.
- **Seven names reserved for what comes after 1.0**:
  `variableRateShading`, `depthResolve`, `asyncCompute`, `shaderInt64`
  (with 64-bit atomics), `conservativeRasterization`, `depthBounds` and
  `presenterColorSpaces`. No call exists for them and no device may report
  one; a minor gives each its calls without anything else having taken the
  name.
- **Breaking (for outside backends): `BlendFactor`, `BlendOperation`,
  `CullMode`, `DepthRange`, `GeometryUsage`, `IndexType`, `LoadAction`,
  `MinMagFilter`, `MipFilter`, `PolygonMode`, `PrimitiveType`,
  `SamplerAddressMode`, `StencilOperation`, `StorageMode`, `StoreAction`,
  `TextureType` and `VertexStepMode` are open sets.** Each is a class with
  constants rather than an enum, so the value a later minor adds (another
  blend factor, a cull mode for both faces) does not break a backend written
  against this one. The constants, `values`, `name` and the enum's
  `toString` are as they were, and `byName` reads a name back (null for one
  this version does not know). A backend's `switch` over one ends with a
  wildcard that refuses the value by name, as the four here do.
  `FeatureStability`, `MapMode`, `PipelineStatistic`, `SamplerBorderColor`,
  `TextureDimension` and `TextureSampleKind`, new in this release, are open
  from the start. `CompareFunction`, `WindingOrder`, `StencilFace`,
  `FramebufferOrigin` and `StorageTextureAccess` stay enums, closed for
  good, and say why.
- **`UniformScratch`, in `backend.dart`**: one zeroed buffer per uniform
  block size, kept for the device's life, for a backend's
  `bindUniformBlock` to fill before its API copies it. Every backend here
  made a fresh list per block per draw, six to ten a mesh a view and four
  kilobytes for a skinned one's joints, all garbage the moment it was
  copied.
- **Breaking (for outside backends): `DeviceRegistry` is typed by its
  presenter.** `DeviceRegistry<P>` holds presenters of type `P`:
  `addPresenter` takes one and `presenterFor` answers one, where both used
  `Object` and every caller cast. `flutter3d_app`'s `platformDevices` makes
  a `DeviceRegistry<FramePresenter>`; a bare `DeviceRegistry()` is a
  `DeviceRegistry<Object>` and behaves as before. A backend's
  `register…Backend` still takes `DeviceRegistry`, and what it adds is
  checked against the registry's own type when it is added.
- **Breaking (for outside backends): `EncodedImageUpload.decodeTexture`
  throws where it answered null.** An image the platform will not decode is
  a `DeviceResourceException`, which a caller catches to decode on the CPU
  instead; the future completes with a `TextureHandle`, never null.
- **Breaking (for outside backends): `createStorageBuffer` is folded into
  `createBuffer`.** A storage buffer is `createBuffer(BufferDescriptor(
  lengthInBytes: n, usage: BufferUsage.standardStorage), contents: bytes)`,
  with `BufferUsage.hostReadable` for `hostReadable: true` and
  `BufferUsage.index` for `bindableAsIndices: true`; one call where there
  were two for one allocation. A backend drops its override and makes the
  storage usages in `createBuffer`. `RecordingDevice` records such a buffer
  as the `createStorageBuffer` event a trace has always carried, so traces
  read and replay as before. `dart run flutter3d_build:migrate` rewrites a
  call with no named arguments.
- **Breaking (for outside backends): `SynchronousBufferReadback` is not in
  the main library.** A stall belongs in a test or a tool, never a frame:
  a caller imports it from `package:flutter3d_hardware/testing.dart`, and a
  backend mixes it in from `backend.dart`. Its member and its meaning are
  unchanged.
- **Breaking (for outside backends): `PassEncoder.setBlendColor` takes a
  `LinearColor`**, the engine's one colour type, where it took a `Vector4`;
  `RecordedBlendColor.color` and `TraceSetBlendColor.color` hold one too. A
  trace writes it as the same four numbers, so a trace recorded before reads
  the same. An encoder of your own changes the parameter's type; a caller
  writes `setBlendColor(LinearColor(r, g, b, a))`, which `dart run
  flutter3d_build:migrate` does for it.
- **Breaking: `Recorded` is an `abstract base class`**, not `sealed`: a pass
  gains calls in minor releases, and each would have been a new case every
  exhaustive `switch` had to add. A `switch` over a `Recorded` ends with a
  wildcard; `migrate` adds one where it is missing.
- **Every feature-gated encoder member has a default body.** The
  1.0 members of `PassEncoder` (`drawIndexed`, `multiDraw`,
  `multiDrawIndirect`, `executeBundles`, the query, depth-bias,
  write-mask, depth-clamp and storage members, `bindUniformBytes`,
  `drawIndirect`, `drawNonIndexed`) and `setBlendColor`, the gated members
  of `ComputeEncoder` and every copy of `TransferEncoder` throw
  `UnsupportedCapabilityException` naming their feature unless a backend overrides
  them; `drawIndexed` with both bases zero is `draw`, and
  `setAlphaToCoverage` is ignored, as a device without it promises. An
  encoder from outside this repository written against 1.0.0 keeps
  compiling when a minor adds a member.
- **The dispose contract is written down and checked in debug builds.**
  `GraphicsDevice` says who owns a handle and what `dispose` promises on each
  backend. Disposing a texture, buffer, pipeline, query set or bundle twice
  asserts, and `debugCheckLive` (from `backend.dart`) is the check a backend
  makes before it uses a handle it was given; `FakePass` makes it at every
  bind. A `ShaderHandle`, handed by its library to every caller that names
  it, is not checked.
- **`FakeBackend.liveHandles`** lists what a test made and did not give back,
  oldest first, and `liveHandleCount` counts it: a leak on a fake is a handle
  still listed after the test has torn down what it built.
- **`backend.dart` is as stable as the contract.** The handle constructors
  and `debugCheckLive` are in the snapshot and gain only optional parameters
  within a major, so a backend written against 1.0.0 compiles against every
  1.x.

- **`UnsupportedCapabilityException` moved to `flutter3d_foundation`**, and
  `DeviceFeature` extends the foundation's `Capability`. Import the
  refusal from the foundation (or `package:flutter3d/flutter3d.dart`, which
  still exports it); its constructor, fields and sentence are unchanged.

- **A whole sRGB texture is refused for readback, not converted.**
  `readbackConverts` answers false for an sRGB format, so a backend sends
  it to `readbackRegionOf`, which refuses it with its own reason, as it
  already refused a region of one.
- **Breaking (for outside backends): `GraphicsDevice.lost` is every
  backend's obligation.** Its contract now says each backend reports there
  what its API lets it see, and at least its own `dispose` as
  `DeviceLossReason.destroyed`, with `isLost` answering for a caller that
  subscribed late. The signatures are unchanged, and the empty default
  still compiles; a backend of your own that inherits it reads as never
  lost, and owes the report.

- **Breaking: `Registration` is not re-exported.** It is
  `flutter3d_foundation`'s, imported from there.

- **Depends on `flutter3d_foundation` instead of the plugin API**: the
  exceptions it throws and the `Registration` its registries hand back are
  the foundation's, so the hardware layer needs no plugin contract.

- **`ShaderHandle.dispose`.** A stage belongs to the library that compiled
  it; dispose gives the caller's reference back, so the library forgets the
  handle, frees what the backend compiled for it where there is anything
  (WebGL deletes the shader object), and answers the name with a new handle
  next time. Pipelines already linked keep drawing, and a refresh no longer
  counts a disposed stage as in use. A backend's library passes
  `wrapShader(release:)`; `forgetShader` in `backend.dart` is the usual one.
- **`GraphicsDevice.releaseSampler`.** A `SamplerDescriptor` is a value, so
  there is nothing to dispose on it; a backend that keeps an object per
  distinct description (WebGPU, Impeller) drops it, and the others do
  nothing, which is the default.
- **Debug groups, markers and labels are in the trace.** `RecordingDevice`
  writes `pushDebugGroup`, `popDebugGroup`, `insertDebugMarker`
  (`TracePushDebugGroup`, `TracePopDebugGroup`, `TraceInsertDebugMarker`)
  and `setLabel` on a texture, geometry buffer, pipeline or storage buffer
  the trace made (`TraceSetLabel`, `TraceLabeled`), and a replay hands
  them to the replaying device. A trace with them is refused by name by a
  reader from before them, as any unknown event is.
- **Breaking: `ShaderBundleRefused` is `ShaderBundleException`** (decision
  H: a type that is thrown is named `*Exception`), with the same members.
  `decodeMaterialSection` throws it, naming the bundle, for a section that
  is not its payload, where it threw a bare `FormatException`.
- **Breaking: a trace that will not read throws `TraceFormatException`**, a
  `Flutter3dFormatException`, where `Trace.decode` threw the SDK's
  `FormatException`: no magic, a newer version, a header that is not JSON,
  an event or a value this build does not know.
- **The trace and the shader bundle are formats in the registry.**
  `Trace.format` (`f3d.trace`) and `ShaderBundle.format`
  (`f3d.shaderBundle`), with their fixtures, and `hardwareFormats` lists
  both for `coreFormats`.

- **Breaking: a device throws where it answered null.**
  `createTextureFromPixels`, `createCubeTextureFromPixels` and
  `createCubeRenderTarget` return a `TextureHandle`: a device without cubes
  throws `UnsupportedCapabilityException`, and pixels of the wrong size a new
  `DeviceResourceException`. `DeviceRegistry.open` throws a new
  `DeviceUnavailableException`, with each backend's refusal, rather than a
  `StateError`. A null travelled a long way from the call that declined; a
  throw names the call and the backend where it happened.
- **Breaking: one readback, one creator.** `GraphicsDevice.readPixels` is
  gone: `readback` converts the whole of a float target as it did, and throws
  where it answered null. `createTextureWithDescriptor` is `createTexture`,
  which takes any `TextureDescriptor`; `RenderTargetDescriptor` extends it,
  so every call that made a target is unchanged, and an allocator overrides
  `createTexture(TextureDescriptor)`. `dart fix` carries the renames.
- **Breaking: `readBufferSync` is a capability a device opts into**, the
  `SynchronousBufferReadback` mixin, rather than a member three of four
  backends answered with a refusal.
- **Breaking: the deprecated capability getters are gone**, as 1.0 is the
  window for it: the twelve `supportsX` getters, `supportsTextureFormat`,
  `maxAnisotropy` and `maxColorAttachments` on `GraphicsDevice`, and
  `DeviceCapabilityForwarders`, which answered them. `features`, `limits`
  and `textureFormatSupport` were already the answer; `migrate` rewrites
  each call.
- **Breaking: `TraceEvent` and `TracePassEvent` are `abstract base`, not
  `sealed`**, so a HAL call added in a 1.x minor adds a trace event without
  breaking anybody. A `switch` over them ends in a `default`; the replay's
  throws naming the event.
- **`GeometryBuffer.dispose()`**, the one teardown verb, as a texture has:
  a buffer from `uploadGeometry` gives itself back to its device once; a
  `slice` is a view and gives back nothing. `releaseGeometry` stays the
  device's half.
- **`DeviceRegistry.presenterFor` matches with `is`**, so a subclass of a
  registered device finds its presenter. `FakeBackend.lose` loses a fake
  device for a test of whoever listens to `lost`.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `RenderTargetSpec` is `RenderTargetDescriptor`, `SamplerOptions`
  is `SamplerDescriptor`, `VertexLayoutSpec` is `VertexLayoutDescriptor`.
  Every settings class is `final` with a `const` constructor and a
  `copyWith` over every field; a nullable field is reset with
  `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kMaterialSectionVersion` is
  `materialSectionVersion`. The values are the same; `dart fix` carries the
  renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `FakeBackend.disposed`, a field anybody could set, is the getter
  `isDisposed`; `PassEncoder.setDepthWrite`, `setDepthClamp` and
  `setAlphaToCoverage` take `{required bool enabled}`, so a call reads
  `setDepthWrite(enabled: false)`. `dart fix` carries the renames.
- **Breaking: one verb per job.** `TraceBlobWriter.take` is `drain`.
  `EncodedImageUpload.createTextureFromEncodedImage` is `decodeTexture`: it
  is asynchronous and decodes bytes, and `create` is the synchronous GPU
  verb. A backend that implements it renames its override.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `colour` is `color`, `colours` is `colors`. Only the Dart names
  changed: a file keeps the keys it was written with, and `dart fix`
  carries the renames.
- **Breaking: the HAL is base classes.** `GraphicsDevice`, the encoders
  (`PassEncoder` with the `CommandEncoder` and `RenderBundleEncoder`
  mixins, `ComputeEncoder`, `TransferEncoder`), `ShaderLibrary` and
  `LoadedShaderLibrary`, `TextureAllocator`, `MappedBuffer` and the
  `EncodedImageUpload` mixin are extended, not implemented, so a member a
  minor adds breaks no backend. Feature-gated members have bodies that
  throw `UnsupportedCapabilityException` through `refuse`; the deprecated `supportsX`
  getters are answered by the base class.
- **Debug groups, device loss, asynchronous pipelines and labels.**
  `pushDebugGroup`, `popDebugGroup` and `insertDebugMarker` on every
  encoder; `GraphicsDevice.lost` (a `Stream<DeviceLoss>`) and `isLost`;
  `createPipelineAsync` and `createComputePipelineAsync`; `setLabel` and
  `labelOf`; `releasePipeline`, `releaseComputePipeline` and
  `releaseRenderBundle`.
- **Breaking: handles are handed out, not made.** `TextureHandle`,
  `ShaderHandle`, `PipelineHandle`, `ComputePipelineHandle`,
  `StorageBuffer`, `GeometryBuffer`, `QuerySet` and `RenderBundle` have no
  public constructor; a backend wraps its own objects with the `wrap*`
  functions of `package:flutter3d_hardware/backend.dart`, naming its device
  as the owner, and the handle's `dispose` gives the object back.
- **Breaking: one registry per engine.** `DeviceRegistry` holds the
  backends an engine may open (`addBackend`, `open`) and the presenters
  that show their frames (`addPresenter`, `presenterFor`), each addition a
  `Registration`. `registerBackendOpener`, `openRegisteredDevice`,
  `registerDevicePresenter`, `lookUpDevicePresenter` and their
  registration types went with the global lists.
- **Breaking: `TextureFormat`, `VertexFormat` and `QueryType` are open
  sets.** Classes with constants: a `switch` over one needs a `_ =>` case;
  `name` is the wire name, and `byName` reads it back. `QueryType.feature`
  says what a query set needs.

- **A trace writes its own words for the HAL's enums**, from explicit tables
  (`trace_wire_names.dart`) rather than each value's Dart name. The words are
  the names as they were, so every trace reads as before; a rename in the API
  no longer changes what a trace says.
- **`UnsupportedCapabilityException` is a `CapabilityException`, not an
  `UnsupportedError`.** A device without a feature is a fact about the
  hardware that a correct program meets, not a programmer's mistake, so it is
  an exception like the rest of the engine's, under `Flutter3dException` from
  `flutter3d_plugin_api`. Its `message`, `feature`, `backend` and `reason` are
  what they were, and the constructor is `const`. A check for the refusal
  catches `UnsupportedCapabilityException` (or `CapabilityException`), not
  `UnsupportedError`.
- **Breaking:** `ShaderBundleException` extends `ResourceException` instead of
  implementing `Exception`, and it is the one type for a stale bundle too:
  `asset`, `refreshing` and `advice` carry what `flutter3d`'s
  `StaleShaderBundle` used to add, and `message` is the sentence to show.
- **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

- **Breaking: `RenderTargetPool.trim` returns the bytes it handed back.** It
  used to return nothing; a call that ignores the answer is unchanged.
  `RenderTargetPool.pooledBytes` and `lentBytes` say what the pool holds, and
  `TextureHandle.estimatedBytes` counts what a texture's texels need, every
  level, layer and sample, a compressed format by its blocks.

- **`DeviceFeature.reversedDepth` says where a reversed projection gains
  precision.** Clip depth in `[0, 1]` and a floating-point
  `defaultDepthStencilFormat`: every device draws a projection turned round
  correctly, and this is where doing so keeps depth precise to the horizon
  rather than merely correct. No call of its own; the renderer's
  `RenderSettings.reversedDepth` asks it. `DepthRange`'s note now says that
  WebGL2 reaches `zeroToOne` through `EXT_clip_control`.

- **A shader bundle the runtime cannot read says a rebuild cures it.**
  `ShaderBundleException.stale` is true when the bundle is sound but was built
  by another toolchain: a newer container, a newer section, or another SDK.
  A bundle is a build artifact and `flutter3d_build` rebuilds it when any of
  those versions moves, so a stale refusal at run time means a bundle the
  build did not make. Bytes that are not a bundle stay `stale: false`.
  `ShaderBundle.decode` reads every container version up to its own, and
  `decodeMaterialSection` every payload version up to the new
  `materialSectionVersion`.

- **A trace reads every older format.** `Trace.decode` takes every
  `.f3dtrace` version up to `Trace.formatVersion` through a migration list
  and refuses only a newer one, so a trace attached to a bug report still
  replays after an update. A version 1 fixture of the trace and the bundle
  lives under `test/fixtures/v1/`.

- **The `supportsX` getters are deprecated.** `supportsCompute`,
  `supportsWireframe`, `supportsTextureFormat`, `maxAnisotropy` and the other
  eleven on `GraphicsDevice` and `DeviceCapabilityForwarders` name their
  replacement — `features.has(DeviceFeature.x)`,
  `textureFormatSupport(format).sampled` or `limits` — and go in 2.0.0.
  Nothing in the repository asks them any more.

- **The HAL says it is implementable.** `GraphicsDevice`, the encoders,
  `ShaderLibrary`, `LoadedShaderLibrary`, `MappedBuffer` and
  `TextureAllocator` each say in their doc comment that outside code may
  implement them and that a capability added later arrives beside them rather
  than as a new member.

This release is the one published as **1.0.0**: from it on the package is
under strict semver, and `api/flutter3d_hardware.api` is the contract.

- **Capabilities are one typed answer.** `GraphicsDevice.features` is a
  `DeviceFeatures` set of `DeviceFeature` constants, `limits` a
  `DeviceLimits` of WebGPU-named numbers, and `textureFormatSupport(format)`
  a per-format table (sampled, filterable, renderable, blendable,
  multisample, resolve, depth-stencil, storage, read-write storage). A
  feature is a final class with const instances rather than an enum value,
  so a capability added in a minor release breaks no `switch`. The fifteen
  `supportsX` getters and `maxAnisotropy`/`maxColorAttachments` stay, and
  every backend now answers them from the set through
  `DeviceCapabilityForwarders`, so the old question and the new one cannot
  disagree. They are documented as superseded rather than `@Deprecated`,
  because the engine still asks them in about sixty places and the
  deprecation notice fails `flutter analyze`.

- **A refusal is one type.** Every call a feature gates throws
  `UnsupportedCapabilityException` — a `CapabilityException` naming the feature, the
  backend and the reason — on a device without it, before anything reaches a
  driver. `DeviceFeatures.require` is how a backend says so in the same words
  as every other, and `RenderPassDescriptor.checkFeatures` refuses a pass
  that names a layer, a mip level, an occlusion query set or timestamp
  writes the device cannot honour.

- **The contract covers what WebGPU and WebGL2 can do between them.**
  Texture arrays, 3D and cube-array textures through
  `createTextureWithDescriptor`, and `writeTexture` for any format, level and
  layer; general buffers (`createBuffer`, `writeBuffer`, `BufferUsage`),
  mapped staging (`mapBuffer`, `MappedBuffer`) and a synchronous
  `readBufferSync`; a `TransferEncoder` for buffer, texture and
  buffer–texture copies, `clearBuffer` and an explicit `resolveTexture`;
  storage buffers and storage textures in compute and render stages;
  `drawIndirect`, `dispatchIndirect`, `multiDraw`, `multiDrawIndirect` with a
  GPU-written count, `drawNonIndexed` and `drawIndexed` with a base vertex and
  first instance; occlusion, timestamp and pipeline-statistics query sets;
  render bundles; depth bias, colour write masks, depth clamp, min/max and
  dual-source blending; comparison, level-clamped and border-colour samplers;
  `bindUniformBytes` for integer and packed uniforms; and nineteen texture
  formats appended after the mirrored ones — the integer, packed and
  depth-only formats a storage texture or a reversed-Z target needs.
  `TextureFormatInfo` states every format's texel facts once.

- **Four futures are reserved, not built.** Ray queries, mesh shaders,
  bindless resources and immediate data are named `DeviceFeature`s that no
  backend may report and no call implements yet, so turning one on later is
  additive.

- **An API snapshot holds the surface.** `api/flutter3d_hardware.api` lists
  every public symbol and signature, and the repository's structure scan
  fails on any difference until `dart run api_snapshot --update` is run in
  its `tool/api`, which is the moment a version decision has to be made. The
  same snapshot now covers every published package.

- **`FakeBackend` reports features like a backend.** Its flags build the
  set, `extraFeatures` turns on more of it, and a 1.0 call is recorded as a
  `RecordedCall` where the fake has the feature and refused where it has not.
  `RecordingDevice` forwards every 1.0 call and lists the ones its trace
  format does not carry yet in `unrecorded`; samplers' new fields are traced.

- **A storage buffer a draw can bind as its indices** —
  `createStorageBuffer(bindableAsIndices: true)` and
  `StorageBuffer.asIndices`, for `H11`: a compute pass writes a draw's
  order and the draw reads it without a round trip through the CPU. The
  trace records it as geometry and replays it as such.

- **`ShaderLibraryStack`**: any number of libraries consulted in order, the
  first that answers winning — `P8`. What a game with more than one compiled
  material bundle hands a renderer.

- **`ShaderBundle.materialSection`**, with `encodeMaterialSection` and
  `decodeMaterialSection`: each stage's material-language source, by name —
  `P8`. The backend that compiles nothing compiles it, and a runtime reads a
  material's lighting model out of it.

- **`GraphicsDevice.supportsAlphaToCoverage` and
  `PassEncoder.setAlphaToCoverage`**: a fragment's alpha as the share of a
  multisampled pixel's samples it covers. WebGL2 and WebGPU answer true;
  Impeller, whose flutter_gpu has no such control, and the software
  rasteriser answer false and ignore the call. Traced as
  `TraceSetAlphaToCoverage`; `FakeBackend` takes the answer and `FakePass`
  records `RecordedAlphaToCoverage`. Every `PassEncoder` gains the method.

- **A draw can read a window of the bound indices.** `PassEncoder.draw` takes
  `firstIndex` and `indexCount`, so one buffer holding a model's every part is
  bound once and drawn a part at a time. Leaving both out draws the whole
  binding, as before. Every implementation of `PassEncoder` changes its
  signature. A window past the end of the binding is refused with a
  `RangeError` by `indexWindow`, which every backend calls, rather than left
  to four drivers that answer it four different ways. Traces record the
  window only when there is one, so older traces read as they were recorded.

- **A device can decode an image itself.** `EncodedImageUpload` is an
  optional interface a `GraphicsDevice` may also implement:
  `decodeTexture` takes a PNG, JPEG, WebP or GIF as it is,
  decodes it with the platform's decoder, scales it to a `maxDimension`
  while decoding, and builds the mip chain on the GPU. The WebGL2 and WebGPU
  devices implement it; every other device is asked nothing new.
  `cappedImageSize` is the fit-inside-a-square arithmetic every cap uses, and
  `encodedImageSize` reads an image's size from its header so the cap can be
  applied before the decode rather than after it.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.0

**Breaking: `PassEncoder.bindTexture` returns `bool`.** False when the stage
declares no such sampler, never a throw, asked of the stage and not of the
program; a backend with no reflection answers true, as it does for
`bindUniformBlock`. Every implementation of `PassEncoder` changes its
signature. Until now each backend answered a slot the stage lacks its own way:
Impeller threw, WebGL and WebGPU did nothing, the software rasteriser bound it.

**`bindPipeline` forgets every binding, on every backend.** Uniform blocks,
textures, vertex slots and the index buffer, as `clearBindings` does, even
when the same pipeline is bound again. The contract said a backend was "free
to" drop them, and one kept them, which hid a missing bind there.

**A declared slot left unbound is the caller's mistake**, named by a backend
that can see it and never served another draw's resource.

**Breaking for a backend: `GraphicsDevice` has eleven new members**, the whole
of the 0.8 cycle's contract declared at once: `supportsGpuTimestamps`,
`onGpuTimings`, `supportsCompute`, `createStorageBuffer`,
`createComputePipeline`, `beginComputePass`, `readBuffer`,
`releaseStorageBuffer`, `supportsFloat32Filtering`, `supportsIndependentBlend`
and `hdrOutputFormats`. Each backend is its own package on a caret range of
this one, so a member added in 0.8.1 would break every backend published
before it; declaring them all now means no patch has to. A class that
implements the interface outside this repository stops compiling until it
answers all eleven, and answering false or empty and throwing
`UnsupportedError` from the creators is a complete answer. Code that only
calls a device compiles as it did.

**Compute has a shape.** `StorageBuffer`, `ComputePipelineHandle` and
`ComputeEncoder` (`bindPipeline`, `bindStorageBuffer`, `bindUniformBlock`,
`dispatch`, `submit`) follow the render pass's rules: a binding the stage does
not declare answers false, and `bindPipeline` forgets every binding.
`readBuffer` reads back a buffer created with `hostReadable: true`. WebGPU and
the software rasteriser run it in 0.8.0; Impeller and WebGL2 answer
`supportsCompute` with false, so ask it first. `H6`

**A pass can say how long the GPU spent in it.** `RenderPassDescriptor.label`
names a pass to a GPU debugger and to `onGpuTimings`, whose listener gets a
`GpuFrameTimings` (the frame's number and a `GpuPassTiming` per labelled pass,
in microseconds) a frame or two after the frame was drawn, since a timestamp
can only be read once the GPU has written it. Only WebGPU answers
`supportsGpuTimestamps` with true, where the adapter grants `timestamp-query`.
A backend with nowhere to put a label ignores it. `H2`

**A pass can load the depth an earlier pass stored.** `DepthTarget.loadAction`
and `DepthTarget.storeAction` default to `LoadAction.clear` and
`StoreAction.dontCare`, which is what every pass did before, so a descriptor
that names neither opens the same pass. Weighted blended transparency is the
one caller: its transparent draws test against the depth the opaque pass
left. A texture another pass loads must be stored and must not be
`StorageMode.deviceTransient`, which on Apple GPUs has no memory to load
from.

**`setBlend`'s attachment index is honoured where `supportsIndependentBlend`
is true**: Impeller, WebGPU, the software rasteriser for its first two
attachments, and WebGL2 with `OES_draw_buffers_indexed`. Elsewhere the index
is ignored and attachment zero takes the state, as before. A caller that wants
two attachments blended differently sets attachment zero first and the others
after it, which draws the same pass on all four backends.

**A stage says what its compiled function kept.** `ShaderHandle.kept` (a
`StageBindings`: the blocks and samplers the compiler left a slot for) and
`ShaderHandle.layouts` (each block's members as `UniformMemberLayout`s) are
filled by every backend for the engine's own stages, from tables in
`flutter3d_shaders` that a test holds to a fresh compile. An encoder refuses
a block or sampler the stage dropped before anything reaches the driver,
which makes the 0.7.1 crash (an unlit draw handed a light list its Metal
function had no slot for) impossible whatever a caller asks.
`mayBindBlock` and `mayBindSampler` ask the same question. A stage from an
application's own bundle has neither table and is null in both.

**A uniform block can be one object.** `UniformBlock` is the base of the
classes `flutter3d_shaders` now generates, one per block with a
preallocated `Float32List` per member, so a caller fills fields the compiler
checks and builds no map per draw. `PassEncoder.bindBlock(stage, block)`
binds one with only the members that stage's layout has, since one block name
can be wider in one stage than another. `bindUniformBlock` and its map are
unchanged. `H1`

**`package:flutter3d_hardware/trace.dart`, new: a frame kept as a file.**
`RecordingDevice` wraps any `GraphicsDevice`, passes every call through and
keeps it as a `TraceEvent`, with resources named by creation order and every
payload copied. `Trace` encodes and decodes the `.f3dtrace` format (a JSON
header and one blob), and `replayTrace` issues a trace against another device
and returns a `TraceReplay` with what it read back. `TraceEvent` is sealed
and has a variant for every call of the contract, compute included. It is a
library of its own because an application draws without it; recording costs
a copy of every upload and uniform block for as long as the events are kept.
`H3`

**`FakeBackend` takes `stageBindings`**, a table of what each stage declares,
and holds binds to it: false for a slot a stage lacks, and every declared slot
a draw leaves unbound in `bindingViolations`. `RecordedTexture` records the
stage it was bound through, and `FakePass` records a copy of each bound
block's members, as every real backend copies at the bind: a test that
refilled one block object per draw used to see the last draw's values in
every recorded bind. `FakeBackend` answers false or empty to the eleven new
members.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** `GraphicsDevice.present` is gone. It was the one member that
returned a Flutter `Widget`, and the one reason this package depended on
Flutter at all. `FakeBackend`'s own override, a bare `throw
UnsupportedError`, is deleted rather than migrated. Nothing else in this
package names Flutter; it resolves on the Dart VM alone now, and its tests
run under plain `dart test`.

**`registerBackendOpener`/`openRegisteredDevice` and
`registerDevicePresenter`/`lookUpDevicePresenter`, new.** What replaced
`present` is a registry a backend adds itself to rather than a fixed list an
assembly layer would have to already know every entry of — a hardware
abstraction layer that a new backend could only extend by editing another
package's source was not one. Opening a device names no framework, so the
whole of that registry lives here, typed; presenting one returns a Flutter
`Widget`, which this package still must not name, so only the generic half
— registered and looked up by a device's own runtime `Type`, holding
whatever a caller registered as `Object` — lives here. `flutter3d_app`
supplies the typed `FramePresenter` shape and the cast back to it for the
four backends this repository ships, and is not required for a fifth.

**Breaking for a backend, and for nobody else.** `GraphicsDevice` has three
new abstract members, `overwriteGeometry`, `overwriteTexture` and
`maxColorAttachments`. A class that implements the interface outside this
repository stops compiling until it answers all three. Code that only calls a
device compiles as it did.

**`overwriteGeometry` writes into a buffer the device already made.** It takes
the target `GeometryBuffer`, an offset in bytes and the bytes, and throws
`ArgumentError` when `offsetInBytes + bytes.lengthInBytes` runs past
`target.lengthInBytes`. The offset is measured inside the view it is given, so
a write through `GeometryBuffer.slice()` lands where the slice says. The new
bytes are visible from the next pass; a pass already encoded draws what it was
handed. Before this the only way to change a vertex was `uploadGeometry` again.

**`overwriteTexture` patches a rectangle of a texture's base level.** `region`
is a `ScreenRect` and defaults to the whole texture, and the bytes are RGBA8,
row-major from the top, the way `readback` returns them. It accepts the two
formats in `readbackFormats` and throws `UnsupportedError` for any other,
compressed ones included, and for a `mipLevel` other than zero: patching one
level of a chain would leave the rest stale with nothing saying so. It returns
a `Future` because flutter_gpu can only overwrite a whole level, so that
backend reads the level back, patches it and writes it again; the other three
complete in the same turn.

**`maxColorAttachments`, and a pass that asks for more throws.** On Impeller's
OpenGL ES path a second colour attachment reaches an `FML_CHECK` and the
process stops, in release too. A device now says how many it can open, and
`RenderPassDescriptor.checkAttachmentLimit(limit, backend:)` is what each
backend calls on the way into `beginRenderPass`, so all four refuse with the
same `UnsupportedError`, which names the backend and the limit.

**A registration can be taken out again.** `registerBackendOpener` returns a
`BackendRegistration` and `registerDevicePresenter` a `PresenterRegistration`,
each with `undo()`. A test suite run in one process kept a fake backend
registered for every file after the one that registered it, and an empty frame
compares equal to another empty frame. Undoing a fallback puts back the
fallback it displaced, and `undo()` does nothing once a later registration has
replaced the one it belongs to. Callers that ignored the old `void` return are
unaffected.

**`FakeBackend` follows all of it.** It records `overwrites` and
`overwrittenTextures` with the same bounds and format checks a real device
makes, takes `maxColorAttachments` in its constructor with a default of 2, and
`supportsOffscreenMsaa` is a field a test can set to false.

**The archive carries a skill.** `skills/flutter3d-hardware-backend-contract/`
is a `SKILL.md` for a coding agent that writes a backend or calls
`GraphicsDevice` directly. A project depending on this package installs it
with `dart run skills@ get`.

## 0.6.0

* **Nothing of its own changed.** Every file under `lib/` is byte for byte what
  0.5.1 put on pub.dev — the vocabulary, the fourth bundle section and the
  format version included. This package depends on no sibling, so it has no
  floor to move either; it takes the set's number because four backends and an
  engine now declare `^0.6.0` against it, and one number naming one tree is what
  makes that declaration mean the combination CI actually resolved.
* Nothing is deprecated, renamed or removed. Code written against 0.5.1
  compiles unchanged.

## 0.5.1

* **`ShaderBundle.webgpuSection`, and the format version stays at 1.** A fourth
  backend needs a fourth section, and the container was already built to take
  one: the section table is a count followed by that many name-to-bytes pairs,
  and the only version gate is equality, so a bundle carrying WGSL is read by
  the Impeller and WebGL backends exactly as it was before — they count four,
  take theirs, and carry the rest through untouched. The doc comment says the
  two things the neighbouring sections do not have to. First, the payload holds
  reflection beside the code — uniform block names with member offsets,
  group-and-binding pairs for textures and samplers, attribute locations by
  name — because a compiled WGSL module will not answer where anything landed,
  and code without those answers is code a device can compile and cannot bind.
  Second, the payload versions itself, separately, because the shape of that
  reflection is an agreement between one packer and one backend and will move
  again while the container does not.
* **The SDK check is false for WGSL, on purpose.** `compiledFor` compares the
  token `impellerc` was pinned to; there is no `impellerc` in the WebGPU path
  at all, because WGSL is text the browser compiles when the page loads. A
  bundle carrying only that section leaves `sdk` empty and the check answers
  false forever. Written down so the next reader does not take it for an
  oversight and invent a version to compare.
* **`WindingOrder` says the winding is measured in clip space.** No behaviour
  changes; the sentence is one a reader otherwise pays for in test triangles,
  because a transform that mirrors flips the facing without touching the order
  the vertices were given in.

## 0.5.0

* No API change. Released with the set so every floor in the workspace moves
  together; see `doc/boundary-0.5.0.md` for what the release is.

## 0.4.2

* **`bindUniformBlock`'s contract says which of the two failures is an error.**
  A block the compiler dropped is false; a block missing a member the caller
  named throws. The doc comment used to promise the opposite for members, with
  a reason that did not hold, and the two hardware backends had drifted apart
  under it. A backend with no reflection of its shaders is not asked to tell
  the two apart — the software rasteriser hands the block to a Dart shader that
  looks up what it needs by name — and the conformance suite asks a backend
  which kind it is rather than assuming.
* **`SamplerOptions.anisotropy` and `GraphicsDevice.maxAnisotropy`.** A
  floor seen along its length covers a footprint a few texels tall and many
  wide, and a trilinear sampler picks one level for the whole of it — the
  level that stops the long axis aliasing blurs the short one. The field is
  a count of taps along that long axis, one by default so every picture is
  the bytes it was, checked at construction to sit on a trilinear sampler
  because that is flutter_gpu's rule and the taps are taken across the
  chain, and clamped by every backend to what the device answers, so
  sixteen is a safe thing to ask for. The device getter is there to decide
  with rather than to guard: the bridge asks it once per level. `FakeBackend`
  answers sixteen and can be told otherwise. `withAnisotropy` copies a
  sampler with the one field a caller decides at run time.
* **`GraphicsDevice.loadShaders`: a shader bundle arrives as bytes.** The
  one way a shader reaches a device without being an asset, for an editor
  that rebuilds a bundle and wants to see it without restarting and for an
  application that ships a look the engine never heard of and wants it on
  every backend. `ShaderBundle` is the container — a header naming the
  bundle, the SDK it was compiled on and the stages it claims, then one
  section per backend — with `encode`/`decode` checked against each other.
  `LoadedShaderLibrary` is what comes back: a `ShaderLibrary` with `refresh`,
  which reparses new bytes in place and **keeps the identity of every handle
  already handed out**. `ShaderBundleRefused` is the one exception a device
  answers when it will not load a bundle, and it names the bundle: never an
  empty library, which would fail at the first draw naming a stage rather
  than the file to rebuild.
* `FakeBackend.loadShaders` and `FakeLoadedShaderLibrary`, which keep the
  same identity promise so a test of a reload path proves something;
  `FakeBackend.linkedPipelines` records every pair linked, in order, so a
  test can tell a frame that relinked from one that did not.
* **A loaded library lives as long as the device**, and `loadShaders` now
  says so: there is no release, because the handles it handed out are held
  by whatever resolved them, so an application whose shaders change loads
  one bundle and refreshes it in place. `LoadedShaderLibrary` also says what
  a pipeline linked before a refresh does until it is dropped — draws the
  code it had, on every backend — since one backend did not keep that.
* **A refresh that drops a stage in use is refused, naming the stage.** The
  other half of the identity promise, and `LoadedShaderLibrary.refresh` now
  says so: a handle is the renderer's for its lifetime, so a bundle that no
  longer names that stage would leave a live handle over nothing — a stale
  pipeline on one backend, a link error on another. Every backend and the
  fake refuse it the same way, before anything is swapped, and the
  conformance suite holds them to it.
* `ShaderBundle.decode` refuses a string field that is not UTF-8 as a
  `ShaderBundleRefused`, rather than letting the decoder's own
  `FormatException` out as the one exception that was not a refusal.
* `package:flutter3d_hardware/shader_bundle.dart` exports the container on
  its own, with no Flutter behind it: the barrel reaches `package:flutter`
  through `GraphicsDevice`, and the tool that packs a bundle is a `dart run`
  script.
* **`GraphicsDevice.readback`.** The pixels of a texture, or a region of it,
  as the passes submitted *before* the call left them, answered without
  stalling on the GPU — a copy queued in order and a future that resolves when
  the queue reports it done, a frame or two later. `readPixels` stays for the
  golden run and the probes, where the caller has stopped drawing and can
  afford to wait; this is for a caller still drawing that wants last frame's
  answer while this frame goes on: an exposure meter, an editor's pick. What
  cannot be read — tile memory, a multisampled target, a cube, a region past
  the edge — is refused with an `ArgumentError` by `readbackRegionOf`, once,
  so every backend refuses alike. A backend outside this repository has to add
  the member.
* **A readback is linear eight-bit RGBA or it is refused.**
  `readbackFormats` names two layouts — `r8g8b8a8UNormInt` and
  `b8g8r8a8UNormInt`, the same four bytes in either order — and
  `readbackRegionOf` refuses any other format by name. The contract promises
  the same bytes on every backend, and a half-float target broke it three
  ways: on WebGL2 `readPixels(RGBA, UNSIGNED_BYTE)` of a float attachment is
  an `INVALID_OPERATION` that leaves the pack buffer at zeros and the future
  completing successfully with a black picture; flutter_gpu converted through
  `toByteData`; the software rasteriser clamped its floats. A float texture is
  read through `readPixels`, or drawn into an eight-bit target first, which is
  what the exposure meter's luminance pass is for.
* **The sRGB twins are refused too, with a message of their own.** They were
  admitted on the grounds of being eight bits per channel, which is the wrong
  test: the question is whether three backends hand back the same bytes, and
  for an encoded texture nothing said they would — flutter_gpu reads through
  `asImage().toByteData(rawRgba)`, which may hand back the linear values the
  encoding stands for, WebGL2 hands back what is stored, and the software
  rasteriser rounds its own floats. Nothing asked: every readback target the
  engine declares is `r8g8b8a8UNormInt`, so the two formats were a promise no
  conformance check ever made. The refusal points at the same texture's
  `UNormInt` layout rather than at drawing it into another target, because
  that is the different fix a different mistake needs.
* `FakeBackend.readback` records what was asked — texture and region — and
  answers zeros unless `answerReadback` says otherwise, so a test can be the
  device that saw a dark frame or a particular id.
* **The stencil, whole.** `StencilState` — compare, the three operations,
  two eight-bit masks — with `StencilOperation` and `StencilFace` mirrored
  from flutter_gpu value for value; `PassEncoder.setStencil` for one face or
  both and `setStencilReference` beside it; the same three fields on
  `PassState`, emitted after depth; and `DepthTarget` saying how its stencil
  is loaded, stored and cleared. A pass starts with the test off on both
  faces, whatever the pass before it set.
* **`GraphicsDevice.supportsStencil`**, to ask before configuring a test
  against an attachment that has none, and `TextureFormatStencil.hasStencil`
  for the formats that carry one.
* **`StencilState.narrowReference`**, which is where "eight bits" is decided
  once instead of three times. Left to themselves a software rasteriser wraps
  an out-of-range reference, GL clamps it and flutter_gpu forwards it, so the
  same value meant three things; every backend narrows through this now.
* **`BlendState.keepDestination`**: zero from the source, one from the
  destination. flutter_gpu has no colour write mask and a discarded fragment
  writes no stencil, so this is the one way a draw marks the stencil and
  leaves the picture alone.
* `FakeBackend` can be told it has no stencil, and `FakePass` records the
  stencil state and reference it was left with.
* **A colour attachment names a face and a level.** `ColorTarget.face` picks
  a face of a cube in the order the uploads take them, `ColorTarget.mipLevel`
  a level below the base, and a pass's initial viewport covers the level.
  What a reflection probe is drawn into, and the first time anything in the
  engine renders into a face or a mip.
* **`GraphicsDevice.createCubeRenderTarget`** allocates a cube a pass may
  draw into, device-private and empty, with a chain of the length asked for
  and trimmed to what the device will hold; **`supportsRenderToMip`** says
  whether a level below the base can be attached at all, which is the one
  capability that splits flutter_gpu by platform. `FakeBackend` records both
  and answers the capability either way.
* **`PassEncoder.setBlendColor`, and `GraphicsDevice.supportsBlendColor`
  beside it.** Four `BlendFactor` values read a blend constant nothing could
  set, so a `BlendState` naming one threw on the software rasteriser and
  evaluated to zero on the other two — a plausible picture with a term missing
  from it. The setter is the missing half; the capability is there because
  flutter_gpu exposes no blend-constant setter at all, and a backend answering
  false must now refuse both the setter and a state naming one of the four
  rather than drawing it as zero. `BlendState.usesBlendColor` is where that
  list of four lives, so a backend cannot go on accepting a value the enum
  grows later.

## 0.4.1

* **`GraphicsDevice.supportsTextureFormat`.** The question a block-compressed
  format needs asked and none of the backends was asking: every value of
  `TextureFormat` has a name everywhere, and BC is a desktop family, ETC2 a
  mobile one, ASTC newer still. A loader asks before it uploads and a no is a
  texture left out with a reason, not an `ArgumentError` out of an allocation.
  A backend outside this repository has to add the member; the three inside
  answer from flutter_gpu's capability, the WebGL2 context's extensions, and a
  constant no for anything compressed.
* `TextureFormatCompression`: `isCompressed` and `blockLayout` for every
  block-compressed value, the one source every backend now reads.
* `FakeBackend` records the mip chain each upload came with and can be told
  which formats to refuse.

## 0.4.0

* **A loan that outlives a `trim` goes back to the allocator.** It used to be
  refiled under its retired pre-resize spec on release, where no acquire would
  ever match it — parked until the next trim. The pool now hands it straight
  back, keeps the throw-on-double-release contract, and has tests for the
  whole shape.

## 0.3.0

* `createCubeTextureFromPixels` takes mip levels, which is what image-based
  lighting needs and what a hand-built chain has to be uploaded through.
* `LayeredShaderLibrary` puts an application's own bundle in front of the
  engine's without replacing it.

## 0.2.0

* `PassEncoder` split from `CommandEncoder`, so a contributor drawing into
  somebody else's pass cannot end it.
* A render target pool that releases by identity and waits out the frames in
  flight, and capability questions a backend answers rather than guesses at.

## 0.1.0

* The vocabulary an engine writes a frame in: texture and buffer handles,
  formats, render targets, pipelines, a command encoder and a shader library.
* No implementation of its own. What it names is what a backend must answer to,
  and what the engine may assume.

* **`SamplerOptions.anisotropy` and `GraphicsDevice.maxAnisotropy`.** A
  floor seen along its length covers a footprint a few texels tall and many
  wide, and a trilinear sampler picks one level for the whole of it — the
  level that stops the long axis aliasing blurs the short one. The field is
  a count of taps along that long axis, one by default so every picture is
  the bytes it was, checked at construction to sit on a trilinear sampler
  because that is flutter_gpu's rule and the taps are taken across the
  chain, and clamped by every backend to what the device answers, so
  sixteen is a safe thing to ask for. The device getter is there to decide
  with rather than to guard: the bridge asks it once per level. `FakeBackend`
  answers sixteen and can be told otherwise. `withAnisotropy` copies a
  sampler with the one field a caller decides at run time.
* **`GraphicsDevice.loadShaders`: a shader bundle arrives as bytes.** The
  one way a shader reaches a device without being an asset, for an editor
  that rebuilds a bundle and wants to see it without restarting and for an
  application that ships a look the engine never heard of and wants it on
  every backend. `ShaderBundle` is the container — a header naming the
  bundle, the SDK it was compiled on and the stages it claims, then one
  section per backend — with `encode`/`decode` checked against each other.
  `LoadedShaderLibrary` is what comes back: a `ShaderLibrary` with `refresh`,
  which reparses new bytes in place and **keeps the identity of every handle
  already handed out**. `ShaderBundleRefused` is the one exception a device
  answers when it will not load a bundle, and it names the bundle: never an
  empty library, which would fail at the first draw naming a stage rather
  than the file to rebuild.
* `FakeBackend.loadShaders` and `FakeLoadedShaderLibrary`, which keep the
  same identity promise so a test of a reload path proves something;
  `FakeBackend.linkedPipelines` records every pair linked, in order, so a
  test can tell a frame that relinked from one that did not.
* **A loaded library lives as long as the device**, and `loadShaders` now
  says so: there is no release, because the handles it handed out are held
  by whatever resolved them, so an application whose shaders change loads
  one bundle and refreshes it in place. `LoadedShaderLibrary` also says what
  a pipeline linked before a refresh does until it is dropped — draws the
  code it had, on every backend — since one backend did not keep that.
* **A refresh that drops a stage in use is refused, naming the stage.** The
  other half of the identity promise, and `LoadedShaderLibrary.refresh` now
  says so: a handle is the renderer's for its lifetime, so a bundle that no
  longer names that stage would leave a live handle over nothing — a stale
  pipeline on one backend, a link error on another. Every backend and the
  fake refuse it the same way, before anything is swapped, and the
  conformance suite holds them to it.
* `ShaderBundle.decode` refuses a string field that is not UTF-8 as a
  `ShaderBundleRefused`, rather than letting the decoder's own
  `FormatException` out as the one exception that was not a refusal.
* `package:flutter3d_hardware/shader_bundle.dart` exports the container on
  its own, with no Flutter behind it: the barrel reaches `package:flutter`
  through `GraphicsDevice`, and the tool that packs a bundle is a `dart run`
  script.
* **`GraphicsDevice.readback`.** The pixels of a texture, or a region of it,
  as the passes submitted *before* the call left them, answered without
  stalling on the GPU — a copy queued in order and a future that resolves when
  the queue reports it done, a frame or two later. `readPixels` stays for the
  golden run and the probes, where the caller has stopped drawing and can
  afford to wait; this is for a caller still drawing that wants last frame's
  answer while this frame goes on: an exposure meter, an editor's pick. What
  cannot be read — tile memory, a multisampled target, a cube, a region past
  the edge — is refused with an `ArgumentError` by `readbackRegionOf`, once,
  so every backend refuses alike. A backend outside this repository has to add
  the member.
* **A readback is linear eight-bit RGBA or it is refused.**
  `readbackFormats` names two layouts — `r8g8b8a8UNormInt` and
  `b8g8r8a8UNormInt`, the same four bytes in either order — and
  `readbackRegionOf` refuses any other format by name. The contract promises
  the same bytes on every backend, and a half-float target broke it three
  ways: on WebGL2 `readPixels(RGBA, UNSIGNED_BYTE)` of a float attachment is
  an `INVALID_OPERATION` that leaves the pack buffer at zeros and the future
  completing successfully with a black picture; flutter_gpu converted through
  `toByteData`; the software rasteriser clamped its floats. A float texture is
  read through `readPixels`, or drawn into an eight-bit target first, which is
  what the exposure meter's luminance pass is for.
* **The sRGB twins are refused too, with a message of their own.** They were
  admitted on the grounds of being eight bits per channel, which is the wrong
  test: the question is whether three backends hand back the same bytes, and
  for an encoded texture nothing said they would — flutter_gpu reads through
  `asImage().toByteData(rawRgba)`, which may hand back the linear values the
  encoding stands for, WebGL2 hands back what is stored, and the software
  rasteriser rounds its own floats. Nothing asked: every readback target the
  engine declares is `r8g8b8a8UNormInt`, so the two formats were a promise no
  conformance check ever made. The refusal points at the same texture's
  `UNormInt` layout rather than at drawing it into another target, because
  that is the different fix a different mistake needs.
* `FakeBackend.readback` records what was asked — texture and region — and
  answers zeros unless `answerReadback` says otherwise, so a test can be the
  device that saw a dark frame or a particular id.
* **The stencil, whole.** `StencilState` — compare, the three operations,
  two eight-bit masks — with `StencilOperation` and `StencilFace` mirrored
  from flutter_gpu value for value; `PassEncoder.setStencil` for one face or
  both and `setStencilReference` beside it; the same three fields on
  `PassState`, emitted after depth; and `DepthTarget` saying how its stencil
  is loaded, stored and cleared. A pass starts with the test off on both
  faces, whatever the pass before it set.
* **`GraphicsDevice.supportsStencil`**, to ask before configuring a test
  against an attachment that has none, and `TextureFormatStencil.hasStencil`
  for the formats that carry one.
* **`StencilState.narrowReference`**, which is where "eight bits" is decided
  once instead of three times. Left to themselves a software rasteriser wraps
  an out-of-range reference, GL clamps it and flutter_gpu forwards it, so the
  same value meant three things; every backend narrows through this now.
* **`BlendState.keepDestination`**: zero from the source, one from the
  destination. flutter_gpu has no colour write mask and a discarded fragment
  writes no stencil, so this is the one way a draw marks the stencil and
  leaves the picture alone.
* `FakeBackend` can be told it has no stencil, and `FakePass` records the
  stencil state and reference it was left with.
* **A colour attachment names a face and a level.** `ColorTarget.face` picks
  a face of a cube in the order the uploads take them, `ColorTarget.mipLevel`
  a level below the base, and a pass's initial viewport covers the level.
  What a reflection probe is drawn into, and the first time anything in the
  engine renders into a face or a mip.
* **`GraphicsDevice.createCubeRenderTarget`** allocates a cube a pass may
  draw into, device-private and empty, with a chain of the length asked for
  and trimmed to what the device will hold; **`supportsRenderToMip`** says
  whether a level below the base can be attached at all, which is the one
  capability that splits flutter_gpu by platform. `FakeBackend` records both
  and answers the capability either way.

## 0.4.1

* **`GraphicsDevice.supportsTextureFormat`.** The question a block-compressed
  format needs asked and none of the backends was asking: every value of
  `TextureFormat` has a name everywhere, and BC is a desktop family, ETC2 a
  mobile one, ASTC newer still. A loader asks before it uploads and a no is a
  texture left out with a reason, not an `ArgumentError` out of an allocation.
  A backend outside this repository has to add the member; the three inside
  answer from flutter_gpu's capability, the WebGL2 context's extensions, and a
  constant no for anything compressed.
* `TextureFormatCompression`: `isCompressed` and `blockLayout` for every
  block-compressed value, the one source every backend now reads.
* `FakeBackend` records the mip chain each upload came with and can be told
  which formats to refuse.

## 0.4.0

* **A loan that outlives a `trim` goes back to the allocator.** It used to be
  refiled under its retired pre-resize spec on release, where no acquire would
  ever match it — parked until the next trim. The pool now hands it straight
  back, keeps the throw-on-double-release contract, and has tests for the
  whole shape.

## 0.3.0

* `createCubeTextureFromPixels` takes mip levels, which is what image-based
  lighting needs and what a hand-built chain has to be uploaded through.
* `LayeredShaderLibrary` puts an application's own bundle in front of the
  engine's without replacing it.

## 0.2.0

* `PassEncoder` split from `CommandEncoder`, so a contributor drawing into
  somebody else's pass cannot end it.
* A render target pool that releases by identity and waits out the frames in
  flight, and capability questions a backend answers rather than guesses at.

## 0.1.0

* The vocabulary an engine writes a frame in: texture and buffer handles,
  formats, render targets, pipelines, a command encoder and a shader library.
* No implementation of its own. What it names is what a backend must answer to,
  and what the engine may assume.
