## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **The drawing device has what wgpu has (1.0.0-rc.4).** Occlusion
  queries (`createQuerySet(QueryType.occlusion)`, `beginOcclusionQuery`),
  render bundles (`createRenderBundleEncoder`, `executeBundles`; a count
  buffer in a bundle is a `StateError`, as on the browser's WebGPU),
  storage buffers and storage textures in render stages
  (`PassEncoder.bindStorageBuffer` and `bindStorageTexture`, from the
  stage's new `WebGpuStage.storage` reflection), `dispatchIndirect`,
  `mapBuffer` and `readBufferSync`, cube-array and 1D textures, a first
  instance in an indirect draw, and a sampler's border colour where the
  adapter has `WGPUNativeFeature_AddressModeClampToBorder`. The
  conformance suite on Metal goes from 109 checks passed and 16 declined to
  118 and 7; what still declines is what wgpu lacks there. The C surface
  is ABI 9 (`f3d_wgpu_render_begin_queried`, `f3d_wgpu_bundle_*`,
  `f3d_wgpu_render_execute_bundles`,
  `f3d_wgpu_pass_dispatch_views_indirect`, an eleventh sampler word).

- **The drawing device shows its frames in a window of its own.**
  `WgpuDrawing.createSurface` makes a `WgpuSurface` over a window's native
  handle (`WgpuWindowHandle`: a `CAMetalLayer`, an Xlib window, a Wayland
  surface or an HWND), configured to the window's size;
  `WgpuSurface.present` samples a frame the device drew onto the surface's
  texture and presents it, so a frame of another size, the one in flight
  during a resize, is stretched rather than refused, and the surface's
  format is the display's whatever the frame's is. A hidden window, a slow
  display or an outdated surface shows nothing that time, and the surface
  configures itself again. Answered through any wrapper as
  `WgpuAdapterExtension.createSurface`; the sidecar and any other device
  refuse with a `DeviceUnavailableException` that says why. The C surface
  is ABI 8 (`f3d_wgpu_surface_*`, `csrc/f3d_wgpu_surface.c`). Only the
  Metal layer has been drawn into so far: `flutter3d_window` on macOS.
- **The drawing device publishes `DeviceCaches`**: its samplers, bind
  groups, and the chunks of the uniform, vertex and index arenas with their
  bytes, so `Renderer.memoryReport` lists them under `caches`.


- **The drawing device draws into a compositor's textures (experimental).**
  `WgpuDrawing.createCompositorTarget` makes a `WgpuCompositorTarget`, for
  a program with no window and no surface, such as an immersive space on
  visionOS: `draw` wraps the Metal textures the compositor hands out that
  frame (`WgpuMetalTexture`), samples the frame over a layer of the colour,
  decoding it from sRGB where the compositor's format encodes again, and
  writes that layer's depth in reverse Z from the distances a `viewDepth`
  texture holds (the renderer's surface buffer), or clears it without one;
  `finish` waits for the GPU before the compositor presents. Only a
  wgpu-native built to wrap a texture it did not make can draw (the visionOS
  build, `tool/build_wgpu_native_visionos.dart`); elsewhere the draw is
  refused with the reason, and the sidecar and any other device refuse the
  target. The C surface is ABI 10 (`f3d_wgpu_image_from_metal`,
  `f3d_wgpu_target_*`, `csrc/f3d_wgpu_external.c`). Drawn into so far by
  `examples/visionos_immersive` in the Vision Pro simulator only.

## 1.0.0-rc.3

- **The multiview build draws both eyes in one pass on a GPU.** Its first
  run on Metal found the device granted multiview with a view count of
  nought, as wgpu leaves a limit not asked for at its default: every
  multiview pass was refused. The device now asks for the adapter's count.
  It also asks for multisampled array textures where the adapter has them
  and lists `DeviceFeature.multiviewMultisample` from them; wgpu on Metal
  has none, so there a multiview pass draws a sample a pixel and the frame
  says so in `antiAliasing.msaaDeclined`.
- **Grass draws on wgpu.** A pair of stages with more uniform blocks than
  the device allows dynamic offsets for (eight on Metal) binds the first
  few at a fixed offset instead, as the browser's WebGPU device does, so
  the grass stages' ten blocks no longer get the pipeline refused.
- **The drawing device reads the browser's section model.** The `Wgsl*`
  reflection types, `wgslStagesOf`, `decodeWgslStages` and
  `wgslSectionVersion` are gone; the device is opened over
  `WebGpuSectionStages` from `flutter3d_shaders`' `translate.dart`, read
  with `webGpuStagesOf` or `decodeWebGpuSection`, the one model the
  browser's WebGPU device reads too. A field the section
  gains reaches both devices at once.
- **What a wgpu device offers beyond the HAL answers through a wrapper.**
  `WgpuAdapterExtension` (new, exported to every platform) is listed by
  the drawing device (`draws` true, `wgpu.device`) and by the sidecar
  (`draws` false, `wgpu.sidecar`), with the adapter and the `MTLTexture`
  under a texture. `WgpuSidecar.adapterInfo`, `adapterName` and
  `metalTextureOf`, and `WgpuDrawing.adapterInfo`, read it, so each
  answers for a `ValidatingDevice`, a `MaskedDevice` or a recorder around
  the device where a cast to its class answered null; `WgpuDrawing.draws`
  says whether a device is the drawing device. `WgpuDrawingDevice`, an
  extensible base the drawing device was matched by, is gone: its class is
  the package's own, and a presenter is keyed on the extension instead.
- **The drawing device's depth is a float where the adapter has one, and
  runs reversed.** `defaultDepthStencilFormat` is `d32FloatS8UInt` where
  `depth32float-stencil8` was granted, and the device reports
  `DeviceFeature.reversedDepth` exactly there, as WebGPU and Impeller on
  Metal do. It drew the ordinary way round before, so its raw shadow atlas
  was the other way round from theirs and its far plane had 24 bits.

- **A plugin's material builds on the drawing device while the game
  runs.** `wgslMaterialHostOf` and `wgslFullscreenUvLocationOf` read the
  `Unlit` stage and the full-screen `v_uv` location off the stages the
  device was opened over (`WgpuDrawing.stagesOf`), which is what
  `RuntimeShaders` splices a material into, as on WebGPU; wgpu-native's
  naga compiles the result when the pipeline is made.

- **The drawing device draws both eyes in one pass where its build can
  say the views.** With the `multiview` user define the hook builds the
  pinned wgpu-native from its source with one chained struct added, which
  hands wgpu the views a pass and a pipeline draw; the device then lists
  `DeviceFeature.multiview` with `maxMultiviewViews` from the adapter, a
  view mask draws views 0 to n-1 into the first n layers of each
  attachment, and `viewTransforms` compile each vertex stage wrapped
  (`withWgslViewTransforms`) so one recorded draw lands in every view.
  Without the define, or where the build cannot run, the release is
  linked and nothing changes. The C surface is ABI 6
  (`f3d_wgpu_multiview_views`, a view mask after a pass's and a pipeline's
  words).
- **`registerWgpuDrawingBackend(requireMultiview: true)` passes over a
  device without multiview**, closing it and refusing with the reason, so
  a registry for a headset tries the platform's own device next.
- **`DeviceFeature.fragmentDepth` is listed**: WGSL's
  `@builtin(frag_depth)` is core on every wgpu backend.
- **A block both stages read links on the drawing device.** A stage pair
  that declares one uniform block in each stage's own group, as a dotted
  line's `MaterialParams` and the grass sway's `GrassInfo` are, links when
  the two copies hold the same members at the same offsets, and each is
  filled through its own stage; two blocks of one name laid out apart are
  still refused.
- **An indexed draw reads its counts from a buffer on the drawing
  device.** It lists `indirectDraw`, and `drawIndirect` draws the twenty
  bytes of a buffer made with `BufferUsage.indirect` against the bound
  index buffer, so a culling pass on the sidecar or the CPU can decide what
  is drawn. Multi-draw-indirect and a first instance in the arguments are
  still declined by name.
- **The drawing device draws four samples.** It lists
  `offscreenMultisample` and `alphaToCoverage`, `maxSampleCount` is four
  and `preferredSampleCount` is four, the count the engine's goldens were
  drawn with, so a product viewer on Linux or Windows has smooth edges as
  it has on Impeller and in the browser. A target of four samples resolves
  through its pass's `resolveTexture` or a transfer's `resolveTexture`;
  the format table says which formats multisample (not `r32UInt` or
  `r32SInt`, which wgpu refuses), and a multisampled texture is neither
  sampled nor read back. The contract suite passes on Metal with it.
- **A material's own uniform blocks share one binding on the drawing
  device.** Its `MaterialParams` and every block its source names are
  packed into one binding of their group, as the browser backend packs
  them, so a lit model with blocks of its own stays inside the eight
  dynamic uniform buffers a layout is guaranteed instead of being refused
  as a pipeline. `WgslBlock` gains `offsetInBinding`,
  `bindingSizeInBytes` and `isPacked`; the renderer still binds each block
  by name, and `bindUniformBuffer` refuses a packed block by name.
- **ASTC 8x8 is sampled on the drawing device.** An adapter with ASTC
  answers `sampled` and `filterable` for `astc8x8LDR` and its sRGB twin,
  as for the 4x4 family; a size that is not whole 8x8 blocks is refused at
  allocation.
- **The sidecar runs the engine's compute stages.** Its built-in library
  answers `PrefixSum` and the splat sort's passes from the engine kernels,
  compiled on first ask, so the conformance scan runs on it. A kernel
  binds its uniform blocks (C ABI 5, `F3D_WGPU_UNIFORM`), and a kernel
  whose image is not RGBA8 is refused at the load, by name.

- **What wgpu refused outside the sidecar's own scopes reaches `errors`.**
  The error wgpu's uncaptured callback kept is reported as a validation
  `DeviceError`, at `beginFrame` and at the new `endFrame`.
- **Error scopes catch it.** `pushErrorScope` first hears what came before,
  and `popErrorScope` takes what wgpu kept since, so a call wgpu refuses
  inside a validation scope is the scope's and is not reported again. A
  call the sidecar scopes itself still throws from the call.
- **wgpu-native draws.** `WgpuDrawing.open` is a whole `GraphicsDevice`
  on Direct3D 12, Vulkan or Metal over the engine's stages in WGSL
  (`WebGpuSectionStages`, the document a bundle's `webgpu` section
  already is, read by `webGpuStagesOf`). It keeps the browser
  backend's shape: state accumulated and a pipeline looked up at the
  draw, uniform blocks in a frame arena bound with dynamic offsets, a
  `sampler2D` as two bindings. It passes the contract suite on Metal with
  everything it does not list declined by name: no compute
  (the sidecar computes), no storage in render stages, no multi-draw-indirect,
  queries or render bundles yet. `registerWgpuDrawingBackend` adds it to
  a registry under `BackendId.wgpu`; its frame is shown by copy.
- **`WgpuDrawing.open` takes its size from the `DeviceRequest`.** The
  request is required and is the one source of the size, the power
  preference, validation and the label, so there is no second width and
  height to disagree with it.
- **A texture dimension the section adds does not break a switch.**
  The section's texture dimension is `WebGpuTextureDimension`, declared in
  `flutter3d_shaders` and read here: a final class with constants, `values`,
  `name` (the section's spelling) and `byName`, so a switch over it keeps a
  default when the section names more bindings.
- **A refused submit no longer ends the process.** wgpu-native aborts on
  a command buffer it refuses at submit, so every pass, copy and compute
  dispatch is now validated when it is finished and dropped, with the
  reason on `errors` (or thrown, for the sidecar's compute), rather than
  submitted. The C surface is at ABI 5.
- **The adapters passed over are reported.** The platform's backends are
  tried one at a time from Dart, and each that found no adapter is
  published as an `AdaptersPassedOver` extension on the device, which
  `BackendChoice` reads. Both devices ask wgpu for the optional features
  the adapter has (32-bit float filtering and blending, the packed float
  target, the compressed families, depth clip control).

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the sidecar says which backend it chose.**
A readback no longer holds the caller, staging buffers and bind groups are
kept, the encoder checks ranges and dispatches as every backend's does,
and what it cannot draw is refused in the hardware layer's words. Nothing
that went up on 2026-10-14 broke.

- **A device wgpu loses is told on `lost`.** wgpu-native's device-lost
  callback is wired through the C surface, and the sidecar hears it at
  `beginFrame`, at a failed read and at a failed submit: one
  `DeviceLoss` with reason `unknown` and wgpu's words, and `isLost`
  turns true. Before, only the sidecar's own `dispose` was told.

- **The device request reaches the adapter.** `WgpuSidecar.open` takes
  a `DeviceRequest`: its power preference picks the adapter,
  `validation` switches on the API's validation layer and `label` names
  the device. With no request, or `PowerPreference.none`, the API's
  default adapter is asked for; the sidecar asked for the discrete GPU
  whatever was wanted. The C surface is at ABI 4.

- **The sidecar decides its backend and says which.** It opened wgpu with
  every backend enabled, so a Windows machine computed on Direct3D 12 or
  on Vulkan depending on its drivers, and nothing recorded which. Now the
  platform's own backends are tried in order, each alone (Direct3D 12 then
  Vulkan on Windows, Metal on Apple platforms, Vulkan then OpenGL
  elsewhere), `WgpuSidecar.open` takes a `backend` and a `fallbackAdapter`
  (WARP on Direct3D 12, what CI computes on), and
  `WgpuSidecar.adapterInfo` (new) answers a `WgpuAdapterInfo` with the
  `WgpuBackend` it runs on. A backend asked for and missing is refused,
  never replaced. The C side is ABI 3 (`f3d_wgpu_open_on`,
  `f3d_wgpu_adapter_backend`, `f3d_wgpu_adapter_is_fallback`).
- **A readback that does not hold the caller.** `readBuffer` starts the
  copy, maps its staging buffer without waiting and polls the device on
  later turns of the event loop, where it waited on the queue in the
  calling turn: a frame's read now holds the UI isolate for its encoding,
  0.09 ms in place of 2.19 ms for 2 MiB on an M-series Mac, and lands in
  0.74 ms in place of 2.20 ms. `readBufferSync` still waits. The C side is
  ABI 2 (`f3d_wgpu_read_begin`, `f3d_wgpu_read_poll`).
- **Staging buffers and bind groups are kept.** A read copies through a
  staging buffer from a pool the device keeps, and a kernel keeps the last
  eight bind groups it made, keyed by resource ids that are never reused,
  and lets go of those of a buffer or texture released; each was made per
  read and per dispatch.
- **The encoder checks ranges and dispatches**, as every backend's does: a
  storage offset off the 256-byte alignment, which wgpu would have refused
  late, is a `RangeError` at the call.
- **Its own dispose is a loss.** The sidecar reported no loss at all; its
  `dispose` reports `DeviceLossReason.destroyed` on `lost` (new) and
  `isLost` follows.
- **What it cannot draw is refused in the HAL's words**: a render pass,
  pipeline or geometry is a `DeviceResourceException`, where it was an
  `UnsupportedError`. Its registration takes the HAL's `DeviceRequest`.

## 1.0.0-rc.1

- **Breaking: `wgpu_native_hook.dart` is no library of this package.** The
  fetch of the pinned wgpu-native is the build hook's own file,
  `hook/wgpu_native.dart`; nothing an application imports changes.
- **The limits say the sidecar draws nothing**: no colour attachment, one
  sample, no vertex buffer, attribute or inter-stage variable, where it
  answered WebGPU's defaults for all of them. A sampler handed to
  `bindTexture` is checked by its features.
- **`backendId` is `wgpu`.** It followed the display name, `the wgpu
  sidecar`; an id is fixed for good.
- **The compute sidecar.** `WgpuSidecar.open` makes a compute-only
  `GraphicsDevice` over wgpu-native through `dart:ffi`: storage buffers,
  RGBA8 textures and storage textures, a bundle's `.f3dmat compute` kernels
  loaded through `flutter3d_shaders`' WGSL, compute passes and readback.
  Everything that draws is refused by name. `registerWgpuSidecar` adds it to
  a `DeviceRegistry` as `ComputePlacement.sidecar`. The four conformance
  kernels give the CPU's bytes on it.
- **The pinned wgpu-native, in one file.** `hook/wgpu_native.dart` is the
  fetch this package's build hook uses: the release, its checksums and the
  unpacking. `flutter3d_physics_native` keeps a copy under its own `hook/`,
  held to the same bytes, and does not depend on this package.
- **Zero copy's first half.** `WgpuSidecar.metalTextureOf` answers the
  `MTLTexture` behind a sidecar texture on Metal. The sidecar does not report
  `DeviceFeature.sharedTextures`, since it cannot import one back, so a
  `SharedTexture` between it and Impeller copies through host memory.