## 1.0.0-rc.4

- **`ext.flutter3d.render.memory` answers `counters` too**: what the
  renderer's bounded caches hold and let go — `anisotropicSamplers`,
  `anisotropicSamplersReleased`, `captureImagesOverBudget` — as
  `MemoryReport.counters` names them.
- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.
- **On Windows `platformDevices` tries wgpu first**, then Impeller, then
  the software rasteriser; rc.3 tried Impeller first. wgpu-native is the
  path the engine stands behind on Windows (SUPPORT.md). Linux keeps
  Impeller, then wgpu, then the software rasteriser.
- **On the desktops `platformDevices` adds the wgpu compute sidecar**, so
  a frame drawn on Impeller on a Flutter stable, which has no compute pass,
  runs its kernels on the GPU beside it before the CPU; until now an
  application added it itself (`registerWgpuSidecar`) and without it
  every kernel ran on the CPU. Android and iOS compute on the CPU there,
  as before. A Mac under `flutter test` now gets the Mac's registry rather
  than Android's.
- **In the browser `platformDevices` adds the CPU compute executor**, so a
  frame drawn on WebGL2, which has no compute shaders, runs its compute
  steps in Dart instead of reporting them unsupported, and a `bitExact`
  step on WebGPU has the exact executor it needs. A build that runs no
  compute, or only on WebGPU, leaves it out with
  `--dart-define=FLUTTER3D_CPU_COMPUTE=false`.
- **`ViewSettings.pacing`** sets the view's `Renderer.pacing` before each
  frame: the frames in flight, whether a frame is held while the GPU is
  behind, and the pipeline-stall threshold. A phone's game asks for two
  frames in flight beside its frame-rate cap instead of reaching into
  `Flutter3dEngine.renderer` from `onCreated`. Null, the default, leaves
  the renderer's own pacing alone, so a renderer shared through a
  `Flutter3dScope` keeps what its owner set. `copyWith` takes `pacing`
  and `clearPacing`, and the settings compare by it.
- **A view that opens no device says why each backend was rejected**:
  `Flutter3dViewFailure.deviceReport` is the registry's `DeviceReport`,
  every candidate with its reasons, for an `errorBuilder`'s diagnostics;
  the view's log line names them too, and `openDevice` prints them in one
  line before it rethrows, for a tester to paste into a support report.

## 1.0.0-rc.3

- **A level's colliders are one setting away.** A level loaded with a
  renderer (`LevelLoader.load(renderer:)`, `build(renderer:)`) attaches a
  `CollisionOverlay` to it, which draws the colliders and the last step's
  contacts whenever `RenderSettings.debug` turns
  `DebugDrawSettings.colliders` or `contacts` on, and nothing otherwise.
  `LoadedLevel.showColliders(renderer, dynamics:)` hands it the dynamics a
  game adds, for turned bodies and contacts; `dispose` takes it off.
  `CollisionOverlay.attach(renderer)` does the same for any collision
  world. Tested on `DartPhysics` and Rapier.
- **`Light3D.point` and `Light3D.lamp` take a `radius`**, the bulb's size
  in metres (`LightNode.radius`), and `Light3D` its default constructor's.
- **Anchored widgets draw over a bare `Flutter3dView` too.**
  `AnchorLayer3D(scene:, camera:, children:)` laid over the view gives
  each `Anchored3D` in it the scene and camera a `Scene3D` would, and the
  same projection, occlusion, clamping and leaders place it; until now an
  anchored widget drew only under a `Scene3D`. `occluded:` takes an
  `AnchorOcclusionProbe` (the eye, the point and the node followed, in the
  scene's space) and answers in place of the ray, for a game whose walls
  are its collision world rather than meshes a ray meets.
- **A hidden anchored widget leaves the semantics tree.** An `Anchored3D`
  child behind the camera, behind a wall or off the view was neither
  painted nor hit, but a screen reader still found it where it last
  showed; under a `Scene3D` and an `AnchorLayer3D` alike, only the
  children painted this frame are in the tree now, at the place they
  were painted.
- **A software device draws in a browser too.** The web registry
  `platformDevices()` presents a `CpuDevice` a page hands a view (a
  replay, a test, a fallback of its own); it threw "no presenter added for
  CpuDevice" there, and the reef's and the valley's replays never opened
  in Chrome. The browser still never opens the software rasteriser itself.
- **Breaking: `XrCapability.values` gains `hitTest`,** at the end, after
  `cylinderLayers`. Every capability before keeps its name and its place;
  `XrCapability` is an open set, so a `switch` over it has a default
  already, and one that lists every value by hand adds `hitTest`.
- **The parity probe asks its reference with a request.**
  `probeParity(reference:)` takes a `GraphicsDevice Function(
  ParityReferenceRequest request)`, the frame's `width` and `height` as
  fields, where it took two bare ints, so the probe can ask for a format
  or a colour space later without another signature.
- **A backend is a `BackendId` wherever this release names one.**
  `HotSwap.registerMaterialSource(backend:)`,
  `MaterialSourceCompileRequest.backend` and `ParityReport.backend` take
  and answer the id `GraphicsDevice.backendId` gives, not free text;
  `ParityReport.backendName` keeps the name a person reads ("WebGL2"),
  and the report's summary and bundle write both. `Flutter3dScopeData`
  gains `backendChoice`, why its device is the one it is as values
  (`BackendChoice.of`), beside the lines of `backendRefusals`.
- **A view of several panes answers a tap in the pane tapped.** With
  `ViewSettings.views` (a split screen, an editor's plan beside its
  perspective) `Flutter3dView.onTap` and `Flutter3dEngine.hitTest` cast
  through the camera of the view whose viewport holds the point, within
  its rectangle and through its layers; they cast through the engine's
  camera across the whole view before, whatever pane was tapped.
- **A saved view and a navigation cube drive the orbit widget and the
  product viewer.** `OrbitCamera3DController.pose` reads where the orbit
  stands as an `OrbitPose` and `flyToPose` flies there on one ease, kept
  drawn under a view that draws on request until it lands. The viewer kit's
  `ViewBookmark.capture(pose: controller.pose)`, `controller.flyToPose(
  bookmark.pose)` and `NavCubeView.poseFrom(controller.pose)` work on an
  `OrbitCamera3D` and on `ModelViewer3DController.orbit` alike.
- **Run-time materials draw on the wgpu device.** Off the web,
  `Flutter3dView` hands the run-time shaders of a wgpu device the
  engine's WGSL host and full-screen location, read off the table the
  device was opened over, so a data plugin's material draws there as it
  does on WebGPU.
- **The wgpu drawing device is opened over the browser's table.** Both
  WebGPU devices read `flutter3d_shaders`' one model of the section, so
  the engine's WGSL is handed to the native device as it is, where it was
  copied field by field into a second model.
- **A device under `ValidatingDevice` or a recorder is shown.** The
  platform's presenters read `device.presented`, so `presentFrame` shows a
  wrapped device as the backend it wraps, and the wgpu presenter is keyed
  on the device's `WgpuAdapterExtension` rather than its class. The VM
  service's frame capture reads float targets from a wrapped CPU device
  too.
- **A view on the wgpu drawing device builds its plugins' materials.** The
  view's run-time shaders read the host stage and the full-screen location
  off the stages the wgpu device was opened over, as a browser's do off
  WebGPU's, so a data plugin's materials and render steps draw on Linux
  and Windows instead of being switched off.

- **`xrDevices()` draws a headset's frame on wgpu where wgpu has
  multiview.** It is `platformDevices()` with the wgpu drawing device
  tried first, and refused unless it lists `DeviceFeature.multiview`, so an
  OpenXR session built with `flutter3d_wgpu`'s `multiview` user define
  draws both eyes in one scene pass, and every other build opens the
  platform's own backends as before. In the browser it is
  `platformDevices()`.
- **The fallback banner names the backend and speaks to a browser.** It
  named the drawing device by `runtimeType`, which a release web build
  minifies, so a WebGL2 page read "Drawing with minified:mz", and it told
  the browser's user to switch Impeller on in Info.plist. It now names the
  device by `backendName` ("WebGL2"), and on the web says the browser did
  not give the page WebGPU and where to get it, from the new
  `Flutter3dAppLocalizations.drawingWithFallbackInBrowser`. The view's log
  lines name the backend the same way.
- **A WebGPU page no longer carries WebGPU's shaders twice.** The view's
  run-time shaders took the host stage a material is spliced into from the
  table `flutter3d_webgpu` was compiled with, so every WebGPU build shipped
  that table in `main.dart.js` beside the project's shader bundle the
  device actually opens over. They take the device's own stages now
  (`device.extension<WebGpuEngineStages>()`), the table stays a deferred
  part the device loads only without a bundle, and the example's
  `main.dart.js` goes from 2,491,954 to 1,262,889 bytes gzipped.
- **In a browser the warm-up waits for the first frame to be seen.** It
  started from the first laid-out frame's post-frame callback, which in a
  browser runs before the frame is composited, so its first slice delayed
  the first frame. On the web it now starts once the frame that drew the
  scene has finished and the next has begun; natively it starts as before.
- **A WebGL2-only build no longer carries WebGPU's shaders.** The view's
  run-time shaders reached WebGPU's material host under a test of the
  opened backend alone, which dart2js cannot fold, so a build made with
  `FLUTTER3D_WEBGPU=false` shipped the whole WGSL table. They now test the
  define first, as the backend registry does: the example's
  `main.dart.js` in that build goes from 2,488,795 to 1,220,621 bytes
  gzipped.
- **A view hands its quality controller the device's heat.**
  `ViewSettings.quality` takes an `AdaptiveQuality`: each frame is drawn
  at its `apply`, and each frame drawn goes back to its `recordFrame` with
  its time (the passes' GPU time where every pass was measured, else
  `cpuMicros`), its passes, and `DeviceReading.thermalPressure` from
  `DeviceReadings.instance`, so a warming phone steps down before it is
  throttled. Null, the default, draws the settings as they are and never
  reads the device.
- **A strip light and a round softbox are widgets.** `Light3D.area` and
  `Light3D` take `areaShape`, so an area light is a tube `width` long and
  `height` across or a disc as well as a rectangle; null keeps the
  rectangle.
- **GPU, memory and network panels for the inspector.** `ProfilePanels`
  keeps the last frames a view hands it (`onFrame: panels.recordFrame`,
  or `record(ProfileFrame)`) and the `NetworkSample`s a game's transport
  records, and answers each panel over them: every pass's CPU and GPU
  time (mean, 95th percentile, worst) with its draws, the renderer's
  memory sampled every `memoryEvery` frames by category with its peak,
  and bytes and messages each way per second with the round trip and the
  transport's own counters. `registerProfileExtensions` puts them on the
  VM service as `ext.flutter3d.render.gpuHistory`,
  `render.memoryHistory` and `net.history`.
- **A bare view holds a plugin's `requires` and `nativeApis` to its
  device.** `Flutter3dView` hands its loop the device it opened as a
  `PluginDevice`: the features by name, the limits by the keys
  `DeviceLimits` writes, and the native API where the backend says (the
  wgpu drawing device names its adapter's; Impeller, the software
  rasteriser and the browser say nothing, which every `nativeApis`
  accepts).
- **A browser's depth reaches the frame.** `WebXrSession` asks for
  `depth-sensing` on the CPU (floats, or sixteen-bit integers) when a
  request names `XrCapability.depthOcclusion`, and hands the first view's
  depth image to each frame as an `EnvironmentDepth` in metres, nought read
  as unmeasured and `normDepthBufferFromNormView` as `fromView`. Depth is
  offered in `immersive-ar` only.
- **An AR session that asks for depth occlusion is occluded by it.**
  `XrDriver` adds `environmentOcclusion` with the depth node when the
  session offers `XrCapability.depthOcclusion` and the request names it,
  so the room's depth hides the scene behind it with no node of the
  application's own.
- **A view's time is the time its materials read.** `Flutter3dView` hands
  the renderer what its `TimeSource` answered, summed since the view
  began, as the frame's `MaterialTime`, so a world slowed, stepped by hand
  or replayed from a log draws its version 5 materials at the world's
  time.
- **A label is set by the platform's text engine.**
  `FlutterTextRasterizer` is the `TextRasterizer` a `TextAtlas` takes in an
  app: the run laid out and drawn by `dart:ui` with the app's fonts,
  shaped and ordered for right-to-left text, broken only at newlines, and
  read back as coverage. It answers asynchronously, so labels come from
  `TextNode.load` and `TextNode.setText`.
- **A browser video plays into a `VideoTexture` on the GPU.**
  `VideoTexture.writePlatformImage(video)` copies an `HTMLVideoElement`'s
  current frame into the texture through the device's
  `PlatformTextures.overwriteFromPlatformImage` (WebGL2 and WebGPU), and
  `copiesPlatformImage` says whether the device takes that image: of its
  type and of a kind the device lists, since on the web every DOM image
  is the same `JSObject` at run time.
  Where the device writes textures in their own format, the texture is
  now made with `createTexture`, so a copy or a pass can land in it.
- **A YUV frame converts on the GPU.** `VideoTexture(renderer:)` uploads
  a frame's luma and chroma planes as they are (a three-plane frame's U
  and V interleaved on the way) and draws them into the texture through
  the renderer's `VideoPlanes` stage, by the equation and range the host
  conversion uses, where the device writes textures in their own format
  and samples the plane formats; `convertsOnGpu` says whether it does.
  Without a renderer, or on WebGL2, frames convert on the host as before.
- **A product viewer can show the studio it lights the model with.**
  `ModelViewer3D(showsEnvironment: true)` draws its `environment` behind
  the model in place of `clearColor`, turned as its light is, in the view
  and in a still. Off by default.
- **The collision world draws over the scene.** `CollisionOverlay(world,
  dynamics:)`, handed to `Renderer.addDebugLines`, draws every collider as
  its shape where the physics holds it, turned with its body and coloured
  by what it is, and the last step's contacts as a cross and a normal;
  `colliders` and `contacts` switch either off. It reads and changes
  nothing, and stays on the scene when either origin shifts.
- **A running scene can be inspected and tuned from outside.**
  `registerSceneExtensions(scene)` puts `ext.flutter3d.scene.tree`,
  `scene.node` and `scene.set` on the VM service: the tree with a path
  for every node, one node's transform, layers and its mesh's or light's
  properties, and a write of any of them, all or nothing.
  `registerRenderExtensions(scene:)` registers them with its scene. The
  answers are `sceneTree`, `sceneNode` and `sceneSet`, plain functions of
  a scene and the parameters, with `sceneWritable` listing what is
  written.
- **A headset's poses reach a simulation placed apart.** Under
  `SimulationPlacement.isolate`, each XR frame's poses, planes and meshes
  go to the isolate's loop before the seconds that step it (and to the
  loop built beside the view where no isolate can be spawned), not only to
  the view's own loop.
- **A headset's frame is drawn at the headset's size.** While an
  immersive session runs, `Flutter3dView` draws its frame as large as the
  swapchain's views side by side (`XrDriver.frameSize`), whatever the
  widget's size, so the projection layer copies each eye whole instead of
  cropping or padding it. The driver's two views say which eye they are
  (`CameraViewSettings.eye`), so a pipeline's eye condition holds for them.
- **A tap goes through what a section cut away.** `Scene3D`'s taps, hovers,
  presses and drags, `Flutter3dView.onTap`, `Flutter3dEngine.hitTest` and
  `ModelViewer3D.onTap` cast with the view's `RenderSettings.clipping`, so a
  tap on the half a clip plane or box takes away reaches the part behind
  it, as the picture shows. Before, the cast hit the surface that was no
  longer drawn.
- **A widget in the scene keeps its colours.**
  `WidgetTexture(displayReferred:)` and its `material(texture)`, and
  `WidgetSurface(displayReferred:)`, off by default: the widget is drawn
  past the exposure, the tone curve and the grade. `savePhoto` writes a
  `PhotoAlpha.glow` cut-out straight, as it does `keep`.
- **`openDevice` says what it passed over.** When the device it opened is
  not the first backend or adapter it tried, it prints one line with the
  choice and every refusal, with why (`drew on cpu (the software
  rasteriser); backends passed over: impeller: …`), and the same answer
  stays on the device as `BackendChoice.of(device)`.
- **Linux and Windows draw on the GPU without Impeller.** `platformDevices`
  adds `flutter3d_wgpu`'s drawing device there, tried after Impeller and
  before the software rasteriser: wgpu-native on Vulkan or Direct3D 12,
  compiling the same WGSL the browser's WebGPU backend draws with. Its
  frame is shown by copy (`WgpuFrame`, read back and decoded each build),
  which needs no runner code. The engine's lit frame through it matches
  the software rasteriser's at the pixel checked.
- **The device says how hot it is.** `DeviceReadings.instance.read()`
  answers a `DeviceReading`: the `ThermalState` (nominal, fair, serious,
  critical) on iOS, macOS and Android 11+, Android 12's ADPF `headroom`
  forecast ten seconds ahead, Low Power Mode on iOS and macOS, and
  `thermalPressure`, one number on the headroom's scale for a quality
  policy on every platform. Read through `dart:ffi` from what the process
  already loads, at most once a second; the web, Windows and Linux answer
  `DeviceReading.unknown`. `ScriptedDeviceReadings` is a test's.
- **A view can slow down while the device saves its battery.**
  `ViewSettings(lowPowerFrameRateCap:)` holds the view to that many frames
  a second, in whole refreshes, while Low Power Mode is on; the lower of it
  and `frameRateCap` wins. Off by default: a view that names no low-power
  cap never reads the device.
- **A frame is checked against the software reference.**
  `probeParity(renderer, ParityFrame(...))` draws the game's frame on its
  own renderer and again on the software rasteriser, from the same scene
  (its meshes and textures copied for the one render and pointed back
  after), and answers a `ParityReport`: both frames, a picture of where
  they part, the count, what could not be copied, and with `capture: true`
  the frame pass by pass. `toJson` is the bundle a bug report attaches
  (`f3d.parityReport`). `registerRenderExtensions(parityFrame:)` puts it
  on the VM service as `ext.flutter3d.render.parity`.
- **A `Model3D` animates without the game layer.** `time:` is a playhead
  a scrubber sets by rebuilding. `animationGraph:` plays the state
  machine the file keeps (or `animationMachine:` one given), with its
  parameters on a `Model3DController`. `onMarker:` hears a footstep.
  `rootMotion:` lets a walk move the model or hands its travel to a
  callback as a `RootMotionDelta` (the translation, the turn and the
  frame's seconds).
- **`Light3D.area`, and every light's own shadow** (`shadow:`).
- **A model widget says how far its load has come.**
  `Model3D(onLoadState:)`: loading, decoded, uploaded or failed, each an
  `AssetLoadTransition` keyed by the source with the state before, beside
  `onProgress`'s bytes.
- **Hot swap reaches sources, pipelines and levels, and runs on a file
  change.** `HotSwap.watch` (with `fileChanges` on a desktop) swaps once a
  burst of changes settles; an edited `.f3dmat` is compiled at run time
  where the backend compiles (`loadMaterial(readSource:)`), refused with
  the reason on Impeller; `loadPipeline` swaps an `f3d.pipeline`
  document, keeping the old one when the new will not apply;
  `registerLevel` rebuilds a level with the loop's state kept by its
  snapshot. A compiler of the game's own is handed a
  `MaterialSourceCompileRequest` (source, file, backend) and a rebuild a
  `LevelRebuildRequest` (bytes, file, loop). The report lists `compiled`, `pipelines` and `levels`, names
  every refusal, and `lastReport` (`ext.flutter3d.assets.swap` with
  `last=true`) keeps it for a tool.
- **A data plugin draws under a bare `Flutter3dView`.** With no
  `RuntimeShaders` among `PluginSettings.registries`, the view builds one
  for the device it opened. The software rasteriser needs nothing more.
  WebGL2 reads the engine's GLSL headers from `runtimeShaderHeadersAsset`.
  WebGPU in a browser splices into the engine's compiled stage. Impeller
  finds the stage the build hook compiled. Each is read through
  `readBundle`. An application's own still wins, and
  `Flutter3dEngine.runtimeShaders` says which is in use and why a
  material is off.
- **A product viewer is written as widgets.** `OrbitCamera3D(controller:)`
  takes an `OrbitCamera3DController` that frames a model, flies to a
  part, resets, pans and idles on a turntable that a drag stops, and
  `OrbitCamera3D` gains pitch and yaw limits. `Model3D` takes `asset:`,
  `variant:`, `parts:` (`Part3D`), `morphs:` and `shareMaterials:`.
  `onHover` and `onLongPress` join `onTap`, and `Scene3D(gestures:)` lets
  a part claim a drag, whose end (`Drag3DEnd`) carries the release
  velocity and whether the gesture was lost. `flyTo` takes a
  `WorldPosition`, as `target` answers one.
- **A label follows a node.** `Anchored3D` pins a Flutter widget over a
  point of the scene, hidden behind walls, optionally clamped, with a
  leader line.
- **A screen reader walks the scene.** `Scene3D(semantics: true)`
  announces each widget's `semanticsLabel` where it stands, refreshed as
  the camera moves.
- **A page of cards draws on one device.** `Flutter3dScope` holds one
  device, one renderer, a `ModelAssetCache` and one ticker with a shared
  cap; a `Flutter3dView` under it with default device settings borrows
  them, so twelve product cards are one device and one decoded model.
- **A bare view hears a tap.** `Flutter3dView(onTap:)` and
  `Flutter3dEngine.hitTest` cast into the scene a view built in
  `onCreated` holds.
- **A still can be a cut-out.** `savePhoto` and `capturePhotoImage` take
  `alpha: PhotoAlpha.keep`; the PNG keeps the transparent background.
- **One device shows in many views on the web.** The second live view on
  a device is no longer refused.
- **`Environment3D(source:, rotation:, intensity:)`**: the scene's
  environment as a widget. `EnvironmentSource.hdr`, `.bytes`, `.asset`,
  `.sky` and `.load`; a Radiance file is decoded off the frame and kept in
  floats where the device draws into mip levels. Turning or dimming it
  builds nothing; removing it gives the flat ambient back. It tells
  `onLoaded` with the cube and `onError` with an `Environment3DFailure`
  (the error, its stack and the source), as `Model3D` does.
- **`ShadowCatcher3D(size:, opacity:, color:)`**: a square that shows only
  the shadows on it, so a product over a transparent page stands on
  something.
- **`EnvironmentSource.model(document)`**: a file's own image-based
  light, its turn and strength on top of the widget's.
- **Four more questions a tool can ask a running game.**
  `ext.flutter3d.render.traceValues` names the first pass that wrote a
  NaN, an infinity or a value out of its range; `stalls` lists the
  first-draw pipeline stalls with their material and node; `reflect`
  answers what a stage takes, by `stage=` or a mesh `node=`; and
  `depthConflicts` names the pairs of nodes that fight in depth, seen from
  the scene's camera.
- **A product page is one widget.** `ModelViewer3D(source:)` reads a URL
  with nothing registered, a scheme the application registered, or an
  asset; frames the model on the orbit's controller, with limits and a
  turntable; shows a `placeholder` and its progress
  (`ModelViewerProgress`); pins `Hotspot3D`s to surface points
  (`ModelViewerTap.point`) an `onTap` hands it; takes `variant`,
  `parts` and a `ViewerEnvironment` preset; captures a still
  (`ModelViewer3DController.capture`); and opens Quick Look or Scene Viewer
  through `ViewerAr`, from an app or a web page, handing a launcher a
  `ViewerArLaunch` and an `arButtonBuilder` a `ViewerArButton`, each
  naming its `ViewerArRoute`. In a list it yields: a
  vertical drag scrolls, the turntable holds while the page moves, and the
  wheel scrolls rather than zooms. Under a `Flutter3dScope` a page of
  viewers reads a model once. It speaks the package's words, not the
  web's: the `<model-viewer>` element's `src`, `alt`, `poster` and
  `background-color` are `source`, `semanticsLabel`, `placeholder` and
  `clearColor`, as on the other widgets.
- **A model reads over the network.** `NetworkAssetSource`, registered under
  a scheme of the application's choosing (`NetworkAssetSource.sourceFactory`),
  reads a file and the files beside it with progress, byte ranges, a
  cancel that aborts, and a `NetworkAssetCache` that revalidates by `ETag`.
- **A video or a camera on a surface.** `VideoTexture` is one texture a
  material keeps; `write(VideoFrame)` converts RGBA, BGRA, NV12, NV21 or
  three-plane YUV (with a camera's own strides, by BT.601, BT.709 or
  BT.2020, in either range) and overwrites it in place, dropping a frame
  that arrives while the last is still writing. Its colour space is
  recorded on the texture.
- **An XR session casts a ray into the room.** `XrSession.hitTest` takes
  an `XrHitTestRequest` (from the eyes straight ahead by default) and
  answers `XrHit`s nearest first, each a pose on the surface with its
  normal along +y and an `anchor` request for the spot. It sits on the
  base with a body that refuses `XrCapability.hitTest` by name, so a
  session written against rc.2 compiles and says it cannot look.
  `FakeXrSession` answers against the floor, or with what a test scripts.
- **A page enters XR through the browser.** `WebXrSession` is WebXR on
  both web backends: immersive VR in a headset's browser, immersive AR on
  a phone's, inline in a page. Call `begin` from the button's
  `onPressed` (a browser grants an immersive session only inside a
  gesture), and hand the session to `Flutter3dView(xr:)`. Its frames
  carry the views, the head, each controller's grip and aim and each
  hand's joints; an `xr-standard` gamepad's controls, and a tap or a
  pinch as the trigger; planes; `hitTest`; anchors (kept between sessions
  where the browser persists them); haptics where a gamepad vibrates.
  What it does not give yet (light, depth, scene meshes, eye gaze, quad
  and cylinder layers) is refused by name before the browser is asked.
  The picture reaches the browser's layer by a copy through the session's
  own WebGL2 context, shown in the browser's next frame: one frame late.
  Off the web the class compiles and refuses; `WebXrSession.isAvailable`
  says whether to offer the button.
- **`ModelViewer3D` lights its model with a photograph.**
  `ViewerEnvironment.source(EnvironmentSource, {intensity, rotation})`
  takes an `.hdr`, a panorama or a model file's own light, built through
  `Environment3D` at `ViewerEnvironment.sourceSize` (256) a face and kept
  in floats where the device can. `ViewerEnvironment.none` is told apart by
  its name (`isNone`), since a source has no `sky` either.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a view says when it draws and what it
shows.** `ViewSettings.continuous` is `frames`, a `FrameDemand` whose
default still draws every refresh, `Flutter3dEngine.requestFrame()`
asks for one frame, and `keepDrawing()` keeps the view drawing while
something moves. On the web the canvas follows the layout
(`DeviceSettings.canvasSize`) and one device shows in one view. Reduce
motion holds `Model3D` and `Particles3D` still. `capturePhotoImage` gives
a `ui.Image` on every device, `Material3D(extensions:)` reaches clear coat
and sheen, and `delegateFor` adds a language. `RenderView` is `CameraView`,
`onSceneCreated` is `onCreated`, and `tick` goes. `migrate` and
`dart fix` rewrite all of it.

- **Breaking: the view enforces a plugin's `backends`.** The loop's
  plugins are told the drawing device's `BackendId` whether or not the
  application handed a `RuntimeShaders`, where they were told nothing
  without one. A plugin whose manifest leaves the device out is installed
  switched off, with the reason, where an rc.1 view ran it; a data plugin
  that brings materials without a `RuntimeShaders` is refused by name,
  where it was skipped as if nothing were drawn.
- **Breaking: `SceneSurface.onFrame` is `onFrameDrawn`.** `onFrame` was
  handed the engine's `EngineFrame` on a view and a surface's `FrameInfo`
  on the surface: one name, two callbacks. The surface's keeps its
  `FrameInfo` under its own name, and the one-shape rule now compares the
  types a callback is handed, in fields and named parameters alike.
  `dart fix` renames every use.
- **Breaking: `ViewSettings.render` is `ViewSettings.camera`.** The field
  named `render` held the view's `CameraViewSettings`, and the one named
  `settings` the frame's `RenderSettings`, so each read as the other. The
  view's own settings are `camera` now, in the constructor and `copyWith`
  too, and the doc says which wins: `camera.settings`, when given,
  overrides `settings` for the view it belongs to. `dart fix` renames
  every use.
- **The software backend answers a material's debug twin.**
  `materialLanguageCompiler` builds `<name>Debug` as the material's own
  stage, the views a branch there as they always were.

- **Breaking: when a view draws is a `FrameDemand`.** `ViewSettings`'s
  `continuous` bool is `frames`, an open class a minor may add policies to:
  `FrameDemand.continuous`, the default, draws every refresh, and
  `FrameDemand.onRequest` draws when the view is built again or when the
  new `Flutter3dEngine.requestFrame()` is called, so an orbit or a loader
  asks for a frame without rebuilding the widget. The migration writes
  `continuous: x` as `frames: x ? FrameDemand.continuous :
  FrameDemand.onRequest`.
- **What moves keeps a view drawing on request awake.**
  `Flutter3dEngine.keepDrawing()` returns a `Registration`; while any is
  live the view draws and steps every refresh as `continuous` does, and
  when the last is cancelled it draws once more and waits again. Under
  `onRequest` nothing was stepped, so an orbit's fling never slowed, a
  clip stood still and a dragged camera moved without a frame to show it.
  `OrbitCamera3D` now holds while a finger is on it and while a fling
  spins down (`holdsFrames: false` only asks for frames), a scroll asks
  for one, a `Model3D` asks when its model lands and holds while its clip
  plays, and `Particles3D` holds while particles are in the air.
- **A web view's frame and canvas follow the layout.** `DeviceSettings`
  takes a `canvasSize`: `CanvasSize.layout()`, the default, draws at the
  layout's size times the pixel ratio (capped by `maxPixels` where given),
  and `CanvasSize.fixed(width, height)` holds a size of the application's.
  The WebGL2 canvas stayed at the 1280×720 the device was opened at, so a
  large window showed a stretched 720p frame.
- **Reduce motion is honoured.** `Model3D`'s clip and `Particles3D` hold
  still while `MediaQuery.disableAnimations` is set;
  `respectReduceMotion: false` plays motion that carries meaning.
- **A model that loaded in part says so.** `Model3D` writes what its load
  gave up (a glTF line primitive dropped, a texture that would not upload)
  to the view's log as warnings, where it said nothing.
- **A web device shows in one view.** A second live `Flutter3dView` on a
  device another one shows is refused with a `DeviceUnavailableException`
  on the web, where it took the canvas and left the first view blank.
  Natively two views may share a device, a renderer and a scene.
- **`Material3D` takes the layers beyond metal-rough.** `extensions:`
  writes a `MaterialExtensions` (clear coat, sheen, transmission and the
  rest) into its material on every build, as the other fields are written;
  a lacquered panel under `LightingModel.pbrLayered` no longer needs
  `onCreated` to reach them.
- **A still comes back as a `ui.Image` on every device.**
  `capturePhotoImage` draws through `capturePhoto`, gathers its rows and
  decodes them once: a thumbnail grid or a sticker picker on the CPU or
  WebGPU device too, where a device's own frame image is Impeller's alone.
- **A language the engine does not ship is one table and one call.**
  `Flutter3dAppLocalizations.delegateFor({'de': GermanTable()})` speaks
  the app's subclasses for their languages and the engine's English or
  Russian for the rest; an app wrote its own delegate for that. The class
  doc shows the subclass.
- **Breaking: a view's failure is built as Flutter builds one.**
  `ViewSettings.failure` was a `Widget Function(Object)`, with no context
  for a theme and no stack, beside `Model3D.errorBuilder`'s
  `(BuildContext, Model3DFailure)`. It is `ViewSettings.errorBuilder`, a
  `Widget Function(BuildContext, Flutter3dViewFailure)`: the error, where
  it was thrown, and why each backend tried first refused.
  `copyWith(clearFailure:)` is `clearErrorBuilder`. The migration wraps an
  old builder.
- **A panel is sent only as a layer the runtime composes.** `XrDriver`
  sends a quad panel when the session reports `quadLayers` and a cylinder
  when it reports `cylinderLayers`, and draws neither otherwise; it sent
  every panel whatever the session said, and a runtime without the layer
  kind got a layer it could not show.
- **A data plugin's materials and render steps install under
  `Flutter3dView` when the application hands run-time shaders.** With a
  `RuntimeShaders` among `PluginSettings.registries`, the loop names its
  backend, where it named none and every data plugin's render sections
  said "this engine draws nothing". `readPluginStage` reads the stage the
  build hook compiled for a plugin (`acme__Pulse`), for
  `RuntimeShaders(prebuilt: readPluginStage)` on Impeller. The view builds
  its own run-time shaders in a later release.
- **A refusal the device makes late reaches the app.** `Flutter3dView`
  listens on its device's `errors`: the first refusal of each operation (a
  stage WebGPU would not compile, a pipeline it found invalid) is logged as
  an error and, in a debug build, reported through
  `FlutterError.reportError`. Since `beginFrame` stopped throwing them it
  showed nowhere in a running app.
- **Breaking: `Flutter3dEngine.followOrigin(particles)` is
  `carryWithOrigin(particles)`.** The engine holds the origin and carries
  the particles with it; `followOrigin` is said by a thing that follows a
  holder (`particles.followOrigin(scene)`), so one name no longer points
  both ways. `dart fix` renames the calls.
- **The stores a test needs are in memory.** `MemoryBinaryStorage` stands
  in for a `BinaryStorage` and keeps a copy of what it is handed, as a disk
  does, so a reused buffer cannot change a save; `refusal` makes a write
  throw the `StorageException` a full disk throws. `MemoryPhotoShelf` keeps
  a picture once it is closed, nothing of one abandoned, and answers a
  refusal rather than throwing. Both are tested beside the real stores.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `XrView`, `XrView.fov`. The same values under the one
  name; serialized keys are unchanged, and `dart fix` renames the calls, the
  arguments and the overrides.
- **Breaking: `XrDriver.dispose` is `close`.** `dispose()` is synchronous,
  as Flutter's is, and an end that has to be waited for is `Future<void>
  close()`: a `Future` from `dispose` was left unawaited by every caller
  that wrote it in a widget's own `dispose`. `dart fix` renames the calls
  and the overrides.
- **`SceneSurface.onBeforeFrame` is `onBeforeDraw`.** A surface's hook
  before each draw is handed nothing; `onBeforeFrame` is the views' and is
  handed the engine's frame, so one name had two types.
- **The app shows the whole input-tape triple.** `InputTape` and
  `InputTapePlayback` are exported beside `InputTapeRecorder`, so the two
  imports of the quickstart can play back what they record.
- **Breaking: a time in a `double` says seconds in its name.**
  `FakeXrSession.period` is `FakeXrSession.periodSeconds`,
  `FakeXrSession.startTime` is `FakeXrSession.startSeconds`,
  `FrameClock.elapsed` is `FrameClock.elapsedSeconds`,
  `XrFrame.predictedDisplayPeriod` is
  `XrFrame.predictedDisplayPeriodSeconds` and `XrFrame.predictedDisplayTime`
  is `XrFrame.predictedDisplaySeconds`; the value and its unit are what they
  were. `dart fix` carries each rename out.
- **Breaking: `tick` goes.** `step` is the fixed simulation step, `update`
  the variable frame and `advance` playback: `FrameClock.tick` is
  `FrameClock.nextFrameSeconds` and `WidgetSurface.tick` is
  `WidgetSurface.update`. `dart fix` renames the calls and the overrides.
- **A context that comes back keeps its renderer.** On
  `DeviceLoss.restored` the view calls `Renderer.recoverFromLoss` on the
  renderer it has instead of making a new one over the device; a device
  lost for good still gets a new device and a new renderer. The plugins
  are switched off and on as before, and a resource that cannot be made
  again is logged by name.
- **`ext.flutter3d.render.graph`.** The running game's last frame graph,
  as a `FrameGraphSnapshot`'s JSON and its Mermaid text, culled and skipped
  passes included. It takes no capture.
- **A widget surface skips the CPU round trip where the device can.**
  `WidgetTexture.draw` and `WidgetSurface.tick` read the rasterised image
  back with `toByteData` and uploaded it again on every backend; on
  Impeller they now hand it to the device's `PlatformTextures<ui.Image>`
  and sample the image's own texture, and copy only where the device takes
  no platform image or refuses this one.
- **A lit-model plugin draws by being installed.** `Flutter3dView` loads,
  for every lighting model a plugin registers, the stages the build hook
  compiled for it into the project (`pluginMaterialAssetFor`) and hands
  them to the renderer in front of whatever the plugin loaded itself, again
  after a frame that switches plugins; `PluginSettings.readBundle` (new)
  stands in for the asset bundle.
- **The view has a `Decoders`, and its loads read through it.**
  `Flutter3dEngine.decoders` (new) is the registry the loop's plugins add
  their formats, schemes and image codecs to — the one among
  `PluginSettings.registries`, or the view's own — and `Model3D`,
  `LevelLoader.load`/`build` (`lightingModels:`, `codecs:`),
  `ModelVisuals`, `HotSwap.loadModel` and `HotSwap.loadTexture` hand the
  readers what the plugins brought.
- **Breaking: `RenderView` is `CameraView`.** `Flutter3dEngine`,
  `LoadedLevel`, `SceneSurface`, `ViewSettings` and `XrDriver` changed with
  it. `package:flutter/rendering.dart` exports a `RenderView` too, the root
  of a render tree, so a file importing both had to hide one.
  `RenderViewSettings` is `CameraViewSettings` and `FrameView.ofRenderView`
  is `FrameView.ofCameraView`; `dart fix` renames them.
- **Breaking: `Scene3D(onSceneCreated:)` is `onCreated`.** `Scene3D`: every
  widget of the engine's names its creation callback `onCreated`, as
  `Flutter3dView` does; it is still handed the scene's controller. `dart
  fix` renames the argument.

## 1.0.0-rc.1

- **The facade exports the stock implementations of what it exports**:
  the particle emitters and affectors with their curves and gradients,
  `ManualTime`, `LogTime`, `IsolateSimulation`, `ContactEvent` and the
  collision masks (`CollisionLayers`, `Layers`).
- **The software device's material stages live in `software.dart`**
  (new library). `MaterialProgramStage`, `MaterialVertexStage` and
  `MaterialFullscreenStage` left the main barrel, and with them the
  seven `flutter3d_cpu` stage types it re-exported to name them
  (`CpuFragmentShader`, `CpuVertexShaderByIndex`, `ShaderBindings`,
  `FragmentContext`, `BoundTexture`, `CpuTexture`, `CpuStorageTexture`):
  the rasterizer's stage interface is no longer part of every
  application's import. `openDevice` builds the stages on its own; code
  that names one imports `package:flutter3d_app/software.dart`.
- **`materialComputeStage` is gone.** A material's `compute` stage is
  lowered to the kernel language (`lowerMaterialCompute` in
  `flutter3d_core`), which `CpuDevice` loads from a bundle's kernel
  section as it loads any kernel; the second evaluator of the same
  source went with it.
- **`LevelCollision`, `JsonLinearColorWriter` and `XrPoseInput` are
  exported** beside the level, the colour and the pose they extend, with
  `PlayerStart`.
- **The facade exports what its API names.** `ContactPhase`,
  `StepContact`, `GameEvent`, `LocalSimulation`, the level's issue and rule
  types, the XR plane and control readings and the others its exported
  signatures name only as a generic argument are exported here.
- **A model that will not load says so in the tree.** `Model3D` takes
  `onError` and `errorBuilder`, both handed a `Model3DFailure` (new: the
  error, its stack and the source); with neither, the failure goes to the
  view's `EngineLog` rather than the zone. `onProgress` hears the file
  arrive, and a `Model3D` gone while it loads calls its read off.
- **A plain `Light3D` shines in its own type's unit.** `intensity` is
  nullable and chosen by type when null: `sunIlluminance` lux for a
  directional light, `lampIntensity` candela for a point, `lampLumens`
  (new, 800) poured into its cone for a spot, where every type took
  15 000. `Light3D.spot` (new) takes `innerConeAngle` and
  `outerConeAngle`, and the plain constructor takes `innerConeAngle` too.
- **`LevelLoader.load` takes `read:`.** Every file the level reads is
  reported to its progress listener, and its cancel signal stops the load
  before the next file and before the build.
- **A tap on a `Mesh3D` or a `Model3D` hands a `Tap3D`.** `onTap` takes
  one `Tap3D` (new): the `hit` (a `HitResult` of its own), the
  `localPosition` on the scene widget, the pointer's `kind` and its
  `buttons`, so hover, drag and pressure can join it in a minor without a
  second callback.
- **A scene widget's `position` is a place in the world.** `Spatial3D`
  converts a root-level widget's position, and `Camera3D.target` and
  `OrbitCamera3D.target` wherever they hang, through `Scene.toScene` on
  every build, so a rebuild after the view shifted the origin near its
  camera leaves every node where it stood; a child's position stays its
  parent's space.
- **The software backend draws a material's new halves and light rows.**
  `MaterialVertexStage` takes `instanced` and `lightmapped`, and a `light`
  block that reads the light's row (version 3) is handed a plugin's light
  type on the CPU as on the GPU.
- **Breaking: `Material3D(parameters:)` takes a `MaterialParameters`**, the
  one shape a material's parameters have; `MaterialParameters.of(map)`
  takes the map of numbers it took before. A hot reload keeps the values a
  material's source still declares through `MaterialParameters.adopt`.
- **A view's callbacks take one object each.** `Flutter3dView.onFrame` and
  `onBeforeFrame` (and `Scene3D`'s) take an `EngineFrame` (new: the engine
  and the `FrameInfo`), `DeviceSettings.onDeviceLost` a `DeviceLostEvent`
  (new: the engine and the `DeviceLoss`), `SimulationPlacement.inline`'s
  `applyInput` a `SeatInput` (new: the seat and the input), and
  `XrDriver.drawPanel` an `XrPanelRequest` (new: the widget and its size),
  so a minor can hand any of them more without breaking a handler.
- **With `flutter3d`, the import a view needs.** `ParticleEffect`,
  `EngineLoop`, `TimeSource`, `WorldTiming`, `InputState`, `Level` and the
  other types the view, the scene widgets and the level loader name are
  exported here; the rest of the simulation is `flutter3d_game`'s.
- **Breaking: `VisibilityBatch` is a class**, built with
  `VisibilityBatch(node: …, bounds: …)`, so a batch can later say more.
- **Breaking: `BinaryStorage.write` throws where it answered `false`.** It
  returns `Future<void>` and throws a `StorageException` naming the
  document when the platform refused, as `Storage.write` does, so the two
  stores keep one failure contract and a refusal carries its reason.
  `FileBinaryStorage` and `IndexedDbBinaryStorage` throw it; an
  implementation of your own throws one where it returned `false`.
- **`HotSwap.clearMaterial` takes `name:` by name.**
- **`Scene3D` takes the view's groups, not a flat copy of them.**
  `device: DeviceSettings`, `view: ViewSettings`, `loop: LoopSettings`,
  `plugins: PluginSettings`, `xr`, focus, restoration, the log and the
  rest of `Flutter3dView`'s options are handed to the view underneath
  whole, so an option the view gains in a minor is a scene's too; the flat
  `device`, `presenter`, `settings`, `continuous`, `frameRateCap` and
  `placeholder` are gone into those groups. `onFrame` and `onBeforeFrame`
  take the engine and the frame, as the view's do, and what the scene made
  arrives in `onSceneCreated(Scene3DController)`, named apart from the
  view's `onCreated(Flutter3dEngine)` so one name never means two shapes.
  A device that will not open shows the view's failure, in the app's
  language, or `ViewSettings.failure`.
- **`Model3D.onTap` takes the hit alone, as `Mesh3D.onTap` does.** The
  part is `HitResult.node`; one object can carry more later, where two
  positionals could not.
- **The view's own loop runs the profile it is given.**
  `LoopSettings.profile` (deterministic by default) is the
  `SimulationProfile` of the loop `Flutter3dView` steps inline, so a
  laboratory runs `accurate` in the view without an isolate.
- **One session is the boundary to every XR runtime.** `XrSession` is what
  WebXR, OpenXR, ARKit, ARCore and visionOS each extend: open capabilities
  (`XrCapability`: immersive VR and AR, inline, hands, eye gaze,
  passthrough, anchors, planes, scene mesh, light estimation, depth
  occlusion, haptics, quad and cylinder layers) refused by name with
  `UnsupportedCapabilityException`, a lifecycle (`XrSessionState`),
  reference spaces (`XrSpace`), and frames (`XrFrame`) that carry the
  predicted display time, each view's pose and four angles, the tracked
  poses, the controllers and hands, the planes and meshes found, the
  room's light and its depth. A frame ends with layers (`XrProjectionLayer`,
  `XrQuadLayer`, `XrCylinderLayer`) drawn into a runtime's images
  (`XrSwapchain`); `XrPanel` shows a Flutter widget as a layer of its own,
  so text in a headset is composed once and stays crisp. `XrAnchor` keeps a
  point fixed to the room under a stable id, in a level as an `xr.anchor`
  entity and on the Earth through `GeoOrigin`, and `XrAnchor.placeIn` says
  where an outdoor anchor stands in a world whose `geoOrigin` is its site.
  Every hook takes one object,
  and every feature beyond the frame has a body that refuses it, so a
  runtime written against 1.0 compiles against every 1.x. The WebXR and
  OpenXR sessions arrive in rc.3.
- **`Flutter3dView(xr:)` drives a session.** `XrSettings` names the session,
  what it is asked for, the panels, the actions the controls drive and the
  light the room's main light drives. The runtime paces the frames: its
  display times are the loop's clock, its poses, planes and meshes enter
  the loop's input and the tape, its controls write the bound actions, the
  eyes are placed under the camera by its poses and angles, the room's
  measured light lights the scene, and what was drawn is copied into its
  image and handed back with the panels' layers (`XrDriver`). A session
  that will not start, or a device that copies no texture, is the view's
  error.
- **A runtime for tests.** `package:flutter3d_app/xr_testing.dart` holds
  `FakeXrSession`, which drives the whole contract with no headset, and
  `FakeXrSwapchain`.
- **A view's time comes from a source.** `Flutter3dView(time:)` and
  `Scene3D(time:)` take a `TimeSource` (`realTime`, the default; `scaled`,
  `log`, `manual`), and every frame drawn steps the loop, a simulation in an
  isolate, the models and particles by what the source answers
  (`FrameInfo.seconds`). The step stays fixed, so a laboratory at a tenth of
  real speed is as deterministic as at full; which refreshes are drawn is
  still the display's. The view never resets a source it was handed: a log
  goes on where it was when the ticker stops and starts again, and a paused
  view hands it nothing.
- **Widgets read what the simulation published.**
  `Flutter3dEngine.published` is a `ValueListenable<PublishedState>` that
  changes once a frame the view draws, wherever the simulation runs, and
  `ProbeBuilder` builds a gauge or a readout from one probe's reading in it
  (`PublishedState.probe`), inline and from an isolate alike.
- **`Binding3D` shows the simulation's components as the renderer's scene
  bindings say** (`Renderer.sceneBindings`, a plugin's or a data plugin's
  `bindings:`): a node per entity with a bound component, made by the
  binding's kind, placed at the entity's published position, blended
  between the last two steps under `linear` interpolation, drawn with the
  binding's material by id (`materials:`), its fields driving the node's own
  material parameters, and taken away or hidden as the binding's lifetime
  says.
- **A level's values for an older material are lifted on load.**
  `LevelLoader.load` and `build` take `programs:`, the material-language
  programs by name (`HotMaterials.programs`); a surface deferring to a
  `.fmat` drawn with one of them has its level's parameter values carried
  from the version the level wrote them for (`materialVersion`) to the
  program's own through its `updates` (`MaterialProgram.lift`). Values for
  a newer material, and for a parameter the program no longer has, are
  warnings in `LoadedLevel.issues`. The loader also hands `LevelScene` the
  collision world's catalogue, so a substance a level names by id is read
  from it.
- **`openDevice` is the sugar it looks like**: `(registry ??
  platformDevices()).open(width:, height:)` with the refusals printed and
  the registry remembered, now that every backend opens in that one shape.
- **Breaking: `platformDevices` returns a `DeviceRegistry<FramePresenter>`**,
  so a presenter added to it is a `FramePresenter` or is refused where it is
  added. `presentFrame` still takes any registry, and names the type of a
  presenter that is not a `FramePresenter` rather than failing a cast.
- **`Flutter3dView` takes its options in four groups.** `device:` is a
  `DeviceSettings` (the device or renderer to borrow, the registry to open
  from, the presenter, the loss callbacks, `fallbackBanner`), `view:` a
  `ViewSettings` (`settings`, `render` — the `RenderViewSettings` that was
  `viewOptions` —, `resolution`, `views`, `continuous`, `frameRateCap`,
  `placeholder`, `failure`, `warmUp`, `onWarmUpProgress`), `loop:` a
  `LoopSettings` (`timing`, `input`, `drainLook`, `originShift`,
  `simulation`) and `plugins:` a `PluginSettings` (`plugins`, `formats`,
  `registries`). Thirty-four named parameters were a constructor nobody
  read; each group is final and const with a full `copyWith`, so an option
  added later lands in one group with a default. The scene, the camera, the
  callbacks, focus, restoration and the log stay at the top.
  `Flutter3dView.defaultOriginShift` is `LoopSettings.defaultOriginShift`.
- **The simulation can run in an isolate of its own.**
  `LoopSettings(simulation: SimulationPlacement.isolate(factory))` builds the
  loop in a spawned isolate from a top-level factory (`SimulationFactory`),
  steps it by each frame's time and pauses it with the view; the game reads
  and submits through `Flutter3dEngine.simulation`, a `SimulationHandle`
  that is a `LocalSimulation` over the view's loop by default
  (`SimulationPlacement.inline`). On the web, where a package cannot spawn
  an isolate, the same factory's loop runs here, stepped the same way.
- **The view warms its pipelines up after the device opens.** Once it is
  laid out it calls `Renderer.warmUpInSlices` with its scene and size, a
  slice at a time between frames, so the first seconds of play do not stall
  on each material's first draw. `ViewSettings.warmUp` turns it off and
  `onWarmUpProgress` is told how far it got.
- **A view that draws on the CPU says so.** When the GPU backend would not
  start — Impeller off — and the software rasteriser draws instead, a
  banner over the picture says which backend draws and how to turn
  Impeller on, until it is closed. `DeviceSettings.fallbackBanner: false`
  turns it off; `Flutter3dEngine.backendRefusals` holds the reasons.
- **Each engine keeps an `EngineLog`.** `Flutter3dView.log` (or one of the
  view's own, `Flutter3dEngine.log`) is told the device opened, a backend
  that refused, a device lost or back, a failed warm-up; an error thrown
  by `onCreated`, `onBeforeFrame`, `onFrame` or the loop goes to its crash
  reporters (`EngineLog.onCrash`) before it reaches Flutter.

- **Breaking: the widgets are `final`.** `DidNotStart`, `LevelLoadFailed`,
  `LoadingScreen`, `MemoryPressureRelease`, `RendererFailure` and
  `SceneSurface`, `Flutter3dView`, and every widget of a `Scene3D` (`Scene3D`, `Node3D`,
  `Mesh3D`, `Model3D`, `Light3D`, `Camera3D`, `Material3D`, `Mirror3D`,
  `Decal3D`, `ReflectionProbe3D`, `Particles3D`, `Contributor3D`), are
  final classes, and `Spatial3D` is an `abstract base class`: a widget is
  composed, not subclassed, so a minor release may add a parameter without
  breaking a subclass. A class that extended one builds one instead.

- **`Mesh3D.onTap`, `Model3D.onTap` and `OrbitCamera3D`: a scene of
  widgets answers the hand.** A tap on a `Scene3D` is cast through the
  camera drawn through (`Raycaster`), and the nearest surface's handler is
  called with the `HitResult`; a model's is handed the part it landed on
  as well. A mesh in front that does not listen hides one behind that does.
  `OrbitCamera3D` orbits a target: a drag turns it, a pinch or a scroll
  moves it between `minDistance` and `maxDistance`, and a fling slows by
  `damping` per second (null stops dead). A scene listens for these
  gestures only while something answers them, so one inside a list takes
  no drag from it.

- **How `Scene3D` reconciles, written down and held by a test.** A widget
  that keeps its key keeps its node, moved among its siblings or under
  another parent; a rebuild loads and uploads nothing new; a widget gone
  takes its node out and gives back what it made on the device. That last
  part is new: a `Mesh3D`'s upload goes back once no frame in flight draws
  it (and when a new shape replaces it), and a `Model3D` disposes the asset
  it loaded, from `source` or from `load`, even one that arrives after the
  widget went. A `geometry` handed in stays the caller's. `Scene3D` is
  documented as what it is, a `Flutter3dView` with a scene of widgets, and
  `SceneSurface` as the layer under the view.

- **`Light3D.sun()` and `Light3D.lamp()`, in lux and candela.** The sun is
  a warm directional light of 15 000 lux (`Light3D.sunIlluminance`, the sun
  through a thin haze, which the default camera exposes as daylight) that
  casts shadows and shines down when given no direction; the lamp is an
  800-lumen bulb, `800 / 4π` candela (`Light3D.lampIntensity`), warm white.
  The plain constructors default to the same numbers instead of the
  pre-1.0 unit (about 5 790 lux, or a 73 000-lumen floodlight for a point),
  and a directional light given no direction shines down rather than along
  the horizon.

- **`HotSwap.loadTexture` and `loadEnvironment` throw instead of answering
  null.** A path the bundle does not hold is an `AssetNotFoundException`
  naming it; bytes that are no image an `ImageFormatException`; an
  environment that does not build throws what `EnvironmentMap.fromEncoded`
  throws. A swap after a bad save still keeps the last good one. The
  `HotSwap()` constructor is ordinary API rather than a testing seam: an
  application with two engines may give each its own.

- **Breaking: `BuiltEnvironment` is the core's `EnvironmentCube`**, a class
  with the record's `texture` and `levels` as getters, which is what
  `EnvironmentMap` builds; a builder hands back
  `EnvironmentCube(texture, levels)` where it handed back a record.
- **The VM service extension `ext.flutter3d.hotSwap` is gone**; call
  `ext.flutter3d.assets.swap`, its name since it was added.

- **`Flutter3dView.originShift`: the view moves the origin to the camera.**
  When the camera is further than this many metres from the origin (a
  kilometre, `Flutter3dView.defaultOriginShift`, by default) the view calls
  `EngineLoop.shiftOrigin` with the camera's place, so precision is the
  camera's wherever it goes. Null turns it off; a game whose bodies do not
  shift with the loop (`EngineLoop.shiftsPhysics`) passes null.
- **A capped view draws again after its ticker restarts.** The cadence is
  reset with the ticker, which counts from nought again; a `frameRateCap` of
  nought or less is no cap, and a display that reports nought hertz has its
  rate measured rather than taken.
- **A particle system followed twice moves once.** `followOrigin` and
  `Particles3D` share the system's one handler on the scene.

- **Breaking: `Issue` and `IssueSink` are not re-exported.** They are
  `flutter3d_foundation`'s; `IssueLog` and `printIssue` stay here.

- **Breaking: loading a level resolves no editor.** The application
  depended on `flutter3d_editor_core` for `LevelScene`; it depends on
  `flutter3d_level_scene` now, and no longer re-exports `LevelBatching` or
  `meshDataOf`. Import them from `package:flutter3d_level_scene`; `dart fix`
  moves the imports.

- **`LevelLoader` stages a level under a game's world** (`gameWorld:`), its
  own `world` block laid over it.
- **One info object per frame callback.** `SceneSurface.onFrame`,
  `Scene3D.onFrame` and `Flutter3dView.onFrame`/`onBeforeFrame` are handed a
  `FrameInfo` (the seconds since the last frame and the renderer's
  `FrameResult`), the view's beside its engine as `onDeviceLost` is; they
  took a bare `FrameResult`, a bare `double` and `(engine, seconds)`.
  `Flutter3dView.onListenerMoved` is handed a `ListenerPose` (position,
  forward, up and the scene's origin) where it took a position and a
  direction.
- **Breaking: `savePhoto(clearColor:)` takes a `LinearColor`**, linear as
  `RenderView.clearColor` is, where it took an sRGB `Vector4`:
  `LinearColor.fromSrgb(r, g, b, a)` draws the same picture.
- **`Flutter3dView` builds the loop's `FormatRegistry` and `VmExtensions`**,
  so a plugin that registers a format or a VM extension has somewhere to
  put it. The registry holds `coreFormats`, `simFormats` and the view's new
  `formats:`; `registries:` hands the loop the application's own, and one of
  either type there is used in place of the view's.
- **Breaking: `ext.flutter3d.hotSwap` is `ext.flutter3d.assets.swap`**, in
  the `ext.flutter3d.<area>.<verb>` form; the old name answers, as an
  alias, until 2.0.
- **Every render, asset and material extension declares the keys it answers
  with**, so `api/flutter3d_app.vm` lists them all.

- **Breaking: the declarative widgets' colours are `LinearColor`s.**
  `Material3D.baseColor` and `emissive`, `Decal3D.color` and `emissive`,
  `Mirror3D.tint` and `Light3D.color` were `Vector3`/`Vector4`; a colour
  picked by eye is `LinearColor.fromSrgb(…)`. `Material3D.emissiveStrength`
  is nits, as `RenderMaterial.emissiveStrength` is.
- **Breaking: `Scene3D` is a `Flutter3dView` underneath.** The view opens
  the device, makes the renderer and the loop, and owns the frame clock,
  focus, lifecycle and teardown; `Scene3D` builds its children into the
  scene and keeps the `RenderView` it draws through in its state, so the
  temporal history is the scene's. `Scene3D.clearColor` is a `LinearColor`,
  encoded to sRGB once (it was a `Vector4` handed to the view as sRGB,
  whatever its doc said). `Scene3DController.engine` is the engine;
  `device`, `renderer` and `scene` read through it.
- **`Flutter3dView` waits out a lost device.** It listens to
  `device.lost`: a WebGL context the browser gives back gets a renderer
  again (`Renderer.create(replacing:)`) with the loop's plugins installed
  again; a device lost for good is opened again from `devices` when the
  view opened it. `onDeviceLost` and `onDeviceRestored` say when, and the
  latter is where the application uploads its meshes again; `engine.loss`
  is the loss being waited out. `Scene3D` builds its children again on the
  device that came back. `Flutter3dEngine.device` and `renderer` are
  getters, since either may be replaced.
- **`Flutter3dView.continuous`, `frameRateCap` and `presenter`**: a view
  that draws only when built again, a frame-rate cap held to whole
  refreshes, and a presenter of one's own for a test without a backend.
- **Particles move with the floating origin.**
  `Flutter3dEngine.followOrigin(particles)` moves a `ParticleSystem` with
  every origin shift the loop publishes, and `Particles3D` follows its
  scene's shifts by itself.
- **Breaking: `defaultDevices` is gone.** There is no device registry for
  the whole process: an engine owns one, `openDevice` without a registry
  uses this platform's backends made for the call, and a device it opened
  remembers its registry, so `presentFrame` finds its presenter. A test
  that put a fake in front of the real backends adds it to a registry of
  its own and passes it.
- **Breaking: `DocumentText` is `LevelDocumentText`**: the function
  `LevelLoader` reads a level's text through, no longer the name of the
  editor's document writer in `flutter3d_editor_core`. `dart fix` carries
  the rename.
- **Breaking: the status screens speak the reader's language.**
  `Flutter3dAppLocalizations` (English and Russian, installed with its
  `delegate` like Flutter's own; English without it) gives `LoadingScreen`,
  `RendererFailure`, `LevelLoadFailed` and the text `Flutter3dView` shows
  when no device opened their words. `LoadingScreen.message` and
  `LevelLoadFailed.startOverLabel` are nullable, and null is the
  localized word. `RendererFailure` no longer names a path inside the
  engine's repository; it says to build the application again after an
  SDK change.
- **`Flutter3dEngine.scene` can be handed a new scene**, for a game whose
  levels are scenes of their own (`LevelLoader.build` makes one per level):
  the next frame draws it, an origin shift moves it, and the camera moves
  into it. The game example and the platformer demo play their levels so.
- **`Flutter3dView.onBeforeFrame` and `drainLook`**, for a game that polls a
  device or decides its pause before the loop steps, and whose pointer or
  pad turns the view: the frame that reads a press is the frame it acts in,
  and the look is spread over the frame's steps and onto the tape, as
  `EngineLoop.drainLook` does.
- **`Flutter3dView.views`: several views in one frame.** A stereo pair or a
  split screen hands its views, each with its viewport fraction, and they
  are drawn in place of the one through `camera`.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `RenderViewOptions` is `RenderViewSettings`, `SamplerOptions` is
  `SamplerDescriptor`. Every settings class is `final` with a `const`
  constructor and a `copyWith` over every field; a nullable field is reset
  with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kFixedResolution` is `fixedResolution`. The
  values are the same; `dart fix` carries the renames.
- **Breaking: `takePhoto` is `savePhoto`**, which says what it adds to the
  core's `capturePhoto`: it draws, encodes and saves. `dart fix` carries it.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `colour` is `color`, `metresPerTexture` is `metersPerTexture`,
  `pixelsPerMetre` is `pixelsPerMeter`. Only the Dart names changed: a file
  keeps the keys it was written with, and `dart fix` carries the renames.
- **`Flutter3dView`: an engine as a widget.** It opens the device, makes
  the renderer, runs an `EngineLoop` with plugins (the renderer's steps a
  registry), draws through a `RenderView`, and owns focus (`autofocus` off by
  default), key input scoped to the view (`onKeyEvent`), lifecycle (pausing
  the loop and `onPausedChanged` when `TickerMode` is off or the
  application leaves the foreground), a `restorationId`, a resolution
  policy (`ViewResolution`), one listener per view (`onListenerMoved`) and
  teardown, with what it borrowed left alone. A first scene is ten lines;
  see `example/lib/first_scene.dart`. `SceneSurface` stays the low level
  and gains `pixelRatio`.
- **Breaking: one device registry per engine.** `platformDevices()` makes a
  `DeviceRegistry` with this platform's backends; `openDevice` and
  `presentFrame` take one.
- **Breaking: `StorageException` is a `ResourceException`.** The level
  loader's screens are texture views (`LoadedLevel.screens`), and
  `HotSwap.deviceClass` replaces the process-wide `assetDeviceClass`.

- **`LevelLoader.load` and `build` take the `physics` backend** the level's
  collision world is made on; `LoadedLevel.physics` is that world's.
- **Breaking: `Storage` is asynchronous, and a refused write throws.**
  `read` answers `Future<String?>`, `write` a `Future<void>` that throws a
  `StorageException` saying why, and `remove` a `Future<void>`. It was
  synchronous with a boolean write, which only `localStorage` could
  implement, and a boolean carried no reason a screen could show.
  `MemoryStorage` is the in-memory one a test or a preview hands a document.

- **Breaking: `Storage`, `BinaryStorage`, `PhotoShelf` and `PhotoSaving` are
  `abstract base class`.** A member added in a minor release arrives with a
  default body, so an implementation is written `extends`, not
  `implements`; `PhotoSaving.abandon` does nothing by default.

- **A tool attached to a game asks one extension what the others are.** The
  render, hot-swap and material extensions register through
  `registerFlutter3dExtension`, so `ext.flutter3d.version` lists them, and
  `api/flutter3d_app.vm` records each parameter's type and the keys each
  answers with.
- **A `model` row may be tilted and scaled.** `ModelVisuals` reads `tilt`, a
  quaternion applied before the row's `yaw`, and `scale`, which is what
  `flutter3d convert` writes for a model a scene placed at an angle a yaw
  cannot say. A row without them is placed as before.

- **The software backend runs material language version 2 whole.**
  `MaterialVertexStage` runs the vertex block. `MaterialProgramStage` runs the
  hooks, the switches, the premultiplied blend and the scene behind.
  `MaterialFullscreenStage` runs a full-screen stage, and
  `materialComputeStage` runs a compute kernel into the storage texture bound
  as `target`. This is the only backend that runs a kernel written in the
  language.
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

- **Three more render extensions.** `ext.flutter3d.render.capture` answers
  the whole frame as a capture file, `memory` what the renderer holds on the
  device by category, and `debugViews` every debug view by name
  (`renderCaptureFile`, `renderMemory`, `renderDebugViews`).
  `registerRenderExtensions` takes the `scene` the memory report adds.

- **Breaking: `SceneSurface.cadence` and `Scene3D.frameRateCap`** (`A1.5`).
  A frame-rate cap held to a whole number of refreshes: on a refresh the
  `FrameCadence` skips, `SceneSurface` presents the picture it has without
  calling `onBeforeFrame` or drawing, and `Scene3D` does not rebuild, its
  animations taking the skipped time on the next frame. Both default to
  no cap. A break only for a class that implements either widget, which
  now has a field more to declare.

- **The VM service surface is a contract too.** The `ext.flutter3d.render.*`
  extensions, `ext.flutter3d.hotSwap`, `material.set` and `assets.put`, with
  the parameter keys each reads, are written down in `api/flutter3d_app.vm`
  and held to the same semver as the Dart API: an extension removed, or one
  that stops reading a key, waits for a major, and a new key has to have a
  default.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#tools-for-agents-are-a-contract-too)
  has the rules.

- **The web is declared.** `atomic_write.dart` chooses its filesystem half by
  `if (dart.library.js_interop)`; in a browser the three writes refuse with an
  `UnsupportedError` that points at `Storage`. `Storage`, `BinaryStorage`,
  `PhotoShelf` and `PhotoSaving` stay implementable, and say so.

- **`SceneSurface.onFrame` hands over what each frame was.** The
  `FrameResult` the renderer returns, with its passes, their costs and the
  passes that did not run, used to be dropped once the texture was taken
  out of it. The level editor's render-graph view reads it.

- **A browser build opens WebGPU first.** WebGPU's golden set now holds
  every scene the others hold, so `FLUTTER3D_WEBGPU` defaults to true, and
  WebGL2 is the fallback where the browser hands out no adapter.
  `--dart-define=FLUTTER3D_WEBGPU=false` leaves WebGPU out of the bundle.

- **`LoadedLevel` carries the level's decals, mirrors and screens**, along
  with `wantsDecals` for the frame. It releases the screens' textures.

- **`ext.flutter3d.render.pick`** reports the node drawn at a pixel and
  its draws, from one frame that ran both the picking pass and the
  journaled capture.

- **Every loaded level runs on the run's physics.** `LevelLoader` attaches
  the run's `PhysicsBackend` to the level's world, and `LoadedLevel.dispose`
  releases it.

- **The rest of the scene as widgets** — `P10`. `Material3D` is a material
  as a widget: the `Mesh3D`s below it without a material of their own are
  drawn with the one engine material it makes, changed in place on a
  rebuild so they keep it and the batching keeps seeing one.
  `ReflectionProbe3D`, `Decal3D`, `Mirror3D` (the meshes directly below it
  are its surfaces, joining and leaving with their widgets) and
  `Particles3D` (an effect at a rate, emitted at the node and advanced with
  the scene) join `Mesh3D`, `Light3D`, `Camera3D` and `Model3D`;
  `Contributor3D` adds any pass contributor while it is in the tree.
  `SceneWidgets.mount` builds the same widgets into a scene somebody else
  draws, with no screen — a golden runner, a test, a game with its own loop.
  `Scene3D` now disposes the renderer it made and the device it opened.
  `example/lib/widgets_main.dart` is `minimal_main.dart` written this way,
  and `widget-scene` is drawn from widgets in all four golden sets.

- **The software backend draws a material's lighting hook.**
  `MaterialProgramStage` applies the maps and gathers the lights through
  the material's `light` block with `accumulateLights`, then hands the
  fragment body `lit` — the same sum the emitted shader makes. A `light`
  block returning the albedo draws pixel for pixel what the built-in
  Lambert does.

- **`HotMaterials.bind(material, name)`** keeps a material drawn with a
  bundled `.f3dmat` across hot reloads — `P8`. After an edit the hook
  compiled, a bound material gets the lighting model the new source
  describes and a default for a uniform it now declares, keeping the values
  the game set; an edit that starts sampling a map or declares a uniform
  used to reach only the materials the game gave the new model by hand.

- **A scene written as widgets** — `P10`. `Scene3D` opens a device, makes a
  renderer and a scene and draws them; `Mesh3D`, `Model3D` (loaded
  asynchronously, with a placeholder, its animation clip, speed and pause as
  properties), `Light3D`, `Camera3D` and `Node3D` below it each own one node
  of that scene. Reconciled by Flutter's own keys, so a rebuild keeps each
  node and what a game set on it; a shape made fresh in `build` is uploaded
  again only when its vertices change. Suffixed `3D` because `SceneNode` is
  the engine's own class.

- **`HotSwap.loadMaterial`** loads the bundle the build hook compiled a
  `.f3dmat` into and watches it — `P8`: the library for the renderer, the
  materials' lighting models and parameters, and an edit drawn by the next
  frame after a hot reload, on the software backend too.

- **The software material stage reads a `uniform`** from the draw's
  `MaterialParams`, as the GLSL does.

- **`MaterialProgramStage` and `materialLanguageCompiler` moved here** from
  `flutter3d_testing`, so a game can depend on them, and the software backend
  this package registers compiles a bundle's material-language stages.

- **A photo goes somewhere.** `savePhoto` draws with `capturePhoto`, encodes
  with `PngStripWriter` and puts the file on a `PhotoShelf`, abandoning it if
  the capture fails. `FilePhotoShelf` writes into the player's Pictures folder
  on a desktop and the game's own folder on a phone, through a `.part` file and
  a rename. `BrowserPhotoShelf` offers the share sheet where the browser takes
  files and downloads otherwise. `defaultPhotoShelf` picks the platform's.

- **A tool attached to a running game can read the game's own frame.**
  `registerRenderExtensions` puts `ext.flutter3d.render.passes`,
  `passOutput`, `draws`, `draw`, `readPixel`, `scanNan` and `stats` on the VM
  service, each answered from a capture of the next frame the game draws, so
  what comes back is the GPU frame with its passes, targets and draws rather
  than a second picture drawn on the software backend. The answers are
  worked out by `renderPasses`, `renderDraws` and the rest, plain functions of
  a `FrameCapture` that a test calls directly. `scanNan` reports a float
  target it could only read as bytes as unread rather than clean: a NaN
  clamps to an ordinary byte on every hardware readback.

- **A texture repainted under a running game is drawn at whatever size it
  now is.** `HotSwap.loadTexture` and `registerTexture` watch an image file;
  a swap after it changed uploads the new picture as a texture of its own,
  puts it where the old one was in every material of the registered scenes
  and in their environment, and releases the old one once no frame in flight
  samples it. `SwappableTexture.changes` tells anything else holding it.
  `LevelLoader` watches every map a level names, and `LoadedLevel.dispose`
  stops. `ext.flutter3d.assets.put` accepts an image registered this way.

- **A shader parameter dragged in the editor changes the next frame.**
  `HotSwap.setMaterial` takes `parameters/<name>` beside the built-in
  fields and writes the numbers into the list `Material.parameters` already
  holds, which the renderer binds every frame. A parameter the material was
  not loaded with, or a list of another length, is refused with what the
  material does have. A level material that defers to a `.fmat` is now
  called by the level's name for it rather than the file's, so the editor
  reaches it by the name it knows.

- **A sky panorama edited under a running game lights it again.**
  `HotSwap.loadEnvironment` builds the prefiltered cube a `.hdr` or an image
  asset makes, whose roughest level is also the irradiance, and
  `SwappableEnvironment.applyTo` puts it on a scene. A swap after the file
  changed prefilters it again and puts the new cube, with its level count,
  on every registered scene that was lit by the old one; the old cube goes
  back to the device after its frames, as a swapped texture does.
  `registerEnvironment` takes an environment built some other way, the
  report lists what changed under `environments`, and
  `ext.flutter3d.assets.put` accepts a panorama registered either way.

**A hot reload shows the shaders it reloaded.** Flutter 3.47 reinitializes an
asset-loaded shader bundle on hot reload, which the engine's own bundle is,
but a pipeline linked from the old code went on drawing it: the library
changed and the picture did not. `HotSwap` relinks every renderer
it knows of on a reload, and refreshes the bundles an application loaded
from bytes and registered with `registerLibrary`, which Flutter's reload
never reaches. A bundle that does not load keeps the last one that did and
is named in the report. `SceneSurface` registers its renderer and reloads
from `reassemble`, so a game drawn through it, the Flame bridge's included,
needs nothing more; a tool reaches the same reload as
`ext.flutter3d.hotSwap`. Debug builds only: in profile and release it holds
nothing.

**A model edited while the game runs is drawn in the nodes the game
holds.** `HotSwap.loadModel` hands back a `SwappableModel`; instances made
through it adopt the new file on the next hot reload, keeping their nodes,
transforms and animation. `ext.flutter3d.assets.put` sends a model's bytes
over the VM service instead, for a device whose disk the editor cannot write.
A model that does not build keeps the version that did.

**A material dragged in an inspector changes the next frame.**
`HotSwap.setMaterial` (`ext.flutter3d.material.set` over the VM service)
sets base colour, emissive, roughness, metallic, normal scale or alpha cutoff
on every material of that name in the scenes registered — `SceneSurface`
registers its own — and keeps them as overrides that a model swap does not
undo. `clearMaterial` lets them go.

`SceneSurface` is a `StatefulWidget` now, for `reassemble`. Its constructor
and parameters are unchanged.

- **A material's bundle and a level's generated JSON are revalidated on the
  web.** `HotSwap.loadMaterial` and the level loader's default document
  reader go through `loadRevalidatedAsset`, so a cached file from an older
  deploy is not read by newer code, and a stale bundle reloads the page once
  with a message saying why.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.1+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2`, `vector_math` 2.4.3 and `clock` 1.1.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.1

**`SceneSurface` draws more than one view.** `moreViews` are drawn into the
same frame after `view`, each through its own camera into its own part of
the frame: the other half of a split screen, a rear-view mirror. The
renderer drew several views and the surface handed it one, so a two-player
game had to leave the widget and drive the renderer itself.

## 0.8.0

**`LevelLoader` builds the scene through `flutter3d_editor_core`'s
`LevelScene`.** The part of loading that turns a level into brush meshes,
materials, lights and probes moved there, so a program started with `dart run`
can draw a level too. `LevelLoader` keeps the asset bundle and the image
decoding, hands what they produced to `LevelScene`, and wraps the result in
`LoadedLevel` as before; a game gets the same scene. Its public helpers
forward to the new home, and `meshDataOf` is still exported from here.
`flutter3d_editor_core` is a new dependency.

**`LevelLoader.load` takes `batching` and `deviceClass`.** `batching:
LevelBatching.perBrush` makes every brush its own draw so a tool can name the
brush under a pixel; the default, `LevelBatching.perMaterial`, draws as
before, and `LoadedLevel.batching` keeps the choice so a rebuild after a
breach groups brushes the same way. `deviceClass`, or the application's
`assetDeviceClass` when it is left out, reads `crypt.phone.json` before
`crypt.json`, which is the file `flutter3d_build`'s `lights --classes` writes
with the light set that class affords. The visibility table and the lightmap
are shared by every class. With no class picked the loader reads what it read
before. `N7`

**A level's `recipes` are built when it loads.** A room, a corridor or a
scatter written as a recipe is expanded into brushes, entities and lights
before the level is validated and drawn.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**A widget drawn into a scene is unmounted when it goes.** `WidgetSurface` and
`WidgetTexture` only finalized their tree, so no `State.dispose` ran and every
ticker, controller and focus node stayed alive. `WidgetSurface` also releases
the texture it replaces and its mesh, and ignores an upload that lands after a
newer frame or after `dispose`. Textures bound for a level's `.fmat` materials
and every terrain tile mesh are released with the level.

**`ModelVisuals` and `PropVisuals`**, for a level's `model` and `prop`
entities, live here beside `LevelLoader`. A `model` entity is a whole decoded
hierarchy, so a lesson step can address a node inside it. Its asset loads
through `loadModelByPath`, so an `assets_src/` path the build hook converted is
found, and a model that finishes decoding after `dispose` is released instead
of added to a scene nobody draws.

`SceneSurface` clamps an unbounded constraint before rounding it and no longer
throws inside a `Column`, and the level loader reads a `ByteData` view rather
than its whole backing buffer.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `clock` ^1.1.3, `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** What any application needs from `flutter3d_session` and
`flutter3d_bridge` is here now, and nothing is re-exported.
`doc/boundary-0.7.0.md` has the whole list of packages that were folded for
this release. `flutter3d_backend`, `flutter3d_session`, `flutter3d_screens` and
`flutter3d_bridge` are marked `discontinued` on pub.dev the day this is
published, and an import of one of them moves to this package or to
`flutter3d_game`.

* From `flutter3d_session`: `SceneSurface`, `FrameClock`, `FrameTimingLog`,
  `DidNotStart`, and `WidgetSurface` with its pipeline.
* From `flutter3d_screens`, which was folded into `flutter3d_session` first
  and followed it: the status screens `LoadingScreen`, `RendererFailure` and
  `LevelLoadFailed`, and `Storage`/`BinaryStorage`, with the atomic write in
  `package:flutter3d_app/native.dart`.
* From `flutter3d_bridge`: `LevelLoader`, `LoadedLevel`, `SharedMeshes`,
  `SurfaceMesh`, `VisibilityCuller` and `WidgetSurfaceVisuals`.
* From `flutter3d_game`: `Issue`, `IssueSink` and `IssueLog`, which a storage
  reports through.
* No longer re-exported: `flutter3d_session`, `flutter3d_screens`, `pad_input`
  and `pointer_lock`. What a game took from the first two, `RunSession`,
  `SaveFile`, `SettingsFile`, the settings panel and rebinding among it, is
  `flutter3d_game` now, and a game names the two device packages itself.

**Breaking.** Accepted `flutter3d_backend`, because most of its consumers
already reached it through this barrel rather than by naming it, and the
handful that still named it directly — two package examples, and one game's
now-redundant line — cost nothing to repoint, which left the separate
package with no boundary of its own (package-merge-plan.md §3.6). The
conditional export deciding which backend a
build draws through — `openDevice`, `kFixedResolution` — now lives directly
in this package's own `src/backend_native.dart`/`src/backend_web.dart`, and
this package depends directly on `flutter3d_hardware`, `flutter3d_impeller`,
`flutter3d_webgl`, `flutter3d_cpu` and `flutter3d_webgpu` instead of on
`flutter3d_backend`. Nothing an application imports changed, unless it named
`package:flutter3d_backend/flutter3d_backend.dart` itself; that line becomes
`package:flutter3d_app/flutter3d_app.dart`.

**`presentFrame(device, frame, {fit, quality})`, new — a registry lookup, not
a fixed list.** `GraphicsDevice.present` is gone (mcp-01n), and what replaces
it is `flutter3d_hardware`'s own device registry: `registerBackendOpener` and
`registerDevicePresenter`, which every backend — including a third-party one
this repository has never heard of — calls on itself. `flutter3d_impeller`
and `flutter3d_webgl` register both halves from their own packages;
`flutter3d_cpu` registers only its opener, since the flat package that went
through mcp-02n cannot also build a Flutter `Widget` for `CpuFrame`, which
moved here. This package's `openDevice`/`presentFrame` are the batteries-
included default: they make sure the four backends this repository ships
have registered themselves, then hand the question to the registry — a
caller who wants a fifth backend, or none of these four, can register
directly with `flutter3d_hardware` and never name this package at all.

**Breaking. `SceneSurface` takes `presentFrame`.** It is a required constructor
argument of type `FramePresenter`, so every existing `SceneSurface` call site
needs one line added: `presentFrame: presentFrame`. It became a parameter while
the widget lived in `flutter3d_session`, which this package depended on and
which could not name this package back. The widget is here now and the
parameter stayed as it was.

**A widget can be a texture, and a mesh in a level.** New since 0.6.0, and
arriving here with the session half. `WidgetTexture.draw` rasterises one widget
off the tree at the size asked for and uploads the pixels, for a sign whose
text changes once a lap. `WidgetSurfacePipeline` keeps a `BuildOwner`, a
`PipelineOwner` and a `RenderView` alive between frames, repaints when one of
them says something changed, and takes a pointer at a UV through
`dispatchAtUv`, which hands it to `GestureBinding.dispatchEvent`, so an
ordinary `GestureDetector` or `TextField` answers it. `WidgetSurface` is a
`MeshNode` carrying that canvas as its albedo. `WidgetSurfaceVisuals` resolves
a level's `widget_surface` entities against a `Map<String, WidgetBuilder>` the
application hands over, and `WidgetSurfaceKind` is the `EntityKind` a game
registers so that a level naming the type loads. It spawns nothing.

**`BinaryStorage`, for a document that is bytes and may be megabytes.** The
same shape as `Storage`: read, write, remove, a name, and it never throws.
`defaultBinaryStorage(appName)` answers `FileBinaryStorage` on native
platforms, with the atomic write the text storage has, and
`IndexedDbBinaryStorage` on the web, since `localStorage` holds a few megabytes
for everything an origin keeps. `applicationFolder(appName)` is the directory
the files are in, and null in a browser.

**A storage name that holds a directory is written.** `FileStorage` and
`FileBinaryStorage` created their root and then wrote into a subdirectory
nothing had made, so a name such as `autosave/<hash>` failed with "No such file
or directory" on every write and answered false. Both create the file's own
parent now.

**`LevelLoader.load(sidecars:)`.** True by default. With false the loader does
not ask for a level's visibility table and lightmap. A circuit in the open air
has neither: the racing demo's ring baked to a table in which every pair of
cells sees every other, and asking for it cost two 404s in the console of every
web build.

**`TerrainTiles` draws a `HeightfieldTiles` with detail that follows the
camera.** One `MeshNode` per tile in `nodes`, a `TileLevelChooser` deciding the
level per tile, and `update` pointing each node at the mesh for the level its
distance calls for. A level's mesh is uploaded the first time a tile needs it
and kept, and `uploads` counts them. `flutter3d_sim` 0.7.0 has the tiles, the
skirts that close a seam between two levels and the chooser's band.

**`SceneSemantics` describes the scene to a screen reader.** A viewport is a
texture, so the accessibility layer saw one image the size of the window.
`semanticObjectsFor` projects each `SceneAnnouncement`'s node through
`screenBoundsOfBox` and answers a `SemanticObject` with a rectangle, a label, a
hint, a three-valued `selected` and an `onTap`; `SceneSemantics` lays one
semantics node over each. The nodes sit under `IgnorePointer`, so they take no
gesture from the viewport, and the picture under them is wrapped in
`ExcludeSemantics`. A node with no bounds is left out, and a box the camera is
inside answers the whole viewport.

**`MemoryPressureRelease` gives the pooled render targets back on a memory
warning.** A widget around the scene that observes `didHaveMemoryPressure` and
calls `Renderer.releaseTransientTargets`, with an optional `onReleased`.
Targets lent to a frame in flight are left alone, and the frame after a release
is byte for byte the frame before it.

**The software backend's picture no longer freezes on its first frame.**
`CpuFrame`'s presenter decoded its texture only when the texture instance
changed, and `flutter3d_cpu` hands back the same render target every frame, so
the widget went on showing the frame it started with. The two GPU backends
present through their own path and were not affected.

**What it depends on.** `flutter3d`, `flutter3d_hardware`, the four backends
and `flutter3d_sim` at `^0.7.0`, with `clock`, `vector_math` and `web`.
`pad_input` and `pointer_lock` are no longer dependencies.

## 0.6.0

* **Floors, and no code.** Storage, settings, the frame clock and the screens
  are byte for byte 0.5.0's. `flutter3d_backend`, `flutter3d_session` and
  `flutter3d_screens` move to `^0.6.0`; `pad_input` and `pointer_lock` stay at
  `^0.4.0`, which their 0.4.1 covers.
* **What arrives through the barrel is one line wider without this package
  changing.** `flutter3d_backend` 0.6.0 can try WebGPU on a web build given
  `--dart-define=FLUTTER3D_WEBGPU=true`; an application assembled from here
  gets that by raising the floor and nothing else, because `openDevice` was
  always the whole of the question this layer asks.

## 0.5.0

* No API change. Its floors move to the 0.5.0 packages it assembles.

## 0.4.0

* No changes of its own; the version moves with the workspace, whose sibling
  constraints name a single release. The README's closing section now says
  what the engine around this package is.

## 0.3.0

* A barrel over `flutter3d_backend`, `flutter3d_session`, `flutter3d_screens`,
  `pad_input` and `pointer_lock` — the five packages an application assembles
  itself from, none of which know about each other. No code of its own.
