## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **`sampleLight` and the metal-rough model read `LightNode.radius`**, line
  for line with `SampleLight` and `pbr.glsl`; `LightSample.spread` carries
  the lobe's widening.
- **`FogSkyShader` and `SmaaWeightsShader` follow the fog's sky colour, its
  sun glow and SMAA's corner rounding**, line for line with their GLSL.
- **`ReflectionsShader` draws the three new views and marches up to 256
  steps**, line for line with its GLSL: `hitPoint`, `steps` and `polish`.

- **`EyeDome` and `Point` are drawn**, line for line with their GLSL:
  eye-dome lighting over the picture from the surface buffer, and a
  cloud's point with its surface written into `FragmentContext.surface`.
- **`TextureFormat.unknown` answers none.** It answered sampled, where
  the HAL says no format is never a texture's and every other backend
  says so.
- **`DeviceFeature.fragmentDepth` is listed**: `FragmentContext.fragDepth`
  has always been the depth tested and stored.
- **A NaN pixel stays in its pixel.** The software bloom threshold counts
  a NaN or infinite texel as black and `DepthOfFieldShader` leaves it out
  of the gather, as the GLSL stages now do; for finite pixels the
  arithmetic is unchanged bit for bit.
- **`PolylineVertexShader` applies the line's `depth_bias`**: a constant,
  a factor on the band's steepest depth slope and an optional clamp, never
  across the near plane in either depth convention. All zero leaves z as it
  was.
- **The software march reads the fog volumes** as `volumetric_fog.frag`
  does: `VolumeFogInfo`'s volume rows, medium and shape, the light
  without the air's albedo, and the count in `sun_light.w`.
- **`ObjectIdDepthShader`** is the `ObjectIdDepth` stage here: the id,
  and the surface's depth on the view axis in the second attachment, as the
  bytes the GLSL stage writes.
- **`PolylinePatterned`** is drawn: `PolylinePatternedShader`, the unlit
  stage with a patterned line's gaps cut out as `polyline_patterned.frag`
  cuts them.
- **`PbrLayeredFull`** is drawn: `PbrShader.layeredFull`, reading the coat
  normal map, the anisotropy texture and the specular map as the GPU stage
  does, and like it no point light's shadow and no lightmap;
  `accumulateLights` takes `pointShadows: false` for that.
- **A both-sides lighting model is handed one `BothSidesLight`.**
  `BothSidesShade` takes the surface and the light (`front`, `back`,
  `cosine`, `toLight`, `visibility`) rather than six positional
  arguments, so the light can say more in a minor.
- **Multiview here, when asked for.** `CpuDevice(multiview: true)` reports
  `DeviceFeature.multiview` up to `CpuDevice.maxMultiviewViews` (four): a
  pass with a view mask clears each view's layer and rasterises every
  draw once per view, into its layer of each attachment and depth, through
  its `viewTransforms`. Off by default, so a stereo frame here still takes
  the per-view path and every recorded picture stays as it was.
- **`EnvironmentOcclusionShader`** draws the `EnvironmentOcclusion`
  stage here.
- **Disc lights draw here too.** `rectangleFormFactor` and
  `ltcRectangle` take any number of corners, which leaves every panel's
  arithmetic as it was, and `discClosestPoint` and `discOctagonScale`
  mirror the GLSL.
- **Tube lights draw here too**, in `sampleLight`'s rectangle branch.
- **`ProbeBlendShader`** draws the `ProbeBlend` stage here.
- **Box-projected probes draw here too.** The metal-rough stage reads
  the reflection and the coat's through `probeBoxDirection`, operation for
  operation with `ProbeBoxDirection`.
- **The software id stage numbers a batch's copies.** `ObjectIdShader`
  adds the instance's index to the batch's first id when `IdInfo.mask.z`
  asks for it, as `object_id.frag` does, so a pick on the CPU names the
  instance as the GPU backends do.
- **The software polyline stage takes a width, metres and points**, the
  same arithmetic as `PolylineVertex`'s.
- **`VideoPlanesShader`**, the video planes' stage.
- **`ReflectionsShader` follows the reflection's three parts**, so a split
  march under `ReflectionSettings.resolutionScale` draws here as on the GPU.
- **The software device widens a highlight where the normal turns.** The
  metal-rough stage applies the same specular anti-aliasing as the GPU
  stages, from the normal's gradient across each triangle, which the
  rasteriser now hands it untextured as well. The bloom threshold reads
  the new per-pixel switch and highlight.
- **Terrain layers and grass draw here too**, as `TerrainLayersShader`,
  `GrassShader`, `GrassVertexShader` and `GrassInstancedVertexShader`; the
  wind is `grassMove`.
- **The subsurface, cloth and hair models draw here too**, as
  `SubsurfaceShader`, `ClothShader` and `HairShader`, through
  `accumulateLightsBothSides`, the loop that answers a light from either
  side of the surface.
- **The software device draws a section cut.** The lit stages read the
  cut from FragInfo's clip members (`fragInfoClipBlock`), the depth
  pre-draw and the id stage from `ClipInfo`, and each discards what
  `RenderSettings.clipping` cuts away. `clippedAway` takes the block to
  read. FragInfo is written on every draw, so an opaque variant reads
  that draw's cut and never the planes a cut node before it left.
- **`PrefixSum` is the engine kernel.** The built-in stage is the
  kernel-language source translated to Dart, where it was a scan written
  a second time by hand; a kernel stage packs its uniform blocks by the
  kernel's own layout.

- **Two frames' disagreement is a picture.** `differenceImage(a, b)`
  paints in red every pixel `compareFrames` counts as differing, as
  bright as its distance, over the first frame in dim grey: where a
  parity report's GPU and software frames disagree, not only how much.
- **The software device draws what the shaders gained.** Each lamp's
  shadow row (its share of a tile, bias, normal offset and radius), an
  area light's shadow and a colour slot's linear flags read as the GPU
  stages read them.
- **The depth of field reads the iris.** `DepthOfFieldShader.apertureReach`
  is the shader's polygon, public so a test holds it against its geometry.
- **The reflections read the fade, the gloss and the debug views** as the
  GPU stage does.
- **The composite and the upscale read the grain's frame.**
- **SMAA's search reads its length from the frame**; `kSmaaMaxSearch` is
  what nought means.
- **The software device turns the environment** as the lit and
  reflection stages read `Scene.environmentRotation`.
- **A float cube uploads.** `createCubeTextureFromPixels` measures a face
  in its format's texels; it counted four bytes and refused every
  half-float face.
- **`ShadowCatcher`**, the shadow catcher's stage, read as the GPU's.
- **`SkyBackdrop`**, the backdrop's stage.
- **`shadowMapLit` and `shadowMapWorldAt`** are `lib/shadow_map_input.glsl`
  for a stage written in Dart: whether a point is in the sun, through the
  block `FullscreenEffect(readsShadowMap: true)` binds, and the point the
  surface buffer's depth names.
- **The software stages take the linear fog** (`FogInfo.projection.yz`)
  and draw `FogSky`, as the GLSL does.
- **`SmaaWeightsShader` takes the diagonal search** (`SmaaInfo.search.y`),
  as `smaa_weights.frag` does.
- **`SsaoShader` finds the bent normal and the specular occlusion**
  (`SsaoInfo.camera.w`), as `ssao.frag` does.
- **`AoDepthMipShader`** draws the occlusion's depth chain, and
  `SsaoShader` reads it for the horizon method's far taps
  (`SsaoInfo.forward.w`).

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the software device draws what the others
draw.** It draws strips and points, honours the viewport's depth range,
stores an sRGB texture decoded, runs the standard model's injection points
and fogs particles and splats in a height fog. Every refusal is typed,
and the device says it is software. A backend is named by a `BackendId`, GPU timings are a stream,
and standing in for a GPU moved to `testing.dart`
(`cpuComputeDeviceStandingInForGpu()`), which is the one change by hand.

- **A render target of a format the device cannot hold is refused.**
  `createTexture(RenderTargetDescriptor(...))` of a compressed format or a
  32-bit integer one, which `textureFormatSupport` answers `none` for,
  throws a `DeviceResourceException` instead of making a texture nothing
  here can draw into or sample.
- **Breaking: `Surface.world` is `Surface.scenePosition`.** A fragment's
  position is in scene space relative to the floating origin, which a
  member named world, the doubles' word, misstated. `dart fix` renames
  every use.
- **The debug twins are answered.** `PbrDebug`, `PbrOpaqueDebug` and the
  rest of the lit stages' twins run the same transcriptions, the views
  still a branch in `writeDebugView`, which costs a rasteriser in Dart
  nothing it would notice.

- **The lit models honour `occlusionAffects`.** Lambert, blinn-phong,
  toon, pbr and the layered pbr darken their lights by
  `directOcclusionOf` and their ambient, environment and lightmap by
  `indirectOcclusionOf`, both new beside `occlusionTarget`, which takes
  the target back out of `material2.z` as `material_maps.glsl` does. The
  map's value in `Surface.occlusion` is what it was.
- **Breaking: `CpuDevice.onGpuTimings` is gone** with the member it
  overrode; the device inherits `gpuTimings`, which carries nothing, as it
  measures no GPU. Its registration adds it as `BackendId.cpu`.
- **Breaking: `CpuSectionCompiler.backend` is a `BackendId`**, as the device's
  `backendId` is, holding the same text; a read compiles and compares as
  it did, a `BackendId` being a `String`.
- **Breaking: a backend is named by a `BackendId`.** `CpuDevice.backendId`
  answers a `BackendId`, an extension type over the same string, so a read
  compiles and compares as before; a backend of your own overrides it with
  `const BackendId('name')`.
- **The light shafts and the volumetric fog pick a cascade as a surface
  does**, by the way along the ray from the eye's plane: the distance from
  the eye through a perspective lens, as before, and the depth along the
  axis through an orthographic one, where a step at the edge of the frame
  read a later cascade than the ground under it.
- **Particles and splats integrate the height fog** (`fogTransmittance`),
  as `ApplyFog` does for the lit stages.
- **The standard model's injection points on the software backend.**
  `PbrShader.hooked` takes `PbrHooks`, a material's surface, light and
  light-type hooks, and `sampleLight` and `accumulateLights` take the
  light-type hook a plugin's light is let into the loop by.
- **Breaking: each of the standard model's hooks takes one context.**
  `PbrHooks.surface` takes a `PbrSurfaceContext`, `light` a
  `PbrLightContext` and `lightType` a `PbrLightTypeContext` (all new), in
  place of the GLSL hooks' arguments one by one, so a hook can be handed
  more in a minor without breaking a material stage.
- **Breaking: `LightSample` is a class**, with the fields the record had
  and `==`. A field read is unchanged; a record literal becomes
  `LightSample(...)`, whose `ltc` and `corners` may be left out.
- **Breaking: standing in for a GPU is a test's knob, in `testing.dart`.**
  `CpuDevice(standInForGpu:)`, `CpuDevice.standInForGpu` and
  `cpuComputeDevice(standInForGpu:)` are gone from the main library;
  `cpuComputeDeviceStandingInForGpu()` (new, in
  `package:flutter3d_cpu/testing.dart`) makes the device a test places a
  workload on as on a GPU, so the knob does not freeze into the API.
- **Queue semantics in a compute pass.** A dispatch is checked when it is
  recorded and run, with what was bound for it, when the pass is
  submitted, so a `writeBuffer` made while the pass is open lands before
  its dispatches as WebGPU's queue puts it; an indirect dispatch reads its
  arguments when it runs.
- **The encoder checks ranges and dispatches.** A storage offset off
  `minStorageBufferOffsetAlignment` or a dispatch past
  `maxComputeWorkgroupsPerDimension` is a `RangeError` at the call, as on
  every backend.
- **An sRGB texture is stored decoded.** The rasteriser kept an sRGB
  upload's bytes as they came and sampled them raw, so the byte 188 read
  as 0.74 where every GPU reads 0.5, while a draw into the same format
  kept linear values: two meanings in one store. Uploads, writes and
  copies from a buffer now decode the sRGB twins, a copy out of one
  encodes again, and a texture copy between an sRGB texture and its plain
  twin crosses over, as the bytes it is promised to copy say. The engine
  draws no sRGB texture, so no golden moves; the conformance check `an sRGB
  texture is decoded when sampled and encoded when drawn` is what found
  it.
- **Strips and points are drawn.** The software rasteriser drew triangle and
  line lists and threw an untyped `UnsupportedError` from the draw for the
  other three topologies. It assembles all five now and lists
  `primitiveStrips` and `pointPrimitives`: a triangle strip faces one way
  all along, an all-ones index restarts a strip, and a point is the one
  pixel its vertex lands in. It lists `indexUint32`, `blendConstantAlpha`
  and `fractionalViewport` too.
- **The viewport's depth range and fraction.** `setViewport` takes a
  `PassViewport`: window positions are measured from its corner in
  doubles, and clip depth lands in its `minDepth`..`maxDepth`. A viewport on
  whole pixels over the whole range draws the bits it always drew.
- **Every refusal is typed.** A compressed format is refused by its
  family's feature, an `overwriteTexture` outside `readbackFormats` or above
  level zero, a stage not written in Dart, a stride the vertex fetch cannot
  read and a value a later version names by a `DeviceResourceException`
  (`cpuRefusal`), where each was an `UnsupportedError`. The opener takes the
  HAL's `DeviceRequest`.
- **The scene's colour copy is `SceneColorCopyShader`** in `builtin.dart`,
  after the stage it draws, which the shader ABI spells the American way
  now. `builtin.dart` is outside semver.
- **`WorkgroupSize` is the shader package's, imported from there.** A
  compute stage's `workgroupSize` answers `flutter3d_shaders`'
  `WorkgroupSize`, which this package does not re-export.
- **Breaking: results that were records are final classes.**
  `CpuComputeShader` and `cpuTestDevice` answered or held a record, which
  can never gain a field. Each answers a final class now, with the record's
  field names (a positional `$1` has a name of its own), `==` and
  `hashCode`. A field read compiles as before; a destructuring pattern names
  the class, and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: no public signature names a record.** `UvFootprint` is a
  final class with the record's six fields, `==` and `hashCode`, and
  `CpuComputeShader.runWorkgroup` takes a `WorkgroupId` (from
  `package:flutter3d_shaders/kernel.dart`) where it took `(int, int, int)`:
  a shape that can never gain a field would have been frozen for 1.x. A
  field read compiles as before; a record literal becomes
  `UvFootprint(...)`, and an override declares `runWorkgroup(WorkgroupId
  group, …)` and reads `group.x`, `group.y`, `group.z`.
- **The software rasteriser says it is software.** `CpuDevice.isSoftware`
  answers true, so a compute workload with host code of its own — a physics
  core's water — is not placed on it to be interpreted in Dart while the
  core's own step sits idle. Additive.
- **A test can make it stand in for a GPU.** `CpuDevice(standInForGpu:)`
  and `cpuComputeDevice(standInForGpu:)` (new, false by default) make it
  answer `isSoftware` false, so the hardware layer places a simulation's
  kernels on it as on a GPU: how those kernels are held against the
  simulation's own CPU step without one. Configured on the device, never
  asked for by the work. Additive.

## 1.0.0-rc.1

- **`depthBiasClamp` is listed.** The rasteriser always capped the offset
  at the clamp, and the list left it out, so a clamp was refused.
- **A border is read on `clampToBorder` axes only**, with transparent black
  when the sampler names no colour; an axis clamped to the edge reads the
  edge texel whatever `borderColor` says.
- **`texture1D` and `depthBiasClamp` are listed**, and a depth bias is
  checked through `DepthBias.checkFeatures`.
- **A draw rasterises in lists the device keeps.** Every draw made its
  varyings, its attributes and its clip positions, and every triangle its
  window coordinates, a list to interpolate into and, with a mipped texture
  bound, two for the derivatives: as many lists a frame as triangles, each
  garbage when its triangle was done. They are the device's now, zeroed
  where a fresh list was read before it was written, so every picture is
  the one it was.
- **A storage buffer is refused by the feature its shape asks for.** On a
  device with neither compute nor render-stage storage, `createBuffer`
  names `compute` for the copy usages of `BufferUsage.standardStorage` and
  `renderStageStorage` for a bare storage usage, as WebGL2 and Impeller do;
  it named `compute` for both, which the capability check's probe for
  render-stage storage refuses.
- **The dielectric's F0 is the shaders' constant.** The lit stages and the
  reflections read `dielectricF0` from `flutter3d_shaders` where they wrote
  0.04 and 0.96; `1 − dielectricF0` is 0.96 to the bit, so every picture is
  the one it was.
- **Registers its material compiler beside the device.**
  `registerCpuBackend(compilers:)` adds `CpuSectionCompiler` to a
  `MaterialCompilerRegistry` and takes it out with the device: the section
  `RuntimeShaders` writes for this backend, the material's source under each
  of its stages, now found by backend name.
- **The light loops skip a plugin's light type.** `sampleLight` and
  `contributorLight` give a row coded 16 or more nothing, as the GLSL does:
  its own hook packed it and its own lighting model reads it.
- **A viewport moved by whole pixels draws the same fragments, moved.**
  Window positions are measured from the viewport's corner and the corner is
  added to the pixel's index, where it was added to each position and
  rounded a different way for each corner. A viewport past the target is
  clipped as before; the device lists `DeviceFeature.viewportBeyondTarget`.
- **A bilinear read within half a 1/256 step of a texel's centre takes that
  texel alone**, as a GPU's eight-bit filter weights do. A full-screen pass
  read each centre a few hundred-thousandths of a texel off, by an amount
  that depended on the target's size, and the composite of a photo's tile
  differed from the frame's by a step at bright edges.
- **A layout with an integer attribute is a refused pipeline, not a
  throw.** `createPipeline` reports a `PipelineRefusedException` with
  `PipelineRefusalReason.unsupportedFormat` to
  `GraphicsDevice.pipelineRefusals`, left refused at once, and the draws
  with it draw nothing. It threw an `UnsupportedError`, which failed every
  frame that drew the mesh.
- **The CPU placement of compute.** A bundle's kernel section loads as
  compute stages: each `.f3dmat compute` kernel translated to Dart by
  `flutter3d_shaders`, its buffers and images declared so a bind of any
  other name answers false, and a reload running the new kernel under the
  handle already handed out. `registerCpuBackend` also adds a one-texel
  device as `ComputePlacement.cpu` (one registration takes both out
  again), and `cpuComputeDevice` makes one directly.
- **Breaking: `CpuDevice.createStorageBuffer` is gone**, folded into
  `createBuffer` as in `flutter3d_hardware`: a storage buffer is
  `createBuffer` with `BufferUsage.standardStorage`, plus `hostReadable` or
  `index` where it was asked for. `readBufferSync` is still the device's,
  mixed in from `backend.dart`.
- **Breaking: `setBlendColor` takes a `LinearColor`**, as
  `PassEncoder.setBlendColor` does since 1.0; the blend reads the same four
  channels.
- **`CpuDevice.dispose` is reported as a device loss.** The first call sets
  `isLost` and sends one `DeviceLossReason.destroyed` on `lost`, then
  closes the stream; it used to do nothing, and `lost` never fired.
- **Hashed alpha follows the GPU stages' new noise**, operation for
  operation: a `sin`-free hash on the world, with the scene's origin taken
  out of the cutoff, in the surface read and the depth pre-draw alike.

- **`builtin.dart`'s `encodeOctahedral` and `decodeOctahedral` are
  `encodeSurfaceNormal` and `decodeSurfaceNormal`**, the port of the
  surface buffer's packing; the engine's functions of the old names are
  `flutter3d_core`'s.
- **The physical sky's port draws what the shader does**: ozone in its
  transmittance, and the brighter sky the renderer now hands it. Spot
  falloff is squared here too.
- **`ShaderHandle.dispose`** makes the library forget the handle, so the
  next lookup of the name answers a new one. Samplers are values here, so
  `releaseSampler` does nothing.
- **Breaking: the device follows the HAL** — `readPixels` is `readback`,
  `createTextureWithDescriptor` is `createTexture`, the creators throw a
  `DeviceResourceException` where they answered null, and `readBufferSync`
  comes from `SynchronousBufferReadback`.
- **`builtin.dart`**: the rasteriser's own shading helpers as a library, for
  an engine package that compiles onto them (`flutter3d_app`'s material
  language) instead of importing `src/`. Not covered by semver for
  applications.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `RenderTargetSpec` is `RenderTargetDescriptor`, `SamplerOptions`
  is `SamplerDescriptor`, `VertexLayoutSpec` is `VertexLayoutDescriptor`.
  Every settings class is `final` with a `const` constructor and a
  `copyWith` over every field; a nullable field is reset with
  `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: the engine's stages are not API.** The eighty-odd shader
  classes, the helpers they share, the encoders and the vertex fetch are
  not exported; the kit a stage is written with is (`CpuStage`, the shader
  base classes, `ShaderBindings`, `FragmentContext`, the texture types).
  `cpuUnlitStage` in `testing.dart` is the unlit stand-in a test hands the
  rasteriser. `CpuFragmentShader`, `CpuVertexShader`,
  `CpuVertexShaderByIndex` and `CpuComputeShader` are base classes and
  `CpuStorageReader` a mixin; `CpuMaterialCompiler` returns a `CpuStage`.
  `registerCpuBackend(registry)` replaces `ensureCpuBackendRegistered()`.

- **A material compiler may hand back a vertex stage.** A compiled stage
  that is also a `CpuVertexShader` is handed out as a vertex stage, which is
  how a bundle's material-language `vertex` block runs here. The
  `CpuMaterialCompiler` signature is unchanged.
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

- **The software backend draws the new debug views and the two-channel
  wipe** exactly as the GLSL does (`debugIdentityColour` is the identity
  views' palette), so the CPU goldens can hold them.

- **The software rasteriser reports `DeviceFeature.reversedDepth`** — its
  depth is a float and its clip space `[0, 1]` — so the reversed depth path
  is drawn and tested here as on a GPU, comparisons and clears included.

- **`DepthPredrawShader`** is `depth_predraw.frag`'s transcription — `A1.2`,
  `A1.3` — and the lit models' opaque variants are registered under their
  names. The sky's vertex stages take their depth from the third component
  of the corner, and the shadow stages turn a reversed map's depth back.

- **Breaking: `VertexFetch` is an `abstract final class`.** Both fetches are
  this package's. The Dart stages (`CpuVertexShader`, `CpuFragmentShader`,
  `CpuComputeShader`, `CpuVertexShaderByIndex`, `CpuStorageReader`) stay
  implementable — an application writes them — and say so.

- **The software rasteriser answers the capability set, and implements
  most of it.** `CpuDevice` mixes in `DeviceCapabilityForwarders`; its old
  getters are gone and every pre-1.0 answer is what `features`, `limits`
  and `textureFormatSupport` now say — the same answers as before, `unknown`
  and the compressed formats included. Listed and built: array, 3D and
  cube-array textures with rendering into a layer; `createTextureWithDescriptor`
  and `writeTexture` for every format the float store can hold; general
  buffers, mapping, synchronous readback and the three kinds of copy;
  storage textures and storage buffers in compute and render stages
  (`CpuStorageTexture`, and `CpuStorageReader` for a render stage to declare
  what it reads); indirect, multi, multi-indirect, non-indexed and
  base-vertex draws and indirect dispatch; depth bias at the depth format's
  own step, depth clamp, colour write masks, min/max and dual-source blending
  (`FragmentContext.source1`); comparison, level-clamped and bordered
  samplers; occlusion, timestamp and pipeline-statistics queries; and render
  bundles, recorded and replayed. Refused by name, each with what would
  unblock it: multisampling, wireframe, the compressed families, the 32-bit
  integer formats, uniform blocks from bytes and the shader-language
  features. `CpuDevice(withhold:)` builds a device without any of them, so a
  refusal can be drawn here too.

- **Transfer passes run at submit, not when recorded.** A render pass here
  draws as it is recorded, so a copy recorded before one but submitted after
  it waits for its own submit, as a queue would order them; every refusal is
  still thrown by the call that asked.

- **A storage buffer bindable as indices is the same bytes as the index
  buffer** (`H11`), so a dispatch's writes are what the next draw reads.
  The `SplatSort` stages are not carried: the CPU sort is this backend's,
  and the reference the GPU's is held to.

- **`OutlineMaskShader` and `HighContrastShader`**, the software twins of
  the high-contrast look's two stages, and the first set to record its
  golden, `high-contrast`.

- **`kVInstance`**: a mesh stage's varyings carry an instance's own four
  numbers, from slot 1 in `MeshInstancedVertexShader` and nought from every
  other; `kMeshVaryings` is twenty-two.

- The software caustic stages: a refracting caster's faces, the photon
  vertex stage with its ray differentials, and the photon quad.
- The software `ShadowTransmittance` reads the base colour map and lets the
  transmittance pass one, as the GLSL stage does.

- **`ShadowTransmittance`** and the coloured shadow it feeds, the software
  twin of the stage and of the light loop's new term
  (`ShadowSettings.translucentCasters`).

- **A bundle built from a `.f3dmat` loads with nothing registered by
  hand.** `CpuDevice(materialCompiler:)` compiles each stage the bundle
  carries the source of; a reload points the stage already handed out at the
  new source, and a source that does not compile leaves the library as it
  was. `ensureCpuBackendRegistered` takes the compiler too.

- **A mask's surviving fragment is opaque**, as the GLSL now writes it.

- **The orthographic camera in software**: `towardsEye`, `eyeDistance` and
  the light shafts' start follow the GLSL.

- **Debug views in software.** `writeDebugView` mirrors `WriteDebugView`
  for every lit model and the impostor, and the composite passes the debug
  side of the split through its encode alone, as the GLSL does.

- **The lens in software.** The composite bends its coordinate as
  `composite.frag` does, and `LensFlareShader` mirrors `lens_flare.frag`;
  `lens-flare` and `lens-distortion` match Impeller's references to the
  pixel.

- **SMAA 1x in software.** `SmaaEdgesShader`, `SmaaWeightsShader` and
  `SmaaBlendShader` mirror `smaa_edges.frag`, `smaa_weights.frag` and
  `smaa_blend.frag` line for line, so the software backend smooths the same
  edges by the same amounts; its `smaa-teapot` reference matches Impeller's
  to the pixel.

**The decal stage, as the GLSL has it.** `DecalShader` mirrors
`post/decal.frag` line for line, the mip level of each picture chosen from
the same footprint the GLSL computes by hand from neighbouring texels of the
surface buffer.

**`P4`'s two stages.** `PlanarReflectionShader` mirrors
`planar_reflection.frag` and `RenderTextureEncodeShader` mirrors
`render_texture_encode.frag`; `planar_reflection_test.dart` holds ten
claims about both, and the `planar-mirror` and `render-texture` goldens are
in this set.

**A triangle is clipped to the depth range, as a GPU clips it.** The
rasteriser cut triangles at `w` and nowhere else, so a fragment in front of
the near plane or past the far one was drawn wherever its `w` was positive.
Nothing showed it while every near plane was parallel to the screen and a
little way off the eye; the mirrored camera stands its near plane on the
mirror, and what was below the mirror came up through it here and on no
other backend. A fragment with a window depth outside `[0, 1]` is dropped
now, which is the same cut as clipping the triangle, because that depth is
linear across the screen. No golden of this set moved.

**`SkyPhysicalShader`**, the software `SkyPhysical`, with the stars' hash
rounded to single precision as the GPU computes it, and **height fog in
`applyFog`**, as `color.glsl` has it.

- **`PngStripWriter` writes a PNG a strip at a time**, one IDAT chunk per
  strip and an empty final deflate block at `close`, keeping only the running
  Adler-32 between strips. It refuses rows past the bottom and a `close` with
  rows missing. `encodePng` is unchanged, byte for byte.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.2+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.2

**The PCSS receiver-plane bias, as the GLSL has it.** The directional
`shadowFactor` gives each PCSS tap the bias of the receiver's own slope past
the normal offset's reach, as `flutter3d_shaders` 0.8.2 does, so the
software backend and the GPU ones agree on a lit slope under a low sun.

It asks for `^0.8.2` of `flutter3d_shaders`, and of `flutter3d_core` for its
tests.

## 0.8.1

**The contact shadow resolve and the held normal offset, as the GLSL has
them.** `ContactShadowResolveShader` averages the 4×4 window of the contact
shadow buffer by depth, and the directional `shadowFactor` holds the flat
normal offset to a texel of its cascade. `shadow_normal_offset_test.dart`
puts two layers ten texels apart under a sixty-degree sun and fails with the
offset taken whole. Twelve golden scenes move a shadow edge by about a pixel.

It asks for `^0.8.1` of `flutter3d_core`, `flutter3d_shaders` and
`flutter3d_conformance`.

## 0.8.0

**Bindings follow the contract.** `bindPipeline` forgets every binding, as
the other backends do, and `clearBindings` forgets the vertex slots and the
index buffer as well as the blocks and textures. This backend used to keep
them, so a draw that missed a bind read the previous draw's and drew a
plausible picture while Metal failed. `bindTexture` returns false for a
sampler the compiled stage does not keep and true otherwise.

**Uniform blocks and samplers are held to the compiled bundle.** Every stage
carries `ShaderHandle.kept` and `ShaderHandle.layouts` from
`flutter3d_shaders`, and a block or sampler the stage dropped, or a misspelt
or overlong member, is refused by name before anything is drawn. A misspelt
member used to read as zero here and throw on the GPU backends.
`flutter3d_shaders` is now a runtime dependency for these tables.

**`GeometryBuffer`'s offset and length are honoured**; a slice was read from
byte zero with a stride worked out from the whole buffer.

**A triangle is clipped to the viewport and the scissor together.** It was
clipped to the scissor where there was one and to the viewport only where
there was not, so a triangle reaching past the clip volume drew outside a
viewport that had a scissor beside it. Lines follow the same rule. The new
fuzzer found this: it draws random programs of draws against exact rewrites of
themselves here, and against WebGL2 and WebGPU in the browser suites.

**Blending reads its destination as the hardware would have stored it.** A
float stays in an eight-bit target so `readHdrPixels` can show it, but what
blending reads back is clamped and, on a linear target, rounded to 1/255. A
reverse subtraction used to leave a negative value that the next additive
draw added to.

**Three colour attachments by default.** `CpuDevice.maxColorAttachments` is 3
where it was 2, for the albedo buffer the scene pass writes beside the
surface buffer; a stage writes it through `FragmentContext.albedo`.
`FragmentContext.fragDepth`, when a stage sets it, is stored in place of the
interpolated depth, which the static shadow copy needs.

**Compute runs here.** `supportsCompute` is true. `CpuStage.compute` hands its
mirror a whole workgroup and runs the phases between barriers across all its
invocations, storage buffers are their bytes, and a dispatch finishes before
it returns. `PrefixSum` is the first stage.

**The capabilities answer.** `supportsFloat32Filtering` is true,
`supportsIndependentBlend` is true unless the constructor says otherwise, and
`hdrOutputFormats` is empty unless the constructor is handed formats, so a
test can take the extended-range output branch. `supportsGpuTimestamps` is
false.

**Every new stage has its Dart transcription**, operation for operation with
the GLSL: `PbrLayered` with its layers, per-map texture transforms, sheen,
anisotropy, transmission reading the scene copy, dispersion and thin film;
the EON diffuse lobe and energy compensation in `PbrShader`; the rectangle
light's LTC integral; the per-pixel irradiance read and `IrradianceConvolve`;
the clustered light lookup; GTAO and SSIL; the metric soft-shadow search and
filter, `EvsmFilter` and `ShadowCopy`; `CameraVelocity`, the three velocity
vertex stages and `Velocity`; `TemporalResolve` with its k-DOP clip, and
`TemporalAccumulate`; `Reactive` and `ReactiveSprite`; `VelocityTileMax`,
`VelocityNeighborMax` and `MotionBlur`; `VolumetricFog` and its upsample;
`LocalExposure` and its blur; `Easu`; `WboitResolve`; `SceneColourCopy`;
`DepthPyramid`; `ImpostorVertex` and `Impostor`; `ParticleSixWay`;
`SplatHashed`; `FieldDecay`. `flutter3d_core`'s CHANGELOG says what each one
is for.

**The sRGB curve and AgX's `pow(2.2)` give the same bits everywhere.** They go
through `portable_root.dart`, Newton's method on IEEE arithmetic, where
libm's `pow` differed in the last bit on Linux. The image-based lighting path
takes the clamped n.v the GLSL takes. The one- and two-byte formats
(`r8UNormInt`, `r8g8UNormInt`, `a8UNormInt`) upload.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

**The Dart transcriptions follow `flutter3d_shaders` 0.7.4 operation for
operation** — AgX linearised, the grade's pivot, lift and LUT, the dither
centred, reflections jittered and refined, shafts scattered with a phase,
bloom's Karis average and per-level tint, depth of field's reach and sky,
contact shadows jittered, the occlusion blur's relative weight, the sun's
normal offset scaled by texel and slope and clamped past the last cascade,
the back face's tangent turned with its normal. `shadowFactor` takes the
light's `nDotL` for the slope. See
`flutter3d_core`'s CHANGELOG for why each moved.

**`FragmentContext.frontFacing`**, new: `gl_FrontFacing`, set from the pass's
winding, so the back of a double-sided surface is lit from its own side here
as it is on the GPU. `bayerCell` is public, the one 4x4 table the jittered
passes share. It asks for `flutter3d_shaders` ^0.7.4.

## 0.7.1

**`compareFrames` and `differingPixels` can compare alpha.** Both take
`alpha: true` now, and `channel: 0` together with it is a byte-for-byte
comparison. The defaults are unchanged: a pixel differs when red, green or
blue is more than 8 steps off, and alpha is left out.

**The mip level a texel reads is the same on every platform.** It came from
`math.log`, which is the platform's libm, so the last bit of a footprint's
logarithm could pick a different level on Linux than on a Mac. `portableLog2`
takes the exponent from the bit pattern and the mantissa's logarithm from a
series of plain arithmetic, and answers the same everywhere.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** `CpuDevice.present` is gone with `GraphicsDevice.present`
itself (mcp-01n), and with it the dead `_presented` field it was the only
reader of. `CpuFrame`, the widget it used to return, moved to
`flutter3d_app` (mcp-02n) — this package resolves without the Flutter SDK
and cannot also build a Flutter `Widget`.

**`ensureCpuBackendRegistered`, new.** This backend registers its own
opener as the native fallback with `flutter3d_hardware`'s device registry.
Its presenter is registered by `flutter3d_app` instead, on its behalf, since
this package has nothing Flutter-shaped to register it with. Floors to
`flutter3d_hardware` `^0.7.0` and `flutter3d_conformance` `^0.7.0`.

**The pubspec names no Flutter.** `flutter: sdk` and `flutter_test` are out,
`test` is in, and the dev dependency on the engine moved to `flutter3d` with
the forty-one test files that built a scene through it. What is left runs
under `dart test` on a machine with no Flutter SDK, and that is why
`flutter3d_model_core`'s `renderProject` and `RenderSnapshotJob` are tested
here, against a real device.

**`overwriteGeometry` and `overwriteTexture`.** The two in-place writes
`flutter3d_hardware` 0.7.0 asks of a device. Geometry is copied into the bytes
the buffer already holds. A texture region is converted from RGBA8 into the
`Float32List` a `CpuTexture` is, texel by texel, and the future completes in
the same turn. Both refuse a write that does not fit with `ArgumentError`.

**`CpuDevice` takes `maxColorAttachments`, default 2.** On Impeller's OpenGL
ES path a second colour attachment aborts the process, so the path the engine
takes on a device that answers one cannot be run on the hardware that has it.
`CpuDevice(maxColorAttachments: 1)` is that device with pixels at the end of
it. A pass past the limit throws from `beginRenderPass`.

**`maxAnisotropy` is 16, and the taps are taken.** It answered 1.
`BoundTexture.sample` accepts the four screen-space derivatives `dudx`, `dvdx`,
`dudy` and `dvdy` and takes several taps along the long axis of the footprint,
each at the level the short axis asks for. A sampler whose `anisotropy` is 1
does not reach the new path and draws the same bytes as before.

**`CpuDevice.readHdrPixels`, new.** It returns a texture as the linear floats
it is stored in. `readPixels` clamps to eight bits on the way out, so a depth
of forty metres or a NaN a broken stage wrote was indistinguishable from an
ordinary 1.0.

**Ten new stages, transcribed from the GLSL.** `Fxaa`, `SsaoBlur`,
`ContactShadow`, `LightShafts`, `DepthOfField`, `ViewportShade`,
`ShadowDepthMasked`, `ShadowDistanceMasked`, `Splat` and `PolylineVertex`
answer to the names `flutter3d_shaders` 0.7.0 requires. The existing ones
follow their sources: `Composite` selects one of five tone curves, samples a
colour table, grades with lift, gamma and gain and adds its grain after the
sRGB encode; `BloomUpsample` tints its wide levels; the surface stages read up
to twenty-four lights past the first eight from a light texture, shade a
rectangular area light, keep a hashed fraction of a material's pixels and
widen a directional shadow's edge with the distance to its caster. The engine
leaves each of these off or at zero by default, and the default tone curve is
the one 0.6.0 had.

**The archive carries a skill**, `skills/flutter3d-cpu-rendering-in-a-test/`,
about drawing a frame with no GPU through `CpuDevice`, `encodePng` and
`compareFrames`. `dart run skills@ get` installs it for a coding agent.

## 0.6.0

* **Two reference pictures, and no code.** `cube-shadow-crowded` and
  `cube-shadow-many` are recorded again in this backend's own set. The scenes
  did not change; the demo that draws them stopped handing out point-shadow
  atlas rows on frames drawn before its model landed, and the software set held
  the same latched rows the other three did. The cross-backend gate is what
  caught it — 5037 and 1346 differing pixels against a budget of 0.02% — and all
  four sets now agree on the rows the ranking chose.
* The rasteriser, the encoder and every capability answer are byte for byte
  0.5.2's. A caller upgrading gets the same pixels out of the same calls; what
  moved is this package's test data.

## 0.5.2

* **A vertex stage can be told which vertex it is drawing.**
  `CpuVertexShaderByIndex` adds `runAt(vertexIndex, ...)` beside
  `CpuVertexShader.run`, which is handed attributes and no index. A second
  interface rather than a member on the published one, so every stage that
  exists still compiles: the encoder calls `runAt` when a stage implements it
  and `run` otherwise. Morph targets are what needed it — a vertex has to look
  its own deltas up in a texture.
* **`lib/morph.glsl`, transcribed.** Deltas read out of a texture by vertex
  index and added to the position, normal and tangent, against the GLSL rather
  than against `MorphBlend`: the same arithmetic on the host is a second
  source, and a transcription of a transcription drifts. Four tests hold it to
  a picture — weighting a target moves it, it lands where `MorphBlend` puts it,
  half a weight lands between, and a weight of nought costs nothing.
* `runAt` takes the instance index as well as the vertex index, and
  `lib/morph_instanced.glsl` is transcribed beside the one it extends: a batch
  whose copies wear different expressions draws them here too. The interface
  gained a parameter rather than a sibling because it had not been published
  yet — after this, adding one would break every implementer.
* **A float texture could not be uploaded at all, and said nothing.**
  `createTextureFromPixels` measured every format at four bytes a texel, so an
  `r32g32b32a32Float` — sixteen — was refused as the wrong size and the caller
  saw a null. Texel size now comes from the format, and the float formats are
  decoded as floats rather than as eight-bit unorm.

## 0.5.1

* **This backend was the one that was right, and its budget said otherwise.**
  Its transcription of the occlusion pass disagreed with Impeller over 7.647%
  of the corner scene, written down as a defect budget for whoever fixed it.
  What was wrong was the surface buffer's depth format on the two GPU backends;
  this rasteriser keeps every channel as a `double` whatever the format says,
  so it had the precision to draw the effect correctly and was being held to a
  picture that was not. The budget is 0.159% now, and reflections 0.633% to
  0.025%. See `flutter3d_shaders` 0.5.1.
* **`surface_depth_test.dart`**, holding the contract that channel now carries:
  a point round-tripped through it under a perspective camera and an
  orthographic one, and the two half-float numbers the change rests on.

## 0.5.0

* **`CpuShaderLibrary.stages` is unmodifiable.** It is built once and read
  afterwards, and a writer now breaks loudly rather than silently.
* Follows the engine's widened callbacks and the physics package's contact
  filter.

## 0.4.2

* **`maxAnisotropy` is one, and means it.** This rasteriser picks one level
  per triangle and takes one tap, so a sampler asking for eight is honoured
  on the hardware backends and ignored here — and the device says so rather
  than promising taps it does not take. `anisotropic-floor` is recorded in
  this backend's own set without them, and the cross-backend budget for the
  scene is the measured size of that difference, which is the one place the
  two sets are allowed to disagree on purpose.
* **A bundle loaded from bytes answers with the Dart this backend has.**
  `CpuDevice.loadShaders` compiles nothing — there is nothing here to compile
  — so `CpuLoadedShaderLibrary` answers each name the bundle claims with the
  device's own stage under that name, and refuses a bundle naming a stage it
  has no Dart for, naming the stages. An application's own look reaches this
  backend the way it always has, as a Dart stage handed to `CpuDevice.shaders`;
  the bundle that names it on the hardware backends then loads here too.
  `CpuShaderLibrary` caches its handles so their identity survives a refresh.
* **A refresh that drops a stage in use is refused, naming it.**
  `CpuLoadedShaderLibrary` remembers every name it answered with a handle,
  and a bundle that no longer names one of them is refused before it is
  taken — the contract `LoadedShaderLibrary.refresh` now states, kept the
  same way on every backend. Only a name that was handed out counts: a
  stage the bundle claimed and nobody asked for may come and go.
* **`readback`, at once.** Nothing here is in flight — the pass that wrote the
  floats ran to the end before `submit` returned — so the region is converted
  on the spot and the future is complete when it is handed back, which is the
  honest answer and what lets the engine's own tests of the callers run in a
  plain `flutter test`: a dark room climbing to the ceiling, two boxes picked
  apart.
* `Luminance` and `ObjectId` transcribed from the GLSL; `auto-exposure` joins
  the golden set at 0.581% from Impeller.
* **Alpha masking, transcribed.** `ReadSurface`'s discard under the cutoff
  had been left out on the grounds that no fixture exercised it; the picking
  stage needed the same hole, and an id pass that discards where the scene
  pass does not would pick what the eye cannot see. `readSurface` now answers
  null for a masked fragment under its cutoff and every lit model hands the
  null on, `ObjectId` samples the texture against `IdInfo.mask` the way the
  GLSL does, and the test is a red fence with a hole in front of a white box:
  the pick through the hole says box, and so does the pixel.
* **A stencil buffer, a byte per pixel beside the depth.** Every one of the
  eight operations, both masks, the reference and a state per face, tested
  before the depth test and applied after the fragment stage — so a discard
  writes nothing, as it does on hardware — with a fixture per rule in
  `stencil_test.dart`. Nothing is asked per fragment while the test is off,
  so the thirty-four scenes that never mention it draw as they did.
* **The blend equation, factor by factor.** Two states were recognised by
  testing two of their factors, and `BlendState.keepDestination` — zero and
  one — read as one and one. Every factor is a line now; the four that need
  a blend constant throw, because the interface has no way to set one.
* `XrayShader`, the transcription of `xray.frag`: the albedo and not one word
  about the surface, so `FragmentContext.surface` is left null and the encoder
  writes nothing to attachment one.
* `stencil-xray` joins the golden set.
* **A pass renders into a cube face and a mip level.** `CpuTexture.subresource`
  walks to the array a face and a level own — the same structure
  `BoundTexture.sampleCube` reads — and every write of a pass goes through
  it; `createCubeRenderTarget` builds that structure empty, a chain per face.
  `ProbePrefilterShader` transcribes `probe_prefilter.frag`; `probe-car`
  joins the golden set.
* **The blend constant, which this backend used to throw for.**
  `setBlendColor` is a field on the pass and four arms in the blend equation,
  so all fifteen `BlendFactor` values are drawn rather than eleven.
  `supportsBlendColor` answers true.

## 0.4.1

* The lightmapped vertex stage and the lightmap term in the four lit models,
  transcribed from the GLSL; the mesh varyings grow by the coordinate.
* **A compressed format is refused by name, and asked about first.**
  `createTextureFromPixels` used to read block bytes as RGBA8 and hand back
  a texture full of noise; it throws naming the format now, and
  `supportsTextureFormat` says no to every block-compressed value before a
  loader gets that far, because this backend samples raw texels and always
  will.

## 0.4.0

* **`CpuFrame` disposes its images.** It had no `dispose` at all — one leaked
  `ui.Image` per presented frame — and two in-flight decodes could finish out
  of order. The previous image is disposed when a new one lands, the fresh one
  when the widget is already gone, and a sequence number keeps a stale frame
  from overwriting a newer one.

## 0.3.0

* The composite pass mirrors the grading, vignette, grain and dispersion the
  hardware backends apply, so the two reference sets stay comparable.
* Cube texture uploads validate each mip level's size rather than accepting
  anything that fits.

## 0.2.0

* `flutter3d_hardware` rasterised in Dart with no GPU under it: what the golden
  images are drawn with, and what a test renders a whole frame through.
* Deliberately shares nothing with either hardware backend — no driver, no
  shading language, no command buffer — which is what makes agreeing with them
  mean something.
