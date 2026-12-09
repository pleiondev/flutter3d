# The hardware abstraction layer

`flutter3d_hardware` is the interface the engine draws through and a graphics
backend implements. This file describes all of it, for two readers: a
contributor changing the engine or one of its five backends, and the author of
a backend outside the repository (Vulkan, Metal without Flutter GPU, a
console, a headless server renderer).

The authority is the API snapshot,
[`api/flutter3d_hardware.api`](api/flutter3d_hardware.api): every public
name and signature below is checked against it. The rationale behind the
rules lives elsewhere and is linked rather than repeated:
[ARCHITECTURE.md §7](../../ARCHITECTURE.md#7-the-backend-contract) for the
backend contract, [CONTRACTS.md, "The shader ABI"](../../docs/CONTRACTS.md#the-shader-abi)
for what shaders agree on, [CONTRIBUTING.md, "The API is a snapshot"](../../CONTRIBUTING.md#the-api-is-a-snapshot)
for what counts as a break, and the site's
[backend guide](https://flutter3d.pleion.dev/core/backends/) for the
walkthrough.

Contents:

1. [What the HAL is and is not](#what-the-hal-is-and-is-not)
2. [The stability promise](#the-stability-promise)
3. [`GraphicsDevice`](#graphicsdevice)
4. [Capabilities](#capabilities)
5. [Resources](#resources)
6. [Descriptors and `checkFeatures`](#descriptors-and-checkfeatures)
7. [Pipelines](#pipelines)
8. [Encoders](#encoders)
9. [Compute](#compute)
10. [Shaders](#shaders)
11. [Lifetime](#lifetime)
12. [Threading and asynchronous answers](#threading-and-asynchronous-answers)
13. [Refusals](#refusals)
14. [Conformance](#conformance)
15. [The backends](#the-backends)
16. [Testing helpers](#testing-helpers)
17. [The reference standards](#the-reference-standards)
18. [Coverage and growth](#coverage-and-growth)
19. [Writing a fifth backend](#writing-a-fifth-backend)

## What the HAL is and is not

The HAL is a vocabulary: texture, buffer and geometry handles, formats,
samplers, render targets, pipelines, four kinds of encoder, a shader library
and the bundle format a library is loaded from, capabilities as one typed
answer, and the refusals a device gives. It contains no implementation of any
of it. An engine written against it is handed a backend as a value, so the
software rasteriser draws the same frame a GPU does and a test can check that
it did.

Two structure rules in `tool/structure.dart` keep the layering honest, and
both run on every check of the repository:

| Rule | What it holds |
|---|---|
| `the hardware layer names no graphics API` | No file under this package's `lib/` reaches `flutter_gpu`, and the pubspec does not depend on it. Backends depend on the HAL, never the reverse. |
| `the hardware layer names no Flutter` | No file here imports `dart:ui` or `package:flutter/`. The vocabulary is the package's own. |
| `the engine names no backend` | `flutter3d_core` names no `flutter_gpu` and depends on neither `flutter_gpu` nor `flutter3d_impeller`, and does depend on this package. An application chooses a backend; the engine does not. |

What is deliberately absent:

- **Device enumeration, swapchains and windows.** An application opens a
  backend and hands it over. Each engine owns a `DeviceRegistry`
  (`addBackend(id, open)`, `open`, `openFor`; `openById` and `backendIds`
  match a backend by its `BackendId`, and `openById` holds the device it
  opens to that id), and what shows a
  finished frame is a presenter added with `addPresenter<T>` and found
  with `presenterFor`. A device never presents. A presenter is a function
  type, `FramePresenter`, that takes the device and the frame's
  `TextureHandle` and gains no parameter in 1.x: the colour space a frame
  is shown in, when `presenterColorSpaces` gets its calls, is a field
  added to `TextureDescriptor` and carried on the handle beside its
  `format`, sRGB by default, so a presenter written against 1.0 keeps
  compiling and shows sRGB. A `BackendOpener` and a `ComputeOpener` take
  one `DeviceRequest` (the size, then `requiredFeatures`, `requiredLimits`
  by their `DeviceLimits.toMap` names, `powerPreference`, `validation`, a
  `label`, every one but the size defaulted), so a field a minor adds
  breaks no opener; the registry holds the device each opener answers to
  `DeviceRequest.checkSatisfiedBy`, disposing one that falls short and
  trying the next.
- **Globals.** A `GraphicsDevice` is a value. Two engines in one isolate open
  devices of their own, and a fake can stand in for any device.
- **Anything a backend can decide for itself**: memory allocation, staging,
  pipeline state objects and their caches, descriptor layouts, barriers.

## The stability promise

From 1.0 this package follows strict semver. **It is versioned with the
engine**: the engine's packages share one major.minor and each takes patches
of its own, and `flutter3d_hardware` is one of them. **Every backend depends on
it through a caret range** (`flutter3d_hardware: ^1.0.0`), the engine's own
five as well as one from outside, and a structure rule holds the in-repo
pubspecs to it: this package has no `internal.dart`, everything it exports is
promised, so nothing a backend reads changes within a major and a 1.x minor
never needs a backend republished for this package's sake. Its shaders are
another matter: a minor may add an engine stage, and a backend whose
compiler the build hands the engine's GLSL, or that compiles at run time,
carries it without a release; a backend that ships a prebuilt bundle draws
without the feature that stage brings until it is rebuilt, because
`Renderer.create` requires the 1.0 stages only, and a later one the
library lacks is off rather than refused. (A sibling with internal libraries is
asked for within its minor instead; the HAL is the one exception, because
outside backends are written against it.)

| A 1.x minor may | A 1.x minor may not |
|---|---|
| add a member with a body to `GraphicsDevice`, `PassEncoder`, `ComputeEncoder`, `TransferEncoder` (a feature-gated one refuses by its feature) | add a member without a body to any type a backend extends |
| add a named parameter with a default to a descriptor's constructor, and the field behind it | change or remove anything listed in the snapshot |
| add a constant to an open class: `DeviceFeature`, `TextureFormat`, `TextureDimension`, `ShaderStageKind`, `QueryType`, `NativeHandleKind`, `ComputePlacement`, `StorageMode` and the rest | add a value to one of the four enums that remain (`CompareFunction`, `FramebufferOrigin`, `StorageTextureAccess`, `WindingOrder`), each closed for good with its reason in `tool/structure/repository.dart` |
| turn a reserved `DeviceFeature` stable and give it calls | change what an existing call means to a backend that already implements it |
| add a field with a default to `StageBindings` or `UniformMemberLayout` (a new binding kind) | change an abstract member's signature, including adding an optional parameter to a member backends override |
| add a top-level type or function | |

**A backend's own members are its author's risk.** A minor adds members
with bodies to `GraphicsDevice`, `PassEncoder`, `ComputeEncoder` and
`TransferEncoder`, which is safe for every backend that declares nothing of
its own under a name the HAL may take. A public member a backend added
itself and a later minor names too either stops compiling (another
signature) or silently replaces the new default (the same one), and the
second is worse. **Keep a backend's own members private, or name them for
the backend** (`vkQueueFamily`, not `queueFamily`). The null example and the
template say so beside their two public helpers, and the
[backend guide](https://flutter3d.pleion.dev/core/backends/) repeats it.

**A new limit inherits a safe default.** A `DeviceLimits` field a minor adds
defaults to WebGPU's guaranteed minimum, so a 1.0 backend reports it without
having asserted it; a limit some backend may fall below defaults to 0 or 1
instead (`maxMultiviewViews` is 0), so a backend written before it never
claims more than it has.

**Open classes, not enums.** Every set that can grow is a `final class` with
`static const` members, a private constructor, `values`, `name` and `byName`
(the shape of `DeviceFeature`). A `switch` over one ends with a wildcard that
refuses the value by name or answers something it can name. CONTRIBUTING has
the rule and the classifier that enforces it.

**Two spellings of wire names, both frozen.** `DeviceFeature` and
`PowerPreference` names follow WebGPU's strings, kebab-case
(`'depth-clip-control'`, `'high-performance'`), because reports and
requests are read beside WebGPU's; every other open class's `name` is its
constant's own, camelCase (`PrimitiveType` `'triangleStrip'`). Traces and
reports carry both, so neither changes in 1.x.

`package:flutter3d_hardware/backend.dart` (the handle constructors and
`debugCheckLive`) and `package:flutter3d_hardware/testing.dart` are in the
snapshot and held to the same rule: a constructor there gains only optional
named parameters within a major, so a backend written against 1.0.0 compiles
against every 1.x.

## `GraphicsDevice`

`abstract base class GraphicsDevice with TextureAllocator`. A backend
`extends` it.

### What every backend implements

These members have no body. A backend does not compile until each is there.

| Member | What it answers or does |
|---|---|
| `TextureFormat get defaultColorFormat` | The colour format this device prefers. |
| `TextureFormat get defaultDepthStencilFormat` | The depth/stencil format it prefers; `TextureFormat.unknown` on a context with none. |
| `TextureFormat get hdrColorFormat` | A colour target with range above one that this device can render into. A wrong answer is an incomplete framebuffer and a frame of transparent black. |
| `FramebufferOrigin get framebufferOrigin` | Where row zero of a render target is (`topLeft` or `bottomLeft`). |
| `DepthRange get depthRange` | What clip space maps depth onto (`zeroToOne` or `negativeOneToOne`). |
| `int get preferredSampleCount` | Samples for multisampled targets, 1 for none. |
| `DeviceFeatures get features` | Every optional capability, as one set. |
| `DeviceLimits get limits` | How much of everything. |
| `TextureFormatSupport textureFormatSupport(TextureFormat format)` | What a format can be used for; `TextureFormatSupport.none` for one the device cannot allocate. |
| `ShaderLibrary get shaders` | The engine's stages, by name. |
| `Future<LoadedShaderLibrary> loadShaders(ByteData bytes)` | A library from a `ShaderBundle` that arrived as bytes. |
| `PipelineHandle createPipeline(ShaderHandle vertex, ShaderHandle fragment, {VertexLayoutDescriptor? layout})` | Links a stage pair. |
| `GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage)` | Geometry that outlives the frame. |
| `void overwriteGeometry(GeometryBuffer target, int offsetInBytes, ByteData bytes)` | Writes into it in place, visible from the next pass. |
| `void releaseGeometry(GeometryBuffer geometry)` | Gives one buffer back. |
| `TextureHandle createTexture(TextureDescriptor descriptor)` | From `TextureAllocator`, so `RenderTargetPool` takes the device directly. |
| `void releaseTexture(TextureHandle texture)` | From `TextureAllocator`. |
| `TextureHandle createTextureFromPixels({required int width, required int height, required TextureFormat format, required ByteData pixels, List<ByteData>? mipLevels})` | One call rather than create-then-write. The chain is supplied (`MipChain.build`), never generated. |
| `TextureHandle createCubeTextureFromPixels({required int size, required TextureFormat format, required List<ByteData> faces, List<List<ByteData>>? mipLevels})` | Six faces in the order +X, −X, +Y, −Y, +Z, −Z. |
| `TextureHandle createCubeRenderTarget({required int size, required TextureFormat format, int mipLevels = 1})` | A cube a pass draws into, face by face and level by level. |
| `Future<void> overwriteTexture(TextureHandle target, ByteData rgba, {ScreenRect? region, int mipLevel = 0})` | RGBA8 into the base level of a texture in `readbackFormats`. |
| `Future<ByteData> readback(TextureHandle texture, {ScreenRect? region})` | The pixels as the passes submitted before the call left them, RGBA8, rows from the top. `readbackFormats` are the formats every device reads back, unchanged in 1.x, and this member answers RGBA8 for every format. A level, a layer and other formats are `readbackLevel`'s (since 1.0.0-rc.3, under "What has a default"), which takes a `TextureCopyLocation` and an extent and answers the texture's own texels; its float and depth formats are gated by `floatReadback` and `depthReadback`, both reserved since 1.0.0-rc.2. |
| `void beginFrame()` | A new frame starts; rotate whatever has to rotate. Never throws what the device said about an earlier frame (that goes to `errors` or `lost`). |
| `void onFrameComplete(void Function() whenDone)` | Runs `whenDone` once the GPU has finished the frame being encoded. |
| `CommandEncoder beginRenderPass(RenderPassDescriptor descriptor)` | Opens a pass. |
| `void dispose()` | Releases everything the device made. |

A device that cannot do what one of these asks (a cube on a device without
`cubeTextures`) still implements it, and the body refuses:
`throw refuse(DeviceFeature.cubeTextures)`.

### What has a default

Every other member has a body. A feature-gated default throws
`UnsupportedCapabilityException` naming its feature; a debugging courtesy
does nothing. A backend overrides a member when it implements the feature and
adds the feature to `features` in the same change.

| Group | Member | Default |
|---|---|---|
| Identity | `String get backendName` | the runtime type |
| | `BackendId get backendId` | `BackendId(backendName.toLowerCase())`; override with a constant |
| Refusal builders (`@protected`) | `refuse(DeviceFeature feature, {String? reason})` | an `UnsupportedCapabilityException` naming `backendName` |
| | `refuseResource(String operation, String reason, {Object? cause})` | a `DeviceResourceException` naming `backendName` |
| Pipelines | `createPipelineFrom(PipelineDescriptor)` | `PipelineDescriptor.checkFeatures`, then `createPipeline` with the descriptor's stages and layout, then `setLabel` with its label |
| | `createPipelineFromAsync(PipelineDescriptor)` | the same through `createPipelineAsync` |
| | `createPipelineAsync(...)` | `createPipeline` in the calling turn, as a completed future |
| | `releasePipeline(PipelineHandle)` | nothing |
| | `PipelineRefusals get pipelineRefusals` | a record kept by the base class |
| Compute | `createComputePipeline(ShaderHandle)` | refuses `compute` |
| | `createComputePipelineAsync(ShaderHandle)` | `createComputePipeline`, as a future |
| | `createComputePipelineFrom(ComputePipelineDescriptor)`, `createComputePipelineFromAsync(...)` | `ComputePipelineDescriptor.checkFeatures`, then `createComputePipeline` (or its async twin) with the descriptor's stage, then its label |
| | `beginComputePass({String? label, PassTimestampWrites? timestampWrites})` | refuses `compute` |
| | `releaseComputePipeline(ComputePipelineHandle)` | nothing |
| Buffers | `createBuffer(BufferDescriptor, {ByteData? contents})` | refuses `buffers` |
| | `writeBuffer(StorageBuffer, int, ByteData)` | refuses `buffers` |
| | `readBuffer(StorageBuffer)` | a future failing with the `buffers` refusal (`compute` before 1.0.0-rc.2) |
| | `mapBuffer(StorageBuffer, MapMode, {int offsetInBytes, int? sizeInBytes})` | a future failing with the `mappedBuffers` refusal |
| | `releaseStorageBuffer(StorageBuffer)` | nothing |
| Textures | `writeTexture(TextureHandle, ByteData, {TextureRegion? region, int mipLevel, int? bytesPerRow})` | refuses `textureWrites` |
| | `releaseSampler(SamplerDescriptor)` | nothing |
| | `List<TextureFormat> get hdrOutputFormats` | empty |
| Transfers | `beginTransferPass({String? label})` | a pass whose every copy refuses by its own feature |
| Queries | `createQuerySet(QueryType, int)` | refuses the type's feature |
| | `readQueryResults(QuerySet, {int first, int? count})` | a future failing with the type's refusal |
| | `releaseQuerySet(QuerySet)` | nothing |
| Bundles | `createRenderBundleEncoder(RenderBundleDescriptor)` | refuses `renderBundles` |
| | `releaseRenderBundle(RenderBundle)` | nothing |
| Sharing | `Set<NativeHandleKind> get shareableKinds` | empty |
| | `exportTexture`, `importTexture` | refuse `sharedTextures` |
| | `exportBuffer`, `importBuffer` | refuse `sharedBuffers` |
| | `createFence`, `signalFence`, `waitFence`, `exportFence`, `importFence` | refuse `sharedFences` |
| | `releaseFence(GpuFence)` | nothing |
| Loss | `Stream<DeviceLoss> get lost` | an empty stream ("never lost") |
| | `bool get isLost` | false |
| Late errors | `Stream<DeviceError> get errors` | an empty stream: every refusal is thrown from its call |
| | `pushErrorScope(DeviceErrorFilter)`, `popErrorScope()` (since 1.0.0-rc.3) | a scope kept by the base class, catching what arrives on a broadcast `errors` while it is open and leaving it there too; a pop with none open fails with a `StateError` |
| Frame (since 1.0.0-rc.3) | `beginFrameWith(DeviceFrameInfo)` | calls `beginFrame` |
| | `endFrame()` | nothing |
| Readback (since 1.0.0-rc.3) | `readbackLevel(TextureCopyLocation, {width, height})` | the base level of a 2D texture through `readback` (swizzled back to BGRA for a BGRA texture); any other level or layer through a copy into a buffer, refusing `bufferTextureCopy` without it; a float format refuses `floatReadback`, a depth format `depthReadback` |
| Timing | `Stream<GpuFrameTimings> get gpuTimings` | an empty stream ("nothing measured"); a slot, `onGpuTimings(listener)`, before 1.0.0-rc.2 |
| Labels | `setLabel(Object resource, String label)`, `labelOf(Object resource)` | kept in an `Expando`, read back by `labelOf` |
| Extensions (since 1.0.0-rc.3) | `Iterable<DeviceExtension> get extensions`, `T? extension<T extends DeviceExtension>()` | none; `extension` answers the first of `extensions` that is a `T`, so a backend overrides only the list, and a wrapper (mask, recorder, validator) hands its inner device's on. A backend extends `DeviceExtension` and names each `<backend id>.<facility>` (`<package>.<facility>` outside the engine); `hardware.` is the HAL's own |
| Presented (since 1.0.0-rc.3) | `GraphicsDevice get presented` | this device; a wrapper answers its inner device's, so `presenterFor` finds the backend's presenter for a wrapped device, and a caller that needs the backend's class asks `presented` rather than casting the device it holds |

A backend whose API carries labels passes `setLabel` on as well. The empty
`lost` stream is a default to replace, not an answer: every backend owes a
`DeviceLoss` at least for its own `dispose`, and a structure rule holds every
backend package in the repository, the null example and the template to it.

### `TextureAllocator`

`abstract base mixin class TextureAllocator` has two members,
`createTexture(TextureDescriptor)` and `releaseTexture(TextureHandle)`. It
exists so `RenderTargetPool` can take a device (or a test's allocator)
directly: every texture in the engine is created by one rule.
`RenderTargetPool` lends by `RenderTargetDescriptor` and by identity
(`TextureHandle` has no `==` on purpose), and a cube never enters it.

### `backendName` and `backendId`

`backendName` is for people: refusals carry it ("WebGL2", "the software
rasteriser"). `backendId` is for matching, and a backend has no other
identity: a `MaterialCompiler`'s `backend`, a plugin manifest's `backends`,
`RuntimeShaders`, `ShaderCompileException.target` and the `DeviceRegistry`
(`addBackend`, `backendIds`, `openById`) all use it. It is a `BackendId`,
declared in `flutter3d_foundation` and re-exported here: short, lower case
and fixed for good once a backend ships. The engine's own are
`BackendId.values`: `cpu`, `impeller`, `webgl`, `webgpu`, and `wgpu` for
both wgpu-native devices, the drawing one and the compute sidecar
(`WgpuAdapterExtension.draws` tells them apart). **An undotted id is the
engine's**, now and in every minor: the five of 1.0 are frozen and a
backend the engine adds later is `f3d.<name>`. A backend outside the engine
takes `<package>.<name>` (`my_vulkan.vulkan`), which no engine id and no
alias can ever be, so a backend the engine adds later cannot capture its
compilers and manifests (`BackendId.isEngine`). What a person writes
(a manifest file, a setting) goes through `BackendId.normalize`, which
reads those five in any case and the names their devices give (`WebGL2`,
`the software rasteriser`, `the wgpu sidecar`), never reads a dotted name
as an alias, and keeps any other name exactly as written. The default
`backendId` follows `backendName`, so a backend that rewords its name for
people would silently change its id; override `backendId` with a constant,
and add the backend under that same constant: `openById` refuses a device
whose `backendId` is not the id it was added under.

**What grows in a minor**: members with bodies. **What is frozen**: every
member in the first table and its signature, and the meaning of every
default.

## Capabilities

`features`, `limits` and `textureFormatSupport` are the whole report. The
pre-1.0 `supportsX` getters are gone; `dart run flutter3d_build:migrate`
rewrites each into the question that replaced it.

### `DeviceFeature` and `Capability`

`DeviceFeature` is a `final class` extending `Capability` from
`flutter3d_foundation`, so a refusal of one is the foundation's
`UnsupportedCapabilityException`, the type every layer throws. Its `name` is
WebGPU's spelling where WebGPU has the feature and the engine's own
otherwise; `askedBy` answers `` `GraphicsDevice.features` ``. Each carries a
`FeatureStability`:

- **`stable`**: the calls exist and are promised. A device without the
  feature refuses them.
- **`reserved`**: named so nothing else takes the name, implemented nowhere.
  `DeviceFeatures` throws an `ArgumentError` for a set that lists one. A minor
  gives one its calls and turns it stable. The reserved features at 1.0:
  `asyncCompute`, `bindlessResources`, `conservativeRasterization`,
  `depthBounds`, `depthResolve`, `immediateData`, `meshShaders`,
  `presenterColorSpaces`, `rayQuery`, `samplerFeedback`, `shaderInt64`,
  `variableRateShading`, `workGraphs`, `floatReadback`, `depthReadback`,
  `bindingSets`.
  `samplerFeedback` and `workGraphs` are Direct3D 12's, which the other
  three standards lack (since 1.0.0-rc.1): named before the freeze so a
  minor can give each its calls. `floatReadback` and `depthReadback` (since
  1.0.0-rc.2) gate the float and depth formats of `readbackLevel` (since
  1.0.0-rc.3), which refuses them on every backend until one lists the
  feature; `readback` itself stays RGBA8.
  `bindingSets` (since 1.0.0-rc.3) gates binding a material's resources
  as one prebuilt set; Impeller reports it in `upstreamFeatures` where the
  running Flutter has flutter_gpu's binding sets (3.50).

Compare features by identity or by `name`. `DeviceFeature.values` lists all
of them; `byName` reads a name a report wrote.

**Named before the freeze, since 1.0.0-rc.1**: `primitiveStrips`,
`pointPrimitives` and `indexUint32`, which every backend had been assumed to
have; `blendConstantAlpha`, the half of the blend constant WebGPU cannot
form, split from `blendConstant`; `fractionalViewport`; `uniformBuffers`
for `PassEncoder.bindUniformBuffer`; and `separateStencilMasks`, a back
face whose stencil masks differ from the front's, which WebGPU cannot
draw and WebGL forbids; and `exactIntegerClear`, an integer clear past 2^24, which
flutter_gpu's float32 clear cannot hold. A capability every 1.0 backend accepts
cannot become a feature in a minor: the honesty check would then demand a
refusal from a backend written before it.

### `DeviceFeatures`

An immutable set. `has(feature)` asks one question; `all` lists what the
device has and `missing` what it lacks (reserved ones included);
`union` and `without` derive another set (a test narrows a real device's
answer with `without`). `require(feature, backend:, reason:)` throws the
refusal and is what a backend calls on the way into every gated call, so all
backends refuse in the same words. `DeviceFeatures.none` is what a fake
starts from.

**Four capabilities are types rather than members**, asked with `is`:

| Type | Mixed into | The feature that names the same thing |
|---|---|---|
| `EncodedImageUpload` (`decodeTexture`) | a device | none |
| `PlatformTextures<I>` (`textureFromPlatformImage`, `overwriteFromPlatformImage`) | a device; `I` is the platform's image (`dart:ui`'s `Image` on Flutter, `JSObject` on the web), which this layer may not name | none |
| `SynchronousBufferReadback` (`readBufferSync`) | a device; exported from `backend.dart` and `testing.dart`, not the main library | `synchronousReadback` |
| `RenderBundleEncoder` (`finish`) | an encoder | `renderBundles` |

Where a feature names the same thing, a device lists it exactly when it is
the type.

**`PlatformTextures<I>` is a mixin with refusing bodies**, unlike the
others: a backend that mixes it in overrides what it can, and a member a
minor adds (a video frame, a camera image) reaches an old backend as a
refusal. `textureFromPlatformImage(image)` wraps the image's own GPU texture
with no copy through the host and throws a `DeviceResourceException` for an
image it cannot wrap, after which the caller copies the pixels. Impeller is
one for `dart:ui`'s `Image`, through flutter_gpu's `Texture.fromImage`; a
widget drawn into a texture by `flutter3d_app` takes that road where the
device has it.

**On the web the type parameter cannot tell images apart.** Every DOM
image type is an extension type over `JSObject` and erases to it, and a
class cannot be `PlatformTextures` of two types, so the WebGL2 and WebGPU
devices are `PlatformTextures<JSObject>` and ask the object what it is:
`platformImageKinds` lists the `PlatformImageKind`s a device takes (an open
set; `HTMLVideoElement` today, with `HTMLCanvasElement`, `ImageBitmap` and
`VideoFrame` added as constants when a device copies them), and
`takesPlatformImage(image)` answers for one object. Any other object is
refused with a `DeviceResourceException`, never a `TypeError`. The room for
more sources on the web is these kinds, not more type arguments.

`overwriteFromPlatformImage(target, image, copy:)` copies the image's
current picture into a texture the caller keeps, on the GPU: a 2D RGBA8
target with `copyDestination` and `renderTarget`, refused alike on both web
backends otherwise. `PlatformImageCopy` places it (a level, a corner) and
says whether alpha is premultiplied; the picture is written top row first
on every backend, so WebGL2 turns it over for a texture a pass drew and
WebGPU, whose textures all keep their rows from the top, does not. A copy
option a minor adds is a field there, not a second member.

### Limits and formats

`DeviceLimits` is a value with one field per limit; its constructor's
defaults are WebGPU's guaranteed minimums (`DeviceLimits.webgpuDefaults`),
plus `maxImmediateDataSize` and `maxMultiviewViews`, both 0 by default. A
device without compute sets the compute limits to 0. Two limits behave
differently from the rest:

- `maxSamplerAnisotropy` is the one limit a request may exceed: a backend
  clamps `SamplerDescriptor.anisotropy` to it rather than refusing.
- `maxColorAttachments` refuses: a backend calls
  `descriptor.checkAttachmentLimit(limits.maxColorAttachments, backend:)` in
  `beginRenderPass`, which throws a `DeviceResourceException` (a limit is
  not a feature).

A device that draws nothing (the `wgpu` sidecar) says so in its limits too:
no colour attachment, one sample, no vertex buffer or attribute.

`textureFormatSupport` answers a `TextureFormatSupport` (`sampled`,
`filterable`, `renderable`, `blendable`, `multisample`, `resolve`,
`depthStencil`, `storage`, `storageReadWrite`). A compression family's
feature (`textureCompressionBC` and its siblings) must agree with the
per-format answers, which the honesty check verifies.

**Answer honestly, in both directions.** A feature listed must work when its
probe calls it, and a feature not listed must be refused by that feature's
name. The cost of each wrong answer is tabled in the
[backend guide](https://flutter3d.pleion.dev/core/backends/#features).

**What grows in a minor**: `DeviceFeature` constants (stable or reserved),
`DeviceLimits` fields with defaults, `TextureFormatSupport` fields,
`FeatureStability` values. **What is frozen**: every feature's `name`, the
meaning of every limit, and the rule that a reserved feature is never
reported.

## Resources

A handle carries a description and an opaque `backend` object. Its
constructor is private: a backend makes handles through `backend.dart`
(`wrapTexture`, `wrapGeometry`, `wrapPipeline`, `wrapShader`,
`wrapStorageBuffer`, `wrapQuerySet`, `wrapFence`, `wrapComputePipeline`,
`wrapRenderBundle`), naming itself as the `owner` so that a handle's
`dispose` comes back to its `release…` member. `wrapGeometry` and
`wrapShader` take a `release` callback instead.

**Creators and releasers do not all pair by name, and stay so.**
`createBuffer` is released by `releaseStorageBuffer`, `uploadGeometry` by
`releaseGeometry`, and `releaseSampler(SamplerDescriptor)` takes the value a
sampler was described by rather than a handle. Backends override them, so
the names are frozen with the rest of 1.x; `dispose` on a handle is the one
spelling a caller needs.

### Textures

`TextureDescriptor` (`base class`, extended by `RenderTargetDescriptor`)
takes `width`, `height`, `format`, `dimension` (`TextureDimension.d2` by
default), `depthOrArrayLayers` (1), `mipLevelCount` (1), `sampleCount` (1),
`usage` (`TextureUsage.standard`), `storageMode`
(`StorageMode.devicePrivate`) and `label`.

| Field | Values |
|---|---|
| `dimension` | `d1`, `d2`, `d2Array`, `d3`, `cube`, `cubeArray` (an open class) |
| `usage` | bits: `sampled`, `renderTarget`, `storage`, `copySource`, `copyDestination`; `standard` is all but `storage` |
| `storageMode` | `hostVisible`, `devicePrivate`, `deviceTransient` (tile memory: never loaded, never read back) |
| `format` | `TextureFormat`, an open class with a fixed `index` per value: eight-bit colour in linear and sRGB, the float and integer colour formats, the packed `r10g10b10a2UNormInt`, `r11g11b10UFloat` and `r9g9b9e5UFloat`, the BC, ETC2 and ASTC families (ASTC with HDR variants), and depth and stencil (`d16UNormInt`, `d24UnormS8Uint`, `d32Float`, `d32FloatS8UInt`, `s8UInt`) |

`TextureFormatInfo`, `TextureFormatCompression` and `TextureFormatStencil`
answer per format: `bytesPerTexel`, `sampleKind`, `isDepthOrStencil`,
`isInteger`, `isSrgb`, `isCompressed`, `blockLayout`, `hasStencil`.

**The derived fields.** A `TextureHandle` carries the descriptor's facts and
two derived from `dimension`: `type` (`TextureType.textureCube` for a cube
or a cube array, otherwise what the backend named, `texture2D` unless it said
`textureExternalOES`) and `sliceCount` (6 for a cube or cube array, 1
otherwise). `wrapTexture` reads the shape from `dimension`; the pre-1.0
`type:` alone still works, and an `ArgumentError` refuses a `type` and a
`dimension` that disagree. **`type:` stays for `textureExternalOES`
alone**, which no `dimension` can say (a camera or video frame sampled
through an external image); every other shape is said by `dimension`.
Multisampling is said by `sampleCount`, never by `type`. `estimatedBytes` counts every level, layer and sample.

### Buffers

There are two kinds. `GeometryBuffer` is what `uploadGeometry` makes: vertices
or indices for life (`GeometryUsage` is not a hint; WebGL binds a buffer to
its target permanently), sliceable with `slice`. `StorageBuffer` is what
`createBuffer(BufferDescriptor)` makes, the general form:

| `BufferUsage` bit | Needs |
|---|---|
| `vertex`, `index` | `buffers`; reachable as `StorageBuffer.asVertices` / `asIndices`. `index` with `vertex` or `uniform` in one buffer may be refused with a `DeviceResourceException` (WebGL2 types a buffer as index data for life, and will not copy pixels through one), never with anything else; conformance accepts the buffer or that refusal |
| `uniform` | `buffers`; bound as a block by `PassEncoder.bindUniformBuffer` (`uniformBuffers`) |
| `storage` | `compute` or `renderStageStorage` |
| `indirect` | `indirectDraw` or `indirectDispatch` |
| `copySource`, `copyDestination` | `buffers` |
| `hostReadable`, `hostWritable` | `buffers`; mapping needs `mappedBuffers` |

`BufferUsage.standardStorage` is storage plus both copies, a compute pass's
buffer. `createBuffer` is the one way to make a storage buffer since 1.0.

### Samplers

A sampler is a value, never a handle: a `SamplerDescriptor` is handed to every
`bindTexture`. Fields: `minFilter`, `magFilter` (`MinMagFilter`),
`mipFilter` (`MipFilter`), `widthAddressMode`, `heightAddressMode`,
`depthAddressMode` (`SamplerAddressMode`: `clampToEdge`, `repeat`,
`mirror`, `clampToBorder`), `anisotropy` (1; above 1 only on a trilinear
sampler), `compare` (`samplerCompare`), `lodMinClamp` and `lodMaxClamp` (0
and 32; `samplerLodClamp` when changed), `borderColor`. **The border is
per axis**: an axis set to `clampToBorder` reads `borderColor` outside the
texture (transparent black when it is null), any other axis ignores it, and
`samplerBorderColor` is asked for exactly when some axis clamps to the
border (`clampsToBorder`), never for a colour no axis uses.
Named values: `nearestClamp`, `linearClamp`, `linearRepeat`,
`trilinearRepeat`. **A null sampler means `linearRepeat`**, not the
constructor's own defaults. A backend whose API wants an object per
description makes one and keeps it until `releaseSampler`.

### Render targets

A pass draws into `ColorTarget`s and an optional `DepthTarget`, each naming
a texture, a `face`, a `mipLevel` and a `layer`, a `LoadAction` (`dontCare`,
`load`, `clear`) and a `StoreAction` (`dontCare`, `store`,
`multisampleResolve`, `storeAndMultisampleResolve`). A colour target may
name a `resolveTexture`; a depth target carries the stencil's actions and
clear value and `depthReadOnly` / `stencilReadOnly`. `RenderTargetPool`
lends 2D targets keyed by `RenderTargetDescriptor` and `trim`s what is
unused; `createCubeRenderTarget` makes the cubes, outside the pool.

### Sharing: `SharedTexture`, `SharedBuffer`, `GpuFence`

`SharedTexture.create(producer:, consumer:, descriptor:, demand:)` and its
buffer twin give two devices one resource. Zero copy (`SharingMode.zeroCopy`)
needs `sharedTextures` (or `sharedBuffers`) on both, a `NativeHandleKind` in
both `shareableKinds`, and `sharedFences` to order them; otherwise the copy
through host memory (`SharingMode.hostCopy`) runs, which is the path every
backend takes today and the one conformance runs. A `demand` that cannot be
met throws `SharingException` naming the missing half. `publish()` makes what
the producer wrote visible to the consumer.

A `GpuFence` is a timeline: `createFence` starts it at zero,
`signalFence(fence, value)` raises it once the work submitted before the
call is done, `waitFence(fence, value)` holds later work on the GPU without
blocking the CPU, and values only grow. `NativeHandle(kind, address)` is
what crosses: an IOSurface, an `MTLTexture`, an `AHardwareBuffer`, Vulkan
memory or a semaphore as a file descriptor or a Win32 handle, and since
1.0.0-rc.1 a Direct3D 12 resource or fence as an NT handle
(`d3d12SharedResource`, `d3d12SharedFence`), and since 1.0.0-rc.3 a Linux
dma-buf or an `EGLImageKHR` (`dmaBuf`, `eglImage`), named for a zero-copy
Linux presenter and taken by no backend yet. `NativeHandleKind.isFence`
says which kinds are fences; a share never picks one for memory.

**A kind is refused, never substituted.** Several kinds are the same
integer underneath (a Win32 handle may be Vulkan memory, a Direct3D 12
resource or a fence), so a backend's `importTexture`, `importBuffer` and
`importFence` call `checkNativeImport` (in `backend.dart`) after the
feature check: a kind outside the device's `shareableKinds`, or memory
handed in as a fence, is a `DeviceResourceException` naming the kind. No
backend takes the Direct3D 12 kinds yet, so every one refuses them, by
`sharedTextures`, `sharedBuffers` or `sharedFences`.

### Queries

`createQuerySet(QueryType, count)` for `occlusion` (`occlusionQuery`),
`timestamp` (`timestampQuery`) and `pipelineStatistics`
(`pipelineStatisticsQuery`; `PipelineStatistic` names the counters). **A
`pipelineStatistics` set reports exactly the five counters
`PipelineStatistic.values` names at 1.0, in that order, for all of 1.x**:
the stride an outside backend returns is part of the contract, so a counter
a minor adds arrives as a new `QueryType` with its own stride.
A pass names its occlusion set in `RenderPassDescriptor.occlusionQuerySet`
and its timestamps in `timestampWrites`; `readQueryResults` answers once
every pass submitted before it has finished, reading zero for a query no pass
wrote. `gpuTimestamps` is a different thing: whole-frame timings on the
`gpuTimings` stream, which the renderer, a profiler and a test can each
listen on without taking the others' (a single-listener slot,
`onGpuTimings(listener)`, until 1.0.0-rc.2). **The two read in different
units, both in the units rule**: `readQueryResults` answers a timestamp in
nanoseconds, as every explicit API counts it, and `GpuPassTiming.micros` a
pass's span in microseconds, as the engine's profiler reports it.

**What grows in a minor**: constants of `TextureFormat`, `TextureDimension`,
`StorageMode`, `TextureUsage` and `BufferUsage` bits, `QueryType`,
`NativeHandleKind`, `SharingMode`; descriptor fields with defaults; new
handle types. **What is frozen**: every existing format's `name` and
`index`, every usage bit's value, the face order of a cube, and the rule
that `TextureHandle` has no `==`.

## Descriptors and `checkFeatures`

Every descriptor whose fields can need a feature carries
`checkFeatures(DeviceFeatures features, {required String backend})`, which
throws `UnsupportedCapabilityException` for the first field the device
cannot honour. Its `backend:` is the backend's display name
(`backendName`), as on `DeviceFeatures.require` and the exceptions; the
`backend` a `MaterialCompiler` answers is a `BackendId`. Both meanings stand
for 1.x. **A backend calls it on the way in**, so every backend
refuses the same requests in the same words, and a field a minor adds with
its feature is refused by a backend written before it rather than ignored.

| Descriptor | Called from | What it asks |
|---|---|---|
| `TextureDescriptor.checkFeatures` | `createTexture` | a shape other than 2D (`texture1D`, `textureArrays`, `texture3D`, `cubeTextures`, `cubeArrayTextures`), a storage usage (`storageTextures`), more than one sample (`offscreenMultisample`) |
| `BufferDescriptor.checkFeatures` | `createBuffer` | a storage usage (`compute` or `renderStageStorage`), an indirect usage (`indirectDraw` or `indirectDispatch`), then `buffers` |
| `SamplerDescriptor.checkFeatures` | `bindTexture` | `samplerCompare`, `samplerLodClamp`, `samplerBorderColor` for an axis set to `clampToBorder`, each alone |
| `BlendState.checkFeatures` | `setBlend` | `blendConstant` for any of the four constant-reading factors, then `blendConstantAlpha` for the alpha pair, `minMaxBlend`, `dualSourceBlending` |
| `DepthBias.checkFeatures` | `setDepthBias` | `depthBias`, and `depthBiasClamp` for a non-zero clamp |
| `PassViewport.checkFeatures` | `setViewport` | `fractionalViewport` for a rectangle off whole pixels |
| `StencilState.checkFaces` | `setStencil` | `separateStencilMasks` for a back face whose read or write mask differs from the front's in the eight bits an attachment has |
| `PrimitiveTypeFeatures.checkFeatures` | `setPrimitiveType` | `primitiveStrips` for a strip, `pointPrimitives` for points |
| `IndexTypeFeatures.checkFeatures` | `bindIndexBuffer`, `bindIndexData` | `indexUint32` for 32-bit indices (`IndexType.int16` and `int32` are unsigned, as every API reads them; the names stay for 1.x, and so do their trace wire names) |
| `PipelineDescriptor.checkFeatures` | `createPipelineFrom`, `createPipelineFromAsync` | each `BufferLayout` of its layout; nothing of its own yet: the hook a later pipeline field's feature is asked through |
| `BufferLayout.checkFeatures` | `PipelineDescriptor.checkFeatures`, for each buffer | nothing yet: the hook a half or packed `VertexFormat` a minor adds is asked through |
| `TextureCopyLocation.checkFeatures` | `copyTextureToTexture` (both), `copyBufferToTexture`, `copyTextureToBuffer` | nothing yet: the hook a later location field (an aspect) is asked through |
| `IndexedDraw.checkFeatures` | `drawIndexed`, and `multiDraw` for each draw | nothing yet: a later draw field's feature; the base vertex and first instance stay the encoder's question |
| `ComputePipelineDescriptor.checkFeatures` | `createComputePipelineFrom`, `createComputePipelineFromAsync` | nothing yet, for the same reason |
| `RenderBundleDescriptor.checkFeatures` | `createRenderBundleEncoder`, once `renderBundles` is granted | nothing yet; a bundle's view mask, when it comes, asks `multiview` |
| `RenderPassDescriptor.checkFeatures` | `beginRenderPass` | `renderToArrayLayer`, `renderToMipLevel`, `occlusionQuery`, `timestampQuery`, `multiview` for a `viewMask`, `exactIntegerClear` for an integer clear with a channel past 2^24; and an `ArgumentError` for a clear whose `ClearColorKind` is not its target format's |

`RenderPassDescriptor.checkAttachmentLimit(limit, backend:)` sits beside the
last one and throws a `DeviceResourceException`, since a limit is not a
feature. What a descriptor cannot know (which formats a device holds,
whether it creates general textures at all) is the device's to refuse.

The hooks with nothing to ask yet are there since 1.0.0-rc.2 because a
backend that overrides `createPipelineFrom` or `createRenderBundleEncoder`
calls nothing else of the HAL a minor could teach about a new field: without
the call, a 1.0 backend would build a pipeline without specialisation
constants, or record a bundle without its view mask, and say nothing. The
defaults on `GraphicsDevice` call them, and a structure rule holds every
override in the repository to calling them too; an outside backend owes the
same call.

**What grows in a minor**: a descriptor field and the clause in its
`checkFeatures` that asks for it. **What is frozen**: the order of the
existing questions and the feature each names.

## Pipelines

`createPipeline(vertex, fragment, {layout})` links two stages. It is
expensive, so callers cache, keyed on the pair **and** the layout: two
layouts over one pair are two pipelines. A null `layout` means the backend
works the vertex inputs out from the shader. `VertexLayoutDescriptor` is a
list of `BufferLayout`s, each with a `strideInBytes`, a `VertexStepMode`
(`vertex` or `instance`) and `InputAttribute`s (`name`, `VertexFormat`,
`offsetInBytes`).

**The descriptor is the entry point that grows.**
`createPipelineFrom(PipelineDescriptor)` takes the same pair and layout as
fields (`vertex`, `fragment`, `layout`), with a `label`, and
`createComputePipelineFrom(ComputePipelineDescriptor)` takes `shader` and
`label`; each has an async twin. A member a backend overrides can never gain
a parameter within a major, so **every pipeline input after 1.0
(specialisation constants, a cache blob, a hint of the pass state) lands as
a descriptor field** with a default that means what a pipeline did before
it, never as another `createPipelineX` member. Two kinds of pipeline are
the exception, because `vertex` and `fragment` are required and non-null: a
mesh pipeline (task and mesh stages in place of the vertex stage) arrives as
a descriptor and a member of its own with a default that refuses its
feature, and a depth-only pipeline is drawn with an empty fragment stage.
The
default bodies go through `createPipeline` and `createComputePipeline`, so a
backend that overrides only those builds the same pipeline through either
form; a backend overrides the descriptor form to read a field the parameter
form has no room for, and a field that needs a capability is refused by the
feature it names. The engine, the conformance suite and the trace replay
create every pipeline through the descriptor forms.

Everything else a pipeline state object holds in an explicit API is pass
state here, set on the encoder: `setPrimitiveType`, `setPolygonMode`,
`setCullMode`, `setWindingOrder`, `setDepthWrite`, `setDepthCompare`,
`setStencil` (front and back `StencilState`: compare, three operations,
eight-bit masks; `StencilState.narrowReference` decides the reference's
eight bits once), `setBlend` (a `BlendState` or null for off, per
attachment), `setColorWriteMask`, `setAlphaToCoverage`, `setDepthBias`
(`DepthBias`: `constant`, `slopeScale`, `clamp`), `setDepthClamp`. A backend
built on pipeline state objects accumulates this state and looks a PSO up at
`draw()`; `PassState` and the `setState` extension exist for it, a hashable
value whose unset fields mean "emit nothing". **`PassState` has a field for
every setter** since 1.0.0-rc.1 (`colorWriteMask` with its attachment,
`depthBias`, `depthClamp` and `alphaToCoverage` joined the seven it had), and
a structure rule holds the two lists together; `setBlendColor` is the one
setter without a field, since the constant is dynamic state on every API and
never part of a pipeline object.

**Topology.** Triangle and line lists need nothing. Strips need
`primitiveStrips`, with **primitive restart always on**: an all-ones index
(`IndexTypeFeatures.restartIndex`: `0xFFFF`, `0xFFFFFFFF`) in an indexed strip
ends it and the next index starts a new one, as WebGPU and WebGL2 always do. A
list has no restart, and an all-ones index in one is undefined. Points need
`pointPrimitives` and are one pixel wide everywhere. 32-bit indices need
`indexUint32`. All three became features in 1.0.0-rc.1, before the freeze,
because a feature added later gates a call 1.0 backends already accept, and
the honesty check would then fail a 1.0 backend that does not list it.

`createPipelineAsync` is where a backend that can compile off the calling
turn does so; the default links synchronously. `releasePipeline` gives a
pipeline back; the default does nothing, which is right for a backend whose
pipelines are reclaimed with their last reference.

**A pipeline the API will not build is reported, never thrown from a draw.**
The backend calls `pipelineRefusals.report(handle, PipelineRefusedException(...))`
(reasons: `compile`, `link`, `unsupportedFormat`, `deviceLost`, `other`),
skips the draw, builds again at the next use while `report` answers true,
and skips every draw once `isRefused` says so. `retry: false` reports a
refusal no rebuild can change. The renderer `drain`s the reports after each
frame, so each refusal is told once and the rest of the frame draws.

**What grows in a minor**: `BlendFactor`, `BlendOperation`, `PrimitiveType`,
`PolygonMode`, `CullMode`, `VertexFormat`, `PipelineRefusalReason`
constants; setters with refusing defaults; `PipelineDescriptor` and
`ComputePipelineDescriptor` fields with defaults. **What is frozen**:
`createPipeline`'s signature, the descriptors' existing fields and their
defaults, and the report-not-throw rule.

## Encoders

| Encoder | Kind | Opened by | Ends with |
|---|---|---|---|
| `PassEncoder` | `abstract base mixin class` | (the recording half) | |
| `CommandEncoder` | `base mixin on PassEncoder` | `beginRenderPass` | `submit()` |
| `RenderBundleEncoder` | `base mixin on PassEncoder` | `createRenderBundleEncoder` | `finish()` |
| `TransferEncoder` | `abstract base class` | `beginTransferPass` | `submit()` |
| `ComputeEncoder` | `abstract base class` | `beginComputePass` | `submit()` |

A backend's render pass is `extends PassEncoder with CommandEncoder`. The
split is a type-level guard: a contributor drawing into somebody else's pass
is handed a `PassEncoder` and cannot submit it. Passes execute in submission
order.

**The provoking vertex is unstated.** Which vertex of a primitive supplies
a `flat` varying is undefined in 1.0 unless the primitive's vertices agree
on it (WebGPU and Metal take the first, WebGL2 and Vulkan's default the
last). A shader that writes one value per primitive writes it on every
vertex of the primitive. A later guarantee arrives with a feature and a
`PassState` field, as the growth table says.

### `PassEncoder`

Members without a body: the setters `setViewport` (a `PassViewport`: a
rectangle in doubles and a `minDepth`..`maxDepth` window range, both in
`[0, 1]`; `PassViewport.ofRect` is the viewport over a `ScreenRect`'s pixels,
and a rectangle off whole pixels needs `fractionalViewport`), `setScissor`
(a `ScreenRect`, whole pixels on every API),
`setPrimitiveType`, `setPolygonMode`, `setCullMode`, `setWindingOrder`,
`setDepthWrite`, `setDepthCompare`, `setStencil`, `setStencilReference`,
`setBlend`; the binds `bindPipeline`, `bindVertexBuffer`, `bindVertexData`,
`bindIndexBuffer`, `bindIndexData`, `bindUniformBlock`, `bindTexture`;
`clearBindings` and `draw`.

Members with a body, and the feature their default refuses with:

| Member | Default |
|---|---|
| `drawIndexed(IndexedDraw)` | `draw` when both bases are zero, otherwise refuses `baseVertexBaseInstance` |
| `drawNonIndexed(...)` | `nonIndexedDraw` |
| `multiDraw(List<IndexedDraw>)` | `multiDraw` |
| `drawIndirect(StorageBuffer, {offsetInBytes})` | `indirectDraw` |
| `multiDrawIndirect(...)` | `multiDrawIndirect` |
| `executeBundles(List<RenderBundle>)` | `renderBundles` |
| `bindStorageBuffer`, `bindStorageTexture` | `renderStageStorage` |
| `bindUniformBytes(ShaderHandle, String, ByteData)` | `uniformBytes` |
| `bindUniformBuffer(ShaderHandle shader, String blockName, StorageBuffer buffer, {int offsetInBytes = 0, int? sizeInBytes})` | `uniformBuffers`; a null size is the rest of the buffer, and the range covers at least the block's declared size, rounded up by the backend where its API needs it; WebGPU binds the buffer with the offset as the block's dynamic offset (a material's own blocks packed into one binding are refused there, filled by `bindUniformBytes` instead), WebGL2 by `bindBufferRange`, Impeller (since 1.0.0-rc.3) by flutter_gpu's `bindUniform` over a view of the buffer's own `DeviceBuffer` |
| `setBlendColor(LinearColor)` | `blendConstant` (the alpha pair the constant feeds is `blendConstantAlpha`) |
| `setColorWriteMask(ColorWriteMask, {attachment})` | `colorWriteMask` |
| `setDepthBias(DepthBias)` | `depthBias` |
| `setDepthClamp({enabled})` | `depthClamp` |
| `beginOcclusionQuery`, `endOcclusionQuery` | `occlusionQuery` |
| `beginPipelineStatisticsQuery`, `endPipelineStatisticsQuery` | `pipelineStatisticsQuery` |
| `setAlphaToCoverage({enabled})` | ignored, by contract |
| `pushDebugGroup`, `popDebugGroup`, `insertDebugMarker` | nothing |

The rules no signature shows (a clear covers the whole attachment; a pass
starts with the full viewport and scissor, the stencil test off and
counter-clockwise faces in front;
rectangles are stated from the top left; `bindPipeline` forgets every
binding; `bindTexture` and `bindUniformBlock` answer false for a slot the
stage does not declare and never throw for one) are listed with what each
costs in [ARCHITECTURE.md §7.2](../../ARCHITECTURE.md#72-semantics-a-signature-cannot-show)
and in the [backend guide](https://flutter3d.pleion.dev/core/backends/#semantics).
`indexWindow` refuses an index window outside the binding with a
`RangeError`, the same on every backend. `bindBlock` (an extension) binds a
generated `UniformBlock` with only the members that stage's layout has.

A `RenderBundleEncoder` throws `StateError` for what belongs to a pass
(`setViewport`, `setScissor`, `setBlendColor`, `setStencilReference`, the
queries, `executeBundles`), and its binds answer from the stage's
declarations at recording time.

### `TransferEncoder`

`submit` has no body. Each copy has a default refusing its feature:
`copyBufferToBuffer` and `clearBuffer` (`bufferCopy`),
`copyTextureToTexture` (`textureCopy`), `copyBufferToTexture` and
`copyTextureToBuffer` (`bufferTextureCopy`, with a `BufferTextureLayout`),
`resolveTexture` (`offscreenMultisample`). Debug groups do nothing by
default. `beginTransferPass` is never refused.

### `ComputeEncoder`

Members without a body: `bindPipeline(ComputePipelineHandle)`,
`bindStorageBuffer`, `bindTexture`, `bindUniformBlock`,
`dispatch(int x, [int y = 1, int z = 1])` and `submit`. Defaults:
`bindStorageTexture` (`storageTextures`), `bindUniformBytes`
(`uniformBytes`), `dispatchIndirect` (`indirectDispatch`), the
pipeline-statistics queries, and debug groups that do nothing. A binding the
stage does not declare answers false, and `bindPipeline` forgets every
binding, as in a render pass. `dispatchIndirectArguments` and
`drawIndexedIndirectArguments` write the argument layouts.

**What no signature shows.** Storage writes of one dispatch are visible to
the next in the same pass, and passes are ordered by submission. A pass runs
when it is submitted, with what was bound for each dispatch, so a
`writeBuffer` made while it is open lands before its dispatches: a GPU
queue's order, which the software rasteriser keeps by running its
dispatches at `submit`. Every encoder calls `checkStorageBinding` (the
range inside the buffer, its offset a multiple of
`minStorageBufferOffsetAlignment`) and `checkDispatch` (at most
`maxComputeWorkgroupsPerDimension` along each axis) from `backend.dart`
before it records, and refuses with a `RangeError` at the call; a structure
rule holds every encoder to both.

### Multiview

`RenderPassDescriptor.viewMask` names the views of one pass, a bit each;
`views` lists them and `forView(view)` is the same pass drawing one view into
layer `view` of each attachment. `ViewPasses.draw(device, descriptor, draw)`
is the fallback written once: one multiview pass where the device has
`multiview` and the views fit `limits.maxMultiviewViews`, otherwise one pass
per view, each needing `renderToArrayLayer` above view zero. The callback is
handed a `ViewPass` whose `viewIndex` is null in the multiview case.
`ViewPasses.inOnePass` answers which it will be. WebGL2 reports `multiview`
where the context offers `OVR_multiview2`: the views are consecutive layers
of single-sampled 2D array attachments with no resolve (anything else is
refused from `beginRenderPass`), and each program a multiview pass binds is
linked again with its vertex stage declaring the view count. A stage reads
its view as `gl_ViewID_OVR` only if it was written to; the engine's stages
draw the same picture into every view.

**What grows in a minor**: encoder members with refusing defaults,
`RenderPassDescriptor` fields. **What is frozen**: the bodiless members
above, `CommandEncoder.submit`, and the semantics in §7.2.

## Compute

A compute step is encoded the same way wherever it runs, because each place
it can run is a `GraphicsDevice` with `compute`. `ComputePlacement` (an open
class) names three devices: `device` (the device that draws the frame),
`sidecar` (a compute-only device beside it, `flutter3d_wgpu`) and `cpu` (the
software rasteriser's compute as a device of its own), in the order a step
is placed in. A fourth, `nativeSimd` (since 1.0.0-rc.1), is no device: it is
work's own native code on the processor's vector lanes (NEON, AVX2,
AVX-512), which work brings as `NativeLanes` to `placeHosted`, stating how
far from the CPU kernel it lands (`NativeLanes.tolerance`). The rule runs
the lanes after the GPUs and ahead of the CPU executor, and refuses them
under `bitExact`, since they add in another order. `place` never lands a
step there. It is not a device, so it has no row on Direct3D 12 or the
other three standards.

**Where compute runs is decided here and nowhere else.** Nothing above this
layer chooses, demands, names or reports a placement; a structure rule
holds every `lib/` outside it and the backends to that. The engine asks
`FrameCompute.of(device)` — the compute of frames drawn on a device — and
is told a `ComputeSite`: the device to encode on, whether it is the
frame's, and `beginPass`, the one door to a compute pass above this layer
(a structure rule holds every `lib/` but this layer's and the backends' to
it). `place(step, load, {besideFrame, needs})` loads a step's work on each
device in the rule's order and answers the first that takes it;
`placeHosted(step, load, hasHost:, lanes:, needs:)` is the workload rule for
work with host code or native lanes of its own, and answers a `HostedWork`:
a `site` and what loading there gave, or with no site, `onLanes` for the
lanes and otherwise the host code, with `passedOver` whichever runs it;
`placeOnFrame(step, takes)` answers at once for
work only the drawing device can run (the splat sort); `placeStorage(step,
holds)` puts a buffer.

**A requirement, never a placement.** What a piece of compute may say is
what it cannot do without: a `ComputeRequirement` (an open class) in
`ComputeNeeds`, with the size of its kernels and the inexact operations
they use. `bitExact` is the same bytes on every machine; it is met
everywhere by kernels that keep to the integers and the f32 `+`, `-`, `*`,
and otherwise only by the work's own host code or a device that runs the
kernels translated to Dart (`isSoftware`). `beyondPortableProfile` lifts the
portable profile (`PortableComputeProfile`: 128 invocations a workgroup, 8
storage buffers a kernel) to each device's own limits; without it, work
past the profile is refused everywhere. The rule passes over a device that
does not meet them, without loading the work there, and says why.

**Exact, and within a declared tolerance.** The integers and the f32 `+`,
`-`, `*` are the same bits on every placement. `/`, `sqrt`, `sin`, `cos`
and `pow` are within `kernelTolerances` (a `KernelTolerance` each, WGSL's
own accuracy rounded up), and `kernelToleranceChecks` in the conformance
suite hold every device to it against the Dart translation.

**A fallback is never silent.** A device whose load of the work throws is
passed over and the work runs on the next; `PlacedWork.passedOver` lists
every device passed over, and each failure is a `ComputeFallback` on
`FrameCompute.fallbacks`, a `compute fallback` timeline event and a
`flutter3d.compute` log line. Where assertions are on (a test, a debug
build, conformance) it throws `ComputeFallbackError` instead
(`FrameCompute.strict`); a `CapabilityException` falls back either way.

**The engine instance owns its compute.** `FrameCompute` opens the
registry's compute devices the first time a frame needs them and disposes
them, with every value kept in `FrameCompute.cached` (a workload's kernels
and pipelines), when the drawing device is lost or disposed, or at
`FrameCompute.dispose`. Nothing in this layer or the engine keeps compute
in a static cache; a structure rule holds the compute files to that.

`ComputeExecutors(device:, sidecar:, cpu:)` writes the rule once, for this
layer and the backends. `place(step:, accepts:)` goes to the first executor
with compute that `accepts` the step, or refuses with
`ComputePlacementException` (`ComputeRefusalReason`: `noExecutor`,
`kernelRefused`, `notPlaced`; `placementUnavailable` is kept for old
switches through 1.x and no longer given). `DeviceRegistry.addComputeDevice(placement,
name, open)` registers a sidecar or CPU device; `DeviceRegistry.open`
attaches the registry's compute to every device it opens, and
`DeviceRegistry.adopt(device)` to one opened another way, each opened the
first time a frame needs it and left out (and reported) if it will not
start. `BackendChoice.of(device).computeExecutors` (since 1.0.0-rc.4) lists
the executors a device's frames compute on, in the order they are tried,
for a diagnostics panel or a bug report; it is the outcome, read, never a
choice. A test reads where a site is with `computePlacementOf`, from
`testing.dart`, and puts work somewhere by configuring the devices and the
registry it builds — `cpuComputeDeviceStandingInForGpu()` from
`flutter3d_cpu`'s `testing.dart` stands in for a GPU — never by asking from
the step. `FakeBackend(compute: true)` records what a step encodes.

**Kernels** are written once in the kernel language (`ComputeKernel` in
`flutter3d_shaders`, versioned by an optional `kernel <N>` line,
`kernelLanguageVersion` 2, whose atomic buffers let many invocations build
one list; the material language's `compute` form is
lowered to it) and travel in a bundle's
`kernel` section as source (`encodeKernelSection`, `decodeKernelSection`,
`kernelSectionVersion`). Each device translates them as it loads them:
to WGSL on WebGPU and the wgpu sidecar, to a Dart kernel on the software
rasteriser. A device without compute refuses a bundle that claims a kernel,
by name. The conformance suite's kernels hold every placement to the same
bytes.

**The sidecar's cost.** Its readback starts the copy and maps without
waiting, polled on later turns of the event loop, so a frame's read holds
the caller for its encoding only; `readBufferSync` waits. Its limits are
WebGPU's defaults, which is what a device asked for with no required limits
is given.

**What grows in a minor**: `ComputePlacement` values (a second queue, a
remote device), `ComputeRefusalReason` and `ComputeRequirement` values,
kernel section versions, `kernelTolerances` entries for operations a kernel
language version adds. **What is frozen**: the placement order of the three
existing values, and that nothing above this layer chooses among them:
work states what it requires (`ComputeRequirement`), and the rule here
picks an executor that meets it, so a requirement is never a placement.

## Shaders

### Stages and libraries

`ShaderStageKind` is an open class: `vertex` (code 0), `fragment` (1),
`compute` (2). A kind's `code` is the byte a bundle writes, fixed once it
ships; a reader meeting an unknown code refuses the bundle as stale. A
`ShaderLibrary` answers a `ShaderHandle` by name (`LayeredShaderLibrary` and
`ShaderLibraryStack` layer several); a `LoadedShaderLibrary` adds `name` and
`refresh(bytes)`, which reparses in place and **keeps the identity of every
handle already handed out**. A loaded library lives as long as the device.

A `ShaderHandle` carries `kept`, a `StageBindings` (the uniform blocks and
samplers the compiled stage kept, by name), and `layouts`, each block's
`UniformMemberLayout`s (`offset`, `byteLength`, `elements`, reflected
`type`). Both are null for a stage the library cannot describe;
`mayBindBlock` and `mayBindSampler` then answer true. `StageBindings` is a
class so a binding kind (storage buffers, storage textures, acceleration
structures) arrives as one more defaulted field.

### Bundles: the F3SB container, version 2

A `ShaderBundle` is a name, the `sdk` a compiled section was built with, the
`stages` it claims (`ShaderBundleStage`: name and kind) and one section per
backend that needs one. `ShaderBundleStage(fragment:)` and its `fragment`
field are the form from before kinds existed, kept for 1.x beside `kind`
(which they agree with); new code passes `kind:`. `encode` writes, `decode` reads, little-endian
throughout: the magic `F3SB`, the version word, the header strings, each
stage as a string and its kind's code, and each section as a string id, a
length and the bytes. Version 2 writes a stage's kind as its code; version 1
wrote 1 for a fragment and 0 for anything else, and `decode` reads both.
A newer container, an unknown kind or a newer section payload is refused as
`ShaderBundleException.stale`: bundles are build artifacts, so a mismatch is
a rebuild.

| Section id | Read by | Holds |
|---|---|---|
| `impeller` (`ShaderBundle.impellerSection`) | Impeller | `impellerc` output, checked against `sdk` with `compiledFor` |
| `webgl` | WebGL2 | GLSL ES 3.00 sources by name, as JSON |
| `webgpu` | WebGPU | WGSL and the reflection that goes with it, versioned inside the document |
| `material` | the software rasteriser | each material-language stage's source (`encodeMaterialSection`) |
| `kernel` | every device with compute | each kernel's source, in the kernel language |
| `flutter3d.stamp` | the build and `doctor` | the `EngineBundleStamp` |
| `d3d12` (`ShaderBundle.d3d12Section`) | nothing yet: reserved for a Direct3D 12 backend | DXIL or HLSL with each name's register and space, when it has a writer; none today |
| `<package>.<name>` | a backend from outside | its compiler's own bytes, whatever its `MaterialCompiler` writes; no two backends share one, and any undotted name is the engine's |

**`sdk` and `compiledFor` are the Impeller toolchain's.** `sdk` is the
Dart token of the `impellerc` that wrote the `impeller` section, and
`compiledFor` compares that alone; no other section is checked against it.
Every other section carries its own toolchain and version inside its
payload, as `webgpu` versions its document, and a `d3d12` writer, when it
comes, does the same. The engine's revision is the `flutter3d.stamp`
section's, not the header's.

`EngineBundleStamp` (in `flutter3d_shaders`) is what the engine's own bundle
carries besides its compiled sections: the Dart (`dart`) and the Flutter
engine revision (`engine`) that built it, the `needs` it was written for,
whether it is `full`, and its stage count. The project's build hook writes
the engine bundle to `EngineBundleStamp.projectAsset` and keeps the previous
one beside it for a hot reload across the rebuild.

### The material compiler

A backend turns the material language into its section with a
`MaterialCompiler` (`package:flutter3d_shaders/backend.dart`): `backend`
(its device's `backendId`), `bundleSection`, `compilesAtRunTime` (false by
default), `isSectionWrittenByBuild` (false), and
`compile(MaterialCompileRequest)` to a `MaterialCompileResult` or a
`MaterialCompileException`. A `MaterialCompilerRegistry` finds a compiler by
`backendId`, exactly. `compileStage` in `package:flutter3d_shaders/compile.dart`
hands a backend SPIR-V and text for a `ShaderTarget` (`spirv`, `wgsl`, `msl`,
`hlsl`, `glsl`), with glslang and naga on the machine.

**How a compiler from outside is found.** `RuntimeShaders` asks the
registered compiler of the backend the game runs on. The build finds the
rest itself: a backend package declares its compiler under
`flutter3d_backend:` in its pubspec (`backend`, its `backendId`; `section`,
its `bundleSection`; `compiler`, a Dart file that runs it through
`runMaterialCompiler`), which the `--kind backend` template writes. The
build (`runShaderBuild`, behind the build hook and `flutter3d shaders`, and
`runMaterialBuild`) discovers those markers among the project's
dependencies (`PluginDiscovery.backendCompilers`) and runs each compiler as
a process against the project's package config
(`ProcessMaterialCompiler` in `flutter3d_build`), so the build never
imports a backend it has never heard of. Each is asked for its section of
the engine's bundle and of every material's. `runShaderBuild(registry:)`
still takes a registry of its own, which replaces discovery, for a tool
that holds the compilers in process. A backend may also ship its section
in a bundle of its own, or compile at run time (`compilesAtRunTime`).
CONTRACTS, ["A backend's material compiler"](../../docs/CONTRACTS.md#a-backends-material-compiler),
has the details.

### The shader ABI

The engine asks for entry points (`requiredShaders`, and `computeShaders`
for a backend that computes), uniform blocks and members by name.
`stageBindings` and `uniformBlocks` in `flutter3d_shaders/backend.dart` are
the same facts as code, and `checkStageAgreement` holds each pipeline's two
stages to each other before a bundle is written.
`packages/flutter3d_shaders/api/flutter3d_shaders.abi` records the whole ABI
one fact a line, and the structure rule **`the shader ABI only grows`** fails
on any line of the base recorded at 1.0.0-rc.1 that is gone: a dropped stage,
a removed or reordered member, a moved offset, a renumbered vertex input.

**The material binding budget.** One stage binds at most 16 textures, 16
samplers and 12 uniform blocks, the engine's and the material's together
(`MaterialStageBudget`); a lit model's own share is 3 textures and 4 uniform
blocks in every 1.x (`materialTextures`, `materialUniformBlocks`). Every
build counts each emitted stage and refuses one over budget, naming it.

**What grows in a minor**: entry points, blocks, members appended,
`ShaderStageKind` values, section ids, section payload versions, binding
kinds in `StageBindings`, budget-neutral engine bindings. **What is frozen**:
every line of the ABI base, the container's layout per version, each kind's
code, the budget's material share.

## Lifetime

Every handle a device makes has one owner, the code that asked for it, and a
`dispose` that gives it back once; the device's `release…` member is the
same call from the other side. A second `dispose` asserts in a debug build,
and a backend calls `debugCheckLive(handle, operation)` before it binds,
draws from, copies or reads a handle, so a debug build names the call that
used a disposed one. A `ShaderHandle` is the exception: the library hands one
stage to every caller, so its `dispose` gives back a reference
(`forgetShader` drops it from a library's map).

**Deferred destruction.** A release may come as soon as the caller has
*submitted* its last use, while the GPU may still read the object. The
device keeps it alive until the work that reads it is done, by
`onFrameComplete` at the latest, then destroys it. WebGL2 and WebGPU get this
from their APIs, the software rasteriser has finished every pass by
`submit`, Impeller's objects go through the collector. **A backend over
Vulkan or Metal directly must queue the destruction itself**; destroying at
once is a use-after-free on the GPU.

**Frames in flight.** The HAL has no frame count. `beginFrame` tells the
backend to rotate what it rotates (a ring of uniform allocators, say), and
`onFrameComplete(whenDone)` tells the engine when the frame being encoded is
finished, so a presented texture goes back into rotation exactly when the
work that read it is done. A backend whose submission is synchronous calls
`whenDone` at once.

**The frame's two ends**, since 1.0.0-rc.3. The renderer opens each frame
with `beginFrameWith(DeviceFrameInfo)` (`frameId`, the renderer's frame
counter, increasing and not always by one; `targetPresentTime`, null while
the renderer does not know it) and closes it with `endFrame()` after the
last pass is submitted, and also after a frame that threw, so every start
is matched by an end. `beginFrameWith` calls `beginFrame` by default and
`endFrame` does nothing, so a backend written against 1.0.0-rc.2 rotates
what it rotated. A backend that batches submissions flushes at `endFrame`;
one that keys fences on frames reads `frameId`. WebGPU and the wgpu sidecar
report what they heard during the frame at `endFrame`. Neither end throws.
The name is `DeviceFrameInfo` because `FrameInfo` is `flutter3d_app`'s, about
a frame shown, and `FrameTiming` is `dart:ui`'s.

**Device loss.** `lost` is a stream of `DeviceLoss` (`reason`:
`DeviceLossReason.destroyed` or `unknown`, an open class whose `byName`
reads a logged reason back; `message`;
`isRecoverable`; `restored`); `isLost` is the current state for a late
subscriber. After a loss every handle is spent. A recoverable loss (a WebGL
context) is followed by an event with `restored` true, after which the
application rebuilds its renderer on the same device; any other means a new
device. `PipelineRefusalReason.deviceLost` reports a pipeline lost with it.
`dispose` releases everything, reports `DeviceLossReason.destroyed` on `lost`
once (every backend, the null example and the wgpu sidecar included), and a
handle used afterwards draws nothing. **A second `dispose` does nothing**: no
throw and no second loss; WebGL2 threw a `StateError` before its
1.0.0-rc.1, and WebGPU before its 1.0.0-rc.1. A renderer and the owner that opened the device can
both let go of it. The conformance checks `a dispose is told on lost as
destroyed` and `a second dispose does nothing` hold every backend to both.

**Errors that arrive late.** `errors` is a stream of `DeviceError` (`kind`, a
`DeviceErrorKind`: `validation`, `outOfMemory`, `internal`, `shaderCompile`;
`operation`; `message`; `exception`, the typed refusal the call would have
thrown), for an API that answers after the call returned: WebGPU's error
scopes and `uncapturederror` reach it at the start of the next frame. A
refusal the device does not survive is a `DeviceLoss`, never both.
**`beginFrame` throws none of them**, on any backend, since 1.0.0-rc.1;
WebGPU threw the last frame's refusals there before, a term no other backend
kept. `Flutter3dView` listens on the device it draws with: each operation's
first refusal goes to the engine's log as an error and, in a debug build,
to `FlutterError.reportError`. A stream nobody hears drops what it carries,
so code that opens a device without the view listens itself.

**What a refusal concerns, and which call made it**, since 1.0.0-rc.3.
`DeviceError.subject` is the handle the refused call made (a
`TextureHandle`, a `PipelineHandle`, a `StorageBuffer`…) or its label, where
the backend knows; null where it cannot say, and on every error before
1.0.0-rc.3. `pushErrorScope(DeviceErrorFilter)` and `popErrorScope()` bracket
calls the way WebGPU's scopes do: scopes nest, an error goes to the innermost
open scope whose filter admits it (`DeviceErrorFilter.validation` admits
`validation` and `shaderCompile`, `outOfMemory` and `internal` their own
kinds), and the pop answers the errors caught, in order, once every verdict
about the calls inside has arrived. WebGPU uses the browser's scopes, and a
call it guards itself files its verdict into the application's scope that
was open when it was made; an error a scope catches there is not reported on
`errors`. The wgpu sidecar scopes what wgpu's uncaptured callback kept. The
default, for every other backend, catches what arrives on `errors` while the
scope is open and leaves it on `errors` as well; a backend that throws every
refusal from its call answers empty scopes. A pop with no scope open fails
with a `StateError`, as WebGPU's pop rejects.

**What is frozen**: one owner and one `dispose` per handle, deferred
destruction, `lost` as the one place a loss is reported, `errors` as the one
place a late refusal is, and a `beginFrame` that throws neither.

## Threading and asynchronous answers

The contract names no threads. A device is a Dart object and is called from
the isolate that opened it, one call at a time; nothing in the HAL is sent
between isolates. What may wait on the GPU is a `Future`, and none of them
stalls the caller:

| Member | Completes |
|---|---|
| `readback` | when the copy queued at the call is done, usually a frame or two later; a whole texture outside `readbackFormats` is converted (`readbackConverts`), which may wait |
| `readBuffer`, `mapBuffer`, `readQueryResults` | once every pass submitted before the call has finished with the buffer or set |
| `loadShaders`, `overwriteTexture` | in the same turn on the engine's backends; asynchronous because one backend's own call is |
| `createPipelineAsync`, `createComputePipelineAsync` | when the pipeline is linked, off the calling turn where the API allows |
| `SharedTexture.publish`, `SharedBuffer.publish` | when the consumer can read what was written |

Writes (`overwriteGeometry`, `writeBuffer`, `writeTexture`,
`overwriteTexture`) are visible from the next pass, never the one already
encoded. A stall belongs in a test: `SynchronousBufferReadback.readBufferSync`
reads a buffer in the calling turn and is reached through `testing.dart`.

## Refusals

Every refusal is a typed exception, thrown where the request is made and
never answered with null (the creators answered null before 1.0).

| Exception | Base | When |
|---|---|---|
| `UnsupportedCapabilityException` (foundation) | `CapabilityException` | a feature the device does not list; carries `feature` (a `Capability`), `backend`, `reason` |
| `DeviceResourceException` | `ResourceException` | the device has the feature and still cannot honour the request (`operation`, `backend`, `reason`, `cause`) |
| `DeviceUnavailableException` | `ResourceException` | a device would not open, or every backend a registry holds refused (`refusals`; since 1.0.0-rc.4 `report`, each candidate with its `Rejected` reasons) |
| `PipelineRefusedException` | `ResourceException` | reported on `pipelineRefusals`, not thrown from a draw |
| `ShaderBundleException` | `ResourceException` | a bundle a device will not load; `stale` when rebuilding cures it |
| `ComputePlacementException` | `CapabilityException` | a compute step nothing can run |
| `SharingException` | `CapabilityException` | a sharing mode demanded and not available |
| `ArgumentError` | | a request the caller could have checked: a readback of a multisampled, transient or cube texture, a region outside the texture |

`refuse` and `refuseResource` on `GraphicsDevice`, `DeviceFeatures.require`
and the descriptors' `checkFeatures` build the first two, so the words are
the same everywhere. **A refusal is never a substitution**: a backend that
cannot draw wireframe refuses `setPolygonMode(PolygonMode.line)` rather than
filling the triangles. A backend that has not built a feature yet says so
the same way, with a `TODO(<backend>)` at the refusal.

**No `UnsupportedError` reaches a caller**, since 1.0.0-rc.1. A backend's
own conversions (a format it has no layout for, a value a later version
names, a copy between kinds it keeps apart) throw a `DeviceResourceException`
through `refuseResource` or the backend's helper over the same constructor;
`UnsupportedError` stays only on an arm marked `// unreachable:` with the
reason, and a structure rule reads every backend's `lib/` for it. A wildcard
arm over an open set is reachable, by the constant a minor adds, and refuses
that value by name.

In conformance, a check a device cannot be asked **declines**:
`decline(device, why)` throws `ConformanceDeclinedException` with the
device's `backendName` at the front of the sentence, and the runner reports
the check skipped with that sentence. A decline is never a pass.
`makeDevice` may decline too, on a machine with no device for the backend.

## Conformance

`flutter3d_conformance` turns the contract into executable checks. A backend
is finished when they pass.

```dart
import 'package:flutter3d_conformance/flutter3d_conformance.dart';

void main() => runDeviceConformance(
  backend: VulkanDevice.id,
  makeDevice: VulkanDevice.open,
  checks: coreChecks,
);
```

`runDeviceConformance(backend:, makeDevice:, ownShaders:, checks:)` calls
the factory fresh for each check and disposes the device after it. Leave
`checks:` out and `conformanceChecks` runs; `ownShaders` adds the
loaded-bundle check (`loadedBundleChecks`, also in `conformanceChecksWith`).
The suite uses its own `require`, not `expect`, so the same list runs from an
application where there is no test runner (Impeller's harness).

| Tier | What it needs |
|---|---|
| `coreChecks` | clears, uploads, readback and the refusals; no shader |
| `capabilityChecks` | the honesty check, `every capability a device reports is honest`: each listed feature passes a minimal call, each unlisted one is refused by that feature's name. `unprobedFeatures` names what it cannot probe and why |
| `computeChecks` (with `kernelChecks`) | `compute`; declines otherwise |
| `multiviewChecks`, `sharingChecks`, `fieldResidenceChecks`, `xrChecks` | pass or decline on a device that does not draw |
| `featureOutputChecks` | the bytes a 1.0 feature of buffers, copies, writes and sharing hands back, and the device's lifetime (its dispose told on `lost`, a second dispose harmless); declines without the feature |
| `frameChecks` (since 1.0.0-rc.3) | the frame's two ends, error scopes, a mip level and an array layer through `readbackLevel`, and a float level refused by `floatReadback`; uploads and readbacks alone, declining by feature |
| `drawnOutputChecks` (in `shaderChecks`) | the pixels each 1.0 feature that changes a draw leaves, sRGB decoded and encoded; declines without the feature |
| `shaderChecks` | the engine's stages compiled for the backend, and a rasteriser |
| `loadedBundleChecks(ownShaders)` | a backend that can pack its own shaders as a loadable bundle |

A new backend runs `coreChecks` first, then everything but the shader tier
(`conformanceChecks.where((c) => !shaderChecks.contains(c))`, the null
backend's line), then the whole list once it draws. The fuzzer
(`generateFuzzProgram`, `fuzzSeed`, `fuzzDifference`, `shrinkFinding`)
compares a backend's pixels with a reference device's.

**Every feature added in 1.0 is held by its output**, not by whether its
call returns: `outputChecks` names, per feature, the check that compares
what it drew or wrote with the software rasteriser's arithmetic, and
`unmeasuredFeatures` the few no stage in the engine's bundle can draw yet
(the shader-language features, render-stage storage, dual-source blending,
the comparison sampler, read-write storage textures), each with its reason.
`tool/structure.dart` holds the table to the feature list.

**What grows in a minor**: checks and tiers, as the contract grows. A check
for a feature declines on a device that does not list it, so a new feature's
checks ask nothing of a backend written before it.

## The backends

| Backend | Package | `backendId` | `backendName` | Origin | Depth range | Notes |
|---|---|---|---|---|---|---|
| Software rasteriser | `flutter3d_cpu` | `cpu` | the software rasteriser | top left | 0 to 1 | the reference; no GPU, runs in CI |
| WebGL2 | `flutter3d_webgl` | `webgl` | WebGL2 | bottom left | 0 to 1 with `EXT_clip_control`, else −1 to 1 | features decided per context |
| WebGPU | `flutter3d_webgpu` | `webgpu` | WebGPU | top left | 0 to 1 | asks the adapter for every feature it knows |
| Impeller | `flutter3d_impeller` | `impeller` | Impeller | top left | 0 to 1 | over `flutter_gpu`; gaps are refusals with `TODO(impeller)` |
| wgpu sidecar | `flutter3d_wgpu` | `wgpu` | the wgpu sidecar | top left | 0 to 1 | computes, draws nothing; `ComputePlacement.sidecar` |

What each reports, at this commit. "if …" is decided when the device opens;
"adapter" means the WebGPU adapter offered the feature.

| Feature | cpu | webgl | webgpu | impeller | wgpu |
|---|---|---|---|---|---|
| `alphaToCoverage` | no | if MSAA proven | yes | no | no |
| `baseVertexBaseInstance` | yes | if `WEBGL_draw_instanced_base_vertex_base_instance` | yes | no | no |
| `blendConstant` | yes | yes | yes | no | no |
| `blendConstantAlpha` | yes | yes | no | no | no |
| `bufferCopy`, `bufferTextureCopy` | yes | yes | yes | no | no |
| `buffers` | yes | yes | yes | yes | yes |
| `clipDistances` | no | no | if adapter | no | no |
| `colorWriteMask` | yes | yes | yes | no | no |
| `compute` | yes | no | yes | no | yes |
| `cubeArrayTextures` | yes | no | yes | no | no |
| `cubeTextures` | yes | yes | yes | if a probe cube allocates | no |
| `depthBias` | yes | yes | yes | no | no |
| `depthBiasClamp` | yes | no | yes | no | no |
| `depthClamp` | yes | if `EXT_depth_clamp` | if adapter | no | no |
| `dualSourceBlending` | yes | if `WEBGL_blend_func_extended` | if adapter | no | no |
| `exactIntegerClear` | yes | yes | yes | no | no |
| `float32Blendable` | yes | if `EXT_color_buffer_float` and `EXT_float_blend` | if adapter | Metal on macOS | no |
| `float32Filterable` | yes | if `OES_texture_float_linear` | if adapter | Metal on macOS | no |
| `float32Renderable` | yes | if `EXT_color_buffer_float` | yes | Metal on macOS | no |
| `fractionalViewport` | yes | no | yes | no | no |
| `fragmentDepth` | yes | yes | yes | Metal and Vulkan | no |
| `gpuTimestamps` | no | if `EXT_disjoint_timer_query_webgl2` | if adapter | no | no |
| `independentBlend` | yes | if `OES_draw_buffers_indexed` | yes | yes | no |
| `indirectDispatch`, `indirectDraw` | yes | no | yes | no | no |
| `indexUint32` | yes | yes | yes | yes | no |
| `indirectFirstInstance` | yes | no | if adapter | no | no |
| `manualMipmaps` | yes | yes | yes | if `flutter_gpu` says so | no |
| `mappedBuffers` | yes | yes | yes | no | no |
| `minMaxBlend` | yes | yes | yes | no | no |
| `multiDraw`, `nonIndexedDraw` | yes | yes | yes | yes | no |
| `multiDrawIndirect` | yes | no | if adapter | no | no |
| `multiview` | no | if `OVR_multiview2` | no | no | no |
| `occlusionQuery` | yes | yes | yes | no | no |
| `offscreenMultisample` | no | if MSAA proven | yes | if `flutter_gpu` says so | no |
| `pipelineStatisticsQuery` | yes | no | no | no | no |
| `pointPrimitives` | yes | yes | yes | yes | no |
| `primitiveStrips` | yes | yes | yes | Metal and Vulkan | no |
| `readWriteStorageTextures` | yes | no | yes | no | no |
| `renderBundles` | yes | yes | yes | no | no |
| `renderStageStorage` | yes | no | no | no | no |
| `renderToArrayLayer` | yes | yes | yes | no | no |
| `renderToMipLevel` | yes | yes | yes | Metal and Vulkan | no |
| `reversedDepth` | yes | if `EXT_clip_control` | if adapter has `depth32float-stencil8` | if the depth format is `d32FloatS8UInt` | no |
| `rg11b10Renderable` | no | if `EXT_color_buffer_float` | if adapter | no | no |
| `samplerBorderColor` | yes | no | no | no | no |
| `samplerCompare`, `samplerLodClamp` | yes | yes | yes | no | no |
| `separateStencilMasks` | yes | no | no | yes | no |
| `shaderF16`, `subgroups` | no | no | if adapter | no | no |
| `sharedBuffers`, `sharedFences`, `sharedTextures` | no | no | no | no | no |
| `stencil` | yes | yes | yes | if there is a depth-stencil format | no |
| `storageTextures` | yes | no | yes | no | yes |
| `synchronousReadback` | yes | yes | no | no | yes |
| `texture1D` | yes | no | yes | yes | no |
| `texture3D`, `textureArrays` | yes | yes | yes | no | no |
| `textureCompressionASTC` | no | if `WEBGL_compressed_texture_astc` | if adapter | if `flutter_gpu` has the family | no |
| `textureCompressionASTCHdr` | no | no | no | if `flutter_gpu` has the family | no |
| `textureCompressionBC` | no | if the S3TC, RGTC and BPTC extensions are all there | if adapter | if `flutter_gpu` has the family | no |
| `textureCompressionETC2` | no | if `WEBGL_compressed_texture_etc` | if adapter | if `flutter_gpu` has the family | no |
| `textureCopy` | yes | yes | yes | no | no |
| `textureWrites` | yes | yes | yes | yes | no |
| `timestampQuery` | yes | if the timer extension counts timestamps | if adapter | no | no |
| `uniformBuffers` | no | yes | yes | yes | no |
| `uniformBytes` | no | yes | yes | yes | no |
| `viewportBeyondTarget` | yes | yes | no | no | no |
| `wireframe` | no | no | no | on Metal and Vulkan, not OpenGL ES | no |

**A point is one pixel wide wherever `pointPrimitives` is listed.**
WebGPU rasterises a point list at one pixel and has no point size, and
the others are held to it, so a node that wants sized points (a point
cloud, a sparkle) draws them as quads.

The software rasteriser's constructor can withhold any feature
(`withhold:`), which is how a refusal is exercised with real pixels behind
it. Its full reasons are on `CpuDevice`; each backend's are beside its
`features`.

**The starting point for a fifth** is `examples/flutter3d_backend_null`: a
device with no GPU that keeps textures in memory, clears, uploads,
overwrites, copies and reads them back, refuses every pipeline at its first
draw, and passes every check but the shader tier. It imports only published
libraries, and the structure rule `an outside example reaches only the
published API` keeps it so. `flutter3d create plugin --kind backend --name
<name>` writes the same backend under a new name (`<Name>Device`,
`<Name>Pass`, `register<Name>Backend`, `<Name>MaterialCompiler`, two tests);
a test in `flutter3d_build` holds the template to the example file for file.

## Testing helpers

| Helper | Library | What it is for |
|---|---|---|
| `FakeBackend` | `testing.dart` | a device that records instead of drawing: `calls`, `passes` (`FakePass`, with `commands` of `Recorded` subtypes), `bindingViolations`, `liveHandles` (what a test made and did not give back), `pipelineBuilds`; switches for missing shaders, refused pipelines, missing features, `lose(DeviceLoss)`, `reportError(DeviceError)`, and `finishOldestFrame` to drive `onFrameComplete`; its `dispose` reports `destroyed` on `lost` |
| `RecordingDevice` | `trace.dart` | wraps any device and keeps every call as a `TraceEvent`; `Trace.encode` writes it (`.f3dtrace`), `replayTrace(trace, device)` draws it again on any backend. A created texture keeps its whole `TextureDescriptor` and an attachment its face, level, layer and read-only flags (`TraceColorTarget`, `TraceDepthTarget`, classes that grow with `ColorTarget` and `DepthTarget`), which is format version 2 (`Trace.formatVersion`; a version 1 trace reads unchanged); `unrecorded` lists calls it passed through without recording |
| `renderFrame(device:)` | `flutter3d_testing` | opens a `BackendOpener` with a `DeviceRequest` of the frame's size, draws the engine's frame, reads the pixels back, disposes the device; the software rasteriser when `device` is left out |
| `testReplay(device:)`, `expectReplayMatches(device:)` | `flutter3d_testing` | replay a tape and compare goldens on one device opened for the run |
| `drawOnce` | `flutter3d_testing` | the layer under both, for a test that keeps its own device and renderer |
| `MaskedDevice(inner, disabledFeatures:)` | `testing.dart` | any live device answering as if it lacked the features named: `features`, the limits and format answers they carry, and a refusal by name from every call they gate (device, render, compute and transfer passes), so a fallback branch runs on the machine at hand; the honesty check passes through it on the software rasteriser with each of its features masked in turn |
| `ValidatingDevice(inner, {onViolation})` (since 1.0.0-rc.3) | `flutter3d_hardware.dart` | any live device holding every caller to the contract, each rule a `HalRule`: a handle given back or made elsewhere, a frame's ends unmatched, a pass, error scope or declaration open at `endFrame`, a call after `submit`, a draw without a pipeline or without anything to count, a write outside what it writes; and between `pushDeclared(user, reads:, writes:, governs:)` and `popDeclared()`, a read or write of a governed resource the user did not declare (a frame-graph node's `reads` and `writes`). A `HalContractViolation` (an `Error`) is thrown before the call, or handed to `onViolation` and the call goes on; `violations` keeps them all. The feature gates are an empty `MaskedDevice` underneath. The conformance suite run through it on the software rasteriser reports only the three misuses its refusal checks make on purpose |

`ValidatingDevice` holds a caller to the HAL's contract on any backend;
between `pushDeclared` and `popDeclared` it checks a user's reads and
writes against its declaration. `FrameContext.device` is otherwise
unchecked. `BackendChoice.of(device)` says what a registry passed over to
open the device it did: backends that would not start, compute devices that
would not start, and adapters skipped. Its `report` (since 1.0.0-rc.4) is a
`DeviceReport`: every backend tried, in order, each chosen or rejected with
a `Rejected` per reason — `refused`, `missingFeature` with the feature,
`limitShortfall` or `unknownLimit` with the limit, `wrongBackend` — and
`toJson()` for a support report. A registry that opens nothing puts the
same report on the `DeviceUnavailableException` it throws.

A golden set drawn on a backend belongs to that backend: keep it in a
directory of its own.

## The reference standards

The HAL is checked against four explicit APIs: **Vulkan, Metal, WebGPU and
Direct3D 12**. Names follow WebGPU where WebGPU has the thing, and the
default limits are WebGPU's minimums; WebGPU was itself designed to fit the
other three, so most of the vocabulary maps onto all four without effort.
Direct3D 12 joined the list in 1.0.0-rc.1 as a check rather than a
model: it is where WebGPU's portability hides costs a native backend pays
(2048 shader-visible samplers, the strip cut value inside a pipeline
object, `SV_InstanceID` without its base, no specialisation constants in
DXIL, 14 constant buffers a stage on Direct3D 11 hardware).

**Every new HAL feature says how it maps onto each of the four.** A
`DeviceFeature` a change adds, stable or reserved, gets its row in the
table below in the same change, saying what it is on Direct3D 12 (the call,
the feature query, or "none: refused"); its doc comment says what it is on
Vulkan, Metal and WebGPU. The structure rule "the HAL keeps the shapes it
settled before the freeze" fails on a `DeviceFeature` in the snapshot with
no row here. A new field or
member says the same in its doc comment where its mapping is not obvious.

Nothing in the frozen 1.0 signatures had to change for Direct3D 12: what a
backend there needs beyond 1.0 arrives in a minor, as new constants of open
classes, descriptor fields and members with refusing defaults.

### The vocabulary on Direct3D 12

| HAL | Direct3D 12 | What a backend does |
|---|---|---|
| `DeviceRegistry`, `DeviceRequest` | `IDXGIFactory6::EnumAdapterByGpuPreference`, `D3D12CreateDevice` | `powerPreference` becomes `DXGI_GPU_PREFERENCE`; `checkSatisfiedBy` passes over an adapter that falls short. WARP is the software adapter CI can run on |
| `features`, `limits`, `textureFormatSupport` | feature level 11_0 to 12_2, `CheckFeatureSupport` (`OPTIONS` to `OPTIONS21`, `FORMAT_SUPPORT`) | each tier becomes a feature; feature level 11_0 already covers WebGPU's default limits |
| `lost`, `errors` | `DXGI_ERROR_DEVICE_REMOVED` and `_RESET`, a TDR; `ID3D12InfoQueue1::RegisterMessageCallback` | a removal is an unrecoverable `DeviceLoss`; the debug layer's messages go to `errors` |
| one queue, passes in submission order | a direct queue (and the copy and compute queues a backend keeps inside) | a copy queue may serve `TransferEncoder`; a compute queue waits for `asyncCompute` |
| `CommandEncoder`, `ComputeEncoder`, `TransferEncoder` | a command list and its allocator | one list per pass, or a share of one; allocators rotate on `beginFrame` and `onFrameComplete` |
| `RenderPassDescriptor`, `LoadAction`, `StoreAction`, `resolveTexture` | `BeginRenderPass` with `D3D12_RENDER_PASS_BEGINNING_ACCESS` and `_ENDING_ACCESS` | nearly one to one: clear, preserve, discard, resolve; `deviceTransient` is ordinary memory discarded at the end |
| binding by name (`bindTexture`, `bindUniformBlock`, `bindStorageBuffer`, `bindUniformBytes`) | a root signature (64 DWORDs of constants, root descriptors, tables) | the backend builds one per pipeline from the stages' reflection, maps each name to a root parameter or a table slot, and copies descriptors into a shader-visible ring per draw (or caches tables as the WebGPU backend caches bind groups) |
| `SamplerDescriptor`, a value | a sampler heap of at most 2048 shader-visible descriptors | a cache keyed by the description, with eviction; `releaseSampler` is the hook |
| `createPipeline` and `PassState` | a monolithic PSO | looked up in a cache at `draw()`, keyed by the stages, the pass state, the target formats and sample count, the topology type **and the index format** (the strip cut value lives in the PSO) |
| no barriers, hazards tracked by the backend | legacy resource states or enhanced barriers (Agility SDK 1.608) | per subresource state, as a Vulkan backend keeps; a pass is a natural barrier point; writes in one compute pass are visible to the next dispatch, which is a UAV barrier between dispatches unless the bindings prove it unneeded |
| allocation, staging, deferred destruction | heaps, placed and reserved resources, residency | inside the backend (D3D12MA); objects are kept until the frame's fence passes |
| `writeBuffer`, `writeTexture`, `readback`, `mapBuffer`, `BufferTextureLayout` | upload and readback heaps, `Map`, `CopyTextureRegion` | a row pitch of 256 bytes, as WebGPU's; a write outside a pass goes through a staging ring before the next pass |
| `GpuFence` | `ID3D12Fence`, a 64-bit timeline | one to one |
| `NativeHandle`, `shareableKinds` | `CreateSharedHandle`, `OpenSharedHandle` | `d3d12SharedResource` and `d3d12SharedFence` |
| `QuerySet`, `readQueryResults`, `PipelineStatistic` | query heaps, `ResolveQueryData`, `D3D12_QUERY_DATA_PIPELINE_STATISTICS` | one to one; the five counters are all there |
| `RenderBundle` | a bundle command list | the same restrictions: no targets, clears or queries inside |
| `drawIndirect`, `multiDrawIndirect`, `dispatchIndirect` | `ExecuteIndirect` with a command signature | `SV_VertexID` and `SV_InstanceID` leave out the base vertex and first instance, so a backend passes them in a root constant, as naga does |
| shaders, F3SB sections | DXIL from DXC (DXBC from FXC at shader model 5.1) | SPIR-V, naga's HLSL, DXC; the `d3d12` section is reserved, and CI lints every engine stage through that road |
| presenters | a DXGI flip swap chain | a presenter hands the frame to Flutter through a shared texture; the HAL presents nothing |
| `framebufferOrigin`, `depthRange` | top left, 0 to 1 | the same; nothing flips |

Where Direct3D 12 needs something the HAL leaves to the backend, the cost is
the backend's and the shape is unchanged: an Agility SDK build exports
`D3D12SDKVersion` from the executable, which a Flutter application does in
`windows/runner`; the material binding budget (16 textures, 16 samplers,
12 blocks a stage) fits even Direct3D 11's 14 constant buffers.

### Each feature on Direct3D 12

| Feature | Direct3D 12 |
|---|---|
| `offscreenMultisample` | `SampleDesc.Count` above one and `ResolveSubresource`; four samples for the common formats at feature level 11_0 |
| `blendConstant` | `OMSetBlendFactor` and `D3D12_BLEND_BLEND_FACTOR` |
| `blendConstantAlpha` | `D3D12_BLEND_ALPHA_FACTOR`, where `OPTIONS13.AlphaBlendFactorSupported`; refused otherwise |
| `manualMipmaps` | always: a chain in the resource and in the view |
| `cubeTextures` | always: a `TextureCube` view over six array slices |
| `renderToMipLevel` | always: the render target view's `MipSlice` |
| `wireframe` | always: `D3D12_FILL_MODE_WIREFRAME` |
| `alphaToCoverage` | always: `AlphaToCoverageEnable` |
| `stencil` | always: `D24_UNORM_S8_UINT` and `D32_FLOAT_S8X24_UINT` |
| `gpuTimestamps` | timestamp queries on the direct queue, `GetTimestampFrequency` |
| `compute` | always at feature level 11_0: a compute PSO and `Dispatch` |
| `float32Filterable` | per format, `CheckFeatureSupport(FORMAT_SUPPORT)` sample with a linear filter |
| `float32Renderable` | per format, render target support |
| `float32Blendable` | per format, blendable support |
| `independentBlend` | always: `IndependentBlendEnable` |
| `textureArrays` | always |
| `texture3D` | always |
| `cubeArrayTextures` | always at feature level 11_0: a `TextureCubeArray` view |
| `renderToArrayLayer` | always: the render target view's `FirstArraySlice` |
| `textureWrites` | always: an upload heap and `CopyTextureRegion` |
| `buffers` | always: committed buffers |
| `bufferCopy` | always: `CopyBufferRegion`; a clear through `ClearUnorderedAccessViewUint` or a copy from zeroed memory |
| `textureCopy` | always: `CopyTextureRegion` |
| `bufferTextureCopy` | always: `CopyTextureRegion` with a placed footprint (256-byte rows, 512-byte offsets) |
| `storageTextures` | always: a `RWTexture2D` unordered access view |
| `readWriteStorageTextures` | typed UAV loads: the 32-bit single-channel formats always, the rest where `OPTIONS.TypedUAVLoadAdditionalFormats` |
| `renderStageStorage` | unordered access views in any stage |
| `indirectDraw` | `ExecuteIndirect` with a draw signature |
| `indirectDispatch` | `ExecuteIndirect` with a dispatch signature |
| `indirectFirstInstance` | `StartInstanceLocation` in the arguments, read by the shader through a root constant |
| `nonIndexedDraw` | always: `DrawInstanced` |
| `depthBias` | the rasteriser state's bias (a PSO field), or `RSSetDepthBias` where `OPTIONS16.DynamicDepthBiasSupported` |
| `depthBiasClamp` | always: `DepthBiasClamp` |
| `colorWriteMask` | always: `RenderTargetWriteMask` |
| `depthClamp` | always: `DepthClipEnable` false clamps to the viewport's depth range. The constant names the effect, clamping depth instead of clipping it; its wire name, `depth-clip-control`, is WebGPU's feature that grants it. Both stay for 1.x |
| `minMaxBlend` | always: `D3D12_BLEND_OP_MIN` and `_MAX` |
| `dualSourceBlending` | always: the `SRC1` factors, on target zero |
| `samplerCompare` | always: a comparison filter and `SampleCmp` |
| `samplerLodClamp` | always: `MinLOD` and `MaxLOD` |
| `samplerBorderColor` | always: `D3D12_TEXTURE_ADDRESS_MODE_BORDER` with a `BorderColor` in a heap sampler |
| `occlusionQuery` | always: `D3D12_QUERY_TYPE_OCCLUSION` |
| `timestampQuery` | always: `D3D12_QUERY_TYPE_TIMESTAMP` and `ResolveQueryData` |
| `textureCompressionBC` | always at feature level 11_0 |
| `textureCompressionETC2` | none: refused |
| `textureCompressionASTC` | none: refused |
| `textureCompressionASTCHdr` | none: refused |
| `rg11b10Renderable` | per format: `R11G11B10_FLOAT` render target support |
| `shaderF16` | shader model 6.2 with `OPTIONS4.Native16BitShaderOpsSupported` |
| `subgroups` | shader model 6.0 wave operations, `OPTIONS1.WaveOps` |
| `clipDistances` | always: `SV_ClipDistance` |
| `uniformBytes` | root constants, or a constant buffer view into an upload ring |
| `mappedBuffers` | always: `Map` on an upload or readback heap |
| `synchronousReadback` | a readback heap and a CPU wait on the frame's fence |
| `pipelineStatisticsQuery` | always: `D3D12_QUERY_TYPE_PIPELINE_STATISTICS` |
| `renderBundles` | always: bundles |
| `multiDraw` | a loop of `DrawIndexedInstanced`, or `ExecuteIndirect` over arguments written to an upload buffer |
| `multiDrawIndirect` | `ExecuteIndirect` with `MaxCommandCount` and a count buffer |
| `baseVertexBaseInstance` | always: `BaseVertexLocation` and `StartInstanceLocation`, the shader reading them through a root constant |
| `reversedDepth` | always: `D32_FLOAT` and a greater comparison |
| `viewportBeyondTarget` | always: viewports from −32768 to 32767 |
| `multiview` | view instancing, `OPTIONS3.ViewInstancingTier`, `SV_ViewID` |
| `multiviewMultisample` | a multisampled `Texture2DArray` render target with its resolve done per slice, `ResolveSubresource` on each; with view instancing, where the adapter allows multisampled array textures |
| `sharedTextures` | a resource on a `D3D12_HEAP_FLAG_SHARED` heap and `CreateSharedHandle`: `d3d12SharedResource` |
| `sharedBuffers` | the same, for a buffer |
| `sharedFences` | an `ID3D12Fence` made with `D3D12_FENCE_FLAG_SHARED`: `d3d12SharedFence` |
| `texture1D` | always |
| `primitiveStrips` | always, with `IBStripCutValue` in the PSO for restart |
| `pointPrimitives` | always: a point list, one pixel a point |
| `indexUint32` | always: `R32_UINT` indices |
| `fractionalViewport` | always: a viewport in floats |
| `uniformBuffers` | a root constant buffer view at a buffer's GPU address, 256-byte aligned |
| `exactIntegerClear` | `ClearRenderTargetView` takes four floats, exact only to 2^24: listed by a backend that clears an integer target past it with a draw or a compute write, left out otherwise |
| `fragmentDepth` | always: `SV_Depth` |
| `separateStencilMasks` | `D3D12_DEPTH_STENCIL_DESC2`'s mask pair per face, where `OPTIONS14.IndependentFrontAndBackStencilRefMaskSupported`; refused otherwise |
| `rayQuery` (reserved) | inline `RayQuery`, raytracing tier 1.1; the full DXR pipeline with shader tables has no name in the HAL yet |
| `meshShaders` (reserved) | amplification and mesh shaders, `OPTIONS7.MeshShaderTier` |
| `bindlessResources` (reserved) | shader model 6.6 `ResourceDescriptorHeap`, resource binding tier 3 |
| `immediateData` (reserved) | root constants |
| `variableRateShading` (reserved) | variable rate shading tiers 1 and 2, `OPTIONS6` |
| `depthResolve` (reserved) | `ResolveSubresourceRegion` with a minimum, maximum or sample-zero mode |
| `asyncCompute` (reserved) | a compute queue, ordered by fences |
| `shaderInt64` (reserved) | shader model 6.0 `OPTIONS1.Int64ShaderOps`, 64-bit atomics from shader model 6.6 |
| `conservativeRasterization` (reserved) | `OPTIONS.ConservativeRasterizationTier` |
| `depthBounds` (reserved) | `OMSetDepthBounds`, `OPTIONS2.DepthBoundsTestSupported` |
| `presenterColorSpaces` (reserved) | a presenter's swap chain with `SetColorSpace1` (scRGB, HDR10) |
| `workGraphs` (reserved) | work graphs, `OPTIONS21.WorkGraphsTier`, a state object and `DispatchGraph` |
| `samplerFeedback` (reserved) | `OPTIONS7.SamplerFeedbackTier`, `WriteSamplerFeedback` into a MinMip or MipRegionUsed map |
| `floatReadback` (reserved) | always: `CopyTextureRegion` of a float texture into a readback heap, rows at 256-byte pitch |
| `depthReadback` (reserved) | always: `CopyTextureRegion` of the depth plane of a typeless depth resource into a readback heap |
| `bindingSets` (reserved) | always: a descriptor table per material in a shader-visible heap, set with `SetGraphicsRootDescriptorTable` |

## Coverage and growth

What the HAL covers at 1.0, measured against the capability areas of
explicit graphics APIs, and how each missing piece would arrive. "Minor"
means a 1.x minor can add it without breaking an outside backend, through
the mechanism named; "shape" means it would need a change to an existing
declaration.

| Area | Have at 1.0 | Can be added in a minor | Needs a shape change |
|---|---|---|---|
| Texture shapes | 1D, 2D, 2D arrays, 3D, cubes, cube arrays (`TextureDimension`, each gated by its feature) | a new shape: a `TextureDimension` constant and a feature; texture views: a member with a default returning a `TextureHandle` | none |
| Multisampling | sample counts, resolve targets, `StoreAction.multisampleResolve`, `resolveTexture` in a transfer pass, alpha to coverage | depth and stencil resolve (`depthResolve` is reserved): a `DepthTarget` field with a default | none |
| Transient and tile memory | `StorageMode.deviceTransient`, load and store actions per attachment | subpasses and input attachments: descriptor fields and a feature | none |
| Sparse, aliased and heap memory | none; allocation is the backend's | new members with refusing defaults, a `TextureUsage` bit and a feature | none |
| Formats | eight-bit, half and full float, integer, packed, BC1, BC3, BC5, BC7, ETC2, ASTC 4x4 and 8x8 (LDR and HDR), depth and stencil; `textureFormatSupport` per format | 16-bit normalised and small integer formats, BC4, BC6H, EAC and other ASTC block sizes: `TextureFormat` constants with new indices; half and packed vertex formats: `VertexFormat` constants, each with a `DeviceFeature` naming it (or its family) that `PipelineDescriptor.checkFeatures` asks, since a 1.0 backend cannot be assumed to read one; 8-bit indices: an `IndexType` constant | none |
| Samplers | filters, address modes, anisotropy (clamped), comparison, level clamps, a border colour per axis (`clampToBorder`) | a level-of-detail bias, a min or max reduction, a mirrored clamp: `SamplerDescriptor` fields with defaults, `SamplerAddressMode` constants, features; a sampler bound apart from its texture: an encoder member with a default and a `StageBindings` field | none |
| Pipeline state | a stage pair and a vertex layout per pipeline; raster, depth, stencil and blend state set on the pass; `PassState`, with a field for every setter, for a backend that builds state objects | a sample mask, a provoking vertex: setters with defaults and `PassState` fields | none: the colour write mask, depth bias, depth clamp and alpha to coverage joined `PassState` before the freeze |
| Pipeline compilation | `createPipelineFrom` and `createComputePipelineFrom` with their descriptors, the async twins, `pipelineRefusals` | a pipeline cache to save and load, a warm-up hint of the pass state: `PipelineDescriptor` fields with defaults, and members with defaults where the cache is the device's | none |
| Specialisation and constants | uniform blocks by member name, uniform bytes (`uniformBytes`), a buffer range bound as a block (`bindUniformBuffer`, `uniformBuffers`, on WebGPU, WebGL2 and Impeller) | specialisation constants: a `PipelineDescriptor` field whose default body refuses a non-empty set by a feature; dynamic offsets: a `bindUniformBuffer` override; immediate data (`immediateData` is reserved) with `maxImmediateDataSize` already in `DeviceLimits` | none |
| Binding model | by name per stage (`bindTexture`, `bindUniformBlock`, `bindStorageBuffer`, `bindStorageTexture`), reflected in `StageBindings` and `UniformMemberLayout` | bindless resources (`bindlessResources` is reserved) and binding kinds: `StageBindings` fields and encoder members with defaults | none |
| Render passes | load and store actions, several colour targets, a depth-stencil target, read-only depth, rendering into a face, level or layer, multiview by `viewMask` with a fallback, render bundles; a viewport in doubles with a depth range (`PassViewport`); a clear colour of float, unsigned or signed integers (`ClearColor`) | variable rate shading (reserved), depth bounds (reserved) | none: the viewport and the clear colour took their shapes before the freeze |
| Compute | dispatch, indirect dispatch, storage buffers and textures, workgroup limits, `subgroups`, `shaderF16`, three placements | a second queue (`asyncCompute` is reserved) as a `ComputePlacement` | none |
| Draws | indexed, non-indexed, instanced, base vertex and instance, indexed indirect, multi-draw, multi-draw indirect with a count buffer; every topology, strips and points behind their features with restart always on, 32-bit indices behind `indexUint32` | non-indexed indirect draws, mesh and task stages (`meshShaders` is reserved): `ShaderStageKind` values, a mesh pipeline's own descriptor and creating member, and encoder members with defaults; triangle fans: a `PrimitiveType` constant and its feature | none: strips, points and 32-bit indices became features before the freeze |
| Ray tracing | none | `rayQuery` is reserved; acceleration structures as a new handle type, a `StageBindings` field and members with defaults | none |
| Synchronisation | ordering by submission; the backend tracks hazards and defers destruction; timeline fences for sharing | a second queue: a new pass-opening member with a default (`beginComputePass` cannot gain a parameter); fences without export, a CPU wait on a fence: a feature and members with defaults | none |
| Queries | occlusion, timestamp, pipeline statistics (five counters, a fixed stride); whole-frame timings on the `gpuTimings` stream | timestamps inside a pass, results resolved into a buffer, binary occlusion and conditional drawing: members with defaults and `QueryType` constants; more statistics as a new `QueryType`, since the five are frozen | none |
| Readback and staging | `readback`, `readbackLevel` (a level or a layer, since 1.0.0-rc.3), `readBuffer`, `mapBuffer`, transfer copies, synchronous readback for tests | float and depth texels through `readbackLevel`: a backend lists `floatReadback` or `depthReadback` once their stability moves, since `readbackFormats` decides for every backend at once | none |
| Sharing and interop | `NativeHandle` export and import of textures, buffers and fences, `SharedTexture` and `SharedBuffer` with a host-memory fallback | `NativeHandleKind` constants | none |
| Debugging | debug groups, markers, labels, `RecordingDevice` and replayable traces | a GPU capture trigger: a member with a default | none |
| Device loss and late errors | `lost`, `isLost`, recoverable and restored losses, `DeviceLossReason.byName`; `errors` for what an API refuses after the call | `DeviceLossReason` and `DeviceErrorKind` constants | none: where a late refusal goes was decided before the freeze |
| Capabilities | `DeviceFeatures`, `DeviceLimits`, `TextureFormatSupport`, reserved features; `DeviceRequest` for what a device must have to be opened | features, limit fields with defaults (a safe default, see the stability promise), `DeviceRequest` fields with defaults | none: the opener takes a `DeviceRequest`, so a request can grow |
| Shader code and reflection | GLSL source compiled per backend into bundle sections, SPIR-V and text through `compileStage`, reflection in the bundle and in `flutter3d_shaders` | a stage kind, a section, a payload version | none |

**Six shapes were settled before the freeze**, each because doing it later
would have broken a backend written against 1.0: strips, points and 32-bit
indices as features; the opener's one `DeviceRequest`; the `errors` stream
and a `beginFrame` that never throws; the immutable `ClearColor`; the
blend constant in two features; and the viewport in doubles with a depth
range. They are `1.0.0-rc.1`, labelled in the CHANGELOG, with their
migrations.

Some absences are design rather than gaps: the HAL has no swapchain or
present (presenters live in `DeviceRegistry`), no explicit barriers or layout
transitions (the backend tracks hazards and orders by submission), no mip
generation on the device (`MipChain.build` makes the chain once, above the
seam, so every backend samples the same bytes), and uniforms are bound as
named members rather than as offsets into buffers the caller manages.

One rule of Dart decides much of the third column: an override must accept
every parameter of the member it overrides, so a member an outside backend
overrides can never gain a parameter within a major. Growth therefore comes
as new members with default bodies, new fields on the descriptor classes
those members take, and new constants of open classes, which is why the
descriptors (`TextureDescriptor`, `BufferDescriptor`, `SamplerDescriptor`,
`RenderPassDescriptor`, `PipelineDescriptor`, `ComputePipelineDescriptor`)
carry the shape.

## Writing a fifth backend

1. **Start from the template.**
   `dart run flutter3d_build:flutter3d create plugin --kind backend --name flutter3d_vulkan`
   writes the null backend under your name. Run its tests: every check but
   the shader tier passes on the first day.
2. **Implement the bodiless members against your API**: textures, geometry,
   `readback`, `beginRenderPass`. Keep `features` empty while you do, and
   refuse what you have not built with `refuse(feature)`. Run `coreChecks`.
3. **Report each feature as you implement it**, overriding the member whose
   default refused it. The honesty check fails on a feature reported and not
   done, and on one done and not reported. Run everything but the shader
   tier.
4. **Queue destruction until the GPU is done** (`onFrameComplete` at the
   latest) and report a loss on `lost`, including your own `dispose`. An API
   that refuses after the call returns reports on `errors`, never from
   `beginFrame`; one with error scopes of its own overrides
   `pushErrorScope` and `popErrorScope` with them. A backend that batches
   submissions flushes in `endFrame`.
5. **Compile the engine's stages** with `compileStage` (or your own
   toolchain), answer them from `shaders`, bind by `stageBindings` and
   `uniformBlocks`, and stop refusing pipelines in `draw`. Report a pipeline
   your API will not build on `pipelineRefusals`. Add `shaderChecks`.
6. **Write a `MaterialCompiler`** with your `backendId` and a section of
   your own, and register it beside the backend.
7. **A presenter**, if the backend shows frames in a widget, added with
   `registry.addPresenter<YourDevice>(…)`. It may be handed a wrapper of
   your device (a `ValidatingDevice`, a recorder), so it reads
   `device.presented` where it needs your class.
8. **A golden set of your own** through `renderFrame(device:)` and
   `testReplay(device:)`.

### A minimal compiling skeleton

Every member without a body, and nothing else. It compiles against the
published libraries (`flutter3d_hardware`, `flutter3d_foundation` for
`Registration`, and `flutter3d_conformance` for the test) and refuses
everything it does not do by the feature that would make it possible.

```dart
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

final class VulkanDevice extends GraphicsDevice {
  VulkanDevice._();

  /// Asynchronous, at the surface's size; the registration below hands it
  /// the size of the `DeviceRequest` a `BackendOpener` takes.
  static Future<VulkanDevice> open({
    required int width,
    required int height,
  }) async => VulkanDevice._();

  // `<package>.<name>`: an undotted id is the engine's.
  static const BackendId id = BackendId('my_vulkan.vulkan');

  @override
  String get backendName => 'Vulkan';

  @override
  BackendId get backendId => id;

  // What the device is.

  @override
  final DeviceFeatures features = DeviceFeatures(const <DeviceFeature>[]);

  @override
  final DeviceLimits limits = const DeviceLimits();

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      format == TextureFormat.r8g8b8a8UNormInt
      ? const TextureFormatSupport(sampled: true, renderable: true)
      : TextureFormatSupport.none;

  @override
  TextureFormat get defaultColorFormat => TextureFormat.r8g8b8a8UNormInt;

  @override
  TextureFormat get defaultDepthStencilFormat => TextureFormat.d32Float;

  @override
  TextureFormat get hdrColorFormat => TextureFormat.r16g16b16a16Float;

  @override
  FramebufferOrigin get framebufferOrigin => FramebufferOrigin.topLeft;

  @override
  DepthRange get depthRange => DepthRange.zeroToOne;

  @override
  int get preferredSampleCount => 1;

  // Shaders.

  @override
  ShaderLibrary get shaders => throw UnimplementedError();

  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) async =>
      throw ShaderBundleException(
        name: ShaderBundle.decode(bytes).name,
        reason: 'this backend has no section reader yet',
      );

  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) => wrapPipeline(
    owner: this,
    backend: Object(),
    name: '${vertex.name}+${fragment.name}',
  );

  // Textures.

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    descriptor.checkFeatures(features, backend: backendName);
    return wrapTexture(
      owner: this,
      backend: Object(),
      width: descriptor.width,
      height: descriptor.height,
      format: descriptor.format,
      dimension: descriptor.dimension,
      depthOrArrayLayers: descriptor.depthOrArrayLayers,
      mipLevelCount: descriptor.mipLevelCount,
      sampleCount: descriptor.sampleCount,
      usage: descriptor.usage,
      storageMode: descriptor.storageMode,
    );
  }

  @override
  void releaseTexture(TextureHandle texture) {}

  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) => createTexture(
    TextureDescriptor(width: width, height: height, format: format),
  );

  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  }) => throw refuse(DeviceFeature.cubeTextures);

  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) => throw refuse(DeviceFeature.cubeTextures);

  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) async {}

  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) async {
    final rect = readbackRegionOf(texture, region);
    return ByteData(rect.width * rect.height * 4);
  }

  // Geometry.

  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) =>
      wrapGeometry(
        backend: Object(),
        offsetInBytes: 0,
        lengthInBytes: bytes.lengthInBytes,
        release: releaseGeometry,
      );

  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) {}

  @override
  void releaseGeometry(GeometryBuffer geometry) {}

  // Frames.

  @override
  void beginFrame() {}

  @override
  void onFrameComplete(void Function() whenDone) => whenDone();

  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) {
    descriptor
      ..checkAttachmentLimit(limits.maxColorAttachments, backend: backendName)
      ..checkFeatures(features, backend: backendName);
    return VulkanPass(this);
  }

  @override
  void dispose() {}
}

final class VulkanPass extends PassEncoder with CommandEncoder {
  VulkanPass(this.device);

  final VulkanDevice device;

  @override
  void setViewport(PassViewport viewport) =>
      viewport.checkFeatures(device.features, backend: device.backendName);

  @override
  void setScissor(ScreenRect rect) {}

  @override
  void setPrimitiveType(PrimitiveType type) =>
      type.checkFeatures(device.features, backend: device.backendName);

  @override
  void setPolygonMode(PolygonMode mode) {
    if (mode != PolygonMode.fill) {
      device.features.require(
        DeviceFeature.wireframe,
        backend: device.backendName,
      );
    }
  }

  @override
  void setCullMode(CullMode mode) {}

  @override
  void setWindingOrder(WindingOrder order) {}

  @override
  void setDepthWrite({required bool enabled}) {}

  @override
  void setDepthCompare(CompareFunction compare) {}

  @override
  void setStencil(StencilState front, {StencilState? back}) => device.features
      .require(DeviceFeature.stencil, backend: device.backendName);

  @override
  void setStencilReference(int value) => device.features.require(
    DeviceFeature.stencil,
    backend: device.backendName,
  );

  @override
  void setBlend(BlendState? state, {int attachment = 0}) =>
      state?.checkFeatures(device.features, backend: device.backendName);

  @override
  void bindPipeline(PipelineHandle pipeline) =>
      debugCheckLive(pipeline, 'bindPipeline');

  @override
  void bindVertexBuffer(
    GeometryBuffer buffer,
    int vertexCount, {
    int slot = 0,
  }) => debugCheckLive(buffer, 'bindVertexBuffer');

  @override
  void bindVertexData(ByteData bytes, int vertexCount, {int slot = 0}) {}

  @override
  void bindIndexBuffer(GeometryBuffer buffer, IndexType type, int indexCount) {
    debugCheckLive(buffer, 'bindIndexBuffer');
    type.checkFeatures(device.features, backend: device.backendName);
  }

  @override
  void bindIndexData(ByteData bytes, IndexType type, int indexCount) =>
      type.checkFeatures(device.features, backend: device.backendName);

  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) => shader.mayBindBlock(blockName);

  @override
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  }) {
    debugCheckLive(texture, 'bindTexture');
    sampler?.checkFeatures(device.features, backend: device.backendName);
    return shader.mayBindSampler(slot);
  }

  @override
  void clearBindings() {}

  @override
  void draw({int instanceCount = 1, int firstIndex = 0, int? indexCount}) {}

  @override
  void submit() {}
}

/// What an application calls to add the backend to an engine.
Registration registerVulkanBackend(DeviceRegistry<Object> registry) =>
    registry.addBackend(
      VulkanDevice.id,
      (DeviceRequest request) =>
          VulkanDevice.open(width: request.width, height: request.height),
    );
```

The conformance test beside it is the snippet in [Conformance](#conformance).
This skeleton compiles and is not yet conforming: its `readback` answers
zeros, so `coreChecks` tells you what to build first. Everything the base
class gives (compute, buffers, transfers, queries, sharing, loss, labels)
refuses or does nothing until you override it, which is the honest answer of
a device that has not built it yet.
