# What the showcase covers

The list of pages, read from the code of the engine (the public `lib/` API of each
package) and not from the headings of a CHANGELOG. **One row is one page.** A row
that says *fold* is shown on the page of another row and has no page of its own. The
`since` column is a hint: the version heading a CHANGELOG entry sits under, or
`unknown` when no entry names it. A page's `evidence` line has to be checked against
the record by hand before the catalog test will accept it. Paths are under
`packages/`.

Sets A to I are the units of parallel work: a worker owns one set's catalog file,
pages and tests, and nothing else. `CL` means that package's `CHANGELOG.md`; `F3D` is
`packages/flutter3d/CHANGELOG.md`, the master record for the renderer, scene,
animation and assets.

**Items that do not exist and must not get a page:** an anisotropic BRDF (the only
anisotropy is texture filtering, `RenderSettings.anisotropy`); retargeting (only a
comment in `pose.dart` mentions it); a real FBX reader (`FbxDecoder` recognises the
format and refuses it with a reason); a separate spot-shadow system (a spot light uses
one face of the point-light cube slot).

The **0.7.0 audit** at the end lists every `## 0.7.0` entry of the CHANGELOGs and the
page that shows it, or the reason none does. The pages it names are checked where
they are declared: `test/catalog_test.dart` holds each page's `since` and evidence to
the CHANGELOG section they quote, and `tool/release_dashboard` reports whether this
audit has been written out. There is no test that reads this file itself.

## Set A: shading (`lib/pages/shading/`)

| id | title | main API | since |
|---|---|---|---|
| lighting-models | The six lighting models | `LightingModel.builtIn`, `Material.lighting` (`formats/lighting_model.dart`); toon and normals are two of the six | F3D 0.1.0 "Six lighting models" |
| pbr-lighting | PBR metal and rough | `Material.metallic/roughness/baseColor/emissive` (`render/material.dart`) | F3D 0.1.0 |
| normal-mapping | Normal maps | `Material.normal`, `normalScale`, `mesh_tangents.dart` | unknown |
| alpha-modes | Alpha modes | `MaterialAlphaMode` opaque/mask/blend/hashed, `alphaCutoff`, `doubleSided` | hashed: F3D 0.7.0 |
| draw-state | Draw order and depth state | `Material.depthWrite/depthCompare/drawBucket`, `RenderSettings.backfaceCulling` | unknown |
| texture-filtering | Anisotropic texture filtering | `RenderSettings.anisotropy`, `GraphicsDevice.maxAnisotropy` (needs mip maps) | F3D 0.4.3 |
| specular-scale | Specular strength | `RenderSettings.specular` | unknown |
| exposure | Manual exposure | `RenderSettings.exposure` | unknown |
| wireframe | Wireframe | `RenderSettings.wireframe`, `FrameResult.wireframeDeclined` (needs wireframe: Impeller only) | unknown |
| draw-batching | Identical-draw batching | `RenderSettings.batchIdenticalDraws`, `FrameResult.batchedDraws` | F3D 0.7.0 |
| punctual-lights | Directional, point and spot lights | `LightNode`, `LightType`, cone angles, `range` | F3D 0.1.0 |
| area-lights | Rectangle area lights | `LightType.area`, width and height | F3D 0.7.0 |
| photometric-units | Lights in lumens and lux | `Photometric.fromLux/fromCandela/fromLumens` | F3D 0.7.0 |
| light-channels | Light channels | `LightNode.channels`, `SceneNode.lightChannels` | F3D 0.7.0 |
| many-lights | Thirty-two lights and the fade band | `RenderSettings.lightFadeBand` (check the real per-draw limits in code before quoting a number) | F3D 0.7.0 |
| ambient-light | Ambient light | `Scene.ambientColor/ambientIntensity` | unknown |
| fmat-files | `.fmat` material files | `readFmat/writeFmat`, `MaterialDocument` (`formats/fmat/`) | F3D 0.3.0 |
| material-language | The material expression language | `parseMaterial`, `evaluateMaterial`, `material_glsl` (`formats/material_language/`) | F3D 0.7.0 |
| clear-coat | Clear coat | `MaterialExtensions` clearcoat on `LightingModel.pbrLayered` | `flutter3d_core` CL 0.8.0 "Material layers." |
| sheen | Sheen | `MaterialExtensions` sheen | `flutter3d_core` CL 0.8.0 "KHR_materials_ior, specular, clearcoat, sheen" |
| anisotropic-highlights | Stretched highlights | `MaterialExtensions` anisotropy | `flutter3d_core` CL 0.8.0 "anisotropy, transmission, volume" |
| transmission | Glass that shows the scene | `MaterialExtensions` transmission, the scene colour copy | `flutter3d_core` CL 0.8.0 "Glass that sees the scene." |
| order-independent-transparency | Transparency without sorting | `RenderSettings.transparency` | `flutter3d_core` CL 0.8.0 "Order-independent transparency." |
| texture-transforms | A texture transform per map | `Material.textureTransforms` | `flutter3d_core` CL 0.8.0 "A texture transform per map." |
| rough-surfaces | Rough metals and rough clay | `RenderSettings.energyCompensation`, `RenderSettings.diffuseModel` | `flutter3d_core` CL 0.8.0 "Energy compensation for rough metals." |
| user-materials | A material of your own | `.f3dmat`, `BundledMaterials`, `renderer.renderSteps.addMaterials`, `InstancedMeshNode.setInstanceData` | core 1.0.0 |
| fabric-skin-hair | Skin, fabric and hair | `LightingModel.subsurface`/`.cloth`/`.hair`, `pbrLayeredFull` | `flutter3d_core` CL 1.0.0-rc.3 |
| specular-aa | Polished ridges that hold still | `RenderSettings.specularAntiAliasing` | `flutter3d_core` CL 1.0.0-rc.3 "fine metal ridges stop shimmering, by default." |

## Set B: environment and shadows (`lib/pages/environment/`, `lib/pages/shadows/`)

| id | title | main API | since |
|---|---|---|---|
| procedural-sky | Procedural sky | `SkySettings`, `sky_gradient.dart`, `SkyDome` (fold the dome) | F3D 0.2.0 |
| distance-fog | Distance fog | `FogSettings` | at most F3D 0.5.1 (`approximate`) |
| image-based-lighting | Image-based lighting | `EnvironmentMap.prefilter/fromSky/fromPanorama`, `Scene.environment` (needs cube textures, mip maps, render to mip) | prefilter F3D 0.3.0; panorama F3D 0.7.0 |
| reflection-probes | Reflection probes | `ReflectionProbeNode`, `renderer_probe_pass.dart` (cube textures, render to mip) | F3D 0.4.3 |
| irradiance-field | One bounce of diffuse light | `IrradianceField`, `irradiance_gather.dart` | F3D 0.7.0 |
| lightmaps | Baked lightmaps | `MeshNode.lightmapped`, `Material.lightmap`, `mesh_lightmapped.vert` | F3D 0.4.2 |
| shadow-settings | Shadow quality | `ShadowSettings` resolution, bias, strength, view distance | unknown |
| cascaded-shadows | Cascaded directional shadows | `ShadowSettings.cascades/cascadeSplit/viewDistance` | F3D 0.2.0 "Cascaded directional shadows" |
| point-light-shadows | Point and spot shadows | `pointBias/pointSoftness/pointLightRadius/cubeResolution/casterFaces` (cube textures) | F3D 0.2.0 |
| soft-shadows | Penumbra that widens with distance | `directionalLightRadius`, `pointLightRadius` | F3D 0.7.0 |
| contact-shadows | Contact shadows | `ContactShadowSettings` | F3D 0.7.0 |
| static-shadow-cache | The cached shadow map | `static_bake_key.dart`, `showStaticShadowMap`, `MeshNode.castShadow` | F3D 0.7.0 |
| masked-shadow-casters | Shadows of cut-out leaves | `shadow_depth_masked.frag` | F3D 0.7.0 |
| clustered-lights | Clustered lights | `RenderSettings.clusteredLights` | `flutter3d_core` CL 0.8.0 "Clustered lights." |
| volumetric-fog | Volumetric fog | `RenderSettings.volumetricFog`, `VolumetricFogSettings` | `flutter3d_core` CL 0.8.0 "Volumetric fog." |
| irradiance-updates | The field kept current | `IrradianceField.gpuUpdates` | `flutter3d_core` CL 0.8.0 "The irradiance field can update on the GPU." |
| evsm-shadows | EVSM shadows | `ShadowSettings.filter`, `ShadowFilter.evsm` | `flutter3d_core` CL 0.8.0 "EVSM for the sun." |
| static-cascades | Cascades that keep what stands still | `MeshNode.shadowIsStatic` on a directional light's cascades | `flutter3d_core` CL 0.8.0 "Cascades are redrawn only where something changed." |
| physical-sky | Physical sky | `SkySettings.physical`, `PhysicalSky`, `PhysicalSky.sunlight`, `FogSettings.heightFalloff` | `flutter3d_core` CL 1.0.0 "A physical sky, with stars, and fog that lies on the ground." |
| planar-reflections | Planar reflections | `PlanarReflectorNode`, `RenderSettings.planarReflections` | `flutter3d_core` CL 1.0.0 "Planar reflections" |
| studio-lighting | Studio lighting | `EnvironmentMap.fromHdr`, `LightingModel.shadowCatcher`, `SkySettings.backdrop`/`backdropFit`, `Scene.environmentRotation`/`environmentIntensity` | `flutter3d_core` CL 1.0.0-rc.3 "A studio photograph keeps its sun." |
| room-lighting | Room lighting | `AreaLightShape.disc`/`tube`, `LightShadow`, area-light shadows, `FogVolumeNode`, `ProbeBox` blend | `flutter3d_core` CL 1.0.0-rc.3 "A round softbox throws a round highlight." |
| grass-and-terrain | Terrain and grass | `LightingModel.terrainLayers`/`.grass`, `GrassField` | `flutter3d_core` CL 1.0.0-rc.3 |

## Set C: post-processing (`lib/pages/post/`)

| id | title | main API | since |
|---|---|---|---|
| bloom | Bloom and halation | `BloomSettings` | F3D 0.1.0; halation F3D 0.7.0 |
| tone-mapping | Tone-map curves | `TonemapCurve` neutral/aces/agx/reinhard/aces2 | F3D 0.7.0 |
| color-grading | Colour grade | `LookSettings` contrast, saturation, temperature, lift/gamma/gain, vignette, grain, chromatic aberration | F3D 0.3.0; more F3D 0.7.0 |
| lut-grading | Grade through a LUT | `LookSettings.lut/lutStrength` | F3D 0.7.0 |
| auto-exposure | Auto exposure | `AutoExposureSettings` | F3D 0.4.3; `perView` F3D 0.7.0 |
| screen-space-reflections | Screen-space reflections | `ReflectionSettings` | F3D 0.2.0 |
| ambient-occlusion | Ambient occlusion | `AmbientOcclusionSettings` | F3D 0.2.0; blur F3D 0.7.0 |
| light-shafts | Light shafts | `LightShaftSettings` | F3D 0.7.0 |
| anti-aliasing | FXAA, SMAA and sharpen | `AntiAliasSettings`, `EdgeSmoothing`, `FrameResult.antiAliasing` | F3D 0.7.0; SMAA `flutter3d_core` CL 1.0.0 |
| msaa | Automatic multisampling | `device.preferredSampleCount`, `msaaDeclined` (needs offscreen MSAA) | unknown |
| depth-of-field | Depth of field | `DepthOfFieldSettings` | F3D 0.7.0 |
| user-post-effect | Your own post effect | `FullscreenEffect.overlay/present` | F3D 0.7.0 — **no page**: the engine's own proof of it (`flutter3d/test/fullscreen_effect_test.dart`) uses a shader written only for the CPU rasteriser; a real page needs a shader shipped for all four backends, which is asset-pipeline work, not a page under `lib/pages/post/` |
| viewport-shading | Viewport shading | `ViewportShadingSettings` normals/clay/outline/curvature | F3D 0.7.0 |
| surface-buffer | The surface buffer | `RenderSettings.surfaceBuffer`, `showSurfaceBuffer` | unknown |
| adaptive-resolution | Adaptive resolution | `RenderSettings.renderScale`, `AdaptiveScale` (the caller feeds it frame time) | F3D 0.7.0 |
| xray | X-ray silhouettes | `XraySettings`, `renderer_xray_pass.dart` (needs stencil) | F3D 0.4.3 |
| disabled-passes | Switching steps off | `RenderSettings.without`, `RenderStep` | F3D 1.0.0 |
| render-post | Post effects on your own image | `Renderer.renderPost` | F3D 0.7.0 |
| temporal-anti-aliasing | Temporal anti-aliasing | `AntiAliasSettings.temporal`, `TemporalSettings.clip` | `flutter3d_core` CL 0.8.0 "Temporal anti-aliasing." |
| motion-blur | Motion blur | `RenderSettings.motionBlur`, `MotionBlurSettings` | `flutter3d_core` CL 0.8.0 "Motion blur." |
| spatial-upscale | Spatial upscaling | `RenderSettings.spatialUpscale` | `flutter3d_core` CL 0.8.0 "Spatial upscaling." |
| horizon-occlusion | Horizon occlusion and bounced light | `AmbientOcclusionSettings.method` (`gtao`, `ssil`) | `flutter3d_core` CL 0.8.0 "Horizon-based occlusion and indirect light." |
| local-exposure | Local exposure | `RenderSettings.localExposure`, `LocalExposureSettings` | `flutter3d_core` CL 0.8.0 "Local exposure." |
| high-contrast | High contrast | `RenderSettings.highContrast`, `HighContrastSettings`, `MeshNode.outlineColor` | `flutter3d_core` CL 1.0.0 "A high-contrast look with outlines" |
| lens-effects | Lens flare, distortion and .cube tables | `BloomSettings.lensFlare`, `LookSettings.distortion`, `CubeLut.parse/upload` | `flutter3d_core` CL 1.0.0 "The lens: distortion, flare, and tables from a grading tool." |
| debug-views | Debug views and render stats | `RenderSettings.debugView` (`DebugViewSettings`, `DebugView`), `FrameResult.targetBytes`, `textureBytes` | `flutter3d_core` CL 1.0.0 "A material channel in place of the light" |
| colour-vision | Colour vision | `ColorVision.simulate/correct/upload/confusions`, `ColorRoles`, `LookSettings.lut` | `flutter3d_core` CL 1.0.0 "Colour vision, as a colour table." |
| shockwave | A shockwave | `ShockwaveAddon`, `Shockwave` | `flutter3d_post` CL 1.0.0-rc.3 "New: a shockwave." |
| effect-history | An effect with a memory | `FullscreenEffect.present(history: true)`, `resetHistory`, `historyFrames` | `flutter3d_core` CL 1.0.0-rc.3 "A caller's effect can read its own last frame." |

## Set D: scene and geometry (`lib/pages/scene/`)

Avoid a file name that contains `camera` (structure rule); say `view` or `orbit`.

| id | title | main API | since |
|---|---|---|---|
| scene-graph | The scene graph | `SceneNode`, version counters (`scene/`) | F3D 0.1.0 |
| culling | BVH and frustum culling | `SceneBvh`, `FrameResult.culled` | F3D 0.1.0; box culling F3D 0.7.0 |
| level-of-detail | Levels of detail | `LodGroup`, `LodLevel` (**needs the layout fix of phase 0**) | F3D 0.7.0 |
| instancing | Instanced meshes | `InstancedMeshNode` `ensureCapacity/clear` | F3D 0.2.0 |
| debug-draw | Debug drawing | `DebugDrawSettings` bounds, normals, gizmos, skeletons | F3D 0.7.0 |
| mesh-overlay | Mesh overlay | `MeshOverlay`, `OverlayBatch` | F3D 0.7.0 |
| polylines | Polylines of a width in pixels | `buildPolyline`, `Material.polyline`, `PolylineShape` | F3D 0.7.0 |
| gaussian-splats | Gaussian splats | `parseSplatPly`, `SplatCloud`, `SplatContributor` | F3D 0.7.0 |
| procedural-shapes | Procedural shapes | `CuboidShape`, `SphereShape`, `TorusShape`, `CapsuleShape`, `DiscShape` | F3D 0.1.0 |
| lathe-shape | Surfaces of revolution | `LatheShape` | F3D 0.1.0 |
| mesh-builder | Building a mesh in code | `MeshBuilder`, `MeshData`, `VertexLayout` | unknown |
| tangents | Generated tangents | `MeshTangents.withTangents` | unknown |
| vertex-cache | Vertex cache ordering | `optimizeTriangleOrder`, `optimizeVertexFetch` | unknown |
| procedural-textures | Procedural textures | `SolidColorTexture`, `CheckerboardTexture` | F3D 0.5.0 |
| view-model | The held item's own pass | `ViewModelNode` | F3D 0.4.0 |
| multi-view | Several views in one frame | `CameraView`, `ViewportRect`, `layerMask` | unknown |
| frame-stats | What a frame reports | `FrameResult` counts, `FramePass` timings | F3D 0.7.0 |
| frame-graph | The frame graph | `Renderer.planFrame`, `FrameResult.skipped`, `passOrder` | F3D 0.1.0; planFrame F3D 0.7.0 |
| frame-capture | Capturing a frame | `Renderer.captureNextFrame`, `FrameCapture` | F3D 0.7.0 |
| impostors | Impostors | `ModelLod.impostor`, `ModelImpostor`, `ImpostorNode` | `flutter3d_core` CL 0.8.0 "Impostors." |
| occlusion-culling | Occlusion culling | `RenderSettings.occlusion`, `OcclusionMode`, `SoftwareOcclusion` | `flutter3d_core` CL 0.8.0 "Occlusion culling." |
| splat-budget | Splats under a budget | `buildSplatOctree`, `SplatLod`, `SplatContributor.lod` | `flutter3d_core` CL 0.8.0 "Large captures by budget." |
| decals | Decals | `DecalNode`, `RenderSettings.decals` (`DecalSettings`) | `flutter3d_core` CL 1.0.0 "Projected box decals." |
| render-textures | A camera into a texture | `RenderTexture.create`, `Scene.addRenderTexture`, `RenderTexture.invalidate` | `flutter3d_core` CL 1.0.0 "A public camera into a texture" |
| draw-control | Draw order, alpha to coverage and index windows | `MeshNode.drawOrder`, `Material.alphaToCoverage`, `FrameResult.alphaToCoverageDeclined`, `PassEncoder.draw(firstIndex:, indexCount:)`, `indexWindow` | `flutter3d_core` CL 1.0.0 "`MeshNode.drawOrder`" |
| cad-edges-and-clip | CAD edges and a section | `EdgeSettings`, `findFeatureEdges`, `ClippingSettings`, `ClipPlane`, `Raycaster.clipping`, `MeshNode.clippable` | `flutter3d_core` CL 1.0.0-rc.3 |
| point-clouds-and-lines | Point clouds and lines | `PointCloudNode`, `PointCloudContributor`, `Raycaster.intersectPoints`, `LineSetNode`, `DrawRange`, `colormap`, `RenderMaterial.polyline(segment:, gap:, flowSpeed:)` | `flutter3d_core` CL 1.0.0-rc.3 |
| video-on-surface | A video and a camera on a surface | `VideoTexture`, `VideoFrame.rgba`/NV12, `TextureColorSpace` | `flutter3d_app` CL 1.0.0-rc.3 "A video or a camera on a surface." |
| text-and-billboards | Text, cards and sprites | `TextNode`, `TextAtlas`, `FlutterTextRasterizer`, `SpriteNode` | `flutter3d_core` CL 1.0.0-rc.3 "Cards turn to the eye, and text stands in the scene." |

## Set E: animation (`lib/pages/animation/`)

| id | title | main API | since |
|---|---|---|---|
| skinning | Skinned meshes | `Skeleton`, `SkinBlend` (CPU mirror of the GPU stage) | F3D 0.1.0 |
| clip-playback | Clips and crossfades | `AnimationPlayer` play/crossFadeTo/speed/wrap | F3D 0.1.0 |
| interpolation | Step, linear and cubic tracks | `AnimationTrack`, `AnimationInterpolation` | F3D 0.7.0 |
| morph-targets | Morph targets | `MorphState`, `MorphTexture` | F3D 0.5.2 |
| instanced-morphs | A face per copy | `InstancedMeshNode.setMorphWeights` (vertex texture) | F3D 0.5.2 |
| animation-layers | Layers and masks | `AnimationLayer`, `AnimationMask` | F3D 0.5.2 |
| additive-blend | Additive layers | `AnimationBlend.additive`, `AnimationClip.referenceSeconds` | F3D 0.7.0 |
| root-motion | Root motion | `AnimationPlayer.rootMotionDelta` (a clip with the `flutter3dRootMotion` extra) | F3D 0.7.0 |
| two-bone-ik | Two-bone IK | `TwoBoneIk` | F3D 0.7.0 |
| fabrik-ik | A chain of any length | `FabrikIk` | F3D 0.7.0 |
| pose-sampling | A pose with no scene | `Pose` | F3D 0.7.0 |
| baked-crowd | A crowd from baked poses | `BakedPoses` + `InstancedMeshNode` | unknown |
| skeleton-debug | The skeleton drawn | `DebugDrawSettings.skeletons` | F3D 0.7.0 |
| animation-graph | An animation graph | `AnimationGraph`, `AnimationStateMachine`, `AnimationBlendSpace`, `AnimationGraphLayer`, `LookGoal`, `rootDelta` | `flutter3d_core` CL 1.0.0 "An animation graph decides which clip plays, in the fixed step." |
| spring-bones | Spring bones | `SpringBoneGoal`, `SpringJoint`, `SpringCollider`, `modelToScene` | `flutter3d_core` CL 1.0.0-rc.3 "Hair swings after the head that carries it." |

## Set F: views, picking, input and backends (`lib/pages/view_input/`, `lib/pages/backends/`)

| id | title | main API | since |
|---|---|---|---|
| projections | Perspective and orthographic | `PerspectiveProjection`, `OrthographicProjection` | unknown |
| off-axis-projection | Off-axis frustum | `OffAxisProjection` | F3D 0.7.0 |
| tiled-render | Rendering in tiles | `TiledProjection` | F3D 0.7.0 |
| orbit-controller | Orbit | `OrbitController` `frameBounds/animateTo/advance` | F3D 0.7.0 for the new parts |
| free-look | Free-look and walking | `FreeLook` | F3D 0.7.0 |
| raycast | CPU raycasting | `Raycaster`, `TriangleBvh`, `HitResult` | F3D 0.1.0; skinned hits F3D 0.7.0 |
| pixel-picking | Picking by pixel | `Renderer.pickPixel` | F3D 0.4.3 |
| screen-bounds | Screen-space bounds | `screenBoundsOfBox` | F3D 0.7.0 |
| backend-impeller | Impeller | `flutter3d_impeller` (native only) | 0.1.0 |
| backend-webgl | WebGL2 | `flutter3d_webgl` | 0.1.0 |
| backend-webgpu | WebGPU | `flutter3d_webgpu` | 0.6.0 |
| backend-cpu | The software rasteriser | `flutter3d_cpu` | 0.2.0 |
| backend-matrix | What differs between them | every `GraphicsDevice.supports*`, live for the running device | n/a |
| photo-mode | Photo mode | `shouldPause(photoMode:)`, `PhotoCamera`, `PhotoFilter`, `capturePhoto`, `photoSettings`, `CropProjection` | `flutter3d_core` CL 1.0.0 "A photo of any size." |
| hotspots | Labels on parts, and flying to them | `Anchored3D`, `AnchorLeader3D`, `OrbitCamera3DController.flyTo`/`frame` | `flutter3d_app` CL 1.0.0-rc.3 "A label follows a node." |
| transparent-stills | Cut-out stills and turntables | `capturePhoto(alpha: PhotoAlpha.keep)`, `capturePhotoImage`, `flutter3d render --turntable` | `flutter3d_app` CL 1.0.0-rc.3 "A still can be a cut-out." |
| instance-picking | Picking one copy of a batch | `PickResult.instanceIndex`/`depth`/`point`, `HitResult.instanceIndex`, `RenderSettings.highlightedInstances`, `InstanceRef` | `flutter3d_core` CL 1.0.0-rc.3 "A tap names the copy it hit." |
| backend-wgpu | The wgpu backend | `platformDevices().backendIds`, `BackendChoice.describe` | `flutter3d_wgpu` CL 1.0.0-rc.3 "wgpu-native draws." |

**Removed pages:** `gamepad`, `pointer-lock`, `input-bindings` and `touch-controls` needed a
physical gamepad, a locked pointer or a touchscreen to show anything, and
`fbx-refusal` demonstrated an error message; none of them had a picture to look at.

## Set G: formats and I/O (`lib/pages/formats/`)

| id | title | main API | since |
|---|---|---|---|
| gltf-load | glTF and GLB | `GltfLoader` and the extensions it reads | F3D 0.1.0 |
| gltf-cameras-lights | Cameras and lights from a file | `ModelCamera`, `ModelLight` | 0.7.0 |
| gltf-write | Writing GLB | `GltfWriter`, `compressGeometry` | 0.7.0 |
| variants-and-pointers | Variants and animation pointers | `ModelInstance.selectVariant`, `AnimationPointer`, `ModelInstance.bindLight` | `flutter3d_core` CL 0.8.0 "Variants and animation pointers." |
| export-validate | Export, read back, compare | `exportChecked`, `compareModelDocuments`, `validateGltfExport` | 0.7.0 |
| obj | OBJ and MTL | `ObjLoader`, `ObjWriter`, `ObjNormals` | F3D 0.1.0 |
| stl | STL | `StlLoader`, `StlWriter` | 0.7.0 |
| usdz | USDZ export | `UsdzWriter` (geometry only) | 0.7.0 |
| f3d | The `.f3d` container | `F3dDecoder`, `F3dWriter` | F3D 0.1.0 |
| ktx2 | KTX2 and Basis textures | `Ktx2`, `basis_universal` (UASTC, ETC1S) | F3D 0.4.2; UASTC 0.7.0 |
| texture-compression | Compressing a texture | `encodeBc1/Bc3/Etc2Rgb8`, ASTC 4x4, `buildMipChain`, `writeKtx2` | 0.7.0 |
| draco | Draco meshes | `decodeDraco` | 0.7.0 |
| meshopt | Meshopt compression | `meshopt_vertex_codec.dart`, `compressGeometry` | 0.7.0 |
| image-decode | PNG, JPEG and HDR without `dart:ui` | `PngDecoder`, `JpegDecoder`, `readHdr` | 0.7.0 |
| custom-decoder | A decoder of your own | `ModelDecoder`, `ModelLoadRequest(decoders:)` | unknown |
| model-asset | Loading into a scene | `ModelAsset.fromDocument`, `loadModelAsset`, `ModelInstance` | unknown |
| texture-transform | Texture transform | `withTextureTransform` | unknown |
| build-convert | The build-time converter | `flutter3d_build` (a command line tool: a docs page, not a live demo) | 0.7.0 |

## Set H: physics and particles (`lib/pages/physics_particles/`)

| id | title | main API | since |
|---|---|---|---|
| particle-pool | A particle pool in one draw call | `ParticleSystem`, `ParticleEffect`, seeded `ParticleRandom` (fold) | CL particles 0.2.0 |
| particle-emitters | Emitter shapes | `SphereEmitter`, `ConeEmitter`, `BoxEmitter`, `DriftEmitter` | 0.2.0 |
| particle-modifiers | Forces | `ParticleGravity`, `Drag`, `Wind`, `Turbulence`, `Spin` | 0.2.0 |
| particle-curves | Over-life curves | `ParticleCurve`, `ParticleGradient`, `KeyEase` | 0.5.0 |
| particle-lights | Particles that light | `LightEmitter`, `ParticleGlow` | 0.2.0 |
| burst-light | A burst that lights the room | `ParticleSystem.burst(source:)` | 0.7.0 |
| textured-particles | Textured billboards | `ParticleContributor` | 0.2.0 |
| flipbook | Sprite-sheet animation | `Flipbook`, `FlipbookCell` | unknown |
| mesh-particles | Mesh particles | `MeshParticleContributor` | 0.2.0 |
| collision-shapes | Collision shapes | sealed `CollisionShape` (box, sphere, capsule, wedge, heightfield) | CL physics 0.5.1, 0.6.0 |
| collision-queries | Raycast, sweep and overlap | `CollisionWorld`, `SpatialGrid` | 0.5.0 |
| collision-layers | Layers and contact callbacks | `Layers`, `Collider`, `CollisionListener` | unknown |
| character-controller | A character controller | `CharacterController`, `MovementSettings` | 0.5.0 |
| rigid-bodies | Rigid bodies | `RigidBody`, `Dynamics`, snapshot (fold) | unknown |
| physics-core | The physics core | `PhysicsBackend`, `NativePhysics`, `DartPhysics`, `RigidDynamics`/`NativeDynamics` | `flutter3d_physics_native` CL 1.0.0 "The core is the default, and the Dart reference is the fallback." |
| heightfield-collision | Walking on terrain | `CollisionHeightfield` | 0.5.1 |
| xpbd-cloth | Cloth | `ClothMesh.grid`, `ClothSimulation`, `ClothObstacle`, `WindSettings` | 0.7.0 |
| compound-shapes | Several shapes on one body | `NativeWorld.createCompound`, `NativeCompoundPart`, `compoundOffset`, `setCompound`, `createHull` | `flutter3d_physics_native` CL 1.0.0 "Several shapes on one body." |
| breakable-joints | Joints that break | `NativeWorld.setJointBreak`, `jointForce`, `NativeEventKind.jointBroken`, `readEvents`, `containsJoint` | `flutter3d_physics_native` CL 1.0.0 "Joints that break." |
| vehicle | A car on four springs | `NativeWorld.createVehicle`, `addWheel`, `setWheel`, `wheelsOf`, `NativeWheelState` | `flutter3d_physics_native` CL 1.0.0 "Vehicles on wheels that hang from springs." |
| multibody-chain | A chain that does not stretch | `NativeWorld.createMultibody`, `addLink`, `createJoint` | `flutter3d_physics_native` CL 1.0.0 "Chains whose joints cannot come apart." |
| joints-and-motors | Joints and motors | `NativeWorld.createJoint`/`createDistanceJoint`, `setJointLimits/Motor/Spring/Length/Cone/Friction`, `jointValue`/`jointSwing` | `flutter3d_physics_native` CL 1.0.0 "Fixed, spherical, revolute (a hinge), prismatic (a slider) and distance joints" |
| ragdoll | A ragdoll | `NativeRagdoll`, `RagdollBone`, `RagdollBall`/`RagdollHinge`, `bodyOf`/`poseOf` | `flutter3d_physics_native` CL 1.0.0 "A ragdoll of eleven bodies on ten joints falls to a floor and sleeps within two seconds." |
| convex-shapes | Convex shapes and mesh floors | `NativeShape.cylinder/cone`, `createHull`/`setHull`/`hullOffset`, `setRounding`, `createMesh`/`setMesh` | `flutter3d_physics_native` CL 1.0.0 "Cylinders, cones and convex hulls, and any shape rounded by a radius" |
| continuous-collision | Fast bodies and thin walls | `NativeWorld.speculative`, `setBullet` | `flutter3d_physics_native` CL 1.0.0 "Continuous collision, phase 8." |
| heat-and-fire | Heat and fire | `NativeMaterial`, `addHeat`/`addWater`, `readEvents` (ignited/extinguished), `readFires`, `setWindGrid`/`windAt` | `flutter3d_physics_native` CL 1.0.0 "Wind, heat and fire are the world's." |
| liquids | Liquids on the core | `FluidWorld`, `Pipe`, `FloatingBody`, `Jet`, `NativeLiquid` | `flutter3d_physics_native` CL 1.0.0 "Pipes and floating bodies run on the core." |
| six-way-smoke | Smoke lit by the scene | `SixWayMaterial`, `ContributorLights` | `flutter3d_core` CL 0.8.0 "Lit particle sheets." |
| sub-emitters-and-ribbons | Sub-emitters, ribbons and depth collision | `.f3dfx` 3 `subEmitters`, `SubEmitter`, `ParticleDepthCollision`, `Renderer.createSceneDepthReading`, `ParticleTrails`, `ParticleTrailsNode`, `RibbonTrail` | `flutter3d_particles` CL 1.0.0-rc.3 "An effect document writes its sub-emitters." |
| rapier | Rapier as the physics backend | `RapierPhysics`, `RapierPhysics.load`, `QueryFilter`, `RigidBody.isKinematic` | `flutter3d_physics_rapier` CL 1.0.0-rc.3 "Rapier is a flutter3d physics backend." |

## Set I: simulation, audio, XR, widgets and the rest (`lib/pages/sim_audio_xr/`, `lib/pages/widgets_misc/`)

| id | title | main API | since |
|---|---|---|---|
| fixed-step | Fixed step and interpolation | `FixedStep`, `GameLoop`, `Interpolated*`, `PauseGate` | unknown |
| ecs-world | The ECS world | `EcsWorld`, `remapEntitySave` | remap 0.7.0 |
| step-systems | Systems and events | `EngineLoop.addSystem`, `DirectBus` | 0.5.0 |
| replay-digest | Replays and digests | `Demo`, `GhostRecorder`, `GhostPlayback`, `StateDigest`, `Divergence` | 0.7.0 |
| portable-math | Portable determinism | `Portable`, `GameRandom` | 0.5.1 |
| rewind | Rewinding | `RewindBuffer`, `Snapshot`, `StepTimeTrace` | 0.7.0 |
| headless-run | Running without a screen | `HeadlessGame`, `HeadlessRun` (library only; the `bin/` tool is native) | 0.7.0 |
| nav-grid | Path-finding | `NavGrid`, `JumpLink` | 0.4.1 |
| flow-field | A flow field | `FlowField` | unknown |
| automap | An automap | `Automap` | unknown |
| lightmap-bake | Baking a lightmap | `LightmapLayout`, `LightmapBaker`, `Breaches` | 0.4.1, 0.4.2 |
| baked-visibility | Baked visibility | `LevelVisibility`, `VisibilityCuller` | unknown |
| terrain-tiles | Terrain in tiles | `Heightfield`, `HeightfieldTiles`, `TerrainTiles` | 0.5.2, 0.7.0 |
| procedural-levels | Levels from a seed | `generateLevel`, `LevelRules`, `collapse`, `ExitReachable`, `expandRecipes` | `flutter3d_sim` CL 1.0.0 "Levels from a seed and some rules (N11)." |
| voxel-world | A world of blocks | `VoxelWorld`, `VoxelTerrain`, `meshChunk`, `VoxelCollision`, `toJson`/`restoreEdits` | `flutter3d_voxel` CL 1.0.0 "A world of blocks, kept as a seed and the edits since." |
| level-format | The level format | `Level`, `Brush`, `LevelValidator` | 0.4.2 |
| level-mechanisms | Doors, lifts and buttons | `Door`, `Lift`, `Button`, `TriggerVolume` | unknown |
| light-fixtures | Flickering lights | `LightFixture`, `FlameFlicker`, `PulseLight` | unknown |
| actors | Actors, brains and health | `Actor`, `Brain`, `Health` | unknown |
| camera-shake | The shared camera rig | `CameraRig`, `RigSettings` (the file must not be named `camera`) | unknown |
| splines | A Catmull-Rom path | `CatmullRom` | unknown |
| difficulty | Difficulty axes | `Difficulty` | 0.5.0 |
| pendulum-lab | The virtual pendulum lab | `flutter3d_education/lab.dart` `PendulumSimulation`, `divergenceFrom` | 0.7.0 |
| positional-audio | Positional audio | `AudioScene`, `AudioEmitter`, `AudioListener` (web needs the script tags and COOP/COEP) | 0.1.0 |
| audio-rolloff | Distance rolloff | `InverseRolloff`, `LinearRolloff`, `ExponentialRolloff` | 0.1.0 |
| audio-buses | Mixer buses | `AudioBus`, `Mixer` | 0.2.0 |
| voice-limit | Voice limiting | `AudioScene(maxVoices:)` | 0.1.0 |
| audio-occlusion | Occlusion | `AudioScene.occlusion` | unknown |
| blended-engine-loop | A blended engine loop | `LoopBand`, `BlendedLoop` | unknown |
| stereo-rig | The stereo rig | `StereoRig`, `Eye`, `StereoSurface` | stereo 0.1.0 (published at 0.7.0) |
| viewer-profiles | Cardboard viewer profiles | `StereoViewer` | stereo 0.1.0 |
| stereo-lesson | A lesson through the rig | `LessonPlayer`, `LessonStereoView` | 0.7.0 |
| head-tracking | Head tracking (a mouse-driven pose on the web) | `HeadTracker`, `SensorHeadTracker` (native plugin) | stereo 0.1.0 |
| widget-surface | Widgets in the scene | `WidgetSurface`, `WidgetTexture` | 0.7.0 |
| scene-semantics | Describing the scene to a screen reader | `SceneSemantics` | 0.7.0 |
| scene-surface | The scene surface and its status screens | `SceneSurface`, `presentFrame`, `DidNotStart` | 0.7.0 |
| level-loader | Loading a level | `LevelLoader`, `SharedMeshes` | 0.7.0 |
| storage | Storage on every platform | `Storage`, `BinaryStorage`, `IndexedDbBinaryStorage` | 0.7.0 |
| diagnostics | Frame timing and memory pressure | `FrameClock`, `FrameTimingLog`, `MemoryPressureRelease` | 0.7.0 |
| game-settings | Settings, config and saves | `SettingsPanel`, `GameSettings`, `SaveFile` | unknown |
| run-timeline | Pausing and stepping a running game | `RunTimeline`, `RunSession` | 0.7.0 |
| accommodations | Reduce motion | `Accommodations.reduceMotion` | unknown |
| rollback-netcode | Rollback netcode over a loopback | `flutter3d_net` `NetSession`, `LoopbackTransport` (delay and loss sliders) | unknown |
| replay-tests | Replays as tests | `testReplay` (shown through its loop: `Demo`, `InputTapePlayback`, `StateDigest`) | `flutter3d_testing` CL 1.0.0 "turns a recorded run into a test that needs no GPU" |
| navmesh-crowds | Navigation meshes and crowds | `NavMesh.bake/route/rebake`, `JumpReach`, `NavMeshLink`, `Avoidance` | `flutter3d_sim` CL 1.0.0 "A level bakes into a navigation mesh as well as a grid." |
| behaviour-trees | Behaviour trees | `BehaviorTree.read`, `BehaviorKinds`, `BehaviorBrain`, `Blackboard`, `BehaviorOverlay` | `flutter3d_sim` CL 1.0.0 "Behaviour trees and utility choices as data." |
| cutscenes | Cutscenes | `Sequence.read`, `SequencePlayer`, `SequenceSignal`, skip by stepping, the picture through `flutter3d_camera` `SequenceView` | `flutter3d_sim` CL 1.0.0 "A cutscene is a document played in the fixed step." |
| sharing-ghosts | Sharing runs and racing ghosts | `ShareBundle`, `RunService` over an in-memory transport, `GhostPlayback` | `flutter3d_sim` CL 1.0.0 "A level can be shared behind a short code." |
| terrain-erosion | Terrain erosion | `erodeThermally`, `erodeHydraulically`, `Heightfield` | `flutter3d_sim` CL 1.0.0 "`erodeThermally` and `erodeHydraulically` shape a `Heightfield`." |
| playtest-heatmaps | Playtest heatmaps | `resimulate`, `Heatmap.bin`, `HeadlessGame` | `flutter3d_sim` CL 1.0.0 "bins trails into cells" |
| time-travel | A time-travel debugger | `RunTimeline.scrubTo/returnToPresent/branchHere/tracks`, `EntityTracks`, `bisectTapes`, `ReplaySide` | `flutter3d_game` CL 1.0.0 "`RunTimeline` scrubs without cutting." |
| saves | Saves that survive an update | `SaveSchema`, `SaveRecord`, `resolveSaves`, `Autosave`, `SaveSync`, `CloudSaveStore` | `flutter3d_sim` CL 1.0.0 "A save says what version of the game wrote it" |
| parties | Parties of more than two | `flame_multiplayer` `PartyRollback`, `LoopbackParty`, `PartyTape`/`PartyTapeWatcher` | `flutter3d_net` CL 1.0.0 "The relay holds parties." |
| scene-widgets | A scene written as widgets | `Scene3D`, `SceneWidgets.mount`, `Mesh3D`, `Material3D` | app 1.0.0 |
| render-inspection | Inspecting a running frame | `captureNextFrame(draws: true)`, `renderPasses`, `renderDraw`, `renderReadPixel`, `renderPicked`, `renderStats` | app 1.0.0 |
| hot-swap | Changing a running game's assets | `HotSwap.registerTexture`/`registerModel`/`setMaterial`/`swap`, `Tunables` | app 1.0.0 |
| lesson-assessment | Rules and checked questions | `RuleDocument`, `RuleBook.install`/`acknowledgement`, `RuleIndicator`, `CheckSession.forLesson`, `CheckQuestion`, `CheckAttempt` | `flutter3d_education` CL 1.0.0-rc.3 "A lesson asks its questions and remembers the answers." |
| model-viewer | A product viewer in one widget | `ModelViewer3D`, `ViewerEnvironment`, placeholder, progress, auto-rotate | `flutter3d_app` CL 1.0.0-rc.3 "A product page is one widget." |
| configurator | A configurator | `Model3D(asset:, variant:, parts:, morphs:)`, `Part3D`, `ModelAssetCache` | `flutter3d_app` CL 1.0.0-rc.3 "A product viewer is written as widgets." |
| ar-handoff | AR on the phone's own viewer | `ViewerAr`, `ViewerArLaunch`, `ViewerArRoute` | `flutter3d_app` CL 1.0.0-rc.3 |
| webxr | WebXR and hit testing | `WebXrSession`, `XrHitTestRequest`, `XrHit`, `placeAnchor` | `flutter3d_app` CL 1.0.0-rc.3 "A page enters XR through the browser." |
| many-viewers | Many viewers on one device | `Flutter3dScope`, `frameRateCap` | `flutter3d_app` CL 1.0.0-rc.3 "A page of cards draws on one device." |

`flutter3d_net_webrtc` has no page (a native plugin and a signalling relay); it is named
on the netcode page.

## The 0.7.0 audit

Every `## 0.7.0` entry of the CHANGELOGs of `flutter3d`, `flutter3d_shaders`,
`flutter3d_particles`, `flutter3d_physics` (no entry), `flutter3d_sim`,
`flutter3d_stereo`, `flutter3d_webgpu` (no entry) and `flutter3d_app`, each with the
page that shows it or the reason no page does. Written after all nine sets landed, by
reading every bullet and checking it against the finished catalog rather than against
the plan, since a page's actual scope sometimes moved from what its coverage row named.

### `packages/flutter3d/CHANGELOG.md`

| Entry (first words) | Page(s) or reason |
|---|---|
| Breaking. The engine is `flutter3d_core`… | no page: a package boundary, not a capability |
| Breaking. `uploadEncodedImage` requires `decodeImage`… | image-decode |
| Breaking. `GraphicsDevice.present` is gone… | scene-surface |
| Breaking for an exhaustive `switch`… (`LightType.area`, `MaterialAlphaMode.hashed`, `ModelFormat.stl`) | area-lights, alpha-modes, stl |
| An atlas-packed model samples its own corner… (`KHR_texture_transform`) | texture-transform |
| A model answers to the name a person actually gave it… (`loadModelAsset` and the build hook) | model-asset |
| `loadModelByPath`, for a path somebody else wrote… | model-asset |
| `bindSurfaceMaterial`, and a material that names its lighting model… | model-asset, material-language |
| A model's levels of detail pick themselves… | level-of-detail |
| The rest of this list is `flutter3d_core`'s… | no page: a pointer to the next CHANGELOG, not an entry of its own |
| The frame reports on itself and answers to pass names… | frame-stats, frame-graph |
| Culling and frame cost… | culling |
| Light and shadow… (32 lights, cascades, contact shadows) | many-lights, cascaded-shadows, point-light-shadows, contact-shadows, soft-shadows, masked-shadow-casters, static-shadow-cache |
| The composite and the passes around it… (tone curves, LUT, grade) | tone-mapping, color-grading, lut-grading |
| Materials and what is drawn… | material-language, alpha-modes, draw-batching, draw-state |
| Cameras, animation and picking… | projections, off-axis-projection, tiled-render, two-bone-ik, fabrik-ik, pose-sampling, root-motion, additive-blend, raycast |
| Formats… (Draco, meshopt, UASTC) | draco, meshopt, ktx2, texture-compression, gltf-write |

### `packages/flutter3d_shaders/CHANGELOG.md`

| Entry | Page(s) or reason |
|---|---|
| Not a Flutter package any more… | no page: how the package resolves, not a capability |
| The shadow pass no longer declares a block it never reads… | no page: an internal cleanup, nothing a page could show differently |
| Ten new entry points in `requiredShaders`… (Fxaa, DoF, …) | anti-aliasing, depth-of-field, light-shafts, viewport-shading, contact-shadows, polylines, gaussian-splats |
| `post/composite.frag` has five tone curves… | tone-mapping, color-grading, lut-grading |
| `lib/surface.glsl` reads lights past the eighth… | many-lights |
| `lib/shadow.glsl` can widen an edge with distance… | soft-shadows |

### `packages/flutter3d_particles/CHANGELOG.md`

| Entry | Page(s) or reason |
|---|---|
| A burst can light something… | burst-light |
| `flutter3d_particles_core` is back inside… | no page: a package boundary, not a capability |
| The pubspec follows… | no page: a dependency bump |

### `packages/flutter3d_physics/CHANGELOG.md`

No `## 0.7.0` entry; its rows in Set H cite earlier headings, checked there.

### `packages/flutter3d_sim/CHANGELOG.md`

| Entry | Page(s) or reason |
|---|---|
| Breaking. A `Demo` carries what a replay is verified against… | replay-digest |
| A level's ground is in its collision world… | heightfield-collision |
| Ground in tiles, at a level of detail chosen by distance… | terrain-tiles |
| `HeadlessGame` and `HeadlessRun`… | headless-run |
| A value from outside the simulation is an input to the step that read it… (`EduDataSource`, `SamplerDataSource`, `DataSourceRegistry`, `resolveBindings`) | **no page yet** — not in the original inventory; a follow-up row |
| `StepTimeTrace`: what each step cost… | rewind |
| `remapEntitySave` carries an `EcsWorld` save across an edited level… | ecs-world |
| An entity with no position stops gaining one on save… | ecs-world |

### `packages/flutter3d_webgpu/CHANGELOG.md`

No `## 0.7.0` entry; the backend-webgpu page cites `## 0.6.0`, its real first appearance.

### `packages/flutter3d_stereo/CHANGELOG.md`

| Entry | Page(s) or reason |
|---|---|
| The first publication, and the number skips from 0.1.1… | no page: how the package is numbered, not a capability |
| A lesson plays through the rig… (`applyLessonStep`, `LessonPlayer`, `LessonStereoView`) | stereo-lesson |
| `LessonStereoView.onTick`… | stereo-lesson |

### `packages/flutter3d_app/CHANGELOG.md`

One entry, a package-boundary bullet folding in `flutter3d_session`, `flutter3d_bridge`
and `flutter3d_screens`. Every capability it lists has a page: `SceneSurface`,
`FrameClock`, `FrameTimingLog`, `DidNotStart`, `WidgetSurface` → scene-surface,
diagnostics, widget-surface; the status screens and `Storage`/`BinaryStorage` →
scene-surface, storage; `LevelLoader`, `LoadedLevel`, `SharedMeshes`, `SurfaceMesh`,
`VisibilityCuller` → level-loader; `Issue`/`IssueLog` → diagnostics.

### The one real gap

**`sim-data-sources`** (`EduDataSource`, `SamplerDataSource`, `DataSourceRegistry`,
`resolveBindings` — `packages/flutter3d_sim/lib/src/...`) has no page. It surfaced only
by reading the CHANGELOG line by line for this audit, after all nine sets were built
against the original inventory, which never named it. Left for a later pass rather than
rushed in at the end of a release.
