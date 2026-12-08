## 1.0.0-rc.3

- **The debug overlays take the physics' colliders and contacts.**
  `DebugDrawSettings.colliders` and `contacts` switch them like the other
  six, and `DebugDraw.settings` tells a line source added through
  `Renderer.addDebugLines` what this frame asked for, so it can draw only
  then. The scene holds no colliders: `flutter3d_app`'s `CollisionOverlay`
  draws them. The `collision-overlay` golden scene holds the picture.
- **`DebugView` says which views it has and where more come from**: 17
  and `off`, in five kinds; the channels other engines add join the open
  set in a minor.
- **A point light has a size: `LightNode.radius`.** A bulb of that many
  metres shows on a glossy surface as a round highlight rather than a
  pinprick, with the same light spread over it: the specular reads the
  sphere's point nearest the mirror direction and its lobe widens by the
  angle the sphere subtends (Karis 2013). Nought, the default, is the point
  every scene drew. Packed where a spot keeps its inner cone, so no uniform
  block grows. The `point-light-radius` golden scene draws three, and
  `shadow-catcher` and `light-channels` hold the catcher and the channels.
- **A texture view drawn without its encode stage throws a
  `ShaderBundleException`**, naming `RenderTextureEncode` and the bundle to
  rebuild, where it threw a `StateError` outside the `Flutter3dException`
  root: a configuration a user can reach, caught as every stale bundle is.
- **The fog over the sky can take the sky's colour and the sun's glow.**
  `FogSettings.skyColorInfluence` mixes the fog's colour towards the sky's
  own, and `sunInScatter` brightens it looking towards the first directional
  light; both are read where `skyBlend` lays the fog over the sky, and both
  default to nought. `FogSettings.visibilityDensity(metres)` gives the
  density that leaves two percent of what is that far away.
- **SMAA can keep corners square.** `SmaaSettings.cornerRounding`, nought to
  a hundred on the reference's scale, takes the blend away where an edge
  turns a corner; a hundred, the default and every preset's, is the blend
  every picture had.
- **Breaking: `ReflectionDebugView.values` grows by three views.**
  `hitPoint`, `steps` and `polish` join after `distance`; the four before
  keep their names and codes. Code that held a copy of the list, or
  switched over every view, adds them.
- **A reflection says where it landed, how long it took and whether it
  could.** `ReflectionDebugView.hitPoint` draws the place in the picture
  each hit was read from (red is across, green is down; black where the
  march found nothing), `steps` the share of `ReflectionSettings.steps`
  each ray took, and `polish` how mirror-like each surface is before the
  march starts. With `reflection`, `confidence` and `distance` that is six
  views of one pass, on all four backends.
- **A march can run to 256 steps**, up from 64, so a short stride can reach
  across a room: the loop is bounded at 256 on every backend and
  `ReflectionSettings.steps` says where it stops short of it.
- **The quality table pulls reflections down by size as well as steps.**
  `QualitySetting.apply` marches them at three quarters of the picture at
  tier 2 and at half at tier 3, never above what the application set, so
  `AdaptiveQuality` has the glossy march's biggest cost to give back.

- **Breaking: `RenderStep.values` and `RenderSettings.passOrder` grow by
  the eye-dome lighting.** `RenderStep.eyeDome` joins after
  `sceneColorCopy`, in the order the frame meets it, and `'eye dome'`
  joins the pass order after `'outline mask'`; every step and pass before
  keeps its name. A switch that named every step adds `eyeDome` or a
  wildcard, and code holding a copy of the pass order adds the name.
- **Eye-dome lighting per pixel, so a mesh shades the cloud behind it.**
  `RenderSettings.eyeDome` takes the `EyeDomeLighting` a cloud's
  contributor takes, off by default, and shades the whole picture by the
  surface buffer's depth: each pixel darkened by the steps by which it
  sits behind the pixels `radius` away, on the host's curve. Every surface
  takes part, where `PointCloudContributor.eyeDome` compares a point only
  with its own cloud. `RenderStep.eyeDome` switches it, and its pass is
  `eye dome`, after the transparent half. A point of a `PointCloudNode` is
  now drawn through `Point`, which writes the splat's colour and, in the
  surface buffer, a surface facing the eye, so the passes that read the
  buffer see the cloud; a device whose bundle has no `Point` draws through
  `Splat` as before.
- **A cut solid reads as solid.** `ClippingSettings.caps` takes a
  `SectionCaps(color, layerMask)`, off by default: where a plane or the
  section box opens a closed mesh, the opening is filled in one flat,
  fogged colour instead of showing the inside. A closed mesh is one drawn
  single-sided; a double-sided material is an open surface and gets no
  cap, and a node off the caps' layers is left out. Each cut node is drawn
  once more inside the scene pass, back faces only, tested against the
  depth the opaque half left, so the pixels are the cap's on every
  backend; the depth written there is the far wall's, not the plane's. A
  node whose bounds the planes leave whole costs no draw.
- **A glTF node drawn as many copies loads as many copies.** `GltfLoader`
  reads `EXT_mesh_gpu_instancing` into `ModelNode.instances`, one
  placement in the node's space per copy from the extension's
  `TRANSLATION`, `ROTATION` and `SCALE`; a block whose accessors disagree
  on the count loads one copy with a warning, and an attribute of the
  file's own (`_ID`) is named in one. `GltfWriter` writes the list back as
  the extension, leaving out an attribute no copy moves, and
  `sceneToModelDocument` takes an `InstancedMeshNode`'s drawn copies into
  it instead of leaving the batch out. The extension joins
  `builtInGltfExtensions`.
- **A render step built while the game runs can read its own last
  frame.** `RuntimeRenderStep(history: true)` lets a stage in the material
  language sample what the step drew the frame before through
  `texture past = history_texture;`, as `FullscreenEffect(history: true)`
  already could from Dart; an application registering its own full-screen
  stage through the view's `RuntimeShaders` had no way to name the history,
  and a stage that sampled it was refused as reading a texture nothing
  binds. Off by default.
- **A glTF extension of a vendor's own survives a pass through the
  engine.** Every object the document keeps holds its glTF `extensions`
  object as `extensionData`, every block as the file had it: `ModelNode`,
  `ModelSurface` (the primitive's, and the mesh's as `meshExtensionData`),
  `SurfaceMaterial`, `TextureBinding` (the texture's), `EncodedImage`,
  `AnimationClip`, `ModelSkin`, `ModelCamera`, and
  `ModelDocument.sceneExtensionData` beside `rootExtensions`. `GltfWriter`
  writes every block back and lists it in `extensionsUsed`, except the
  extensions the loader reads into fields (`builtInGltfExtensions`), which
  it writes from the fields as before, so a light taken off a node stays
  off. The loader dropped every block but the root's.
- **A plugin reads a glTF extension of its own.** A `GltfExtensionReader`
  registered with `GltfExtensionReaders` (`host.registry<GltfExtensionReaders>()`,
  a companion of `ModelDecoders`, carried on `ModelLoadRequest.gltfExtensions`)
  makes a file that requires its extension load, and is handed a
  `GltfExtensionReadContext` for every block once the file is decoded: the
  block, the object, its `GltfExtensionTarget` and index, the decoded
  asset, the file's accessors, and a way to warn. A reader's throw is a
  warning, not a refusal. `GltfLoader(extensionReaders:)` takes them
  directly.
- **A pipeline with a condition requires `f3d.pipeline.when`.** A node's
  `when` or an `offWhen` list writes `pipelineConditionsRequirement`, so a
  reader from before conditions refuses the file instead of running the
  conditional node in every frame.
- **Where an orbit stands is a value.** `OrbitController.pose` answers an
  `OrbitPose` (the target in the scene's space, the distance, the yaw and
  the pitch, a value with `copyWith`), the one thing a saved view, a
  navigation cube and an orbit widget pass between them without handing
  out a controller.
- **A hit says `point` for a scene point and `position` for a place in
  the world.** `PickResult.point` and `ContributorHit.point` are the
  scene-relative `Vector3`, as
  `HitResult.point` has always been; `PickResult.position` is the
  `WorldPosition` (the scene's origin when the frame was drawn plus the
  point), as `HitResult.position` is for a ray cast on the host. The copy
  of a batch or the point of a cloud is `instanceIndex` on all three of
  `PickResult`, `HitResult` and `PointHit`.
- **A plugin's material builds at run time on the wgpu drawing device.**
  `RuntimeBackends.wgpu` (new) is handled as WebGPU is: the material is
  spliced into the engine's compiled `Unlit` WGSL stage, or a full-screen
  one written whole, and carried in a `webgpu` section, since wgpu-native
  compiles the same WGSL; `RuntimeBackends.readsWgsl` names the two. On
  Linux and Windows, where wgpu is the default GPU, such a material was
  always off.
- **Plugin run-time materials are no longer refused on wgpu.**
  `runtimeMaterialBundle` and `RuntimeShaders` build for
  `RuntimeBackends.wgpu` (`BackendId.wgpu`) what they build for WebGPU: the
  material spliced into the host stage, or a full-screen stage written
  whole, in a `webgpu` section the wgpu drawing device reads. Before, every
  material and render step a data plugin brought was off there, on the
  backend Linux draws with by default.

- **A moving caster behind a static one no longer lifts its shadow on
  OpenGL ES.** On a device without `DeviceFeature.fragmentDepth` the
  directional shadow keeps no atlas of static casters to copy into each
  redrawn tile, since the copy there carries colour without depth and a
  dynamic caster behind a static one wrote its farther depth over the
  static shadow. Every caster is drawn into the tile instead: exact, and
  slower where many casters are marked `shadowIsStatic`. Every other
  device keeps the copy.
- **A pick on a device of one colour attachment answers without a
  depth.** `beginRenderPass` refused the two-attachment id pass on
  Impeller's OpenGL ES path, so every pick by pixel threw there; it now
  picks the id alone, and the depth and position come back null.
- **Every cap says what it turned away, in one list.**
  `FrameResult.overflows` holds a `ResourceOverflow` (the resource, its
  capacity and how many it dropped) for each bounded resource that left
  something out of the frame, and `FrameResult.overflowOf` finds one by
  name. The renderer reports lights past 32, point-shadow rows past 6 and
  fog volumes past `FogVolumeNode.maxDrawn`, which used to be dropped
  without a word. A contributor reports through
  `RenderServices.reportOverflow`, which does nothing unless the renderer
  overrides it. A resource reported twice in a view keeps the larger count,
  a held frame repeats the previous list, and a frame where everything fits
  allocates nothing.
- **Feature edges sit on their faces the same way on every backend.**
  `FeatureEdgeDraws` no longer borrows the top material depth layer, which
  became a device depth bias on some backends and draw order on others;
  edge line sets set the polyline stage's own `depth_bias` (the same
  constant and slope factor as before), with its signs turned for a
  reversed-depth pass.
- **Fog where it is placed.** `FogVolumeNode` is a box or a sphere
  (`FogVolumeShape`, its unit cube or the sphere inside it, scaled by the
  node) of fog with its own `density`, `color` and soft `edge`, kept by
  `Scene.fogVolumes`. The volumetric fog's march adds each one's σ where a
  step falls inside it and scatters the light it catches by its colour; at
  most `FogVolumeNode.maxDrawn` (8) a frame, first attached first, hidden
  or density-less ones skipped. With one placed the march runs even when
  `VolumetricFogSettings.density` is nought; with none, and the setting
  off as it is by default, nothing changes.
- **The depth a camera saw, on the CPU.** `Renderer.createSceneDepthReading`
  hands out a `SceneDepthReading` the renderer keeps up to date while it
  is open: each frame through one full-frame view reduces its depth (the
  hi-Z pass, now run while a reading is open whatever `occlusion` says)
  and reads it back, on the GPU backends and the software one alike.
  `sample` answers, for a point in scene space, a `SceneDepthSample` with
  the surface's depth, the point's, where the surface is and which way it
  faces. A move of the scene's origin drops the reading until the next;
  closing the last reading stops the pass.
- **A Basis Universal encoder.** `encodeUastc` and `encodeUastcBlock`
  write UASTC LDR 4×4 from RGBA8: mode 8 for a block of one colour, the
  closer of modes 5 and 18 for an opaque one, mode 14 for one with alpha,
  each texel at the level that decodes nearest it.
  `writeKtx2(dataFormatDescriptor:)` writes a descriptor before the
  key/value data and starts each level on sixteen bytes;
  `uastcDataFormatDescriptor(alpha:)` is the one a UASTC file needs, so
  the loader and other Basis readers know what they hold.
- **A decoder hears what the project says to its plugin.**
  `ModelLoadRequest.importSettings` carries the `<pluginId>.<option>`
  keys of the asset manifest's rule for the file, empty unless a caller
  passes them, and `ModelDecodeContext.settingsOf(pluginId)` answers a
  decoder's own by option name without the id.
  `ModelDecoders.withDecoders` keeps them on the request it sends.
- **A part's edges inked over any look.** `RenderSettings.edges`, an
  `EdgeSettings` (off by default), draws the feature edges of every opaque
  mesh on its `layerMask`: creases where the faces turn by more than
  `creaseAngle` (45 degrees), the rims of open surfaces while `boundaries`
  is on, `width` pixels across in `color`. The edges are found from the
  geometry once per mesh, not from the surface buffer, so they need no
  look, no buffer and no pass of their own: the scene pass draws them as
  line sets over the faces, kept while the mesh is drawn and given back
  after. Skinned, morphed and instanced meshes, line sets and cards are left
  out. `findFeatureEdges(mesh, creaseAngle:, boundaries:)` is the finder on
  its own, segments in the layout a `LineSetNode` takes, with corners
  welded by position so a flat-shaded mesh has edges at all.
- **A scene saves its line sets.** `sceneToModelDocument(root)` turns the
  nodes under a root into a `ModelDocument` for the writers: the hierarchy
  with names and placements, each mesh with source data as a surface in a
  material of its numbers, and each `LineSetNode` as `ModelDocument.lines`
  with its colours, the primitives it draws now. `GltfWriter` writes those
  as `LINES` and `POINTS`, so a CAD part built or edited at run time keeps
  its edges in the file. What a document cannot carry (textures, skins,
  instances, cards, geometry without its source) is named in its
  `warnings`. `PlainModelDocument` takes `lines`.

- **A stereo pair in one scene pass.** `RenderSettings.multiview` (off by
  default) draws a frame's views into the layers of one target in a single
  pass on a device with `DeviceFeature.multiview`: one render list culled
  against every view, each draw recorded once through the first view's
  matrices and carried to the others by `RenderPassDescriptor.viewTransforms`,
  the layers then copied to the views' rectangles so every later pass reads
  the picture it always read. On the software rasteriser the pair comes out
  byte for byte the pair drawn a viewport at a time, with the scene's draws
  recorded once instead of once an eye. Where the frame cannot (no
  multiview, views of different sizes, the surface buffer read or the depth
  kept, clustered lights, billboards, planar reflections) it draws as before
  and `FrameResult.multiviewDeclined` says why; `FrameResult.multiviewViews`
  counts the views drawn at once. A multiview pass multisamples nothing,
  which `msaaDeclined` names.
- **The room hides what is behind it.** `EnvironmentOcclusionNode`
  reads the surface buffer's depth and the room's (`EnvironmentDepthNode`)
  and, inside the view the depth was measured from, takes the scene's
  light away where the room is nearer, colour and alpha together, faded
  over `feather` metres (5 cm), so a runtime blending the frame over its
  camera shows the hand in front of the model. It runs after the scene,
  before any post step; a bundle without the `EnvironmentOcclusion` stage
  draws the picture unchanged. `EnvironmentDepth.fromView` says how a
  depth image sits on its view (WebXR's `normDepthBufferFromNormView`),
  the identity unless given, and a distance of nought occludes nothing,
  as infinity does.
- **A pick names the splat or the point under the cursor, beside the
  mesh.** `PickRequest(u, v, contributors: ContributorHits())` has the
  frame that answers the pick ask every active contributor's new
  `PassContributor.hitTest(ContributorHitContext)` along the ray through
  the point; each answers a `ContributorHit` (the contributor, the node it
  draws for, the element's index, the distance along the ray and the
  `point` in the scene, each optional), held nearest first in the
  `ContributorHits` before the pick's future completes. `PickResult` still
  names a mesh and only a mesh. `SplatContributor` answers the splat the
  ray passes within one deviation of, `PointCloudContributor` the point
  whose square it crosses, sized in pixels through
  `ContributorHitContext.metersPerPixel`. A contributor that does not
  override `hitTest` is never hit, and a request without `contributors`
  asks none.
- **A pick says how far away it landed, and a contributor's hit is held
  to the picture.** `PickResult.depth` (along the pick's ray from the near
  plane, the measure `ContributorHit.distance` uses) and
  `PickResult.point` (in scene space) are read off the frame that
  answered the pick: a pick of a point draws the id pass through the new
  `ObjectIdDepth` stage, which writes each surface's depth on the view
  axis beside its id into a second RGBA8 target, read at the same pixel, so
  the depth is the drawn pixel's own — skinned, morphed, masked and cut —
  on every backend. A bundle without the stage picks as before, with no
  depth; `captureObjectIds` still draws the id alone. The contributors'
  hits now answer what the eye sees: a hit the section cut took away is
  dropped (`ContributorHit.clippable`, true by default;
  `ContributorHitContext.clipping` hands the cut to `hitTest`, and a
  point cloud steps past its cut-away points to the nearest left), and a
  hit behind the mesh under the point is dropped (`ContributorHit.occludable`,
  true by default). `ContributorHit.part` names which of a contributor's
  own things the element counts in. Splats keep answering through a cut,
  as they are drawn through one.
- **A tap finds the overlay's handle.** `MeshOverlay.hitTest` answers the
  nearest triangle of `handles`, `fill` or `handlesThrough` the ray passes
  through and the nearest line of `lines` or `linesThrough` it passes within
  `lineHitPixels` (8) of, with the batch as `ContributorHit.part` and the
  primitive's first vertex as its `element`. Never cut; what was written
  inside `throughGeometry` is not hidden by the model it is drawn through.
- **A node draws part of a scene, in one look, from either side.**
  `SceneEncodeRequest` takes `layerMask` (a mesh sharing no bit with it is
  left out), `meshes` (these, in order, instead of every mesh of the
  scene), `cullMode` (instead of each material's) and `overrideMaterial`
  (every mesh drawn with it, keeping its own geometry, skin and
  transform), so a back-face pass of one model or a single-colour pass of
  one layer needs no scene of its own. Each is null by default, which
  draws what rc.2 drew.
- **A round softbox throws a round highlight.** `AreaLightShape.disc`
  is a disc `width` across along +X and `height` along +Y (an ellipse
  where they differ), emitting from its −Z face as a panel does,
  integrated as the octagon of its own area: its diffuse is within half a
  per cent of the disc's and its highlight is round. `ShaderLightType.disc`
  is its code.
- **A strip light lights all round.** `LightNode.areaShape` takes
  `AreaLightShape.tube` beside the `rectangle` it always was: a tube
  `width` long along the node's +X and `height` across, lit as the
  rectangle it shows each point (its length by its diameter, turned about
  its axis to face the point), so a neon bar lights the ceiling as it
  lights the floor. `ShaderLightType.tube` is its code and `ofLight` picks
  it. Rectangles draw as before.
- **Walking through a doorway crosses from one room's reflection to the
  next.** A mesh inside two `ProbeBox`es' `blendDistance` bands reads
  both probes mixed by weight (the second's share rounded to eighths), from
  a cube the renderer mixes on the device through the new `ProbeBlend`
  stage and keeps while a mesh asks for it; boxes that should blend
  overlap by their bands. Without the stage, or for two probes of
  different face sizes or levels, the mesh takes the probe with the more
  weight. `Renderer.memoryReport` lists the mixed cubes.
- **A probe in a room reflects its walls in place.**
  `ReflectionProbeNode.box` takes a `ProbeBox` (`size`, `center` from the
  probe, `blendDistance`): the metal-rough stages follow the reflected
  ray from the fragment to the box's wall and read the cube towards that
  point, so a floor near the door reflects the wall behind itself and not
  the one behind the probe. A mesh whose bounds centre is in a box takes
  that probe (the more weight, then the smaller box) instead of the
  nearest by `radius`; the box turns with the probe about the vertical.
  `boxWeightAt` and `boxTurn` answer what the renderer asks. Probes with
  no box draw as before.
- **A warming phone lowers its quality before it throttles.**
  `AdaptiveQuality.recordFrame(thermalPressure:)` takes the device's
  thermal pressure (`DeviceReading.thermalPressure` from `flutter3d_app`),
  and above `AdaptiveQualitySettings.thermalStart` (the warm step) the
  budget aimed at shrinks towards `thermalShare` of it where the system
  throttles hard. `QualityContext` carries the pressure to a policy. Null,
  as every caller of rc.2 passes, is the whole budget.
- **One effect off before every effect thinner.**
  `AdaptiveQuality.recordFrame(passes:)` takes the frame's timed passes;
  with them, a row that stops fitting is kept by switching off the
  costliest of `AdaptiveQualitySettings.sheddable` that ran (the fog, the
  shafts, the screen-space effects, the lens's), and the row only drops
  when none is left. `stepsShed` names them, `apply` draws without them,
  and they come back, last first, once there is room. Without `passes`
  the controller behaves as before.
- **A tap names the copy it hit.** `PickResult.instanceIndex` says which
  instance of an `InstancedMeshNode` is under the point, and
  `ObjectIdFrame.instances` and `instanceAt(x, y)` say it for every pixel
  of `captureObjectIds`, so one atom of fifty thousand drawn as one batch
  can be selected. `f3d.object_ids` moves to encoding revision 2
  (`FrameResourceIds.encodingOf`): ids are runs handed out in the order
  drawn, one for a mesh and one a copy for a batch, its instance `i` at
  its first id plus `i`, where revision 1 gave a batch one id for all its
  copies. A node that reads the texels checks the number.
- **A ray finds the copy it hit.** `Raycaster` tests an instanced batch a
  copy at a time, the mesh under each copy's `readTransform` inside the
  node's, on its triangles, and `HitResult.instanceIndex` names the copy.
  It hit the batch's box before, approximate: a ray through the gap
  between two copies now misses, as the picture and the pick pass say.
- **A ray finds the point it passed.** `Raycaster.intersectPoints(cloud,
  radius:)` answers a `PointHit` naming the point of a `PointCloudNode`
  nearest the eye among those within `radius` metres of the ray, by its
  index in `positions` (`instanceIndex`), a cloud's instance; a file's cloud walks its
  octree, a live one its points.
- **A selected copy is outlined, not its batch.**
  `RenderSettings.highlightedInstances` takes `InstanceRef`s (a batch and
  an index, a value) and draws a box round each copy as `highlighted`
  draws one round a node; `InstanceRef.sceneBounds` is that box. Empty by
  default.
- **A CAD model keeps its edges.** glTF's `LINES`, `LINE_STRIP`,
  `LINE_LOOP` and `POINTS` primitives are read into
  `ModelDocument.lines`, a `ModelLines` per node that draws one: its
  points, `COLOR_0` as four linear floats a point, its material and the
  node's transform, strips and loops rewritten as the segments they draw
  (`GltfPrimitiveMode.toLineList`), and `computeBounds` takes them in, so
  a wireframe frames by its edges. They were left out with a warning
  before. `lines` is a getter with an empty default, as `splats` is, so a
  document written against rc.2 compiles as it was; `MeshData` stays
  triangles. `GltfWriter` writes them back on their nodes' meshes as
  `LINES` (strips and loops as the segments they were read as) or
  `POINTS`, with `COLOR_0` and the material, so an import and export keeps
  a CAD model's edges; it no longer warns about them.
- **Edges, wireframes and rays draw as lines, in one draw.**
  `LineSetNode` draws separate segments (pairs of points, or the pairs an
  index list names) or points as squares, coloured per point, `width`
  pixels across or, with `sizing: PointSizing.scene`, metres in the world;
  both are one number the vertex stage reads, so changing them rebuilds
  nothing. `LineSetNode.live` holds room for `capacity` segments and
  `write` copies a frame into it in place, drawing up to the last one
  written. Its points are float32 in the node's space.
- **A slicer shows layers 1 to N of one buffer.** `MeshNode.drawRange`
  takes a `DrawRange(first:, count:)` of the mesh's indices, drawn through
  the HAL's index window on every backend, so moving the window costs the
  next frame and no upload. `instanceCount` draws the first instances of
  an instanced node, and `shadow` gives the shadow maps a window of their
  own: a cut-away still casts the whole model. Null, the default, draws
  everything as before. What the range hides cannot be hit: the pick pass
  draws the same window, and `Raycaster` tests only the triangles in it
  and the copies it draws, so a click on a layer above the slider finds
  what is under it.
- **A pass of an application's own can tell marked parts from the rest.**
  `MeshNode.maskColor` writes its values, as data, into the new frame
  resource `FrameResourceIds.nodeMask` where the scene shows the node,
  and `FullscreenEffect(readsNodeMask: true)` reads it as
  `node_mask_texture`: a configurator's glow round the picked part, a
  scanner's tint over enemies. The mask is registered only on a frame
  where a placed node reads it and drawn only when something is marked;
  otherwise the reader gets a transparent texel.
- **Reflections can march at half the picture's size.**
  `ReflectionSettings.resolutionScale` (a quarter to one, default one)
  runs the march on a smaller target that holds only the change the
  reflection makes, then adds it at full size, so a showroom floor on a
  phone or in a browser costs about a quarter of the march at half while
  the picture under it stays sharp. One draws as before.
- **A caller's effect can read its own last frame.**
  `FullscreenEffect(history: true)` binds what the effect drew the frame
  before as `history_texture` (`historySlot` renames it), kept by the
  node at the picture's shape, so trails, afterimages and accumulating
  effects need no engine change. `resetHistory()` starts over after a
  cut; `historyFrames` says how many frames the history spans. A device
  without texture copies draws the stage twice instead. Off by default.
- **The shapes of a collision world draw as lines.** `DebugDrawColliders`
  on `DebugDraw` adds `addOrientedBox`, `addCapsule` and `addContact` (a
  cross and its normal), each turned by an optional `Quaternion`, and
  `ColliderColors` names a colour for level geometry, a moving and a
  sleeping body, a trigger and a contact. `flutter3d` exports both.
- **On a `ValidatingDevice`, a frame-graph node is held to its
  declarations.** The renderer opens a declaration around each node's
  `execute` with the textures and buffers its `reads` and `writes` are
  bound to, among everything the frame holds, so a node that draws into a
  resource it declared only as read, or touches one it never named, is
  reported as `undeclaredWrite` or `undeclaredRead` with the node's name.
  The validator is asked for as an extension (`DeclaredUseChecks`), so a
  recorder or a mask around it does not hide it. On any other device
  nothing changes.
- **Breaking: three open lists grow.** `PhotoAlpha.values` gains `glow` at
  its end, `PipelineNode.keys` gains `when`, which a node now reads, and
  `LightingModel.values` gains `subsurface`, `cloth`, `hair`,
  `terrainLayers`, `grass` and `shadowCatcher` after `normals`, then
  `polylinePatterned` and `pbrLayeredFull`. Every
  value and key before keeps its name and order; a `switch` that lists
  every value by hand adds the new ones; `LightingModel.builtIn` is
  unchanged.
- **A hub model loads.** `HubAssetSource.read` reads through
  `HubClient.shared` (the device's cache, then the hub and its mirrors,
  every file hash-checked) with the source's `cache` policy, and tells
  `AssetRead` its progress; it refused every read as `offline` before.
- **Breaking: fine metal ridges stop shimmering, by default.**
  `RenderSettings.specularAntiAliasing`, on, widens the metal-rough
  model's lobe by how fast the interpolated normal turns across the
  pixel, so a highlight narrower than a pixel stops jumping between
  pixels on ridged, knurled or grilled surfaces. Frames of polished
  curved surfaces change slightly; flat ones draw the same bits. Nothing
  fails to compile; `specularAntiAliasing: false` draws the highlights
  rc.2 drew.
- **A glint glows the same wherever it lands.**
  `BloomSettings.fireflySuppression` thresholds each pixel of the first
  step on its own instead of the quad's luminance-weighted average, so a
  moving speck no longer flashes in the bloom, and
  `BloomSettings.highlight` rolls what passes the threshold off towards a
  luminance, so a blinding pixel blooms like a bright one. Both off.
- **An orthographic view fits its window five ways.**
  `OrthographicProjection` takes `fit` (`OrthographicFit.height`, the
  default and what it always did, `width`, `contain`, `cover`,
  `stretch`) with a `width`, a `pixelsPerUnit` that keeps a world unit
  the same number of pixels at any window size, and `zoom`, `offsetX`
  and `offsetY`; `.fitWidth`, `.contain`, `.cover`, `.stretch` and
  `.pixelPerfect` name them. `viewHeightFor`, `viewWidthFor` and
  `resolvedAt` give the extent a frame sees, and
  `CameraNode.drawnProjection` the lens at the size the renderer last
  drew the camera (`CameraNode.drawnAt`).
- **A level of detail sees the view a pixel-size camera draws.**
  `LodGroup` measures through `CameraNode.drawnProjection` and the view's
  height after fit and zoom, so an orthographic camera at a
  `pixelsPerUnit` picks its levels by the pixels it covers and not by its
  fallback box. A `CropProjection` cut from such a lens (a window or a
  photo tile) resolves at the whole frame's size, and every tile picks
  the level the whole frame would. `CameraNode.drawnRequest` gives the
  size the camera was last drawn at.
- **The studio a product is lit by can stand behind it.**
  `SkySettings.showsEnvironment`, off by default, draws
  `Scene.environment` as the sky when no `cubemap` is given. A cube sky
  turns with `Scene.environmentRotation`, as its light does, and a float
  cube (an environment built from a Radiance file) is read as the linear
  light it holds instead of being decoded from sRGB a second time.
  Eight-bit cubes draw as before.
- **A glTF written back keeps its environment.** `GltfWriter` writes
  `ModelDocument.imageLights` as `EXT_lights_image_based` and the light
  the scene names on its scene, so a file read and written again is lit
  the same.
- **A loaded VRM hands its springs over, and a graph keeps its own.**
  `ModelDocument.rootExtensions` gives a file's root `extensions` as its
  JSON holds them, and `SpringBoneGoal.fromDocument` reads the chains of
  `VRMC_springBone` off a loaded model. `SpringBoneGoal.toVrm` writes
  chains back in that shape, and `AnimationGraphJson.encodeGoals`,
  `decodeGoals`, `goalsIn` and `keepGoals` keep a graph's springs in a
  document's `extras` under `animationGoals`, by the graph's name. A goal
  aimed at a live target is refused by name, since a file cannot hold it.
  `keepGoals` merges: it replaces the springs of the graphs it is given
  and keeps every other key of theirs, and every graph it is not given,
  so a goal kind a later version keeps there survives a save.
- **Terrain and grass.** `LightingModel.terrainLayers` lays rock on what
  is steep, snow on what is high and a painted mask over both, its layers
  and rules in a `TerrainLayersInfo` block and its atlas and mask through
  `extraTextures`. `LightingModel.grass` brings its own vertex stage, plain
  and instanced, drawn in the shadow passes too, with the wind, the clock,
  the eye and the distance the blades thin over in a `GrassInfo` block.
- **Skin, fabric and hair.** `LightingModel.subsurface`, `.cloth` and
  `.hair` draw what metal-rough cannot, each with its numbers in a block
  of its own through the slot table (`thickness`, `sheenColor`,
  `primaryShift` and the rest, set through `RenderMaterial.parameters`)
  and the subsurface model a thickness map through `extraTextures`.
  `LightingModels.named` reads `"subsurface"`, `"cloth"` and `"hair"` in
  any document; `LightingModel.builtIn` is unchanged, so no golden moves.
- **Point clouds, from a file or a sensor.** `decodePointPly` (ASCII and
  binary, colour or intensity) and `decodeLas` (1.0 to 1.4, point formats
  0 to 10) read a `PointCloud` measured from its own origin.
  `PointCloudNode` stands at that origin, keeps a `PointOctree` and draws
  under a `budget`, each visible cell thinned by an even stride;
  `PointCloudNode.live(capacity)` takes `write(positions, {colors,
  offset})` as frames arrive. `PointCloudContributor` draws the points as
  squares turned to the eye on every backend, `pointSize` pixels or metres
  across, and takes away what `RenderSettings.clipping` cuts.
- **Cards turn to the eye, and text stands in the scene.**
  `BillboardNode` turns a card to each view before its list is built
  (`BillboardMode.screen`, `axial`, `fixed`) and can hold a height in
  pixels (`screenHeight`), told the view it faces as one `BillboardView`;
  `SpriteNode` draws a frame of a sheet on one.
  `TextNode` draws a label from a signed distance field in a shared
  `TextAtlas`, cut sharp at any size by the alpha cut every stage has; a
  `TextRasterizer` (the platform's text engine, injected) lays the run
  out from one `TextRasterRequest`, which later inputs to layout join as
  members, and `TextDirection3D.auto` reads right-to-left text from its
  first strong letter. A rasteriser that answers later fills the atlas through
  `TextAtlas.load`, `TextNode.load` and `TextNode.setText`.
  `Scene.billboards` lists the cards.
- **A model can be cut open.** `RenderSettings.clipping` takes a
  `ClippingSettings` of up to six `ClipPlane`s and a `ClipBox` that keeps
  its inside or cuts it away; `MeshNode.clippable` keeps a node whole.
  The cut is discarded where the surface is read, so the depth pre-draw
  and the pick follow it, and `Raycaster.clipping` passes a ray through
  what is cut. `ClipPlane.ofNode` and `ClipBox.ofNode` read a cut from a
  node a gizmo drags; `DebugDraw.addClipping` draws it.
  `Renderer.drawsClipping` says whether the device's lit stages carry
  the cut. A lit draw writes it into FragInfo's last members, the depth
  pre-draw and the pick bind it as `ClipInfo`; how it is packed stays
  behind the renderer, and `ClippingSettings.maxPlanes` is a getter, so a
  minor may raise the six. Off by default: what is written cuts nothing
  and no picture moves.
  Section caps (`ClipPlane.cap`) are a 1.x addition.
- **A cut node draws through the stage that discards.** While
  `RenderSettings.clipping` reaches a node, its opaque material is drawn
  through the lighting model's full stage instead of the opaque variant,
  which the GPU compiles without the cut; a node the cut does not reach,
  and every node once it is off, keeps the variant and its early depth.
  `Renderer.drawsClipping` is now true on Impeller, WebGL2 and WebGPU.
- **A scan reads as a shape.** `PointCloudContributor.eyeDome` takes an
  `EyeDomeLighting(strength, radius)`, off by default: each point is
  darkened by how far it sits behind the front-most points of its cloud
  round it on screen, so a cloud with no normals shows its edges and
  steps. Done on the host while the squares are built, so it is the same
  on all four backends and costs nothing while the view is still.
- **A chosen colour reaches the screen as it was chosen.**
  `RenderMaterial.displayReferred`, off by default: the surface is drawn
  after the scene into a layer of its own, tested against the scene's
  depth, and laid over the finished picture past the exposure, the tone
  curve and the grade, so a label or a widget keeps its exact sRGB under
  ACES. A frame that holds one draws one sample a pixel and says why in
  `FrameResult.antiAliasing.msaaDeclined`.
- **A still keeps its glow over a page.** `PhotoAlpha.glow`: as `keep`,
  and where bloom, a flare or an additive sprite adds light over the
  transparent background the alpha rises to the brightest channel, so the
  halo survives a straight-alpha PNG. Raised before the finish, so grain
  makes no coverage of its own.
- **One pipeline file for the phone, the desktop and the headset.** A
  node of an `f3d.pipeline` takes an optional `when:` (`tier`, `backend`,
  `view` tags, `eye`), and a new `offWhen` list switches steps off where
  its `when` holds; both are optional fields of version 2, which an rc.2
  reader keeps as unknown. `PipelineCondition`, `PipelineFacts`,
  `PipelineStepsOff`, `PipelineDocument.stepsOffFor` and `resolvedFor`
  read them; `RendererSteps.fromDocument` places a conditional node that
  runs in the frames it holds for (per view in a stereo frame), and
  `settingsFor(facts:)` and `pipelineFacts()` ask about this renderer's.
  A key a later minor adds to `when` makes it not hold.
- **A view names the pipeline it draws with.** `CameraViewSettings`
  gains `pipeline`, `tags` and `eye`: a view leading a frame switches off
  what its pipeline's `off` and matching `offWhen` say, so a mirror drawn
  by a view of its own drops its post-processing.
- **A compute step's inexact operations are read off its kernels' trees**
  (`ComputeKernel.inexactOperations`), so an integer division no longer
  keeps a bit-exact workload off a GPU.

- **A world streams its cells by distance.** `CellStreamer` asks a
  `ResourceCache` for the cells within `loadRadius` of a viewer, nearest
  first, ranks what it holds and waits for by distance, lets go of what is
  past `unloadRadius` (telling `onLeave` first) and asks only for what
  the memory budget has room for: with `expectedSize`, counting the loads
  on their way and what the cache could evict, so a walk stays within its
  limit. `stateOf` answers each cell's `AssetLoadState`. Cells are any
  key, found and measured by two functions (`flutter3d_sim`'s `WorldCellGrid`
  has both). `ResourceCache.trim` evicts what nobody holds while the
  budget is over, which a release alone does not, and `unheldBytes` says
  how much that could free. `onEnter` and `onLeave` are each handed one
  `CellChange`: the cell, its value, the viewer, the distance and a
  `CellChangeReason` (`entered`, `outOfRange`, or `disposed` for every
  cell `dispose` lets go), so a game keeps the state of a cell it walked
  away from and not of a world it tore down.
- **A marker reaches whoever listens.** `AnimationPlayer.onMarker` and
  `AnimationGraph.onMarker` hand back a `Registration` and tell each
  marker in clip order, once per pass, through a loop's wrap.
  `PassedMarker.clip` says which of a player's clips carried it.
- **Hair swings after the head that carries it.** `SpringBoneGoal` is a
  chain of `SpringJoint`s laid on an `AnimationGraph`'s pose as one of its
  goals: each bone's end carries on its swing less its drag, is pulled
  back towards the clip's pose by its stiffness and down by its gravity,
  and is kept at the bone's length and out of `SpringCollider` balls and
  capsules. It swings in the world `modelToScene` names, so a character
  who runs or turns leaves its ponytail behind; it moves on the graph's
  steps with nothing but sums and square roots, and a snapshot keeps it.
  `SpringBoneGoal.fromVrm` reads the chains of a VRM 1.0
  `VRMC_springBone` extension.
- **A look is shared down the neck and into the eyes.** `LookAtGoal`
  turns a chain of `LookJoint`s, chest to head, each taking its share of
  the yaw and pitch still wanted, clamped to its own limits left, right,
  up and down, and then turns each eye from where it stands within its
  own; on the graph's steps and the same on every replay.
- **A light can carry its own shadow.** `LightNode.shadow` takes a
  `LightShadow` (bias, normal offset, resolution, distance, softness),
  each field null meaning the frame's `ShadowSettings`. The sun's
  replaces the frame's for its cascades. A lamp's is its atlas row's,
  drawn at up to the atlas tile.
- **An area light casts a shadow.** A rectangle told to cast takes a cube
  row from its centre, softened by its own size.
- **A texture says whether it is linear.** `TextureColorSpace` on
  `uploadEncodedImage`/`uploadRgba8` and `TextureColorSpace.assign`. A
  linear texture in a colour slot is no longer decoded twice. Fixed: a
  texture in an sRGB format is decoded once.
- **A load says where it stands.** `ResourceCache.loadStates` streams
  every move of its loads as an `AssetLoadState`, an open set (queued,
  loading, decoded, uploaded, failed), and `loadStateOf` answers one key;
  a loader says decoded through `reportLoadState`, and
  `decodeModelInIsolate` tells the same moves to `onLoadState`, as
  `AssetLoadTransition`s keyed by the source. A
  failure is said once, through `onIssue`, and the state carries no
  error.
- **The device is told each frame's number and its end.**
  `Renderer.render` opens the device's frame with
  `beginFrameWith(DeviceFrameInfo(frameId: …))` and calls `endFrame()`
  after the last pass is submitted, and after a frame that throws, so
  every start a backend hears is matched by an end.
- **A node hears its device come back.** `RenderNode.restored(RestoredContext)`
  is called on every node placed in a renderer after `recoverFromLoss` and
  when `Renderer.create(replacing:)` takes the nodes over, so a borrowed
  renderer no longer leaves plugin nodes holding spent handles.
- **A quarantined node is reported.** `RendererSteps.onFault` hears each
  node's first failure as a `PluginFaulted`.
- **WebGL2's headers have an asset.** `runtimeShaderHeadersAsset`
  (`flutter3d_generated/shaders/engine_glsl.json`) is where a view reads
  the engine's GLSL headers for run-time materials, and the refusal for a
  build without them names it.
- **The orbit idles on a turntable.** `OrbitController.autoRotateSpeed`
  turns the view in `update`, swinging back at yaw limits; `isMoving`
  says when to keep drawing.
- **`capturePhoto(alpha:)`.** An open `PhotoAlpha`, `opaque` by default;
  `keep` hands the frame's coverage on, premultiplied, marked on
  `PhotoRows.alpha`.
- **A highlight out of focus takes the shape of the iris.**
  `DepthOfFieldSettings.blades`, `bladeRotation` and `bladeCurvature`
  draw the polygon of a stopped-down lens; nought blades, the default, is
  the round aperture to the bit. `DepthOfFieldQuality` (`low`, `medium`,
  `high`, `ultra`) and `withQuality` set the taps and the largest circle.
- **A reflection fades with depth, goes glossy, and says why it is
  there.** `ReflectionSettings.fadeStart`/`fadeEnd` thin it out with
  distance; `glossyRoughness` keeps it on rougher floors, read through
  the GGX lobe; `debugView` takes an open `ReflectionDebugView`
  (`reflection`, `confidence`, `distance`). All off by default.
- **Grain can move.** `LookSettings.animatedGrain`, off by default,
  changes the grain's pattern every frame, pinned to `Renderer.frameIndex`
  so a frame is the same on every run; it comes round every 61 frames.
- **SMAA is tuned at run time.** `AntiAliasSettings.smaa` takes a
  `SmaaSettings` (threshold, local contrast, search steps) with the
  method's presets `low`, `medium`, `high` and `ultra`; the default is
  ultra, what the pass always ran.
- **A panorama can be read between its pixels.**
  `EnvironmentMap.equirectToCubeFaces(bilinear: true)` blends the four
  pixels around each direction, across the seam; nearest stays the
  default, so the recorded cubes are the same bytes.
- **The environment turns and dims.** `Scene.environmentRotation` turns
  it about +Y in radians, reflections and diffuse light together, and
  `Scene.environmentIntensity` scales its share over `ambientIntensity`.
  Nought and one by default; a reflection probe takes neither.
- **A studio photograph keeps its sun.** `EnvironmentMap.fromHdr(device,
  HdrImage, {size, levels})` cuts the faces from the floats, uploads them
  as half floats and convolves them on the device through the probe's
  `ProbePrefilter` stage into a cube of the HDR colour format, each level
  reading a box-filtered copy at twice its size. It needs
  `DeviceFeature.renderToMipLevel`; the eight-bit `from…` builders are
  unchanged.
- **A floor that shows only its shadows.** `LightingModel.shadowCatcher`
  is see-through where the lights reach and darkens by the share of their
  strength a shadow takes; the base colour is the shadow's, its alpha the
  strength. Drawn blended; not in `builtIn`.
- **A glTF file's own environment is read.** `EXT_lights_image_based`
  becomes `ModelDocument.imageLights` (`ModelImageLight`: the levels' face
  images, rotation, intensity, coefficients, and `yaw`) and
  `sceneImageLight`; `EnvironmentMap.fromImageLight` decodes the faces as
  sRGB into a half-float cube with the file's chain.
- **A picture behind the scene.** `SkySettings(backdrop:, backdropFit:)`
  draws a 2D texture in the sky's place, pinned to the view and fitted by
  `BackdropFit.cover`, `contain` or `stretch` (an open set); it wins over a
  cube and the air while set.
- **A first-draw hitch names the material that paid.** `PipelineStall`
  gains `materialName` and `node`, the `RenderMaterial.name` and the node
  of the draw whose bind linked the pipeline, and `toJson`; the depth
  pre-draw's pipelines are timed and reported like the lit ones.
- **A stage can be asked what it takes.** `Renderer.reflectShader(name)`
  and `Renderer.reflectMaterial(material)` answer a `ShaderReflection`
  (blocks with their member layouts, samplers; null where the library
  cannot say) and a `MaterialReflection`, the pair a material draws
  through.
- **The pass that wrote the NaN is named.** `Renderer.valueTracer` takes a
  `ValueTracer`, which reads back every resource each pass writes, after
  the pass, and names the first that left a NaN, an infinity or a value
  outside its range (`ValueTrace.first`: pass, resource, texel, value).
  A node declares a range with `FrameGraphBuilder.declareRange` and a
  `ValueRange`; the engine's scene colour, bloom and occlusion have
  theirs. Debug builds only unless asked, and only where floats can be
  read back: a resource that cannot be is listed as unchecked, with why.
- **The two surfaces that flicker are named.** `DepthConflictProbe.find`
  takes a scene and a camera and answers every pair of nodes whose faces
  lie in one plane, closer than a few of the depth buffer's steps at their
  distance (`DepthPrecision`), and overlap: the nodes, the area they share,
  the gap and where. Nodes on different `depthLayer`s are left out.
  `CoplanarOverlapFinder` asks the same of any triangle soups.
- **A specular-glossiness glTF reads as metal-rough.** A material with
  `KHR_materials_pbrSpecularGlossiness` and no metal-rough of its own is
  converted on read: metalness solved from the factors, the base colour
  blended between diffuse and specular, roughness from glossiness, the
  diffuse texture as the base colour. A specular-glossiness texture is
  converted texel by texel with the diffuse texture and the factors into
  a base colour image and a metal-rough image appended to the document's
  images, once per pair; one that does not decode (not a PNG or a
  baseline JPEG), or that reads through another UV set or transform than
  the diffuse, is named in a warning and the factors stand. A file that
  requires the extension loads.
- **Breaking: the material language reads version 5.**
  `materialLanguageVersion` is 5; every version 4 source reads as rc.2
  read it, and keeps every name version 5 takes. Code that compared a
  source's version with the constant reads the newer number.
- **Breaking: `materialSyntax` reads brackets.** Its punctuation gains
  `[` and `]`, for version 5's uniform arrays; every source that read
  before reads the same, and a tool that tokenises with the constant sees
  a bracket as punctuation where it saw an unknown character.
- **A material reads the frame it is drawn in.** In a `f3dmat 5` source,
  `time`, `deltaTime` and `frame` in every block, `fragCoord` (pixels from
  the top left, on every backend) on the fragment side, and
  `cameraPosition`, `cameraRight`, `cameraUp` and `viewport` in the vertex
  block, for cards and glyphs that face the eye. The time is the frame's
  `MaterialTime` (`MaterialTime.slot` in `RenderSettings`), which a view
  fills from its `TimeSource`, so a replay draws its materials as they
  were; settings that hold none read the renderer's clock.
- **Materials share globals the frame sets once.** `globals { float wind
  = 0.2; }` declares a value every material reads alike, at a default;
  `MaterialGlobals.slot` in `RenderSettings` sets it for the frame, and a
  level carries it as numbers under its name.
- **Five more builtins.** `exp`, `atan2`, `reflect`, `refract` and
  `cross` in version 5, on every backend and in the software evaluator;
  in a computed texture `atan2` is refused by name, since the kernel
  language has no arctangent.
- **A material reads a colour map.** `colormap(lut, value, lo, hi)` in
  version 5 is the colour a table texture holds for a value on a scale,
  clamped to its ends: a heat map, a stress plot, height bands.
- **A full-screen stage reads depth away from its pixel.**
  `sampleDepth(uv)` in a version 5 full-screen stage is the scene's depth
  at `uv`, as `sceneDepth` is at the pixel, for eye-dome lighting and
  normals from depth.
- **A material reads a table of its own numbers.** `uniform vec3
  palette[4] = { … };` in version 5 is a fixed-length array, up to 256
  elements of any of the four types, read as `palette[i]` at the whole
  part of `i` clamped to the array, on every backend, in the software
  evaluator and in a computed texture. It is laid out as std140 lays an
  array, a lane of four floats an element, which is the value a draw sets
  (`MaterialParameter.width`, `MaterialBlockMember.count`); a default is
  one value for every element or one per element. A short table no longer
  needs a texture written through `writeTexture`.
- **A patterned line.** `RenderMaterial.polyline(segment:, gap:, flowSpeed:)`
  cuts a polyline into segments and gaps measured in metres along it, as
  `buildPolyline` counts its distance, and runs them towards its end at
  `flowSpeed` metres a second by the frame's `MaterialTime`, so a route
  shows its direction and a replay draws the same. A patterned line draws
  with `LightingModel.polylinePatterned` (the `PolylinePatterned` stage) and
  keeps following its target; `RenderMaterial.polylinePattern` is the list a write
  into takes effect from. A line given no segment is the solid one it was.
- **The layer textures that were kept are drawn, on request.**
  `LightingModel.pbrLayeredFull` is the layered model with the clear
  coat's own normal map (`RenderMaterial.coatNormalMap`, scaled by
  `clearcoatNormalScale`), the anisotropy texture (`anisotropyMap`, its
  direction turned by the rotation and its blue a multiple of the
  strength) and a specular map (`specularMap`, packed by
  `uploadSpecularMap` from `MaterialExtensions.specularMapSources`). It
  stays inside WebGL2's sixteen samplers by giving up the point lights'
  shadows and the lightmap, so `withLayers` hands it out only with
  `layerTextures: true` and where the material has such a texture
  (`MaterialExtensions.hasFullLayerTextures`); a bundle without the stage
  draws it as `pbrLayered`. `LightingModel.isLayered` answers for both.
- **A full-screen stage reads `uv` from the top on WebGL2 too.** The
  full-screen triangle there pairs `v = 0` with the bottom row, so a stage
  in the material language that placed something by `uv.y`, a shockwave
  spawned three tenths down, drew it mirrored at seven tenths. The emitted
  stage now turns `uv` over by the target's rows (`FragCoordInfo`) and
  turns a sample of `scene` or the surface buffer back, so the picture is
  read where it always was and every backend places the ring alike. A
  texture of the stage's own is sampled at `uv` as written.
- **A GLB whose textures are only WebP opens.** `EXT_texture_webp` is
  read the way `KHR_texture_basisu` is: a texture with no core image draws
  from the extension's `source`, a core image beside it still wins, and
  `GltfWriter` writes a WebP back under the extension and requires it.
  WebP is decoded where the PNGs are, by the browser and by `dart:ui`; a
  decoder that does not read it refuses that one texture at
  `uploadEncodedImage` with a sentence naming WebP and the extension, and
  the rest of the file loads.
- **A glTF extension nothing reads is named.** `GltfLoader` adds one
  warning for every name in `extensionsUsed` that neither it nor a
  registered `GltfExtensionReader` reads, so a node of
  `EXT_mesh_gpu_instancing` that loads as one copy says so; the blocks are
  still kept as `extensionData` and written back.
- **The frame graph snapshot is a declared format.**
  `FrameGraphSnapshot.spec` is the `FormatSpec` of `f3d.frameGraph`, with a
  fixture minted at version 1 that a test reads back byte for byte.
- **A custom pass can read the sun's shadow map.**
  `FullscreenEffect(readsShadowMap: true)`, off by default, binds the map
  this frame drew as `shadow_map_texture` (nearest) and its cascades,
  biases, storage mode and eye as the `ShadowMapInfo` block; a frame that
  drew no map binds a texel at the far plane and says so in `camera.w`, so
  every point reads as lit.
- **Linear fog, and the fog over the sky.** `FogSettings.linear(start:,
  end:)` (or `linearStart` and `linearEnd`) is a ramp from none to all of
  the fog, for the lit stages, the particles, the splats and the points
  alike; `FogSettings.skyBlend` lays the fog's colour over the sky towards
  the horizon in a pass of its own, `fog sky`, registered only on a frame
  that asks. Both off by default. `FogSettings.writeFogInfo` fills the
  `FogInfo` block the way every stage reads it.
- **SMAA searches along diagonals.** `SmaaSettings.diagonalSteps`, nought
  in every preset, walks a run of one-pixel steps either slant and gives
  each edge in it the share the line through the run covers, drifting
  across the steps as the double step at each end says: about a third of
  the error the orthogonal search left at 40° to 48°.
- **The occlusion knows which way is open, and what the reflection sees.**
  `AmbientOcclusionSettings.specularOcclusion`, off by default, has the
  kernel and the horizon method find the bent normal — the mean open
  direction above each point — and take the reflection's share of the
  light by how much of its cone the open cone round it covers, so a glossy
  floor loses the reflection that looks into a wall and keeps the one that
  looks at the sky. Kernel SSAO reads the albedo buffer for it when the
  device has one.
- **The horizon method reads far taps from a depth chain.**
  `AmbientOcclusionSettings.depthMips`, off by default, halves the surface
  buffer's depth three times, each texel the nearest drawn depth under it,
  and a horizon tap past four of the occlusion's pixels reads the level
  whose texel is about the gap it stands for; the near taps read the full
  buffer as before.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the shapes 1.x grows from are classes.**
No public signature names a record; a pick is asked with a `PickRequest`
and answers a `PickResult`; `capturePhoto` hands one `PhotoRows`; a
projection, an occlusion test and three render hooks each take a context
object. Scene-space members say `scene`, a mask is 32 bits, a fade is a
`Duration`, a `LightNode` with no intensity is a sun or a bulb, and
`RenderView` is `CameraView`. A plugin's resources and lighting models are
namespaced, and the material language is at version 4. Fixed: a mesh past
8192 vertices morphs, and a reshaped mesh is picked where it is drawn.
`dart fix` and `migrate` carry most of it; the photo rows, the light's
default and the placement hooks are by hand, each with a TODO.

- **Each frame resource says which encoding it holds.**
  `FrameResourceIds.encodingOf(id)` answers 1 for every engine resource
  and null for a name the engine does not produce. A minor that changes
  what an unfrozen resource holds moves its number, so a node that reads
  one can decline on a layout it was not written for instead of
  misreading it.
- **Breaking: `RuntimeBackends` is a set of `BackendId` aliases.** Each
  constant is the `BackendId` of the same name and `normalize` is
  `BackendId.normalize`, which now knows `wgpu` too; `RuntimeShaders`'s
  `backend` answers a `BackendId` as well. The types changed, but a
  `BackendId` is a `String`, so every read, comparison and `switch`
  compiles as it did and nothing is migrated. New code names `BackendId`.
- **A frame placement belongs to a registration, not a name.** The
  frame's placer kept each compute placement by the node's name, never
  pruned it and kept it across a lost device, so a node cancelled and
  added again was answered from its first registration and a restored
  device was never asked for the kernels the lost one held. Placements
  are kept per registration now, dropped when it is cancelled and when the
  renderer recovers from a loss.
- **A frame draws on a device without 32-bit indices.** The fullscreen,
  sky, shadow, post and decal passes, the debug overlay, `MeshOverlay`
  and the CPU-sorted splats bound their identity index lists as 32-bit
  whatever their length, so a device without `indexUint32` refused the
  first fullscreen triangle. The lists are 16-bit while they fit; only
  the GPU-sorted splat order, which a compute kernel writes, stays
  32-bit.

- **The renderer requires the 1.0 stages, and only those.** The engine
  stages `Renderer.create` refuses a library without are a frozen set,
  the one a 1.0 bundle carries, and a test holds every stage the renderer
  requires to it. A stage the engine adds in a 1.x minor is resolved as
  optional: a library built against an earlier 1.x answers null for it,
  its feature is off and a warning names it, so a backend with a prebuilt
  bundle keeps opening, as the debug twins already do.

- **A frame graph snapshot that cannot be read throws a
  `FrameGraphSnapshotFormatException`**, a `Flutter3dFormatException` and so
  still a `FormatException`, where it threw the SDK's bare one.
- **Breaking: `Scene.addTextureView` and `AssetSources.add` answer a
  `Registration`** that takes back what they added, as their `remove…`
  twins do; a call compiles as before.
- **Breaking: every animation fade is a `Duration` named `fade`.**
  `AnimationGoal.fadeTo` and `AnimationGraphLayer.fadeTo` took the length
  positionally, `AnimationLayer.fadeTo` by name, and
  `AnimationTransition` as a `double` of seconds: three shapes for one
  idea. Each takes `fade:` now, and a transition's crossfade is
  `AnimationTransition.fade`; a graph file keeps seconds, as `duration`,
  and reads as before. `dart fix` and `migrate` rewrite the calls.
- **Breaking: a scene-space value no longer says world.** World space is
  the doubles a `WorldPosition` holds; `NodeHistory.world` is
  `sceneMatrix`, `meshWorld:` on `AnimationPose.jointMatrices` and
  `BakedPoses.of` is `meshToScene:`, and `selectVisibleClusters(world:)`
  takes `sceneMatrix:`. The positional names that said world
  (`Skeleton.update`, `OcclusionBuffer.draw`,
  `AnimationGraph.rootDeltaIn`, `clusterEye`) say scene too. The naming rule now sees a
  bare `world`, a `…World` suffix and a top-level function's parameters.
  `dart fix` renames every use.
- **Breaking: the KTX2 container reader is `Ktx2Container`.** Two classes
  were called `Ktx2Texture`: the engine's, with a `TextureFormat`, and the
  container `formats.dart` reads, with a raw `vkFormat`, kept apart by four
  `hide` clauses. The container takes the name that says what it is, the
  engine's keeps its own, and a structure rule refuses one package
  declaring two types under one name.
- **Breaking: `SceneRegistry` is the package's own.** The extension a node
  registers itself through on attach was documented as unexported and
  shipped anyway, through `scene_graph.dart`'s re-export of `scene.dart`;
  `flutter3d_core.dart` hides it on that path too. A node joins its scene
  with `Scene.add` or `SceneNode.add`, and a structure rule now refuses a
  hidden name that another export puts back.
- **A debug view draws through a debug twin, and only then.** The renderer
  picks the twin of the stage a draw would use, `<stage>Debug` — the plain
  stage's or the opaque variant's — while a view is on for it, the frame's
  or its subtree's own, and goes back to the plain stages when the view is
  off; both pipelines are held, so the switch back links nothing. The
  stages a frame with every view off draws no longer carry the views,
  which cost a phone's GPU a tenth of its frame. A stage without a twin
  draws its light under every view. The material language emits a twin for
  a material lit by the standard model (`emitMaterialDebugStages`,
  `materialDebugStageName`, `emitMaterialFragment(debugViews:)`), at build
  time and at run time alike.

- **Resolves outside the workspace again.** A dev dependency on the
  null backend, an example that is not published, made `dart pub get`
  in the package fail anywhere but this repository; the corpus test
  that needed it runs in the example now.
- **A garment's skeleton is moved onto the body by name.**
  `Skeleton.rebound(root, nameOf:)` keeps the inverse binds and takes the
  nodes under `root` that carry the joints' names, a joint of a skinned
  mesh there before a part named after it, and throws an `ArgumentError`
  naming every joint it does not find.
- **Morph targets are known by name.** `MorphState` takes
  `targetNames:` and answers `targetNames`, `indexOfTarget`,
  `setWeight(name, weight)` (false for a target the mesh lacks) and
  `copyWeightsFrom(source)`, which matches a garment's shapes to a body's
  by name. `ModelPart.morphTargetNames` carries the file's names to it.
- **An orbit flies to a point and keeps to its limits.**
  `OrbitController.animateTo` takes `target:` and `distance:`, moved on
  the turn's ease; `minPitch`, `maxPitch`, `minYaw` and `maxYaw` bound
  `rotate`, `animateTo` and `frameBounds`, the pitch defaulting to the
  limit it always had.
- **A polyline made without a size follows its target.**
  `RenderMaterial.polyline()`'s `viewportWidth` and `viewportHeight` are
  optional: omitted, each draw widens the line against the pixel size of
  the view it is drawn into, so a resize keeps the width with nothing
  written. Given, they win as before.
- **`RenderSettings.dataColors()`: exact colors with smoothed edges.**
  Exposure one, no tone curve, the meter, bloom and the look off, as
  `forMeasurement()` does, but edge smoothing kept: a color scale reads
  true inside a surface and its edges stay blended.
- **A decoder can read its file in ranges.** A `ModelDecoder` whose
  `readsRanges` is true is chosen by the file's name and handed its context
  before anything is read; `ModelDecodeContext.read(range)` is a ranged
  read of the source, and `progress(fraction)` reaches the load's
  progress listener, both through the load's own `AssetRead`, which the
  context carries as `sourceRead`. Any other decoder is handed the whole file as
  before, and may call `read` too, which cuts the bytes it already has.
- **A morphed mesh past 8192 vertices morphs.** `MorphTexture.pack` made
  the delta texture one column a vertex, wider than a device's widest
  texture past 8192 vertices, so the upload was refused and a head of ten
  thousand loaded expressionless. It wraps the vertices into further rows
  at `maxWidth` (the device's `maxTextureDimension2D`, which the model
  loader passes) and says how many in `bands`; the vertex stages, the
  software one with them, address a vertex by `v % width` and `v ~/ width`.
  A mesh that fits one row is packed as it always was. Eight targets a draw
  stays the stated limit, in `InstancedMeshNode.maxMorphTargets`.
- **Breaking: a reshaped mesh is picked as drawn.**
  `DeviceMesh.overwriteVertices` wrote the device buffer and left
  `source`, the copy a raycast reads, as uploaded, so a tap after a
  reshape hit the old surface. It writes the same vertices into the mesh's
  own copy of `source`, which is a getter now (a read compiles as before;
  `DeviceMesh` is final), and `MeshNode` keys its bounds on the new
  `MeshGeometry.version` as well as the mesh, so it refits after an
  overwrite with no `markBoundsDirty`.
- **Breaking: a photo's rows arrive as a `PhotoRows`.** `capturePhoto`'s
  `onRows` took the bytes, the first row and the count as three positional
  arguments, a shape that could not carry a format, an alpha mode or a
  frame index later. It takes one `PhotoRows` with `bytes`, `top`, `count`
  and the photo's `width`, which a minor grows by fields.
- **A pick is asked with a `PickRequest` and answers a `PickResult`.**
  `Renderer.pick` is the one pick method: what a later pick reports (an
  instance, a depth, a world position) arrives as fields of the result,
  never as a second method. `pickPixel` stays, as `pick`'s node.
- **Breaking: the scene graph's own counters are the package's.**
  `noteSceneChange`, `sceneChangeEpoch` and `sceneAncestorWalks` were
  public through `scene_graph.dart`'s re-export of the scene node, though
  `flutter3d_core.dart` hid them; the re-export hides them too.
- **Breaking: a warning reaches a caller through an `IssueSink`.**
  `parseMtl`, `surfaceMaterialFromJson`, `materialExtensionsFromJson` and
  `SettingsExtensions.fromJson` filled a `List<String>? warnings`,
  `uploadEncodedImage` called `report` with a string, and a codec's
  `TextureDecodeContext.report` did the same, beside the `IssueSink` the
  app and game layers use. Each takes `IssueSink? onIssue` now, whose
  `Issue` can carry a severity; a structure rule refuses a third channel.
- **Breaking: the renderer's notes leave the types a game holds.**
  `CameraView.markDrawn` and `DrawJournal.beginPass` and `endPass` were
  documented as the renderer's own and were public; they are the
  package's now, and a structure rule refuses a member documented as the
  engine's on a public type.
- **`SceneNode.childrenView` is read-only, and `bindToScene` is the
  scene's.** The view was the node's own list, so an `add` to it skipped
  the parent, the scene's lists and the cycle guard; it is an unmodifiable
  view made once, still with no copy per read. `SceneNode.bindToScene`,
  which only a `Scene` calls for its root, is the package's own.
- **Breaking: a mask is 32 bits.** A view, a texture view, a planar
  reflection, a scene ray and a photo defaulted their layer mask to `~0`,
  all 64 bits on the VM and 32 on the web, so a node on bit 40 was drawn on
  one platform and not the other. They default to `RenderLayers.all`,
  `0xFFFFFFFF`, as light channels and collision layers already did, and
  CONTRACTS says every mask is 32 bits. `RenderLayers.only(i)` and
  `LightChannels.only(i)` assert a bit from 0 to 31.
- **Breaking: a projection is asked with a `ProjectionRequest`.**
  `Projection.toMatrix` took a bare aspect, a hook outsiders extend whose
  question could not grow, so the tiles, crops and jitter carried what
  they needed in fields of their own. It takes a `ProjectionRequest`: the
  aspect and, where the caller knows them, the target's width and height
  in pixels (`ProjectionRequest.size`); `PerspectiveProjection`,
  `OrthographicProjection`, `OffAxisProjection`, `TiledProjection`,
  `CropProjection` and `JitteredProjection` override it so. `projectToNdc(…,
  aspect:)` stays as it was. The migration rewrites calls and overrides.
- **Breaking: a fade's length is a `Duration`, and playback advances.**
  One fade was spelled three ways: `AnimationLayer.fadeTo(seconds:)`,
  `AnimationPlayer.playLayer(fadeIn:)` and `crossFadeTo(durationSeconds:)`,
  and `AnimationGoal.fadeTo` and `AnimationGraphLayer.fadeTo` took bare
  seconds. Every one takes `fade`, a `Duration`, defaulting to
  `AnimationLayer.defaultFade` (0.15 s, as before). `AnimationPlayer.update`
  is `advance`, the verb `AnimationLayer` already used for playback.
  `dart fix` rewrites the calls.
- **Breaking: a picture is exposed once, and a texture view as the screen
  is.** `CameraViewSettings.exposure` defaulted to 1.0 where a frame's is
  1.6, so a monitor or a mirror showed the scene at 1/1.6 of the screen's
  light, and the `settings` handed to the view did not reach it. It is a
  `double?` now: null exposes the view as a frame drawn with its settings,
  or the frame's, would be (`CameraViewSettings.exposureIn`). And
  `RenderSettings.camera` is a `PhysicalCamera?`, null by default: given,
  it replaces `exposure` rather than multiplying it, so a camera set beside
  an exposure no longer counts twice; `copyWith(clearCamera: true)` takes
  it away. A view that should keep its old look says `exposure: 1.0`.
- **Breaking: a `LightNode` made with no intensity is the sun or a bulb.**
  It was 5 790.6 lux or candela whatever its type, so a default point
  light was some 73 000 lumens beside `Light3D`'s 800-lumen lamp. Now both
  take `LightNode.defaultIntensityFor` the type: 15 000 lux
  (`sunIlluminance`) for a directional light, 800 lumens (`lampLumens`)
  over the cone for a point, spot or area light. The old number is
  `LightNode.legacyUnit`, a conversion factor (`defaultIntensity` was its
  name, which read as a default); pass `intensity: LightNode.legacyUnit`
  to keep a light as it was. `dart fix` renames the constant.
- **Breaking: a scene node's scene-space members say `scene`.**
  `SceneNode.worldMatrix` answered scene space, float32 and relative to
  `Scene.origin`, beside `worldPosition`, which answers the world in
  doubles; one word named two spaces. They are `sceneMatrix`,
  `inverseSceneMatrix`, `readScenePosition` and `matrixVersion`, and on a
  mesh `sceneBounds`, `sceneBoundsCenter`, `sceneBoundsRadius`,
  `sceneNormalMatrix` and `isSceneMirrored`; a pose's joint matrices are
  the model's, `AnimationPose.modelMatrices` and `modelMatrixOf`, and
  `MeshOverlay.worldSize` is `sceneSize`. `world` is left to what takes or
  answers a `WorldPosition`. `dart fix` renames every use.
- **An occlusion map can darken the lights or the sky alone.**
  `RenderMaterial.occlusionAffects` and `SurfaceMaterial.occlusionAffects`
  take an `OcclusionAffects`: `both`, the default and the look every
  model had, `direct` or `indirect`. A map baked as the sun's visibility
  wants `direct`, which leaves the ambient, the environment and the
  lightmap alone under lambert, blinn-phong, toon, pbr and the layered
  pbr, on every backend. `.fmat` reads and writes it as
  `"occlusionAffects"`, at version 1, written only when it is not `both`;
  glTF has no word for it. A material-language stage decides in its own
  `composite` and does not read it.
- **A `.f3d` keeps a material's `occlusionAffects`.** Section 39,
  `F3dSection.materialOcclusion`, holds one 8-byte record per material
  that darkens only the direct or only the indirect light, and is written
  only when one does, so every other file is the bytes it was. It is not
  must-understand and the file stays at version 1: a 0.8 or rc.1 reader
  skips it and darkens both, and a file without it reads every material as
  `both`.

- **Assigning what a mesh node draws moves its bounds.** `MeshNode.mesh`,
  `skeleton`, `morph` and `skinReach` were plain fields: the node's own box
  noticed a new mesh, but the subtree boxes and the BVH are cached on the
  scene's change epoch, which an assignment left alone, so a branch was
  culled with the box of what it used to draw. They are a getter and a
  setter now, and a different value invalidates the bounds; a morph weight
  written on a node in a scene does the same. `markBoundsDirty` is left for
  bounds that change with nothing assigned.
- **A node the frame graph refuses is quarantined, not the frame.** A
  placed node that reads what nothing writes, writes and keeps one name,
  or throws in `setup` lost every frame at compile; now the
  `FrameGraphException` names it (`node`), the renderer quarantines it as
  one that throws in `execute`, compiles the frame again without it and
  lists it in `FrameResult.nodeFailures`. A refusal no placed node owns
  still ends the frame.
- **Breaking: `OcclusionTest.mayBeVisible` takes an
  `OcclusionQueryContext`.** It took the box alone, which left a stereo
  or layered view no way to say which view was asking; the context carries
  `bounds`, `view` and `viewIndex`, and the render list hands one context
  again and again with the box changed, so it costs no allocation per node.
  `migrate` rewrites the overrides and the calls.
- **Breaking: three render hooks take a context of their own.**
  `ShadowTechnique.kernelFor`, `prefilterFor` and `cascadesFor` take a
  `ShadowTechniqueContext` where they took the application's
  `ShadowSettings`; `PassContributor.boundsFor` takes a
  `ContributorBoundsContext` (`view`, `viewIndex`) where it took the
  `CameraView`; `ComputeStep.prepare` takes a `ComputePrepareContext`
  where it took the `GraphicsDevice`. Each can gain what a later minor
  hands the hook; a setting, a view or the device grows for its own
  reasons. `migrate` rewrites the overrides and the calls.
  `ShadowTechniqueContext` already says which `light` and which `view`
  (`viewIndex`) it asks about: null and nought for every question the
  engine asks today, which are about the frame's directional settings.
- **Breaking: `RenderHooks.addSkinningHook` places its hook, and
  `RendererSteps.placeSkinningHook` is gone.** A hook added there was only
  listed and skinned nothing, beside `addLodPolicy` and `addDrawListHook`,
  which work; now it is the one entrance, and it does what
  `placeSkinningHook` did.
- **Breaking: `RendererSteps.addContributor` answers a `Registration`.**
  It was the one registration that answered what it was handed, with a
  second way out, `removeContributor`, which is gone: cancelling the
  `Registration` takes the contributor out, and only the one who added it
  holds that. The verb rule now names a registry's `add` that answers
  anything else.
- **Breaking: the render step that switches a node is `step:` on every
  registration.** `RendererSteps.addComputeStep` and `addFieldUpload` took
  it as `owner:` beside `addNode`'s `step:`, and `owner` names a person
  everywhere else. `addComputeStep`'s positional parameter is
  `computeStep`. `dart fix` renames the argument.
- **The renderer listens on `GraphicsDevice.gpuTimings`**, beside anyone
  else, and stops in `dispose`; it set the device's one timings listener
  before, which a profiler set after it took away.
- **A data plugin's render step draws on Impeller.** Its stage in the
  material language is found through `RuntimeShaders.prebuilt` by the
  stage's name in the plugin's namespace (`acme__Pulse`), the name the
  build hook compiles a plugin's `assets_src/` source under, as a
  material's is, where it was refused for good; a step
  the build compiled nothing for is off with a
  `MissingShaderStageException` under the step's name.
- **A `.fmat` slot clamped to its border reads back clamped.** The writer
  said `clampToBorder` and the reader did not know the word, so the slot
  came back as `repeat` and a decal tiled after one save.
- **Breaking: debug lines and pages are subscribed to.**
  `Renderer.debugLines` held one function, so a game's hitboxes and a
  tool's paths took each other's place; `Renderer.addDebugLines` takes one
  and answers a `Registration`, and every one added draws.
  `PagedSplatOctree.onPage` is a method answering a `Registration` the same
  way.
- **Breaking: `OrbitController.advance` is `update`.** A frame's time goes
  to `update`, and `advance` is playback's alone (`AnimationLayer.advance`
  keeps it). `dart fix` renames the calls.
- **Breaking: `standardVertices` is no longer public.** It is the copy a
  skinning hook's output goes through on its way to the GPU, and was
  exported by mistake; nothing outside the renderer had a use for it.
- **Breaking: `FrameGraphError` is `FrameGraphException`, a
  `PluginException`.** A graph that cannot compile — a pass reading what
  nothing writes, a name claimed twice — is made of nodes plugins and data
  documents supply, so it is data a correct program can be handed, not a
  bug: it extended `Error`, which no well-behaved catcher handles. The
  same message under the new name; `dart fix` renames every use, and a
  catcher of `PluginException` or `Flutter3dException` now sees it.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `ModelPerspectiveCamera`,
  `ModelPerspectiveCamera.yfov`,
  `OffAxisProjection.symmetric`,
  `OrbitController`, `OrbitController.frameBounds`,
  `OrbitController.framingFovY`,
  `PerspectiveProjection`,
  `PerspectiveProjection.infinite`,
  `PerspectiveProjection.copyWith`, `PerspectiveProjection.fovY`,
  `TriangleBvh.raycast`, `mergeSplats`. The same values under the one name;
  serialized keys are unchanged, and `dart fix` renames the calls, the
  arguments and the overrides.
- **Breaking: `CameraView.options` and `DebugDrawGizmos.buildForScene`'s
  `options` are `settings`.** A parameter or a field that holds a
  `…Settings` is named `settings`, as every other one is, where some were
  `tuning`, `config` or `options`: the same value under one name. `dart fix`
  renames the arguments and the fields.
- **Breaking: `LightTypes.register` and `LightingModels.register` are
  `add`.** A registry's verb is `add`, as every other registry's is, with
  the same `Registration` in answer. `dart fix` renames the calls and the
  overrides.
- **Breaking: `EnvironmentDepth.meters` is `EnvironmentDepth.distances`**,
  in metres as every length is. `dart fix` renames the argument and the
  field.
- **Breaking: a renderer is heard through a subscription, and its callbacks
  are spelled `on…`.** `Renderer.listen(listener)` answers a `Registration`,
  beside any other listener, where `Renderer.listener` held one.
  `RenderListener`'s `drawn`, `skipped`, `overTime`, `held`, `refused` and
  `stalled` are `onDrawn`, `onSkipped`, `onOverTime`, `onHeld`, `onRefused`
  and `onStalled`; `dart fix` renames them.
- **Settings and rectangles compare by value.** Every `…Settings` class and
  `ViewportRect` has `==` and `hashCode` over every field it holds, lists
  and sets by their elements, so a widget comparing the old settings with
  the new in `didUpdateWidget` sees an equal value as unchanged. The same
  holds in every package that publishes a settings class.
- **Every open set has `values` and `byName`**, `TonemapCurve`,
  `RenderStep`, `LightingModel` and the rest, as `DeviceFeature` had:
  `byName` answers null for a name a later version wrote.
- **Breaking: a time in a `double` says seconds in its name.**
  `ContributorFrame(… time:)` and `RenderFrame(… time:)` take
  `timeSeconds:`, as `FrameContext.time` is `FrameContext.timeSeconds`;
  `AnimationClip.duration` is `AnimationClip.durationSeconds`,
  `AnimationClip.referenceTime` is `AnimationClip.referenceSeconds`,
  `AnimationGraph.stateTime` is `AnimationGraph.stateSeconds`,
  `AnimationLayer.time` is `AnimationLayer.timeSeconds`,
  `AnimationPlayer.crossFadeTo(… duration:)` takes `durationSeconds:`,
  `AnimationPlayer.crossFadeToNamed(… duration:)` takes `durationSeconds:`,
  `AnimationPlayer.duration` is `AnimationPlayer.durationSeconds`,
  `AnimationPlayer.rootMotionDelta(… fromTime:)` takes `fromSeconds:`,
  `AnimationPlayer.rootMotionDelta(… toTime:)` takes `toSeconds:`,
  `AnimationPlayer.time` is `AnimationPlayer.timeSeconds`,
  `AnimationTrack.endTime` is `AnimationTrack.endSeconds`,
  `AnimationTrack.startTime` is `AnimationTrack.startSeconds`,
  `AnimationTransition.duration` is `AnimationTransition.durationSeconds`,
  `FrameContext.time` is `FrameContext.timeSeconds`, `PlayheadStep.time` is
  `PlayheadStep.timeSeconds` and `advanceTime(… time:)` takes `seconds:`;
  the value and its unit are what they were. `dart fix` carries each rename
  out.
- **Breaking: no public `late final` setter.** `IrradianceField.active`,
  `IrradianceField.depth`, `IrradianceField.irradiance` and
  `MorphState.weights` are getters over a private field: the setter they had
  worked once and threw the second time, and every read compiles as it did.
- **A restored device is answered by the same renderer.**
  `Renderer.deviceResources` is a `DeviceResources` registry: each of the
  renderer's stages and fallback textures with the recipe that makes it,
  ids never reused. `Renderer.recoverFromLoss()` drops every handle the
  lost device spent without giving it back, runs the recipes again and
  leaves the caches to the next frame, so the steps, settings, history
  and listener stay. A plugin that uploads something once registers it
  there and holds the `DeviceResource`. `targetPool` is a getter now, a
  new pool after a recovery.
- **A frame graph can be written down.** `CompiledFrameGraph.snapshot()`
  gives a `FrameGraphSnapshot`: every pass that ran, in order, with the
  version of each resource it read and wrote; every pass left out, with its
  `PassSkip` reason and what it declared; the outputs. `toJson` and
  `FrameGraphSnapshot.fromJson` carry it to a tool, `toMermaid` draws it
  with the skipped passes dashed. `Renderer.lastFrameGraph` is the graph of
  the last frame drawn. A reason a later minor adds to `PassSkip` is read
  and kept by name (`SkippedPassSnapshot.reasonName`, with `reason` null),
  and a quarantined pass names its plugin's id in `plugin` beside the
  `owner` sentence; CONTRACTS says what a reader keeps.
- **An orthographic view's near shadow slabs hold still.** Their ends and
  their radii round onto steps a sixteenth of their length's power of two,
  so a camera panning by less than a step, or a caster rising or falling,
  leaves each map's texel grid where it was: shadow edges no longer crawl
  under an isometric camera, and a still tile scrolls instead of being
  redrawn. `orthographic-shadows` moves by a texel at its outlines.
- **Splats fog in a height fog as the ground does.** The splat contributor
  binds the fog's falloff (`FogInfo.eye.w`), and the stages integrate it
  along the ray where they fogged at the camera's density the whole way.
- **Injection points in the standard model, in version 4 of the material
  language.** Version 3 is what the published 1.0.0-rc.1 read, so it does
  not grow: `materialLanguageVersion` is 4, and a version 3 source keeps
  the names the injection points take (`StandardLight`,
  `ShadeSurfaceHook`, `ShadeLightHook`, `F3dLightTypeHook`).
  `lighting standard;` lights a material by the engine's PBR,
  with a `surface` block that rewrites the surface once its maps are read,
  a `light` block that answers each light given the model's own answer
  (`standard`), and a `lighttype` of a plugin's lit in the model's loop.
  The GPU stage is `lighting/pbr.frag` with the hooks switched on, the
  software backend runs the same through `PbrShader.hooked`, and a
  material that injects nothing is the engine's PBR to the pixel.
- **Breaking: a data plugin's light types and level-of-detail tables.**
  `renderDataSections` gains `lightTypesSection` and `lodTablesSection`; a
  render step a Wasm module drives is handed its `RenderProgram`
  (`RuntimeRenderStep.program`). A plugin's own vertex layouts are not
  among them: nothing of the engine binds one yet, so the runtime refuses
  a document that names `vertexLayouts` rather than read and ignore it.
- **Breaking: the splat sort is placed, not handed a device.**
  `SplatGpuSort.place(device)` (new) asks the hardware layer for the
  drawing device's site (`FrameCompute.placeOnFrame`) and answers null
  where it cannot run, in place of the constructor, which took the device
  as it was. Its pass is opened on the site.
- **A material's compute is placed too.** `MaterialComputeKernel.place`
  (new) loads the kernel where the hardware layer puts it — the drawing
  device's compute, or a GPU beside it — and answers a
  `MaterialComputePlacement` (new), or null, and the texture is baked on
  the CPU at load, the bake being the kernel's own host code.
- **A step states what it requires.** `ComputeStep.requirements` (new,
  none by default) and the workload's own are handed to the placement with
  the size of the step's kernels, so a `bitExact` step is kept off a GPU
  where its kernels divide or call `sqrt`, `sin`, `cos` or `pow`, and one
  past the portable profile is refused unless it says so.
- **Queue semantics in a workload's frame.** The recorder holds a frame's
  writes and makes them before its first dispatch, whatever order the
  workload recorded them in, as a GPU queue does; on the CPU a write
  recorded after a dispatch used to land after it.
- **A workload's kernels and pipelines belong to the engine instance.**
  They are kept by `FrameCompute.cached` and released with the device, where
  two static `Expando`s kept them, and their pipelines, for good.
- **A range read back.** `readBackRange` reads only the range where the
  device maps one.
- **A read back is a frame behind at most.** Before a workload records a
  frame, what the frames before it asked to read is handed over: a read
  still in flight is read again in that turn where the device reads
  synchronously (the wgpu sidecar, the CPU), and the buffer still holds what
  it held when the read was asked for. A frame paced by a display finds its
  read landed and waits for nothing; frames drawn back to back no longer
  read a state several steps old, or nothing at all.
- **Taking over what the engine draws is declared.** A plugin from outside
  the engine provides one of the engine's steps only as a
  `RenderStepAddon` that lists it in `replaces` (new), and a library it
  adds answers a stage under an engine name only when the addon lists the
  name in `replacesStages` (new); either puts `PluginPermission.replace` in
  the addon's manifest, and a manifest without it is refused. Everything
  else such a plugin adds stays in its namespace: `RendererSteps.provide`
  refuses it a built-in step, the libraries it hands `addMaterials` answer
  its `<namespace>__…` stages only, `removeContributor` takes out only the
  caller's own contributor (a `PluginException` otherwise, and a
  contributor added twice counts once), a plugin that touches only tooling
  adds no contributor, and a node somebody placed that declares a resource
  at run time (`FrameResources.declare`) is held to its namespace — the
  application's to ids that are not the engine's.
- **Policies are registrations, and several chain.** `RenderHooks` takes a
  pacing policy (`addPacingPolicy`), a quality policy (`addQualityPolicy`,
  asked by an `AdaptiveQuality` handed `hooks:`) and a shadow technique
  (`addShadowTechnique`: a `ShadowFilter.custom` named after it is drawn
  with it, `techniqueFor`), each withdrawn with the plugin that added it.
  Level-of-detail policies, sort keys and these chain in dependency order
  — the application's first, then each plugin's in install order — the
  first to answer deciding and `null` passing to the next:
  `RenderHooks.lodPolicy` is that chain where it was the policy added last,
  and `lodPolicies`, `pacingPolicies`, `qualityPolicies` and
  `shadowTechniques` list them. `ShadowFilter.drawnAs` and
  `givenTechnique` are new.
- **The engine's readers are handed what its plugins brought.**
  `ModelLoadRequest.lightingModels` (new) is the table a `.f3d`'s
  materials are read against, through the built-in decoder, the isolate
  and the web worker, and `ModelDecoders.withDecoders` keeps it.
- **A plugin's material is compiled in its namespace.**
  `materialStageIn(namespace, material)` is the stage a plugin's
  `material Hair` compiles to, `acme__Hair`, and `renameMaterialSource`
  the source renamed to it; `RuntimeShaders.addMaterial` applies both
  through a plugin's view, so a data plugin's `Ink` is `acme.Ink`, and a
  name in another plugin's namespace is a `PluginException`.
- **A name taken is a `NameTakenException` in the formats' registries
  too.** `LightingModels.register`, `TextureCodecs.add`,
  `ModelDecoders.addSource` and `AssetSources.add` refused a taken name
  with an `ArgumentError`.
- **Breaking: a registration returns at once, and what it loads follows
  it.** `RendererSteps.addComputeStep`, `addWorkload`, `addFieldUpload`
  and `placeSkinningHook` answer the `Registration` itself, where three of
  them answered a `Future` of it that a plugin's synchronous `install`
  could not await: a placement that threw reached nobody, and a plugin
  switched off while one loaded kept its node in the frame. The node is in
  the frame from the call on and reported as `PassSkip.pending` until its
  placement lands; `RendererSteps.whenPlaced` waits for it, for a test or
  a loading screen. An `await` in front of the call still compiles and
  waits for nothing; `await renderSteps.whenPlaced()` after it is what it
  meant. A node whose own pipeline is still loading says so with
  `FrameGraphNode.isReady`.
- **Breaking: a node that holds GPU memory ends its life with `dispose`.**
  `EnvironmentDepthNode`, `FieldUpload`, `SplatGpuSort` and `WorkloadStep`
  had `release`, beside a `dispose` everywhere else; `dart fix` renames
  it. `FrameGraphNode.dispose` is new, with an empty body, and the
  registration that put a node in the frame calls it when it is cancelled,
  once no frame in flight can still be using what the node holds.
- **Breaking: `PassSkip` names two more reasons.** `PassSkip.values` ends
  with `pending`, a pass still loading what it runs with, and `failed`, a
  pass quarantined after it threw; `PassSkip.byName` reads them. The seven
  before keep their order.
- **A node that throws is quarantined, and the frame goes on.** A node a
  plugin or the application placed that throws from `execute` is caught,
  the rest of the frame drawn, and the node left out of every frame after
  as `PassSkip.failed`; `SkippedPass.failure` is a `NodeFailure` naming the
  node, the plugin that placed it and what it threw, and
  `FrameResult.nodeFailures` lists the failures of the frame they happened
  in. Placing the node again — the plugin switched off and on — lets it
  run. The engine's own passes still end the frame they throw in.
- **A starved pass takes no version.** A pass that cannot run because
  something it reads was not produced is left out the way a switched-off
  one is: a pass it would have drawn over in place reads what the pass
  before it left, and only what reads its own output starves after it. A
  node at an anchor that reads the scene's colour and the output of a
  step still loading, or of a quarantined node, starved the composite
  with it, and the frame had no scene pass.
- **A node runs once per view.** A node placed through `RendererSteps`
  is run for each of the frame's views with `FrameContext.viewIndex` and
  `view` set to that view, as `viewIndex` always promised, unless its
  `RenderNode.viewRuns` is `ViewRuns.once` — a compute step, a field
  upload, a full-screen effect, the view model, the projection layer and
  the environment depth say so. With one view nothing changes.
- **`FrameGraphBuilder.place` is wired.** The renderer hands every frame's
  compile a placer that takes a `ComputePlacementRequest` to the hardware
  layer's placement; the node is pending until its kernels have loaded,
  then reads where they did as a `ComputeNodePlacement` from
  `RenderFrame.placement`. A request nothing can run is unsupported, as
  before. `FramePlacer.pending` is what a placer answers meanwhile.
- **A name taken is a `NameTakenException`.** `RendererSteps` (a step, a
  node, an anchor, a provided step, a settings slot) and `LightTypes`
  refused a name already taken with an `ArgumentError`, which reads as a
  bug in the caller; it is a `PluginException` now, naming what the name
  is and whose. A plugin's skinning hook is named in its namespace, where
  its view of the registry refused the name it was given.
- **`dart run flutter3d_core:decode_worker` answers like `flutter3d
  decode-worker`.** It is the same command, kept for a project without
  `flutter3d_build`: the usage on stdout for `--help`, 2 for a command line
  it cannot read and 1 when the compile fails, where it answered 64 and 69.
- **A `.f3d` flag bit means the same in every 1.x reader.** Bit 0 is
  must-understand, bit 1 safe-to-copy (`F3dSectionFlags.safeToCopy`), bits
  2–15 a reader ignores, and bits 16–31 change how a section reads: a
  reader refuses a section it knows carrying one it does not
  (`mustUnderstandIfSet`). `F3dWriter.carrying(document, from:)` writes an
  edited model with the bundle of the `.f3d` it came from and keeps only
  the unknown sections flagged safe to copy, whose indices an edit cannot
  have moved.
- **A hostile `.f3d` is refused as a `.f3d`.** A directory entry larger
  than `f3dMaxSectionEntryBytes` (256) is refused, and the directory's size
  is divided out rather than multiplied, so two words from the file no
  longer wrap past the bound on the VM. A string that is not UTF-8, a mesh
  or a track whose counts disagree throw `F3dFormatException` where they
  threw `FormatException`, `ArgumentError` or `RangeError`; a seeded fuzz
  test holds it.
- **A material naming a plugin's lighting model requires the plugin.**
  `writeFmat` lists the plugin of every model it names in `requires`, and a
  plugin's model is always written by its name, `<namespace>.<Name>`.
  `readFmat` refuses a material whose plugin its `lightingModels` holds no
  model of, naming it, where it drew the material with the scene's model;
  `F3dDocument.parse(lightingModels:)` does the same for a `.f3d`'s
  materials and says which plugins it needs in `F3dDocument.requires`.
- **A pipeline node keeps the keys a later minor gave it.**
  `PipelineNode.unknown` holds what `PipelineNode.keys` does not name and
  writes it back, so an editor of this build saving a later pipeline keeps
  what that build said about each node.
- **`v2/everything.f3d` holds every section kind the engine writes**, minted
  once by `tool/make_everything_fixture.dart`, and the structure check now
  reads each fixture's directory: a kind no committed file holds fails it.
- **Breaking: `OcclusionBuffer.viewProjection` and `PosedMesh.bounds` are
  public `final` fields.** Both are vectors the object holds and keeps
  current itself, `begin` copying into the one and each pose refreshing
  the other in place, so they say they are live by being fields; a read
  compiles as before. The scene graph's matrices and bounds stay getters,
  because each is refreshed when it is read and a field read runs no code,
  and their docs now say so: live, the object's own cache, read-only by
  contract.
- **Breaking: results that were records are final classes.**
  `AbsolutePixels`, `AnimationGraph`, `AtmosphereCycle`, `ColorVision`,
  `CubeLut`, `FrameContext`, `FrameFraction`, `IrradianceField`,
  `MaterialExtensions`, `OrbitController`, `ResourceSize`,
  `SolidColorTexture`, `TemporalClip`, `decodeUniversalBlock`,
  `encodeAstc4x4Block`, `encodeEtc2Rgb8Block`, `encodeUniversalBlock`,
  `hdrSizeOf`, `jitterOffset`, `projectPoint`, `symmetricEigen3` and
  `toGltfFilters` answered or held a record, which can never gain a field.
  Each answers a final class now, with the record's field names (a
  positional `$1` has a name of its own), `==` and `hashCode`. A field read
  compiles as before; a destructuring pattern names the class, and
  `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: no public signature names a record.** `ChangedBounds`,
  `HdrImage`, `MeterRect`, `PackedLane`, `PackedMap` and `ScreenBounds`
  were record typedefs and are final classes of the same names, with the
  same fields, `==`, `hashCode` and `toString`: a field read compiles as
  before, and a record literal is the constructor (`ScreenBounds(left: …,
  top: …, right: …, bottom: …)`). `PackedLane` is no longer nullable
  itself, so `packLanes` takes a `List<PackedLane?>`. `FrameHistory.endFrame`
  takes its `views` as `DrawnView`s (new), where it took `(view, matrix)`
  pairs. A record never gains a field; a class can.
- **Breaking: the engine's own frame resources and steps are named
  `f3d.<name>`.** `EnvironmentDepthNode`, `FrameResourceIds`, `RenderStep`
  and `pipelineVersion` changed: `FrameResourceIds.sceneColor` is
  `f3d.scene_color`, `RenderStep.colorGrade.name` is `f3d.color_grade`, as
  every plugin's name carries its namespace. `f3d.pipeline` is version 2 and
  writes only the new words; a version 1 file reads, its words renamed on
  the way in, and `RendererSteps.named` and `anchorNamed` still find the old
  ones. The frame's pass names are what they were.
- **Breaking: `RenderView` is `CameraView`.** `Atmosphere`,
  `DrawListContext`, `FrameContext`, `FrameHistory`, `FrameView`,
  `MeshOverlay`, `PassContributor`, `ReactiveFrame`, `RenderView`,
  `RenderViewSettings`, `Renderer`, `Scene`, `SplatContributor` and
  `describeEmptyFrame` changed with it. `package:flutter/rendering.dart`
  exports a `RenderView` too, the root of a render tree, so a file importing
  both had to hide one. `RenderViewSettings` is `CameraViewSettings` and
  `FrameView.ofRenderView` is `FrameView.ofCameraView`; `dart fix` renames
  them.
- **Breaking: a plugin's lighting model is `<namespace>.<Name>`.**
  `LightingModels` changed: `LightingModel.name` is `acme_ink.Ink` for the
  stage `acme_ink__Ink` (`LightingModel.shaderNameOf`), and
  `LightingModels.named` takes that name, the stage's, or the `acme_ink_Ink`
  a file wrote before. `register` refuses a model outside the plugin's
  namespace or with `__` in its own name, and a plugin id with `__` in it is
  refused.

- **Breaking: the engine asks the hardware layer where compute runs, and
  says nothing about it.** A compute step, a skinning hook and a field are
  placed by `FrameCompute` for the device the renderer draws on, from the
  registry that opened it, and are told a `ComputeSite`.
  - `ComputeStep.demand` and `SkinningHook.demand` are gone: nothing above
    the hardware layer asks for a placement.
  - `ComputeStep.prepare` takes the drawing device, not executors;
    `ComputeStep.executor` is gone for `ComputeStep.site`.
    `ComputeContext.executor` and `ComputeContext.placement` are gone for
    `ComputeContext.site`.
  - `RendererSteps.addComputeStep`, `placeSkinningHook` and
    `addFieldUpload` take no executors. `RendererSteps.skinningPlacement` and
    `skinningRefusal` are gone: a hook nothing can place is reported by
    the frame as any compute step is.
  - `FieldUpload.place` takes the drawing device and is asynchronous;
    `FieldUpload.executor` and `BufferField.executor` are gone for `site`,
    and `BufferField`'s constructor takes one.

  Code that handed `registry.computeExecutors(device)` in drops the
  argument; a test that wanted a particular device configures the
  registry or the device it builds (`DeviceRegistry.adopt`).

- **Breaking: GLSL's words are not a material's names, in any version.**
  A `let`, a `uniform` or a full-screen stage's texture called `filter`,
  `input`, `shared`, `sampler3D` or any other keyword or reserved word of
  GLSL 4.60 and GLSL ES 3.00 is refused with the sentence any name the
  generated stage uses gets. It was emitted as `float filter`, which
  glslang refused with its own message, so such a material ran only on the
  software backend and through WebGPU's run-time translator: nothing that
  ever drew on a GPU stops parsing.
- **Breaking: a `.f3dmat` holds one material, first, and then only
  kernels.** `parseMaterial` read its first block and dropped the rest
  without a word: a second `material`, a `fullscreen`, trailing junk. Now
  only the kernel language's `compute` blocks may follow, and anything else
  is refused with the line and column it starts at. The file grammar
  works as CONTRACTS describes it at last: the kernel language's
  `kernel <N>` line after `f3dmat <N>` is read past, and a kernel's own
  punctuation (`[`, `>=`) after the material no longer fails the material.
- **A `lighttype` in a source before version 3 names the version it
  needs**, as `updates` does, rather than "is not a declaration".
- **The material language's vocabulary is a file.**
  `api/material_language.vocabulary` holds every keyword, input, output,
  builtin, type, engine binding and block name, and every name and prefix
  a source cannot bind, one a line with the version it arrived in;
  `dart run tool/material_vocabulary.dart` writes it, a test keeps it
  current, and a structure rule holds it to the base recorded at the tag,
  so a word added in a minor under a version 1.0 read is caught. The names
  the parser keeps from a source live in one table
  (`material_words.dart`) the file is written from.
- **Version 3 is in the record of how every `.f3dmat` reads.** The v3
  fixture's tree, every stage it becomes (the instanced and lightmapped
  vertex halves among them) and its colours are pinned beside versions 1
  and 2, with `hatch.f3dmat` and a new v3 fixture whose light block reads
  the light's row and a light type by name (`tube_light.f3dmat`). The
  vertex layouts are held to the formats the shader ABI records, and the
  language's corpus runs through the null backend's compiler.
- **A compute workload is a step of the frame.**
  `RendererSteps.addWorkload` puts a `ComputeWorkload` in the frame as a
  `WorkloadStep` (new), placed by the hardware layer's workload rule: its
  buffers are made where it lands, a buffer it draws is bound as vertices
  where that is the drawing device and copied across through the host
  where it is not, and on the host the step does nothing and the
  workload's own code runs. The scene reads
  `FrameResourceIds.computedVertices` (new) while one is in the frame, so
  each runs before the draws; a step taken out lets go of its buffers once
  no frame in flight uses them.

## 1.0.0-rc.1

- **A plan asks a step's switch what a frame would ask it.**
  `Renderer.planFrame` hands `RenderStepContext.views` the views it plans,
  at the size of the last frame drawn, so a step on only for a stereo pair
  is in the plan of one and out of the plan of a single view, as it is in
  the frames.
- **Breaking: what only the renderer can fill is made only by it.**
  `DrawJournal`, `FrameHistory`, `MaterialSortIds` and `HiZOcclusion` lost
  the public constructor the language gave them: the renderer keeps the one
  of each it fills, and reads them out (`Renderer.frameHistory`, a frame's
  draw journal, `OcclusionMode.hiZ`).
- **A material's `compute` stage runs wherever a device computes.**
  `lowerMaterialCompute` (new) writes it in the kernel language as a
  `MaterialComputeKernel` (new: `kernel`, `load(device)`, `bake(width,
  height)`, `parameterBytes`, `groupsX`, `groupsY`), its uniforms in the
  `f32` buffer `materialComputeParameters` (new) and its texels in the
  image `materialComputeTarget` (new). The build and `RuntimeShaders`
  carry it in a bundle's kernel section for WebGPU, the wgpu sidecar and
  the software backend; Impeller and WebGL2 refuse it with an
  `UnsupportedCapabilityException` naming `DeviceFeature.compute`, and
  `bake` computes the texture on the CPU at load instead.
- **`MaterialProgram.workgroupSize` is a `WorkgroupSize`**, three numbers
  where it was a record of two: `workgroup x y z` reads a depth, and a
  missing one is one.
- **A render step's switch is asked about the frame.** `RenderStep.isOn`
  and a step's own `isOn` and `switchOff` take one `RenderStepContext`
  (new: `settings`, `views`, `device`, `quality`) where they took the
  settings, so a step can be on for one device or quality and off for
  another; `Renderer.quality` (new) is the quality setting the frame is
  drawn at, which the context hands on.
- **The renderer builds every pipeline through the descriptor forms**,
  `createPipelineFrom` and `createComputePipelineFrom`, so a backend that
  reads a descriptor field sees the engine's pipelines through it.
- **Breaking: `AssetSource.read` takes an `AssetRead`.** The request
  (new) carries what a reader asks of one read: `onProgress` with an
  `AssetProgress` (new), a cancel signal, `AssetCancel` (new), and a byte
  range, `AssetByteRange` (new), so a minor can ask a source for more
  without breaking one written against 1.0; `AssetRead.whole` asks for
  nothing. `AssetRead.readFrom` is how the loaders read: the signal looked
  at before and after, the whole file reported once it arrived.
  `decodeModel` and `decodeModelInIsolate` take `read:`, which stays on
  the calling isolate with the read. `ResourceLoadCanceledException` is
  also what a canceled read throws. `migrate` gives an override the
  parameter and hands a call `const AssetRead()`.
- **Breaking: a `HitResult` is the caller's, and its fields are final.**
  `Raycaster.intersectScene` tests candidates in a scratch of its own and
  hands back a new result for the nearest, so a hit kept, or handed to
  two listeners, never changes under them; `node`, `distance`,
  `triangleIndex` and `approximate` read as before and can no longer be
  written.
- **A plugin's asset scheme is in its namespace.** Through a plugin's
  view, `ModelDecoders.addSource` takes the plugin's namespace with `-`
  for `_`, or that and `-<name>` (`acme-frost-pak`), and never one of
  `AssetSources.reservedSchemes` (new: `http`, `https`, `file`, `asset`,
  `data`, `blob`, `package`, `hub`, `f3d`), refusing any other with a
  `PluginException`: a registered scheme is asked before the fallback, so
  a plugin could take every `https` load, or `hub` before the engine adds
  it. The application names any scheme.
- **Breaking: `RenderListener.overTime` takes a `FrameOverTime`.** The
  event the bus carries, with the frame's `result` and the `budget` it went
  over, where it took the two as parameters: one object can gain a field
  in a minor.
- **One type says how a texture wraps.** `TextureWrap` is gone:
  `TextureSampling.wrapS` and `wrapT` are the hardware's
  `SamplerAddressMode`, which `SamplerDescriptor` already took, and
  `TextureWrap.mirroredRepeat` is `SamplerAddressMode.mirror`. `migrate`
  renames both. Files keep their own words for a wrap.
- **A lighting model written in the material language sees a plugin's
  light type.** Version 3's `light` block reads `lightKind` and
  `lightParams` (new inputs), names a type with `lighttype tube =
  acme.tube;` and reads `tube` as one for a light of it; such a block
  gathers through the material's own loop, which hands it the lights code
  16 and up that the engine's stages skip. `LightingModel.lightTypeMembers`,
  `MaterialBindings.lightTypes`, `MaterialProgram.lightTypes` and
  `readsLightRow`, and `LightTypes.codeNamed` are new; the renderer fills
  each type's code.
- **A material's `vertex` block is drawn on instanced and lightmapped draws
  too.** From material language version 3 the build and `RuntimeShaders`
  emit `<name>VertexInstanced` and `<name>VertexLightmapped`
  (`emitMaterialVertex(instanced:, lightmapped:)` and
  `emitMaterialVertexStages`, new), the block reads the instance's four
  numbers as `instance`, `MaterialBindings.vertexVariants` (new) lists the
  halves, `BundledMaterials` lists only those its bundle carries, and the
  depth and shadow passes draw an instanced caster through the material's
  instanced half. A version 2 source keeps the engine's stages for those
  draws.
- **A full-screen stage written in the material language binds what it
  declares.** `FullscreenEffect.material(materials, stage, …)` (new) seeds
  its `MaterialParams` at the source's defaults as
  `FullscreenEffect.parameters` (new), sets `readsSurface` from a
  `sceneDepth` read, and refuses a texture of its own that `textures` does
  not name; `MaterialBindings.textureBindings` (new) lists them. A render
  step from data that samples a texture of its own is refused with a
  status rather than drawn unbound.
- **The binding budget is counted on every backend.** The build and
  `RuntimeShaders` count each stage from the GLSL the emitter wrote
  (`MaterialStageBudget.problemOfGlsl` and `countGlslBindings`, new, in
  `flutter3d_shaders`), where only the WebGPU section writer counted, and
  only where glslang and naga were installed. A lighting model of a
  plugin's own has a share that holds for all of 1.x:
  `MaterialStageBudget.materialTextures` (3) and `materialUniformBlocks` (4).
- **The frame resources a stage reads have a contract.** CONTRACTS'
  "Frame resources a stage reads" freezes within 1.x what `hdr_color`,
  `surface_buffer`, `velocity` and `frame` hold, and `FrameContext.nitsPerHdrUnit`
  (new) gives the light scale `hdr_color` is in, so a stage adds light in
  nits. The docs of `FrameResourceIds.surfaceBuffer` and `velocity` and of
  `FullscreenDraw` said three different things and now say that one.
- **The material language grows by version.** `MaterialInput.since` (now
  a required argument) and `materialBuiltinVersions` say the version each
  input and builtin arrived in, and a source of an older `f3dmat N` neither
  reads one nor loses a name to it. The block names a material cannot use
  are frozen (`materialReservedBlockNames`) with the shape the engine keeps
  for later ones (`isEngineBlockName`: `F3d…`, `…Info`) rather than read off
  the live table, so a block the engine adds in a minor refuses no material.
- **Breaking: a material's parameters are a `MaterialParameters`.**
  `RenderMaterial.parameters` (and its constructor's `parameters:`) was a
  `Map<String, Float32List>`; it is the one shape a material's parameters
  have, the same type `Material3D` and a level's `LevelMaterial` hold.
  Indexing reads the bound floats and writes through the schema's check;
  `MaterialParameters.over(map)` wraps a map a caller still writes.
  `BundledMaterials.parameters` answers one checked against the source's
  schema, `BundledMaterials.schema` is a method of the bundle (the
  `BundledMaterialSchemas` extension is gone), and a parsed source's schema
  is `MaterialProgram.schema`. The types themselves moved to
  `flutter3d_foundation`.
- **Breaking: `CompiledFrameGraph` has no public constructor.** It took
  the compiler's own tables; a compiled graph comes from
  `FrameGraph.compile`.
- **Breaking: `SkippedPass` is a class** with the same `name` and
  `reason`, equal by both, so a skip can later say more.
- **Breaking: a frame-time budget a caller sets is a `Duration`.**
  `AdaptiveQualitySettings.budgetMicros` is `budget`,
  `AdaptiveScaleSettings.targetMicros` is `target`,
  `DeviceClassSelector.desktopMicros` is `desktopLimit`,
  `RenderSettings.frameWorkBudget` is a `Duration` and
  `FrameWorkBudget.microseconds` is `allowance`, as the units contract
  says a budget measured against the wall clock is. What the engine
  measures (`FrameResult.cpuMicros`, `FramePass.gpuMicros`) stays integral
  microseconds; `migrate` wraps an old number in `Duration(microseconds:)`.
- **Breaking: optional arguments are named.** `AnimationPlayer.play`
  takes `index:`, `ShadowFaceScheduler.recordDrawn` `only:` and
  `MemoryBudget.isOver` `category:`, so a minor can add an option beside
  them; `dart fix` writes the names.
- **Breaking: a decoder, a writer and the renderer's services take one
  context each.** `ModelDecoder.handles` takes a `ModelProbe` (new: the
  file's name and bytes) and `decode` a `ModelDecodeContext` (new: the
  bytes, the request and `resolveUri`); `ModelWriter.write` takes a
  `ModelWriteContext` (new: the document and `baseName`);
  `RenderServices.encodeScene` takes a `SceneEncodeRequest` (new) with its
  six former named arguments, and `ContributorLights.bind` a
  `LightBindRequest` (new: the encoder, the stage, `center` and `radius`),
  mutable so a contributor that binds every frame keeps one. A parameter
  added later would have broken every decoder, writer and test double
  written against 1.0; a field added to a context breaks none.
- **The light list is built once a view, not once a draw.** A scene with
  more than 8 lights puts them, and the view's cells, into one texture
  every lit draw samples; each of those draws wrote all of its rows again
  and compared them with the last upload. In a level of 17 lights and 270
  lit draws that was most of the frame: the platformer's
  render on a desktop GPU went from 36 ms of encoding to 8.
- **A backend is matched by its id, exactly.** `RuntimeBackends.normalize`
  maps the engine's four backends by their ids and device names, in any
  case, and leaves every other name as written: `webgpu-dawn` is no longer
  taken for the engine's WebGPU by its prefix, and a compiler registered
  as `Vulkan` is found under `Vulkan`.
- **Breaking: `LightType` is `flutter3d_foundation`'s, and `ModelLightType`
  is gone into it.** A model file's lights are the scene's kinds; `.f3d`
  writes an area light as code 3, which an older reader takes for a point
  light, and glTF, which has no area light, refuses one by name. The
  facades export `LightType` as before.
- **Breaking: an upload that cannot make its texture throws, saying why.**
  `uploadEncodedImage` throws an `ImageFormatException` for bytes it cannot
  read, the `Ktx2FormatException` of a KTX2 file this build cannot open,
  and a `DeviceResourceException` for a texture the device will not hold
  (a format it does not sample, a size that is not whole blocks);
  `uploadRgba8` throws the device's refusal. Both answered null, which a
  caller could not tell from a texture it never asked for. The model,
  material and level loaders catch `Flutter3dException` and keep "one
  texture costs a texture, not the model", with the reason in their
  warnings.
- **Breaking: a capture's pass, image and draw readers throw.**
  `CapturedPass.fromJson`, `CapturedImage.fromJson` and
  `DrawRecord.fromJson` throw a `FrameCaptureFormatException` naming what
  is missing; `FrameCapture.fromJson` still leaves out a part it cannot
  read.
- **Breaking: `DrawableGeometry.clusters` is a `ClusteredIndices`.** The
  same `table` and `indices`, in a class a geometry somebody implements
  can return when the culling pass later wants more beside them.
- **Breaking: the material language's types are spelled once.**
  `MaterialType`, `MaterialExpression`, `MaterialConstant`,
  `MaterialConstruct`, `MaterialSwizzle`, `MaterialNegate`,
  `MaterialBinary`, `MaterialCall` and `MaterialBuiltin` were second names
  of the expression language's `ExpressionType`, `Expression` and the rest,
  and `MaterialType` is also a Flutter widget's: a program that imported
  material and a facade had to `hide` it. The aliases are gone; `dart fix`
  renames each use.
- **Breaking: `AdaptiveQuality`, `EnumHintValue` and `MaterialVariant`
  take named arguments.** `AdaptiveQuality(table, settings:, policy:)`,
  `EnumHintValue(value, label:)` and `MaterialVariant(name, values:)`: an
  optional positional list can never take a named argument beside it, so
  these constructors could not have grown in a minor.
- **A plugin's lit model draws its defaults where a material sets
  nothing.** `MaterialBlockMember.defaultValue` (new) carries the value a
  member's source declares; the renderer binds every block of a model's
  slot table on every draw, in the fragment stage and the material's own
  vertex stages (its instanced and lightmapped variants included, which a
  batch now draws through), each member the material leaves unset at its
  default, and each texture of its own it names none for at a white texel.
- **A plugin that touches only tooling adds nothing to the frame.**
  `RendererSteps.addStep`, `addNode` and `addMaterials` refuse a plugin of
  `PluginTouches.tooling` with a `PluginException`.
- **A shader reload during an asynchronous warm-up no longer caches a
  pipeline of the old stages.** `Renderer.warmUpInSlices` links through
  `createPipelineAsync`; a link still compiling when `relinkShaders` or a
  change of the added materials empties the cache is given back when it
  completes, and a warm-up asked for after the change links again.
- **A stage the bundle left out is refused by name.** `Renderer.create`,
  and the first draw with a lighting model or a material's vertex stage the
  bundle does not hold, throw `MissingShaderStageException` (from
  `flutter3d_shaders`) naming the stage and the need that brings it, where
  they threw a `StateError` that pointed at a build script. A project's
  bundle holds the stages it needs since 1.0.
- **A plugin's material reaches Impeller from the build.**
  `RuntimeShaders(prebuilt:)` hands back the bundle the build compiled for a
  material's name, and on Impeller the material is added from it; without
  one it is off, and `RuntimeShaders.refusals` holds the
  `MissingShaderStageException` that says so.
- **A web build decodes models and panoramas on a Web Worker.**
  `dart run flutter3d_core:decode_worker web/flutter3d_decode_worker.js`
  compiles the decoders into a script of their own, and
  `WebDecodeWorker.use(script)` sends `decodeModelInIsolate` and
  `EnvironmentMap.fromEncoded` to it: the page reads the files (a glTF's
  siblings when the worker asks), the worker parses or convolves them and
  answers with an `.f3d` or the cube's faces. Where the browser does not
  allow it, or the request cannot go (an application `ModelDecoder`, a
  format the worker does not know, a model whose `.f3d` would drop
  something, a file the worker could not read), the decode runs in place as
  before and `WebDecodeWorker.inPlaceReason` says why; `decoded` counts what
  the worker answered.
- **A panorama file becomes a cube off the calling isolate.**
  `EnvironmentMap.fromEncoded` decodes a Radiance `.hdr`, cuts the faces
  and convolves the chain on an isolate of its own, and cuts and convolves
  an image its decoder read there too; only the upload stays on the
  caller's. A device without cube textures is refused before any of it,
  and a `size` or `levels` below one is an `ArgumentError` at the call.
- **The renderer gives back the pipelines it lets go of.**
  `Renderer.dispose` disposes every pipeline its caches and passes hold,
  and `relinkShaders` and a material bundle added or removed retire the
  ones they drop through the frames-in-flight ring the textures and
  meshes already use, so a backend with driver pipelines frees them
  (`GraphicsDevice.releasePipeline`) instead of leaking a set per reload.
- **`warmUpInSlices` links the scene's pipelines asynchronously.** Every
  mesh's pipeline is asked of `GraphicsDevice.createPipelineAsync` at
  once, one link per material variant, before the frames in flight are
  drawn, so a device that compiles off the thread (WebGPU, WebGL2 with
  `KHR_parallel_shader_compile`) compiles them side by side while the
  loading screen answers. `onProgress` counts the links with the steps.
- **A caster is read once a frame for the sun's shadow keys.** Each
  cascade's key walked every caster again, reading its material, mesh,
  morph, instances and joints, and the static tiles' key walked them once
  more, so three cascades read the scene four times to decide whether to
  draw. What a caster brings to a key is now worked out once a frame and
  kept by its place in the scene; a cascade mixes in those of the casters
  its volume holds. Which tiles are redrawn is decided as before.
- **A headset's views go to their layers in the frame graph.**
  `ProjectionLayerNode` runs last, reads the finished picture and gives it
  back unchanged, and copies each of `FrameContext.views` into its own
  layer of the image a runtime handed out for the frame;
  `ProjectionLayerNode.check` refuses a device without texture copies by
  name, and an image with too few layers or in another format, before the
  first frame. `EnvironmentDepthNode` puts the real world's depth an AR
  runtime measured (`EnvironmentDepth`) into the frame as an `r32Float`
  texture under `environment_depth`, for a node that occludes with it.
- **A field is a frame-graph resource under its own id.**
  `FrameResources.provideField`, `field` and `tryField` carry a
  `flutter3d_fields` `FieldStorage` between the node that writes the field
  and the nodes that read it, ordered and culled as a texture is.
  `FieldUpload` puts a host field on a device every frame, the frame's
  copy of a field the simulation steps: a `BufferField` on the compute
  executor `ComputeExecutors.place` picks, or a `Texture3DField` on the
  device that draws. Placed before the frame (`place`), it refuses a field
  the device cannot hold with a `FieldResidenceException` naming the
  feature (`DeviceFeature.texture3D` on Impeller today), and the frame
  reports it as unsupported rather than throwing.
  `RendererSteps.addFieldUpload` places one and adds it in one call, as
  `addComputeStep` does a compute step; its registration takes it out and
  releases what it held.
- **An asset source says which version of a file it is, and its hash.**
  `AssetSource.contentHash` (the SHA-256 of what `read` returns, when the
  source knows it ahead) and `AssetSource.version` (the version in the
  place it comes from), both null by default, so a source written against
  1.0 says nothing and reads as before. The contract of `key` says a
  source with a version puts it in the key, so two versions never share a
  cache entry.
- **New: `HubAssetSource`, a model on the hub named by its reference.**
  `HubAssetSource(HubReference.parse('<uuid>@<n>'))`, with a
  `HubCachePolicy`; its key is `hub:<uuid>@<n>`, its version and hash the
  reference's, and it is sendable like any source. This release has no hub
  client, so `read` refuses with `HubRefusal.offline` and says to vendor
  the model; the client arrives as an addition.
- **A loaded model says who made it and on what terms.**
  `DocumentAsset.copyright` (glTF's `asset.copyright`), `author` and
  `license` (the `dc:creator` and `dc:rights` of the document's
  `KHR_xmp_json_ld` packet), and `xmp`, the packet itself kept whole so a
  key nothing reads survives a write; `DocumentAsset.copyWith`. The glTF
  reader reads all four and the writer writes them back. `DocumentAsset`'s
  hash no longer reads its `extras`, which compare by value.
- **The sun is 0.2666° in radius.** `ShadowSettings.sunAngularRadius` is
  0.004653 rad, the value its documentation always gave; it read 0.00465,
  which is 0.2664°. The sky's disc and a soft shadow's penumbra read it,
  so both grow by about 0.06 %.
- **A render material says what it is made of, and an instance its
  version.** `SurfaceMaterial.physicalMaterial` and
  `RenderMaterial.physicalMaterial` name a material of the engine's
  `MaterialCatalog` by id (`f3d.oak`, a plugin's `<pluginId>.<name>`);
  `SurfaceMaterial.materialVersion` is the version of the program its
  lighting model names that the instance was written for, null meaning 1.
  A `.fmat` writes them as `physicalMaterial` and `materialVersion`. A
  `.f3d` carries both in section 37, `materialReferences` (one record per
  material that says either), and the physical materials the catalog does
  not ship, whole, in section 36, `physicalMaterials`
  (`F3dDocument.physicalMaterials`, `F3dWriter(physicalMaterials:)`, kept
  by `F3dWriter.carrying`). Neither section is must-understand, so the file
  stays version 1 and a 0.8 reader skips them;
  `test/fixtures/v2/physical.f3d` is their fixture, laid out as version 2.
- **A `.f3d` says who made the model and on what terms.** Section 38,
  `assetRights`, one record holding the copyright, the author and the
  licence of the model it was converted from, read back as
  `DocumentAsset.copyright`, `author` and `license`; written only when one
  of the three is said, so a file without them is the bytes it was, and
  not must-understand, so a 0.8 reader skips it.
- **`Photometric.luminousEfficacy`: 683 lm/W, written once.** The
  candela's defining constant, what a spectrum weighted by the eye's
  luminosity function is multiplied by to come out in lumens; the fire's
  blackbody light reads it.
- **`FramePassNames`: the passes code outside the renderer names.**
  `decals`, `cameraVelocity` and `objectVelocity`, the strings
  `FrameResult.passes` reports, spelled once: the nodes, their
  `RenderStep`s, `RenderSettings.passOrder` and the conformance render
  checks all read them from here.
- **A material has a version of its own, and updates.** Material language
  version 3 reads `material Hatch version 3 { updates { 2: rename ink ->
  inkColor; 3: scale roughness 0.5; } … }`: `MaterialProgram.version` and
  `MaterialProgram.updates` (`MaterialRenameUpdate`, `MaterialScaleUpdate`,
  `MaterialRemoveUpdate`, an open `MaterialUpdate`), and
  `MaterialProgram.lift(values, from:)` carries an instance's values from
  the version they were written for, refusing a newer one with
  `MaterialVersionException`. An update of a parameter the material does not
  declare, or past its version, is refused where it is written. Versions 1
  and 2 read as before; `test/fixtures/v3/rim_glow.f3dmat` is the new
  version's fixture. The versions that brought each construct are named:
  `materialLanguageFirstVersion`, `materialLanguageStagesVersion`,
  `materialLanguageUpdatesVersion`, and `firstMaterialVersion`, the version
  of a material that says none.
- **The material language stands on the expression language.** Its
  parser extends `flutter3d_foundation`'s `ExpressionParser`, so a
  material's expressions are that language's tree: `MaterialExpression`,
  `MaterialConstant`, `MaterialConstruct`, `MaterialSwizzle`,
  `MaterialNegate`, `MaterialBinary`, `MaterialCall`, `MaterialType` and
  `MaterialBuiltin` are now names of `Expression`, `ExpressionConstant`,
  …, `ExpressionType` and `ExpressionBuiltin`; the inputs, parameters and
  `let`s are `ExpressionVariable`s and `MaterialExpressionVisitor` extends
  `ExpressionVisitor`. Versions 1 and 2 read exactly as before, which a
  record of every `.f3dmat` in the repository holds: the tree, the GLSL
  and the colour. A material calls the sixteen `materialBuiltins`;
  `MaterialBuiltin.glsl` is `name`, the same word; the builtins compute
  on `Portable` maths.
- **A technique's cube atlas producer is asked and run.** The `point
  shadows` node fits every row first and hands the moving atlas to
  `ShadowTechnique.cubeAtlasProducer` through
  `ShadowProducerContext.cubeAtlas`: a `ShadowCubeAtlas` (the atlas, its
  depth, the tile and `tileOf(row, face)`) with a `ShadowCubeLight` per
  occupied row (its row, position, range and each face's matrix as the
  device draws with it). The producer's node runs where the engine's
  casters would have been drawn; the static bake stays the engine's, and
  the engine draws every face again once the producer goes. A frame with
  no producer draws the pictures it drew.
- **A decal is painted on the software device again.** The decal pass
  bound its full-screen triangle before the stage's pipeline, and a
  pipeline bound clears what was bound before it, so on the software
  device every decal draw drew nothing. The triangle is bound after the
  pipeline, on every backend.
- **A skinning hook writes a buffer the scene draws.** `SkinningHook` names
  its `kernels` and `demand` and `record`s each claimed mesh into
  `SkinningContext.output`, a buffer of `FrameResourceIds.skinnedVertices`
  in the standard layout, which the scene draws through the unskinned
  stage. `RendererSteps.placeSkinningHook` places it as a compute step: on
  the drawing device, where the vertices never leave the GPU, or on the
  CPU, which uploads them; a demand nothing meets falls back to the CPU,
  its refusal kept as `skinningRefusal`. The synchronous shape is
  `HostSkinningHook.skin`, and `LinearBlendSkinning` is `SkinBlend` in it.
- **`RendererSteps.addComputeStep` puts a compute step in the frame.** It
  places the step on the executors `DeviceRegistry.computeExecutors`
  answers — the drawing device, the sidecar `registerWgpuSidecar` added,
  the CPU `registerCpuBackend` added — and adds it as a node. A step
  nothing can run is added all the same and reported as unsupported, with
  `ComputeStep.refusal` saying why.
- **A shadow technique's own producer draws the directional map.** The
  shadow pass fits the cascades first and draws after, and between the two
  it asks `ShadowTechnique.shadowMapProducer` with the fit in
  `ShadowProducerContext.cascades`: a `ShadowCascades` with the atlas, its
  depth attachment, the tile size, each cascade's matrix as the device
  draws with it, the light's direction and the depth convention. A node it
  returns draws the casters in place of the engine's, and the engine draws
  its own again the frame after it is gone. Every built-in filter answers
  null, and draws what it drew.
- **A data plugin's material on WebGPU reaches a registered compiler with
  its WGSL.** `runtimeMaterialBundle` hands a WebGPU compiler the stage
  written from the material's tree under the `webGpuStages` option.
- **A photo's tiles are the photo's own pixels.** `RenderViewSettings.window`
  takes a `FrameWindow`, the larger frame a target is one window of, and
  `capturePhoto` draws every tile as a window of the photo rather than
  through a `CropProjection`. On a device that lists
  `DeviceFeature.viewportBeyondTarget` the scene pass draws a window through
  the camera's own projection and a viewport the size of the frame, held to
  the target by the scissor, so each pixel is shaded from the position,
  depth and shadow lookup the frame drawn whole gives it; a crop interpolated
  the same surface through other arithmetic, and at a wall's foot one tap of
  the shadow filter landed the other side of a tie. Every pass that works on
  the finished target, and every device without the feature, sees the
  window through a crop, as before. A window with a render scale, an
  upscale or temporal anti-aliasing is refused, as is one whose view does
  not fill its target.
- **A frame with a pipeline the device will not build draws the rest and
  says so once.** `FrameResult.pipelineRefusals` holds the
  `PipelineRefusedException` each pipeline met this frame, taken from
  `GraphicsDevice.pipelineRefusals`; `RenderListener.refused` is called for
  each, `RenderListener.toBus` publishes it as `FramePipelineRefused`, and
  it goes to `developer.log` under `flutter3d.pipelineRefused`. The draws
  that needed the pipeline are skipped by the backend, where a lazily
  linked pipeline used to throw from the draw and `Renderer.render` rethrew
  it on every frame.
- **`ComputeStep`, a pass that computes.** A `RenderNode` whose kernels are
  `.f3dmat compute`: `prepare` places it on the first executor that loads
  them — the drawing device's own compute, then the wgpu sidecar, then the
  CPU — or at the placement it `demand`s, and answers a
  `ComputePlacementException` where nothing fits. An unplaced step is not
  supported, so the frame reports it as `PassSkip.unsupported` and culls
  what only read its output. `record` is handed a `ComputeContext`: the
  chosen executor, its device, each kernel's stage there and the
  executor's own encoder through `beginPass`.
- **Breaking: `AnimationInterpolation`, `AnimationPath`,
  `AnimationPointerProperty`, `AnimationPointerTarget`, `AnimationWrap`,
  `MaterialMap`, `ModelWriteFormat`, `ObjNormals`, `ReactiveShape`,
  `ResourceOrigin`, `SplatComposite`, `StlNormals`, `SurfaceAlphaMode`,
  `TemporalClip` and `TextureWrap` are open sets.** Classes with constants
  rather than enums, so a value a later minor adds (an interpolation another
  format has, a texture map a glTF extension brings) breaks no `switch`. The
  constants, `values`, `name` (the word every file already writes) and
  `toString` are unchanged, `byName` reads a name back, and the five whose
  position code reads keep `index`. `SplatColorSpace`, new in this release,
  is open too. The glTF types (`GltfAccessorType`, `GltfComponentType`,
  `GltfPrimitiveMode`) and `ShadowCasterFaces` stay enums, closed for good.
- **Breaking: `MaterialHintKind` and `ModelCameraProjection` are
  `abstract final` rather than sealed**, so a hint or a projection a later
  minor adds breaks no `switch`: one over them ends with a wildcard.
  `AnimationCondition` and `AnimationGoal`, new in this release, are the
  same.
- **Breaking: the material language's tree and `ResourceSize` are read
  through a visitor.** `MaterialStatement` and `ResourceSize` are `abstract
  base` classes rather than sealed ones, and `MaterialExpression`,
  `MaterialStatement` and `ResourceSize` each take `accept` with a
  `MaterialExpressionVisitor`, `MaterialStatementVisitor` or
  `ResourceSizeVisitor`. A kind a later minor adds, or a plugin's own,
  reaches the visitor's `visitUnknown`, so a translator written against 1.0
  keeps compiling and refuses the node by name. The GLSL emitter, the WGSL
  splice, the variant folder and the software evaluator are visitors now; a
  `switch` over the kinds outside the engine ends with a wildcard.
- **`f3d.pipeline`, the frame written down.** `PipelineDocument`
  (`pipelineFormat`, version 1, in `coreFormats`) holds a frame's anchors,
  its nodes with where each stands, what it reads, writes and keeps, its
  step and, for a node of a plugin's own, the `PipelineNodeKind` that makes
  it, the steps switched off and the settings slots read.
  `Renderer.describePipeline` writes a renderer's frame as one — the
  engine's own is `test/fixtures/v1/standard.pipeline.json` —
  `RendererSteps.fromDocument` applies one, making its nodes through the
  renderer's `PipelineNodeKinds` and taking everything back when cancelled
  or refused, and `RendererSteps.settingsFor` switches its steps off. A
  data plugin's `pipeline:` section (`pipelineSection`) is applied the same
  way.
- **Scene bindings, the renderer's half.** `SceneBindings`
  (`Renderer.sceneBindings`, `host.registry<SceneBindingRegistry>()`) holds
  the bindings and the kinds of node they make (`SceneNodeKind`, open and
  namespaced); `SceneBinding` pairs a spec with its kind and sets a
  material's parameters from a component's fields, blended between two
  steps through a `SceneBindingContext`. A data plugin's `bindings:`
  section (`bindingsSection`, among `renderDataSections`) installs into
  it.
- **Hooks into what a renderer draws and when.** `RenderHooks`
  (`Renderer.hooks`, `host.registry<RenderHooks>()`) holds a plugin's
  `DrawListHook`s — which meshes a view keeps and the order it draws them
  in, asked after the engine's own tests with a `DrawListContext` — its
  `LodPolicy`, which has the last word on a `LodGroup`'s level
  (`LodGroup.select(policy:)`), and its `SkinningHook`s, the seam a
  skinning pass of one's own comes through. `FramePacing.policy`
  (`PacingPolicy`) decides whether a frame is held, `AdaptiveQuality`'s
  third argument (`QualityPolicy`) which row the next is drawn at.
  `TextureCodecs` (`ModelDecoders.textureCodecs`) holds the image formats
  plugins read (`TextureCodec`, `TextureDecodeContext`), which
  `uploadEncodedImage(codecs:)` offers the bytes first. A material's own
  vertex stage may ship its instanced and lightmapped variants
  (`LightingModel.vertexVariants`, `VertexStageVariant`), drawn against the
  layouts in `MeshVertexLayouts`.
- **Hooks in the light loop.** `LightTypeHook` packs the lights of a
  `LightType.custom` of a plugin's own, registered with the renderer's
  `LightTypes` (`host.registry<LightTypes>()`, `Renderer.lightTypes`): each
  type gets a code from `LightTypes.firstPluginCode` up, written into the
  row the lit stages read, and the hook fills the rest of the row through a
  `LightPackContext`; a custom type with no hook is packed as its base. A
  `DecalNode` may be painted through a stage of a plugin's own
  (`DecalNode.lighting`), and `DecalSettings.decalsPerDraw` and
  `picturesPerDraw` are the per-draw limits the pass cuts by, within
  `maxDecalsPerDraw` and `maxPicturesPerDraw`. `ShadowTechnique` gains
  `shadowMapProducer` and `cubeAtlasProducer`, with `ShadowProducerContext`,
  the seams a technique of one's own draws the shadow maps through.
- **A plugin's lit model binds blocks and textures of its own.** In a
  `f3dmat 2` surface, `uniform(Hair) vec3 tint = …;` is a member of a block
  of the material's own and `texture fur;` a texture of its own, bound as
  `material_fur`. `MaterialSlotTable` lists them in the order a backend
  numbers them (`MaterialBlockSlot` with its std140 members,
  `MaterialTextureSlotEntry`); `MaterialBindings.slots` and
  `LightingModel.slots` carry it, the GLSL emitter declares each block and
  sampler, and the renderer binds each block from `RenderMaterial.parameters`
  by its members and each texture from `extraTextures`. WebGPU builds such
  a material in the build, not while the game runs.
- **`RuntimeShaders` asks a backend's own material compiler first.** Given
  a `MaterialCompilerRegistry` (`compilers:`), a data plugin's material is
  handed to the compiler registered for the engine's backend — a fifth
  backend's included — and its section goes into the bundle beside the
  source; a compiler that runs in the build only is refused at run time
  with the backend named. `runtimeMaterialBundle` takes the same
  parameter.
- **A plugin's registrations are in its namespace, and its lighting
  models are its engine's.** Through a plugin's view, `RendererSteps`
  refuses with a `PluginException` a step, a node, a resource the node
  makes, an anchor or a settings slot of its own named outside
  `<namespace>.` (`PluginManifest.namespace`); the application's own and
  the engine's packages' are not held to one. `LightingModels` is one table
  per engine rather than per process: `Renderer.lightingModels`, reached by
  a plugin as `host.registry<LightingModels>()` through the render steps'
  companions — the one entrance, so `RendererSteps.addLightingModel` and
  `lightingModels` are gone and `LightingModelAddon` takes its `stages` as
  a field that goes to `addMaterials` instead of answering `stagesFor`. A
  plugin's model is named `<namespace>_<Name>`, since a shader's name has
  no dot. Names compare exactly: `named('pbr')` is no model.
  `LightingModels.shipped` is the built-in models alone, what a document
  read with no engine at hand is read against; `readFmat`, `writeFmat`,
  `surfaceMaterialFromJson` and `surfaceMaterialToJson` take an engine's
  table as `lightingModels`.
- **Every view of a frame, and the velocity on its own.**
  `FrameContext.views` lists the frame's views as `FrameView`s — the
  matrices each draws through, its viewport, its index and
  `previousViewProjection`, the view-projection the same view drew through
  the frame before — and `viewIndex` says which one a node draws for.
  `FrameView.posed` takes a pose and an asymmetric `Projection` as a
  headset's runtime states them, so views can come from outside the
  renderer. `FrameView.resourceFor` and `FrameContext.perView` name a
  resource a node keeps once per view (`<name>#<index>`, the first view's
  under the plain name). `RenderStep.velocity` is a step of its own: the
  velocity passes run while the temporal resolve, the motion blur, or any
  placed node that declares a read of `FrameResourceIds.velocity` wants
  them, and `without({RenderStep.velocity})` takes the two readers that
  need it with it.
- **A node declares itself into a builder.** `FrameGraphNode.setup` hands a
  `FrameGraphBuilder` what the node reads, writes and keeps — by default
  the getters, so every node written before it is unchanged — and
  `FrameGraph.compile` works the frame out from those declarations.
  `FrameGraphBuilder.create(ResourceDesc)` is how a plugin's node makes a
  resource of its own, or several for a pass with several colour outputs:
  the frame knows its description before the node runs
  (`CompiledFrameGraph.created`, `descriptorOf`), makes it at its first
  use, retires it after its last reader and, with `FrameResources.alias`,
  lends it a texture that finished earlier in the frame.
  `FrameResources.declare` from inside `execute` stays as the documented
  exception. `FrameGraphBuilder.place` and the `FramePlacer` handed to
  `compile` are where a compute step's placement is decided; a node no
  placer places is skipped as `PassSkip.unsupported`.
- **What loads in the background goes into a scene in the order it was
  asked for.** `Scene.reserveTurn` hands out a `SceneTurn` when a load
  starts; the loader awaits `ready`, attaches what it loaded and calls
  `release` in a `finally`. The renderer's cull tree and draw order are
  built from the order meshes were registered, and models decoded on
  isolates of their own arrive in either order, so a replay drew one of
  two frames depending on which came back first. `FixtureVisuals`,
  `ActorVisuals`, `ModelVisuals` and `Model3D` share the one line a scene
  keeps, whatever mix of them loads into it, and each releases the turns
  its unfinished loads hold when it is disposed. A turn opens the moment
  the one before it is released, by that call rather than through any
  zone's queue (`isReady` says whether it has), so a load awaited from
  `tester.runAsync` gets in.

- **A data plugin's materials and render steps are read here.**
  `package:flutter3d_core/data_plugins.dart` has `materialsSection` and
  `renderStepsSection` (`renderDataSections`, both), which an engine
  registers in its `DataSectionRegistry`, and `RuntimeShaders` with what it
  builds on (`runtimeMaterialBundle`, `spliceMaterialWgsl`,
  `fullscreenMaterialWgsl`, `RuntimeBackends`), moved from
  `flutter3d_plugin_runtime`, which no longer depends on this package.

- **A photo's tiles draw depth from one near plane.** Under reversed depth
  each view fits its near plane to the nearest box it holds, and a tile of
  `capturePhoto` holds only what its crop sees, so the tiles of one photo
  drew the same surface at different depths and a tie between two coplanar
  faces settled differently on each side of a seam. `Renderer.depthNearFor`
  answers the plane a whole view would be fitted to without drawing it,
  `RenderViewSettings.depthNear` hands a view that plane in place of its
  own fit, and `capturePhoto` gives every tile the whole photo's.

- **Breaking: `FrameResourceIds.hdrColor` and `FrameResourceIds.sceneColor`
  are `hdr_color` and `scene_color`.** The frame's resources, steps and
  passes are named in American spelling like every identifier:
  `RenderStep.colorGrade` is `color grade` and `RenderStep.sceneColorCopy`
  and its pass are `scene color copy`. A plugin that names them through the
  constants is unchanged; one that spelled `ResourceId('hdr_colour')` by
  hand, or looks for `'colour grade'` in `FrameResult.skipped`, spells it
  the new way.
- **A material's parameters are typed, checked and overridden per node.**
  `ParameterKey<T>` names a parameter as its `.f3dmat` does, with the
  `ParameterType` its value is laid out as (`float`, `vec2`–`vec4`,
  `color`, `colorWithAlpha`, or a plugin's own) and the `Unit` it is in.
  `MaterialParameters` sets and reads them by key from code (`set`, `valueOf`)
  and by name from data (`setNamed`, taking numbers, vectors, colors and
  `Quantity`s converted into the declared unit), checked against a
  `MaterialParameterSchema` — `fromProgram` for a parsed `.f3dmat`,
  `BundledMaterials.schema` for a bundle's — and refusing an undeclared
  name, another width or a compile-time `param` with a
  `MaterialParameterException`. `MaterialParameters.over` types a
  `RenderMaterial.parameters` map in place. `MeshNode.parameters` overrides
  the material's values for that node alone, in every pass that draws it
  (its shadows included); such a node is never folded into an automatic
  batch.
- **A resource cache streams: a budget, a queue, priorities and
  cancellation.** `MemoryBudget` holds limits per `MemoryCategory` and in
  all, is charged and refunded, and tells `onCrossed` each time a limit is
  crossed either way. A `ResourceCache` given a `budget` and `sizeOf`
  charges each value to its `categoryOf` and, while the budget is over,
  evicts what nobody holds, least wanted and longest released first. With
  `maxConcurrentLoads` the loads wait in a queue the most wanted leaves
  first. `request` hands back a `ResourceRequest` whose `priority` can
  change while it waits and which `cancel` calls off (its handle completes
  with `ResourceLoadCanceledException`); a `ResourceHandle`'s `priority` can change
  while it is held. `acquire` takes a `priority` and works as before.
- **`RenderSettings.telemetry` says how much of a frame is measured.**
  `TelemetryLevel.off` keeps the frame's totals and nothing per node;
  `counters` keeps a `FramePass` per node and a `FrameResourceUse` per
  resource (its id, versions, size, format and bytes) without reading a
  clock; `timings`, the default and what every frame did before, adds each
  node's CPU and GPU time and a timeline span per node. The renderer reads
  one clock for the whole frame rather than one per node.
- **Breaking: `FramePass` is a class, not a record.** Its getters are the
  record's fields, so reading one is unchanged; a test that built one as a
  record literal writes `FramePass(name: …)`. `FrameResult.resources` is
  new beside `passes`.
- **A frame graph is compiled once while nothing changes.**
  `FrameGraph.compile` gives the last compile back when the nodes (by
  name, declarations, `isActive` and `isSupported`), the externals, the
  outputs and the switched-off passes are what they were: the same object
  for the same nodes, the same order over this frame's nodes otherwise. The
  renderer keeps one graph, cleared and filled each frame, so a steady
  frame skips the search over every declaration.
- **A held frame keeps its pipeline stalls.** `FrameResult.toHeld` copied
  every field but `pipelineStalls`, so the frame handed back while the GPU
  was behind reported none where the frame it repeats had some.
- **Decals sort on packed keys, and glass defers without allocating.** The
  decal pass orders its decals by one integer per decal (order and index)
  in lists the renderer keeps, where it built and sorted a record per
  decal through a comparator each frame; a view whose transparent half or
  glass is drawn later keeps its matrix, eye and forward in slots the
  renderer reuses, where it cloned three objects per view per frame.
- **The pre-1.0 light unit is no longer named; the defaults are.**
  `Photometric.legacyUnit` and `legacyNits` are gone from the API: a light
  is lux or candela and an emissive is nits, and a number in the old unit
  has no place in new code. What a default-made light, sun and glow are
  stays as it was, and has a name: `LightNode.defaultIntensity` (5 790.6,
  lux for a sun, candela for a lamp) and
  `RenderMaterial.defaultEmissiveStrength` (1 843.2 nits). A reader of a
  format that stores a multiple of the default (a glTF emissive strength, a
  level's light) multiplies by them. `Scene.ambientIntensity` defaults to
  347.4 lux and `Atmosphere` to an 11 581-lux sun and a 1 737-lux ambient,
  the numbers they were, so every picture is the same.
- **One vocabulary for a step that is off.** `RenderSettings.without` and
  `only` switch steps, `RenderSettings.stepsOff` records what was asked
  off, and `RenderStep.isOn` says whether a step's own switch is on now.
  The rest were the renderer's own arithmetic and left the API:
  `RenderSettings.switchedOffSteps`, `RenderStep.switchOff`,
  `switchedOffIn`, `reportSkips`, `withDependants` and
  `withPrerequisites`. `settings.without({step})` is what `step.switchOff`
  did, recorded.
- **Breaking: what the core answers as several values is a class, not a
  record.** A record's shape cannot grow without breaking every caller, a
  class's can. `ClusterDraws.indicesFor` answers a `ClusterIndices`,
  `DepthOfFieldSettings.lensFor` a `ThinLens`, `EnvironmentMap.fromSky`,
  `fromPanorama` and `fromEncoded` an `EnvironmentCube`,
  `IrradianceField.toAtlas` an `IrradianceAtlas`,
  `MeshData.generateTangents` a `GeneratedTangents`, `TriangleBvh.raycast`
  a `TriangleHit`, `advanceTime` a `PlayheadStep`, `optimizeVertexFetch` a
  `VertexFetchOrder`, `photoSettings` a `PhotoPlan`,
  `universalBlockFormat` a `UniversalBlockFormat` and `PhysicalSky.look` a
  `PhysicalSkyRay`. Each getter has the old field's name, so `.mesh` and
  `.count` read as before; a destructuring pattern names the class,
  `final GeneratedTangents(:mesh) = …`. Math pairs stay records: a size
  (`resolve`, `hdrSizeOf`), a depth range, a jitter, a projected point,
  a pair of moments, a color triple through a lookup table, an
  eigen-decomposition and glTF's two filter codes.
- **Breaking: an irradiance field takes and gives `LinearColor`s.**
  `IrradianceField.writeIrradiance` and `writeIrradianceTexel` take one,
  `readIrradiance` and `sample` answer one and no longer fill an `out`
  vector. `Vector3(r, g, b)` is `LinearColor(r, g, b)`, or
  `vector.toLinearColor()`; read `.r`, `.g`, `.b` where you read `.x`,
  `.y`, `.z`.
- **Breaking: seven sets that grow are open classes, not enums.**
  `ModelLightType`, `ShadowCastingMode`, `MaterialAlphaMode`,
  `AnimationBlend`, `DiffuseModel`, `SortMode` and `TangentMethod` are
  `final class`es with the same constants, a `values` list and a `name`
  that is the wire name a file or a tool writes. A constant reads as
  before; a `switch` that named every value needs a wildcard case, which
  `flutter3d migrate` adds with a TODO, and `.index` is gone. The `.f3d`
  and glTF writers refuse a light type they have no word for.
- **Breaking: `MaterialExpression` is an `abstract base class`, not
  `sealed`.** A `switch` over an expression needs a wildcard case now, which
  `flutter3d migrate` adds with a TODO, and a tool may extend it with its
  own node. Folding, evaluating and emitting refuse a kind this build does
  not know with an `ArgumentError` naming it.
- **The browser refuses a file read with `UnsupportedCapabilityException`.** A read
  by path in a web build throws the foundation's refusal for
  `PlatformFeature.fileSystem`, the capability a platform lacks the way a
  device lacks a `DeviceFeature`, instead of a bare `UnsupportedError`; a
  `CapabilityException` handler now catches it.
- **Breaking: `DeviceClass.parse` throws for a name that is not a class.**
  It throws an `UnknownDeviceClassException` (a `Flutter3dFormatException`)
  naming the classes there are; `DeviceClass.tryParse` is the lookup that
  answers null, which is what `parse` did before.
- **Breaking: the engine's upper limits are getters.**
  `FramePacing.maxFramesInFlight`, `InstancedMeshNode.maxMorphTargets`,
  `Skeleton.maxJoints`, `ShadowSettings.maxResolution` and
  `ShadowSettings.maxCubeTile` read as before but are no longer constants,
  so a later release can raise one without breaking the code that reads
  it. Only a constant expression that named one (a default value, a
  `const` list) has to change. `Pose.jointMatrices` takes `int? maxJoints`
  and fills to `Skeleton.maxJoints` when it is not given.
- **Breaking: `TonemapCurve.agxFull` is gone.** It drew the same picture
  as `TonemapCurve.agx` since 0.7.4; `dart fix` renames it. `values` lists
  five curves, and a frame that still carries code 5 draws as `agx`.

- **Hashed alpha stays put through a shift of the origin.** The renderer
  carries the scene's origin in a hashed material's cutoff, below the -2
  that says "hashed", so the noise is counted from the world's start and
  `Scene.shiftOrigin` no longer re-rolls every leaf. The noise is a
  `sin`-free hash that repeats every eight metres, so a hashed surface draws
  a different pattern than before, the same on every GPU.
- **A crowded light cell keeps its strongest lamps.** A cell holding more
  lights than the shader reads ranks them by the per-draw selection's score
  rather than scene order, and whether the cells fit the light list is
  settled before any draw chooses its lights, so a crowded view keeps its
  fade instead of popping at the eighth slot. `LightBuffer.relevanceTo` is
  that score.
- **Render bundles under reversed depth.**
  `ContributorFrame.createRenderBundleEncoder` records a bundle with its
  depth tests turned while `reversedDepth` is true; a bundle with a depth
  attachment replayed into a reversed pass without it fails an assert in a
  debug build.
- **The reversed-depth near fit is tighter and safer.** It is made only
  when the device really draws reversed, not whenever the setting asks; a
  sky dome (a negative `drawBucket` without depth writes) is left out of it
  and drawn through the camera's own near plane; `MeshOverlay` and a
  `SplatContributor` without a tree report their bounds to it.
- **`viewAxisOf` reads a perspective matrix's bottom row**, so an infinite
  or reversed projection gives the camera's axis rather than dividing by
  the far plane's w of nought.
- **Warm-up links the opaque stage play draws with**, for every lit model
  and not only the one the warm-up frames saw, and an application's own
  `Unlit` with no `UnlitOpaque` of its own now draws opaque meshes too,
  where the backend's opaque variant stood in for it.
- **`.fmat` keeps a texture slot's transform.** A slot's `transform`
  (`offset`, `scale`, `rotation`) is read and written, so a
  `KHR_texture_transform` survives a material file.

- **Breaking: the graphics vocabulary, the foundation and the plugin API are
  not re-exported.** `package:flutter3d_core/flutter3d_core.dart` handed on
  the hardware's types (all of `flutter3d_hardware` in 0.8), `LinearColor`,
  `WorldPosition` and the vector crossings, `OriginShifted`, `RenderAnchor`,
  `RenderStepRegistry` and `Registration`, and `geometry.dart` and
  `formats.dart` handed on `LinearColor`. A file that names them imports the
  package that declares them and depends on it; `dart fix` adds the import and
  `migrate` the dependency. `flutter3d` still names what an application spells
  of all three.

- **`DecoderRegistry` is declared here**, the slot `ModelDecoders` fills;
  it was a marker in `flutter3d_plugin_api`. The `vector_math` crossings
  are `flutter3d_foundation`'s.
- **Breaking: `liquidMeshes`, `LiquidLayerMesh`, `jetMesh` and
  `particleMesh` moved to `flutter3d_effects`**, and the core no longer
  depends on `flutter3d_physics`: a liquid in a vessel and a jet are the
  physics', and the meshes that draw them are a view of it. Import
  `flutter3d_effects`. New in 1.0, so no 0.8 code calls them.

- **The physical sky is as bright as it is.** Its scattered light and its
  ground were carried on the renderer's illuminance scale where the phase
  functions make luminance, and came out π times too dark, about 1.65 stops.
  `PhysicalSky.radiance`, the sky pass on every backend and the software
  rasteriser now draw nits; `PhysicalSky.illuminanceLux`, the meter
  `PhysicalCamera.forSky` reads, gives what it gave. A default sky under
  the reference camera is now far past white at noon, as a real one is at
  f/4 and a sixtieth: meter it. Every golden with a physical sky moves.
- **Ozone in the physical sky.** `PhysicalSky.ozone`, a multiple of the
  Earth's, 1 by default: Bruneton's 0.650, 1.881 and 0.085 per million
  metres at the peak of a layer 25 km up and 15 km either side. It absorbs
  orange at dusk and keeps the zenith blue, and moves noon by a few per
  cent.
- **The sun's disc is its radius.** `SkySettings.sunAngularRadius`
  defaults to 0.2666° (0.00465 rad), `ShadowSettings.sunAngularRadius`, the
  same constant the soft shadows use; 0.53° was the diameter.
- **A spot's falloff is squared**, as `KHR_lights_punctual`'s is: the ramp
  between the cone's two cosines times itself, on the surfaces, the
  volumetric fog, the software rasteriser and the probes' gather. A spot's
  edge is softer and its pool a little smaller.
- **A volume's thickness scales with its node**: the geometric mean of the
  node's axis scales, applied where the material is bound for the draw, as
  glTF's `KHR_materials_volume` says a transform applies.
- **Docs**: `RenderMaterial.defaultEmissiveStrength` is drawn at 1.6 by the
  reference camera,
  whose white is 1152 nits; an overcast day is 1 000 to 10 000 lux; the
  auto exposure's default limits are EV100 7.6 to 12.6, and its 0.18 target
  is about 0.8 of a stop above a K = 12.5 meter; `PointerTargets` passes a
  light's lux or candela through.
- **Breaking: debug and vertex colours are `LinearColor`s.** `DebugDraw`'s
  lines and gizmos, `DebugColors` (now `static final`), `MeshOverlay`'s
  `edge`, `point`, `ribbon` and `wash`, `OverlayBatch.vertex`,
  `MeshBuilder.addVertex(color:)`, `MeshData.withColor`,
  `buildPolyline(colors:, color:)`, `CellGrid.mesh(color:)` and
  `neutralColor` take or hold a linear colour. `DebugDraw` encodes each
  line for the display, so a colour it wrote as sRGB numbers is
  `LinearColor.fromSrgb` of them; `MeshOverlay.asDrawn` is gone, its
  conversion being `LinearColor.fromSrgb`; vertex colours keep their
  numbers. `linearFromSrgb` is gone too: `LinearColor.fromSrgb`.
- **Breaking: `SolidColorTexture` takes a `LinearColor`.** It stores the
  colour sRGB-encoded, as a base-colour texture's texels are;
  `SolidColorTexture.texel(r, g, b, a:)` writes data (a normal map's) as
  it is, `texel` replaces `color`, and `white` and `flatNormal` are
  constants.
- **Breaking: a grade's `lift`, `gamma` and `gain` are `LinearColor`s**, on
  `LookSettings` and (`lift`, `gain`) `PhotoFilter`, one value per channel,
  so the settings and every `PhotoFilter` can be `const`. The numbers are
  the same.
- **Scene space has a name.** `docs/CONTRACTS.md` defines world space
  (`WorldPosition`), scene space (float32, relative to `Scene.origin`) and
  local space, and the renderer's extension API says which it takes:
  `PassContributor.boundsFor`, `RenderServices.encodeScene`,
  `ContributorFrame.viewProjection`, `ContributorLights.bind` and
  `DebugDraw` are in scene space. `DebugDraw.addWorldLine` draws between two
  `WorldPosition`s, measured from `DebugDraw.origin`, which the renderer
  sets to the drawn scene's origin each frame.
- **The directional shadow is drawn through `ShadowTechnique`.** An open
  base class the renderer asks three things of each frame: how many
  cascades (`cascadesFor`), what turns the map into moments
  (`prefilterFor`, a `ShadowPrefilter` naming a full-screen stage in
  `Renderer.shaders` and its blur radius), and which lookup the lit draws
  make (`kernelFor`: `ShadowKernel.box3x3`, `.blockerSearch(lightRadius:)`
  or `.moments(bleedReduction:)`). The built-in filters are instances,
  `ShadowFilter.pcf.technique` is `ShadowTechnique.pcf`, and they read the
  settings as the renderer always did, so no picture changes.
  `ShadowFilter.custom(name, base:, technique:)` draws with a technique of
  one's own; without one it is drawn as its base, as before. What a
  technique cannot change is the lookup itself, which is compiled into the
  lit stages: a lookup of one's own is a lit stage of one's own, and
  `ShadowTechnique`'s documentation says how.
- **The transparent half can be switched off by name.**
  `RenderStep.transparent` and `RenderStep.sceneColorCopy` are steps like
  the others, switched by `RenderSettings.stepsOff` (they have no setting of
  their own, since the split follows content): `without({transparent})`
  draws the frame in one pass as before the split, and `sceneColorCopy` off
  keeps the split with the glass reading the environment. The hidden
  `RendererInternals.debugSuppressedPasses` hook is gone, and the tests that
  used it switch the steps instead. Since both are in `RenderStep.values`,
  `RenderSettings.only` now switches them off too unless they are kept.
- **Breaking: `.f3d` writes codes, never an enum's `.index`.** The alpha
  mode, the wrap modes and a track's path and interpolation go through
  explicit tables (`f3d_wire.dart`), whose codes are the ordinals the format
  froze at, so no file changes; reordering an enum can no longer change what
  a file means, and a structure rule keeps `.index` and `values[` out of the
  format's code.
- **Breaking: re-exporting a `.f3d` keeps its bundle.** `F3dModelWriter`
  writes through `F3dWriter.carrying`, so a document read from a `.f3d`
  is written back with its programs, prefabs, files and every section of a
  kind the engine does not write (`F3dDocument.extraSections`, flags
  included). `F3dDocument.section` answers an `F3dExtraSection` instead of
  a record, with the same `bytes`, `count` and `flags`; `F3dWriter` checks
  that an extra section is not one of the engine's kinds, which
  `F3dExtraSection`'s constructor no longer does. A `v1/bundle.f3d` fixture
  joins the `v2` one.
- **Breaking: `ModelDecoder`, `ModelWriter`, `CheckedModelWriter` and
  `ModelDocument` are `abstract base class`es** (decision 5): a decoder or
  a writer of your own `extends` it and is `final` or `base`, and a member
  added in a minor arrives with a default. `ModelFormat` is a class with
  constant values instead of an enum, so a `switch` over it needs a
  default.
- **Breaking: `AnimationPointer.parse` throws an
  `AnimationPointerFormatException`** for a pointer this engine does not
  animate; `AnimationPointer.tryParse` answers null as `parse` did. A
  `.f3d` pointer track the reader skips is said in `F3dDocument.warnings`,
  no longer dropped in silence.
- **`.fmat` keeps what it does not read.** `MaterialDocument.unknown` holds
  the top-level keys of a later build's material, and `writeFmat` writes
  them back, so opening and saving a material no longer loses them.
- **`coreFormats` names the shader bundle and the trace** (`hardwareFormats`)
  beside the model formats and the frame capture. The material language's
  format id is `f3d.materialLanguage` (`f3d.material` is an alias), and
  `FormatSpec.binary` is `enveloped`.

- **Breaking: `EnvironmentMap.fromSky`, `fromPanorama` and `fromEncoded`
  throw where they answered null.** A device without cubes throws
  `UnsupportedCapabilityException` (ask the new `EnvironmentMap.isSupportedOn`), a sky
  that is off or pixels of the wrong size an `ArgumentError`, and bytes
  neither reader takes the new `PanoramaFormatException`.
- **Breaking: `RenderSettings.needsSurfaceBuffer` is gone**, deprecated in
  1.0.0 and removed while breaks are allowed: ask the compiled frame,
  `CompiledFrameGraph.isConsumed(FrameResourceIds.surfaceBuffer)`.
- **The core reads the shaders' tables through
  `flutter3d_shaders/internal.dart`** rather than its `src/`.
- **Breaking: every colour the renderer takes is a `LinearColor`.**
  `RenderMaterial.baseColor` and `emissive`, `SurfaceMaterial.baseColor`
  and `emissive`, `MaterialExtensions.specularColor`, `sheenColor` and
  `attenuationColor`, `ModelLight.color`, `MeshNode.tint` and
  `outlineColor`, `DecalNode.color` and `emissive`,
  `PlanarReflectorNode.tint`, `LineStripNode.color`, the instance colour of
  `InstancedMeshNode.addInstance`, `acquire` and `setColor`
  (`InstanceHandle.setColor` too), `SkyGradient`'s stops and `SkyColor`,
  `gather`'s `sky`, and the colours of `FogSettings`,
  `LightShaftSettings`, `VolumetricFogSettings`, `XraySettings` and
  `HighContrastSettings` were `Vector3`/`Vector4`, some of them holding
  sRGB. They are linear now and assigned whole; the renderer encodes where a
  shader wants the encoded value, so `LinearColor.fromSrgb` of the old
  numbers draws the old picture. Files keep what they stored: each reader
  and writer converts. `formats.dart` exports `LinearColor`.
- **Breaking: emissive is nits, ambient and the sky's sun disc are lux.**
  `RenderMaterial.emissiveStrength` defaults to
  `RenderMaterial.defaultEmissiveStrength` (1 843.2, what one stood for);
  `Scene.ambientIntensity` to 347.4 lux (0.06 of the old unit),
  `Atmosphere.ambientIntensity` to 1 737.2 lux (0.3 of it);
  `SkySettings.sunIntensity` is lux. A
  file's emissive strength stays a plain multiple and is converted where the
  material is made. `Photometric.toEngine`, `PhysicalCamera.nitsPerUnit` and
  `luxPerUnit` are gone: the renderer's own scale is internal, and
  `RenderMaterial.defaultEmissiveStrength` beside
  `LightNode.defaultIntensity` carries a pre-1.0 number over.
- **Breaking: a view's past is its own, so views drawn by separate
  `render` calls keep their velocity and their temporal resolve.**
  `FrameHistory.of(node)` is `of(node, view)` and `moved(node)` is
  `moved(node, view)`: each view keeps the matrix it was last drawn with
  and its own copy of the nodes (the views of one call share the first's),
  and `viewProjection(view)` answers from that view's last frame rather
  than only from the renderer's. A view's state, history textures
  included, goes back to the device after `Renderer.viewIdleFrames` calls
  that did not draw it, so views made afresh every frame for several
  cameras no longer pile up; a view made afresh carries on the state of
  the latest view of the same camera, which then starts afresh if it is
  drawn again.
- **A floating origin is no motion to the renderer.** A `Scene.shiftOrigin`
  between frames moves what the history recorded by the same shift as the
  nodes, so the velocity is nought and the resolve does not smear; the
  occlusion reading is dropped as a cut drops it; and the scene moves its
  `irradianceField`'s origin with its nodes.
- **Breaking: one way to add a bundle of materials.**
  `Renderer.addMaterials` and `removeMaterials` are gone;
  `renderer.renderSteps.addMaterials(library)` adds it and returns the
  `Registration` whose `cancel` takes it out. `dart fix` carries the add.
- **`LightType` and `ShadowFilter` are open sets.** `LightType.custom(name,
  base:)` and `ShadowFilter.custom(name, base:)` name a kind or a filter of
  one's own, drawn as its `base` (itself for the built-in ones), which the
  engine reads wherever it decides how to draw. 1.0 has no interface for a
  shadow technique of one's own; a later minor may add one. `LightType.index`
  is a getter.
- **Breaking: `LightNode.maxLights`, `LightNode.maxExtraLights` and
  `Renderer.shadowedLights` are static getters**, with the same values (8,
  24, 6), so a later minor can change them without a number compiled into
  callers; only a `const` expression that read one stops compiling.
- **`Renderer.create(replacing:)`**: a renderer made after a device loss
  takes over the old one's `renderSteps`, so the plugins installed again
  extend it.
- **Breaking: a pass is switched off by its step, and only by its step.**
  `RenderSettings.disabledPasses`, a set of node names, and
  `RenderSettings.undisablePasses`, the three names it refused, are gone;
  `RenderSettings.pixelAlteringPasses` is `pixelAlteringSteps`, a set of
  `RenderStep`. `settings.without({RenderStep.bloom})` switches the step off
  through its own setting and `FrameResult.skipped` reports
  `PassSkip.switchedOff`, where the name reported `PassSkip.disabled`; a
  plugin's pass is switched off by the step it was added with.
  `forMeasurement` goes through `without`, so the effects' own settings read
  off in what it returns; the frame is the one it drew. The transparent half
  and the scene's colour copy are content, not steps, and can no longer be
  left out of a frame that holds glass.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `DebugDrawOptions` is `DebugDrawSettings`, `RenderTargetSpec` is
  `RenderTargetDescriptor`, `RenderViewOptions` is `RenderViewSettings`,
  `SamplerOptions` is `SamplerDescriptor`, `VertexLayoutSpec` is
  `VertexLayoutDescriptor`. Every settings class is `final` with a `const`
  constructor and a `copyWith` over every field; a nullable field is reset
  with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kCaptureTextureFormats` is
  `captureTextureFormats`, `kDefaultVertexCacheSize` is
  `defaultVertexCacheSize`, `kF3dHeaderBytes` is `f3dHeaderBytes`,
  `kF3dMagic` is `f3dMagic`, `kF3dSectionEntryBytes` is
  `f3dSectionEntryBytes`, `kF3dSectionEntryBytesV2` is
  `f3dSectionEntryBytesV2`, `kF3dVendorKindStart` is `f3dVendorKindStart`,
  `kF3dVersion` is `f3dVersion`, `kF3dWideMagic` is `f3dWideMagic`,
  `kFmatVersion` is `fmatVersion`, `kImpostorGrid` is `impostorGrid`,
  `kIrradianceReach` is `irradianceReach`, `kKtx2HeaderBytes` is
  `ktx2HeaderBytes`, `kKtx2HeaderOffset` is `ktx2HeaderOffset`,
  `kKtx2Identifier` is `ktx2Identifier`, `kKtx2IndexBytes` is
  `ktx2IndexBytes`, `kKtx2IndexOffset` is `ktx2IndexOffset`,
  `kKtx2LevelIndexEntryBytes` is `ktx2LevelIndexEntryBytes`,
  `kKtx2LevelIndexOffset` is `ktx2LevelIndexOffset`,
  `kMaterialAmbientInputs` is `materialAmbientInputs`,
  `kMaterialCompositeInputs` is `materialCompositeInputs`,
  `kMaterialComputeInputs` is `materialComputeInputs`,
  `kMaterialDepthCompares` is `materialDepthCompares`,
  `kMaterialDepthCompareWire` is `materialDepthCompareWire`,
  `kMaterialDepthLayerLimit` is `materialDepthLayerLimit`,
  `kMaterialFullscreenInputs` is `materialFullscreenInputs`,
  `kMaterialInputs` is `materialInputs`, `kMaterialLanguageVersion` is
  `materialLanguageVersion`, `kMaterialLightInputs` is
  `materialLightInputs`, `kMaterialLitInput` is `materialLitInput`,
  `kMaterialNothingBehind` is `materialNothingBehind`,
  `kMaterialSceneInputs` is `materialSceneInputs`,
  `kMaterialTextureBindings` is `materialTextureBindings`,
  `kMaterialVertexInputs` is `materialVertexInputs`,
  `kMaterialVertexOutputs` is `materialVertexOutputs`, `kMaxPayload` is
  `maxPayload`, `kNeutralColor` is `neutralColor`, `kNeutralJoints` is
  `neutralJoints`, `kNeutralTangent` is `neutralTangent`, `kNeutralWeights`
  is `neutralWeights`, `kNoHit` is `noHit`, `kPayloadBits` is
  `payloadBits`, `kPayloadMask` is `payloadMask`, `kRadixThreshold` is
  `radixThreshold`, `kRootMotionExtra` is `rootMotionExtra`,
  `kShadowedLights` is `shadowedLights`, `kSortKeyBits` is `sortKeyBits`,
  `kSplatFloatsPerVertex` is `splatFloatsPerVertex`, `kSplatGpuSortLimit`
  is `splatGpuSortLimit`, `kSplatKeyMax` is `splatKeyMax`,
  `kSplatLeanLimit` is `splatLeanLimit`, `kSplatLowPass` is `splatLowPass`,
  `kSplatOctreeExtension` is `splatOctreeExtension`,
  `kSplatOctreeHeaderBytes` is `splatOctreeHeaderBytes`,
  `kSplatOctreeNodeBytes` is `splatOctreeNodeBytes`, `kSplatOctreeVersion`
  is `splatOctreeVersion`, `kSplatPageBytesPerSplat` is
  `splatPageBytesPerSplat`, `kSplatReach` is `splatReach`, `kSplatShC0` is
  `splatShC0`, `kSplatSortStages` is `splatSortStages`,
  `kSplatVerticesPerSplat` is `splatVerticesPerSplat`, `kSpzLatestVersion`
  is `spzLatestVersion`, `kUniversalBlockKey` is `universalBlockKey`,
  `kUniversalBlockRgb` is `universalBlockRgb`, `kUniversalBlockRgba` is
  `universalBlockRgba`. The values are the same; `dart fix` carries the
  renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `EffectiveAntiAliasing.none` is `isNone`; `FrameGraphNode.supported` is
  `isSupported`; `GltfWriter.usedGeometryQuantization` is
  `didQuantizeGeometry`; `GltfWriter.usedVertexCacheReordering` is
  `didReorderVertexCache`; `InstanceHandle.live` is `isLive`;
  `MaterialFileState.translucent` is `isTranslucent`; `MaterialProgram.lit`
  is `isLit`; `SceneNode.ownBoundsAreCullable` is `hasCullableOwnBounds`;
  `MeshNode.worldIsMirrored` is `isWorldMirrored`; `ParameterWrite.written`
  is `wasWritten`; `SceneNode.subtreeAlwaysDrawn` is `isSubtreeAlwaysDrawn`;
  `SceneNode.visible` is `isVisible`; `SceneNode.visibleInHierarchy` is
  `isVisibleInHierarchy`; `SettingsSlot.serializable` is `isSerializable`;
  `SplatContributor.drewGpuOrder` is `didDrawGpuOrder`;
  `SplatLens.orthographic` is `isOrthographic`. `dart fix` carries the
  renames.
- **Breaking: units in names (docs/CONTRACTS.md).** A field of view is
  `fovY`, in radians: `PerspectiveProjection.fovYRadians`,
  `OffAxisProjection.symmetric(fovYRadians:)` and
  `OrbitController.frameBounds(fovYRadians:)` take `fovY`, and
  `OrbitController.framingFov` is `framingFovY`.
  `SkySettings.sunAngularRadiusDegrees` and `sunSoftnessDegrees` are
  `sunAngularRadius` and `sunSoftness`, in radians: multiply a number in
  degrees by π/180.
- **Breaking: one verb per job.** `Renderer.takeMemoryReport` is
  `memoryReport`. `dart fix` carries it.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `bulbAtOneMetre` is `bulbAtOneMeter`, `centre` is `center`,
  `centres` is `centers`, `colour` is `color`, `colourGrade` is
  `colorGrade`, `colours` is `colors`, `colourSpace` is `colorSpace`,
  `drawsColour` is `drawsColor`, `hdrColour` is `hdrColor`,
  `metresPerSecond` is `metersPerSecond`, `normalise` is `normalize`,
  `quantise` is `quantize`, `sceneColour` is `sceneColor`, `setColour` is
  `setColor`, `SkyColour` is `SkyColor`, `specialiseMaterial` is
  `specializeMaterial`, `splatColour` is `splatColor`, `SplatColourSpace`
  is `SplatColorSpace`, `sunColour` is `sunColor`, `worldBoundsCentre` is
  `worldBoundsCenter`. Only the Dart names changed: a file keeps the keys
  it was written with, and `dart fix` carries the renames.
- **Breaking: a view is an object.** `RenderView` keeps what a frame
  remembers for the next one — the temporal resolve's history, the
  reprojection's last view-projection, the noisy effects' histories — per
  view, not per renderer and not per camera, so two views of one camera
  (a stereo pair, an editor's viewports) no longer blend each other's past.
  A view made afresh every frame for the same camera carries the last one's
  history on. Its growing settings are `RenderViewSettings` (a visibility
  hook, a label, its own `RenderSettings`); `dispose` gives back what each
  renderer kept for it. `RenderTexture` folded in: `RenderView.texture`
  makes a view that draws into a texture of its own, `Scene.addTextureView`
  draws it. `FrameHistory.viewProjection` takes the view.
- **Breaking: one way into the frame.** A pass is a `RenderNode` added with
  `renderer.renderSteps.addNode` — at its own `defaultAnchor`, at any engine
  anchor, or at an anchor a plugin added with `addAnchor`
  (`RenderAnchor.after`). Draws inside the engine's passes are a
  `PassContributor` added with `renderSteps.addContributor`. `Renderer`'s
  `addNode`, `nodes`, `addContributor` and `contributors`, `FramePhase` and
  `RenderNodeRegistry` went, and `FullscreenEffect` is one more node. Every
  node and contributor is handed a `FrameContext`: the view, its projection
  and inverse, the jitter, the time, the frame index and the scene's origin.
  `NodeFrame` is `RenderFrame`; a frame's resources carry buffers as well as
  textures (`FrameResources.provideBuffer`).
- **Breaking: `Material` is `RenderMaterial`, `Ray` is `LocalRay`, `Pose`
  is `AnimationPose`.** None of them collides with Flutter, vector_math or
  another package of ours any more, and the `hide` clauses go. `dart fix`
  renames all three.
- **Positions in the world, in doubles.** `SceneNode.worldPosition` and
  `setWorldPosition` speak `WorldPosition`; a node's own transform stays
  float32, relative to `Scene.origin`, which `shiftOrigin` and
  `rebaseAround` move while keeping everything where it is in the world,
  telling `onOriginShift` handlers (`OriginShifted`). `WorldRay` is a ray
  with a double-precision origin, and `Raycaster.setFromWorld`, `worldRayIn`
  and `HitResult.position` cross over.
- **Breaking: light is photometric.** `LightNode.intensity` is lux for a
  directional light and candela for the others; `LightNode.lumens` rates a
  lamp off its box; `PhysicalSky.sunIlluminance` and
  `Atmosphere.sunIntensity` are lux. The renderer divides by about
  5 790.6 (the physical camera's lux per pre-1.0 unit,
  `LightNode.defaultIntensity`) on the way to the shaders, and every default
  is its
  pre-1.0 value in the new unit, so a picture does not change; a pre-1.0
  literal is multiplied by it. `Photometric.fromLux`, `fromCandela`,
  `toLux`, `toCandela` and `referenceIlluminance` went with the old unit.
- **Breaking: colour is `LinearColor`.** `LightNode.color`,
  `Scene.ambientColor` and `Atmosphere`'s colours are `LinearColor`s, and
  `Atmosphere` is `const`.
- **Breaking: sets that grow are open.** `LightType`, `OutputTransform`,
  `TransparencyMode` and `OcclusionMode` are classes with constants: a
  `switch` over one needs a `_ =>` case. Each has `values`, `name` (its wire
  name), `index` and `byName`.
- **Breaking: internals are not API.** `RenderList`, `DrawItem`,
  `FramePassState`, `ContributorRegistry`, `LightBuffer`, `ShaderLightType`,
  the renderer's 38 stage fields and its `debug*` hooks, `Scene`'s
  `register*` calls, `SceneNode.changeEpoch`, `noteChange` and
  `ancestorWalks`, and `parity_scene.dart` are not exported. `LightNode`
  carries the light limits (`maxLights`, `maxExtraLights`, `reaches`) and
  `Scene.overflowingLights` the overflow.
- **Breaking: no global settings.** `maxDecodedTextureDimension` went: pass
  `maxDimension` to `uploadEncodedImage`. `RendererSteps.lightingModels`
  lists the lighting models this renderer draws.
- **Things that hold GPU memory are disposed.** `DeviceMesh.dispose` gives
  its buffers back; `RenderView.dispose` its texture and histories.
  `MaterialDecoder` (in `flutter3d`) and `DeviceClassMemory` are `abstract
  base class`es.

- **Breaking: every reader in this package throws its own format exception.**
  The glTF/GLB reader, `.fmat`, `.cube` LUTs, meshopt buffers, the FBX
  decoder, material bundles and animation graphs threw `dart:core`'s bare
  `FormatException`, which a caller could not tell from a `jsonDecode` in its
  own code. They throw `GltfFormatException`, `FmatFormatException`,
  `CubeLutFormatException`, `MeshoptFormatException`, `FbxFormatException`,
  `MaterialBundleException` and `AnimationGraphFormatException`, each a leaf of
  `Flutter3dFormatException`. An `on FormatException` around one of these
  readers no longer catches; catch the leaf, or the family
  (`core-format-exceptions`).
- **Breaking: the pure image decoders throw instead of answering null.**
  `decodePng`, `decodeJpeg` and `decodeImagePure` return a non-null image and
  throw an `ImageFormatException` that says what was wrong (not the format, a
  feature the decoder does not read, a truncated file). A null used to mean
  all of those and "nothing there" too. `isPng` asks the first question
  without decoding (`core-decodePng`, `core-decodeJpeg`,
  `core-decodeImagePure`). `AnimationPointer.parse` and `DeviceClass.parse`
  keep their null, documented as "absent": they are lookups, not reads.
- **Breaking: a frame capture is written in the format envelope and refuses
  what it cannot read.** `FrameCapture.toJson` writes `{"format":
  "f3d.frameCapture", "version": 2, "requires": [], "generator": …}`, and a
  version-1 file (`"format": "flutter3d.frameCapture"`) still reads.
  `FrameCapture.fromJson` and `FrameCapture.parse` return a capture or throw a
  `FrameCaptureFormatException` with the reason, a newer version included,
  where they answered null. `FrameCapture` is a `FormatDocument`: keys it
  does not read come back on the way out, `notes` reads back, and its
  constructor is no longer `const` (`core-FrameCapture-parse`).
- **The formats a file names by word say it through explicit tables.** A
  capture's texture format goes through `captureTextureFormats`, a
  `.f3dmat` `depthCompare` through `materialDepthCompareWire`, and the
  `.fmat` and glTF writers and the animation graph JSON spell their words out
  rather than writing a Dart value's `name`. A rename of a value in a later
  release cannot change what a file says.
- **`.f3d` version 2: room to grow.** Each directory entry gains a flags word,
  whose bit 0 (`F3dSectionFlags.mustUnderstand`) makes a reader that does not
  know the section refuse the file; a table's stride is its section's
  `length ~/ count`, so a later writer may lengthen a record at its tail;
  kinds from `f3dVendorKindStart` (`0x80000000`) up are a tool's own, written
  with `F3dWriter(extraSections:)` and read back with `F3dDocument.section`;
  and `f3dWideMagic` reserves a u64-offset variant for files past 4 GiB. The
  writer still writes version 1 when no extra section asks for more, so a
  converted asset keeps its bytes, and every version-1 file reads as before.
- **A `.f3d` carries a whole asset.** Seven optional sections join the
  format, none must-understand and with no version bump: lights and cameras
  with the nodes that carry them (`ModelDocument.lights`, `cameras`,
  `ModelNode.lightIndex`/`cameraIndex`, intensities in lux and candela), each
  material's lighting model (`SurfaceMaterial.lightingModel`, so a material
  drawn by a program names it), material language programs by name
  (`F3dDocument.programs`), level and prefab documents in the format
  envelope (`F3dDocument.prefabs`) and files carried whole
  (`F3dDocument.files`). `F3dWriter` takes `programs:`, `prefabs:` and
  `files:`, and no longer warns that lights, cameras and lighting models were
  dropped. An older reader skips the sections and opens a poorer asset, never
  a different one.
- **The formats register.** `f3dFormat`, `fmatFormat`, `f3dmatFormat`,
  `f3dsplatFormat` and `FrameCapture.format` describe each format to a
  `FormatRegistry` (id, suffixes, magic, version, fixtures), and `coreFormats`
  lists them.
- **Breaking: the sky's colours are `LinearColor`s.** `SkySettings.zenith`,
  `horizon`, `nadir`, `sunColor` and `tint`, their `resolved*` getters and
  `copyWith` take and give `LinearColor` instead of `Vector3`, the colour
  type every other setting uses. The numbers mean what they meant (linear,
  scene-referred), so `Vector3(0.1, 0.2, 0.5)` becomes
  `LinearColor(0.1, 0.2, 0.5)`, or `vector.toLinearColor()`.
  `directionToSun` stays a `Vector3`, and `sample` still answers the
  radiance as one.
- **Breaking: the clear color is a `LinearColor`.** `RenderView.clearColor`
  is linear light like every other color the engine takes, in the
  constructor, in `RenderView.texture` and as the field, where it was an
  sRGB-encoded `Vector4` changed in place; so is `capturePhoto`'s
  `clearColor`. `clearColor: Vector4(r, g, b, a)` is
  `clearColor: LinearColor.fromSrgb(r, g, b, a)` and draws the same
  picture, and `view.clearColor.setValues(...)` is an assignment.
  `RenderView.defaultClearColor` is the slate a view clears to.
  `Atmosphere.applyTo` takes the `RenderView` itself (`view:`) and puts its
  sky on it as it is, where it wrote the linear numbers into the sRGB slot;
  a clear color set from an atmosphere is lighter than in 0.8, and the
  color the sky was meant to be.
- **A `.fmat` is written in the envelope.** `writeFmat` starts with
  `{"format": "f3d.fmat", "version": 1, …}` and keeps `"fmat": 1` after it,
  because a material travels inside a `.f3d` bundle that a 0.8 reader still
  opens and that reader wants the key. The envelope is additive, so the
  version stays 1; `readFmat` reads both shapes, refuses a newer version or
  another format's document through `fmatFormat`, and `isFmat` recognises a
  head that names `f3d.fmat`.
- **Breaking:** `MaterialSyntaxError` is `MaterialSyntaxException`, with the
  same constructor and members, extending `Flutter3dFormatException`. `*Error`
  is for programmer mistakes; a material file with a typo is something a
  correct program reads. `dart fix` renames it (`core-MaterialSyntaxError`).
- **Breaking:** `DracoException`, `F3dFormatException`, `HdrFormatException`,
  `Ktx2FormatException`, `SplatOctreeException`, `SplatPlyException`,
  `SplatSpzException` extend `Flutter3dFormatException` instead of
  implementing `Exception` directly. The names and members are unchanged and
  every `on` clause that caught them still does; every exception the engine
  throws now hangs from `Flutter3dException` in `flutter3d_plugin_api`, in one
  of four families: format, capability, plugin and resource. A caller who
  reports anything the engine refused catches the root; one who acts on a kind
  catches its family. The migration table marks them as nothing to do.
- **The material language is whole: version 2.** `materialLanguageVersion`
  is 2, and a file says `f3dmat 2` to use what it adds. Version 1 files read
  as they always did. The new blocks are `state` (blend, cutoff, depth write,
  test and compare, alpha to coverage, double-sidedness, `depthLayer`,
  `effectsDepth`, and the `environment` and `directional` switches),
  `vertex` (with `out position`, `out world` and `out normal`), `ambient` and
  `composite`. A translucent surface can read `sceneDepth`, `viewDepth` and
  `scenePosition`, and there are two new kinds of source, `fullscreen` and
  `compute`. The vertex block's stages, `emitMaterialVertex`, also draw the
  depth pre-draw and the shadows (`LightingModel.vertexStageInDepthPasses`),
  so moved geometry casts the shadow it draws. The evaluator gained
  `composeMaterialLit`, `evaluateMaterialVertex` and the two hook
  evaluators, and `BundledMaterials.material(name)` makes a `Material` with
  the file's state on it. A fixture is in `test/fixtures/v2/`.
- **`Material.depthLayer`, `Material.blendMode` and `Material.effectsDepth`.**
  Of two coplanar surfaces, the higher layer wins. That is done with a small
  depth bias where the device has one, turned round under reversed-Z, and with
  a stable order and `lessEqual` where it has none. `MaterialBlendMode` adds
  `additive` and `premultiplied` beside `alpha`. A translucent surface with
  `effectsDepth` writes its normal and depth into the surface buffer the
  effects read, where blends are independent. `LightingModel.usesSceneDepth`
  sends a surface that reads the scene behind it into the pass soft
  particles are drawn in. `FullscreenEffect.readsSurface` binds the surface
  buffer to a full-screen stage.
- **Breaking:** `MaterialStatement` has a new case, `MaterialOutput`, so an
  exhaustive `switch` over it needs one more arm (see the migration entry
  `core-MaterialOutput`).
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

- **Breaking: `Renderer.releaseTransientTargets` returns the bytes it freed.**
  It used to return nothing; a call that ignores the answer is unchanged.
  `Renderer.memoryReport` lists what the renderer holds on the device by
  category (`MemoryReport`, `MemoryEntry`, `MemoryCategory`): textures,
  buffers, render targets with the transient pool, meshes, and shaders with
  their pipelines, each object once.

- **Nine more debug views, a registry of them, and a view per subtree.**
  `DebugView` gains the geometry views `tangent`, `uvChecker`,
  `faceOrientation` and `vertexColor`, the identity views `objectIdentity`
  and `materialIdentity`, and the checks `albedoRange`, `metalBinary` and
  `missingTangents`; each has a `kind` and a `description`, and
  `DebugView.byName` finds one from what a tool wrote down.
  `SceneNode.debugView` gives a branch its own view, or keeps it lit with
  `DebugView.off`.

- **The debug wipe compares two channels, and overlays follow it.**
  `DebugViewSettings.left` is the channel left of the split (the light by
  default), and `overlays` (`DebugWipeSide`) keeps the debug lines and every
  `PassContributor.isOverlay` contributor, the editor's wireframe among them,
  on one side.

- **A frame capture goes to JSON and comes back.** `FrameCapture.toJson`
  writes every pass, every draw with its uniforms decoded
  (`DrawRecord.decodedUniforms`) and a PNG thumbnail of every image
  (`CaptureThumbnail`), the whole images and float targets on request;
  `FrameCapture.fromJson`, `FrameCapture.parse` and `DrawRecord.fromJson`
  read it back.

- **Breaking: `RenderSettings.clusteredLights` is on by default** (`A6.28`).
  A fragment is lit by the lights of its own cell of the view rather than
  by the thirty-two ranked against its whole draw, so a lamp by a long
  floor stops flickering in and out as the ranking changes. A scene inside
  the eight light slots never reaches the cells and draws the same frame;
  a scene with more draws a different one. `clusteredLights: false` is the
  old per-draw ranking. No golden in the suite moves: the two scenes with
  more than eight lights, `many-lights` and `fog-torches`, already asked
  for the cells.

- **Breaking: the physical camera is the default exposure model**
  (`B6.22`). `PhysicalCamera` states the exposure as an aperture, a shutter
  and an ISO, with `ev100`, and `RenderSettings.camera` and
  `RenderSettings.physicalCamera` (on) put it into the frame:
  `cameraExposure` is `exposure × camera.exposureScale`. The default camera
  — f/4, 1/60 s, ISO 100, EV100 ≈ 9.907 — is the reference, so its scale is
  exactly one and no picture changes until a camera is set; one stop slower
  is twice the light. The numbers: one unit of scene luminance is 1843.2
  cd/m² (`PhysicalCamera.nitsPerUnit`, the default exposure of 1.6 at the
  reference camera under the saturation model, `1.2 × 2^EV100`), one unit
  of illuminance is π times that, about 5790.6 lux (`luxPerUnit`), and the
  physical sky's sun of twenty units is about 116 000 lux.
  `PhysicalSky.illuminance` and `illuminanceLux` say what falls on the
  ground, and `PhysicalCamera.forSky`, `metered` and `atEv100` set a camera
  from it as an incident meter would (`EV100 = log2(E / 2.5)`). Auto
  exposure still decides the exposure while it is on; `FrameResult.ev100`
  reads what any frame used. `physicalCamera: false` is the multiplier
  alone, whatever the camera says.

- **Frame pacing** (`A1.4`–`A1.7`). `Renderer.pacing`, a `FramePacing`,
  sets the frames in flight — three by default, as before, one to three —
  and, when the GPU is behind by all of them, `render` hands back the
  previous frame with `FrameResult.held` instead of queueing another, so
  the UI thread answers input; `Renderer.heldFrames` counts these, and
  `holdWhenBehind: false` draws regardless. A pipeline build of
  `stallThreshold` (8 ms) or more is a `PipelineStall` naming the
  material's shader and the `PipelineGeometry`, on
  `FrameResult.pipelineStalls`, `Renderer.pipelineStalls`, the new
  `RenderListener.stalled` and the bus as `FramePipelineStall`
  (`render.pipelineStall`); `RenderListener.held` and `FrameHeld`
  (`render.held`) report held frames. `Renderer.warmUpInSlices` does what
  `warmUp` does a step at a time, yielding to the event loop after each
  slice of `slice` (8 ms) and reporting progress, so a loading screen
  still answers.

- **An addon owns its settings: typed slots in `RenderSettings`.** A
  `SettingsSlot<T>` is a stable id, the defaults and an optional JSON codec;
  `settings.extension(slot)` reads it and `settings.withExtension(slot, v)`
  writes it, and a third-party addon adds its own settings type this way
  without anything in the kernel changing. The values live in the new
  `RenderSettings.extensions`, a `SettingsExtensions` that `copyWith` keeps,
  that compares by value, and that writes and reads JSON by id, keeping an
  id this build has no slot for as it was read. The built-in settings are
  slots too (`SettingsSlot.bloom`, `SettingsSlot.fog` and fifteen more),
  read and written through their fields: `BloomSettings`, `FogSettings` and
  the rest stay defined here, because the kernel's passes read them as
  fields and a field typed by an addon's class would make the kernel depend
  on its addon. `RenderStepAddon` takes the `settings` its steps read, and
  `RendererSteps.addSettings`, `settings` and `settingsNamed` list them on
  the renderer while the addon is on. Nothing breaks: every field and every
  import is where it was.

- **Lighting models are an open registry.** `LightingModels` answers a
  material's shader name with the built-in models and every model a plugin
  registered (`register`, `named`, `all`, `registered`), counted, so two
  engines installing one addon share the entry. `LightingModelAddon` is the
  plugin that registers models and hands the renderer their stages
  (`RendererSteps.addLightingModel`, `RendererSteps.addMaterials`,
  `RendererSteps.device`), a bundle compiled from a `.f3dmat` with `light`
  and composite hooks or one prebuilt per backend. `.fmat` reads a
  registered model's name and writes it back by name. The built-in ids are
  unchanged, and `LightingModel.toon` stays in `LightingModel.builtIn` as a
  stable alias of `flutter3d_addon_style`'s `toonLighting`: its stages are
  still in every engine bundle, so a document naming `Toon` draws with or
  without the addon.

- **The view's depth runs the other way round, and its near plane is
  fitted to what is drawn — `A2.8`, `A2.9`.** Where the device stores a
  float in `[0, 1]` (`DeviceFeature.reversedDepth`: Metal through
  Impeller, WebGPU, WebGL2 with `EXT_clip_control`, the software
  rasteriser), the scene, the transparent layers and the glass are drawn
  near at one and far at nought, cleared to nought and tested `greater`,
  which keeps depth precise from the lens to the horizon. Every pass that
  draws into that depth is opened through one encoder that turns the tests
  it is given, so a material's `depthCompare`, the x-ray's `greater` and a
  contributor written for the ordinary convention all mean what they meant.
  Each frame the near plane is also moved out to just in front of the
  nearest box the view draws; a contributor that cannot say where it draws
  keeps the camera's plane for the view, and `PassContributor.boundsFor` is
  where it can say. `ContributorFrame.reversedDepth` tells a stage that
  writes a depth of its own which way round it is. Projections, picking,
  `CameraNode.viewProjection` and the post passes keep the camera's own
  planes, and effects read depth from the surface buffer in metres, which
  neither convention touches. `RenderSettings.reversedDepth`, on by default,
  is the switch back to the old picture. The sky now takes its depth from
  its vertices, nought reversed and tested `lessEqual`. Every golden set
  moves by depth precision; see `0.9-release.md`.

- **A perspective camera may have no far plane — `A2.10`.**
  `PerspectiveProjection.infinite`, or `far: double.infinity`, builds the
  limit of the matrix as the far plane recedes; `OffAxisProjection` takes
  one too. Nothing in front of the near plane is cut away however far it
  is. `withDepthPlanes` rebuilds a perspective matrix's depth row for any
  pair of planes, reversed or not, and `toReversedDepth` turns any matrix
  round. Where the renderer needs a number for the far plane — the light
  clusters' last slice, the depth pyramid's scale, a ray unprojected
  through a pixel, a mirror's oblique plane — it stands 65504 m in, the
  largest depth the surface buffer's half float holds.

- **A box a hand tall keeps its shadow in a near cascade.** The sun's
  shadow map now keeps its depth the other way round too, and in 32-bit
  floats where the device renders, filters and blends them. A half float's
  steps were coarsest where the ground lies, at the far end of a cascade,
  so every surface needed a bias of one stored step of a cascade hundreds of
  metres deep along the light: 0.18 m in the near cascades, which a low box
  cast nothing past. Turned round, that floor is taken at each fragment's
  own depth, where the steps are finest, and 32-bit floats have none. The
  lit models, the fog, the light shafts and the moments filter read the
  storage mode from a lane each; `test/depth_precision_test.dart` holds a
  10 cm box to its shadow. Off with `RenderSettings.reversedDepth`.

- **Opaque draws go through a stage with no `discard` — `A1.2`.** A stage
  that may discard a fragment turns off early depth and a tiler's
  hidden-surface removal for its whole draw, whatever its uniforms let it
  reach. The six lit models now come with an opaque variant, used for
  every opaque draw; a masked or hashed one is cut by a depth pre-draw
  first and then shaded through the variant, tested `equal`.
  `FramePassState.boundOpaque` tracks which variant is bound.

- **Levels of detail cross-fade instead of popping — `A1.3`.**
  `LodGroup.crossFade`, a tenth of each threshold by default, is a band
  past a coarser level's threshold where both levels are drawn: an opaque
  pair splits the pixels through one pattern in the pre-draw, and a
  transparent pair splits the opacity, by `MeshNode.lodFade`. The band
  follows the measure, not the clock, so a still camera shows a still
  picture and a replay draws the same frame. `crossFade: 0` is the hard
  switch; `activeLevel` keeps its hysteresis either way.

- **The renderer speaks on the bus.** `RenderListener.toBus` makes the
  listener that publishes each frame's news onto an event bus as
  `FramePassSkipped`, `FrameOverTime` and `FrameDrawn`, in the order
  `notify` calls them. `Renderer.listener` stays the field it is set on,
  and a listener written with callbacks works as before.

- **Decoders and asset sources register through the plugin host.**
  `ModelDecoders` fills the plugin API's `DecoderRegistry` slot: a plugin
  adds a `ModelDecoder` and a source for a path scheme (`pak:`), both
  withdrawn when it is switched off and ordered by install order, the
  application's first. The request still carries its decoders to the
  isolate that decodes: `withDecoders` puts a request's own first and the
  registered after them, so a per-request list reads what it read.
  `AssetSources` is the table behind it: a path with a known scheme goes to
  that scheme's source, any other path to the fallback the caller names.
  `AssetSource` was already open; this opens how a path becomes one.

- **Every format reads its past.** `.f3d` and `.f3dsplat` read every version
  up to the one this build writes, instead of only that one, and refuse a
  newer file with a sentence telling you to update flutter3d. Each format has
  a fixture minted at version 1 under `test/fixtures/v1/` that its tests read,
  and a structure rule counts those fixtures against the version constants.

- **`.f3dmat` has a version.** A material may open with the line `f3dmat 1`.
  Without it, a file is version 1, which covers every material written
  before. `materialLanguageVersion` is the newest version this build reads.
  A newer file is a `MaterialSyntaxError` on line 1 naming the version to
  update to. `MaterialProgram.languageVersion` says which version a source
  was written in, and a variant keeps it.

- **Breaking: `AnimationTarget`, `MorphSink`, `FrameTextureSource`,
  `ContributorLights`, `RenderServices`, `OcclusionTest`,
  `AnimationPointerSink` and `MeshGeometry` can no longer be implemented
  outside their own library: each is an `abstract base mixin class` now, so a
  game or a test mixes it in (`with`) and its class is `final` or `base`. A
  member added to one in a 1.x release arrives with a body, which an
  `implements` could not have taken without breaking somebody.
  `DrawableGeometry` is an `abstract base class` with `MeshGeometry` mixed in,
  and is extended. `ModelDecoder`, `ModelWriter`, `CheckedModelWriter` and
  `DeviceClassMemory` stay implementable, and say so.

- **Breaking: the graphics vocabulary is not re-exported.** 0.8 handed on
  the whole of `flutter3d_hardware`; a caller that spells its types depends
  on it, or on `flutter3d`, which names what an application spells.

- **Any set of rendering steps can be switched off at once.**
  `RenderSettings.without(Set<RenderStep>)` takes out any combination of
  thirty steps: the shadows, caustics, reflection probes, irradiance
  updates, render textures, planar and screen-space reflections, decals,
  distance fog, hi-Z occlusion, ambient occlusion, contact shadows,
  volumetric fog, light shafts, depth of field, motion blur, temporal
  anti-aliasing, auto and local exposure, bloom, lens flare, the tone
  curve, the grade, the lens's distortion, vignette and grain, the spatial
  upscale, edge smoothing, sharpening, high contrast and viewport shading.
  `only(...)` keeps a set and switches off the rest. Each step is switched
  off through the setting that already gated it, so the frame is the one a
  caller would get by hand. Three steps had no switch and now have one:
  `reflectionProbes`, `renderTextures` and `irradianceUpdates`. With any of
  these off, the capture keeps its last picture. A step that another step
  needs takes that step with it: bloom takes the lens flare, and the
  shadows take the caustics. `FrameResult.skipped` names every step that
  was switched off with the new `PassSkip.switchedOff`, including the steps
  that have no pass of their own. Every pair of steps, and a seeded sample
  of larger sets, is drawn on the software device and checked against a
  model of which pass each setting gates
  (`flutter3d_cpu/test/render_steps_test.dart`).

- **Every engine pass has an anchor before it and after it, and a plugin's
  pass goes there.** `Renderer.renderSteps` is a `RendererSteps`, the
  plugin API's `RenderStepRegistry` filled in, and
  `addNode(node, at: RenderAnchor.beforeTonemap)` puts a pass after the
  shadows, before the transparent half, before tone mapping, or at any of
  fifty places in the frame. Nodes at one anchor take `after`/`before`
  constraints and otherwise run in registration order, the application's
  first and then each plugin's in install order. The plugin host reaches
  it through `EngineLoop(registries: [renderer.renderSteps])`, and a
  plugin asks for `host.registry<RendererSteps>()`. Everything it adds is
  withdrawn when it is switched off. `FramePhase.overlay` and `present` are
  two of the anchors now (`FramePhase.anchor`), and a node registered in
  either runs exactly where it ran before.

- **`RenderStep` is open.** `const RenderStep('soft glow', needs: {...})`
  defines a step, and `RendererSteps.addStep` makes it one of the
  renderer's. It works like the thirty built in: `without` and `only`
  switch it (pass `renderer.renderSteps.added` as `also`), a step it needs
  takes it down, and `FrameResult.skipped` reports it and its passes as
  switched off. With no setting of its own, a step is switched by being in
  `RenderSettings.stepsOff`; a step that has one gives `switchOff` and
  `isOn`. The built-in steps keep their names.

- **The engine's own passes are scheduled through the same anchors.** Each
  group of passes stands between its two anchors and goes through the
  schedule a plugin's node goes through. The registration order is
  unchanged pass for pass: 244 frames (the default settings and every step
  on, each step switched off alone and kept alone, with and without
  application nodes in both phases) are held to the order recorded before
  the change (`flutter3d_cpu/test/render_anchors_test.dart`).

- **An addon can be the switch of a step the kernel draws.**
  `RendererSteps.provide(step)` takes a step as a plugin's own. While the
  plugin is on, nothing changes. When it is switched off, the step is
  withdrawn: every frame of that renderer is drawn without it, and
  `FrameResult.skipped` says it was switched off. `RenderStepAddon` is a
  plugin that provides a list of steps, and the six post-processing
  families in `packages/addons/` are built on it. A step nobody provides is
  drawn as its settings say, so a renderer with no addon installed draws
  the frame it always drew.

- **A history pass with nothing to blend no longer runs.** If its effect
  was off, the occlusion's or the contact shadow's history pass, which
  reads and rewrites the same resource, had its read bound to its own
  write. It counted as fed and blended the history of an effect nobody
  drew. The read now stays unproduced, so the pass starves as its
  documentation always said it would. The picture does not change,
  because the composite and the volumetric fog apply neither term while
  its effect is off. The frame does one full-screen pass less.

- **`Renderer.listener` reports each frame after it is drawn.** A
  `RenderListener` gets `drawn` with every `FrameResult`, `skipped` with
  each entry of `FrameResult.skipped`, and `overTime` when the frame's CPU
  time exceeds `frameBudget`. It is for drawing only: it runs after the
  frame and must not change the simulation, so replays hold.
  `FrameResult.skipped` now also lists the requests a frame declined
  (wireframe, alpha to coverage, multisampling and point shadow rows)
  under `FrameResult.declinedNames` with the new `PassSkip.declined`.

- **A metre-high caster keeps its shadow in the last cascade.** The depth
  bias was `ShadowSettings.bias` of each cascade's depth range, and the last
  cascade's range is the whole level: in a valley 880 m square that was
  2.24 m along the light, so a boat or a car a metre off the ground lost its
  shadow past the second split, about twenty-three metres out, until the
  near cascades reached it. No cascade's bias now exceeds the nearest
  cascade's in metres; the floor of one stored half-float step still holds.
  And a cascade's depth is fitted to the casters' extent along the light
  rather than to the sphere round them, which takes that floor in the
  valley from 0.73 m to 0.42 m, and the near cascades' from 0.31 m to
  0.18 m; the tiles keep the sphere's width. Of the true shadow of a box
  1.2 m tall, 31 m from the camera, the frame drew 58 of 211 pixels before
  and 175 after, with no lit floor darkened beyond the edge's own texels
  (`flutter3d/test/far_cascade_shadow_test.dart`). One cascade keeps the
  bias in metres it had. Shadow goldens move by the bias.

- **A sorted splat cloud is ordered on the GPU where the device computes —
  `H11`.** `SplatGpuSort` takes the keys `SplatSorter.quantise` makes and
  orders them in two stable eight-bit radix passes on WebGPU compute, and
  its last pass writes the draw's index buffer, so the order never comes
  back to the CPU and the quads are built in the cloud's own order.
  `SplatContributor` uses it when the device has compute and the
  `SplatSort` stages and the cloud has at most `splatGpuSortLimit`
  splats; `gpuSort = false` turns it off, and every other device keeps the
  CPU sort, which is the reference: the GPU's order is the CPU's to the
  splat, ties in index order, and the picture is the same to the byte.
  `SplatQuads.build` takes `keysOnly`, and `SplatSorter.sort` is
  `quantise` followed by the counting sort.

- **A sky nobody coloured is the physical one, and fog lies on the
  ground unless told otherwise.** `SkySettings.resolvedPhysical` is what the
  sky pass, the ambient, `sample` and `EnvironmentMap.fromSky` now read:
  `physical` if set, `const PhysicalSky()` when none of `zenith`, `horizon`,
  `nadir` and `sunColor` is given, and the gradient when any of them is, so
  a level that chose its colours keeps them. A cube map still wins, and
  `enabled` is still false by default, so a scene with no sky keeps its
  clear colour. `FogSettings.heightFalloff` defaults to
  `FogSettings.defaultHeightFalloff`, 0.05 per metre, which halves the fog
  every fourteen metres: within a tenth of `density` at eye height, six
  tenths of it on a roof ten metres up. `heightFalloff: 0.0` is still the
  flat fog to the bit, and `Atmosphere` still passes its own falloff, nought
  unless given. The cost moved with the default: the physical sky marches
  sixteen samples along each view ray and eight towards the sun from each,
  per pixel of sky, with no precomputed table yet, where the gradient was
  three mixes.

- **A high-contrast look with outlines — `RenderSettings.highContrast`.**
  `HighContrastSettings` flattens the texture inside each surface, drains the
  frame toward grey and pushes its tone apart, draws every edge the geometry
  has, and rings each node with a `MeshNode.outlineColor` in that colour.
  The flattening is a cross bilateral filter guided by the surface buffer
  rather than the picture, so it removes the detail within a surface and
  keeps the edges between surfaces; the outline thresholds how far depth
  *bends*, so a floor seen at a slant is not drawn as one solid line. Off by
  default, an exact no-op off, and a node without a colour costs nothing:
  the `outline mask` pass runs only while the look is on and some node is
  marked, and a mark behind something the scene drew is dropped against the
  surface buffer, so nothing is ringed through a wall.

- **`DrawRecord.node` is the node that was drawn**, not only its name, so
  a pick can be matched to the frame's draws.

- **A lint for cues told apart by hue alone.** `ColorVision.confusions`
  takes a palette by name and answers the pairs normal eyes tell apart
  and a protan, deutan or tritan does not, with who and how near, in CIE
  1976 ΔE (`ColorVision.difference`); a pair nobody tells apart is not
  its business. The fix for a pair it answers is a second cue, not a
  third colour.

- **Colour vision, as a colour table.** `ColorVision.simulate` shows the
  picture as someone missing a cone sees it — protan, deutan or tritan,
  Machado, Oliveira and Fernandes's matrices, blended by severity — and
  `ColorVision.correct` moves what they run together to where they can
  tell it apart, Fidaner's shift of the error. Both are a matrix in linear
  light; `toStrip` bakes one into the strip `LookSettings.lut` reads after
  the tone map, with a game's own `CubeLut` grade applied first when it
  has one, and `upload` puts it on a device. No shader of its own: the
  table pass every backend has draws it, and the software renderer's frame
  through it is the frame `ColorVision` predicts to within the table's
  interpolation. At no severity the table is the neutral one, byte for
  byte.

- **Root motion through the root's parent, and snapshots that pose again.**
  `rootDelta` and holding the root over rest are in the pose's space,
  through the root's parent at rest: a Z-up armature in centimetres walks
  and bobs as it should. A graph's snapshot keeps each goal's inputs (what
  it reaches, looks at, stands on) and the parameters by name, so
  `restore` makes the pose as it was. `Pose.setFrom`;
  `AnimationGoal.save`/`restore`; `AnimationParameters.loadByName`.

- **Goals ask for the joints they need, not the whole pose.**
  `Pose.worldMatrixOf` composes one joint's world matrix down its own
  chain. `TwoBoneIk`, the look, the foot plant and the dungeon's foot rays
  use it: a step's goals on the hero's rig take a quarter of the time the
  full walks did. A look turns by `Portable.atan2`, since goals run in a
  game's step now.
- **`AnimationGoal.fadingTo`** says where a goal's weight is going, so a
  caller decides whether to fade again from the goal, which a snapshot
  keeps, rather than from a flag of its own.
- **Feet put on the ground under them.** `FootPlantGoal` takes a
  `FootLeg` per leg: hip, knee and ankle bent by `TwoBoneIk` towards a
  pole joint or direction. Each has a `ground` height the game writes from
  a ray down. A foot on a step is lifted onto it. A foot below the clip's
  floor lowers the hips by as much, so the other knee bends rather than
  one leg hanging. A rig whose foot is a bone of its own on the root, as
  the Quaternius characters export their IK targets, names it as `foot`,
  and it moves with its ankle. On flat ground nothing moves.

- **`.f3d` keeps `extras`.** A new section, 28, holds every `extras`
  block a document carries: the document's own, and those of nodes,
  materials, skins and clips. Each is JSON tagged with its owner's kind
  and index. A clip's markers now survive conversion, which they did not
  before; the writer warned that extras were dropped and dropped them. A
  document with none writes the bytes it did. A reader that predates the
  section skips it, as unknown sections are skipped.
- **Animation graphs as JSON, kept in a model file.**
  `AnimationGraphJson.encode`/`decode` turn an `AnimationStateMachine`
  into plain JSON and back. Every field is named, states, clips and
  parameters by name, defaults left out. A wrong shape throws a
  `FormatException` saying where, such as `states[1].blend.points[0].at is
  "fast", not a number`. `keep` puts graphs by name into a document's root
  `extras` under `animationGraphs`, and `graphsIn` reads them back, so a
  model carries its characters' graphs through `.f3d` and glTF alike.

- **An animation graph saves and restores.** `AnimationGraph.save()` is
  everything a step changes, as JSON: the state by name and its playhead,
  the crossfade, the parameters, each layer's graph and weight, and each
  goal's weight. `restore` puts it back and makes the pose again without
  a step, since a step would take a transition the saved graph had not. A
  state the machine no longer has leaves the graph in its entry. Restored
  mid-fade, mid-blend, with a layer and a look still fading in, a graph
  steps on to the same pose, root travel and markers as the one it was
  saved from. `AnimationParameters.load` puts every value back at once.

- **Blend spaces across a plane.** `AnimationBlendSpace(across:)` names a
  second parameter, and each `BlendPoint` gets a `y`. This gives a walk
  forward, back and to each side by the two speeds along and across the
  body. Every point plays by the inverse square of its distance: all of
  one clip standing on its point, smoothly between. One phase, root
  motion and markers work as along a line. `problems` checks the second
  parameter and that no two points share a place.

- **Root motion from the animation graph.** With `rootNode` set, the
  graph takes that node's travel along the floor out of the pose and
  hands it over as `rootDelta`. The node's x and z are held at rest and
  its height stays the clip's. The travel is the clip's own, unwound
  across the loop's turns, through a blend by its weights and through a
  crossfade by the fade's. `rootDeltaIn` carries it into the world by the
  model's matrix, turned, scaled and laid flat. The turns are read off the
  playhead, elapsed time minus where it stands. Floored from elapsed time
  alone, a sum of sixtieths a hair under a turn counted one turn fewer
  than the playhead had wrapped, and the body leapt a stride back.

- **Goals in the animation graph: IK after the pose.**
  `AnimationGraph.goals` is laid on the posed frame, in the pose's own
  space. `ReachGoal` bends a two-bone chain to a target through
  `TwoBoneIk`. `LookGoal` turns a joint so that what faced `forward` at
  rest faces the target, at most `limit` radians. Each has a weight that
  `fadeTo` moves on the steps. The look undoes the joint's rest frame to
  find its face. Written with vector_math's `Quaternion.rotated`, which
  turns by the inverse, it faced the wrong way only once the animation had
  turned the joint off its rest, so the test turns it.

- **Markers in the animation graph.** An `AnimationMarker` names a moment,
  such as a foot down or a blow landing. A state carries them as shares of
  its cycle, a blend's cycle included. A clip reads its own from its glTF
  `extras` as `{"markers": [{"time": 0.3, "name": "step"}]}`, in seconds.
  `.f3d` does not keep extras, so only a model read from glTF has them
  until `.f3d` does. `AnimationGraph.passed` lists those the last step went
  through, each once a cycle, one at nought on entering the state, once in
  all for a clip played once, and only from the state being entered during
  a crossfade.

- **Layers in the animation graph.** `AnimationGraph.layers` holds
  `AnimationGraphLayer`s. Each is a graph of its own, with its own states
  and parameters, evaluated on the same steps and laid on the base pose
  where its `AnimationMask` covers. Override replaces the base by
  `weight`. Additive lays its distance from the skeleton's rest on top: a
  translation added, a turn applied after the base's in the node's own
  frame, a scale multiplied. `fadeTo` moves the weight over seconds of
  steps, so a layer comes in without a pop. `AnimationMask.below` masks a
  node and everything under it, such as an upper body from its spine. A
  layer of another skeleton is refused.

- **Blend spaces in the animation graph.** An `AnimationState` can blend
  instead of playing one clip. `AnimationBlendSpace` names a float or
  integer parameter and two or more `BlendPoint`s, a clip at each value,
  and between two points the state plays some of each. The clips share one
  phase, which moves at the speed of the length the mix would have, so a
  walk of a second and a run of half a second go round together at three
  quarters of a second when half and half, with the feet down at once. An
  exit time out of a blend counts in cycles of the mix. `problems` names a
  blend with too few points, points that do not rise, a missing clip or
  parameter, a parameter that is not a number, and a clip named beside a
  blend.

- **`Skeleton.bindPoseOf`**: a joint's bind pose in the skinned mesh's
  space, the inverse of its inverse bind matrix. A ragdoll takes its
  joints' limits from it.

- **Nothing in the browser's build imports `dart:io` or `dart:isolate`.**
  Decoding and encoding models and transcoding KTX2 off the main isolate go
  through `src/engine/platform/background.dart`: `Isolate.run` natively,
  in place in the browser. The model decoder's sibling-file ports are in
  `model_isolate.dart`. `FileAssetSource` and `fileUriResolver` read
  through `platform/files.dart`, which is `dart:io` natively and refuses
  with a reason in the browser. Each is chosen by `if
  (dart.library.js_interop)` at compile time, as pub.dev reads it. Native
  behaviour is unchanged: the same `FileSystemException`, the same
  isolates. `isMissingFile` tells a missing file on either. The pubspec
  declares all six platforms, and a structure rule now holds every package
  that says it runs on the web to imports the browser can have.

- **Instance attributes.** `InstancedMeshNode.setInstanceData` (and `data`
  on `addInstance` and `acquire`, `InstanceHandle.setData`) gives each copy
  of a batch four numbers of the game's own, after its colour in a record
  now twenty floats long. The instanced vertex stage hands them on as
  `v_instance`, the other mesh stages as nought, and a material written in
  the language reads them as `instance` — a colour, a team, a phase only the
  game knows. The emitted stage declares the varying only when it reads it.
  `material-instance-data` is in all four golden sets.

- **Lighting hooks in the material language.** A `light { … }` block runs
  once per light inside the engine's light loop and returns how the surface
  answers it — a toon ramp, a BRDF of the author's — which the engine
  multiplies by the light's radiance, `n·l` and shadow, as it does
  `ShadeLight` of every lit model. It reads `lightDir`, `halfDir`, `nDotL`,
  `nDotH` and `vDotH`; the fragment body reads `lit`, the surface lit
  through the block with the ambient, the lightmap and the emissive added
  as Lambert adds them. A material with a block binds as a lit model — the
  maps, the shadows, the light list — and the parser refuses a block the
  fragment body never reads, since the compiled shader would drop it and
  everything bound for it. `evaluateMaterialLight` runs the block on the
  software backend. `material-light-hook` is in all four golden sets.

- **`Renderer.addMaterials` and `removeMaterials`**: more than one bundle of
  materials, added after the renderer was made — `P8`. Each `.f3dmat` the
  build hook compiles is a bundle of its own. Added later is consulted
  earlier, so a bundle naming a stage another has replaces it; what the
  renderer resolved by name is forgotten and linked again at the next draw.

- **Caustics.** `ShadowSettings.caustics` (with `translucentCasters`, off by
  default) follows the sun's light through every caster with a volume — a
  transmission and a thickness. Each is drawn from the sun into two small
  maps of its own, near faces and far faces; one photon per texel is bent in
  and out by Snell's law, dimmed by Fresnel and by its volume's absorption
  over the path, followed to the first opaque surface below, and added into
  the atlas there, sized by where its neighbours land so that light is
  neither made nor lost. The caster itself stops the light, so what lands
  under it is what its photons bring: the bright focal line and dark rim a
  glass of water throws, in the colour of what is in it. Thin-walled casters
  keep the shading they had. Static meshes only; `causticPhotons` sets the
  grid.
- **A see-through caster can paint what it lets through.** Its base colour
  map multiplies the transmittance, and neither is held to one, so a card
  marked `ShadowCastingMode.shadowsOnly` can carry a picture of where light
  went: darker where it was turned away, brighter where a lens gathered it.
  `MeshNode.receivesTranslucentShadows` (true by default) lets a surface that
  stands in front of a translucent caster, such as a label on a glass, opt
  out of being shaded by it.
- **See-through casters shade the sun by what they let through.**
  `ShadowSettings.translucentCasters`, off by default. A blended or
  transmissive material is drawn into the sun's atlas after the opaque
  casters, into the three channels that held nothing, as how much of red,
  green and blue it lets through: its opacity, its transmission tinted by its
  colour and by what its volume leaves after its thickness
  (`attenuationColor`, `attenuationDistance`), and the Fresnel loss of its
  index at that angle. A transmitting material's alpha is read as its look,
  not as holes in it. Clear glass casts
  a faint shadow with darker edges, a coloured liquid a shadow of its colour,
  and layers combine. A see-through surface that casts is not shaded by it,
  and it does nothing under the `evsm` filter. Off, every frame is drawn byte for byte as
  before.
- **A material in the language can declare a `uniform`**, a member of
  `MaterialParams` that a game sets in `Material.parameters` on every draw,
  where a `param` is still a constant folded into its variant. The emitter
  writes the block, `describeMaterial` reports it and its defaults, and
  `BundledMaterials.parameters` hands a material those defaults.

- **`Material.parameters` is a map of the material's own**, empty and open
  to additions. It was a shared constant, so a material made without
  parameters could not be given any.

- **`BundledMaterials`** reads the materials a bundle carries and builds
  each one's `LightingModel` from its source — `P8`. The emitted stage keeps
  no point-shadow block, and `describeMaterial` asks for the base colour map
  always, since `ReadSurface` samples it: a material that named no texture
  was drawn with the map unbound, black on Impeller and refused on WebGL2.

- **`Material.alphaToCoverage`** antialiases a masked surface's edge by the
  multisample resolve rather than cutting it at the threshold, on WebGL2 and
  WebGPU. Elsewhere the hard cutoff is drawn and
  `FrameResult.alphaToCoverageDeclined` says so. Off by default.

- **A masked surface writes an opaque alpha once it has survived its cut.**
  It wrote the texture's alpha into the frame, and anything reading the
  frame as premultiplied brightened every leaf towards its rim.

- **`MeshNode.drawOrder`** puts nodes that share a material in an order:
  it adds to the material's `drawBucket`, outranks every other sort term in
  both halves of the list, and is never merged across by the batching. Nought
  by default.

- **An orthographic camera no longer reads its eye as a point the light
  travels to.** Highlights, Fresnel and reflections are measured against
  the view axis rather than from the eye's position, so they stop sliding
  across the frame as an orthographic camera pans; fog thickens with depth
  from the eye's plane rather than in rings round it; and the sky is seen
  through a sixty-degree lens turned as the camera is, rather than as one
  colour. `isOrthographic` tells a view-projection matrix's kind. Light
  shafts march from the eye's plane, as the volumetric fog already did.
  `orthographic-metal` is in all four golden sets.

- **Shadow cascades through an orthographic camera cover what it shows.**
  The near cascades were spheres sized by distance from the eye, which
  suits a perspective view that widens as it goes; an orthographic one is
  as wide at every depth, so they covered the air in front of the camera
  and every shadow fell to the cascade fitted to the whole level. They are
  now slabs along the view axis, as wide as the frame and spanning the
  depth the casters take up inside it, and the shader picks one by depth
  along the axis, so stepping the camera back along it changes nothing.
  `orthographic-shadows` is in all four golden sets.

- **Splats through an orthographic camera fog by depth.** Both splat stages
  measured the fog from the eye's position, so a splat off the axis came out
  foggier than one on it; they now read the view axis and the lens from
  `FogInfo`, as the lit stages do, through `contributor_eye.glsl`, which the
  particle stages share. `orthographic-particles` — billboards, splats and
  mesh particles, five columns alike — is in all four golden sets.

- **An orthographic near plane can stand behind the camera.**
  `CameraNode.readViewOrigin` is where the rays begin — the camera's
  position, or its near plane where that is behind it — and the renderer
  measures depths, the fog's air and the shadow cascades from it. What
  stood between that plane and the camera used to have a depth of nought
  or less, which the surface buffer reads as sky, and took no fog.

- **Splats through an orthographic camera are sorted by depth.** Distance
  from wherever the camera was put along its axis put a splat off to the
  side behind one it covers; `SplatSorter.sort` takes an `axis`, and
  `SplatQuads` sorts along the lens's own through an orthographic one,
  re-sorting when it turns rather than when it moves.

- **`MeshOverlay.lookThrough(camera, width, height)`** works the overlay's
  pixel out from the camera's projection, which answers for every kind of
  lens. The example worked it out from a field of view and sized every
  handle through an orthographic camera as if seen in perspective.

- **A material channel in place of the light, over all or part of the
  frame.** `RenderSettings.debugView` takes a `DebugViewSettings`: a
  `DebugView` — albedo, the shading normal, roughness, metalness,
  occlusion, emission, the UV, or magenta where the light came out NaN or
  infinite — and a `split`, the share of the width left lit, so one draw
  wipes between the light and the channel. The lit models write the channel
  themselves, so it shows what the maps did; the composite leaves that side
  out of the exposure, the curve and the grade. Off by default and an exact
  no-op; `debug-view-split` is in all four golden sets.

- **`FrameResult.targetBytes`** says what the targets a frame drew into or
  read from hold, each texture once, without a capture asked for.
  `textureBytes` is how one is counted: its base level, every slice and
  sample.

- **The lens: distortion, flare, and tables from a grading tool.**
  `LookSettings.distortion` bends the frame radially, barrel above nought
  and pincushion below, held on its border, and everything laid over the
  scene bends with it while the vignette and the grain stay put.
  `BloomSettings.lensFlare` throws a bright light's ghosts and halo across
  the middle of the frame, drawn from the glow so only what blooms flares.
  `CubeLut` reads a `.cube` file, 3D or 1D with its domain, into the strip
  `LookSettings.lut` grades through, and `upload` puts it on a device.
- **SMAA 1x beside FXAA.** `AntiAliasSettings(method: EdgeSmoothing.smaa)`
  smooths the finished picture in three passes: the luma steps marked, the
  line behind each staircase rebuilt from where its run ends and which side
  of each end a crossing edge stands on, and each pixel blended by the area
  that line covers of it. Against an 8×8 supersample a tilted edge comes out
  at about a quarter of its hard error. FXAA stays the default; a bundle
  without the three stages falls back to it. Orthogonal edges only: no
  diagonal search and no corner rounding. The area table is the engine's
  `smaaArea`, written by `tool/make_tables.dart` and shared with the
  software backend byte for byte.
- **Projected box decals.** A `DecalNode` is a box, its node's unit cube,
  that paints a picture onto whatever geometry stands inside it: a texture
  (or none) times an sRGB tint with an opacity, an optional emission, a
  region of an atlas, an `order` between overlapping decals, and an angle
  limit past which a surface turned away from the box's up is left alone.
  `RenderSettings.decals` switches them on and is off by default. The pass
  reads the point under each pixel back out of the surface buffer, since a
  depth attachment cannot be sampled, and lays the decal's colour under the
  light the surface was lit by, read back through the albedo buffer, so a
  decal in a shadow is in the shadow. It runs between the opaque half of the
  scene and the transparent one, which it splits the frame for, so glass in
  front of a decal is drawn over it. It needs three colour attachments and
  turns multisampling off, as every reader of the surface buffer does.

- **Planar reflections — `P4`.** A `PlanarReflectorNode` is a plane (its
  node's origin, its local +Y the side it is seen from) and the meshes that
  lie in it. Each frame, for each view that sees the plane's front, the
  scene is drawn again through the view's camera mirrored in the plane, with
  the projection's near plane moved onto the plane (`obliqueNearPlane`), so
  nothing below it is reflected up through it. The picture, at `resolution`
  of the view (half by default), is laid over the surfaces in the scene pass
  straight after the opaque half, through the new `PlanarReflection` stage:
  read by the pixel's place on screen, weighted by Schlick's Fresnel from
  `reflectance` (one for a mirror, about 0.02 for water), tinted and fogged.
  The surfaces keep their own materials and the surface buffer keeps
  describing them. `RenderSettings.planarReflections` is off by default; a
  frame without a visible reflector culls the pass either way.
- **A public camera into a texture — `P4`.** `RenderTexture.create` makes a
  texture for a camera to draw into; `Scene.addRenderTexture` has it drawn
  every frame (or once, and again after `invalidate`) before the scene, so
  a material shows the picture in the frame it was taken. The pass is the
  reflector's with an ordinary camera: meshes with the frame's lights,
  shadows and sky, and no post chain. The texture holds sRGB bytes with the
  top of the picture in its first row on every backend, as an uploaded image
  does, so it goes into an albedo or emissive slot as one.
- `mirrorAcrossPlane`, `obliqueNearPlane` and `planeInEyeSpace` are public
  in `mirror_view.dart`, and two passes join `RenderSettings.passOrder`
  before `scene`: `render textures` and `planar reflections`.
- **A physical sky, with stars, and fog that lies on the ground.**
  `SkySettings.physical` takes a `PhysicalSky`: the air's molecular and haze
  scattering, their scale heights, the planet, the sunlight entering it, the
  ground's albedo and the stars. With it set the sky is sunlight scattered
  once along each view ray, so its colours come from where `directionToSun`
  puts the sun — blue overhead at noon, red towards a setting sun, dark away
  from it — and the disc is drawn white through the air in front of it, so it
  reddens by itself. Stars come out as the sun goes down. `SkySettings.sample`
  answers from the same model without the stars, so `EnvironmentMap.fromSky`
  and the renderer's hemispheric ambient follow the sun too, and
  `PhysicalSky.sunlight` is the colour a directional light standing for the
  sun should have. A cube map still wins. Null, the default, draws the
  gradient as before.
- **Height fog.** `FogSettings.heightFalloff` and `baseHeight` thin the fog
  upwards by the law `VolumetricFogSettings` marches, integrated along the ray
  in closed form. A falloff of nought, the default, is the flat fog to the
  bit. `FogSettings.densityAt` and `copyWith` are new; `Atmosphere` carries
  `fogHeightFalloff` and `fogBaseHeight` and blends them with the rest.
  Particles and splats fog as a flat fog as thick as the air at the camera.

- **A photo of any size.** `capturePhoto` draws a picture in tiles on the
  game's own renderer and hands it out a row of tiles at a time, so memory
  holds one row however large the picture. Each tile is drawn with a margin
  of picture round it through the new `CropProjection`, which takes the
  frame's aspect itself rather than the tile's, and the margin is cropped:
  with 32 pixels a bloom's seams drop from 53 steps to a few. Exposure is held
  at what the screen showed; temporal anti-aliasing, motion blur, render scale
  and chromatic aberration are set aside, and the report says which.
  `PhotoFilter` is eight looks composed onto the game's own `LookSettings`;
  `PhotoFinish` puts the vignette and the grain back over the whole frame
  rather than once per tile.

- **A captured frame can say which draws it made.**
  `Renderer.captureNextFrame(draws: true)` writes every mesh and shadow-caster
  draw into a `DrawJournal` — pass, node, material, counts, pipeline state and
  the values bound — and `FrameCapture.draws` hands them back, with
  `undetailedDraws` counting the full-screen draws a pass made without a mesh
  to name. Off in every other frame, where a draw site pays one null check.
  `readFloats` puts a backend's own floats beside each output's bytes, which
  the software backend's `readHdrPixels` can answer, and each `CapturedPass`
  now carries its time, draws and triangles.

- **An animation graph decides which clip plays, in the fixed step.**
  `AnimationStateMachine` holds states over named clips and transitions
  between them, each with conditions on typed parameters, a crossfade
  duration, a priority and an optional exit time; `AnimationGraph` runs it,
  and `evaluate(dt)` advances by the simulation's step and returns a `Pose`.
  Parameters are float, integer, boolean or trigger, declared in an
  `AnimationParameterSchema`, and a write of the wrong type or to a name the
  schema lacks is refused with a `ParameterWrite` saying what to call
  instead. A trigger stays set until a transition uses it, so an attack
  pressed during a swing lands when the swing allows. A definition that
  cannot run lists its problems through `problems(clips)` rather than
  building a graph whose transitions are never taken. Until now the choice
  of clip was left to each game, written against `AnimationPlayer` by hand.

- **`Pose.blendFrom` crossfades whole poses the way the player does.**
  The player's shortest-arc slerp is now one shared function,
  `shortestArcSlerp`, used by both, so a graph and a player fading between
  the same two clips turn each joint the same way. `Pose.restCopy` gives a
  second pose over the same rest for the outgoing clip.

- **A reload reaches the contributors too.** `Renderer.relinkShaders` asks
  every `PassContributor` to drop what it linked, through the new
  `PassContributor.relinkShaders`, which does nothing by default.
  `SplatContributor` and `MeshOverlay` drop their pipelines; particles, whose
  contributors live in `flutter3d_particles`, do the same there. Before this a
  reloaded shader reached the scene's own pipelines and not the splats, the
  debug lines or the particles.

- **`EnvironmentMap.fromEncoded` builds an environment from a panorama
  file's bytes.** A Radiance `.hdr` is told apart by its header and read
  here; anything else goes through the `ImageDecoder` given. Then it is
  `fromPanorama` as before. `EnvironmentMap.hdrToRgba8` is the clamp to
  eight bits that `flutter3d_model_core`'s `panoramaPixels` used to keep to
  itself, so both read a `.hdr` the same way.

- **On the web the browser decodes textures, and a cap scales them at
  decode.** `uploadEncodedImage` hands the encoded bytes to a device that is
  an `EncodedImageUpload` first, so on WebGL2 and WebGPU the pixels never pass
  through Dart and the chain is built on the GPU; the `decodeImage` it is
  given is the fallback, and `platformDecode: false` skips the device. Its
  new `maxDimension`, else the `maxDecodedTextureDimension` setting, caps the
  longer side, and the device's largest texture is always the ceiling
  (`textureDecodeCap`). A `SizedImageDecoder` is asked for the capped size;
  any other decoder's answer is scaled down after it by `fitRgba8Image`. A
  KTX2 file with a chain starts at its first level that fits.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.3+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.3

- **`Renderer.renderPost` gives its bloom chain back.** Its pooled targets
  were queued for release, but only `render` drained the ring and moved the
  frame counter, so a host that only post-processed allocated a fresh chain
  on every call and the pool grew without bound. `renderPost` now retires a
  slot of the ring and advances the counter itself.

- **`Renderer.releaseTextureAfterFrame`**, `releaseMeshAfterFrame`'s
  counterpart for a texture an application uploaded and is done with: given
  back to the device once no frame in flight can still sample it.

- **`Renderer.releaseMeshAfterFrame` lets go of a mesh safely.** A mesh an
  application built and is done with, a stretch of terrain behind the
  camera, goes back to the device once no frame in flight can still draw
  it, through the same ring the renderer's own textures use, and on
  `dispose` if no frame comes. Released straight away, its buffers could
  still be read by a frame the GPU had not finished; River Sortie released
  on its next update, which was one frame clear where three are in flight.

- **A vertex colour says it is linear, and a picked colour gets there.**
  `VertexLayout.color` and `MeshBuilder.addVertex` now say what the shader
  always did: a vertex colour is linear, as glTF's `COLOR_0` is, while a
  material's `baseColor` is sRGB. A game painting scenery with colours
  picked on screen wrote them straight into vertices and got pastel.
  `linearFromSrgb(r, g, b)` makes the conversion, and `srgbToLinear` and
  `linearToSrgb`, which the format readers had to themselves, are exported
  with it from `formats.dart`.
- **`MeshData.withColor` paints a whole mesh one colour.** With
  `transformed` and `merge`, several shapes in several colours become one
  mesh drawn with one white material: a tree is one draw, not a node and a
  material per part. A layout with no colour attribute gets an unchanged
  copy.
- **`Atmosphere` is the air at one moment**: the sky, the fog, the sun
  and the ambient light as one value, `lerp` blending them all by one
  amount and `applyTo` putting them on a scene, its sun and a clear colour.
  `AtmosphereCycle` is a day of them, keyed by time and going round.
  `LightGroup` dims lights together by a `level`, each keeping its own
  full brightness.
- **`Material.fogged: false` keeps a material out of the fog**: a horizon
  of hills or a moon that should stand beyond the weather, which faded
  first, being furthest, and left a wall of fog colour.
- **`CellGrid` is a grid of cells there or gone**, from a picture of `#`s,
  worn away by `clear` and `clearAround` and drawn by `mesh` as one merged
  mesh of blocks: a Space Invaders shield. `set` grows one as well, for a
  trail laid behind a cycle or a wall read from a level.
- **`LineStripNode` is a line that grows a point at a time**, written in
  place in a mesh with room for all of it, letting go of its oldest point
  when full, and bounded by its points rather than by the empty line it
  was uploaded as.
- **`OpenPath` measures a path in metres along it**: the point, the
  heading and the right at any distance, the heading turning through a
  corner rather than snapping, straight on past either end. `ribbon` lays
  a flat strip of road on it between two distances, facing up, its `v` in
  metres so a texture tiles the same on every piece, and pieces cut at the
  same distances meet edge to edge.
- **`buildPolyline(closed: true)` joins the last point to the first** with
  an elbow like every other: a ship's outline or a ring had a square notch
  where its open ends met.
- **A node can be tinted and faded on its own.** `MeshNode.tint` multiplies
  its material's colour for that node's draw alone, in linear light as a
  vertex colour is, and its alpha fades it: below one the node is drawn
  blended in the transparent pass whatever its material says. A hundred
  craft sharing a material could not flash the one that was hit or fade
  the one sinking without a material made for the moment. No shader
  changed: the tint goes into the base colour the draw already sends. A
  tinted node is left out of automatic batches; an untinted one draws
  exactly as before.
- **`Renderer.debugLines` draws an application's own lines** beside the
  ones `RenderSettings.debug` asks for, every frame, in the same pass: a
  game's hitboxes, a path an agent means to walk. The scene cannot say
  where a shape that lives in a game's own tree is, and the only way to see
  one was a mesh made for the purpose. Null costs nothing.
- **A long scene's near shadows do not stripe.** A near cascade reaches back
  to the furthest caster towards the sun, and its depth bias, kept in
  metres, shrinks in stored depth by as much. The map stores depth as a half
  float, 1/2048 apart near the far end, and in a river valley two hundred
  metres long the bias came to a seventh of that: a lit floor compared
  against its own rounded depth shadowed itself in diagonal bands, on Metal
  and not on the software backend, which keeps full floats. The bias of each
  cascade no longer goes below the step the map is stored with, unless the
  settings ask for less than that.
- **An instance batch hands out slots that stay found.**
  `InstancedMeshNode.acquire` takes a slot and returns an `InstanceHandle`;
  `release` fills the hole with the last slot, colour and morph weights
  with it, and moves that slot's handle along, so a batch of shots or
  sparks that leave in any order never points an owner at someone else's
  instance. A full batch grows. `clear` retires every handle.

## 0.8.2

- **A sunlit room's inside corners no longer leak light.** The sun recorded
  the back faces of its casters, as the lamps' cube maps do, and the floor
  at the foot of a wall sits at exactly the depth of the wall's inner face:
  the comparison called it lit, and every inside corner showed a dotted line
  of light along it, however thick the walls, whatever the resolution and
  whatever the normal offset. `ShadowSettings.directionalCasterFaces` is the
  sun's own choice now, `ShadowCasterFaces.both` by default, which records
  the nearest surface whichever way a triangle is wound. `casterFaces` stays
  the lamps', `back` by default. A one-sided caster turned away from the sun
  now casts, where it let the sun through. The sun's map draws every face,
  and a lit slope's own depth is now in it, which a PCSS tap a few texels
  up the slope would have taken for a blocker: at a 75° slope under a sun
  of 0.2 rad, 9% of the slope came out self-shadowed. Each PCSS tap now
  allows for the receiver's own slope past the normal offset's reach, and
  the same slope is fully lit. A
  scene that set `casterFaces` for the sun sets `directionalCasterFaces`
  instead. Every golden scene with a sun was recorded again on all four
  backends.
- **A correction to 0.8.0's EVSM entry.** It said a device that cannot
  filter the moments "counts in `FrameResult.shadowsDenied`". It does not:
  `shadowsDenied` counts cube-atlas rows a lamp could not have, and an EVSM
  refusal shows in `FrameResult.skipped`, as `ShadowFilter.evsm` says.

Upgrade the backend with this: it asks for `flutter3d_shaders` `^0.8.2`,
whose PCSS allows for the receiver's slope that the two-sided sun map
needs.

## 0.8.1

Upgrade `flutter3d_impeller`, `flutter3d_webgl`, `flutter3d_webgpu` and
`flutter3d_cpu` with this: with contact shadows on and the temporal resolve
off, the renderer draws the `ContactShadowResolve` stage, which only their
0.8.1 shaders have.

- **Contact shadows lose their comb when no temporal resolve runs.** The
  march starts a fixed 4×4 Bayer cell in, per pixel, and each pixel keeps
  the hard first hit its own offset finds. With TAA the offset changes every
  frame and the history averages it; without it the pattern never moves, and
  along a thin blocker just off the floor the shadow's edge carried it as a
  comb, neighbouring pixels 181 levels apart. A `contact shadow resolve`
  pass runs right after the march while the temporal resolve is off and
  averages every phase of the pattern once, weighted by depth so it stops at
  silhouettes. Frames with TAA are unchanged.
- **A fold no longer lets the sun through its upper layer.** The flat part
  of `ShadowSettings.normalOffset` is held to one texel of the cascade the
  lookup lands in; its documentation says why. Shadow edges move by about a
  pixel, and twelve golden scenes were recorded again on all four backends.

## 0.8.0

This release fixes the hardware contract for the whole 0.8 line and builds
most of the renderer's new work on it. `flutter3d_hardware` 0.8.0 declares every member
the cycle needs (compute, GPU timestamps, float filtering, independent blend,
HDR output), so a later 0.8.x only turns answers on. Every new effect below is
off by default, and a frame that asks for none of them draws what 0.7.4 drew,
apart from the corrections listed first. Upgrade `flutter3d_shaders` and the
backends with this: the renderer binds stages and blocks only their 0.8.0
bundles declare.

What changes for an existing scene:

- **glTF `baseColorFactor` is now read as linear.** The specification says it
  is; `SurfaceMaterial.baseColor` is the authored, sRGB-encoded tint the
  shaders convert. The loader now converts on the way in and the writer on the
  way out, so a factor of 0.5 draws as 0.5 where it drew as 0.21. Any glTF with a factor below one comes out lighter.
- **A rectangle light rated in lumens is twice as bright.**
  `Photometric.fromLumens` for `LightType.area` divides by pi, the flux of a
  Lambertian panel, where it divided by 2 pi and gave every panel half the light
  its lumens promised. `toLumens` answers the same way back.
- **A rectangle light's highlight covers the whole panel.** The metal-rough
  model integrates its GGX lobe over the rectangle by linearly transformed
  cosines (Heitz, Dupuy, Hill and Neubelt 2016) where it evaluated the lobe at
  one representative point. A glossy floor under a long panel now shows the
  panel's shape. It costs the metal-rough stages one sampler, the fitted
  table in `EngineTables.ltc`.
- **`ShadowSettings.directionalLightRadius` is in radians.** It was texels
  per unit of stored depth, a unit that differed per cascade and per scene. It
  is now the light's apparent radius (the sun's is about 0.0047), the penumbra
  is worked out in metres from the gap between blocker and receiver, and the
  search and filter take sixteen taps each on a Vogel disc. Nought is still
  the 3x3 kernel. A scene that set a radius has to set it again.
- **Shadows reach further and stop bleeding across tiles.** A near cascade
  pulls its depth back to the furthest caster towards the light, so a tall
  caster standing outside its sphere still shades the floor it covers. Every
  PCF tap stays inside its own cascade's tile. A spot wider than 45 degrees
  is shadowed through the cube atlas like a point light, where one stretched
  tile blurred it over up to fourteen times the width.
- **Screen patterns count their rows from the top on every backend.** The
  dither, grain, march jitter and the point-shadow kernel's rotation came out
  upside down on WebGL2, whose rows count from the bottom. Full-screen passes
  get the orientation through a `FragCoordInfo` block.
- **An `IrradianceField` is read at every pixel.** The lit models take the
  eight probes around each fragment, weighted trilinearly, by facing and by
  Chebyshev's bound from the stored depth moments, in place of one sample at
  the node's centre. The old path also scaled the result by the ambient
  strength twice; that is gone, so rooms lit by a field change brightness.
  With no field nothing changes.
- **A frame with a transmissive draw renders without MSAA.** Such a frame
  splits the scene around a copy of itself (below), and a second pass cannot
  load the multisampled targets the first left in tile memory.
  `FrameResult.antiAliasing.msaaDeclined` says so. Glass in that frame shows
  the scene behind it; where no sky is drawn behind it, it shows the clear
  colour instead of the environment it showed in 0.7.4.
- **`FramePass` gains `gpuMicros`.** It is a record, so code that builds one
  has to name the new field. It holds what the GPU spent in the passes a node
  opened, or null on a device that does not measure.
- **`SplatContributor.cloud` is a getter**, and so is `SplatQuads.cloud`: a
  contributor built with `SplatContributor.lod` draws the cut it last chose.
  The constructor takes an optional `node` and a `composite`.
- **`SplatAxes` is a final class with const instances**, so a later axis
  convention does not break a caller's `switch`.
- **Uniform blocks are the compiler's.** Every block the renderer binds is a
  generated class from `flutter3d_shaders`' `typed_blocks.dart`, bound with
  `PassEncoder.bindBlock`, and what a built-in stage is bound comes from
  `stageBindings`, the compiled bundle's own table. A `LightingModel`'s flags
  are now only the fallback for a stage from an application's own bundle.
  A draw can no longer hand a stage a block the stage dropped, which is what
  crashed 0.7.0 on Metal.

The frame over time:

- **Temporal anti-aliasing.** `AntiAliasSettings.temporal`
  (`TemporalSettings`, `enabled` false by default) jitters the projection by
  a Halton(2, 3) sequence of `sequenceLength` 16 (`JitteredProjection`),
  writes a velocity buffer, and resolves each frame against a reprojected
  history clipped to its neighbourhood. The scene then draws at
  `renderScale` and everything after the resolve at the size asked for;
  `sharpen` (0.25) runs a robust contrast-adaptive sharpen after it. Material
  maps take a mip bias of log2(`renderScale`) - 0.5 while it runs. It costs
  a velocity pass, a draw per moved node into it, and two output-sized
  history targets. `Renderer.frameIndex` is public, and `FrameHistory` keeps
  what moved since the last frame.
- **The history can be clipped to a k-DOP.** `TemporalSettings.clip` is
  `TemporalClip.aabb` by default, the YCoCg box; `kdop8`, `kdop16` and
  `kdop32` bound the neighbourhood by slabs along more axes, which removes
  the trail a colour of the right brightness and wrong hue leaves.
- **Particles, splats and blended meshes are taken from the frame they are
  in.** `TemporalSettings.reactive` (nought, off) marks the pixels they cover
  so the resolve lowers the history's share there; without it a moving ember
  showed at a fraction of its brightness. Contributors take part through
  `PassContributor.encodeReactive` and `ReactiveFrame`.
- **Noisy effects use half their samples while the resolve runs.** The
  occlusion and contact shadows draw half their samples and blend into
  histories of their own; their jitter, and that of reflections and shafts,
  comes from a blue-noise table (`EngineTables`), one of 32 slices a frame.
- **Motion blur.** `RenderSettings.motionBlur` (`MotionBlurSettings`,
  `enabled` false, `shutterFraction` 0.5, `maxRadius` 20 pixels) finds the
  longest motion per tile and its neighbours and gathers fifteen samples
  along it, after depth of field and before the temporal resolve. It fills
  the velocity buffer whether or not the resolve runs.
- **Spatial upscaling.** `RenderSettings.spatialUpscale`
  (`SpatialUpscaleSettings`, `enabled` false, `sharpen` 0.2) brings a frame
  drawn below a render scale of one up to full size with an edge-directed
  twelve-tap filter and the same sharpen. It applies only while the temporal
  resolve is off.

Light:

- **Energy compensation for rough metals.** `RenderSettings.energyCompensation`
  (false) adds back the light a single GGX bounce loses, so a rough gold
  sphere is as bright as a polished one. Arithmetic only.
- **An energy-preserving diffuse lobe.** `RenderSettings.diffuseModel` is
  `DiffuseModel.lambert` by default; `DiffuseModel.eon` is the Oren-Nayar lobe
  of Portsmouth, Kutz and Hill (2024), rough by the material's roughness,
  which keeps a rough dielectric's rim bright and stops it reading as plastic.
  Arithmetic only.
- **Clustered lights.** `RenderSettings.clusteredLights` (false) cuts each view
  into 16 x 9 tiles and 24 depth slices and lists the lights reaching each
  cell, built on the CPU per view. A draw keeps its eight shadowed slots and
  reads the rest from its fragment's cell, so a floor under sixty-four lights
  is lit by all of them where it kept thirty-two.
- **A display transform in place of the tone curve.**
  `LookSettings.displayTransform` takes a baked float colour table over a
  log2 shaper, and `TonemapCurve.aces2` is the one the engine ships: the ACES
  2.0 SDR tonescale at 100 nits with the hue held. It is the tonescale alone,
  without the reference transform's gamut mapping.
- **Local exposure.** `RenderSettings.localExposure` (`LocalExposureSettings`,
  `enabled` false, `strength` 0.7, `shadowStops` and `highlightStops` 2)
  gives each part of the frame its own exposure before the tone curve, by
  exposure fusion at an eighth of the frame, so a dark room and its window
  can both be seen. Three small passes.
- **HDR output.** `RenderSettings.outputTransform` is `OutputTransform.sdr` by
  default. `OutputTransform.extendedSrgb`, on a device whose
  `hdrOutputFormats` is not empty (WebGPU on an HDR display), draws the frame
  exposed but not tone-mapped in extended sRGB, where white is one and a
  highlight goes past it. Elsewhere it draws the SDR frame byte for byte.
- **Horizon-based occlusion and indirect light.**
  `AmbientOcclusionSettings.method` is `AmbientOcclusionMethod.ssao` by
  default. `gtao` finds the horizon along two slices per pixel and integrates
  the visibility between them, with the multi-bounce fit of Jimenez et al.
  2016 where an albedo buffer exists. `ssil` adds the light the neighbouring
  surfaces bounce, through a visibility bitmask of sixteen sectors,
  `AmbientOcclusionSettings.thickness` (0.3 metres) deep each. Both need the
  new albedo buffer, a third scene attachment, for their colour; a device
  with two attachments falls back to grey.
- **The irradiance field can update on the GPU.** `IrradianceField.gpuUpdates`
  (nought) updates that many probes a frame, round robin, each keeping
  `hysteresis` (0.9) of its old value, so the field follows a room that
  changes and gains a bounce each pass. `Renderer.irradianceAtlas` is the
  texture the lit stages read. It needs cube textures and a second colour
  attachment; elsewhere the bake stands.

Shadows and air:

- **Cascades are redrawn only where something changed.** Each tile of the
  directional atlas keys on its own matrix and the casters its volume holds,
  so a camera walking past still casters redraws nothing. Casters marked
  `shadowIsStatic` go into an atlas of their own that each frame's tile
  starts from, and as the camera walks that atlas is scrolled by whole texels
  and only the strips that came into view are drawn. Over sixty static
  blocks a walk draws a dozen casters a frame where it drew sixty-eight.
- **EVSM for the sun.** `ShadowSettings.filter` chooses `ShadowFilter.pcf`,
  `pcss` or `evsm`; null follows `directionalLightRadius` as before. `evsm`
  blurs the atlas once into exponential moments and reads the shadow with one
  filtered tap. It costs an rgba32f atlas and two blur passes and needs
  `supportsFloat32Filtering`; a device without it counts in
  `FrameResult.shadowsDenied` and falls back to the 3x3 kernel.
- **Volumetric fog.** `RenderSettings.volumetricFog` (`VolumetricFogSettings`,
  `enabled` false, `density` 0.02, `steps` 24, `distance` 40) marches each
  ray at half resolution through a medium thinning with height, lit by the
  sun's cascades and, with clustered lights on, the point and spot lights of
  each cell, and upsamples by depth so the glow stays off silhouettes.

Transparency and glass:

- **Glass that sees the scene.** A frame with a transmissive draw draws the
  opaque half, copies it with five halvings into one texture
  (`SceneColourChain`), and draws the glass reading that copy where the bent
  ray leaves it, at a level its roughness picks. A frame without glass draws
  exactly what it drew.
- **Order-independent transparency.** `RenderSettings.transparency` is
  `TransparencyMode.sorted` by default; `weightedBlended` accumulates the
  transparent half into two targets and resolves them over the scene, so
  crossing panes come out the same from any side. It turns MSAA off for the
  scene pass, and draws the list twice on a device without independent blend.

Content:

- **Material layers.** `MaterialExtensions` on `SurfaceMaterial` holds
  KHR_materials_ior, specular, clearcoat, sheen, anisotropy, transmission,
  volume, dispersion and iridescence, read and written by glTF, `.fmat` and
  `.f3d` (section 22). `LightingModel.pbrLayered` draws them; a loader picks it
  only when a layer changes the shading, and with every layer at its default
  it draws what `Pbr` draws. Files that require transmission now load. The
  specular textures, the coat's normal map and the anisotropy and iridescence
  textures are kept for export and not drawn, and the loader says so.
- **A texture transform per map.** `Material.textureTransforms` gives each map
  of a layered material its own KHR_texture_transform matrix, so maps that
  disagree draw right and a file requiring the extension loads. A single
  shared transform is still baked into the mesh.
- **Variants and animation pointers.** KHR_materials_variants becomes
  `ModelDocument.variants` and a per-surface `variantMaterials` map (`.f3d`
  section 23). KHR_animation_pointer channels become `AnimationPointer`
  tracks on base colour, emissive strength, roughness, metallic, texture
  offset and light colour and intensity, played into an
  `AnimationPointerSink` such as `PointerTargets` (section 24).
- **Impostors.** `ModelLod.impostor` carries a `ModelImpostor`, an octahedral
  atlas baked by the build, stored in `.f3d` section 25 only when present.
  `ImpostorNode` draws it as one card turned to the eye with
  `LightingModel.impostor`, blending the three nearest views and receiving
  shadows. Cards cast none.
- **Clustered meshes.** `MeshData.clusters` (`MeshClusters`) records runs of up
  to 4096 triangles with a box and a normal cone, written by the build into
  `.f3d` section 26. The scene pass culls each run by frustum, cone and
  occlusion and draws only the visible ones. An older reader draws the whole
  mesh.
- **Splats from glTF and SPZ.** KHR_gaussian_splatting primitives load into
  `ModelDocument.splats`, each on its node. `parseSplatSpz` reads SPZ
  versions 1 to 4 in pure Dart, and `parseSplatPly(keepHigherBands: true)`
  keeps the higher spherical-harmonic bands in `SplatCloud.shRest`, which are
  kept and not drawn.
- **Large captures by budget.** `buildSplatOctree` merges a cloud into a tree,
  `SplatLod` picks a cut under a splat budget, and `PagedSplatOctree` reads a
  `.f3dsplat` through any byte-range reader and fetches deeper pages only
  where the cut needs them. `SplatContributor.lod` draws it.
- **Splats sort less or not at all.** The sort is a two-pass counting sort on
  quantised distance (`splat_sort.dart`), run only when the eye moves past a
  fraction of the cloud's depth. With `SplatComposite.automatic`, the default,
  a cloud under a temporal resolve draws unsorted with a hashed alpha test;
  without the resolve it draws the sorted blend as before.
- **Lit particle sheets.** Contributors get the lights a mesh of their bounds
  would get through `ContributorLights`, which the six-way smoke stage in
  `flutter3d_particles` reads.

Culling, budgets and devices:

- **Occlusion culling.** `RenderSettings.occlusion` is `OcclusionMode.none` by
  default. `software` rasterises meshes marked `MeshNode.occluder` (or their
  `occluderMesh`) into a 256 x 128 depth grid on the CPU, at most two
  thousand triangles a frame. `hiZ` needs nothing marked: it reads back last
  frame's depth pyramid and reprojects it, answering "visible" until the
  first reading. `SceneBvh.queryFrustumWhere` rejects hidden branches whole.
- **One allowance for work that can wait.**
  `RenderSettings.frameWorkBudget`, in microseconds (nought, no limit), is
  shared by irradiance probe updates and dynamic point-shadow faces; what does
  not fit waits for the next frame. `Renderer.frameWorkBudget` reports what
  was spent and put off.
- **Adaptive quality.** `AdaptiveQuality` picks each frame the best-looking
  row of a `QualityTable` (render scale and effect tier, with a cost and a
  FLIP difference) that fits `AdaptiveQualitySettings.budgetMicros`. Off by
  default. The committed tables' costs are software-rasteriser stand-ins until
  each class is measured on its own GPU.
- **Device classes.** `DeviceClass.phone`, `web` and `desktop`;
  `DeviceClassSelector` picks one from whether the GPU samples BC textures
  and a short measured probe frame, and `DeviceClassPicker` remembers it through a `DeviceClassMemory`
  and takes a player's override.
- **Targets can be shared within a frame.** `RenderSettings.aliasTargets`
  (false) lends a pooled target whose last pass has run to a later pass of the
  same frame.
- **Also new:** `Renderer.warmUp` links every pipeline a scene needs on a
  loading screen; `Renderer.captureObjectIds` reads back the whole pick pass
  as an `ObjectIdFrame`; `FieldPass` steps a texture through full-screen
  kernels, the compute path every backend has; the renderer labels each pass
  with its node's name, wraps it in a `Timeline` span and fills
  `FramePass.gpuMicros` where the device measures.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

Every effect below was checked against the paper or engine it comes from, and
most of what was wrong was wrong the same way: a number in the right units at
one distance, one resolution or one substep count. Pictures move, and the
goldens that show them were recorded again on all four backends. Upgrade
`flutter3d_impeller`, `flutter3d_webgl`, `flutter3d_webgpu` and
`flutter3d_cpu` with this: the renderer binds uniforms (`BloomInfo.tint`,
`ShaftInfo.sun`) that only their 0.7.4 shaders declare.

- **AgX is AgX, and it is linear.** `TonemapCurve.agx` returned its sigmoid's
  display-encoded value as if it were linear, and the composite encoded it to
  sRGB a second time: 18% grey reached the screen at 187/255 rather than 128,
  and a red velvet (0.6, 0.07, 0.1) came out pastel. It is now Wrensch's
  "Minimal AgX" whole — inset, sigmoid, outset, `pow(2.2)` — without the
  `mix(luma, v, 0.84)` that took a sixth of the saturation off every frame.
  `TonemapCurve.agxFull` draws the same picture and is deprecated.
- **A double-sided material casts its shadow from both sides.**
  `MeshNode.castsShadowFromEveryFace` is new: true for
  `ShadowCastingMode.doubleSided`, as before, and now also for a node whose
  material is `doubleSided`, as Godot, Filament and Unity take the shadow
  pass's cull from the material. A sheet draped over a ball threw a detached
  crescent — the half of it facing away from the light — and every
  double-sided leaf card cast only its back. The cascade and cube caches
  notice the change without the node moving. And the back of a double-sided
  surface is now lit from its own side: `gl_FrontFacing` reverses the normal,
  as glTF asks, in the lit shaders and in the surface buffer, and the tangent
  frame of a normal map turns with it.
- **The sun's normal offset grows with the cascade's texel and the slope.**
  A flat two centimetres was enough while a closed mesh recorded only the
  faces turned away from the sun; a double-sided one records its lit faces
  too, and a cube shadowed itself in a diagonal along its triangle split. The
  offset is now that distance plus one texel of the cascade scaled by the
  slope to the light, the measure point and spot shadows already took.
- **A long shadow no longer ends in a straight line.** The last cascade's
  depth is fitted to the casters, and a floor past its far plane was treated as
  outside the map and lit: an evening shadow was cut off where the far plane
  met the ground, straight across the teapot's. Past the far plane is behind
  every caster, and the last cascade now clamps there, in the lit shaders and
  in the light shafts.
- **The sun's shadow survives a light list gathered per draw.** A node on a
  light channel, or in a scene of more than eight lights, gets its own list,
  and the shader was told the caster's index in the frame's list: the sun's
  shadow vanished from that node and a lamp at that position was tested
  against the sun's cascades.
- **Shadow caches notice what they missed.** A swapped mesh, morph weights,
  an instance moved inside a batch, and `ShadowSettings.casterFaces` changed
  at runtime redraw the cascade and the cube faces that show them, and hiding
  a static caster drops it from the static bake.
- **Screen-space reflections lose their ghosts.** A floor of roughness 0.3
  showed shifted, smeared copies of what stood on it. The march now starts at
  a jittered fraction of a stride and halves the last stride five times
  before it reads a colour (McGuire and Mara); a hit fades with the length of
  the ray; a surface turned away from the ray is not a hit; roughness removes
  the reflection by 0.25 rather than 0.45, since this pass has no blur; the
  Fresnel term is Schlick's with F0 = 0.04 rather than a 15% floor; and the
  surface buffer is read nearest. Defaults follow Filament: `steps` 32,
  `stride` 0.1, `thickness` 0.12.
- **Light shafts scatter the sun's light instead of veiling the frame.** They
  added `strength × colour` in proportion to how much of a ray was lit — a
  flat 0.15 over nearly every pixel of a daylight scene. They are now single
  scattering with transmittance and a Henyey–Greenstein phase, in the
  caster's own colour and intensity: bright towards the sun, faint with it
  behind. `LightShaftSettings.strength` is now the air's density per metre
  (default 0.005, a clear day's haze), `anisotropy` is new (default 0.6), and
  `color` tints rather than supplies the light. The cascade is chosen by
  distance from the eye, as `shadow.glsl` chooses a surface's.
- **Dithering is on by default, and centred.** `LookSettings.dither` defaults
  to one 8-bit step, which is what turns the coloured rings round a small
  bright lamp's bloom back into a gradient. The Bayer cell's mean was -1/32
  of a step; it is nought now, so a flat colour stays the colour it was.
  `LookSettings.isNeutral` no longer asks about it.
- **The grade does what its documentation says.** Contrast pivots on linear
  light's mid grey (0.18, as a power) rather than on 0.5, which in linear light
  is a bright highlight — a contrast of 1.2 also took about a stop off. Lift is
  `c · (1 − lift) + lift`, so white stays white. A LUT is indexed and answered
  in sRGB, the space a `.cube` is written in.
- **Bloom's halation warms each level once.** On the way up a level already
  holds every level below it, and warming each compounded: at 0.5 the widest
  came out red 1.78 and blue 0.63 rather than 1.25 and 0.83. Each step now
  carries the ratio between its level and the one above. `BloomSettings.scatter`
  is new — each level weighs `scatter^level`; one, the default, is the bloom
  this has always drawn. The first step down averages its four taps with
  Karis's `1 / (1 + luma)`, so a one-texel highlight no longer flickers.
- **Depth of field.** The test of whether a sample's disc reached the pixel was
  `r <= max(tapRadius, radius)`, which always held, so a sharp object bled into
  the blur behind it; it now keeps a sample only as far as its own disc reaches.
  Nothing drawn — the sky — is infinitely far, so it blurs as the far field
  does rather than staying sharp. The spiral turns per pixel.
- **Contact shadows** start each step at a jittered point, so eight steps are
  not eight flat bands across a penumbra, and accept a blocker within twice a
  step's own depth as well as within `thickness`.
- **Ambient occlusion's blur** reads the surface buffer nearest and weighs
  depth relative to the centre's own: `AmbientOcclusionSettings.blurDepthFalloff`
  is a fraction of depth now, default 0.02 (the old ten centimetres at five
  metres).
- **Contact shadows march without a shadow map.** They took their direction
  from the light that casts the map, so clearing `castsShadow` on the sun,
  the cheap setup the pass exists for, switched them off as well. They now
  follow the first directional light when no light casts one.
- **Depth of field reads depth nearest.** A filtered tap at a silhouette
  against the sky mixed the object's depth with the sky's zero, and the
  gather spread the sharp object into the blurred sky around it.
- **Bloom's `halation` is read up to 2.5 and a negative `scatter` as zero.**
  Past 2.86 the blue weight divided by zero and the pyramid filled with NaN.
- `ReflectionSettings` says what the pass cannot know: the surface buffer
  holds no metalness, so every surface reflects as a dielectric.

## 0.7.3

- **A material's own vertex stage gets the morph state when it declares it.**
  0.7.2 fixed `Material.polyline` on Impeller by binding morphs to a
  material's own stage only when the node morphed. A stage written from
  `MeshVertex` declares the morph block and texture either way, so on a plain
  mesh it went without them: another draw's weights on the software backend,
  garbage on WebGL, a native failure on Metal. The bind now follows
  `LightingModel.vertexStageMorphs`, which is new, true by default, false for
  `LightingModel.polyline`, and round-trips through `.fmat` as `vertexMorphs`.
- **`MaterialBindings.lightingModel` builds the model a material in the
  language needs.** Every flag comes off the program, `usesLightList: false`
  included. A hand-built model that samples maps defaulted the light list on,
  and the emitted stage never declares it.

## 0.7.2

- **`Material.polyline` draws on Impeller.** The renderer bound the morph
  block and texture to whichever vertex stage drew, and `PolylineVertex`
  declares neither. The missing block was skipped, but flutter_gpu refuses a
  texture bound to a slot the stage does not have, so every polyline threw
  "Failed to bind texture" at its first draw on macOS and iOS, in 0.7.0 and
  0.7.1 alike. WebGL and the software backend let the extra bind pass. A
  material's own vertex stage now gets the morph state only when the node
  morphs; the engine's four mesh stages still get it on every draw. Found by
  drawing an unlit sphere, a polyline and a lit cube one at a time on Metal.

## 0.7.1

- **A surface with no normal map is flat again, whichever way its tangent
  runs.** The fallback normal texture stores 0.5 as byte 128, which decodes
  to 0.0039 rather than 0, so every map-less material was tilted by about a
  third of a degree along its tangent and its shading depended on the
  tangent's direction. The renderer now sends a normal scale of zero with the
  fallback, which leaves exactly (0, 0, 1) on every backend. Setting
  `normalScale: 0` by hand is no longer needed for that.
- **`Scene.defaultLightWhenUnlit`, a switch for the light nobody added.** A
  scene with no live light is still lit by one directional light by default.
  A light counts as live only when it is visible and above zero intensity, so
  turning off the only lamp used to switch a bright default light on. Set the
  flag to false and an unlit scene stays unlit, with no black light parked in
  it to keep the count above zero.
- **`Material.baseColor` is documented as what it is: sRGB in rgb, linear in
  alpha.** The doc said linear, and every shader converts it with `toLinear`,
  so a colour converted by hand went through the curve twice. Nothing about
  the rendering changed.
- **An unlit draw no longer crashes Metal on the first frame.** 0.7.0 bound
  the light list, the `LightListInfo` block and `light_list_texture`, to
  every draw. The Unlit stage (and the polyline, which uses it) gathers no
  lights and keeps neither in its compiled Metal function, so the bind went to
  a slot index the driver does not have and the process died inside
  `setFragmentBuffer:offset:atIndex:` on macOS and iOS alike. Vulkan accepted
  the same bind, which is why Android drew. The list is now bound only when
  `LightingModel.usesLightList` says the stage reads it. That is new, defaults
  to `usesMaterialMaps`, round-trips through `.fmat` as `lightList`, and is
  false for anything the material language emits.

- **The rest of a full read of the engine.** A failed frame no longer keeps its
  texture out of rotation or leaves the timeline block open; a new shadow
  resolution, a resize, `dispose` and `FrameResources.provide` release what
  they replace. A flickering torch past the first eight lights keeps flickering,
  a spot light taking over a point light's atlas row clears its tiles, and a
  replaced `Sky` draws. `lookAt` and the IK solvers work under a scaled parent,
  a skinned mesh is picked in its current pose and an instanced batch against
  every instance, and morphs and skinned bounds stop culling a visible mesh.
  `Scene.clear` is linear. `Material.copy` keeps the parameter block,
  parameters and extra textures.
- **The decoders refuse a bad file instead of hanging or reading past it.**
  meshopt, sparse glTF accessors, `.f3d` record counts, zstd and HDR sizes and
  KTX2 universal levels are checked, each with its own `FormatException`.
  meshopt filters are refused by name rather than decoded as noise, OBJ keeps
  corners with different UVs apart on the web, smooth OBJ normals follow
  positions across UV seams, USDZ flips winding under a mirror, JPEG decodes
  non-interleaved and multi-scan files, and `.fmat` keeps `mipLinear` and a
  custom vertex stage.
- **`LightNode.castsShadow` is read on the sun too.** The renderer cast the
  first directional light whatever its flag said, because only the cube
  shadows read it, so "this sun does not cast" could only be said by turning
  shadows off for the frame. It now picks the first directional light that
  asks. **The default follows the type**: left out of the constructor, it is
  true for a directional light and false for the others, which is what every
  scene already drew. A sun built with `castsShadow: false` stops casting.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3, `image` ^4.10.1.

## 0.7.0

- **The first publication: the engine with no Flutter SDK behind it.** The
  0.1.0 below was a number carried inside the workspace and never reached
  pub.dev. 0.7.0 is the number the whole shelf goes out on, so one number names
  one tree and `^0.7.0` on any `flutter3d_*` package resolves against every
  other; publishing first at 0.7.0 skips numbers nobody outside ever saw, and
  `doc/boundary-0.7.0.md` lists the thirteen packages that begin here. This is
  the renderer, the scene graph, animation and the asset layer that `flutter3d`
  0.6.0 held, moved out whole (`mcp-03n`), with everything written since. It
  depends on `flutter3d_hardware` and `vector_math` and on nothing else, and
  `flutter3d` re-exports it, so an application importing
  `package:flutter3d/flutter3d.dart` keeps every name. What follows is what
  changed against the engine inside `flutter3d` 0.6.0.

- **Accepted `flutter3d_geometry`, `flutter3d_formats` and `flutter3d_fbx`.**
  They are `package:flutter3d_core/geometry.dart` and
  `package:flutter3d_core/formats.dart` now, each importable on its own and
  both exported from `flutter3d_core.dart`; `FbxDecoder` is part of the formats
  library. All three were plain Dart with `vector_math` as their only
  third-party dependency and none was published, so the package boundary gave a
  caller that wanted a mesh or a `.glb` without the renderer nothing a library
  does not. Their tests, tools and skills moved with them; the skills are
  `flutter3d-core-geometry-meshes` and `flutter3d-core-formats-reading-models`.
  `FbxDecoder` recognises an FBX file by its magic or its extension and refuses
  every one with a `FormatException` that says to export glTF; the reader is
  not written. `flutter3d_core.dart` hides the formats library's `Ktx2Texture`,
  which carries a raw `vkFormat`, behind the engine's own, which carries a
  `TextureFormat`.

- **What a file written against `flutter3d` 0.6.0 has to change.**
  `uploadEncodedImage` requires `decodeImage`, an `ImageDecoder` answering an
  `Rgba8Image`, because this package cannot call `dart:ui`. `flutter3d` has
  `defaultImageDecoder`, and `decodeImagePure` here reads PNG and baseline JPEG
  with no SDK at all. Three enums gained a value, so an exhaustive `switch`
  over one stops compiling until it answers it: `LightType.area`,
  `MaterialAlphaMode.hashed` and `ModelFormat.stl`. `GraphicsDevice.present` is
  gone from `flutter3d_hardware`, which this package re-exports; a frame is
  shown through `presentFrame` in `flutter3d_app`. `SceneNode.visible` is a
  setter over a cached value where it was a field, so hiding a branch reaches
  everything under it. `AssetSource`, `FileAssetSource` and `fileUriResolver`
  are here, and `BundleAssetSource` and `assetUriResolver`, which name
  Flutter's asset bundle, stayed in `flutter3d`.

- **The frame says what it did.** `FrameResult.passes` is one `FramePass` per
  node the compiled graph ran, in order, with `micros`, `drawCalls`,
  `triangles` and `pipelineSwitches` (`gfx-01n`). `FrameResult.triangles` and
  `instances` count the scene's meshes, an instanced batch once per instance.
  `skipped` lists each pass that did not run with a `PassSkip` reason: off by
  its own setting, disabled by name, unconsumed, starved, or `unsupported` on
  this device. `PassSkip` is a final class with constants, so a sixth reason
  will not break a `switch`. `antiAliasing` reports what smoothed the edges and
  why multisampling was declined, which is one of two things: the device, or a
  pass in this frame that reads the surface buffer. Counting per pass found
  that `drawCalls` had never included the shadow map or the bloom chain; a
  directional fixture that read 4 reads 13.

- **Passes are addressed by name.** `RenderSettings.disabledPasses` takes node
  names, and the graph refuses a name no node carries, so `'fxaa'` for the node
  called `antialias` is an error and never a silently unchanged frame.
  `RenderSettings.passOrder` publishes the names in registration order,
  `undisablePasses` the three the graph will not drop (`scene`, `composite`,
  `object ids`), and `probePassName` the name of a probe's pass.
  `Renderer.planFrame` compiles the graph for a frame without drawing it and
  answers the `CompiledFrameGraph`, with its own light buffer and shadow slots
  so that a frame drawn after a plan is the frame drawn without one.
  `RenderSettings.forMeasurement()` is the complete set for reading values off
  a debug view: tone map off, exposure 1, bloom off. It replaces three
  hand-built copies that left bloom on, which moved the `animation-weights`
  golden.

- **A frame captured pass by pass, and one pass measured.**
  `Renderer.captureNextFrame()` is a one-shot that answers a `FrameCapture`:
  each `CapturedPass` with its reads, optional reads, writes and keeps by the
  graph's own names, and an image of everything it wrote. A resource with no
  image says why: tile memory, multisampled, a cube, or a name nothing provided.
  `FrameCapture.firstBlack` finds the first pass whose output came back black.
  It is exact on the software rasteriser; on the hardware backends a readback
  may resolve after the queue moved on. `contributionBetween` differences two
  frames into a `PassContribution` of four numbers: pixels changed, their mean
  change, the largest change and the bounds of the change.

- **A caller's own post effect, and post-processing on a buffer from
  outside.** `FullscreenEffect` wraps the read-modify-write of the right
  resource, the transient target and the shared vertex stage; it has a name and
  an `enabled`, so it appears in `passes` and `skipped` and answers to
  `disabledPasses` like a pass of the engine's. Two constructors pick the
  phase. `Renderer.renderPost(hdr, settings)` runs bloom and the composite over
  an HDR buffer handed in, registered through `FrameGraph.addExternal`, and
  answers a `PostFrameResult`; with `keepHdr` it also returns the bloomed
  buffer. Reflections and ambient occlusion are not in that call, since both
  read the surface buffer.

- **A second colour attachment is refused where opening it would abort.** On
  Impeller's OpenGL ES path a second attachment reaches an `FML_CHECK` and the
  process stops, in release too. The five nodes that read the surface buffer
  are culled on a device whose `maxColorAttachments` is 1 and reported as
  `PassSkip.unsupported`, and the scene pass attaches only what the device can
  open (`gfx-50n`).

- **Culling and the work a still scene no longer does.** The render list culls
  by the mesh's world box where it used the sphere around it, which for a wall
  or a fence reached up to sqrt(3) times further (`gfx-61n`). A scene that
  moved refits `SceneBvh` and no longer rebuilds it: 23 ms to 0.85 ms on
  50 000 meshes, and `RenderList.bvhThreshold` is a field, 256 by default
  (`gfx-62n`). `SceneNode.subtreeBounds` lets a branch outside the frustum cost
  one test, with `RenderList.considered` counting them (`gfx-66n`). Each shadow
  cascade and each cube face culls its casters against its own frustum
  (`gfx-63n`). `worldMatrix` and `visibleInHierarchy` return on one integer
  comparison against `SceneNode.changeEpoch`, and `Skeleton.update` returns at
  once for a pose it already computed: 16.4 us to 4.7 us on 64 joints
  (`gfx-64n`, `gfx-65n`). The directional shadow pass is cached on the cascade
  matrices, the change epoch and the casters' materials, so a still camera over
  a still scene draws no cascade (`gfx-68n`). None of the forty-four golden
  scenes moved.

- **Identical draws batched, resolution as a setting, and memory given
  back.** `RenderSettings.batchIdenticalDraws` merges a run of four or more
  opaque nodes that share a mesh, a material, mirroring and a reflection probe
  into one instanced call, and `FrameResult.batchedDraws` counts them; it is
  off by default because it was compared byte for byte on the software
  rasteriser only. `InstancedMeshNode` gained `ensureCapacity` and `clear`.
  `RenderSettings.renderScale`, clamped to [0.1, 1], sizes every target of the
  frame, and `FrameResult.frame` is the smaller texture, which a presenter
  already stretches. `AdaptiveScale` is the policy over it, driven by
  `FrameResult.cpuMicros`: down above 1.1 times the target period, up only
  below 0.7 times it and after six clean windows.
  `Renderer.releaseTransientTargets` trims the render target pool, and
  `MemoryPressureRelease` in `flutter3d_app` calls it on a memory warning.

- **More than eight lights reach one draw.** Twenty-four more come from a
  texture holding every scene light, with a per-draw block of row numbers and
  fade scales; a draw with eight lights or fewer never reads it. The tail casts
  no shadow. `FrameResult.lightsDropped` now means light the frame could
  deliver nowhere (`gfx-74n`). `RenderSettings.lightFadeBand` turns the edge of
  a draw's light list into a smoothstep ramp, and 0, the default, is the old
  hard edge byte for byte; on the fixture built for it the change between
  neighbouring frames goes from 3.16% to 0.23%. `LightNode.channels` and
  `SceneNode.lightChannels` are bit masks compared where the lights of a draw
  are chosen, so a light off an object's channel does not take one of its slots.

- **`LightType.area`: a rectangle that lights like a rectangle.** The diffuse
  term is Lambert's polygon form factor, exact and with no table; the specular
  term is the representative point, and its known error is a lobe not widened
  by the panel's solid angle. It takes over the two per-light arrays a panel
  has no use for, so it adds no bytes to a draw. The brute-force quadrature it
  is tested against agrees to better than half a per cent across five
  arrangements (`gfx-77n`). `Photometric` converts between
  `LightNode.intensity` and lumens, candela and lux, anchored so that an
  800-lumen point lamp is intensity 1. Nothing applies it automatically.

- **Shadows.** A cut-out caster casts its cut-out: `ShadowDepthMasked` and
  `ShadowDistanceMasked` test `Material.alphaCutoff` against the map's alpha
  times the base colour's, on the directional and the point path (`gfx-60n`).
  `ShadowSettings.directionalLightRadius` above 0 searches for the blocker and
  widens the penumbra with its distance; 0 is the 3x3 kernel as before.
  `ContactShadowSettings` marches sixteen steps toward the sun against the
  depth the scene wrote, at the frame's own resolution, fades a hit with its
  distance along the march, and declines when nothing directional lights the
  scene (`gfx-76n`). The cascade atlas and the cube atlases own their depth
  buffers. They took one from the pool each frame, and Impeller's Vulkan
  backend caches a framebuffer keyed on the colour attachment alone, so the
  second pass drew into the first pass's depth or crashed; reported upstream as
  flutter/flutter#192538.

- **`IrradianceField`: one bounce of diffuse light from the room itself.** A
  grid of probes, each an octahedral tile of irradiance with a gutter and the
  two depth moments Chebyshev's inequality needs to stop light crossing a wall.
  A probe is gathered with rays through the engine's raycaster, `gather` and
  `gatherProbe`, and a probe inside geometry is found by counting rays that
  land on the inside of a surface. It reaches a draw through the ambient
  uniform that already existed, sampled facing up and facing down per object,
  so a large floor reads one point of the field. A scene with no
  `Scene.irradianceField` is byte for byte what it was (`gfx-81n`).

- **The composite: tone curves, a colour table and a three-way grade.**
  `RenderSettings.tonemapCurve` is a `TonemapCurve` of `neutral`, `aces`, `agx`,
  `reinhard` or `agxFull`, the last with its gamut rotation, and `neutral` is
  the old curve value for value. `LookSettings.lut` takes a strip of N slices
  of N by N with `lutStrength`, and `buildIdentityLut` makes the neutral one;
  an identity table was measured to change no byte of an eight-bit frame.
  `lift`, `gamma` and `gain` are colours, `whiteBalance` and `tint` sit beside
  the older `temperature`, and `dither` is a 4x4 ordered cell added after the
  sRGB encode: a 512-pixel dark ramp went from 39 flat runs to 255. Every
  default is an exact identity.

- **Anti-aliasing, occlusion, bloom, a lens, shafts and per-view exposure.**
  `AntiAliasSettings` is an FXAA pass after the composite, for the frame in
  which anything reads the surface buffer and multisampling is therefore off;
  `sharpen` rides in it and leaves a flat area untouched by construction.
  `AmbientOcclusionSettings.blurTaps` and `blurDepthFalloff` add a blur
  weighted by depth, so occlusion does not spread across a silhouette.
  `BloomSettings.referenceHeight` keeps a glow the same share of the picture at
  any resolution through `bloomLevelsFor`, and `halation` warms the wide levels
  of the chain and leaves the core. `DepthOfFieldSettings` is a thin lens:
  `focusDistance`, `focalLength`, `aperture` as an f-number and `sensorWidth`;
  it is a gather, so a foreground blur does not spread over a sharp background.
  `LightShaftSettings` marches the view ray against the directional shadow map
  sixteen steps a pixel and draws nothing when there is no caster.
  `AutoExposureSettings.perView` meters and exposes each view of a split
  screen from the one luminance readback. All of them are off by default.

- **Viewport shading read out of the surface buffer.**
  `RenderSettings.viewportShading` takes a `ViewportShadingSettings` whose mode
  is `normals`, `clay`, `outline` or `curvature`. It is drawn in the present
  phase from the normal and depth the scene pass already writes, so no node's
  material is swapped to show it (`gfx-43n` to `gfx-45n`).

- **Materials: a lighting model per surface, a vertex stage, hashed alpha and
  a source language.** `SurfaceMaterial.lightingModel` picks one of the six
  models by shader name; `.fmat` reads and writes it, glTF and OBJ have nowhere
  to carry it, and `.f3d`'s fixed material record has no room for it yet
  (`mat-04`). `LightingModel.vertexShaderName` names a vertex stage an
  application supplies through `Renderer.create(materials:)`: the name is the
  unskinned entry point and `<name>Skinned` the skinned one, and the pipeline
  cache key includes it. Instanced and lightmapped draws keep the engine's
  stages (`gfx-75n`). `MaterialAlphaMode.hashed` keeps a fraction of pixels
  equal to the opacity, hashed on world position, in the opaque half with
  depth written and nothing sorted; picking treats it as a mask at one half.
  `parseMaterial` reads a material written as typed parameters and a fragment
  body, `emitMaterialFragment` writes GLSL from the tree, `evaluateMaterial`
  runs the same tree on the CPU, and `describeMaterial` reads the bindings off
  it. The language has no uniform block, no loop, no `#define` and no vertex
  body (`gfx-84n`).

- **A route as one line.** `buildPolyline` writes each point twice with its
  neighbours, a signed half width and a colour, and `Material.polyline` pairs
  the `PolylineVertex` stage with Unlit, so a line is widened in the vertex
  stage and a camera move rebuilds nothing. Joins are mitres held at four half
  widths. `Material.parameters` now reaches a vertex stage the material
  brought as well as a fragment stage. The same commit fixed `FrameInfo` being
  bound through the engine's `MeshVertex` handle when the pipeline's vertex
  stage was the material's own (`gfx-86n`).

- **A captured cloud of Gaussians loads, sorts and draws.** `parseSplatPly`
  reads the binary PLY a capture ships as, including the three conventions its
  header does not state: `opacity` is a logit, `scale_*` are logarithms and
  `f_dc_*` are the zeroth spherical-harmonic band. `SplatCloud` holds the
  splats as flat arrays and `SplatContributor` draws them as quads blended
  back to front with no depth write. Two approximations are stated in the
  code: the projection drops the perspective Jacobian, and the higher
  harmonic bands are skipped, so a splat does not change colour with the
  viewing angle. The CPU rebuild measured 359 ns a splat per camera move
  (`gfx-80n`).

- **Cameras and projections.** `OffAxisProjection` takes four tangents, which
  is what a headset hands over per eye, and `Projection.verticalFieldOfView`
  answers null where the question does not apply; `LodGroup` and the shadow
  cascades ask it and no longer fall back to 45 degrees or 200 metres.
  `RenderSettings.forStereo()` takes out what a pair drawn side by side cannot
  have: ambient occlusion, reflections and bloom. `TiledProjection` answers
  for one tile of a frame larger than any render target, checked by a 2x2
  stitch against one whole render byte for byte. `OrbitController` has an
  `orthoHeight` kept in step with its distance, `animateTo(yaw:, pitch:)` with
  `advance(seconds)`, and a `frameBounds` that lowers `minDistance` to a tenth
  of the radius it frames, so a millimetre-scale model can be framed.
  `FreeLook` turns the head and walks over the same yaw, pitch and target.

- **An overlay that sits on the surface, and a skeleton on screen.**
  `MeshOverlay` draws edges, vertex handles and a face wash in three batches
  and three draws whatever is in them, with handles and the nudge toward the
  eye sized in pixels. Design colours are converted on the way in, because the
  overlay is encoded inside the scene pass and the composite encodes on the
  way out. `throughGeometry` writes into a second pass with no depth test at
  `throughOpacity`, for a gizmo whose pivot is inside the object.
  `DebugDrawOptions.skeletons` draws every skinned mesh's joints through
  `addSkeletonOverlay`: an octahedron per bone and a cross at each leaf.

- **Poses, skinning and IK without a scene.** `Pose` holds a hierarchy's local
  TRS in flat arrays, samples a clip, composes `worldMatrices` and
  `jointMatrices` by the formula `Skeleton.update` documents, and `writeTo`
  pushes it onto scene nodes. `SkinBlend` repeats the skinned vertex stage on
  the CPU. `TwoBoneIk` solves from the chain's current bend toward a target
  and a pole, and `FabrikIk` a chain of any length; a sign error in
  `TwoBoneIk.solve` for a chain bent at rest was fixed with a test on a chain
  bent 90 degrees. `AnimationPlayer.rootMotionDelta` reads the
  `flutter3dRootMotion` extra of a clip, across the wrap. A layer can be
  `AnimationBlend.additive` over a clip whose `AnimationClip.referenceTime`
  names its rest frame; a clip without one gets the override path.

- **Picking, screen space and vertices overwritten in place.** `Raycaster`
  tests a skinned mesh where its pose puts it, through `PosedMesh`, and
  `Raycaster.posed` turns that off; the early box rejection uses the posed box,
  and weights that do not sum to one are renormalised. `TriangleBvh` in the geometry library is new: a tree over one
  mesh's triangles, in typed arrays, with `raycast`, `refit`, and
  `forEachInAabb` and `forEachInFrustum`, which report by a triangle's box and
  so may report a few extra. `screenBoundsOfBox` projects a world box to
  a rectangle on the glass, and answers the whole viewport for a box the eye
  is inside. `DeviceMesh.overwriteVertices(device, firstVertex, vertexBytes)`
  writes into a live vertex buffer through `GraphicsDevice.overwriteGeometry`,
  grows `bounds` to cover the new positions and bumps `version`; the box only
  grows.

- **A panorama lights the scene.** `readHdr` decodes Radiance `.hdr` in both
  scanline encodings to floats and `hdrSizeOf` reads the header alone.
  `EnvironmentMap.equirectToCubeFaces` cuts six faces from a 2:1 panorama and
  `EnvironmentMap.fromPanorama` uploads and prefilters them. The cube is eight
  bits a channel, so a sun far brighter than its sky clamps to white.

- **A model is written as well as read.** `GltfWriter` writes a self-contained
  GLB: geometry, materials and samplers, skins, animation channels in all
  three interpolations, morph targets with their names, lights through
  `KHR_lights_punctual`, cameras, `extras` on five kinds of object, and a Basis
  KTX2 image through `KHR_texture_basisu`. `compressGeometry: true` adds
  `KHR_mesh_quantization`, vertex cache reordering and
  `EXT_meshopt_compression`, which the reader decodes too; with the index
  codec's edge history the measured fixture is 3.60 times smaller, and the
  output was checked against meshoptimizer 1.2.0's own decoder. `StlWriter`
  writes binary or ASCII, `ObjWriter` bakes each surface's world matrix,
  and `UsdzWriter` writes geometry only, one `Mesh` prim per surface, in an
  archive macOS identifies as USDZ. Every writer has `warnings` naming what
  its format cannot carry. `exportToGlb`, `exportToObj`, `exportToStl` and
  `exportToF3d` answer an `ExportReport` with the files, the warnings and the
  differences `compareModelDocuments` found on reading the file back, morph
  targets included. `validateGltfExport` checks each accessor's declared
  bounds against its data. `ModelWriter`, `modelWriterNamed` and
  `encodeModelInIsolate` with a `ModelWriteRequest` are the same from above.

- **STL is read, and a document holds more of its file.** `StlLoader` reads
  both dialects and tells them apart by the file's size arithmetic, since a
  binary header often begins with `solid`; its document has a node for its
  surface, which it did not at first. `ModelFormat.stl`, `sniffModelFormat`
  and `recognizedModelFormat` know it. `ModelDocument` gained `lights`,
  `cameras`, an `asset` of type `DocumentAsset` and `extras`; `ModelSurface`
  gained `meshName` and `authoredAttributes`, the attributes read from real
  data; `EncodedImage` gained `sourceUri`; `TextureSampling` gained `mipLinear`
  with `toGltfFilters()`; and `ModelNode.lods` holds `ModelLod` levels, written
  to `.f3d` as section 21 and to glTF as `MSFT_lod`, the latter checked only
  against this package's own reader. Every new `.f3d` section is optional on
  read and `kF3dVersion` is still 1. `surfaceMaterialToJson` and
  `surfaceMaterialFromJson` are the one codec for a material's fields.

- **KTX2: supercompressed files open, and textures are encoded.**
  `Ktx2Texture.parse` unwraps Zstandard and ZLIB levels through a decompressor
  written here, `zstd.dart`, since every Dart zstd binds the C library and a
  web build cannot load one. Thirty structured and sixty fuzzed streams at
  levels 1 to 19 decode byte for byte, and the four bugs found on the way are
  in the commit for `gfx-78n`. `encodeBc1`, `encodeBc3`, `encodeEtc2Rgb8` and
  `encodeAstc4x4` encode, `buildMipChain` halves with a box filter, and
  `writeKtx2` writes the container. The ASTC encoder wrote a reserved block
  mode that ARM's astcenc decoded as magenta; it writes mode 0x53 now and is
  pinned to astcenc's output, with a worst channel error of 7 over a 64x64
  gradient (`gfx-88n`). `encodeUniversalBlocks` writes a 4x4 intermediate of
  twenty bytes a block, and `transcodeUniversal` turns it into BC1, BC3, ASTC
  4x4, ETC2 or RGBA8; `uploadEncodedImage` picks the `UniversalTarget` from
  what the device samples. Against encoding directly it costs ASTC nothing,
  BC1 0.6 dB and ETC2 0.9 dB, and ETC2 takes about a second per 1024x1024
  level because that leg decodes and re-encodes (`gfx-83n`).

- **Images without `dart:ui`.** A PNG decoder and encoder, a baseline JPEG
  decoder, DEFLATE and inflate are in the formats library, `decodeImagePure`
  wraps the two decoders in the `ImageDecoder` shape, and `sniffImageMimeType`
  names PNG, JPEG, KTX2 and WebP from their first bytes.

- **A UASTC KTX2 opens (`gfx-78n`).** What `toktx --uastc`,
  `gltf-transform uastc` and `basisu -uastc` write was refused by name — and
  by guess, since any undefined `vkFormat` outside Basis-LZ was taken to be
  one. `Ktx2Texture.parse` now
  reads the data format descriptor's colour model to learn *which* Basis
  Universal a file holds instead of inferring it from the supercompression
  scheme, and unpacks UASTC LDR 4×4 — all nineteen modes — to RGBA8 in
  `uastc_decoder.dart`, through the same Zstandard and ZLIB unwrapping the plain
  formats use, since a current encoder Zstandard-compresses UASTC unless told
  not to. Unpacked rather than repacked to BC7 or ASTC: every file opens on
  every device, at four bytes a texel. A glTF that ships only a
  `KHR_texture_basisu` UASTC texture keeps it. UASTC HDR and the newer
  intermediate colour models are refused by name. Tables transcribed from the
  Basis Universal reference transcoder, and checked against it the only way
  worth having: files its own encoder wrote, chosen until every mode appears
  in them, compared **byte for byte** with its own RGBA32 output.

- **A Draco-compressed glTF opens (`gfx-82n`).** `KHR_draco_mesh_compression`
  was detected, warned about and skipped, so a compressed file opened as a
  model with holes in it — and since every such file names the extension as
  required, most were refused outright before that. `decodeDraco` now reads
  edgebreaker connectivity, which is what every encoder writes unless told
  otherwise, in both its standard and valence traversals; both attribute walks;
  and every prediction scheme a bitstream 2.2 encoder can choose — difference,
  parallelogram, constrained multi-parallelogram, portable texture coordinates
  and geometric normals. `GltfLoader` decodes the payload and puts its values
  behind the primitive's own accessors through the new
  `GltfAccessorReader.supplyDecoded`, so morph targets, skinning and the writer
  read a compressed primitive as they read any other; joints stay the integers
  they were stored as. A payload that does not decode costs that primitive, and
  the warning carries the decoder's reason. Point clouds, bitstreams before
  2.2, the predictive traversal and the two retired prediction schemes are
  refused by name. Checked against `gltf-transform draco` at its default speed
  and at speed zero — which are nearly disjoint sets of code paths — on a
  thousand-face mesh with UV seams and on a skinned one, triangle for triangle
  against the uncompressed originals. **One bug in what was already there,
  found by that comparison**: the rANS end-of-stream check compared the state
  without first pulling in the bytes the encoder shifted out before its first
  symbol, so a valid stream whose first symbol was rare was refused.
- **`KHR_texture_transform` can be honoured, in the coordinates.**
  `sharedTextureTransform` names the one transform every texture of a material
  asks for, and `withTextureTransform` gives a mesh with that transform applied
  to its texture coordinates, tangents turned and mirrored with them. That is
  the case an atlas export writes, and it needs no matrix at the sampler. The
  decoder still applies nothing, so a document written out again is the file
  that was read. Its warning changes: it no longer fires for every texture that
  names the extension, only for a material whose textures name different
  transforms, which one set of coordinates cannot satisfy. A file that lists
  the extension under `extensionsRequired` is still refused.
- **A morph-target warning names its primitive.** The three warnings the glTF
  loader adds when it drops a morph target had their interpolations escaped,
  so each said, literally, `$label has ${targets.length} morph target(s)`.
  Nothing failed because nothing reads a warning but a person.
- **What it depends on, and what the archive carries.** `flutter3d_hardware` at
  `^0.7.0` and `vector_math`. `package:flutter3d_core/geometry.dart` and
  `formats.dart` import neither the renderer nor a device. The archive carries
  `skills/flutter3d-core-geometry-meshes/` and
  `skills/flutter3d-core-formats-reading-models/` for a coding agent, installed
  with `dart run skills@ get`.

## 0.1.0

- **The rendering core leaves `flutter3d` (`mcp-03n`).** Scene graph, render
  list, passes, materials and animation move here with no Flutter SDK
  behind them; `flutter3d` re-exports this package and keeps `rootBundle`,
  `dart:ui` and the widgets for its own thin shell.
