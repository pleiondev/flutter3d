## 1.0.0-rc.5

- **The OpenGL ES section is GLSL ES 3.00.** Built at 1.00, 83 of the 144
  stages asked for `GL_EXT_shader_texture_lod`, which Mesa does not have:
  on Linux the lit surfaces, the composite and most post stages were refused
  and drew nothing. A device with OpenGL ES 2 alone now compiles no stage. A
  bundle compiled by an earlier version does not link against these; build it
  again.

## 1.0.0-rc.4

- **visionOS, as an iPad app: Best effort.** The bundle this package builds
  holds the iOS Metal variant, which is the one an iOS app loads on Apple
  Vision Pro in its iPad compatibility mode, so nothing is compiled for
  visionOS of its own and `impellerc` has no such target to ask for. Checked
  in the visionOS 27.0 simulator on 2026-12-09: the dungeon demo, built for
  the iOS simulator, installs and draws through Impeller. tvOS stays No:
  Flutter builds no tvOS app, and the iOS one does not install there
  (`SUPPORT.md`).

- **Compute on Impeller, on Flutter beta, behind a flag.** With
  `hooks: user_defines: flutter3d_impeller: impellerCompute: true` and a
  Flutter whose flutter_gpu has the compute pass (flutter/flutter#193805,
  beta from 3.51.0-0.1.pre), the hook compiles the engine's compute stages
  into the bundle (`ComputeKernel.toGlsl`, then `impellerc`), and the
  device lists `DeviceFeature.compute` on Metal and Vulkan:
  `ComputeEncoder` over flutter_gpu's `ComputePass`, storage buffers,
  uniform blocks and sampled textures, the compute limits from the context,
  and `readBuffer` off the GPU through a copy into a texture once a pass has
  bound the buffer. The HAL is unchanged, and the package still compiles on
  3.50: the pass is reached by name. On stable nothing is listed, and every
  compute call throws `UnsupportedCapabilityException` saying what is
  missing: the pass, a device that computes (OpenGL ES has none), or the
  stages (the define not set). A value of the define that is not a bool
  fails the build. A bundle of kernels loaded at run time is still refused
  here, with words that say why; a frame places that step on the sidecar
  or the CPU. `upstreamFeatures` no longer lists compute where the device
  drives it.

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.
- **The 16-texture limit on OpenGL ES is gone with the 3.50 floor.**
  Flutter 3.50 checks the combined limit the driver reports
  (flutter/flutter#189332), so `createPipeline` no longer counts the two
  stages' textures against sixteen; `TextureType.texture2DArray` maps onto
  flutter_gpu's, and the texture-array probe asks the device alone.
- **The device publishes `DeviceCaches`**: the sampler options it built
  per description, the transient buffers of the frames in flight, and the
  readback staging textures kept idle with their bytes, so
  `Renderer.memoryReport` lists them under `caches`.


## 1.0.0-rc.3

- **On OpenGL ES a pipeline past sixteen textures is refused, not
  drawn.** Flutter 3.47's GLES backend checks the vertex and fragment
  stages' texture units together against the per-stage limit, and a draw
  over sixteen aborted its whole render pass (flutter/flutter#189332,
  fixed in 3.50). `createPipeline` counts what the two engine stages keep
  and leaves such a pair refused in `pipelineRefusals`, so only its own
  draws are skipped.
- **This package's Flutter floor is 3.47.0**, where every other package
  keeps 3.44.0: the one exception SUPPORT.md's "Flutter GPU" section
  allows. The backend calls flutter_gpu API that exists only from 3.47
  (`drawIndexed`'s instance count, `ShaderLibrary.fromBytes`,
  `Texture.fromImage`, `maxSamplerAnisotropy`, `copyBufferToTexture`,
  `VertexLayout`), so the 3.44 it declared never compiled it. pub now says
  so at resolution instead of the compiler saying it later. Packages that
  depend on this one resolve only where it does.
- **`DeviceFeature.uniformBuffers`: a buffer binds as a uniform block.**
  flutter_gpu's `bindUniform` takes a view of any `DeviceBuffer`, not only
  of the per-frame HostBuffer, so `bindUniformBuffer` binds a range of a
  buffer made with `BufferUsage.uniform` in place, with no copy: a
  material's or a light's block written once and bound every frame. The
  usage, the range and the offset's alignment to
  `minimumUniformByteAlignment` are checked before flutter_gpu sees them,
  and the conformance draw through a bound buffer now runs here.
- **`upstreamFeatures` finds Flutter 3.50's binding sets too**
  (flutter/flutter#190400), reported as the reserved
  `DeviceFeature.bindingSets`, and the probe notes whether uniform slots
  keep their reflection index (flutter/flutter#189820). Neither is used
  until the floor carries 3.50.
- **`TextureFormat.unknown` answers none on every path**, where the
  Metal and Vulkan paths left it to the allocation probe.
- **The backend finds a newer flutter_gpu at run time, with the floor
  unchanged.** flutter_gpu's compute pass (flutter/flutter#193805) and 2D
  texture arrays (flutter/flutter#190036) have merged upstream and are not
  on the supported Flutter stable. `GpuRenderBackend.upstreamFeatures`
  reports, as `DeviceFeature.compute` and `DeviceFeature.textureArrays`,
  which of them the running SDK has, asked by the context getter and the
  enum value each one added; `features` still lists neither, since the
  backend is built for one Flutter floor. A compute call or a 2D array
  texture is refused with words that cite the merged change and say it
  lights up when the supported stable carries it, where the compute
  refusal cited a closed issue.
- **`DeviceFeature.fragmentDepth` on Metal and Vulkan, not on OpenGL ES.**
  The OpenGL ES path compiles every stage as GLSL ES 1.00, which cannot
  write `gl_FragDepth`, so the renderer draws every shadow caster into a
  redrawn tile there instead of copying the static ones in. The path is
  told as `primitiveStrips` tells it, by render-to-mip being false.
- **An app with a shader selection no longer ships the full bundle too.**
  The full bundle is a package asset, so every app carried it, beside the
  project's own bundle of the stages it needs that the loader reads first.
  The asset now runs through a transformer in the app's build
  (`flutter3d_impeller:shipped_bundle`): an app that bundles
  `flutter3d_generated/shaders/` with an Impeller section gets it empty,
  and the loader reads an empty file as absent; any other app gets it
  whole. The example's release IPA goes from 16,710,410 to 12,591,822
  bytes, and its arm64 APK from 35,356,016 to 31,226,352.
- **The instanced grass stage reads the instance index on OpenGL ES.**
  `engineIndexUse` lists `GrassVertexInstanced` as reading both the vertex
  and the instance index, as the other instanced stages are, so the GLES
  backend feeds it the index its blades are placed by.
- **Every stage compiles on OpenGL ES.** 56 of the 140 stages were not
  GLSL ES 1.00 as the bundle compiles them for that backend (integer
  `clamp`, `%` and bit operations, array constructors, `gl_FragDepth`), so
  the driver refused them. They now are, and
  `test/gles_language_test.dart` runs every stage through glslang's ES 100
  check, so glslang is needed to run this package's tests. ES 1.00 has no
  `gl_FragDepth`, so that path does not list `DeviceFeature.fragmentDepth`
  (above).
- **A picture read back on OpenGL ES is the picture drawn.** On
  flutter_gpu's GLES path, readback and the float conversion read through a
  picture the raster thread renders, not through
  `asImage().toByteData()`, which converted on the IO context with no fence
  after the raster context's writes, so offscreen targets came back black.
- **OpenGL ES answers none for the formats it cannot hold.**
  `r8g8UNormInt`, `d32FloatS8UInt`, `unknown` and the two eight-bit sRGB
  formats answer `TextureFormatSupport.none` on the GLES path, and
  `createTexture` / `createTextureFromPixels` refuse such a format with
  `DeviceResourceException` before allocating it; a video texture converts
  its frames on the host there.
- **A format answers what the device will allocate.** On Vulkan, the first
  question about a format allocates each use it claims once;
  `d24UnormS8Uint` answers none where the driver has only
  `D32_SFLOAT_S8_UINT`. Metal is not probed, because its validation ends a
  debug build's process at a format the GPU lacks instead of refusing it;
  there `d24UnormS8Uint`, which Apple silicon and iOS do not have, answers
  none.
- **Strips are not promised on OpenGL ES.** `primitiveStrips` is absent on
  the GLES path, where Impeller never enables primitive restart.
- **Blending off leaves the factors of a plain write behind.**
  `setBlend(null)` also resets the equation to one/zero, which SwiftShader
  needs to draw anything after a draw that kept the destination.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a stale shader bundle is refused and says
how to cure it.** `1.0.0-rc.1+1` of the same day already carried the
bundle compiled from the current sources. Since then a bundle from
another Flutter engine revision is refused as well as one from another
Dart, the refusal names `dart run flutter3d_build:init`, and
`stampedEngineBundle` writes a bundle without the hook. A widget drawn
into a texture is wrapped with no copy. GPU timings are a stream and a
backend is a `BackendId`; `dart fix` carries both.

- **The OpenGL ES path promises what OpenGL ES has.** flutter_gpu
  publishes no texture size and no uniform block size, and the limits
  said WebGPU's 8192 texels and 64 KiB everywhere. On the GLES path a
  uniform block is now at most 16384 bytes, OpenGL ES 3.0's guarantee,
  and a texture side at most 4096; Metal and Vulkan keep WebGPU's
  numbers.

- **The bundle carries the debug twins.** Thirteen lit stages and opaque
  variants compiled again with `F3D_DEBUG_VIEWS`, drawn only while a debug
  view is on, so the stages every frame draws hold no debug view; the bundle
  grows from 8.6 MB to 13.0 MB for them.

- **A bundle from another engine revision is refused.** The engine's bundle
  is held to the Flutter engine revision in its stamp as well as to the
  Dart, when the application knows its own (`FlutterVersion.engineRevision`,
  set by `flutter run` and `flutter build`): a Flutter hotfix on the same
  Dart is `ShaderBundleException(stale: true)` where it loaded. A bundle
  without a revision, or a run without one, is checked on the Dart alone.
- **A stale bundle names the command that cures it.** The shipped bundle's
  refusal says to run `dart run flutter3d_build:init`, which writes the
  hook that compiles the bundle for the application's own Flutter.
- **`stampedEngineBundle` is exported**, so a project's own script writes
  `flutter3d_generated/shaders/flutter3d.f3dshaders` from `impellerc`'s
  output without the hook, stamped as the hook stamps it.
- **Breaking: GPU timings are a stream.** `GpuRenderBackend.gpuTimings`
  replaces `onGpuTimings(listener)`: every listener hears each frame's
  labelled passes. The registration adds the backend as
  `BackendId.impeller`.
- **Breaking: `ImpellerSectionCompiler.backend` is a `BackendId`**, as the device's
  `backendId` is, holding the same text; a read compiles and compares as
  it did, a `BackendId` being a `String`.
- **Breaking: a backend is named by a `BackendId`.**
  `GpuRenderBackend.backendId` answers a `BackendId`, an extension type over
  the same string, so a read compiles and compares as before; a backend of
  your own overrides it with `const BackendId('name')`.
- **A widget drawn into a texture is wrapped, not copied.** The device is
  `PlatformTextures<ui.Image>`: `textureFromPlatformImage` wraps an image's
  own GPU texture through flutter_gpu's `Texture.fromImage`, the inverse
  of `frameImage`, and refuses an image with no texture of its own yet with
  a `DeviceResourceException`, after which the caller copies its pixels.
- **Strips, points and 32-bit indices are listed**, as the HAL names them
  before the freeze: every flutter_gpu path draws them.
- **The viewport carries its depth range** to flutter_gpu's
  `Viewport.depthRange`; a rectangle off whole pixels is refused rather
  than truncated.
- **Every refusal is typed.** A value flutter_gpu has no spelling for is a
  `DeviceResourceException` (`impellerRefusal`, and `unmirroredFormat`
  answers one), where it was an `UnsupportedError`. The opener takes the
  HAL's `DeviceRequest`.
- **The shader bundle is the one the sources compile to.** 1.0.0-rc.1 went
  up with a bundle built before 18 of its shaders last changed, so a stage
  could ask for a slot the compiled one does not have. Nothing else differs.

## 1.0.0-rc.1

- **`wireframe` is listed where a line mode draws lines**: on Metal and
  Vulkan, not on Impeller's OpenGL ES path, which has no `glPolygonMode`;
  there `setPolygonMode(PolygonMode.line)` is refused by the feature.
- **`preferredSampleCount` is 1 without `offscreenMultisample`**, where it
  answered 4 on every device.
- **An axis clamped to the border is refused by `samplerBorderColor`.**
- **`texture1D` is listed**: a 1D texture is a 2D one a texel high.
- **`releasePipeline` lets go of the linked pipeline.** flutter_gpu has no
  dispose for a `RenderPipeline`, so a pipeline's `dispose` drops the
  backend's reference to it and to the stages it would be linked from, and
  links nothing again: the handle a renderer still holds in a field no
  longer keeps them. It did nothing.
- **A storage buffer is refused by the feature its shape asks for**:
  `compute` for the copy usages of `BufferUsage.standardStorage`,
  `renderStageStorage` for a bare storage usage. Both were
  `renderStageStorage`, and the capability check's compute probe failed.
- **A debug point is one pixel.** The debug-line stage writes
  `gl_PointSize` under `impellerc`; Metal drew points of an undefined size
  without it, and the primitive-type check failed in two runs of four.
- **The engine's bundle is held to the SDK it runs on.** `open` loads the
  project's bundle, which `flutter3d_build`'s hook compiles for the SDK that
  builds the application, and the one this package ships only when the
  project has none. Both are the engine's container with the Dart in the
  header, and either is refused with `ShaderBundleException(stale: true)`
  when it was compiled on another SDK, naming the asset and what to do. The
  shipped `assets/shaders/flutter3d.shaderbundle` is that container now;
  `impellerc`'s own output, which `tool/build_shaders.sh` writes in a
  checkout, still loads as it is.
- **Linux, and an Android phone without Vulkan, can draw.** On OpenGL ES a
  pipeline over a stage that reads the vertex or instance index is linked
  with a slot for `f3d_vertex_index` or `f3d_instance_index` after its own,
  and a shared buffer of 0, 1, 2 … is bound there before each draw. Metal
  and Vulkan are tried once and never again. `tool/conformance.sh --linux`
  runs the checks through Impeller on a Linux desktop.
- **Breaking: `GpuRenderBackend.open` takes no `extraBundles`.** An
  application's own stages reach the renderer one way on every backend: a
  bundle loaded with `loadShaders` and handed to
  `RendererSteps.addMaterials`. `dart fix` removes the argument.
- **Registers its material compiler beside the device.**
  `registerGpuBackend(compilers:)` adds `ImpellerSectionCompiler` to a
  `MaterialCompilerRegistry`: it names the `impeller` section and compiles
  nothing while a game runs, so `RuntimeShaders` refuses a data plugin's
  material on Impeller by the registry's sentence. Its
  `isSectionWrittenByBuild` is true: `impellerc` writes the section in the
  build, which keeps it when this compiler refuses.
- **A pipeline flutter_gpu will not link skips its draws.** A link refused
  at `createPipeline`, or at the first draw where OpenGL ES links lazily
  (`Failed to append drawIndexed`), is reported to
  `GraphicsDevice.pipelineRefusals` instead of thrown. The draws with it
  are skipped, and it is linked again at its next bind until it is left
  refused. On an Adreno phone that fell back to OpenGL ES, one such pair
  failed every frame.
- **Compute and sharing, refused with the reason.** A bundle of compute
  kernels is refused as one: flutter_gpu has no compute pipelines yet, and a
  frame on Impeller places its compute steps on the wgpu sidecar or the CPU.
  `importTexture` and `exportTexture` refuse `DeviceFeature.sharedTextures`
  saying flutter_gpu cannot wrap or hand out a native texture, so a texture
  the sidecar computed reaches Impeller by `SharedTexture`'s copy through
  host memory.
- **A stage `impellerc` refused says where.** `ShaderBundleBuildException`
  takes a `cause`, and a failed compile's is a `ShaderCompileException`
  read from `impellerc`'s output: `target` `impeller`, the stage when every
  error names one kind, and a `ShaderDiagnostic` per placed error.
- **GPU timings on Impeller, through the Dart timeline.** flutter_gpu has
  no timestamp query, so each labelled pass is timed from its submission to
  the queue's completion callback: a span named `GPU <label>` with its frame
  on the timeline DevTools and Perfetto read, and a `GpuFrameTimings` per
  frame to an `onGpuTimings` listener, which used to be ignored. The span
  includes any wait behind earlier passes, so `gpuTimestamps` stays out of
  the features.
- **A uniform block costs no allocation, and its layout is asked once.**
  The block is filled in place in the device's `UniformScratch`, already
  rounded to the host buffer's granule so no rounded copy is made either; a
  joint palette is one copy rather than a `setFloat32` per float. Each
  stage's slot and member offsets are kept beside it instead of asked of
  flutter_gpu per member per draw, and a block filler is a view of one
  zeroed block.
- **The readback's staging pool is bounded.** At most
  `GpuReadback.idleCapacity` (eight) idle staging textures are kept, across
  every size, the one given back longest ago dropped for the collector;
  before, one stayed for every size ever read back.
- **A disposed handle is named at the bind**: pipelines, geometry and
  textures pass `debugCheckLive` in a debug build. Their memory returns
  through the collector here, so without the check a disposed buffer would
  still draw.
- **Breaking: `GpuRenderBackend.open` takes `width` and `height`**, required,
  as every backend's `open` does since 1.0, so a caller writes one call for
  all four. Impeller still sizes each target as it is drawn and does not
  hold the size; a size that is not one (a side below one pixel) is an
  `ArgumentError`. `registerGpuBackend` passes the registry's size through.
- **Breaking: `GpuRenderBackend.createStorageBuffer` is gone**, folded into
  `createBuffer` as in `flutter3d_hardware`. It refused every call here,
  and `createBuffer` refuses a storage usage the same way.
- **Breaking: `GpuCommandEncoder.setBlendColor` takes a `LinearColor`**,
  as `PassEncoder.setBlendColor` does since 1.0. It is still refused, since
  flutter_gpu has no blend-constant setter.
- **`GpuRenderBackend.dispose` is reported as a device loss.** The first
  call sets `isLost` and sends one `DeviceLossReason.destroyed` on `lost`,
  then closes it; `lost` used to be empty. A context the platform takes
  away is still not reported, since flutter_gpu does not say.

- **Depends on `flutter3d_foundation` instead of the plugin API**, for the
  exceptions its refusals extend.

- **`releaseSampler` drops the cached `SamplerOptions`** for a
  description, and `ShaderHandle.dispose` lets the library forget a stage;
  flutter_gpu keeps the compiled stage, which the next lookup wraps again.
- **Breaking: the device's plumbing is not exported.** `emplace` (with
  flutter_gpu's `BufferView` in its signature), `granule`,
  `noteRejectedSubmission`, `debugReadbackStagingCount` and
  `debugTransientRecreations` were the backend's own and are not part of its
  API. `GpuRenderBackend.open` throws a `DeviceUnavailableException` for a
  bundle it cannot load.
- **Breaking: the device follows the HAL** — `readPixels` is `readback`,
  `createTextureWithDescriptor` is `createTexture`, the creators throw where
  they answered null, and `readBufferSync`, which only ever refused, is gone.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `RenderTargetSpec` is `RenderTargetDescriptor`, `VertexLayoutSpec`
  is `VertexLayoutDescriptor`. Every settings class is `final` with a
  `const` constructor and a `copyWith` over every field; a nullable field
  is reset with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: `GpuRenderBackend.create` is `open`**: a device is opened,
  asynchronously, and `create` is the synchronous verb. `dart fix` carries
  it.
- **Breaking: `flutter_gpu` is not in the API.** The translations
  (`toGpu`, `*FromGpu`), `GpuCommandEncoder`, `GpuFrame`, the shader
  libraries and the transfer encoder are not exported. `GpuRenderBackend`,
  `GpuFrameImage` and `GpuRenderBackend.frameImage` are what an application
  needs. `registerGpuBackend(registry)` replaces
  `ensureGpuBackendRegistered()`. Debug groups, labels and device loss are
  the base class's defaults here (`TODO(impeller)`: flutter_gpu has none).

- **`ShaderBundleBuildException` is exported**, so the type
  `buildShaderBundle` throws is in the snapshot like every other thrown type.
  It extends `ResourceException` from `flutter3d_plugin_api`, and lives in a
  file of its own so the library still reaches no `dart:io`.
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

- **The bundle carries the lit models' opaque variants and the depth
  pre-draw — `A1.2`** — and the sky's depth on its vertices and the shadow
  map's storage mode — `A2.8`. `DeviceFeature.reversedDepth` is reported
  where the context's depth format is `d32FloatS8UInt`, which on Metal it
  is.

- **A bundle compiled on another SDK is refused as stale.** The refusal
  sets `ShaderBundleException.stale`, since rebuilding the bundle with the
  application's SDK cures it.

**The device answers `features`, `limits` and `textureFormatSupport`, and
the `supportsX` getters read them.** Every old answer is what it was: each
came from a flutter_gpu query, and the query now decides a feature instead.
Of the new surface this backend lists what flutter_gpu really offers —
`textureWrites` (any region, level and face, through
`CommandBuffer.copyBufferToTexture`), `buffers`, `nonIndexedDraw`,
`multiDraw`, `uniformBytes` and the compression families flutter_gpu
reports — and refuses the rest with `UnsupportedCapabilityException`, each refusal
carrying a `TODO(impeller)` that names what flutter_gpu lacks. Compute still
waits on flutter/flutter#193805.

**The nineteen new texture formats, the second-source blend factors and
min/max are refused by name**, because flutter_gpu has no value for any of
them. `test/gpu_formats_test.dart` holds the same-name mapping over the
mirrored values and the refusal over the rest.

**A buffer `createBuffer` made reads back.** Nothing on this backend lets the
GPU write a buffer, so the host's copy kept beside each `DeviceBuffer` is
its contents, and `readBuffer` answers from it. Mapping and synchronous
readback stay refused until flutter_gpu can reach a buffer's own memory.

**A read-only depth or stencil attachment keeps what it holds**: loaded and
stored whatever the actions say, with depth writes and the stencil write mask
held off for the pass. A transfer pass resolves a multisampled texture
through an empty render pass.

- `createStorageBuffer` takes `bindableAsIndices`, and refuses it as it
  refuses every storage buffer: no compute here, so splats sort on the CPU.

- **`supportsAlphaToCoverage` is false**: flutter_gpu has no
  alpha-to-coverage and no sample mask. `setAlphaToCoverage` does nothing.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.1+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.1

**The bundle carries the contact shadow resolve stage**, which
`flutter3d_core` 0.8.1 draws on a frame with contact shadows and no temporal
resolve, and the sun's normal offset held to a texel of its cascade. Twelve
golden scenes move a shadow edge by about a pixel.

It asks for `flutter3d_shaders` `^0.8.1`.

## 0.8.0

**`bindTexture` returns false for a slot the stage does not declare**, which
flutter_gpu reports by throwing "Failed to bind texture". It was the one
uncaught throw behind every polyline from 0.7.0 to 0.7.2.

**A uniform member that overruns its block is refused by name**, as the web
backends refuse it. It used to land on the next member's bytes, or throw an
anonymous `RangeError`.

**`tool/stage_bindings.dart` writes `flutter3d_shaders`' `stageBindings`** off
impellerc's Metal reflection, and `stage_bindings_test.dart` holds the
committed table to a fresh compile. `impellercPath()` finds the compiler for
both.

**A block or sampler the compiled stage dropped is refused before it reaches
Metal.** Every engine stage carries that table as `ShaderHandle.kept`, and its
block layouts as `ShaderHandle.layouts`, so `bindUniformBlock` and
`bindTexture` answer false for a slot impellerc optimised away. Binding one
was a native crash, the 0.7.1 crash among them.

**`maxColorAttachments` answers four off the OpenGL ES path**, up from two;
one on it, as before. Four is what Metal and Vulkan both guarantee, and the
renderer's albedo buffer is a third attachment.

**`supportsIndependentBlend` is true.** `setBlend` has always passed its
attachment index to flutter_gpu's `colorAttachmentIndex`; weighted blended
transparency is the first caller that relies on it.

**A pass loads and stores depth as the descriptor says.** The defaults are
flutter_gpu's own clear and discard, so a pass that names neither is the pass
it was.

**Compute, GPU timestamps, float32 filtering and extended-range output are
not offered.** `supportsCompute`, `supportsGpuTimestamps` and
`supportsFloat32Filtering` are false and `hdrOutputFormats` is empty: flutter_gpu
has no compute pipelines or timer queries yet. The compute creators throw
`UnsupportedError`, and the EVSM shadow filter falls back to the fixed kernel.

**The shader bundle is compiled from `flutter3d_shaders` 0.8.0**, 78 stages
where 0.7.4 had 49, which `flutter3d_core` 0.8.0 draws with. Upgrade the two
together.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

**The shader bundle is `flutter3d_shaders` 0.7.4's**, which `flutter3d_core`
0.7.4 binds: `BloomInfo.tint` and `ShaftInfo.sun` are uniforms only these
stages declare, so the two move together. Nothing else in this package
changed. It asks for `flutter3d_shaders` ^0.7.4.

## 0.7.1

**Installed from pub.dev, it builds again.** 0.7.0's build hook looked for
`.dart_tool/package_config.json` above its own root, which for an installed
package is the pub cache, where there is none. Every `flutter test`, `flutter
run` and `flutter build` of a consuming project failed before its first test,
although the archive already carried the compiled bundle. The hook now keeps
the bundle that is there when the GLSL sources cannot be seen, and still
recompiles in a checkout that can see them.

**`build_shader_bundle` writes into this package, wherever it is run from.**
It used `Directory.current` as the package root, so run from a consuming
project it wrote the bundle into that project's `assets/`, where nothing loads
it. It now resolves this package through the package config.

**On Windows the compiler is `impellerc.exe`**, and the hook looks for that
name. It looked for `impellerc`, so the Windows desktop build could not make a
bundle.

**A region overwrite on a BGRA texture keeps red and blue where they were**, and
a half-float radiance cube with mips is no longer refused for a size check
that assumed four bytes a texel.

The compiled bundle in this archive is built from `flutter3d_shaders` 0.7.1.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** `GpuRenderBackend.present` is gone with `GraphicsDevice.present`
itself (mcp-01n). `GpuFrameImage`, the widget it used to return, is unchanged
and now exported from this package's own barrel (`gpu_device.dart` re-exports
`gpu_frame_image.dart`).

**`ensureGpuBackendRegistered`, new.** This backend registers its own opener
and presenter with `flutter3d_hardware`'s device registry, rather than
waiting for `flutter3d_app` to know it exists — calling it once is now the
whole of what an assembly layer owes this package. Floors to
`flutter3d_hardware` `^0.7.0`.

**The shader bundle is built by a hook.** `hook/build.dart` compiles
`flutter3d_shaders`' manifest through `impellerc` into
`assets/shaders/flutter3d.shaderbundle` during `flutter run` and
`flutter build`, so an application draws a frame without anybody having run
`tool/build_shaders.sh` first. It calls `impellerc` from the Flutter SDK's
artifact cache directly and fails with a `BuildError` that says to run
`flutter precache` when the binary is not there. `flutter analyze` runs no
hooks and fails on the missing asset in a fresh checkout, so
`dart run flutter3d_impeller:build_shader_bundle` does the same compile from
a command line. Both go through `buildShaderBundle` in
`lib/src/shader_bundle_build.dart`. `hooks` `^2.0.0` and `flutter3d_shaders`
`^0.7.0` are dependencies now for this, the second so that a consumer's own
`pub get` puts the GLSL where the hook looks for it. The published archive
still carries a prebuilt bundle, and `tool/build_shaders.sh` is unchanged.

**`overwriteGeometry` and `overwriteTexture`.** Geometry goes through
`DeviceBuffer.overwrite`. flutter_gpu's `Texture` has no partial write, only a
whole mip level, so a region here is a readback of the base level, a patch in
memory and an overwrite of the whole level. This is the backend the method is
asynchronous for, and a caller patching small regions every frame pays for the
full level each time.

**`maxColorAttachments` answers 2 where `supportsRenderToMip` is true and 1
where it is not.** That is an inference. flutter_gpu publishes no MRT
capability and no backend name, and the probe that would settle it is the
call that ends the process on the OpenGL ES path. A pass that asks for more
than the answer throws `UnsupportedError` from `beginRenderPass` instead.

**The bundle holds the engine's ten new stages** and the changed `Composite`,
`BloomUpsample`, shadow and surface sources, compiled from `flutter3d_shaders`
0.7.0. No Dart in this package changed for them. One of those sources is a
fix that matters on this backend alone: `shadow_depth.frag` no longer
declares `FogInfo`, a block it never read, which on Vulkan collided with the
vertex stage's first binding and had a Galaxy A55 refuse the pipeline.

**The archive carries two skills** for a coding agent,
`skills/flutter3d-impeller-shader-bundle/` and
`skills/flutter3d-impeller-driver-crash/`, the second about a build that dies
on one device and not the others. `dart run skills@ get` installs them.

## 0.6.0

* **A floor, and no code.** The device, the encoder and the shader build are
  byte for byte 0.5.2's. What moved is the one line that names
  `flutter3d_hardware`, now `^0.6.0`: the bundle format and the section names
  this backend reads live in that package, and a floor is where a resolver is
  told which version of them this one was built against.
* The bundle it refuses and the bundle it accepts are unchanged; a
  `flutter3d.shaderbundle` built for 0.5.2 still loads.

## 0.5.2

* No Dart moved. This package ships `assets/shaders/flutter3d.shaderbundle`,
  built by impellerc from `flutter3d_shaders` GLSL, and 0.5.2 of those shaders
  added `lib/morph.glsl` and the morph block and sampler to four vertex stages
  — so this package's contents changed even though nothing here was edited.
* One thing worth recording for whoever meets it next: **impellerc aborts on
  `texelFetch` in a vertex stage**, with a SIGABRT and no diagnostic. Reading
  texel centres with `texture()` is the way past it, and it is why the shader
  is handed the texel size in a uniform instead of asking `textureSize`.

## 0.5.1

* **The shader bundle is rebuilt, and this release exists for that alone.**
  No API change and no line of Dart moved. This package ships
  `assets/shaders/flutter3d.shaderbundle`, which is `impellerc` output compiled
  from `flutter3d_shaders`' GLSL — so a change to that GLSL is a change to this
  package's contents even when nothing here is edited. `flutter3d_shaders`
  0.5.1 added `forward` to the `FogInfo` block and changed what the surface
  buffer's alpha means; an application on `flutter3d` 0.5.1 with this package at
  0.5.0 would have been binding a uniform member its compiled shaders did not
  declare, and reconstructing screen-space effects from a depth in the wrong
  units.
* **The gap is the interesting part, and it is a second version of a mistake
  this package has already made once.** 0.4.0 shipped *without* the bundle
  because the file is gitignored; 0.5.0 shipped *with* a bundle that no longer
  matched its sources. Both are the same failure — a compiled artefact whose
  freshness nothing checked at publish time — and `tool/structure.dart`'s
  *the compiled shader bundle is not older than its sources* rule only holds it
  inside this repository, where the file exists. What it cannot see is the copy
  already on pub.dev.

## 0.4.5

* **A uniform block missing a member the caller named now throws, and used to
  return.** The block case is unchanged and still answers false — a compiler
  drops a whole block nothing reads, which is ordinary. What changed is the
  member case: the offset came back null, this backend skipped the write, and
  the member's bytes stayed zero. Zero is a plausible value for nearly
  everything that goes through a uniform block, so the picture came out wrong
  with nothing logged, while the same bundle raised a named exception in a
  browser — the web backend has refused this all along. `ARCHITECTURE.md` §7.1
  said the refusal was the rule; only the HAL's own doc comment said otherwise,
  on the grounds that "the unlit model legitimately has no `light_direction`",
  which it has: `FragInfo` is declared once and included whole. Checked on a
  device: all 39 goldens draw and the conformance suite passes 23.
* **Anisotropic filtering, through the sampler it always built.**
  `SamplerOptions.anisotropy` is forwarded as flutter_gpu's `maxAnisotropy`
  and `maxAnisotropy` on the device is `gpuContext.maxSamplerAnisotropy` —
  sixteen on every Metal and Vulkan device this has met. Nothing clamps
  here, because flutter_gpu clamps inside its own bind and says so; the
  sampler cache keys on the field, so eight taps and one are two objects.
  `anisotropic-floor` joins the golden set.
* **A bundle loaded from bytes, and refused when its SDK is not this one.**
  `GpuRenderBackend.loadShaders` reparses `impellerc` output through
  `ShaderLibrary.fromBytes`, and `GpuLoadedShaderLibrary.refresh` through
  `reinitializeFromBytes`, so a handle already handed out wraps the stage that
  now carries the new code. The header's SDK token is held to `runningSdk` —
  the first token of `Platform.version` — before the section is looked at:
  the bundle format is tied to the Flutter version, and a stage compiled for
  another one draws something else rather than failing to parse. A mismatch,
  a missing `impeller` section and bytes flutter_gpu cannot parse are all
  `ShaderBundleRefused` naming the bundle. `impellerSectionOf` is the pure
  half, tested without a device.
* `tool/conformance.sh` also wants the example's own loadable bundle built,
  since the harness is the example and its pubspec now declares the asset.
* **A refresh is held to the header's stage list before flutter_gpu sees a
  byte.** A bundle that no longer names a stage already handed out is
  refused, naming it, rather than reparsed over a live handle — the contract
  `LoadedShaderLibrary.refresh` states. And `GpuLoadedShaderLibrary` keeps
  the SDK token its load was given, so a library loaded against one token is
  never refreshed against another.
* The editor's hot-reload loop — the packed engine bundle loaded over the
  engine's own asset, a stage edited, rebuilt and repacked — was exercised
  on this backend: the reloaded `Pbr` took the edit on the next frame, which
  is what `reinitializeFromBytes` marking every stage dirty buys even when
  the entry points collide with the asset bundle's.
* **`readback`, through a staging texture rather than a buffer.** flutter_gpu
  3.47 has `copyTextureToBuffer` and no way for Dart to read the
  `DeviceBuffer` it fills, so the copy goes texture to texture into a pooled
  staging texture — a command on a command buffer submitted in order, which is
  what makes the answer the frame before — and the bytes come off it through
  `asImage().toByteData()` in `submit`'s completion callback, once the queue
  says the copy ran. Nothing blocks; the pool grows to however many readbacks
  are in flight — one for the exposure meter, which waits for its answer
  before it asks again, and one for each pick asked in the same breath.
  Checked on the GPU by
  the two new conformance checks and by the `auto-exposure` golden, whose
  metered frame reproduced to the pixel.
* **A refused copy gives its staging texture back.** flutter_gpu throws rather
  than returns false when `copyTextureToTexture` or `submit` is refused
  outright, and the staging texture taken for that readback was never
  returned to the pool — GPU memory nothing can free, since flutter_gpu has
  no dispose, with `debugReadbackStagingCount` climbing by one per refusal as
  the only sign. Every path out of `read` now returns it.
* The bundle gains `Luminance` and `ObjectId`; `ObjectId` samples the
  material's texture against its cutoff, so a pick through a masked
  material's hole answers with what is behind it.
* **`GpuImageSurface` was measured, and not taken.** flutter_gpu 3.47's
  presentable surface does the job the renderer's ring of finished frames
  does by hand — keep a texture out of rotation while Flutter still reads
  it. `tool/surface_probe.sh` runs the probe: the same clear-only pass
  through that ring and through a surface, 240 frames each at 1280×800 with
  Flutter drawing every one, and prints what each costs. Same UI-thread cost
  and the same interval between frames, no copy on either path; then the
  surface holding five textures at four megabytes of short-lived allocation
  per frame and forty-seven with none at all, against the ring's two. Only
  those two rates were run, so the count a real frame would pay is a range
  rather than a number. The forty-seven is what shows the mechanism — a
  texture counts as reusable only once the collector has freed the native
  wrappers a frame makes — and the ring's two is the count of the variant
  that makes the surface's own promise, keeping the presented frame back a
  frame longer.
  The script is the only part that lives here; the probe itself is in the
  engine's example beside the entry point that runs it, since it reaches
  flutter_gpu directly and is no part of this backend's API. The numbers and
  the verdict are ARCHITECTURE §15.
* **The stencil passes through.** `setStencil` becomes `setStencilConfig`
  for both faces or one call per face, `setStencilReference` its own, and
  `DepthTarget`'s stencil load, store and clear reach the
  `DepthStencilAttachment`. `supportsStencil` answers from whether the
  context names a depth-stencil format at all. `stencil-xray` joins the
  golden set, and the conformance suite marks a stencil and reads it back
  through this backend.
* **A pass renders into a cube face and a mip level.** `ColorTarget.face`
  becomes the attachment's slice and `ColorTarget.mipLevel` its mip index,
  which flutter_gpu validates against the texture and refuses out loud;
  `createCubeRenderTarget` allocates a device-private cube with render-target
  usage and a chain, and `supportsRenderToMip` repeats
  `doesSupportFramebufferRenderMipmap` — true on Metal and Vulkan, false on
  the OpenGL ES path. The bundle gains `ProbePrefilter`; `probe-car` joins
  the golden set.
* **A blend state naming the blend constant is refused rather than drawn.**
  flutter_gpu's `RenderPass` has no blend-constant setter, so this backend
  answers false to `supportsBlendColor`; `setBlendColor` throws, and so does
  `setBlend` handed a state that reads the constant. It used to hand those
  four factors on and let Impeller multiply by its own transparent black,
  which lost the term with no error anywhere.

## 0.4.4

* The bundle gains `MeshLightmappedVertex` and every lit stage binds a
  lightmap; `lightmapped-room` joins the golden set.
* **Block-compressed textures upload, and the device is asked first.**
  `createTextureFromPixels` stops requesting render-target usage for a
  compressed format, which flutter_gpu refuses before the allocation, and
  `supportsTextureFormat` repeats flutter_gpu's own per-family answer — BC on
  a desktop GPU, ETC2 and ASTC on a mobile one, all three on Apple silicon.
  The conformance suite now draws a BC1 and an ETC2 block through this
  backend and reads the colour back, which had never been done.

## 0.4.3

* The pubspec declares its platforms instead of leaving them to pub.dev's
  detector: every native platform — Android, iOS, macOS, Windows, Linux —
  and deliberately not the web, which is what `flutter3d_webgl` exists for.

## 0.4.2

* **The package actually ships its shaders this time.** 0.4.1 claimed this
  fix and repeated the failure: its `.pubignore` replaced only the package
  directory's gitignore, while `*.shaderbundle` is excluded by the repository
  ROOT's — which still applied from above. The explicit `!*.shaderbundle`
  negation is the whole difference, and this release was checked by reading
  the dry-run's file list before uploading, which is the step 0.4.1 skipped.

## 0.4.1

* **The package ships its shaders.** 0.4.0 declared
  `assets/shaders/flutter3d.shaderbundle` and did not contain it: the bundle
  is generated and gitignored, and pub packages by the gitignore — so every
  hosted consumer failed at build with "No file or variants found for asset".
  A `.pubignore` now decides what the archive carries, and the bundle rides
  along, built fresh at publish. Found the first time anything resolved this
  backend from pub.dev alone.

## 0.4.0

* **`present` owns its image.** It returns `GpuFrameImage`, a widget that
  creates the `ui.Image` in its state, disposes the previous one when the
  frame changes and the last one in `dispose` — which ends the one undisposed
  image per presented frame. `readPixels` disposes its image too.
* **A workaround for flutter_gpu's `HostBuffer`**, whose overflow branch
  appends a block per boundary crossing and never reuses the tail, so a frame
  writing over a megabyte of transients parked a megabyte for ever.
  `BlockCursor` counts crossings and `beginFrame` recreates a slot's buffer at
  32, at the reset point whose own comment is the safety argument; the clause
  names the upstream file and dies with the SDK upgrade.
* Texture creation validates pixel sizes before allocating rather than after.

## 0.3.0

* `tool/conformance.sh` runs the conformance suite against a live GPU and
  returns an exit code. Until it existed, the only thing checking this backend
  was somebody remembering to look at a list.

## 0.2.0

* A host buffer ring sized by the frames in flight, because submission is
  asynchronous and resetting a bump allocator the GPU is still reading flickers
  rather than crashes.
* The build script prints the compiled binding table, so the engine's
  hand-written permutation metadata cannot drift from what the compiler kept.

## 0.1.0

* `flutter3d_hardware` over `flutter_gpu`: the backend a desktop build draws
  through, and the only place in the stack that names a graphics API.
* A shader bundle built from `flutter3d_shaders` by `tool/build_shaders.sh`.

* **Anisotropic filtering, through the sampler it always built.**
  `SamplerOptions.anisotropy` is forwarded as flutter_gpu's `maxAnisotropy`
  and `maxAnisotropy` on the device is `gpuContext.maxSamplerAnisotropy` —
  sixteen on every Metal and Vulkan device this has met. Nothing clamps
  here, because flutter_gpu clamps inside its own bind and says so; the
  sampler cache keys on the field, so eight taps and one are two objects.
  `anisotropic-floor` joins the golden set.
* **A bundle loaded from bytes, and refused when its SDK is not this one.**
  `GpuRenderBackend.loadShaders` reparses `impellerc` output through
  `ShaderLibrary.fromBytes`, and `GpuLoadedShaderLibrary.refresh` through
  `reinitializeFromBytes`, so a handle already handed out wraps the stage that
  now carries the new code. The header's SDK token is held to `runningSdk` —
  the first token of `Platform.version` — before the section is looked at:
  the bundle format is tied to the Flutter version, and a stage compiled for
  another one draws something else rather than failing to parse. A mismatch,
  a missing `impeller` section and bytes flutter_gpu cannot parse are all
  `ShaderBundleRefused` naming the bundle. `impellerSectionOf` is the pure
  half, tested without a device.
* `tool/conformance.sh` also wants the example's own loadable bundle built,
  since the harness is the example and its pubspec now declares the asset.
* **A refresh is held to the header's stage list before flutter_gpu sees a
  byte.** A bundle that no longer names a stage already handed out is
  refused, naming it, rather than reparsed over a live handle — the contract
  `LoadedShaderLibrary.refresh` states. And `GpuLoadedShaderLibrary` keeps
  the SDK token its load was given, so a library loaded against one token is
  never refreshed against another.
* The editor's hot-reload loop — the packed engine bundle loaded over the
  engine's own asset, a stage edited, rebuilt and repacked — was exercised
  on this backend: the reloaded `Pbr` took the edit on the next frame, which
  is what `reinitializeFromBytes` marking every stage dirty buys even when
  the entry points collide with the asset bundle's.
* **`readback`, through a staging texture rather than a buffer.** flutter_gpu
  3.47 has `copyTextureToBuffer` and no way for Dart to read the
  `DeviceBuffer` it fills, so the copy goes texture to texture into a pooled
  staging texture — a command on a command buffer submitted in order, which is
  what makes the answer the frame before — and the bytes come off it through
  `asImage().toByteData()` in `submit`'s completion callback, once the queue
  says the copy ran. Nothing blocks; the pool grows to however many readbacks
  are in flight — one for the exposure meter, which waits for its answer
  before it asks again, and one for each pick asked in the same breath.
  Checked on the GPU by
  the two new conformance checks and by the `auto-exposure` golden, whose
  metered frame reproduced to the pixel.
* **A refused copy gives its staging texture back.** flutter_gpu throws rather
  than returns false when `copyTextureToTexture` or `submit` is refused
  outright, and the staging texture taken for that readback was never
  returned to the pool — GPU memory nothing can free, since flutter_gpu has
  no dispose, with `debugReadbackStagingCount` climbing by one per refusal as
  the only sign. Every path out of `read` now returns it.
* The bundle gains `Luminance` and `ObjectId`; `ObjectId` samples the
  material's texture against its cutoff, so a pick through a masked
  material's hole answers with what is behind it.
* **`GpuImageSurface` was measured, and not taken.** flutter_gpu 3.47's
  presentable surface does the job the renderer's ring of finished frames
  does by hand — keep a texture out of rotation while Flutter still reads
  it. `tool/surface_probe.sh` runs the probe: the same clear-only pass
  through that ring and through a surface, 240 frames each at 1280×800 with
  Flutter drawing every one, and prints what each costs. Same UI-thread cost
  and the same interval between frames, no copy on either path; then the
  surface holding five textures at four megabytes of short-lived allocation
  per frame and forty-seven with none at all, against the ring's two. Only
  those two rates were run, so the count a real frame would pay is a range
  rather than a number. The forty-seven is what shows the mechanism — a
  texture counts as reusable only once the collector has freed the native
  wrappers a frame makes — and the ring's two is the count of the variant
  that makes the surface's own promise, keeping the presented frame back a
  frame longer.
  The script is the only part that lives here; the probe itself is in the
  engine's example beside the entry point that runs it, since it reaches
  flutter_gpu directly and is no part of this backend's API. The numbers and
  the verdict are ARCHITECTURE §15.
* **The stencil passes through.** `setStencil` becomes `setStencilConfig`
  for both faces or one call per face, `setStencilReference` its own, and
  `DepthTarget`'s stencil load, store and clear reach the
  `DepthStencilAttachment`. `supportsStencil` answers from whether the
  context names a depth-stencil format at all. `stencil-xray` joins the
  golden set, and the conformance suite marks a stencil and reads it back
  through this backend.
* **A pass renders into a cube face and a mip level.** `ColorTarget.face`
  becomes the attachment's slice and `ColorTarget.mipLevel` its mip index,
  which flutter_gpu validates against the texture and refuses out loud;
  `createCubeRenderTarget` allocates a device-private cube with render-target
  usage and a chain, and `supportsRenderToMip` repeats
  `doesSupportFramebufferRenderMipmap` — true on Metal and Vulkan, false on
  the OpenGL ES path. The bundle gains `ProbePrefilter`; `probe-car` joins
  the golden set.

## 0.4.4

* The bundle gains `MeshLightmappedVertex` and every lit stage binds a
  lightmap; `lightmapped-room` joins the golden set.
* **Block-compressed textures upload, and the device is asked first.**
  `createTextureFromPixels` stops requesting render-target usage for a
  compressed format, which flutter_gpu refuses before the allocation, and
  `supportsTextureFormat` repeats flutter_gpu's own per-family answer — BC on
  a desktop GPU, ETC2 and ASTC on a mobile one, all three on Apple silicon.
  The conformance suite now draws a BC1 and an ETC2 block through this
  backend and reads the colour back, which had never been done.

## 0.4.3

* The pubspec declares its platforms instead of leaving them to pub.dev's
  detector: every native platform — Android, iOS, macOS, Windows, Linux —
  and deliberately not the web, which is what `flutter3d_webgl` exists for.

## 0.4.2

* **The package actually ships its shaders this time.** 0.4.1 claimed this
  fix and repeated the failure: its `.pubignore` replaced only the package
  directory's gitignore, while `*.shaderbundle` is excluded by the repository
  ROOT's — which still applied from above. The explicit `!*.shaderbundle`
  negation is the whole difference, and this release was checked by reading
  the dry-run's file list before uploading, which is the step 0.4.1 skipped.

## 0.4.1

* **The package ships its shaders.** 0.4.0 declared
  `assets/shaders/flutter3d.shaderbundle` and did not contain it: the bundle
  is generated and gitignored, and pub packages by the gitignore — so every
  hosted consumer failed at build with "No file or variants found for asset".
  A `.pubignore` now decides what the archive carries, and the bundle rides
  along, built fresh at publish. Found the first time anything resolved this
  backend from pub.dev alone.

## 0.4.0

* **`present` owns its image.** It returns `GpuFrameImage`, a widget that
  creates the `ui.Image` in its state, disposes the previous one when the
  frame changes and the last one in `dispose` — which ends the one undisposed
  image per presented frame. `readPixels` disposes its image too.
* **A workaround for flutter_gpu's `HostBuffer`**, whose overflow branch
  appends a block per boundary crossing and never reuses the tail, so a frame
  writing over a megabyte of transients parked a megabyte for ever.
  `BlockCursor` counts crossings and `beginFrame` recreates a slot's buffer at
  32, at the reset point whose own comment is the safety argument; the clause
  names the upstream file and dies with the SDK upgrade.
* Texture creation validates pixel sizes before allocating rather than after.

## 0.3.0

* `tool/conformance.sh` runs the conformance suite against a live GPU and
  returns an exit code. Until it existed, the only thing checking this backend
  was somebody remembering to look at a list.

## 0.2.0

* A host buffer ring sized by the frames in flight, because submission is
  asynchronous and resetting a bump allocator the GPU is still reading flickers
  rather than crashes.
* The build script prints the compiled binding table, so the engine's
  hand-written permutation metadata cannot drift from what the compiler kept.

## 0.1.0

* `flutter3d_hardware` over `flutter_gpu`: the backend a desktop build draws
  through, and the only place in the stack that names a graphics API.
* A shader bundle built from `flutter3d_shaders` by `tool/build_shaders.sh`.
