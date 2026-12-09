## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.
- **The device publishes `DeviceCaches`**: the programs it linked and
  keeps, multiview variants included, so `Renderer.memoryReport` lists
  them under `caches`.


## 1.0.0-rc.3

- **An out-of-focus highlight is grained as on Impeller.** The depth of
  field's spiral was turned over against its Bayer turn on this backend's
  bottom-up rows; `dof-hexagon` lands 0.000% from Impeller, from 2.893%.
- **The engine table carries `EyeDome` and `Point`**, regenerated from
  the bundle.
- **`DeviceFeature.fragmentDepth` is listed**: GLSL ES 3.00 writes
  `gl_FragDepth` in core.
- **The device opens over the project's `webgl` bundle alone.** It loads
  `flutter3d.webgl.f3dshaders` first and the bundle of every section only
  where that file is missing, so a page no longer fetches Impeller's and
  WebGPU's shaders to read its own.
- **The polyline stages' `depth_bias` and the NaN guard in the bloom and
  the depth of field** are in the generated table.
- **`VolumetricFog`'s fog volumes** are in the generated table.
- **`ObjectIdDepth`** is in the generated table.
- **`PolylinePatterned`** and **`PbrLayeredFull`** are in the generated table.
- **A multiview pass places each view through its transform.** A pass
  with `RenderPassDescriptor.viewTransforms` links its programs through
  `withViewTransforms`: the vertex stage's `main` renamed and called from
  one that multiplies `gl_Position` by the matrix of
  `f3d_view_transforms` that `gl_ViewID_OVR` picks, set from the pass when
  the program is bound, so the engine's own stages draw a stereo pair in
  one pass.
- **`EnvironmentOcclusion`** is in the generated table.
- **The engine's stages cut by `RenderSettings.clipping`.** The
  generated table carries `lib/clip.glsl` in every stage that reads a
  surface, the depth pre-draw and the id stage.
- **The id stage numbers a batch's copies**, regenerated from
  `object_id.frag`, so a pick in the browser names the instance.
- **The polyline stage takes a width, metres and points**: the
  translated `PolylineVertex`, regenerated.
- **A `<video>` element's frames copy into a texture.** The device is
  `PlatformTextures<JSObject>` and takes the kinds it lists in
  `platformImageKinds` (`HTMLVideoElement`), asking the object itself:
  every DOM image erases to `JSObject`, so a canvas or an `ImageBitmap`
  passes the type test and is refused with a `DeviceResourceException`
  rather than failing with a `TypeError`. `textureFromPlatformImage` makes
  an RGBA8 texture of the element's frame and `overwriteFromPlatformImage`
  copies each later frame into it with `texSubImage2D`, inside the
  context, where its `PlatformImageCopy` puts it (a level, a corner,
  premultiplied or straight alpha); a texture a pass drew takes the frame
  turned over, so the picture is the same way up as on WebGPU. The target
  must be a 2D RGBA8 texture that can be copied and drawn into, as WebGPU
  requires.
- **`VideoPlanes`** is in the generated GLSL. The device has no
  `textureWrites`, so `VideoTexture` converts YUV frames on the host here.
- **A canvas per placement.** `WebGlFramePresenter` copies the frame onto
  a canvas of its own, so one device and one context show in any number
  of widgets, and the picture is kept out of Flutter's focus traversal.
- **A frame for a browser's XR session.** The device's extension
  `WebGlXrCanvas` (`webgl.xrCanvas`) blits a frame onto the device's
  canvas and hands the canvas back from `canvasShowing(frame)`, upright,
  for `WebXrSession` in `flutter3d_app` to upload into its own
  XR-compatible context. An extension, so it answers through a
  `ValidatingDevice` or any other wrapper.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the canvas takes the frame's size.** It
kept the size the device was opened at, so a large window showed a
1280×720 frame stretched by CSS. Every float colour format reads back,
an integer target clears to every bit of its value, multiview runs
through `OVR_multiview2`, and GPU timings come per labelled pass, as a
stream. A backend is named by a `BackendId`, which `dart fix` carries.

- **A uniform buffer binds as a block.** A buffer made for uniforms is a
  UBO already, and `bindUniformBuffer` puts its range on the block's
  binding point with `bindBufferRange`, in a pass and in a bundle's
  replay. The device reports `uniformBuffers`, and the conformance check
  for it runs.

- **No multiview is zero views.** `limits.maxMultiviewViews` was 1 on a
  context without `OVR_multiview2`; it is 0 wherever `multiview` is not
  reported, as every other backend says it.

- **The lit stages leave the debug views out.** The table is regenerated
  with the thirteen debug twins, and the stages every frame draws define no
  `F3D_DEBUG_VIEWS`, so the browser compiles them without the views.

- **The lit stages honour `occlusionAffects`.** The engine's shaders are
  regenerated from the shared GLSL, so an occlusion map darkens the
  lights, the sky or both under every lit model, as on the other
  backends.
- **The canvas takes the frame's size.** `blitToCanvas` resizes the canvas
  to the frame, as WebGPU's does, where it scaled every frame into the size
  the device was opened at. The context is opened with `alpha` and
  `premultipliedAlpha` written out: a frame's alpha shows the page behind
  it, premultiplied, as on the other three presenters.
- **Breaking: GPU timings are a stream.** `WebGlDevice.gpuTimings`
  replaces `onGpuTimings(listener)`: every listener hears each frame's
  timed passes, and the elapsed-time queries run while one listens. The
  registration adds the backend as `BackendId.webgl`.
- **Every float colour format reads back.** `r16Float`, `r16g16Float` and
  `r32g32Float` were read as bytes, which a float colour buffer refuses,
  and came back as zeros; which formats are read as floats now follows
  their transfer type rather than a list.
- **The packed float format reads back.** A readback of an
  `r11g11b10UFloat` texture asked `readPixels` for bytes, which a float
  colour buffer refuses, and came back as zeros; it is read as floats and
  converted like the other float targets.
- **`copyTextureToTexture` copies between an sRGB texture and its linear
  twin**, as the contract allows, through a scratch pixel buffer:
  `readPixels` into it and `texSubImage` out of it, neither of which
  converts the encoding. It was refused.
- **A level clamp picks the level on a texture with a chain.** A sampler
  whose mip filter is `nearest` bound a chained texture with GL's plain
  filter, which reads the base level whatever `lodMinClamp` says; it is
  `*_MIPMAP_NEAREST` there now, the level nearest the footprint. A texture
  with one level is bound as before.
- **`separateStencilMasks` is not listed.** WebGL refuses every draw whose
  front and back faces differ in their stencil masks, so a pass that set
  two mask pairs drew nothing and said nothing; `setStencil` now refuses
  the pair by name, as on WebGPU.
- **Breaking: `WebGlSectionCompiler.backend` is a `BackendId`**, as the device's
  `backendId` is, holding the same text; a read compiles and compares as
  it did, a `BackendId` being a `String`.
- **Breaking: a backend is named by a `BackendId`.** `WebGlDevice.backendId`
  answers a `BackendId`, an extension type over the same string, so a read
  compiles and compares as before; a backend of your own overrides it with
  `const BackendId('name')`.
- `engine_shaders.dart` regenerated: the light shafts' and the volumetric
  fog's cascade under an orthographic camera, and the height fog on
  particles and splats.
- **GPU timings per labelled pass.** `onGpuTimings` reports what each
  labelled pass spent, from `EXT_disjoint_timer_query_webgl2`'s elapsed
  time queries around it, read a frame or two later once answered and
  dropped when the timer was disjoint; `gpuTimestamps` is listed where the
  extension is granted, whether or not it counts timestamps.
- **Multiview through `OVR_multiview2`.** Where the context offers it, a
  pass with a `viewMask` draws every view at once into consecutive layers
  of single-sampled 2D array attachments, each program it binds linked
  again with its vertex stage declaring the view count
  (`WebGlShaderLibrary.multiviewProgram`, `withViewCount`); `multiview` is
  listed and `maxMultiviewViews` is the context's `MAX_VIEWS_OVR`. A mask
  that is not consecutive, or an attachment of another shape, is refused
  from `beginRenderPass`.
- **A second `dispose` does nothing**, as on every backend, where it threw
  a `StateError`.
- **Strips, points and 32-bit indices are listed**, with the alpha pair of
  the blend constant (`blendConstantAlpha`): all WebGL2 core, and named as
  features of the HAL before the freeze. The topology and the index width
  are asked of the device on the way in.
- **The viewport sets the depth range.** `setViewport` takes a
  `PassViewport` and passes its depth range to `gl.depthRange`, reset at
  every pass; a rectangle off whole pixels is refused, since GL would
  truncate it.
- **An integer target clears to every bit of its value.** A
  `ClearColor.uint` or `.sint` clears through `clearBufferuiv` or
  `clearBufferiv`, where the clear was a float32 `clearBufferfv`.
- **Its own dispose is a loss.** `dispose` reports
  `DeviceLossReason.destroyed` on `lost` before the stream closes.
- **Every refusal is typed.** What this backend cannot honour (a format with
  no layout, a copy between kinds it keeps apart, a value a later version
  names) is a `DeviceResourceException` (`webglRefusal`), where it was an
  `UnsupportedError`. The opener takes the HAL's `DeviceRequest`.

## 1.0.0-rc.1

- **An axis clamped to the border is refused by `samplerBorderColor`**;
  a border colour no axis uses is not refused.
- **A 1D texture and a depth-bias clamp are refused by their features**,
  `texture1D` and `depthBiasClamp`, where they were refused with an
  `UnsupportedError`.
- **Breaking: `WebGlFramePresenter` is a `final class`.**
- **A device opened without sources draws with the project's own stages.**
  `WebGlDevice.open` reads the `webgl` section of the bundle
  `flutter3d_build`'s hook writes (`EngineBundleStamp.projectAsset`), through
  the new `loadAsset` or the application's assets, and loads the compiled
  table only where there is none. The table is a deferred part of a web
  build, so a project with its bundle no longer downloads the whole
  engine's GLSL; a bundle that is there and cannot be read is a
  `ShaderBundleException` naming the asset.
- **`createPipelineAsync` links on the driver's threads where the browser
  offers `KHR_parallel_shader_compile`.** The program is linked and its
  status read only once `COMPLETION_STATUS_KHR` says, without waiting, that
  the driver is done; a `createPipeline` of the same pair meanwhile finishes
  that program instead of linking a second, and a pair the linker refuses
  is reported to `pipelineRefusals` as `createPipeline` reports it.
  `WebGlDevice.supportsParallelShaderCompile` says whether the context
  has it.
- **`releasePipeline` deletes the program.** A pipeline's `dispose` gives
  its GL program back once no other handle shares it (two layouts over one
  pair, or one pair asked for twice, are one program), and the next
  `createPipeline` of the pair links it again. It did nothing, and a
  program lived as long as the device.
- **The vertices of a skipped draw are skipped with it.** After a pipeline
  the linker refused, `bindVertexBuffer` and `bindVertexData` threw "bind a
  pipeline before binding vertices", failing the frame the refusal was
  meant to save; they now return, as the draw and the uniform binds do.
- **A storage buffer is refused by the feature its shape asks for**:
  `compute` for the copy usages of `BufferUsage.standardStorage`,
  `renderStageStorage` for a bare storage usage. Both were
  `renderStageStorage`, and the capability check's compute probe failed.
- **A debug point is one pixel.** The debug-line stage writes
  `gl_PointSize`, which GLSL ES leaves undefined unwritten.
- **Registers its material compiler beside the device.**
  `registerWebGlBackend(compilers:)` adds `WebGlSectionCompiler` to a
  `MaterialCompilerRegistry`: each stage of a material translated to
  GLSL ES 3.00 against the engine's headers, the section `RuntimeShaders`
  wrote on its own before, refused with a sentence without the headers.
- **The engine's table is written only when its stages agree.**
  `tool/generate_shaders.dart` holds every vertex stage to the fragment
  stage its name pairs it with, as a bundle's section writer does.
- **Lists `DeviceFeature.viewportBeyondTarget`**: `glViewport` takes a
  negative corner and a size past the framebuffer's, and the scissor holds
  the draw to it.
- **A pair the browser will not link is a refused pipeline, not a throw.**
  `createPipeline` reports a `PipelineRefusedException` (`link`, with the linker's
  `ShaderCompileException` as its cause) to
  `GraphicsDevice.pipelineRefusals` and hands the handle back; the draws
  with it are skipped, and it is linked again at its next bind until it is
  left refused. A caller that wants the old throw reads
  `pipelineRefusals.refusalOf(handle)`.
- **A uniform block costs no allocation.** `bindUniformBlock` and
  `bindUniformBytes` fill the device's `UniformScratch` for the block's
  size, which `bufferData` copies, where each made a fresh list per draw.
- **A disposed handle is named at the bind**: pipelines, geometry and
  textures pass `debugCheckLive` before they reach GL, in a debug build.
- **Breaking: `WebGlDevice.open` is asynchronous.** Every backend opens in
  one shape since 1.0, `await X.open(width:, height:)`; WebGL2 was the one
  that answered synchronously. The future completes in the same turn, and a
  browser without WebGL2 completes it with the
  `DeviceUnavailableException` it threw. Put `await` in front of the call.
- **Breaking: `WebGlDevice.decodeTexture` throws where it answered null.**
  An image the browser will not decode is a `DeviceResourceException`, as
  `EncodedImageUpload` says since 1.0; the engine's loader catches it and
  decodes on the CPU.
- **Breaking: `WebGlDevice.createStorageBuffer` is gone**, folded into
  `createBuffer` as in `flutter3d_hardware`; it refused every call here, and
  `createBuffer` refuses a storage usage the same way. `readBufferSync` is
  still the device's, mixed in from `backend.dart`.
- **Breaking: `WebGlEncoder.setBlendColor` takes a `LinearColor`**, as
  `PassEncoder.setBlendColor` does since 1.0; the same four channels reach
  `blendColor`.
- **A compile refusal says where.** `compileWebGlShader` fills the
  `ShaderCompileException`'s `stage`, `target` (`webgl`) and
  `diagnostics`, read from the driver's log with the source line of each
  error, so a tool can point at it; a link refusal carries the `target`.

- **Breaking: a shader that will not compile or link is a
  `ShaderCompileException`.** `compileWebGlShader` and the program link
  throw one naming the stage (or `vertex with fragment`), the backend and
  the driver's log, where they threw a `StateError`, so
  `on Flutter3dException` catches it.
- **The engine's shaders carry the new hashed-alpha noise**, anchored on
  the world and free of `sin`.

- **Breaking: `WebGlSectionSources`, `decodeWebGlSection` and
  `encodeWebGlSection` are not re-exported.** They are
  `package:flutter3d_shaders/translate.dart`'s, where a build hook writes the
  section.

- **Breaking: `engineShaders` is `webGlEngineShaders`.** `flutter3d_webgpu`
  had the same name for its own table, so an application that opens WebGPU
  and falls back to WebGL could not import both libraries.
- **Debug groups and labels, as far as WebGL2 can.** It has no
  `KHR_debug`, so no browser tool sees either. The encoder keeps the open
  groups and the last marker, and a refused pass call or an unbound-slot
  report says which group was open; a target that cannot be drawn into is
  named by its labels. A `RecordingDevice` over the device writes both into
  its trace.
- **`ShaderHandle.dispose` deletes the stage's shader object**, after the
  library forgets the handle; a program already linked from it keeps it
  alive until the program goes, as GL does.
- **Breaking: one way to open the backend.** `openWebGl` is gone:
  `WebGlDevice.open` takes the engine's shaders by default, returns a
  `WebGlDevice` rather than a nullable one, and throws a
  `DeviceUnavailableException` in a browser without WebGL2.
  `registerWebGlBackend` adds it to an engine's registry.
- **Breaking: the device follows the HAL** — `readPixels` is `readback`,
  `createTextureWithDescriptor` is `createTexture`, the creators throw where
  they answered null, and `readBufferSync` comes from
  `SynchronousBufferReadback`.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `RenderTargetSpec` is `RenderTargetDescriptor`, `VertexLayoutSpec`
  is `VertexLayoutDescriptor`. Every settings class is `final` with a
  `const` constructor and a `copyWith` over every field; a nullable field
  is reset with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: `WebGlDevice.create` is `open`, and
  `createTextureFromEncodedImage` is `decodeTexture`**: a device is opened
  only through `open`, and bytes are decoded.
- **Breaking: WebGL is not in the API.** The handle types (`WebGl*`), the
  capability gates (`webglGate*`, `webglRefuse*`), the encoders and the
  shader library are not exported, and `WebGlDevice`'s `package:web` members
  moved off its API. `registerWebGlBackend(registry)` replaces
  `ensureWebGlBackendRegistered()`.
- **A lost context is reported.** `WebGlDevice.lost` reports
  `webglcontextlost` and `webglcontextrestored`, recoverable.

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

- **`EXT_clip_control` turns clip depth to `[0, 1]` where it is offered —
  `A2.8`.** The device then reports `DepthRange.zeroToOne`, allocates
  `DEPTH32F_STENCIL8` and reports `DeviceFeature.reversedDepth`, so a
  reversed projection keeps its precision in a browser too; the
  multisample probe tries the depth format the device will use.

- **`WebGlDevice.open(highpMaterials: true)` is the material stages'
  precision switched back — `A1.1`.** It rewrites `mediump` to `highp` in
  every stage before it is compiled, which draws what every earlier release
  drew on a phone.
- The engine's sources are regenerated: the opaque variants, the depth
  pre-draw, the shadow map's storage mode and the sky's depth.

- **`engine_shaders.dart` stays public, and says why**: `WebGlDevice.open`
  takes the sources it compiles, and a page that makes its own device hands it
  `webGlEngineShaders`.

**Capabilities are one answer, `features`, decided once from what the
context granted.** The `supportsX` getters now read it through
`DeviceCapabilityForwarders`, and `limits` carries this context's own
`getParameter` numbers: texture sizes and layers, uniform blocks and their
alignment, vertex attributes, a vertex stride of 255 (WebGL's cap), and zero
for compute, storage and 1D textures. One legacy answer moved:
`supportsFloat32Filtering` now also needs `EXT_color_buffer_float`, since it
always meant "filter *and* render into"; the extension was already asked for,
and is now recorded.

**Texture arrays, 3D textures and writes into any level and layer.**
`createTextureWithDescriptor` makes 2D, 2D-array, 3D and cube textures with
`texStorage2D`/`texStorage3D`; `writeTexture` fills any region in the
texture's own format, compressed included; a pass attaches an array layer or
3D slice with `framebufferTextureLayer`, a depth mip level, read-only depth
and stencil, and a depth-only format on the depth-only point. Rows are the
picture's from the top everywhere, as `overwriteTexture` already had them.
Cube arrays, 1D textures and storage textures are refused: WebGL2 has none.

**Buffers, copies and readback.** `createBuffer` for vertex, index, uniform
and copy usages (one buffer cannot be both index data and anything else here,
and says so), `writeBuffer`, `readBuffer` behind a fence, `readBufferSync`
through `getBufferSubData`, `mapBuffer` as a copy written back on unmap, and a
transfer pass with `copyBufferSubData`, zero-filling clears,
`copyTexSubImage*` and depth blits, pixel pack and unpack buffers, and
`resolveTexture` by blit.

**The pass state WebGL2 has.** `polygonOffset` depth bias (a clamp is refused
by name: there is no `polygonOffsetClamp`), colour write masks (per
attachment with `OES_draw_buffers_indexed`), depth clamp with
`EXT_depth_clamp`, min and max blending, dual-source factors with
`WEBGL_blend_func_extended`, comparison samplers and level-of-detail clamps,
`drawArrays` draws, `drawIndexed` with a base vertex or instance where
`WEBGL_draw_instanced_base_vertex_base_instance` is granted, `multiDraw`
through `WEBGL_multi_draw` (a loop without it), laid-out uniform bytes, and
render bundles recorded and replayed. Shaders may now declare array, 3D,
integer and shadow samplers; they used to be refused at link.

**Occlusion and timestamp queries.** `ANY_SAMPLES_PASSED` answers zero or one;
timestamps come from `EXT_disjoint_timer_query_webgl2` where it counts them,
and a disjoint read throws rather than handing back meaningless numbers.
Pipeline statistics, indirect draws, storage bound to a render stage, border
colours and compute are refused with `UnsupportedCapabilityException`, each with the
reason WebGL2 cannot have it. A refused call leaves the pass able to submit;
`setPolygonMode(line)` is now one of those refusals.

- `createStorageBuffer` takes `bindableAsIndices`, and refuses it as it
  refuses every storage buffer: no compute here, so splats sort on the CPU.

- The shader table regenerated for `OutlineMask` and `HighContrast`, and
  `high-contrast` in the browser reference set, agreeing with Impeller to the
  pixel.
- The shader table regenerated for the caustic stages.
- The shader table regenerated for the painted, unclamped transmittance.
- The shader table regenerated for `ShadowTransmittance` and the coloured
  sun shadow (`ShadowSettings.translucentCasters`).

- **Alpha to coverage**: `SAMPLE_ALPHA_TO_COVERAGE`, off at every pass's
  start; `supportsAlphaToCoverage` is true where the context multisamples.

- **The generated tables carry the orthographic camera's paths**, and
  `orthographic-metal` is in the browser reference set.

- **The generated tables carry the debug views**, and `debug-view-split`
  is in the browser reference set.

- **`LensFlare` translated, and the composite's distortion**;
  `lens-flare` and `lens-distortion` are in the browser reference set.

- **SMAA 1x's three stages translated**, from the same sources as every
  other stage; `smaa-teapot` is in the browser reference set.

**The generated tables carry the decal stage** of `flutter3d_shaders`.

**The generated tables carry `PlanarReflection` and
`RenderTextureEncode`**, and the `planar-mirror` and `render-texture`
goldens are in this set.

**The generated tables carry `SkyPhysical`, `SkyPhysicalVertex` and the
height fog in `ApplyFog`.**

**The GLSL ES translator and the section codec moved to
`flutter3d_shaders`**, so a build hook with no Flutter SDK can use them.
`encodeWebGlSection`, `decodeWebGlSection` and `WebGlSectionSources` are
still exported from this package's barrel under the same names.

- **Images are decoded by the browser, with mips built by the GPU.**
  `WebGlDevice` is an `EncodedImageUpload`: `createImageBitmap` decodes (and
  scales to the cap while decoding), `texSubImage2D` uploads the bitmap, and
  `generateMipmap` builds the chain. Before this a web texture was decoded in
  Dart and its chain halved level by level on the CPU.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.2+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.2

**The generated tables carry the PCSS receiver-plane bias** of
`flutter3d_shaders` 0.8.2.

It asks for `^0.8.2` of `flutter3d_shaders`, `flutter3d_cpu` and
`flutter3d_core`.

## 0.8.1

**The generated tables carry the contact shadow resolve stage**, which
`flutter3d_core` 0.8.1 draws on a frame with contact shadows and no temporal
resolve, and the sun's normal offset held to a texel of its cascade. Twelve
golden scenes move a shadow edge by about a pixel; the budgets against
Impeller are unchanged.

It asks for `^0.8.1` of `flutter3d_core`, `flutter3d_shaders`,
`flutter3d_cpu` and `flutter3d_conformance`.

## 0.8.0

**Each uniform block and sampler owns its binding point or texture unit for
the life of the program.** They were numbered per draw while the program
kept the old numbers, so a slot a draw did not bind read whatever another
slot now held: a morph block reading `FragInfo`, or a cube and a 2D texture on
one unit and the draw dropped. A declared slot left unbound now gets a zeroed
block or an empty texture on its own number and is named in
`debugDrainErrors`.

**Binds are asked of the stage.** `bindUniformBlock` and `bindTexture` answer
false for a block or sampler the given stage's source does not declare, even
when the other stage does, as Impeller and WebGPU do.

**`bindPipeline` forgets every binding every time**, the same program
included, and a draw turns off its per-instance arrays: an instanced batch's
buffer no longer steps per vertex into the next draw on the same pipeline.
`GeometryBuffer`'s offset is honoured for vertices and indices.

**The shader table is rebuilt against `flutter3d_shaders` 0.8.0 and holds 78
stages, up from 49.** `flutter3d_core` 0.8.0 draws with the new ones: the
velocity and temporal stages (`CameraVelocity`, `Velocity` and its three
vertex stages, `TemporalResolve`, `TemporalAccumulate`, `Easu`,
`VelocityTileMax`, `VelocityNeighborMax`, `MotionBlur`, `Reactive`,
`ReactiveSprite`), `PbrLayered`, `Impostor` and `ImpostorVertex`,
`VolumetricFog` and its upsample, `EvsmFilter`, `ShadowCopy`,
`WboitResolve`, `SceneColourCopy`, `DepthPyramid`, `IrradianceConvolve`,
`LocalExposure` and its blur, `ParticleSixWay`, `SplatHashed` and
`FieldDecay`. Upgrade this package with `flutter3d_core`; a 0.7 table has
none of them. Every stage stays within WebGL2's 16 samplers and 12 uniform
blocks, which a test now holds.

**Screen patterns are no longer upside down.** The Bayer dither, the film
grain, the march jitter and the point-shadow kernel rotation read
`gl_FragCoord` rows from the top of the target on every backend now. WebGL2
counts rows from the bottom, so here each of them came out flipped.

**`supportsFloat32Filtering` answers whether `OES_texture_float_linear` was
granted**, which the EVSM shadow filter asks before it runs; without it that
filter falls back to the fixed kernel.

**`supportsIndependentBlend` is true where the context offers
`OES_draw_buffers_indexed`**, and `setBlend` with a non-zero attachment index
goes through it to that draw buffer alone. Attachment zero stays on the plain
blend functions, which set every draw buffer, so a pass that sets only
attachment zero is the pass it was. Without the extension weighted blended
transparency draws its list once per target.

**A pass loads or clears depth as the descriptor says**, so a later pass can
test against depth an earlier one stored.

**`deviceTransient` attachments are invalidated when the pass ends**, after
the MSAA resolve blits that read them, through `invalidateFramebuffer`. A
tiling GPU then need not write depth or multisampled colour back to memory.

**Compute, GPU timestamps and extended-range output are not offered.**
`supportsCompute` and `supportsGpuTimestamps` are false, `hdrOutputFormats`
is empty, and the compute creators throw `UnsupportedError`.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

**The generated shader table is rebuilt against `flutter3d_shaders` 0.7.4**,
which `flutter3d_core` 0.7.4 binds: `BloomInfo.tint` and `ShaftInfo.sun` are
uniforms only these stages declare. Nothing else in this package changed.

## 0.7.1

**Every texture format uploads with its own type and size.** Everything but
the two float RGBA formats went up as RGBA bytes, so an `r32Sfloat` texture
sampled as zeros and an `r8` upload was refused; 2D and cube uploads use one
transfer table now. `readPixels` of a float target returns its values, an
overwrite of a rendered target is no longer upside down, the MSAA resolve
covers the whole target instead of the last scissor, integer vertex attributes
go through the integer pointer, and a released buffer leaves the target map.

The shader table is regenerated from `flutter3d_shaders` 0.7.1.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** `WebGlDevice.present` is gone with `GraphicsDevice.present`
itself (mcp-01n). Its blit half is now the public `blitToCanvas`, and its
canvas is now the public `canvas` field; the CSS-styling half moved to a new
`WebGlFramePresenter` widget.

**`ensureWebGlBackendRegistered`, new.** This backend registers itself as the
web fallback opener and as `WebGlDevice`'s presenter with
`flutter3d_hardware`'s device registry, rather than waiting for
`flutter3d_app` to know it exists. Floors to `flutter3d_hardware` `^0.7.0`
and `flutter3d_conformance` `^0.7.0`.

**`overwriteGeometry` and `overwriteTexture`.** Geometry is `bufferSubData`
and a texture region is `texSubImage2D`, and both complete in the same turn. A
WebGL buffer is bound to one target for life, so the device now remembers
which target each buffer was made against and an overwrite does not have to be
told. A write through `GeometryBuffer.slice()` is offset by the slice's start.

**`maxColorAttachments` is what the context says.** It is read from
`MAX_DRAW_BUFFERS` once, when the device opens, and a pass that asks for more
throws `UnsupportedError` from `beginRenderPass`.

**The generated shader table is rebuilt against `flutter3d_shaders` 0.7.0.**
`engine_shaders.dart` gains `Fxaa`, `SsaoBlur`, `ContactShadow`, `LightShafts`,
`DepthOfField`, `ViewportShade`, `ShadowDepthMasked`, `ShadowDistanceMasked`,
`Splat` and `PolylineVertex`, and the regenerated `Composite`, `BloomUpsample`,
shadow and surface stages. No Dart in the device changed for them.

**The archive carries a skill**, `skills/flutter3d-webgl-browser-backend/`,
about opening the device, the generated shader map, browser tests and the
bugs that only show up in a browser. `dart run skills@ get` installs it for a
coding agent.

## 0.6.0

* **The generated shader table is rebuilt against `flutter3d_shaders` 0.6.0.**
  Six samples that stood under a branch now name mip level zero rather than
  deriving it, which is that package's entry to read; here it is a regenerated
  `engine_shaders.dart`. No stage was added, removed or renamed, and the
  pictures are the same — a derivative that could only ever select level zero is
  now asked for level zero.
* **`tool/pack_shaders.dart` takes a `--webgpu` section.** A bundle can now
  carry the WGSL a fourth backend reads, copied in as bytes without being
  understood, the way the Impeller section already is: what is inside it belongs
  to `flutter3d_webgpu`, which writes it, and a container that understood one
  backend's document would be a container with a reason to change every time
  that document did. The flag is optional in two senses — a bundle without it is
  refused only by the backend whose section is missing, and the program that
  makes the section needs `glslangValidator` and `naga`, which a machine
  building a bundle need not have.
* **The browser golden stand takes the backend as an argument.** The scene, the
  direction and now the backend arrive as query parameters, so one dart2js run
  serves both browser backends the way it already served every scene. That is
  what keeps a full pass at minutes.
* **`cube-shadow-crowded` and `cube-shadow-many` are recorded again.** The demo
  they are drawn from used to hand out point-shadow atlas rows on frames drawn
  before its model landed; both scenes now show the rows the ranking chose. The
  reference images are this package's own test data — nothing a consumer draws
  changed.
* Nothing in the WebGL2 device, its encoder or its capability answers changed.

## 0.5.2

* **`pack_shaders.dart` takes `--webgpu FILE`**, a WGSL section written by
  `flutter3d_webgpu/tool/pack_wgsl_section.dart` and copied into the bundle
  unread, the way impellerc's output already was. The one section this packer
  still *makes* is its own, which is what its header always said; the third
  arrives made, because everything it is made of belongs to a package this one
  does not depend on. The flag is optional and a bundle without it is what the
  other three backends have always read — the format version does not move, and
  a section a backend has no name for is a section it never looks at.
* **RGBA32F storage was filled through `RGBA`/`UNSIGNED_BYTE`.** That is an
  `INVALID_OPERATION` no API reports and a texture that samples as zeros, so a
  model whose morph deltas travel as floats drew its base shape with no error
  anywhere. The transfer type now comes from the format, and the size check
  measures a texel rather than assuming four bytes.
* `gl_InstanceIndex` is rewritten to `gl_InstanceID` on the way out, beside the
  vertex one. The two builtins differ in general — Vulkan's counts from the
  draw's `firstInstance` and GL's from zero — and not here: nothing in this
  engine issues a draw that starts part way into an instance buffer.
* A golden for the morphed cube, recorded in a browser like the rest: 0.139%
  from Impeller, which is a silhouette and what is left once a vertex stage has
  agreed about where every vertex went.

## 0.5.1

* **The occlusion agrees with Impeller to 0.253% and the reflections to
  zero**, from 0.522% and 0.001%. The surface buffer's alpha no longer holds a
  window depth, which is a number a half float cannot hold usefully past twenty
  metres and which both GPU backends were rounding into bands; see
  `flutter3d_shaders` 0.5.1. `engine_shaders.dart` is regenerated with the new
  block members.
* This backend's check that a bound uniform member exists is what caught the
  block going out of step, in the browser, on the run that introduced it.

## 0.5.0

* **A `WebGlProgram`'s attributes, blocks and samplers are unmodifiable.** They
  describe a program that has been linked; nothing should be adding to them
  afterwards.
* The engine parity reference catches up with a fixture that grew two torches.

## 0.4.3

* **Anisotropic filtering, where the context has the extension.**
  `EXT_texture_filter_anisotropic` is asked for at `create()` like every
  other extension, and `maxAnisotropy` is its ceiling — one without it.
  Every bind sets `TEXTURE_MAX_ANISOTROPY_EXT` beside the four parameters
  it already set, clamped to that ceiling first, because in GL the value is
  texture state rather than sampler state and a number above the ceiling is
  `INVALID_VALUE`: an error in the queue and a bind that did not land.
  `anisotropic-floor` gets a provisional cross-backend budget; its reference
  is recorded at merge.
* **Known, and not fixed here: the minification filter never names the mip
  chain.** `minMagFilterToGl` maps `minFilter` alone, so a trilinear sampler
  binds as `LINEAR` rather than `LINEAR_MIPMAP_LINEAR` — the levels are
  uploaded and `TEXTURE_MAX_LEVEL` is set, and none of them is sampled.
  The anisotropic taps above are therefore taken from the base level, not
  across the chain as `SamplerOptions` describes, and the far half of
  `anisotropic-floor` aliases here where Impeller's blurs and then sharpens.
  The fix is a `TEXTURE_MIN_FILTER` derived from the pair (`minFilter`,
  `mipFilter`) and the texture's level count; it moves every textured
  web golden at once and is its own change.
* **A bundle loaded from bytes, compiled by the browser on first use.**
  `WebGlDevice.loadShaders` reads the bundle's `webgl` section — GLSL ES
  sources by name, as JSON, the document `webgl_bundle_section.dart` writes
  and reads — and `WebGlLoadedShaderLibrary.refresh` recompiles every stage
  already handed out from the new text before swapping any of them, so a
  stage that no longer compiles refuses the whole refresh by name and the
  picture stays. The compiled object is swapped *behind* the handle, which is
  how GL keeps the identity promise flutter_gpu keeps by mutating in place.
* **The program cache keys on the handles, not the names.** Two libraries
  answering one name — a loaded `Pbr` layered over the engine's — used to
  share whichever program linked first; identity is what a pipeline depends
  on, so identity is the key, and a refresh evicts through `forgetPrograms`.
* **A refresh retires the old programs; it does not delete them.** The
  renderer's pipeline cache holds a `PipelineHandle` over the program linked
  from the old code until `Renderer.relinkShaders` runs, and nothing says the
  two happen in one turn: an application refreshing from a file watcher's
  callback draws a frame in between, and that frame used to bind a deleted
  program — `INVALID_VALUE`, and every material on the loaded look gone for
  a frame where flutter_gpu kept drawing the old code. The program is now
  kept until the next refresh or `dispose`, which is what the HAL promises;
  the pixel test reads the frame in between and expects the old colour.
* `tool/pack_shaders.dart` writes a `.f3dshaders` bundle from a manifest and
  impellerc's output, translating the GLSL for this backend the way
  `generate_shaders.dart` does; `tool/source_package.dart` is the package
  resolver both now share. `golden_web.sh` wants the example's own bundle
  built first, since the example's pubspec declares it. The packer reads the
  container through `flutter3d_hardware/shader_bundle.dart`, the Flutter-free
  entry point, and says so on stderr when it stamps the SDK token from a
  `dart` that is not a Flutter SDK's beside an impeller section — the one
  way the header goes wrong silently, and said only then, because a warning
  that fires on every correct run too is read on none of them. An
  `--include` root with a trailing slash is normalised like the package
  root, rather than losing the first character of every key under it.
* **A refresh is held to the header's stage list as well as the section.**
  A bundle whose header dropped a stage in use while its `webgl` section
  still carried the source was accepted; the conformance suite now asks, and
  the refusal names the stage as it did for a source that went missing.
* A pixel test draws a wall through a loaded look, refreshes the bundle and
  reads the new colour back through the same handle.
* **`readback`, through a pixel-pack buffer behind a fence.** `readPixels`
  with a buffer bound to `PIXEL_PACK_BUFFER` is a command in the stream like
  any draw — it reads the texture as the commands before it left it — and
  returns at once where the client-memory form stalls until the GPU has
  drained everything ahead of it. A `fenceSync` says when the copy is done,
  polled on a timer rather than blocked on, since the whole engine runs on the
  thread `clientWaitSync` would block. The region's own y is measured from the
  bottom for a rendered texture, the way the rows already were, and the rows
  inside it are turned over the same way; the conformance check that holds a
  region of a drawn picture to its rows from the top is what found both edges.
* `Luminance` and `ObjectId`, generated with the rest from `flutter3d_shaders`;
  `auto-exposure` joins the golden set, its web reference recorded at merge.
  `ObjectId` samples the material's texture against its cutoff, so a pick
  through a masked material's hole answers with what is behind it.
* A readback of anything but an eight-bit RGBA texture is refused before it
  reaches `readPixels`, by the rule every backend shares. Asked for a
  half-float target, this backend's `readPixels(RGBA, UNSIGNED_BYTE)` was an
  `INVALID_OPERATION` that left the pack buffer at zeros and the future
  completing successfully with a black picture.
* **The stencil test, as context state kept honest.** Enabled whenever the
  attachment carries a stencil and reset to the disabled configuration at
  every pass, so nothing carries over; the reference re-issued with the
  compare, because GL keeps the two on one `stencilFunc`; a stencil clear
  through a write mask of every bit, for the reason the depth clear sets
  `depthMask` first. The reference is narrowed to eight bits before it reaches
  `stencilFunc`, which would otherwise clamp it and make this the one backend
  where a wider value means something else. `stencil-xray` joins the golden set
  with a provisional budget, recorded at merge.
* `Xray` is generated with the rest from `flutter3d_shaders`, and linked
  against all three mesh vertex stages in the parity grid. It is the entry
  point that makes this backend's `setBlend` limitation moot: the index it
  ignores would otherwise have been the only way to keep a silhouette out of
  the surface buffer here.
* **A pass renders into a cube face and a mip level.** A cube attachment goes
  through `framebufferTexture2D` with the face's own target and the level, a
  pass starts with a viewport the size of that level, and a multisample
  resolve lands on the same face and level; `createCubeRenderTarget` is one
  `texStorage2D` on the cube target, so every face of every level is
  attachable and the texture is complete for a mipmap filter with nothing
  uploaded. `supportsRenderToMip` is true. The resolve blits the *level's*
  extent on both sides rather than the base texture's, which nothing in the
  engine needs yet — every pass that names a level is single-sampled — and
  which is where to look when one does.
* **A sampler asking for `MipFilter.linear` gets a mipmap minification
  filter.** GL keeps the mip filter on the minification filter, and a plain
  `LINEAR` reads the base level whatever level `textureLod` names — so a
  prefiltered environment was a mirror at every roughness here. The nearest
  mip filter stays the plain filter, so every picture drawn from single-level
  textures stays where it is; the ones whose textures carry a chain now
  minify through it, which is the filtering the asset asked for and this
  backend was quietly not giving. `particles-textured` is that case in the
  golden set — its sprite is a checkerboard with a hand-built chain and
  `SamplerOptions.trilinearRepeat` under it — so that reference is to be
  re-recorded and its cross-backend budget re-measured in the same pass that
  records `probe-car`. `ProbePrefilter` is generated with the rest;
  `probe-car` joins the golden set, recorded at merge.
* **`setBlendColor` is `glBlendColor`**, and a pass now starts with the
  constant back at transparent black — context state that would otherwise
  carry into the next pass, the same reason the stencil's setters are reset.
  `supportsBlendColor` answers true.

## 0.4.2

* The lightmapped vertex stage, generated with the rest from
  `flutter3d_shaders`; `lightmapped-room` joins the golden set.
* **Compressed textures, from the extensions the context actually has.**
  `CompressedTextureSupport` asks for the six extensions once at `create()`
  (ETC2 is WebGL2 core and still has to be asked for), a compressed upload
  goes through `compressedTexSubImage2D` with block-rounded sizes, and
  `supportsTextureFormat` answers from the same table the upload reads, so
  a format it says yes to is one it takes. Verified in a real Chrome: ETC2
  uploads and samples, a chain uploads block by block, a short buffer is
  refused before any GL call, and every LDR format either loads clean or
  throws naming the missing extension.

## 0.4.1

* **Phones render.** The MSAA sample count is now proven at `create()` rather
  than assumed: desktop GL happily multisamples a half-float renderbuffer and
  mobile GLES very often refuses, and the refusal was not an answer at create
  time but a `GL_INVALID_OPERATION` out of `renderbufferStorageMultisample` on
  every frame — a white screen on every phone. Proven by a real one-pixel
  allocation checked with `getError`, not by asking: the Android emulator's GL
  translator advertises the capability and then errors on the allocation
  anyway. Where the driver refuses, the renderer takes its ordinary
  single-sample path and the picture arrives, aliased and alive.

## 0.4.0

* **Shaders and programs are deleted at last.** The library gained `dispose`
  — every cached stage and every linked program — wired into the device's own,
  and counted by `debugTrackedResourceCount`; a failed compile or link deletes
  its object before throwing instead of leaking one per retry.
* Disposing the device loses the GL context and removes the canvas from the
  DOM (the platform-view registry still pins the element; it has no
  unregister). The encoder cleans up its framebuffer and every transient and
  uniform buffer on any failure path, and a second `submit` is a `StateError`
  rather than resolve blits against a deleted framebuffer. `_blitToCanvas` no
  longer leaks a framebuffer per frame when the frame is unreadable.

## 0.3.0

* Regenerated against the current sources, including the environment sampling
  and the composite look.

## 0.2.0

* The GLSL is generated from `flutter3d_shaders` and CI fails on the diff,
  after a stale table turned out to be drawing last month's sky in the browser
  while nothing could see it.
* A pass sets its viewport and scissor to the attachment it draws into rather
  than to the size of the canvas.

## 0.1.0

* A WebGL2 backend: the second implementation of `flutter3d_hardware`, and the
  one that says whether the HAL is a seam or a description of Impeller.
