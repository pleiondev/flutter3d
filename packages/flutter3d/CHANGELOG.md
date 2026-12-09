## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.
- **The crossings to the foundation's new values.** `toLogicalPoint`,
  `toLogicalSize` and `toLogicalRect` take Flutter's `Offset`, `Size` and
  `Rect` into `LogicalPoint`, `LogicalSize` and `LogicalRect`, and `toOffset`,
  `toSize` and `toRect` bring them back; `ValueSignal.asListenable` hands an
  engine signal to a widget and `ValueListenable.asSignal` the other way. The
  five types are re-exported.
- **`DeviceCaches` and `DeviceCacheLine` are exported**, beside
  `DeviceExtension`: what a backend publishes about its caches, which
  `Renderer.memoryReport` lists under `MemoryCategory.caches`.


## 1.0.0-rc.3

- **A model's instanced node draws in one call.** `ModelAsset.instantiate`
  builds an `InstancedMeshNode` for each surface of a node with
  `ModelNode.instances` (glTF's `EXT_mesh_gpu_instancing`), a copy at each
  placement, where it built one `MeshNode` and drew a single copy. A
  skinned surface stays one copy.
- **The glTF extension readers are exported**: `GltfExtensionReader`,
  `GltfExtensionReaders`, `GltfExtensionReadContext`,
  `GltfExtensionTarget` and `builtInGltfExtensions`, which
  `ModelDecoders` and `ModelLoadRequest` now name.
- **Breaking: `ModelInstance`'s constructor is the engine's.** It took
  the asset's parts, the material slots and the node extras, the inside
  of how `instantiate` tracks an instance, so no state could ever be
  added to it. An application gets its instances from
  `ModelAsset.instantiate` as before; a test of code that takes one makes
  a bare instance with `ModelInstance.forTesting(root:, nodes:, meshes:,
  skeletons:, player:)`.
- **`ResourceOverflow` and `RenderProgramOverflow` are exported**, so code
  that reads `FrameResult.overflows` or reports from a render program
  names them through this package.
- **Every layer texture, when asked.** `ModelAsset.fromDocument(
  layerTextures: true)` and `LayerImages(layerTextures: true)` draw a
  surface with a clear coat normal map, an anisotropy texture or specular
  textures through `LightingModel.pbrLayeredFull`, the three uploaded
  beside the coat and sheen maps (the specular pair packed into one). Off
  by default, and such a surface draws with `pbrLayered` as before.
- **A model's edges are drawn with it.** `ModelAsset.fromDocument`
  uploads `ModelDocument.lines` once, and every instance draws each
  through a `LineSetNode` under the node that carries it, in its
  material's colour, one pixel across as glTF draws them;
  `ModelInstance.lines` lists them so a viewer can widen them or draw them
  in metres. `LineSetNode.sharing` is the node an instance gets: its own
  width over the asset's buffer. `DrawRange`, `LineSetNode` and
  `ModelLines` are exported.
- **The facade shows what the core gained.** `LightShadow`,
  `TextureColorSpace`, `AssetLoadState`, `AssetLoadTransition` and
  `PhotoAlpha` are exported.
- **`ModelImageLight` and `BackdropFit`** are exported.
- **The rest of what the core gained in rc.3 is exported too:**
  `OrthographicFit`; `DepthOfFieldQuality`, `ReflectionDebugView` and
  `SmaaSettings`; the spring and look goals (`SpringBoneGoal`,
  `SpringJoint`, `SpringCollider`, `LookAtGoal`, `LookJoint`); and the
  diagnostics a person reaches for while a frame is wrong
  (`ValueTracer`, `ValueTrace`, `ValueFinding`, `ValueFault`,
  `ValueRange`, `UncheckedResource`, `ShaderReflection`,
  `MaterialReflection`, `DepthConflictProbe`, `DepthPrecision`,
  `CoplanarOverlapFinder`, `CoplanarOverlap`, `CoplanarSurface`).
- **A model path can name the hub.** `loadModelAsset` and
  `loadModelByPath` read `hub:<uuid>@<n>` as a `HubAssetSource`, so
  `Model3D(source: 'hub:…')` and a level's `asset` load a hub model with
  no generated file.
- **The golden passes no longer need the screen.** In a golden run the
  example never activates and keeps its window off screen, draws its
  frames on its own timer, and `tool/golden.sh` reports a scene that stops
  drawing as STALL within 30 s (Impeller) or 2 min (CPU). A pipeline the
  device refuses now fails its scene with the refusal sentence instead of
  passing.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a pick leads back to the file.**
`ModelInstance.indexOf`, `extrasOf` and `materialNamed` are new, and the
`vector_math` types the engine's signatures name are exported. No public
signature names a record (`drawn:` takes `DrawnPart`s), `bindMaterial`
and `loadMaterial` report through `onIssue`, `FrameGraphError` is
`FrameGraphException`, `RenderView` is `CameraView`, and the placement
types are no longer re-exported. `dart fix` and `migrate` rewrite every
one.

- **Breaking: the facade is the application's surface.** It re-exported
  the renderer-extension, backend and build-tool side too. These are
  imported from `flutter3d_hardware`: `decodeMaterialSection`,
  `dispatchIndirectArguments`, `drawIndexedIndirectArguments`,
  `encodeMaterialSection`, `hardwareFormats`, `indexWindow`,
  `IndexWindow`, `MipChain`, `PipelineStatistic`, `readbackFormats`,
  `readbackRegionOf`, `SharedBuffer`, `SharedTexture`, `SharingException`,
  `SharingMode`, `ViewPass`, `ViewPasses`. These from `flutter3d_core` (or
  `flutter3d_foundation` for the expression syntax): `describeMaterial`,
  `emitMaterialFragment`, `evaluateMaterial`, `ExpressionCodec`,
  `ExpressionSyntax`, `lowerMaterialCompute`, `MaterialComputeKernel`,
  `MaterialComputePlacement`, `MaterialSortIds`, `MaterialSurfaceValues`,
  `MaterialSyntaxException`, `MaterialVariant`,
  `MaterialVersionException`, `parseExpression`, `parseMaterial`,
  `specializeMaterial`; and the offline encoders `averageCacheMissRatio`,
  `buildIdentityLut`, `defaultVertexCacheSize`, `encodeAstc4x4`,
  `encodeBc1`, `encodeBc3`, `encodeCompressedPng`, `encodeEtc2Rgb8`,
  `inflate`, `optimizeTriangleOrder`, `optimizeVertexCache`,
  `optimizeVertexFetch`, `payloadBits`, `sortPackedKeys`,
  `splatGpuSortLimit`, `splatShC0`, `splatVerticesPerSplat`,
  `textureBytes`, `VkFormat`, `writeKtx2`, `writeKtx2WithMips`. Every type
  a kept signature names stays, `GraphicsDevice`'s whole vocabulary among
  them. `migrate` adds the import and the dependency.
- **Breaking: `SceneRegistry` is no longer re-exported.** It is the
  core's own bookkeeping, through which a node joins its scene on attach;
  add a node with `Scene.add` or `SceneNode.add`.
- **`OcclusionAffects` is exported**, for `RenderMaterial.occlusionAffects`:
  an occlusion map baked as the sun's visibility takes `direct` and
  leaves the ambient, the environment and the lightmap alone. A material
  loaded from `.fmat` keeps the value.
- **A pick leads back to the file.** `ModelInstance.indexOf(node)` gives
  the asset node a node or a mesh under it stands for, and `extrasOf(node)`
  that node's glTF `extras`; `materialNamed(name)` finds the material the
  instance wears by name, its own copy when materials are not shared. A
  loaded model's `MorphState` carries its targets' names.
- **Breaking: no public signature names a record.** `ModelInstance`'s
  `drawn:` takes `DrawnPart`s (new), each a mesh node and the part it was
  built from, where it took `(MeshNode, ModelPart)` pairs, and
  `bindSurfaceMaterial`'s `layerImages:` takes a `LayerImages` (new) of
  the device and the decoder, where it took a record of the two. A record
  never gains a field; a class can. `DrawnView` is re-exported, what
  `FrameHistory.endFrame` takes.
- **Breaking: `bindMaterial` and `loadMaterial` tell `onIssue`.** They
  filled a `List<String>? warnings`; they take an `IssueSink? onIssue`, as
  the rest of the engine does. `warnings: list` is `onIssue: (issue) =>
  list.add(issue.message)`, which the migration writes.
- **Breaking: `FrameGraphError` is `FrameGraphException`**, re-exported
  from `flutter3d_core` under its new name: a graph that cannot compile is
  a `PluginException`, not an `Error`. `dart fix` renames every use.
- **The `vector_math` types the engine's signatures name are exported**:
  `Matrix4`, `Aabb3` and `Frustum` join `Matrix3`, `Quaternion` and the
  vectors, so a game writes a node's matrix without importing
  `vector_math` itself. `Matrix4` is the single-precision one the engine
  uploads, a different class from the one `widgets.dart` exports: a file
  that imports both hides Flutter's (`flutter3d_lints` points at the
  import and offers the fix), and `toEngine()` and `toFlutter()` cross
  between the two where a `Transform` widget meets a node.
- **`MaterialComputePlacement` is re-exported**, what
  `MaterialComputeKernel.place` answers.
- **Every loader is handed what the engine's plugins brought.**
  `loadMaterialDocument`, `loadMaterial`, `loadModelAsset`,
  `loadModelByPath` and `ModelWardrobe.load` take `lightingModels:` (the
  renderer's table), so a file drawn with a plugin's lit model reads as
  that model, and one whose plugin is not installed is refused naming it;
  `bindMaterial`, `loadMaterial` and `ModelAsset.fromDocument` take
  `codecs:` (`ModelDecoders.textureCodecs`), so an image in a plugin's
  format is decoded by its codec before the engine's own.
  `pluginMaterialAssetFor` is where the build hook wrote a plugin
  material's stages.
- **`f3dMaxSectionEntryBytes` is exported**, beside `f3dVendorKindStart`:
  the largest `.f3d` directory entry a reader accepts.
- **The HAL's new names are exported**: `ClearColor`, `ClearColorKind`,
  `DeviceError`, `DeviceErrorKind`, `DeviceRequest`, `PassViewport`,
  `PowerPreference`, `PrimitiveTypeFeatures` and `IndexTypeFeatures`, which
  the types this package already exported now name.
- **Breaking: `RenderView` is `CameraView`.** `RenderView` and
  `RenderViewSettings` changed with it. `package:flutter/rendering.dart`
  exports a `RenderView` too, the root of a render tree, so a file importing
  both had to hide one. `RenderViewSettings` is `CameraViewSettings` and
  `FrameView.ofRenderView` is `FrameView.ofCameraView`; `dart fix` renames
  them.
- **Breaking: the placement types are no longer re-exported.**
  `ComputeExecutor`, `ComputeExecutors` and `ComputePlacement` are the
  hardware layer's and the backends' own: where compute runs is decided
  there, and nothing a game or a plugin writes names it. `ComputeSite`
  (new here), what a compute step is told, is re-exported in their place.

## 1.0.0-rc.1

- **The plugin and matter exceptions are exported**
  (`ConstraintCycleException`, `FormatRegistrationException`,
  `PluginFormatException`, `MaterialFormatException`,
  `MaterialRegistrationException`, `UnknownMaterialException`,
  `GeoOriginFormatException`, `WorldPropertiesFormatException`), with the
  engine's own catalog `Materials` and `ExternalIdSpace`.
- **What the guides name and the bases' own implementations are
  exported.** `lowerMaterialCompute` and `MaterialComputeKernel` (a
  material's `compute` stage, beside `parseMaterial`), `RenderStepAddon`
  and `LightingModelAddon` (how a post step or a lit model is shipped),
  `exportToF3d`, `modelFormats`, `optimizeVertexCache`,
  `SizedImageDecoder`, `parseExpression` with `ExpressionSyntax` and
  `ExpressionCodec`, `FrameDrawn` and `FramePassSkipped` beside
  `FrameHeld`, the material updates (`MaterialRenameUpdate`,
  `MaterialScaleUpdate`, `MaterialRemoveUpdate`), `ModelOrthographicCamera`,
  `HostSkinningHook` and `LinearBlendSkinning`, `ImmediateTextureSource`,
  `InMemoryDeviceClassMemory`, the plugin changes (`PluginEnabled`,
  `PluginDisabled`, `PluginsReordered`), the component codecs
  (`InPlaceCodec`, `WorldPositionCodec`, `ComponentRestoreContext`), the
  registries a host hands a plugin (`DataSectionRegistry` with
  `DataSection` and its four request types, `FormatRegistry`,
  `VmExtensions`, `VmExtensionHandler`), the property laws
  (`ConstantLaw`, `FormulaLaw`, `TableLaw`, `LawInput`), the sharing and
  multiview handles (`SharedTexture`, `SharedBuffer`, `SharingMode`,
  `SharingException`, `ViewPass`, `ViewPasses`), `PipelineStatistic`,
  the indirect argument writers and `hardwareFormats`.
- **The format exceptions thrown from exported API are exported**:
  `UnitFormatException`, `UnitMismatchException`,
  `DocumentFormatException`, `ExpressionSyntaxException`,
  `MaterialVersionException`, `AnimationPointerFormatException`, so a
  caller catches each by name and not only as `Flutter3dFormatException`.
- **`RenderStepContext` is exported**, what a render step's `isOn` and
  `switchOff` are handed: the settings, and the frame's views, device and
  quality.
- **The extensions on exported types are exported with them.**
  `BundledMaterialLooks`, `SceneRegistry` and the hardware layer's
  `TextureFormatInfo`, `TextureFormatCompression` (with `TextureBlockLayout`
  and `TextureSampleKind`), `BlendFactorInfo`, `PassStateApply` and
  `BindUniformBlockObject`, whose members a caller of the type reads as its
  own.
- **`Delivered` and `LoopContext` are exported beside `EventHandler` and
  `LoopSystem`**, with the other types the exported API names only in a
  typedef or a generic argument (the plugin manifest's `PluginDependency`,
  `PluginPermission` and `VersionRange`, `ShaderDiagnostic`, the kernel
  language's `ComputeKernel` family, and more).
- **A model load reports its progress and can be called off.**
  `loadModelAsset`, `loadModelByPath` and `loadMaterialDocument` take
  `read:`, an `AssetRead` with a progress listener and a cancel signal;
  `AssetRead`, `AssetProgress`, `AssetCancel` and `AssetByteRange` are
  exported here.
- **Breaking: `ModelWardrobe.onDressed` takes a `ModelDressed`** (new: the
  instance and the key), where it took the two as parameters. `migrate`
  wraps an old function.
- **The facade exports every type its API names.** `Registration`,
  `RenderAnchor`, `FrameGraphBuilder`, `ShadowProducerContext`,
  `SettingsSlot`, `LodPolicy`, `SkinningHook`, `ComputeStep`, `SrgbColor`,
  `PluginScope`, the material AST's visitors and the rest of what a hook,
  a render node or a field upload is written in come with this import, from
  `flutter3d_core`, `flutter3d_hardware`, `flutter3d_foundation`,
  `flutter3d_plugin_api`, `flutter3d_fields` and `flutter3d_matter`.
- **Breaking: `ImpostorPart` is a class** with the same `card`, `albedo`
  and `normalDepth`, so an impostor can later carry more maps.
- **`Decoders.withMaterialDecoders` takes `decoders:` by name**, so a
  later option can sit beside it.
- **Breaking: a material decoder takes one context per call.**
  `MaterialDecoder.handles` takes a `MaterialProbe` (new: the file's name
  and bytes) and `decode` a `MaterialDecodeContext` (new: the bytes and the
  file's name), so a minor can hand a decoder more without breaking one
  written against 1.0. The model decoder's and writer's contexts
  (`ModelProbe`, `ModelDecodeContext`, `ModelWriteContext`) are exported
  here too.
- **A material file is lifted to its material's version on load.**
  `bindMaterial` and `loadMaterial` take `programs:`, the material-language
  materials by name; when the model a `.fmat` is drawn with is one of them,
  the parameters it sets are carried from its `materialVersion` (1 when it
  names none) through the program's `updates`, as the level loader already
  did. A value the program no longer has is left out, and a file from a
  newer version keeps its values; each is a warning.
- **The facade exports `Severity` and `RigidPose`**, and `LightType` from
  `flutter3d_foundation`, where it was the core's.
- **Breaking: the facade exports `ExpressionType`, not `MaterialType`.**
  `MaterialType` is also Flutter's, and a first game imports material
  beside this package with no `hide`.
- **Exports `WebDecodeWorker`**, so a web application starts the browser's
  decode worker (`WebDecodeWorker.use`) from the one import it loads models
  through.
- **Exports the model hub's client types**: `HubAssetSource` from the core,
  and `HubReference`, `HubReferenceFormatException`, `HubCachePolicy`,
  `HubRefusal` and `HubRefusedException` from `flutter3d_hub`, by name.
- **Exports `FrameWindow`**, the window of a larger frame a view can be
  drawn as (`RenderViewSettings.window`).
- **`PipelineRefusedException`, `PipelineRefusalReason`, `PipelineRefusals` and
  `FramePipelineRefused` are exported**: a pipeline the device will not
  build is skipped and told once on `FrameResult.pipelineRefusals`, rather
  than failing every frame.
- **Breaking: `SynchronousBufferReadback` is not exported.** The stalling
  read is a test's or a tool's, so it comes from
  `package:flutter3d_hardware/testing.dart`, as in `flutter3d_hardware`.
- **`UnsupportedCapabilityException` comes from `flutter3d_foundation`**, where it
  moved; this library exports it as before.

- **Breaking: a missing asset is an `AssetNotFoundException`.**
  `BundleAssetSource.read` and the files a model names through it throw one
  naming the key, with the platform's `FlutterError` message as its `cause`,
  where the `FlutterError` itself came through; `loadModelAsset` throws one
  for a generated model it cannot find outside debug mode or on the web,
  where it threw a `StateError`. Catch `AssetNotFoundException`, or the
  engine's root `Flutter3dException`.
- **`AssetNotFoundException` and `ShaderCompileException` are exported**
  with the other exceptions from `flutter3d_foundation`.

- **Breaking: the simulation, the physics and the audio are not re-exported.**
  `EngineLoop`, `EntityDef`, `InputState`, `Level`, `LevelCollision`,
  `LevelFormatException`, `LevelMaterial`, `Collider`, `CollisionWorld`,
  `RigidDynamics`, `AudioEmitter`, `AudioListener`, `AudioScene`, `SoundBank`
  and `SoundDef` are `flutter3d_game`'s facade now, or imported from their own
  packages, and this package no longer depends on `flutter3d_sim`,
  `flutter3d_physics` or `flutter3d_audio_core`. `OriginShifted` and
  `RenderAnchor` are the plugin API's and imported from there. The
  foundation's value types (`LinearColor`, `WorldPosition`, their crossings
  and the exception roots) are re-exported from `flutter3d_foundation` itself,
  by name, where they came through the core and the plugin API.

- **`liquidMeshes`, `LiquidLayerMesh`, `jetMesh` and `particleMesh` are
  no longer re-exported**: they moved from `flutter3d_core` to
  `flutter3d_effects`, which draws the physics' liquids. New in 1.0, so no
  0.8 code calls them.
- **Breaking: `linearFromSrgb` is gone.** It made a `Vector4` vertex
  colour; every vertex-colour call takes a `LinearColor` now, and
  `LinearColor.fromSrgb(r, g, b)` is the same decoded colour.
- **`ShadowTechnique`, `ShadowKernel` and `ShadowPrefilter` are
  exported**, with the rest of the shadow settings.
- **Breaking: a material file nobody claims throws `FmatFormatException`**,
  where `loadMaterialDocument` threw the SDK's `FormatException`.

- **Breaking: the facade follows the HAL and the core** — the device
  exceptions `DeviceResourceException`, `DeviceUnavailableException` and
  `PanoramaFormatException` and the `SynchronousBufferReadback` mixin are
  exported, and `DeviceCapabilityForwarders` is not, being gone.
- **Breaking: `ModelAsset.release(device)` is `dispose()`**, the one verb
  for ending what holds GPU memory. The asset remembers the device it was
  uploaded to; a second call does nothing, and `isDisposed` says whether it
  ran. `dart fix` carries the call.
- **A first game reaches the simulation, physics and audio through this
  import.** `flutter3d` re-exports `Level`, `LevelCollision`,
  `LevelMaterial`, `LevelFormatException`, `EntityDef`, `EngineLoop` and
  `InputState` from `flutter3d_sim`, `CollisionWorld`, `Collider` and
  `RigidDynamics` from `flutter3d_physics`, `AudioScene`, `AudioListener`,
  `AudioEmitter`, `SoundBank` and `SoundDef` from `flutter3d_audio_core`, and
  vector_math's `Vector2`, `Vector3`, `Vector4`, `Quaternion` and `Matrix3`
  (not its `Colors`, which is Flutter's name). A file that declares one of
  these names itself now hides it from this import.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `DebugDrawOptions` is `DebugDrawSettings`, `RenderTargetSpec` is
  `RenderTargetDescriptor`, `RenderViewOptions` is `RenderViewSettings`,
  `SamplerOptions` is `SamplerDescriptor`, `VertexLayoutSpec` is
  `VertexLayoutDescriptor`. Every settings class is `final` with a `const`
  constructor and a `copyWith` over every field; a nullable field is reset
  with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kDefaultVertexCacheSize` is
  `defaultVertexCacheSize`, `kF3dVendorKindStart` is `f3dVendorKindStart`,
  `kImpostorGrid` is `impostorGrid`, `kPayloadBits` is `payloadBits`,
  `kRootMotionExtra` is `rootMotionExtra`, `kSplatGpuSortLimit` is
  `splatGpuSortLimit`, `kSplatShC0` is `splatShC0`,
  `kSplatVerticesPerSplat` is `splatVerticesPerSplat`. The values are the
  same; `dart fix` carries the renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `ModelSwap.complete` is `isComplete`. `dart fix` carries the renames.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `SkyColour` is `SkyColor`, `specialiseMaterial` is
  `specializeMaterial`, `SplatColourSpace` is `SplatColorSpace`. Only the
  Dart names changed: a file keeps the keys it was written with, and `dart
  fix` carries the renames.
- **Breaking: the facade follows the core.** `RenderMaterial`, `LocalRay`,
  `AnimationPose`, `RenderFrame`, `FrameContext`, `RenderViewSettings`,
  `DeviceRegistry`, `WorldPosition`, `WorldRay`, `LinearColor` and the
  vector crossings are shown; the internals the core no longer exports are
  not. `parity_scene.dart` is gone (the engine's own test fixture), and so
  is `assetDeviceClass`: pass `deviceClass` to `loadModelAsset` and
  `loadModelByPath`. `MaterialDecoder` is an `abstract base class`.

- **The core's format exceptions are re-exported.** `GltfFormatException`,
  `FmatFormatException`, `CubeLutFormatException`, `ImageFormatException`,
  `FrameCaptureFormatException`, `AnimationGraphFormatException`,
  `FbxFormatException`, `MeshoptFormatException` and
  `MaterialBundleException` are what the readers this package shows now
  throw, so a game catches them with one import; `coreFormats`,
  `F3dExtraSection`, `F3dSectionFlags` and `f3dVendorKindStart` come along.
  See `flutter3d_core`'s notes for what changed in the readers.
- **`LinearColor` from a Flutter `Color` and back.** `color.toLinear()`
  decodes through the exact sRGB curve (a Display P3 colour goes through
  extended sRGB, so nothing is clipped) and `linear.toColor()` encodes. The
  foundation types, `Flutter3dException` with its families, `WorldPosition`
  and `LinearColor`, are re-exported from here.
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

- **The facade re-exports the new debugging types**: `DebugViewKind`,
  `DebugWipeSide`, `CaptureThumbnail`, `MemoryReport`, `MemoryEntry` and
  `MemoryCategory`.

- **`toReversedDepth` and `withDepthPlanes` are exported** with the rest of
  the projection helpers — `A2.8`–`A2.10`; the depth convention, the fitted
  near plane and the infinite far plane are in `flutter3d_core`'s notes.

- **`Decoders`: material decoders beside the model ones, for plugins.** It
  extends `ModelDecoders` with `addMaterialDecoder`, so an application that
  draws hands the plugin host one registry and a plugin finds it as either
  type. `withMaterialDecoders` puts a call's own decoders before the
  registered ones. `loadModelByPath` takes the registry as `decoders:` and
  reads a path whose scheme a plugin registered through that plugin's
  source; without it nothing changes.

- **`loadModelAsset` takes `decoders:` too.** A source path whose scheme a
  plugin registered is read through that plugin's source, and every request
  it makes, the debug fallback to `assets_src/` included, carries the
  registered decoders after its own. `loadModelByPath` hands its registry on
  for an `assets_src/` path, where it used to drop it. Without the argument
  nothing changes.

- **Breaking: `flutter3d.dart` re-exports `flutter3d_core` and
  `flutter3d_hardware` by name.** The lists hold what applications, examples
  and tests reach through this import, the types those names are written in,
  and what the guides name. Format internals (`F3dSection`, the KTX2 field
  tables, `f3dVersion`), the material language's syntax tree
  (`MaterialExpression` and its nodes), the block encoders
  (`encodeEtc2Rgb8Block`), splat and shadow bookkeeping
  (`ShadowSlotAllocator`, `sortSplatKeys`) and the backend registries
  (`BindUniformBlockObject`, `LayeredShaderLibrary`) are no longer
  re-exported; they are still public in `flutter3d_core` and
  `flutter3d_hardware`. A name added to either becomes this package's API only
  by being added to the list.

- **`RenderAnchor` and `RendererSteps` are on the list.** They are how an
  application or a plugin places a pass of its own at one of the engine's
  anchors and adds a render step of its own; see `flutter3d_core`.

- **A test that a low caster keeps its shadow far from the camera,
  against a computed truth.** `test/far_cascade_shadow_test.dart` works out
  where a box's shadow lies on a plane by casting rays to the sun, and
  holds the software backend's frame to it: most of the true shadow drawn,
  and no lit floor darkened past the edge's texels. It is the guard on
  `flutter3d_core`'s per-cascade bias.

- **Listed for the web.** The engine ran in the browser through
  `flutter3d_webgl`, but pub.dev listed it without the web, because pub.dev
  decides by imports and `loadModelAsset` imported `dart:io` to name
  `FileSystemException`. It now asks `flutter3d_core`'s `isMissingFile`
  instead, which is the same test natively and false in the browser. The
  pubspec declares all six platforms.

- **`generatedMaterialPathFor`**: where the build hook writes a `.f3dmat`'s
  compiled bundle, `flutter3d_generated/<same path>.f3dshaders`.

- **`ModelInstance.adopt` draws a new version of a model in the nodes an
  instance already has.** Surfaces are matched by the name of the node that
  draws them and their place there; each matched `MeshNode` takes the new
  mesh and material and the nodes stay, with their transforms, animation and
  children. `ModelSwap` reports what matched, what the new version dropped
  (left drawn as it was) and what it added (needs instantiating again).
- `bindMaterial` takes a `name` for the bound material, the file's own by
  default; a level passes the name its surfaces use.

- **`defaultImageDecoder` decodes a large image at the size it will be
  used.** It is a `SizedImageDecoder` now: `maxDimension` goes to `dart:ui`'s
  target size, so the full-size pixels are never made. Every existing call
  is unchanged.

- **Generated assets are revalidated with the server on the web.**
  `loadRevalidatedAsset` and `loadRevalidatedAssetString` fetch with
  `cache: 'no-cache'` (or a content hash in the URL), so a bundle cached from
  an older deploy is never paired with newer code; `BundleAssetSource` uses
  them for every `isGeneratedAsset`. `loadShaderBundleAsset` and
  `loadShaderBundleBytes` rethrow a bundle refused as stale as a
  `ShaderBundleException` naming the file (`asset`) and what to do (`advice`),
  and on the web reload the page once to fetch code and bundle from the same
  build, with `refreshing` set while it goes. Natively these
  are `rootBundle` reads.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.3+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.3

* **`ModelWardrobe` puts models on nodes made before they arrived.** A game
  builds its craft from primitives to play at once and loads model files
  behind them; the wardrobe loads a `ModelLook` per key (file, length,
  standing or centred, an offset), dresses every node recorded with
  `dress` as its model arrives, fitted through `instantiateFitted`, and
  drops a node with `forget`. `onDressed` sees each instance, for a game
  that recolours part of it. A file that fails leaves its primitives. River
  Sortie and Meteor Yard each had this written out by hand, three maps and
  a load loop apiece.
* **`Renderer.releaseMeshAfterFrame`**, through `flutter3d_core`.

* **`ModelAsset.instantiateFitted` places a model at a length, not a
  scale.** Free models arrive in whatever unit their author used: of the
  two jets one River Sortie loads, one is about a metre long and the other
  nine hundred units. The method scales a model uniformly so one axis of
  its bounds, z by default, is the length asked for, and centres it on the
  parent, or stands it on the parent with `onGround`. Two demos did this
  by hand, line for line the same.
* **Vertex colours are linear, and `linearFromSrgb` gets a picked colour
  there**, with `MeshData.withColor` to paint a whole mesh, through
  `flutter3d_core`, which this library re-exports.
* **`Renderer.releaseTextureAfterFrame`, and a `renderPost` that gives its
  bloom chain back**, through `flutter3d_core`.

## 0.8.2

* **A sunlit room's inside corners stop leaking light, and a slope under a
  low sun stops shadowing itself**, through `flutter3d_core` 0.8.2, which
  this library re-exports. The sun records both faces of its casters, by
  `ShadowSettings.directionalCasterFaces`; a scene that set `casterFaces`
  for the sun sets that instead. Upgrade the backend with it.

It asks for `^0.8.2` of `flutter3d_core`, `flutter3d_shaders` and
`flutter3d_cpu`.

## 0.8.1

* **Contact shadows without TAA and folded cloth under a low sun are drawn
  right**, through `flutter3d_core` 0.8.1, which this library re-exports:
  the contact shadow's dither no longer shows as a comb when no temporal
  resolve runs, and the sun no longer reaches a layer through the one folded
  over it. Upgrade the backend with it.

It asks for `^0.8.1` of `flutter3d_core`, `flutter3d_shaders` and
`flutter3d_cpu`.

## 0.8.0

* **The renderer's changes arrive through `flutter3d_core` 0.8.0**, which this
  library re-exports, and its changelog has them whole. Some change what an
  application sees without asking: glTF `baseColorFactor` is read as linear,
  so a factor of 0.5 no longer draws as 0.21; a frame with a transmissive draw
  renders without MSAA; glass shows the clear colour where no sky is drawn
  behind it, where it used to show the environment; and
  `SplatContributor.cloud` is a getter. Upgrade the backend you draw with
  (`flutter3d_impeller`, `flutter3d_webgl`, `flutter3d_webgpu` or
  `flutter3d_cpu`) to 0.8.0 alongside it: the renderer draws with stages only
  their 0.8.0 tables have.
* **A model can change its look by name.** A glTF file's
  `KHR_materials_variants` used to be refused when required and ignored
  otherwise. `ModelAsset.variants` lists the names, and
  `ModelInstance.selectVariant(name)` dresses every part in that variant's
  material, or in its default with null; it returns false and changes nothing
  for a name the file does not have, and `ModelInstance.variant` says which is
  worn. Switching changes which material each mesh node points at, so two
  instances sharing materials can wear two variants at once. `ModelAsset`
  binds every variant's material at upload, so their textures are on the
  device before the first switch.
* **A clip can animate a material or a light.** `KHR_animation_pointer` tracks
  on a material's base colour, emissive strength, roughness, metallic or
  texture offset, and on a light's colour or intensity, play through
  `ModelInstance.pointerTargets`. `ModelAsset.materials` keeps each bound
  material by its index in the file, which is how a pointer names it. With
  shared materials, the default, a material track moves every instance that
  wears it; instantiate with `shareMaterials: false` for instances that
  animate on their own. Instantiating creates no lights, so
  `ModelInstance.bindLight(index, light)` hands a track the light you placed.
* **Material layers are drawn.** Clearcoat, index of refraction, specular,
  sheen, anisotropy, transmission, volume, dispersion and iridescence are read
  by `flutter3d_core`, and binding a material packs their textures: the coat,
  its roughness, transmission and thickness into one coat map, and the sheen's
  colour and roughness into a sheen map. `bindSurfaceMaterial` takes
  `layerImages`, the device and a decoder, for that; `ModelAsset` and
  `bindMaterial` pass it for you, decoding each image once. A material gets
  the layered model, `LightingModel.pbrLayered`, only when a layer changes its
  shading, so a plain metal-rough material draws with `Pbr` as before. The
  specular textures, the coat's normal map, the anisotropy texture and the
  iridescence textures are kept for export and not drawn, and the loader says
  so in its warnings.
* **Each map of a material reads through its own texture transform.** A
  material whose maps named different `KHR_texture_transform`s drew
  untransformed with a warning, and a clip moving a texture offset moved
  nothing. `ModelAsset` now keeps such a material's transforms at the sampler
  (`transformsAtSampler` on `bindSurfaceMaterial`, filling
  `Material.textureTransforms`) and draws it with the layered model. The
  common case, one transform shared by every map, is still baked into the
  mesh's coordinates and costs nothing. A warning remains only for a material
  another model draws, which has no matrices to read them through.
* **A distant node can become a card that turns to the eye.** A model
  converted with `convert --impostor` ends a node's levels of detail with an
  impostor: a card and two atlases of the node seen from 64 directions.
  `ModelAsset.impostors` holds each one's uploaded `ImpostorPart` (the card,
  the albedo atlas and the normal-depth atlas), uploaded once however many
  instances stand in the scene, and `instantiate` puts an `ImpostorNode` at
  the end of the node's `LodGroup`. A card is one draw and casts no shadow. If
  the atlases do not decode, the warning says so and the levels end at the
  coarsest mesh, where they used to lose the chain and draw the full mesh at
  every distance.
* **A phone can read the model cut for a phone.** A build whose manifest names
  `classes:` writes `model.phone.f3d`, `model.web.f3d` and
  `model.desktop.f3d`. `loadModelAsset` takes `deviceClass` and reads that
  class's file first and the single `.f3d` when there is none, at the cost of
  one missed read. `assetDeviceClass`, set once from a `DeviceClassPicker` on
  the loading screen, is the class every loader reads as when its caller names
  none. Null, the default, reads exactly what 0.7 read.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

**Asks for `flutter3d_core` ^0.7.4.** Nothing in this package changed. The
renderer in core 0.7.4 binds uniforms that only the 0.7.4 shaders declare, so
upgrade the backend you draw with (`flutter3d_impeller`, `flutter3d_webgl`,
`flutter3d_webgpu` or `flutter3d_cpu`) to 0.7.4 alongside it: a 0.7.3 backend
refuses the first bloom frame.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

* **Breaking. The engine is `flutter3d_core`, and this package is the Flutter
  shell over it.** The scene graph, the render graph, animation, geometry and
  the model formats moved to `flutter3d_core`, published for the first time
  with this release, which resolves with no Flutter SDK (`mcp-03n`). What is
  left here is what names `rootBundle` or `dart:ui`: `ModelAsset`,
  `bindMaterial`, `loadMaterial`, `bindSurfaceMaterial`, `loadMaterialDocument`,
  `BundleAssetSource`, `assetUriResolver`, `defaultImageDecoder`,
  `loadModelAsset` and `loadModelByPath`. This library no longer exports
  geometry and formats libraries of its own. They are
  `package:flutter3d_core/geometry.dart` and
  `package:flutter3d_core/formats.dart`, and they arrive here through the one
  line `export 'package:flutter3d_core/flutter3d_core.dart'`, so a file that
  imports `package:flutter3d/flutter3d.dart` keeps `MeshData`, `CuboidShape`,
  `ModelDocument`, `GltfLoader` and the rest. What does change: every
  `package:flutter3d/src/...` path; this package's dependency list, which
  beside the Flutter SDK is `flutter3d_core`, `flutter3d_hardware` and
  `vector_math`; and what a program with no Flutter SDK imports, which is one
  of the three `flutter3d_core` libraries in place of this package.
  `doc/boundary-0.7.0.md` has the whole list of packages that moved for this
  release.
* **Breaking. `uploadEncodedImage` requires `decodeImage`.** It lives in
  `flutter3d_core`, which cannot call `dart:ui`, so it takes an `ImageDecoder`
  that answers an `Rgba8Image`. `defaultImageDecoder` in this package is the
  `dart:ui` decode the function used to make itself, and `ModelAsset` and
  `bindMaterial` default to it, so a caller of those two changes nothing. A
  direct caller adds `decodeImage: defaultImageDecoder`.
* **Breaking. `GraphicsDevice.present` is gone.** It was the one member of
  `flutter3d_hardware`, which this library re-exports, that returned a Flutter
  `Widget`. A frame is shown with `presentFrame(device, frame)` from
  `flutter3d_app`, and `SceneSurface` there takes it as an argument. A class
  that implements `GraphicsDevice` also answers three new members,
  `overwriteGeometry`, `overwriteTexture` and `maxColorAttachments`;
  `flutter3d_hardware`'s changelog has both.
* **Breaking for an exhaustive `switch`.** Three enums gained a value:
  `LightType.area`, `MaterialAlphaMode.hashed` and `ModelFormat.stl`.
  `SceneNode.visible` is a getter and a setter where it was a field; code that
  reads and assigns it compiles as it did.
* **An atlas-packed model samples its own corner of the atlas.** `ModelAsset`
  moves the texture coordinates of each surface it uploads by the
  `KHR_texture_transform` its material's textures share. The extension was
  decoded and read by nothing, so a model whose materials had been packed into
  one image drew every surface with the whole image on it, and said so only in
  a warning. One mesh drawn with two such materials is uploaded once for each.
  The document is not changed, so writing it out again does not apply the
  transform twice. A material whose textures name different transforms still
  draws untransformed and is still a warning. The modeller's own viewport does
  not do this yet: it draws from the project, which keeps the transform with
  the material.
* **A model answers to the name a person actually gave it.**
  `loadModelAsset('assets_src/models/chair.glb')` (`ap-11`) reads the build
  hook's own converted `.f3d` instead of the source, because that is what
  every build after the first `dart run flutter3d_build:init` (`ap-10`)
  actually ships. Missing it means two different things on purpose: in
  debug it decodes the source directly and warns once per path rather than
  once per call; outside debug it is a `StateError` naming
  `flutter3d_build:init`, since a release build shipped without its own
  hook running is a real problem, not something to paper over silently.
  Web has no fallback — no `dart:io` there — so a missing generated file
  is the release error in every build mode on that platform. There is one
  generated file per source and no variant to pick between: a build for one
  platform carries that platform's family, and a project that ships to several
  from one build cooks `universal`, which the upload turns into whatever the
  device samples.
* **`loadModelByPath`, for a path somebody else wrote.** A level document
  names its models by path, and a project halfway onto the pipeline has both
  kinds: a source under `assets_src/` goes through `loadModelAsset`, and any
  other path is read from the bundle as it stands — handing
  `assets/models/pickup.glb` to `loadModelAsset` would ask for a converted
  file nobody asked the hook to write.
* **`bindSurfaceMaterial`, and a material that names its lighting model.** The
  conversion from a decoded `SurfaceMaterial` to a drawable `Material` came out
  of `ModelAsset` and is a public function with two callers. It and
  `bindMaterial` prefer `SurfaceMaterial.lightingModel`, one of the six models
  by shader name, over the older unlit flag. `.fmat` carries the field; glTF,
  OBJ and `.f3d` do not (`mat-04`).
* **A model's levels of detail pick themselves.** `ModelNode.lods` is read from
  `.f3d` and from glTF's `MSFT_lod`, and instantiating a `ModelAsset` builds a
  `LodGroup` for a node that has them when the base and every level are one
  surface each. A node split across materials at any level draws through the
  ordinary path at full detail.
* **The rest of this list is `flutter3d_core`'s, reached through this
  library.** Its `CHANGELOG.md` has each of these with its names and its
  measurements; what follows is one entry per area.
* **The frame reports on itself and answers to pass names.**
  `FrameResult.passes` with a time, draws, triangles and pipeline switches per
  pass, `skipped` with a `PassSkip` reason, `antiAliasing`, `triangles`,
  `instances` and `batchedDraws`; `RenderSettings.disabledPasses` against the
  published `passOrder`; `Renderer.planFrame`, `captureNextFrame` with a
  `FrameCapture` of what every pass wrote, `contributionBetween`,
  `FullscreenEffect` for a caller's own post pass and `renderPost` over a
  buffer from outside. `drawCalls` now counts the shadow map and the bloom
  chain, which it never had.
* **Culling and frame cost.** Box culling in place of spheres, a `SceneBvh`
  that refits when a scene only moved, `SceneNode.subtreeBounds`, shadow
  casters culled per cascade and per cube face, a directional shadow pass
  cached while nothing changed, `RenderSettings.batchIdenticalDraws`,
  `renderScale` with `AdaptiveScale`, and `Renderer.releaseTransientTargets`.
  The forty-four golden scenes did not move.
* **Light and shadow.** Up to thirty-two lights on one draw, the last
  twenty-four without shadows, `lightFadeBand`, `LightNode.channels` against
  `SceneNode.lightChannels`, `LightType.area`, `Photometric`, masked shadow
  casters, `ShadowSettings.directionalLightRadius` for a penumbra that widens
  with distance, `ContactShadowSettings`, `IrradianceField` for one bounce of
  diffuse light, and shadow atlases that own their depth buffer, which fixes a
  crash and a silently wrong shadow map on Impeller's Vulkan backend.
* **The composite and the passes around it.** `TonemapCurve` with five curves,
  `LookSettings.lut`, `lift`, `gamma`, `gain`, `whiteBalance`, `tint` and
  `dither`, `AntiAliasSettings` with FXAA and `sharpen`, a depth-aware blur for
  ambient occlusion, `BloomSettings.referenceHeight` and `halation`,
  `DepthOfFieldSettings`, `LightShaftSettings`, `AutoExposureSettings.perView`,
  and `ViewportShadingSettings` for normals, clay, outline and curvature. Each
  is off or an identity by default.
* **Materials and what is drawn.** `LightingModel.vertexShaderName`,
  `MaterialAlphaMode.hashed`, a material source language behind
  `parseMaterial`, `buildPolyline` with `Material.polyline`, Gaussian splats
  through `parseSplatPly` and `SplatContributor`, `MeshOverlay` for a modeller's
  edges, handles and face wash, and `DebugDrawOptions.skeletons`.
* **Cameras, animation and picking.** `OffAxisProjection`, `TiledProjection`,
  `RenderSettings.forStereo()`, an `OrbitController` with an orthographic
  height and `animateTo`, `FreeLook`; `Pose`, `SkinBlend`, `TwoBoneIk` and
  `FabrikIk` with no scene behind them, `AnimationPlayer.rootMotionDelta` and
  additive layers; a `Raycaster` that hits a skinned mesh where its pose puts
  it, `TriangleBvh`, `screenBoundsOfBox` and
  `DeviceMesh.overwriteVertices`.
* **Formats.** Draco, `EXT_meshopt_compression`, UASTC and supercompressed
  KTX2 are read, and STL is read and written. `GltfWriter` writes a GLB with
  its rig, lights and cameras, and with `compressGeometry` measured 3.60 times
  smaller. `ObjWriter`, `UsdzWriter` for geometry, `ExportReport`, BC1, BC3,
  ETC2 and ASTC encoders, a `universal` cooked texture the upload transcodes
  for the device, a Radiance `.hdr` reader with `EnvironmentMap.fromPanorama`,
  and PNG and JPEG decoders that need no `dart:ui`.

## 0.6.0

* **The engine's own code is unchanged, and the version moves anyway.** Every
  file under `lib/` is byte for byte what 0.5.2 put on pub.dev; what moved is
  the demo this package ships beside it, the script that records its reference
  pictures, and two of the pictures. The number follows the whole set so that
  one number names one tree rather than the list of packages that happened to
  change — the publishing order in `ARCHITECTURE.md` §16 is what makes that
  affordable.
* **The demo does not draw a golden until the model has landed.** Everything the
  scene decides — where the point lights stand, where the camera sits, how wide
  the floor is — is decided when the load returns, and a frame drawn before that
  sees every point light stacked at the origin. All the same distance from the
  camera means all the same relevance, so the cube-shadow atlas handed its six
  rows out in the order the lights were added, and then kept them: the allocator
  leaves an incumbent where it is, because moving a row costs a full static
  re-bake. The scene built to test that ranking was pinning scene order instead.
  `_staged` is the gate, held in `build` rather than by awaiting the load, since
  awaiting it still leaves one frame of an unstaged scene to go out.
* **Which frame the load lands on was a race, and it was measured rather than
  guessed.** Ten runs of `cube-shadow-many` through WebGPU: in eight the load
  finished between 36 and 61 ms and the first frame arrived at about 90 ms; in
  the other two the load took 169 and 271 ms, four frames went out ahead of it,
  and those two put the teapots 1346 pixels of 172800 away from the other eight
  — two answers rather than a spread, which is what a latched allocation looks
  like. Through WebGL2 the load always lands behind the first frames, which is
  why that backend drew one picture where this one drew two.
* **`cube-shadow-crowded` and `cube-shadow-many` are recorded again**, in this
  package's Impeller set. They now show the rows the ranking chose rather than
  the rows the first frames latched, and compare at zero differing pixels.
* **A web build of the demo picks its browser backend from the URL**, not from a
  define: `?backend=webgpu` beside the scene and the record-or-compare direction
  the page already carries. One dart2js run then serves both backends the way it
  already serves every scene, which is the whole saving of the browser golden
  stand; a define would be a build apiece. A name this build cannot make is
  refused rather than quietly substituted, because a reference set that
  describes the wrong device passes.
* **`tool/golden.sh` builds the application once and launches it once a scene.**
  The scene used to arrive in a `--dart-define`, which is a compile-time input,
  so every scene was a fresh kernel compile filed under a fresh fingerprint
  directory — about 46 MB of `app.dill` apiece, and nothing has ever deleted
  one. Seven hundred and twenty-three of them, sixteen gigabytes, had collected
  in the main checkout by the time anybody measured, and a full pass could no
  longer finish on a machine with a couple of gigabytes free. The scene, the
  direction and the reference directory travel in the process environment now.
  `--no-build` reuses what is already built.
* What none of this changes: the renderer, the loaders, the scene graph and the
  public API are exactly 0.5.2's. A caller upgrading gets the same pictures out
  of the same calls, and the two reference images that moved are this package's
  own test data rather than anything a consumer draws.

## 0.5.2

* **Morph targets are drawn, on the GPU, on all three backends.** A file's
  targets are packed by `MorphTexture` into an `r32g32b32a32Float` texture —
  one column a vertex, three rows a target: positions, normals, tangents —
  uploaded once with the mesh and sampled by the vertex stage. A texture and
  not vertex attributes because the layout here is structural: the `in`
  declarations of `mesh.vert` *are* the layout, one for every model, so deltas
  as attributes would mean a second vertex shader for each of six lighting
  models.
* **`MorphState` holds the weights on the node, not on the geometry**, so two
  copies of one model wear different expressions from one upload — the same
  split a skeleton already has. `MeshNode.morph` is where it lives and
  `MeshNode.morphWeights` is the shortcut for a game putting a face into an
  expression by hand.
* **A weights track reaches it through `MorphSink`**: an optional second list
  on `AnimationPlayer`, index-aligned with the targets it already has. Not a
  fourth setter on `AnimationTarget` — that is an `abstract interface class` in
  a published package and a fourth member breaks every implementer — and a
  weight is not a transform anyway: it belongs to the mesh a node draws, which
  is a distinction glTF keeps too. Answered before the node lookup, so a face
  that never travels still morphs.
* The rest weights a glTF node or mesh names are read, so a model arrives in
  the expression its author gave it. Up to eight targets blend at once; a file
  with more loads with a warning naming what was left out, rather than failing.
* `.f3d` carries the deltas and the weights in two sections of its own rather
  than by widening the mesh and surface records, so a build that predates them
  skips both and reads the same file as a model at rest. The container version
  is unchanged, which is what the section directory was for.
* **Bounds grow with the expression.** `MorphState.reach` tells a node how far
  its weights can put a vertex past the mesh's own box, so a morphed model is
  culled and shadowed against where it is rather than where it was authored.
  Without it a cube whose target slid it twelve metres drew nothing at all —
  the same trap `MeshNode.skinReach` closes for skinning, found the same way.
* A ray still finds the shape *before* the vertex stage moved it, for morphing
  as for skinning: `Raycaster` intersects CPU geometry. Now stated in
  `Raycaster`'s own documentation, with `MorphBlend` named as the way to a
  deformed copy for a caller who needs one. The bounding volumes do follow.
* **A batch can wear a face per copy.** `InstancedMeshNode.setMorphWeights`
  gives one instance its own weights, read in the vertex stage from a texture
  by instance id. Not in the instance record, where it would cost thirty-two
  bytes an instance to every batch in every game that morphs nothing — that
  record's size is part of the instanced vertex layout. The texture's own trade
  is that a weight changed is a texture rebuilt, since a texture is created
  with its contents and never written again, so a crowd whose faces differ
  costs nothing per frame and one whose faces move pays per frame. The rebuild
  happens only when a weight actually changed.
* **A crossfade mixes weights; a layer adds them.** Two different questions and
  two answers. Fading between clips is a transition between whole performances,
  so halfway through it the face is halfway between the two expressions — the
  straight line a translation already takes. A layer is not a transition but a
  second thing happening at once, so a wince goes *on top of* a shout rather
  than instead of half of it, scaled by the layer's own weight and bounded at
  one so that two layers asking for most of a shape reach it instead of
  overshooting. A file whose own track asks for more than one still gets it:
  the ceiling belongs to the sum a layer makes.
* **Animation layers: a clip over part of a skeleton while the base plays over
  all of it.** `AnimationPlayer.layers`, `playLayer` and `AnimationLayer` — an
  upper body that reloads while the legs keep running, a monster that flinches
  without stopping to do it. A crossfade moves the whole skeleton; this moves
  the joints an `AnimationMask` names and leaves the rest alone. Each layer
  carries its own playhead, wrap, speed and weight, with `fadeTo` to ramp the
  weight so a layer does not pop in, and where two layers want one joint the
  later one wins.
* **`AnimationMask`, and `ModelDocument.maskUnder`** to build one from a joint's
  name — every node at or under it. A set of indices rather than a walk up a
  parent chain, because `AnimationTarget` is three setters and no hierarchy on
  purpose: reading a parent would mean the animation layer depending on the
  scene graph, and through it on `dart:ui`, in everything that decodes a glTF
  file. A name the rig does not carry gives an empty mask rather than
  everything — a layer that does nothing rather than one that takes the
  skeleton over.
* Override, not additive: a layer replaces the base's value for the joints it
  covers. A joint the base does not animate takes the layer's value outright,
  which is the rule the crossfade already followed for the same situation —
  there is nothing to blend from.
* No behaviour change without a layer. `apply` now resolves one pose per joint
  and writes once, where it used to blend inside the per-path switch; the first
  test in `animation_layer_test.dart` is the assertion that this moved nothing,
  because a reorganisation that shifted every pose by a hair would have shifted
  every golden in the repository.

## 0.5.1

* **The surface buffer stops storing a depth its format cannot hold.** Its
  alpha held `gl_FragCoord.z` in an `r16g16b16a16Float` attachment, where a
  half-float step past twenty metres is wider than half a metre — so the
  occlusion pass, which decides a tap by subtracting two of those, decided
  whole bands of the frame by rounding and drew vertical stripes along the
  lines of equal depth on both GPU backends. It holds metres along the view
  axis now. See `flutter3d_shaders` 0.5.1 for the shader-side contract, which
  is the breaking half: a custom lit shader declaring `FogInfo` has to declare
  the new `forward` member.
* **`viewAxisOf`**, beside `toDepthRange` and `toFramebufferOrigin`: the
  world-space direction a view-projection looks along, read out of the matrix.
  For the places that have a matrix and no camera node — a frame graph
  contributor, a reflection probe's faces — which now have to agree with the
  scene pass about the axis the buffer's depths are measured along.
* Screen-space occlusion and reflections reconstruct a world point as a ray
  crossed with a plane, unprojecting **both** ends of the pixel's ray. An
  orthographic camera's rays are parallel and meet nowhere, so the shorter
  version was right on a perspective camera and wrong on every isometric scene.

## 0.5.0

**Breaking.** Four callbacks widen, four types open, and nine collections stop
being writable by whoever holds them.

* **`AssetUriResolver`, and `SkyColour`, take one object.** `AssetRequest` and
  `SkyLook` can grow a field; a function type cannot grow a parameter without
  breaking every implementation. `SkyLook` is reused between calls, never held.
* **`AssetSource` is open, and deliberately without a registry.** A game whose
  assets live in an archive or behind a network cache writes its own source and
  passes it. A registry would be empty in the background isolate that does the
  reading — the failure `ModelLoadRequest.decoders` documents — so a source
  travels with the request instead, and must be sendable.
* **`Projection` is open.** Nothing ever switched over it; the matrix maths was
  always polymorphic. A skewed projection for a portal is the case that made
  the point.
* **`Shape`, `DerivedShape`, `ProceduralTexture` and `Projection` are `base`.**
  Extend them, do not implement them, so a member added later is inherited
  rather than missing. Eleven shapes and two procedural textures become `final`
  with them.
* **`ModelNode.joints`, `Skeleton.joints`, `ModelAsset.skins` and a glTF
  asset's buffers are unmodifiable.** They are built by a load and read
  afterwards; a writer now breaks loudly, which is a change that can only be
  made before somebody starts writing.

## 0.4.3

* **`RenderSettings.anisotropy`.** Taps a model's texture samplers may take
  along a foreshortened axis, applied at bind time to every material sampler
  that is trilinear and carries no level of its own, clamped to
  `GraphicsDevice.maxAnisotropy` on the way. One by default, so every
  picture is the bytes it was. A setting rather than a property of the
  asset because glTF has no way to say it: a `sampler` in the file names
  filters and wrap modes and nothing about taps. A level's brushes do not
  come through here — the bridge sizes their sampler to the device at load,
  and the setting leaves a sampler that already asks for taps alone.
  `anisotropic-floor` joins the Impeller and software golden sets, with the
  WebGL reference recorded at merge: the demo's ground under the cube,
  stretched to the horizon, retextured with a checkerboard and its chain
  and seen from just above it. The setting is asserted to be one or more,
  as `SamplerOptions.anisotropy` already was.
* **`Renderer.relinkShaders`: the engine's half of a hot reload.** A
  `LoadedShaderLibrary.refresh` swaps the code behind a stage and keeps the
  handle; a pipeline is a pair of stages linked, and the linked object still
  holds the old code until it is built again. This drops every pipeline the
  renderer linked — materials, shadows, sky, post, debug lines — so the next
  frame links the refreshed stages, at the cost of the first frame.
* **`loaded-shader`**, a golden in the Impeller and software sets: the teapot
  wearing `ExampleStripes`, a look compiled into the example's own bundle
  (`example/shaders/`, built by `example/tool/build_shaders.sh`) and loaded
  from bytes through `GraphicsDevice.loadShaders` before the renderer is
  built. `GoldenScene.shaderBundle` names the asset; the software backend
  draws it from the example's own Dart transcription.
* **Auto exposure.** `RenderSettings.autoExposure` meters the frame: a
  luminance node writes the lit scene's log luminance into a 64×64 eight-bit
  target, `GraphicsDevice.readback` hands the bytes back a frame or two
  later, `ExposureMeter` averages the band between two percentiles of their
  histogram — the brightest fifth, so a dark corridor does not push a torchlit
  wall past white — and `ExposureAdapter` moves the exposure towards the
  answer in stops, at one rate climbing and another falling, between two
  limits. The composite exposes each frame with what the frame before was
  metered at; `FrameResult.exposure` and `Renderer.exposure` say what that
  was. Off by default, since every golden is recorded at the setting's own
  number; `auto-exposure` is the one scene that turns it on. Its Impeller and
  software references are recorded here; the web one is not, because
  `golden_web.sh` holds a fixed port for the whole of its run and so records
  when the branch lands.
* **Picking by pixel.** `Renderer.pickPixel(u, v)` asks the next frame which
  mesh is drawn at a point: that frame draws every visible mesh once more with
  the `ObjectId` stage into a frame-sized target, reads the one pixel back and
  answers with the node whose number came back — null for the clear colour,
  the batch for an instanced batch. Only on a frame somebody asked; otherwise
  the node is inactive and the graph culls it. A frame that fails after the
  question was asked answers it with the failure rather than never.
  `Raycaster` stays for a game, which wants an answer now and needs no frame.
* `FrameResourceIds.luminance` and `FrameResourceIds.objectIds`, both frame
  outputs while their node is active, since their consumer is a readback the
  graph cannot see.
* **A pick through a hole answers with what is seen through it.** A masked
  material — glTF's `MASK` — discards under its cutoff in the scene pass, and
  the id stage now discards the same fragments: it is handed the material's
  texture, cutoff and tint alpha in `IdInfo.mask`, so a click through a
  fence's hole answers with the thing behind the fence rather than the fence.
  Before, the id pass wrote every fragment and picked the plane the hole was
  cut in, which contradicted the one promise picking by pixel makes.
* **A frame that fails to build answers its questions too.** The catch that
  answers a pending `pickPixel` with the frame's failure covered the passes
  but not what came before them — an application node reading a name
  nothing writes fails in the graph's compile, and a question taken off the
  renderer there was on no list anybody would ever finish. Both catches now
  answer it, and the test is a node with a misspelled read.
* **The exposure meter asks once per answer.** A readback in flight is not
  joined by another: the luminance pass still runs every frame, the copy and
  the download behind it are skipped until the last one has landed. On
  flutter_gpu each answer is a `toByteData` off a staging texture, and a
  meter asking every frame kept two or three of those in the air and a
  staging pool to match; an exposure that adapts over seconds cannot tell a
  reading every frame from one every other frame.
* **A device that refuses on the spot costs the question, not the frame.**
  Both readbacks are asked through `Future.sync`, because a refusal is
  synchronous by contract — `readbackRegionOf` throws before a future exists —
  and the backends refuse that way on their own account too: WebGL2 gives no
  fence for a lost context, flutter_gpu throws rather than returning false
  when a copy is turned down. Asked bare, the first of those came out of the
  luminance or the id node and took the whole picture down over a click, and
  the exposure meter's in-flight flag stayed set for ever, so it never asked
  the device again and `debugMeterFailures` stayed at nought — the one number
  that would have said so.
* **A blended surface is picked as though it were opaque**, written down
  rather than left to whichever way the pass fell. Glass, a translucent
  marker, an additive flash answer with themselves and not with what is seen
  through them: `MASK` says "there is nothing here" and is discarded in both
  passes, `BLEND` says "there is something here, faintly", and that is still a
  thing to click on. `Renderer.pickPixel` says so and a software-backend test
  holds it — a red pane at half alpha over a box, the click answering the pane
  while the picture shows the box through it.
* `FrameResult.exposure` defaults to `RenderSettings.defaultExposure` rather
  than to its own copy of the number.
* `example/lib/surface_probe.dart` measures flutter_gpu's `GpuImageSurface`
  against the `asImage()` path `present` uses, and
  `surface_probe_main.dart` runs it the way `conformance_main.dart` runs the
  conformance suite: an application, because Flutter GPU needs Impeller and
  a headless test does not have it. In the example rather than in the
  backend because it reaches flutter_gpu directly, and an instrument is not
  part of a backend's API. It runs the ring twice — as the renderer has it,
  and holding the presented frame back one frame more, which is the promise
  the surface makes and the only version whose texture count compares with
  it — and its allocation control runs over the resize as well, so a pool
  that has not shrunk means the surface kept something rather than that the
  collector had not run. Its report and arithmetic are held by a headless
  test in `example/test`.
* **The ring of finished frames says what its accounting tracks.** The
  callback that returns a frame texture to rotation fires when the
  renderer's own GPU work is done, which is before the compositor has
  sampled the texture; the note at `_ldrFrames` now says so, with what the
  probe measured, what the ring could do about it, and why it has not.
* **X-ray silhouettes.** `RenderSettings.xray` names a layer, and every
  visible node on it is drawn twice more at the end of the scene pass: once
  to mark the stencil where it is visible, with no colour and no depth
  write, and once as a flat unlit colour where it fails the depth test and
  the stencil says no marked node's visible part is there. The stencil is
  what keeps the lit half of a half-hidden monster lit and one monster from
  painting through another; every mark is written before any paint. Both
  draws go through the same node encoder as the lit one, so skinning and
  batches come for free. Nothing is emitted when the mask is zero, the
  device has no stencil, or nothing visible is on the layer — every other
  golden is the bytes it was. `stencil-xray` joins the set on all three
  backends. Neither extra draw writes the surface buffer: they use
  `LightingModel.xray`, which is unlit with its second output compiled away,
  so a silhouette describes no surface to ambient occlusion or reflections —
  and it cannot, since it is drawn precisely where its node is behind
  something else. A software test holds one scene's surface buffer
  byte-identical with silhouettes on and off.
* **Reflection probes.** `ReflectionProbeNode` is the scene seen from a
  point: six views drawn into the faces of a cube through `ColorTarget.face`,
  convolved into a roughness chain on the device through
  `ColorTarget.mipLevel` — the same lobe `EnvironmentMap.prefilter` builds on
  the host, as a full-screen pass per face per level — and read by the
  physical model of the nearest mesh whose `radius` it reaches, one probe per
  object and no blending. A kept probe is drawn once and again on
  `invalidate()`; `refreshFaceEveryFrame` redraws a face a frame after the
  first six. `Scene.probes` is the registry; `probeFaceViewProjection` is the
  camera each face is drawn through, mirrored in x because the cube-map table
  is left-handed, and with y negated as well on a bottom-left backend — a
  half turn there rather than a mirror, so the winding flips on one origin
  and not the other.
  `probe-car` is a golden scene: recorded for Impeller and the software
  rasteriser, and recorded for the web set at the merge, which is when that
  set is written. Not built on a device whose
  `supportsRenderToMip` is false; the material then reads what it read
  before.
* **A probe is read at its own strength.** `ReflectionProbeNode.intensity`,
  one by default, is what the surfaces that read a probe scale it by — not
  `Scene.ambientIntensity`, which the sky environment shares with the flat
  ambient. A probe is the room's light measured, and a crypt whose ambient
  sits at six per cent would otherwise reflect its walls at six per cent. The
  strength travels in the slot the flat ambient already uses, since a draw
  reads one term or the other. `isCaptured` says when every face stands at
  the current generation, so a level can hold its visibility culling until
  its kept probes have seen the whole of it. Measured on the racing demo's
  player car, a rolling probe costs the frame two milliseconds of build on
  Impeller and one in Chrome, and nothing in the raster half.
* **A lightmapped draw reads no probe**, which is the same "one term or the
  other" rule the strength above follows, from the other side. A lightmap
  holds this surface's indirect light per texel; a probe's roughest level is a
  coarser answer to the same question, and the lit models add the lightmap on
  top of the environment rather than choosing — so a crypt wall that took both
  counted the room's bounce twice, once baked and once captured. The walls
  keep the bake, which is finer than a probe can be, and the probe lights what
  the bake does not reach: props, enemies, anything skinned or batched. What a
  wall gives up is its specular lobe, and a rough dielectric's is very nearly
  nothing.
* **One whole cube a frame, across the scene.** A level with a probe in every
  room used to capture all of them on the frame the level appeared —
  four probes is twenty-four views of a level the visibility culler is still
  holding off, inside one frame, at load. Now the first probe that has none
  takes the frame and the rest wait their turn, so a level stands over as many
  frames as it has rooms with a probe and the cost is paid in frames drawn
  without culling rather than in one very long one. A probe waiting its turn
  binds nothing rather than an allocation nobody has drawn into; one whose
  chain is merely stale keeps showing it. A rolling probe's single face is not
  rationed.
* The environment cube is sampled with a linear mip filter, so a roughness
  slides between levels rather than snapping, and so the backend that folds
  the mip filter into minification reads the level the shader named at all.

## 0.4.2

* **Lightmaps.** `MeshNode.lightmapped` picks a vertex stage that reads the
  colour attribute as a place in `Material.lightmap`, and every lit model
  adds `albedo × lightmap` beside its ambient, with a one-texel black bound
  where a material has none so nothing branches and every picture without a
  map is the bytes it was. `lightmapped-room` is a golden in all three sets.
* **KTX2 is read.** A pure-Dart reader for the container, and a port of Basis
  Universal's ETC1S transcoder verified level by level against the encoder's
  own unpack of three real files: mip chains and alpha slices included, run
  on an isolate where there is one. `uploadEncodedImage` sniffs the format
  before `dart:ui` sees the bytes; a Basis file arrives as RGBA8, and a file
  carrying its own BC, ETC2 or ASTC blocks is uploaded as those blocks, chain
  and all, once `GraphicsDevice.supportsTextureFormat` has said the device
  samples them.
* `uploadEncodedImage` takes a `report` callback and says why an image was
  left out — a refused supercompression scheme, a family the device does not
  sample, a size that is not whole blocks. `ModelAsset` and the material
  loader route it into their `warnings`.
* glTF reads `KHR_texture_basisu`: a core `source` wins while it exists, and
  the extension's KTX2 is what a file that ships only that falls back to. The
  extension may be required without the file being refused.
* Still refused by name: UASTC, Zstandard and ZLIB supercompression, texture
  arrays, cube maps, 3D textures.

## 0.4.1

* **A minimal example.** `example/lib/minimal_main.dart` is one sphere and one
  point light in seventy lines, opened through `flutter3d_backend` the way a
  new application would — and `example.md` puts those lines on pub.dev's
  Example tab in place of the full model browser. A smoke test runs the file
  headless through the software fallback, so the claim in its comment is a
  thing CI checks rather than a thing the comment says.

## 0.4.0

* **A pass's scene is lit by its own lights.** `encodeScene` used to encode
  whatever scene it was handed with the *frame's* light buffer, gathered from
  the world at the top of the frame — so a view-model studio's two lights were
  never uploaded, every held weapon drew near-black, and the studio's light
  indices read shadow-atlas rows assigned to the world's torches. A scene
  other than the frame's now gets its own lights gathered into a pass buffer
  and the no-shadow table; the frame's own scene reuses the frame's buffers
  unchanged.
* **Everything the engine creates, something now releases.** `ModelAsset`
  gained `release`, giving meshes and maps back with identity dedup — surfaces
  share meshes, materials share maps, and one image can sit in two slots of
  one material. `Renderer.dispose` releases the window-sized targets and
  drains both frames-in-flight rings instead of leaving them to a collector
  that, on WebGL2, deletes nothing. The texture upload path disposes its
  `ui.Codec`, which had leaked a decoder per decoded image.

## 0.3.0

* **A point light's normal offset is measured in texels, not metres**, which is
  what it was always compensating for: a texel of the shadow map covers a patch
  of surface, records it at one distance, and every fragment in that patch which
  is not the point measured compares against a distance from somewhere else. The
  patch is a solid angle and grows with range, so a flat 2 cm was right close to
  a lamp and a third of what was needed ten metres out. What it looked like: the
  floor under the golden teapot shadowing itself everywhere the lamp reached,
  ending in a straight line where the floor's own edge projects — a straight
  edge across a shadow in a scene with no straight edges in it.
  `pointNormalOffset` now defaults to 1.5 texels.
* **The static cube-shadow bake now redraws when the settings that decide it
  change.** It redrew when a light took another's atlas row and at no other
  time, so `casterFaces`, `depthPadding` and the cube tile size could be set and
  nothing happened — measured on the crypt as two frames identical to the pixel
  under opposite `casterFaces`. `StaticBakeKey` and `shouldBakeStatic` hold the
  rule, and exclude everything the lookup reads: a bias must not cost a re-bake.
* **Six point lights may cast at once, not four.** The crypt hangs six torches,
  so two of them lit their corner and cast nothing — and which two changed as
  the player walked, because the rows go to whatever matters most from where the
  camera is. Two torches side by side behaving differently is what a player
  reads as "the shadows are broken". Affordable only after the line below: at
  the old cube tile the extra rows would have cost 100 MB, and they cost 25.
* **`ShadowSettings.cubeResolution`**, defaulting to 512, so a cube face no
  longer inherits the cascade's tile size. It did, and the atlas is thirty-six
  tiles: a game asking for a 1024 sun was allocating 201 MB per atlas and there
  are two. The golden sets did not move when it changed.
* **The Khronos sample models are no longer this package's assets.** They moved
  to `flutter3d_samples`, a dev dependency here: declared in `flutter.assets`
  they were 4.1 MB in every application that depended on the engine — a third of
  the shooter's web asset payload, none of it ever loaded — and four fifths of
  this package's own archive. The decoder tests read them from disk as before.
* `.fmat`: a material as a file of its own, with `MaterialDecoder` as the
  boundary for formats the engine does not ship. Consulted before the built-in
  reader, so a project can replace it rather than only add to it.
* Image-based lighting: `EnvironmentMap.prefilter` builds a specular chain and
  a diffuse level from a cube map or from sky settings, over a fixed
  golden-angle spiral so two independently written backends agree exactly.
* `LookSettings` in the composite pass: colour grading, vignette, grain and
  chromatic aberration.
* Materials carry a parameter block, numeric parameters and extra texture
  slots, so an application's own shader has somewhere to read from.

## 0.2.0

* Cascaded directional shadows, cube shadows for point and spot lights into an
  atlas, screen-space reflections and ambient occlusion, a sky and two-colour
  ambient light.
* A frame graph that culls the passes a frame does not need, and a frame
  resource ring that returns a target when the GPU says so rather than a fixed
  number of frames later.
* Instancing and CPU-built mip chains, uploaded level by level because no
  backend can be trusted to generate the same ones.
* Written against `flutter3d_hardware` throughout, so the backend is a value a
  caller hands in rather than a compile-time choice.

## 0.1.0

* A CPU geometry layer with no GPU in it: vertex layouts, meshes, and shapes as
  values — surfaces of revolution generate the sphere, cylinder, cone, torus,
  capsule and disc.
* A scene graph whose transforms are held by version counters rather than dirty
  flags, so a stale world matrix is structurally impossible.
* glTF 2.0 / GLB and Wavefront OBJ behind one document abstraction, plus
  `.f3d`, the engine's own container: the teapot loads in 1.1 µs instead of
  4.54 ms, and the two render pixel for pixel.
* Six lighting models, each a pre-built shader; directional shadows, an HDR
  pipeline with tone mapping and bloom, skinning, animation, BVH culling, LOD
  and CPU picking.
