## 1.0.0-rc.5

- **`impellercGlesVersionFlag`**, the argument every bundle for Impeller
  is built with, so its OpenGL ES section is GLSL ES 3.00.
- **The depth of field branches around a non-finite tap** instead of
  selecting nought for it: on Mesa's OpenGL ES a NaN in the frame came out
  black across the disc that reached it.

## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **`ComputeKernel.toGlsl`: a kernel as one GLSL compute shader**, for
  `impellerc`. How the engine's compute stages reach Impeller on a Flutter
  whose flutter_gpu has the compute pass (`flutter3d_impeller`'s
  `impellerCompute` user define). The same tree as the WGSL, with the same
  rounding held (`f3d_exact`, RGBA8 stores ties to even), workgroup memory
  zeroed as WGSL zeroes it, `round` as `roundEven`, and remainders that
  truncate; a storage buffer is a block named after its binding, as
  flutter_gpu binds it, so a binding named with a word GLSL keeps
  (`input`, `out`) is refused with an `UnsupportedError` naming it.

- **A stage of the WebGPU section names its storage (1.0.0-rc.4).**
  `WebGpuStage.storage` lists `WebGpuStorage` bindings — a storage buffer
  read or read-write, or a 2D storage texture of a format — under a
  `"storage"` key the section writes only when a stage has one, so every
  section without storage reads and writes byte for byte as before. The
  packer writes none (the engine's GLSL declares no storage); a section
  written by hand does, and the wgpu drawing device binds them in render
  stages.

- **The engine's WGSL table lives here: `engine_wgsl.dart`.**
  `webGpuEngineShaders`, every stage the engine asks for in WGSL with its
  reflection, was declared in `flutter3d_webgpu`, a package that declares
  the Flutter SDK; a program that draws through the native wgpu device in a
  window of its own has no Flutter to resolve. `flutter3d_webgpu`'s
  generator writes it here now, byte for byte the table it wrote there, and
  `flutter3d_webgpu/engine_shaders.dart` exports it under the same name.

## 1.0.0-rc.3

- **`SampleLight` reads a point light's radius**, from the cone a point has
  no use for: the specular direction is the sphere's point nearest the
  mirror, and `LightSample.spread` says how far the lobe widens, which
  `pbr.glsl` normalises. A light without one computes what it did.
- **`depth_of_field.frag` lays its spiral out in rows from the top**, as
  its Bayer turn is, reading `FragCoordInfo.origin`: on a target whose row
  zero is the bottom the taps were mirrored and each bokeh was grained the
  other way up. Unchanged where rows start at the top.

- **Breaking: `uniformBlocks` grows the sky fog's two members.** `FogSkyInfo`
  gains `sun` and `look` after `fog`, for the fog's sun glow and the sky's
  own colour (`FogSkyInfoBlock.sun`, `.look`); every offset before them is
  where it was.

- **Breaking: `requiredShaders`, `stageBindings` and `uniformBlocks` hold
  two more stages**, `Point` after `Splat` and `EyeDome` after
  `HighContrast`, carried by the base need. An outside backend that
  compiles the engine's bundle carries them; one that answers stages of
  its own and leaves them out draws clouds through `Splat`, as before,
  and the frame skips eye-dome lighting as unsupported.
- **Two stages: `EyeDome` and `Point`.** `post/eye_dome.frag` shades the
  light by the surface buffer's depth for `RenderSettings.eyeDome`;
  `lighting/point.frag` draws a cloud's point in the splat's colour and
  writes the surface buffer beside it. Both are in `requiredShaders`.
- **The `webgpu` section has one reader, beside its writer.**
  `decodeWebGpuSection`, `webGpuStagesOf` and the reflection model
  (`WebGpuSectionStages`, `WebGpuStage`, `WebGpuBlock`,
  `WebGpuBlockMember`, `WebGpuSampler`, `WebGpuAttribute`, and
  `WebGpuTextureDimension`, an open set with `byName` and `byGpuName`)
  are in `translate.dart` now, beside `wgslSectionDocument`. The browser's
  WebGPU device and the native wgpu device read the same model, where
  each package kept a reader of its own and `flutter3d_app` copied one
  into the other field by field. `sectionVersion` is now the one version
  constant writer and reader share; a document naming a newer one is
  refused by name, and one with none is read as version 1.
- **Every stage reads as GLSL ES 1.00 on OpenGL ES.** The integer
  operations go through `lib/int_ops.glsl` and the polygon corners through
  `lib/polygon.glsl`, which under `IMPELLER_TARGET_OPENGLES` spell them in
  float arithmetic and structs, and on every other target expand to the
  original text token for token; the Metal, Vulkan and desktop GL output
  is unchanged. `shadow_copy.frag` writes no `gl_FragDepth` on GLES.
- **`EngineBundleStamp.projectSectionAsset`** names the bundle the hook
  writes for one browser section alone (`webgl`, `webgpu`), which that
  backend loads before `projectAsset`.
- **A line can pull itself towards the eye in its own stage.**
  `PolylineVertex` and `PolylinePatterned` read a new `MaterialParams`
  member, `depth_bias` (x a constant in normalised depth, y a factor on the
  band's steepest depth slope, z an optional clamp), applied to the
  vertex's z and never across the near plane. Zero, the default, gives the
  z it gave before bit for bit. `MaterialParamsBlock.depthBias` writes it.
- **A NaN pixel stays in its pixel through the bloom and the blur.**
  `bloom_threshold.frag` reads each tap through a finiteness test, so a NaN
  or infinite texel counts as black, and `depth_of_field.frag` leaves a
  non-finite tap out of its average and gives a non-finite centre no
  weight.
- **Two shader sets read from the same files are equal.** `ShaderSet` and
  `WebGlSectionSources` compare their maps entry by entry and hash them in
  an order-independent way, rather than by the maps' identity.
- **`VolumetricFog` marches up to eight fog volumes.** `VolumeFogInfo`
  gains `sun_light` and `ambient_light` (the air's light without its
  albedo, the count of volumes in `sun_light.w`), `volume_rows` (three
  scene-to-local rows a volume), `volume_medium` (albedo and σ) and
  `volume_shape` (box or sphere, and the edge), appended after `list` so
  every earlier member keeps its offset. With no volumes the march is the
  one it was.
- **The bundle gains `ObjectIdDepth`**: the picking pass's body, shared
  with `ObjectId` through `lib/object_id.glsl`, writing beside the id the
  surface's depth on the view axis (`PickDepthInfo`'s `eye` and
  `forward`) into a second attachment as four bytes, the mantissa's 23 bits
  and the biased exponent, split by arithmetic since `impellerc`'s GLSL ES
  output has no bit casts. `ObjectId` compiles to what it did.
- **The bundle gains `PolylinePatterned`**: `Unlit` behind `PolylineVertex`
  with a patterned line's gaps cut out by its distance in metres and run on
  by the time in `MaterialParams.pattern`. `PolylineVertex` declares the
  same `pattern` member, unread, since both stages are bound one block.
- **The bundle gains `PbrLayeredFull`**: `lib/pbr.glsl` under
  `F3D_LAYERED_FULL`, reading `coat_normal_texture`, `anisotropy_texture`
  and `specular_texture` (the coat normal's scale in `LayerInfo.coat.w`,
  the anisotropy texture's presence in `anisotropy.w`), and compiled with
  `F3D_NO_POINT_SHADOW` and the new `F3D_NO_LIGHTMAP` so it binds sixteen
  samplers as the layered stage does. Every other stage compiles to what it
  computed before.
- **Both new stages have debug twins.** `PolylinePatternedDebug` and
  `PbrLayeredFullDebug` are the two with `F3D_DEBUG_VIEWS` compiled in, so
  a debug view shows a patterned line and a fully layered surface as it
  shows every other lit stage; the patterned body is
  `lib/polyline_patterned.glsl`, shared by `PolylinePatterned` and its twin.
- **The bundle gains `EnvironmentOcclusion`**: the scene's light kept,
  faded or taken away by the surface buffer's depth against an AR
  runtime's depth image, inside one view's rectangle and through two
  affine rows from the view's uv to the image's (`EnvironmentOcclusionInfo`).
- **`SampleLight` lights a disc.** A light row of code 5 is a panel's row
  read as an ellipse on its two half-axes: `OctagonFormFactor` for the
  diffuse, `DiscClosestPoint` for the representative point, `LtcOctagon`
  in `ltc.glsl` for the integrated lobe, and the clear coat integrates
  over the same octagon (`g_disc`, `g_disc_corners`).
- **`SampleLight` lights a tube.** A light row of code 4 is a tube: its
  half-length in `direction.xyz` and its radius in `cone.x`, turned to
  face each point and integrated as the rectangle path integrates a
  panel, and never behind.
- **The bundle gains `ProbeBlend`**, one face of one level of two
  filtered probes mixed by a share (`ProbeBlendInfo.params`), and
  `requiredShaders` names it.
- **`FragInfo` gains the bound probe's box.** `probe_position`,
  `probe_box_center` and `probe_box_half` are appended, so every offset
  before them stays; `ProbeBoxDirection` in `surface.glsl` projects a
  direction onto the box, and the metal-rough stages read their
  reflection and the coat's through it. With `probe_position.w` nought,
  as every draw without a boxed probe writes, a direction comes back as
  it went in.
- **The id stage numbers a batch's copies.** `object_id.frag` adds the
  instance's index, which the renderer hands it in `v_instance.x` for the
  pick pass alone, to the batch's first id when `IdInfo.mask.z` is one:
  revision 2 of `f3d.object_ids`. No vertex stage changes.
- **The polyline stage takes a width, metres and points.**
  `PolylineVertex` reads `viewport.z` (above nought: half widths in world
  metres) and `viewport.w` (above nought: a factor on every half width),
  both unused and nought before, and draws a vertex whose neighbours
  coincide and whose distance along the line is negative as a corner of a
  square, for `LineSetNode`'s points. A polyline that sets neither draws
  the same.
- **`VideoPlanes`**: a video frame's luma and chroma planes (a
  one-channel texture and a two-channel one at half size) drawn into RGB
  through three affine rows in `VideoPlanesInfo`, NV21's order by a switch;
  read at the nearest texel, as the host conversion reads them.
- **`post/reflections.frag` draws in three parts.** The spare
  `ReflectionInfo.environment.w` names the part: the whole picture (nought,
  as before), only the reflection's signed change, or that change, read
  filtered from the surface slot, added to the picture. No binding moves.
- **Breaking: the open lists grow, and the kernel language is at 3.**
  `ShaderStageNeed.values` and `ShaderStageNeed.engine` gain `subsurface`,
  `cloth`, `hair`, `terrainLayers` and `grass` at their end;
  `KernelBindingKind.values` gains `uniform`; `kernelLanguageVersion` is
  3. Every earlier value keeps its place and every kernel 1 or 2 source
  reads as it did.
- **Breaking: the metal-rough stages widen a highlight where the normal
  turns within a pixel.** `SpecularAntiAliasedRoughness` in `pbr.glsl`
  adds the screen-space variance of the vertex normal to the squared
  roughness when `FragInfo.target_origin.z` carries two; the lane now
  sums two switches (`EnergyCompensation()` reads one, mod two). The
  block's layout is unchanged; the engine writes two by default, so
  polished curved surfaces draw slightly differently.
- **A section cut is drawn on the GPU.** `clip_params`, six
  `clip_planes` and `clip_box`, laid out as the renderer in flutter3d_core
  packs them, are FragInfo's last members, after `probe_box_half`, so
  every earlier offset stays and a lit stage binds no block more: with the
  mesh vertex stage's two, every lit pipeline stays within the eight
  dynamic uniform buffers WebGPU promises. `lib/clip.glsl` has
  `ClippedAway`, reading them from the block its includer names
  (`F3D_CLIP_BLOCK`), and `ReadSurface` discards what it cuts in every
  stage that reads a surface. `DepthPredraw` and `ObjectId`, which have no
  FragInfo, read them from a `ClipInfo` block of their own, so a tap
  through the cut reaches what is behind it. The opaque variants keep the
  members unread and never discard, keeping their early depth.
  `ClipInfoBlock` joins the typed blocks.
- **The bloom threshold reads a `tint`.** `bloom_threshold.frag`
  declares the second `BloomInfo` member the step up already had: x
  thresholds each pixel on its own, y rolls what passes off towards a
  highlight. Both nought draw what rc.2 drew.
- **Ground in layers, and grass in the wind.** `TerrainLayers` paints four
  layers of a two-by-two atlas by height, slope and a splat mask, and the
  grass stage (`Grass`, `GrassVertex`, `GrassVertexInstanced`) bends its
  blades in a running wind with gusts and thins and shrinks them with
  distance, lighting each as a thin leaf. Each is its own stage need
  (`terrainLayers`, `grass`).
- **Three surfaces the metal-rough model could not draw.** `Subsurface`
  (skin, wax, jade: light scattered back and carried through to the far
  side), `Cloth` (a Charlie sheen over a Lambert base that can wrap in a
  subsurface colour) and `Hair` (Kajiya and Kay's strands with two shifted
  highlights), each with a debug twin and a block of its own, and each its
  own stage need (`subsurface`, `cloth`, `hair`), so a project that does
  not declare one carries nothing more. `lib/lit_models.glsl` holds their
  shared loop, which hands a model the light behind the surface as well as
  the light in front of it.
- **Kernel language 3: a workgroup works together.** `shared` arrays in
  workgroup memory, `barrier()` between the phases that write and read
  them, `local_id` and `group_id`; `uniform` blocks, laid out as WGSL lays
  out a uniform struct and packed by `KernelUniformBlock.pack`; textures
  and images of `rgba16float`, `rgba32float` and `r32float`. A barrier is
  accepted only where every invocation reaches it the same way, so a
  kernel this reads is one WGSL compiles, and the Dart translation runs a
  workgroup with a barrier in step. `KernelBinding` gains `atomic` and
  `block`, `textureFormat` follows the declared format,
  `KernelBindingKind.uniform` joins the open set, and `ComputeKernel`
  gains `workgroupMemoryBytes` and `inexactOperations`. Sources of version
  1 and 2 read as before; `uniform` is now a version 3 word rather than
  the material form's.
- **The engine's compute stages are kernels.** `PrefixSum` and the splat
  sort's three passes are written once in kernel language 3
  (`engineKernels`, `engineKernelSource`, `engineKernelBundle`) with the
  GLSL's names and bindings; their GLSL is gone and
  `flutter3d.compute.json` marks them `kernel`.

- **PointShadow gains `rows`**: each atlas row's own share of a tile,
  bias, normal offset and radius. `FragInfo.emissive.w` carries the
  colour slots' linear flags.
- **DofInfo gains `shape`**: the iris's blade count, rotation and
  curvature.
- **ReflectionInfo's spare lanes carry the fade with depth, the glossy
  roughness and the debug view** (`camera.w`, `forward.w`, `screen.z`,
  `screen.w`); no member moves.
- **The grain's frame rides in `CompositeInfo.output_encode.w` and
  `EasuInfo.params.y`**, nought for static grain.
- **SmaaInfo gains `search`**: how far the weights pass walks, one to
  sixty-four, nought for thirty-two.
- **The metal-rough stages read the environment turned.**
  `FragInfo.frame_params.w` carries the scene environment's turn about +Y
  in its fraction (`EnvironmentLevels`, `EnvironmentDirection` in
  `pbr.glsl`); `ReflectionInfo.environment.z` carries it in radians. An
  unturned environment is the whole number it was.
- **`ShadowCatcher`**: a fragment stage that writes the share of the
  light the shadow maps take away as coverage, in the base colour.
- **`SkyBackdrop`**: a picture behind the scene, read through the cube
  sky's vertex stage with its coordinates where the ray was.
- **`lib/shadow_map_input.glsl`** declares the `ShadowMapInfo` block and
  `shadow_map_texture` a full-screen stage of an application's own reads
  under `FullscreenEffect(readsShadowMap: true)`, with `ShadowMapLit` and
  `ShadowMapWorldAt` beside them.
- **`FogInfo.projection.yz` carry a linear fog's range**, nought for the
  exponential fog, read by `ApplyFog` and `FogTransmittance`; a new stage,
  `FogSky` (`post/fog_sky.frag`), lays the fog's colour over the sky. No
  member moves.
- **`SmaaInfo.search.y` is the diagonal search's reach**, one to sixteen
  steps, nought for none; `smaa_weights.frag` reads it. No member moves.
- **`SsaoInfo.camera.w` asks `ssao.frag` for the specular occlusion** from
  the bent normal, mixed into the one multiplier the composite applies. No
  member moves.
- **A new stage, `AoDepthMip`** (`post/ao_depth_mip.frag`), and three
  samplers on `Ssao` (`depth_mip1_texture` to `depth_mip3_texture`) that
  the horizon method reads while `SsaoInfo.forward.w` asks; bound to the
  surface buffer otherwise. No member moves.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the kernel language is at version 2, with
atomic buffers.** Every word of it says the version it arrived in, and
its vocabulary is a file. `morph.glsl` wraps a wide mesh's deltas into
rows, the occlusion map can darken the lights or the sky alone, and a
backend's compiler runs as a process of its own. `MaterialCompiler.backend`
is a `BackendId`, which a compiler of your own overrides by hand; the
registry's `register` is `add`, and a prepared stage's rows are classes,
which `dart fix` and `migrate` rewrite.

- **Breaking (for outside backends): a bundle section without a dot is the
  engine's.** `MaterialCompilerRegistry.add` refused seven listed names
  and took any other, so a backend from outside could ship `vulkan` and
  leave the engine's own writer, when it came, without its name. A
  compiler from outside names its section `<package>.<name>`
  (`acme_vk.vulkan`); an undotted one is refused with a
  `NameTakenException`. `migrate` marks every override to check.
- **A material compile request that cannot be read throws a
  `MaterialCompileRequestException`**, a `Flutter3dFormatException` and so
  still a `FormatException`, where it threw the SDK's bare one.
- **The debug views are a stage of their own.** `WriteDebugView` and its
  call compile only under `F3D_DEBUG_VIEWS`, which thirteen new twins
  define: `<stage>Debug` for each lit model and each opaque variant
  (`PbrDebug`, `PbrOpaqueDebug`, …) and `ImpostorDebug`, each its stage with
  the define and nothing else. The stages every frame draws had the views
  behind a uniform no frame took, and a phone's driver kept their registers
  all the same: an orbit measured 5.8 ms of a 56 ms frame slower for it with
  every view off. A twin comes with its stage (`ShaderStageNeed.bringing`),
  so a trimmed bundle still shows the views; the full bundle grows from
  8.6 MB to 13.0 MB.

- **`lib/morph.glsl` wraps a wide mesh's deltas into rows.**
  `MorphInfo.morph_params.w`, unused until now, carries the rows one delta
  stream takes, and a vertex is read at `v % width`, `v / width`, so a mesh
  wider than the device's widest texture morphs.
- **Breaking: no public signature names a record.** A record can never
  gain a field, so each of these would have been frozen for 1.x; each is a
  final class now, with the record's field names, `==` and `hashCode`:
  `ShaderSet` (whose `stages` hold a `ManifestStage`, new, where they held
  a `({String file, bool fragment})`) and `WebGlSectionSources`.
  `DartKernel.runWorkgroup` takes a `WorkgroupId` (new, in `kernel.dart`)
  where it took `(int, int, int)`. A field read compiles as before; a
  record literal becomes a constructor call, and a destructuring pattern
  names the class.
- **`material2.z` carries which light the occlusion darkens.** The
  occlusion strength in [0, 1] plus twice the material's
  `occlusionAffects` (0 both, 1 direct, 2 indirect), packed beside the
  strength because `FragInfo` has no member to spare; the block's layout
  does not move. `material_maps.glsl` takes them apart in
  `OcclusionTarget`, and the lit models darken their lights by
  `DirectOcclusion(s)` and their ambient, environment and lightmap by
  `IndirectOcclusion(s)`. `s.occlusion` is the map's value as it was, so
  a stage of your own that reads it, or the material language's
  composite, is unchanged.

- **Breaking: `ShaderStageNeed.stagesFor` is gone.** It was the build's
  own step, public by accident; the build collects the base's stages and
  each need's itself.
- **Breaking: a prepared stage's rows are classes.** `PackedStage`,
  `BundleStageSource`, `PreparedAttribute`, `PreparedMember`,
  `PreparedBlock` and `PreparedSampler` were record typedefs, so none of
  them could gain a field; each is a `final class` with the same named
  fields and `==`. A literal `(wgsl: …, prepared: …)` is
  `PackedStage(wgsl: …, prepared: …)`; reads are unchanged.
- **Breaking: `MaterialCompiler.backend` is a `BackendId`.** The one type
  a backend is named by, as `GraphicsDevice.backendId` is: a compiler of
  your own writes `BackendId get backend => const BackendId('mybackend');`
  with the string it returned before. Reading it compiles as before, a
  `BackendId` being a `String`; `reservedSections` names the engine's
  backends by `BackendId` too.
- **New: `MaterialCompilerRegistry.reservedSections`, and the sections the
  engine keeps refused to every other backend.** `impeller`, `webgl`,
  `webgpu` and `material` go to the engine's backend of that id, and
  `kernel`, `flutter3d.stamp` and `d3d12` to no compiler: a compiler of
  another backend naming one is a `NameTakenException`. `d3d12` was
  reserved in a doc comment only, so a Direct3D 12 backend from outside
  could have shipped a format of its own under the name the engine's
  writer will take.
- **Breaking: `MaterialCompilerRegistry.register` is `add`.** A registry's
  verb is `add`, as every other registry's is, with the same `Registration`
  in answer. `dart fix` renames the calls and the overrides.
- **`light_shafts.frag` and `volumetric_fog.frag` pick a cascade by the way
  along the ray from the eye's plane**, which is the depth along the axis
  through an orthographic lens, where the renderer cuts the cascades.
- **`FogTransmittance` in `lib/contributor_eye.glsl`**: every particle and
  splat stage fogs by it, the height fog integrated along the ray as
  `ApplyFog` does, from the falloff in `FogInfo.eye.w`.
- **A backend's compiler runs as a process of its own.**
  `runMaterialCompiler` (in `compile.dart`) is the whole of a backend
  package's compiler executable, and `encodeMaterialCompileRequest` and
  `decodeMaterialCompileRequest` what the build hands it: a backend from
  outside names the file under `flutter3d_backend:` in its pubspec, and
  `flutter3d_build` runs it for its sections.
- **A section taken is a `NameTakenException`.**
  `MaterialCompilerRegistry.register` refused a compiler writing the
  section another backend's writes with an `ArgumentError`; it is the
  plugin API's typed refusal now, naming the section and its compiler.
  The package depends on `flutter3d_plugin_api` for it.
- **Breaking: the scene's colour copy is spelled `SceneColorCopy` in the
  shader ABI.** The entry point `SceneColourCopy`, the `LayerInfo` member
  `scene_colour` and the sampler `scene_colour_texture` are `SceneColorCopy`,
  `scene_color` and `scene_color_texture`, before the ABI is recorded at the
  tag: they are bound by name on Impeller, WebGL2 and the CPU, so a British
  word there would be frozen for 1.x. A prebuilt plugin stage that reads
  the copy is rebuilt against this bundle.
- **The shader ABI file writes varyings, sampler kinds and attribute
  formats.** `api/flutter3d_shaders.abi` gains each vertex stage's `out`s
  and each fragment stage's `in`s and colour outputs in declaration order,
  each vertex input's `VertexFormat` (`float32x4` for a `vec4`), and a
  sampler's line ends in the type it is declared as (`sampler2D`,
  `samplerCube`). A prebuilt plugin stage is paired with the engine's by
  those, and before they were outside the file: a minor could have
  inserted a varying before `v_instance`, or turned a decal slot into an
  array texture, with every check green. The ABI is the one every target
  shares; the index attributes only Impeller's OpenGL ES target declares
  are not in it. The base is recorded from the working tree until rc.1 is
  tagged, and from the tag after (`dart run api_snapshot:abi_base`).
- **The kernel language's vocabulary is a file.**
  `api/kernel_language.vocabulary` holds every word with the version it
  arrived in and the material language's words the parser names; `dart run tool/kernel_vocabulary.dart` writes it, a test
  keeps it current, and a structure rule holds it to the base recorded at
  the tag.
- **Every word of the kernel language says which version it arrived in.**
  The parser kept its words in one list for every version, so a version
  that added `barrier` or `shared` would have refused each older kernel
  with a local of that name. Now a word is taken from a binding or a local
  only in a source of its own version or later, and in an older one it is
  a name like any other; calling it there is refused with the version it
  needs (`"atomicAdd" is kernel language 2: open the source with "kernel
  2"`). Version 2's `atomic…` words are names in a version 1 source, as
  1.0.0-rc.1 read them: it had no atomics, and a version 1 kernel with a
  local `atomicAdd` parses as it did there. Additive: every source that
  parsed still parses and means what it meant.
- **Breaking: kernel language 2, with atomic buffers.** A buffer of `i32` or `u32` may be
  declared `atomic`, and is read and written only through `atomicLoad`,
  `atomicStore`, `atomicExchange` and `atomicAdd` (the last two as a value
  or as a statement), each element by any number of invocations at once:
  what a list many invocations build together needs, a grid of
  neighbours. WGSL gets `array<atomic<T>>` and WGSL's atomics; the Dart
  kernel, which runs invocations one after another, the plain read and
  write. A source that uses them opens with `kernel 2`, and one that does
  not reads as before. `kernelLanguageVersion` is 2, which is the break:
  code that compared it with 1 sees the new number. Every kernel 1 source
  means what it meant.

## 1.0.0-rc.1

- **The kernel language has a version, and refuses what it cannot read.**
  `kernelLanguageVersion` (new, 1) and `kernelLanguageFirstVersion` (new):
  a source may open with `kernel <N>`, after a `.f3dmat` file's
  `f3dmat <N>` line, and `ComputeKernel.languageVersion` (new) says which
  it was written in. A newer source is refused with both versions. A
  top-level word other than `compute`, `material` or `fullscreen` is
  refused rather than skipped as a block, which took the kernels after it
  along, and the material language's `compute` form is named when met.
- **`WorkgroupSize` (new) is three numbers in a class.**
  `ComputeKernel.workgroupSize` and `WgslKernel.workgroupSize` answer one
  rather than a record, as `MaterialProgram.workgroupSize` does.
- **`sin`, `cos` and `pow` in the kernel language**, on f32s and vectors,
  the f32 nearest the exact value on the CPU and WGSL's own on the GPU.
- **A debug-line point is one pixel on Metal too.** The stage wrote its
  point size under a macro `impellerc` never defines, so Metal drew points
  at whatever size it found; it is written under the target macros the
  compiler does define.
- **`countGlslBindings` answers a `GlslBindingCount`** (new), a class
  with `textures` and `uniformBlocks`, rather than a record that could
  never count one more kind of binding.
- **The budget counts GLSL, and names a plugin model's share.**
  `MaterialStageBudget.problemOfGlsl` and `countGlslBindings` (new) count a
  stage's textures and blocks from its GLSL after `#ifdef`, which every
  backend's path has; `MaterialStageBudget.materialTextures` and
  `materialUniformBlocks` (new) are what a lighting model of a plugin's own
  may bind of its own in every 1.x.
- **A stage over WebGPU's binding budget is refused when it is built.**
  `MaterialStageBudget` (16 textures, 16 samplers, 12 uniform blocks a
  stage, the engine's and a material's together) is what every WebGPU
  device guarantees; `wgslSectionDocument`, which every writer of a WebGPU
  section calls, refuses a stage past it with the stage and the count
  rather than leaving the pipeline to fail on a device.
- **Breaking: `RequiredShader` is a class**, with the same `name` and
  `fragment` and a `kind` beside them; a literal `(name: …, fragment: …)`
  becomes `RequiredShader(name: …, fragment: …)`.
- **A stage says its kind.** `MaterialStageSource` and `compileStage` take
  a `ShaderStageKind` beside the `fragment` flag, which each still takes,
  and `kernelBundle` claims its kernels as compute stages rather than as
  vertex ones.
- **`KernelPixels` takes `rgba:` by name**, so it can take another in a
  minor.
- **A kernel's WGSL gives the Dart kernel's bytes on Dawn too.** Chrome
  compiles under Metal's relaxed math, which folds `0.0 + x`; a sum
  starting at zero then wrapped one `f3d_exact` straight in another, and
  two exclusive ors with one zero cancel, so a product fused into the next
  sum (the skinning kernel an ulp off in 26 values of 512). The barrier is
  an inclusive or, which a second one leaves standing. An image store is
  handed its level over 255, rounded ties to even by `f3d_unorm8`, where
  Dawn and wgpu stored a sum halfway between two levels half up (the blur
  kernel a level off in 12 channels of 1024).
- **The debug-line stage writes `gl_PointSize`** under `impellerc` and in
  a WebGL2 compile, where a point's size was undefined; the road to WGSL
  sees neither.
- **`ShaderStageNeed`: which of the engine's stages a project carries.**
  `base`, always carried, and the needs a project may declare
  (`pbrLayered`, `blinnPhong`, `lambert`, `toon`, `impostor`), each with the
  entry points it brings; `byName`, `bringing` (the need a stage comes with)
  and `stagesFor`. Every entry point of the manifest is brought by exactly
  one need, which a test holds. A plugin declares its own under its id. An
  open set, like every other.
- **`MissingShaderStageException`: a stage asked for and not in the
  bundle.** Under the root through `ResourceException`, with the stage,
  the need that brings it and the backend; `forStage` fills the need in from
  the engine's table, and the message names the word to add under
  `shaders:` in `flutter3d_assets.yaml`.
- **`EngineBundleStamp`: what the engine's own bundle was built with.** The
  Dart, the engine revision, the needs and the stage count, in a section of
  its own (`flutter3d.stamp`); `bundle` wraps compiled sections into the
  engine's container, and `projectAsset`, `previousProjectAsset` and
  `projectMaterialAsset` are where a project's build writes them.
  `compile.dart` gains `engineRevisionAt`, an SDK's engine revision.
- **No stage reads a built-in index on Impeller's OpenGL ES target.**
  `lib/vertex_index.glsl` and `lib/instance_index.glsl` give
  `F3dVertexIndex()` and `F3dInstanceIndex()`: `gl_VertexIndex` and
  `gl_InstanceIndex` everywhere else, the attributes `f3d_vertex_index` and
  `f3d_instance_index` under `IMPELLER_TARGET_OPENGLES`, where GLSL ES 1.00
  has neither built-in. The morph column, the instanced mesh and the
  caustic photons read them. Every other target compiles what it did.
- **`dielectricF0`: a dielectric's F0, written once.** 0.04, the
  reflectance head-on of an index of 1.5. The GLSL reads it as
  `kDielectricF0` from `shaders/lib/shading_constants.glsl`, which
  `tool/gen_shading_constants.dart` writes from the Dart constant; the
  metal-rough base, the coat's Fresnel, lobe and ambient, the iridescence's
  start and the reflections' Schlick term no longer write the literal. The
  compiled stages are the ones they were: the WGSL translation is
  unchanged to the byte.
- **A material's own binding names are one name space.** `prepareStage`
  refuses, with a `WgslPrepareException` naming the source, an
  `ownBindings` list that names one block or texture twice, or that takes
  a name one of the engine's stages binds (`MaterialParams` aside, the
  block a material's plain uniforms are members of).
- **A material's own blocks and textures are numbered after the engine's
  on WebGPU.** `prepareStage(ownBindings:)` takes the names of a
  material's slot table, its blocks and then its textures, and numbers
  them after every block and sampler of the engine's, in that order rather
  than by name, as "The shader ABI" in `docs/CONTRACTS.md` says. Empty by
  default, which numbers every engine stage as before.
- **The section writers refuse a bundle whose stages disagree.**
  `encodeWebGlSection` and `wgslSectionDocument` hold every vertex stage to
  the fragment stage its name pairs it with (`<F>Vertex` and its
  `Skinned`, `Instanced` and `Lightmapped` halves to `<F>`,
  `pairedFragmentStage`) by `checkStageAgreement`, and throw a
  `StageAgreementException` naming both stages and what each declares:
  a build error, not a pair that links on one backend and draws zeros on
  another. `checkBundleAgreement` and `requireBundleAgreement` are the
  check on its own, for a packer.
- **The engine's light loops skip a plugin's light type.** `SampleLight` in
  `surface.glsl` and `ContributorLight` in `contributor_lights.glsl` give a
  row coded 16 or more nothing, before any branch would read it as a panel
  or a point.
- **Compute kernels in `.f3dmat compute`, in `package:flutter3d_shaders/kernel.dart`.**
  `ComputeKernel.parse` reads a `compute Name { … }` block once into one
  checked tree (a mistake is a `ComputeKernelException` with its line and
  column) and translates it twice: `toWgsl` for WebGPU and the wgpu
  sidecar, `toDartKernel` for the CPU. The WGSL rounds every f32 sum,
  difference and product where the source does, through an opaque bit cast,
  because Metal fuses a multiply into the add beside it and reorders sums;
  with that, the four conformance kernels give the Dart kernel's bytes on
  wgpu over Metal. `kernelBundle` packs kernels into a bundle's kernel
  section and `kernelsOf` reads them back for a device's `loadShaders`;
  `KernelTexture`, `KernelImage` and `KernelPixels` are what the Dart
  kernel reads and writes texels through.
- **`package:flutter3d_shaders/backend.dart`, the shader contract a
  backend is written against.** `stageBindings` and `uniformBlocks` move
  here from `internal.dart`, which keeps the typed blocks (**Breaking**
  for outside backends that imported them from there). Beside them:
  `MaterialCompiler`, `MaterialCompileRequest`, `MaterialCompileResult`,
  `MaterialCompileException` and `MaterialCompilerRegistry` — how a backend
  compiles the material language into its section of a bundle, found by
  backend name by the build hook and by `RuntimeShaders`, with
  `MaterialCompileRequest.webGpuStagesOption`, the one key the WGSL stages
  are handed over under, and `MaterialCompiler.isSectionWrittenByBuild` for a
  backend whose section a build writes with a tool of its own; `ShaderTarget`;
  and `StageInterface`, `StageVariable`, `StageBlockMember`,
  `StageMismatch`, `StageMismatchKind` and `checkStageAgreement`, the check
  that a pipeline's stages agree on varyings, attributes and blocks before
  they reach a device.
- **Breaking: `compileStage` takes a `target` and hands back the SPIR-V.**
  `CompiledStage` is a class rather than a record: `spirv`, `target`, the
  `text` in the target's language (WGSL, MSL, HLSL or GLSL, none for
  `ShaderTarget.spirv`) and `offsets`; `wgsl` still reads the WGSL.
- **Hashed alpha is anchored on the world.** `surface.glsl` and
  `depth_predraw.frag` share `HashedAlphaNoise`, which takes the scene's
  origin out of the cutoff, so a shift of the origin keeps every speck, and
  replaces `fract(sin(…) · 43758)` with a `sin`-free hash that every GPU
  computes alike. Hashed surfaces draw a different pattern than before.
- **Lambert's opaque stage declares no metallic-roughness sampler.**
  `F3D_NO_METALLIC_ROUGHNESS_MAP` leaves it out, since a declared but
  unread sampler was dropped by Metal's compiler while its reflection still
  listed the slot.

- **Depends on `flutter3d_foundation` instead of the plugin API**, for the
  exceptions its refusals extend.

- **`sky_physical` absorbs by ozone**, from the amount in `v_stars.w`, and
  documents `v_sun.w` as the sunlight on the luminance scale.
- **A spot's falloff is squared** in `surface.glsl`, `contributor_lights.glsl`
  and `volumetric_fog.frag`, as `KHR_lights_punctual`'s reference is.
- **Breaking: a WebGL section that will not read throws
  `BundleSectionFormatException`**, a `Flutter3dFormatException`, where
  `decodeWebGlSection` threw the SDK's `FormatException`;
  `decodeSectionJson` reads a section's JSON the same way for the WebGPU
  backend.

- **`internal.dart`**: the stage bindings, the uniform block layouts and the
  typed blocks the renderer and the four backends read, as a library of
  their own rather than `src/` imports. For engine backends; not covered by
  semver for applications.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kComputeShaders` is `computeShaders`,
  `kCubeDimension` is `cubeDimension`, `kFragmentGroup` is `fragmentGroup`,
  `kGlslang` is `glslangExecutable`, `kMaxInterStageVariables` is
  `maxInterStageVariables`, `kNaga` is `nagaExecutable`, `kRequiredShaders`
  is `requiredShaders`, `kSectionVersion` is `sectionVersion`,
  `kTwoDimensional` is `twoDimensional`, `kVertexGroup` is `vertexGroup`.
  The values are the same; `dart fix` carries the renames.
- **Breaking: the generated uniform tables are not API.**
  `typed_blocks.dart`, `uniform_blocks.dart` and `stage_bindings.dart` moved
  under `lib/src`: they are the engine's and its backends' own, and a
  change to a shader is no longer a major release.

- **The translator's refusals are exceptions, named as such.**
  `GlslTranslateException`, `WgslPrepareException`, `WgslCompileException` and
  `WgslSectionException` (called `*Error` earlier in this cycle) extend
  `Flutter3dFormatException` from `flutter3d_plugin_api`. A shader the
  translator cannot read is something a correct program meets, and `*Error` is
  kept for programmer mistakes.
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

- **`WriteDebugView` draws nine more views and a wipe between two.**
  `FragInfo.debug_view` now carries the right view, the wipe's column in
  pixels, the left view and the draw's identity; the composite's
  `lens.y` says which sides of the wipe hold display values.

- **The lit models have opaque variants and a depth pre-draw — `A1.2`.**
  `PbrOpaque`, `PbrLayeredOpaque`, `BlinnPhongOpaque`, `LambertOpaque`,
  `ToonOpaque` and `UnlitOpaque` are the six models with `F3D_OPAQUE`
  defined, which leaves the alpha cut's `discard` out of `ReadSurface`;
  `DepthPredraw` makes the cut and a level of detail's share of a
  cross-fade in depth only. A hundred and five entry points, and
  `PredrawInfoBlock` for the new block. The four simple models moved into
  `lib/` headers so each variant is the same text.

- **The sun's shadow map may keep its depth the other way round — `A2.8`.**
  `lib/shadow_storage.glsl` turns it back for every reader and takes the
  bias's floor at a fragment's own depth; `FragInfo.shadow_params.y`, which
  nothing read, carries the mode.

- **The sky draws at the depth its vertices give** — the far plane less a
  hair, or nought reversed — instead of a constant in the stage.

- **Material stages run their colour arithmetic at mediump — `A1.1`.**
  The twelve lit stages define `F3D_MEDIUMP`; a few functions whose numbers
  are colours and factors (`F_Schlick`, `SrgbToLinear`, the octahedral
  encode, the map reads) run at mediump on a phone, and everything carrying
  a position, a coordinate, a depth, light or noise stays highp.
  `shaders/PRECISION.md` is the contract. Desktop GPUs compute at full
  precision whatever the qualifier, so no desktop golden moves.

- **`SplatSortCount`, `SplatSortScan` and `SplatSortScatter`**, the compute
  stages of the GPU splat sort (`H11`): a digit count per tile of 256
  keys, a scan of the counts in one workgroup, and a stable scatter whose
  last pass writes six indices a splat. A computing backend may leave them
  out, and the software rasteriser does.

- **`OutlineMask` and `HighContrast`**, the stages of
  `RenderSettings.highContrast`: a marked node's ring colour, drawn through
  the velocity vertex stages and dropped behind the surface buffer, and the
  look over the finished frame.

- **`CausticSurface`, `CausticPhotonVertex` and `CausticPhoton`**, the stages
  of `ShadowSettings.caustics`; `ShadowTransmittance` stops a caster's light
  when its photons are followed.
- `ShadowTransmittance` reads the material's base colour map, and neither it
  nor the stored transmittance is held to one; `ShadowFactor` reads up to
  four, so a caster can brighten as well as darken.

- **`ShadowTransmittance`**, the stage a see-through caster is drawn into the
  sun's atlas with (`ShadowSettings.translucentCasters`), and
  `light_transmittance` in `surface.glsl`, which `ShadowFactor` sets and the
  light loop multiplies the sun by.

- **A masked cutoff above one is drawn as coverage** — `P7`: `ReadSurface`
  keeps the fragment and sharpens its alpha over a pixel with `fwidth`. A
  plain cutoff leaves the surviving fragment's alpha at one.

- **`FogInfo.projection`, `Orthographic`, `TowardsEye`** — `P7`: the lit
  models, the planar reflection's Fresnel and `EyeDistance` ask whether the
  camera is orthographic. `light_shafts.frag` starts its march on the eye's
  plane.

- **`FragInfo.debug_view` and `WriteDebugView`** in `surface.glsl` — `P6`:
  every lit model asks it before writing its light. NaN is found by
  comparison, because `impellerc`'s GLSL ES output has no bit casts.
  `CompositeInfo.lens` y and z say whether a debug view is on and where it
  starts.

- **`LensFlare`**, with the `LensFlareInfo` block, and a `lens` member
  appended to `CompositeInfo` for the distortion.

- **Three stages for SMAA 1x**: `SmaaEdges`, `SmaaWeights` and `SmaaBlend`,
  with the `SmaaInfo` block. A bundle must answer to them; the renderer falls
  back to FXAA when one does not.

**A decal stage.** `post/decal.frag` (`Decal`) paints up to sixteen
projected boxes, reading four pictures, over the point the surface buffer
names under each pixel. It writes a factor and a term for two blends, the
albedo swapped under the light the albedo buffer lets it read back, and the
colour an unlit surface and an emissive decal add.

**Two stages for `P4`.** `lighting/planar_reflection.frag` lays a mirrored
picture over a reflector's surface, read by the fragment's place in its view
and weighted by Schlick's Fresnel; it declares no surface buffer, as
`xray.frag` does not. `post/render_texture_encode.frag` turns a camera's
light into the sRGB bytes a material's map is read as, turning the rows over
where the backend draws its first row at the bottom. Both are in the bundle,
in `requiredShaders` and in `stageBindings`, `uniformBlocks` and
`typed_blocks.dart`.

**`SkyPhysical` and `SkyPhysicalVertex`**, the physical sky: single
scattering by molecules and haze marched per pixel, sixteen samples along the
view and eight towards the sun from each, the disc and the stars dimmed by the
air, and the ground below the horizon. The air travels on the vertices, as the
gradient's preset does.

**`ApplyFog` integrates a height fog.** `FogInfo.eye.w` carries the falloff
and `FogInfo.fog.w` the density at the eye; a falloff of nought takes the old
path unchanged.

**The WebGL2 and WebGPU translators live here now, behind
`translate.dart` and `compile.dart`.** `flutter3d_build`'s material step has
to translate a project's materials from a hook process that cannot resolve a
package declaring the Flutter SDK, and `flutter3d_webgl` and
`flutter3d_webgpu` both declare one. None of the moved files ever needed the
SDK. `translate.dart` holds the pure parts: `translateGlsl` and
`resolveIncludes`, `prepareStage`, and the writers for both sections.
`compile.dart` adds the parts that need a machine: `loadShaders` (which now
takes `from:`, and whose `ShaderSet` carries the `root` it read),
`compileStage` through glslang and naga, and `bundleVaryingLocations`, which
used to be private to `pack_wgsl_section.dart`. The barrel exports neither,
so an application carries no compiler.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.2+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2`, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.2

**A PCSS tap allows for the receiver's own slope.** `ShadowFactor` in
`lib/shadow.glsl` compared every tap of the soft-shadow kernel with the one
bias the centre was given, and a lit slope's own depth, now in the sun's map
since `flutter3d_core` 0.8.2 records both faces, rose past it a few texels
up the slope: at a 75° slope under a sun of 0.2 rad, 9% of the slope came
out self-shadowed. Each tap now adds the depth the receiver's plane gains
over its distance from the centre, beyond the reach the normal offset
already covers, and the same slope is fully lit. The blocker search and the
filter both use it.

The comment on the direct-light energy compensation in `lib/pbr.glsl` names
its source, Turquin 2019.

## 0.8.1

**A contact shadow resolve stage.** `post/contact_shadow_resolve.frag`
averages a 4×4 window of the contact shadow buffer, offsets -2 to +1 on both
axes, so every phase of the march's 4×4 Bayer dither is counted exactly once.
Each tap weighs less the further its depth is from the centre's, so the
average stops at silhouettes, and sky taps are skipped. It is in the bundle
and in `stageBindings`, `uniformBlocks` and `typed_blocks.dart`.

**The sun's flat normal offset is held to a texel of its cascade.**
`ShadowFactor` in `lib/shadow.glsl` took `ShadowSettings.normalOffset` whole,
two centimetres by default, on top of what the 3×3 kernel needs. Under a low
sun a step along the normal is nearly all sideways across the map, and in a
sharp near cascade two centimetres is several texels: a sheet folded a
centimetre or two over itself was lit through its upper layer along the
crest. Shadow edges move by about a pixel.

## 0.8.0

The stages behind `flutter3d_core` 0.8.0; its CHANGELOG says what each effect
does and what it costs. Every stage that existed in 0.7.4 draws the same
picture under the settings it had, apart from the corrections listed first.
What a caller of these sources and tables sees:

* **The bundle describes itself.** `stageBindings`, in
  `package:flutter3d_shaders/stage_bindings.dart`: what every stage keeps
  once compiled, the blocks and samplers a draw must bind and may bind.
  `uniform_blocks.dart` gives each stage's block layouts (member offsets,
  lengths, element counts and types, per stage, since one block name can be
  wider in one stage than another), and `typed_blocks.dart` a class per block
  with one preallocated array per member, extending `UniformBlock`, for
  `PassEncoder.bindBlock`. All three are generated from the compiler's own
  reflection by `flutter3d_impeller/tool/stage_bindings.dart`, and a test
  holds them to a fresh compile. `FakeBackend` takes `stageBindings` so a
  renderer's binds are checked against the real bundle on the VM. For the
  block classes the package now depends on `flutter3d_hardware`.
* **Compute stages have a manifest of their own**,
  `shaders/flutter3d.compute.json`, which neither impellerc nor the WebGL2
  generator reads. `kComputeShaders` lists it; `PrefixSum` is the first
  stage.
* **Screen patterns count rows from the top.** `lib/frag_coord.glsl` and
  `lib/frag_coord_info.glsl` (the `FragCoordInfo` block) give full-screen
  passes the target's orientation, and lit stages read it from `FragInfo`.
  The dither, grain, march jitter and point-shadow rotation were upside down
  on WebGL2.
* **`pbr.frag` is `lib/pbr.glsl` with nothing defined**, and compiles to what
  it did. `pbr_layered.frag` is the same file with `F3D_LAYERED`: IOR,
  specular, clearcoat, sheen, anisotropy, transmission, volume, dispersion and
  iridescence, factors in a `LayerInfo` block that also carries a 2x3
  transform per map, read through `MapUv`. The coat map packs coat, coat
  roughness, transmission and thickness; the sheen map is its sixteenth
  sampler. Both metal-rough stages integrate a rectangle light by LTC
  (`lib/ltc.glsl`, `F3D_LTC`) and take the EON diffuse lobe when
  `FragInfo.ambient_sky.w` asks.
* **`lib/shadow.glsl`**: near cascades carry their own converted bias
  (`FragInfo.shadow_bias`, `ShaftInfo.bias`), PCF taps stay in their tile,
  the soft directional search and filter are sixteen Vogel taps sized in
  metres, and a negative softness in `ambient_ground.w` reads EVSM moments
  (`lib/evsm.glsl`) with one tap.
* **`lib/surface.glsl`** reads the irradiance atlas per fragment
  (`lib/irradiance.glsl`) and writes the albedo buffer at location two. The
  light list declarations move to `lib/light_list.glsl`, with the cluster
  lookup, so `lib/contributor_lights.glsl` can share them; the lit stages
  compile to the same code.
* **`lib/blue_noise.glsl`** holds the 4x4 pattern the jittered passes used to
  copy, and the blue-noise slice they read while a temporal resolve runs.
* **`ssao.frag`** gains GTAO and SSIL, chosen by `SsaoInfo.screen.z`, and
  writes four channels; `ssao_blur.frag` smooths all four, and
  `composite.frag` takes occlusion from alpha, adds the indirect light from
  rgb, reads a display transform table and applies local exposure.
  `fxaa.frag` gains the robust contrast-adaptive sharpen.
* **New stages**: `CameraVelocity`, `Velocity` with `VelocityVertex`,
  `VelocitySkinnedVertex` and `VelocityInstancedVertex`, `TemporalResolve`,
  `TemporalAccumulate`, `Reactive`, `ReactiveSprite`, `VelocityTileMax`,
  `VelocityNeighborMax`, `MotionBlur`, `Easu`, `LocalExposure`,
  `LocalExposureBlur`, `VolumetricFog`, `VolumetricFogUpsample`,
  `IrradianceConvolve`, `FieldDecay`, `ShadowCopy`, `EvsmFilter`,
  `DepthPyramid`, `WboitResolve`, `SceneColourCopy`, `PbrLayered`,
  `ImpostorVertex`, `Impostor`, `ParticleSixWay` and `SplatHashed`. Each is in
  `kRequiredShaders`, and every compiled stage stays within WebGL2's 16
  samplers and 12 uniform blocks, which a test holds.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

The stages behind `flutter3d_core` 0.7.4's corrections; its CHANGELOG has the
reasons. What a caller of these sources sees:

* `composite.frag`: AgX linearised and without the extra desaturation; the
  contrast pivot at 0.18; the classic lift; the LUT through sRGB; the dither
  centred. `SrgbToLinear` is new beside `LinearToSrgb`.
* `lib/surface.glsl` and `lib/color.glsl`: a back face reverses its normal
  (`gl_FrontFacing`), for the lit term and the surface buffer.
  `lib/material_maps.glsl` turns the tangent with it.
* `lib/shadow.glsl`: the normal offset adds one cascade texel scaled by the
  slope to the light, and past the last cascade's far plane a point is clamped
  to it, not called lit. `light_shafts.frag` clamps the same way.
* `reflections.frag`: jittered, refined, faded with distance, back faces
  rejected, Schlick's Fresnel, the roughness window 0.05 to 0.25.
* `light_shafts.frag`: single scattering with transmittance and a
  Henyey–Greenstein phase; `ShaftInfo` gains `sun`.
* `bloom_threshold.frag`: Karis's weighted average. `bloom_upsample.frag`:
  `BloomInfo` gains `tint`, the per-level ratio the caller computes, in place
  of the halation it read from `params.w`.
* `depth_of_field.frag`: the reach test that held for every sample, the sky at
  infinity, a spiral turned per pixel.
* `contact_shadow.frag`: jittered steps and a tolerance of two steps' depth.
* `ssao_blur.frag`: the depth weight relative to the centre's depth.

## 0.7.1

* **Stages that read no light list declare none.** `F3D_NO_LIGHT_LIST` leaves
  the block and its texture out of `lib/surface.glsl`, and `unlit.frag` and
  `xray.frag` set it. Their compiled Metal functions had dropped both while
  the reflection still listed them with no index, which is what the renderer
  bound on 0.7.0. `object_id.frag` and the two point-shadow distance stages
  set `F3D_NO_FOG` for the same reason: they declared a fog block they never
  read, which on Vulkan collides with the vertex stage's binding.

Its `flutter3d_*` dependencies ask for `^0.7.1`.

## 0.7.0

* **Not a Flutter package any more.** The pubspec carried `flutter: sdk` and
  `flutter_test` since the split from `flutter3d_impeller`, and nothing needed
  either: `kRequiredShaders` is a plain `const` list and `manifest_test.dart`
  uses `test` and `expect`, which `package:test` gives. This was the one edge
  through which `flutter3d_conformance`, and every backend's
  `conformance_test.dart` with it, resolved the Flutter SDK.
* **The shadow pass no longer declares a block it never reads.**
  `shadow_depth.frag` includes `lib/color.glsl` for its varyings and got
  `FogInfo` with them. On Vulkan the descriptors of both stages merge into one
  set layout, and a fragment stage whose only block is that one lands on the
  vertex stage's first binding. A Galaxy A55 refused the pipeline with
  `ErrorUnknown` and the process died inside the driver a few passes later.
  `#define F3D_NO_FOG` before the include leaves the block out and turns
  `EyeDistance`, `ViewDepth` and `ApplyFog` into stubs, so a caller reads the
  same either way.
* **Ten new entry points in `kRequiredShaders` and the manifest.** `Fxaa`,
  `SsaoBlur`, `ContactShadow`, `LightShafts`, `DepthOfField` and
  `ViewportShade` under `post/`; `ShadowDepthMasked`, `ShadowDistanceMasked`
  and `Splat` under `lighting/`; and one vertex stage, `PolylineVertex`. A
  bundle built against 0.6.0 is missing all ten, and the conformance suite's
  name check says which. The two masked shadow stages are separate stages and
  not a branch in the plain ones, so a caster that is not cut out keeps a
  pipeline with no sampler in it.
* **`post/composite.frag` has five tone curves, a colour table and a three-way
  grade.** `TonemapBy` selects among the neutral curve, `TonemapAces`,
  `TonemapAgx`, `TonemapReinhard` and `TonemapAgxFull`; the neutral one is
  numbered 1 so that a scene recorded against the old on/off flag reads the
  same. `SampleLut` reads `lut_texture`, a strip of N slices of N by N, after
  the grade and before the vignette, and a strength of zero branches past the
  sample. Lift, gamma and gain are a colour each. Grain moved to after the
  sRGB encode, beside the dither: before it, `max(color, 0.0)` clipped the
  negative half and 0.08 of grain on black encoded to 56 of 255. The stage
  also declares `contact_shadow_texture`.
* **`lib/surface.glsl` reads lights past the eighth.** `kMaxLights` is still 8
  and `kExtraLights` is 24. The extra ones come from `light_list_texture`, four
  texels a light, addressed through the new `LightListInfo` block, and carry no
  shadow: `LightHasShadow` is `index < kMaxLights`. The four light arrays in
  `FragInfo` did not widen, so no offset in that block moved. The same file
  gains `RectangleFormFactor` and `RectangleClosestPoint` for a rectangular
  area light, and the hashed alpha mode, which rides in `material2.x` below
  -1.5.
* **`lib/shadow.glsl` can widen an edge with the distance to the caster.** A
  radius above zero searches for the blocker on the five points of
  `kShadowDisc` and filters with five more at a radius taken from how far away
  it was. The number rides in `ambient_ground.w`. Zero is the 3x3 kernel 0.6.0
  had and is what the engine sends by default.
* `post/bloom_upsample.frag` tints its wide levels and leaves the core the
  colour of the highlight.
* The archive carries a skill for a coding agent,
  `skills/flutter3d-shaders-one-copy/`, about the manifest as the contract and
  the three rules the sources are written under. `dart run skills@ get`
  installs it.

## 0.6.0

* **Six samples taken under a branch ask for a mip level by name.** `texture`
  derives its level from the difference between neighbouring invocations, and
  that difference is only defined where all four invocations of a quad arrive
  together. Five files were taking a sample where they do not: the cascade
  search returns early, the light loop skips a light facing away, the reflection
  march breaks when a ray leaves the frame, the ambient-occlusion loop
  `continue`s past a sample outside it. A WGSL backend refuses exactly that,
  which is how they were found. Four of the five — `shadow.glsl`,
  `surface.glsl`, `reflections.frag`, `ssao.frag` — now call
  `textureLod(..., 0.0)` at six call sites.
* **Not a picture change on any backend, and that is the point.** Every texture
  involved is a render target with a single level — the cascade atlas, the two
  point-shadow atlases, the surface buffer, the scene colour — so level zero is
  the level the derivative was selecting anyway. Naming it costs nothing and
  removes the undefined behaviour rather than papering over it.
* **The normal map is the one that could not be pinned, so it was hoisted
  instead.** `ApplyNormalMap` samples before the degenerate-tangent test rather
  than under it. That map really is mipped — read at full resolution on a
  surface turned away from the camera it is the widest disagreement there has
  ever been between backends — so forcing level zero would have changed the
  picture. The sample now happens above the branch, reads the same texel the
  branch would have read, and pays for one unused fetch in the rare case.
* Nothing was added to or removed from the header set, and no entry point
  changed name, so a bundle built against 0.5.2 answers to the same list.

## 0.5.2

* **Every texture read under a branch names its level or moves above the
  branch.** WGSL will only derive a mip level where all four invocations of a
  quad agree to be, and six lit and screen-space stages sampled under a
  condition that does not promise it — a light the surface faces away from, a
  cascade that misses the fragment, a ray already off the frame, a tangent too
  degenerate to build a frame from. The cascade atlas, both point-shadow
  atlases, the surface buffer and the scene colour are single-level render
  targets, so `lib/shadow.glsl`, `lib/surface.glsl`, `post/reflections.frag`
  and `post/ssao.frag` read them with `textureLod` at level zero — the level
  the derivative was choosing anyway. `lib/material_maps.glsl` does the
  opposite, because a normal map's mip chain is real and pinning it would blur
  or sharpen the picture: the sample moves above the degenerate-tangent test
  instead. Nothing any backend draws changes.
* **`lib/morph.glsl`: a vertex moved towards the shapes its mesh carries.**
  Deltas in an `r32g32b32a32Float` texture — one column a vertex, three rows a
  target — read by `gl_VertexIndex` and blended by up to eight weights. A
  texture rather than vertex attributes because the layout here is structural:
  the `in` declarations of `mesh.vert` *are* the layout, and deltas as
  attributes would mean a second vertex shader for each lighting model.
* `lib/morph_instanced.glsl`, included by `mesh_instanced.vert` alone: the same
  blend with each instance's weights, read by `gl_InstanceIndex` from a texture
  of one row a slot. A file of its own because a sampler declared in
  `lib/morph.glsl` would be declared on all four mesh vertex stages and bound
  by every draw for ever; the deltas are worth that and a second sampler three
  stages can never use is not. `ApplyMorph`'s delta read is split out as
  `AddMorphTarget` so both paths reach a texel through the same three lines.
* Read with `texture()` at texel centres rather than `texelFetch`, and handed
  the texel size in the uniform rather than asking `textureSize`: impellerc
  aborts on `texelFetch` in a vertex stage.
* `mesh.vert`, `mesh_skinned.vert`, `mesh_instanced.vert` and
  `mesh_lightmapped.vert` all morph before their transform — the skinned one in
  the rest pose first, the instanced one before the instance matrix, since the
  deltas are in the mesh's own space and a batch shares its mesh.
* A probe pair, `probe/vertex_texture.vert` and `.frag`, which passes what the
  *vertex* stage sampled through to the fragment stage. It is how the
  conformance suite asks whether a backend can do this at all.

## 0.5.1

**The surface buffer's alpha changes meaning, and `FogInfo` gains a member.**
Breaking for anything that declares that block or reads that channel. It goes
out as a patch because nothing outside this repository has taken a dependency
on 0.5.0 yet; the entry says what it is rather than what the number implies.

* **`frag_surface.a` holds the depth along the view axis in world metres**,
  where it held `gl_FragCoord.z`. The attachment is `r16g16b16a16Float` on
  every backend, and a window depth spends nearly the whole of `[0, 1]` on the
  first few metres — past twenty, one half-float step is wider than half a
  metre, so a wall at twenty and one at twenty and a half stored the same
  number. Both passes that read this buffer decide occlusion by subtracting two
  of them, and the rounding decided whole bands of the frame: vertical stripes
  along the lines of equal depth, on both GPU backends, in every scene with a
  wall in it. `WriteSurfaceGeometry` and the new `ViewDepth` beside
  `EyeDistance` carry the reasoning.
* **`FogInfo` gains `vec4 forward`**, the camera's world-space direction, which
  is what a fragment needs to compute that depth. A custom lit shader that
  declares this block must declare the member: the engine binds it, and a
  backend that checks its bindings refuses one the shader does not have. The
  three particle stages declare the block without it on purpose — a particle
  writes no surface buffer — and are bound without it.
* **`SsaoInfo` and `ReflectionInfo` gain `vec4 forward` beside `camera`.**
  Reconstructing a point from the stored depth is now a ray crossed with a
  plane, and both ends of the pixel's ray are unprojected rather than one end
  and the camera position: an orthographic camera's rays are parallel and meet
  nowhere, so the cheaper version is right on a perspective camera and wrong on
  every isometric scene. `reflections.frag` takes its view vector from that ray
  as well.

## 0.5.0

* No API change. Released with the set.

## 0.4.2

* **`Luminance`**: the lit scene's log luminance at low resolution, sixteen
  taps per texel, encoded in eight bits over sixteen stops from minus ten —
  what an exposure meter reads back. `LuminanceInfo.params` carries the
  footprint and the two ends of the encoding.
* **`ObjectId`**: every mesh drawn again through its own vertex stage with a
  fragment stage that writes the id in `IdInfo.id` as three bytes, into a
  single attachment, so one pixel read back says which node is under the
  cursor. `kRequiredShaders` names both. The stage samples
  `base_color_texture` and discards under the cutoff in `IdInfo.mask` — the
  material's alpha cutoff, negative when it is not masked, beside the tint's
  alpha — so what the scene pass throws away is thrown away here as well and
  a pick through a hole answers with what is behind it.
* **`Xray`**, a seventh lighting entry point: `unlit.frag` with
  `F3D_NO_SURFACE_BUFFER` defined, so it declares no second output at all.
  The x-ray stage draws its mark and its silhouette with it. Drawn unlit they
  wrote the surface buffer — the silhouette wherever its `greater` test
  passed, which is where the marked node is *behind* what the depth buffer
  holds — so a hidden node's normal, roughness and depth landed on top of the
  surface in front of it, and every screen-space effect reads that buffer as
  the nearest surface. `kRequiredShaders` names the new entry point.
* **`ProbePrefilter`**, a full-screen fragment stage that writes one face of
  one level of a reflection probe: the captured cube convolved by the
  roughness of the level, with the fixed spiral of taps and the cosine-power
  lobe `EnvironmentMap.prefilter` uses on the host, and a one-tap copy for
  the mirror level. `kRequiredShaders` names it.

## 0.4.1

* **`MeshLightmappedVertex`**, a fourth vertex stage: the standard layout
  with `color.xy` read as the vertex's place in a lightmap and the tint held
  at white. Every mesh stage now carries a `v_lightmap_uv` varying, and the
  lit models sample `lightmap_texture` (RGBM, `rgb × a × 8`) beside their
  ambient. `kRequiredShaders` names the new stage.

## 0.4.0

* No changes of its own; the version moves with the workspace, whose sibling
  constraints name a single release. The README's closing section now says
  what the engine around this package is.

## 0.3.0

* The physical model samples a prefiltered environment, and the composite pass
  applies a look.

## 0.2.0

* Cascaded directional shadows, spot shadows, screen-space ambient occlusion, a
  procedural sky and two-colour ambient light.
* The shared header split so a stage declares only the uniform blocks it reads:
  a block a shader declares but never reads is reflected at a non-zero size and
  binding it is a native crash.

## 0.1.0

* The engine's shader sources in GLSL, shared by every backend so that no two
  of them can drift, with `kRequiredShaders` naming the entry points a bundle
  must answer to.
