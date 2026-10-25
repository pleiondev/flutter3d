---
description: What the 1.0 line promises, what it is made of, and why a project on 0.8 should move to it, with the one command that does most of the moving.
---

# What 1.0 is, and why migrate

1.0 is the release I mean to keep. Everything before it was allowed to change shape between minors, and did. From 1.0.0 on, a break waits for a major version, and the release candidates already keep that promise. If you have a project on 0.8, this page is the case for moving it, and the [migration guide](/reference/migrating-to-1.0/) is how.

## The candidates, then 1.0.0

- **`1.0.0-rc.1`** went to pub.dev on 2026-10-14 with 45 of the 61 packages. The other 16 missed it, the build tool among them, so that upload is not something to start from.
- **`1.0.0-rc.2`** is the finished candidate: all 61 packages, reliability and the shape of the API. Everything you can write against it is the 1.0 contract.
- **`1.0.0-rc.3`** is breadth on top of that contract: the viewer widget, text and sprites, video on a surface, the model hub's client that downloads and caches models, more lighting models, terrain, WebXR. All of it adds to rc.2 and changes nothing in it. The hub's contract (the `<uuid>@<n>` reference, its refusals, the cache policy and the server protocol) is already published in `flutter3d_hub`, and the client fills it in. [What rc.2 does not do yet](#not-yet) has the whole list, area by area.
- **1.0.0** follows rc.3, never rc.2. Between candidates a break is still allowed, with its migration. At 1.0.0 the contract freezes.

Until 1.0.0 is out, pub.dev's default version is 0.8.x, so ask for the candidate by name: `^1.0.0-rc.2`. That constraint admits 1.0.0 when it follows.

## What rc.2 does not do yet {#not-yet}

Before you build on rc.2, check this list. Everything on it is planned and none of it is in rc.2. Each item is an addition, so code written against rc.2 keeps compiling when it lands. **rc.3** is the next candidate. **rc.3 or 1.1** is planned for rc.3 if there is room, and for the first minor after 1.0.0 if not. **1.x** is a later minor; for each of those, the room it needs is already in the 1.0 API. **Extension package** means a separate package outside the engine, built on its public API; none of those is published yet.

| Area | When | What is missing |
|---|---|---|
| Scene and widgets | rc.3 | `Anchored3D`: a Flutter widget (a label, a hotspot, a callout) that follows a node, hides when the model covers it and stays on screen. `Scene3D(semantics:)`, which describes a scene's widgets to a screen reader with nothing listed by hand. `Model3D(variant:, parts:, morphs:, asset:, time:, animationGraph:)`, and root motion and animation markers on `Model3D` without the game layer. The viewer widget `ModelViewer3D` with its poster, presets and auto-rotate. Text (`TextNode`), billboards and sprites. A navmesh baked from a model's triangles |
| Scene and widgets | rc.3 or 1.1 | A public `Spatial3DState` for your own declarative 3D widgets; `Camera3D(viewport:, priority:, layerMask:)`; retargeting an animation onto another skeleton at run time |
| Scene and widgets | 1.x | Animation goals of your own (`AnimationGoal` opened up); cloth on a posed body |
| Camera and input | rc.3 | `OrbitCamera3DController` (`frame`, `flyTo`, `reset`, `autoRotate`) for the declarative orbit camera; `Scene3D(gestures:)`, so a hit can take a drag before the orbit does; `onHover` and `onLongPress` on `Mesh3D` and `Model3D`; `Flutter3dView(onTap:)` and `Flutter3dEngine.hitTest`; a walk that collides with a triangle mesh (the Rapier backend) |
| Viewer kit | rc.3 | Clip planes and section boxes that picking respects; `TransformGizmo`, `Snapper` and a NavCube outside the level editor; measurements; saved views |
| Viewer kit | 1.x | Filled caps on a cut (`ClipPlane.cap`) |
| Picking | rc.3 | A pick that names the instance it hit (`PickResult.instance`, `HitResult.instanceIndex`), and a point of a cloud (`Raycaster.intersectPoints`); an outline on one selected instance (`RenderSettings.highlightedInstances`); in rc.2 an instanced batch answers as the batch |
| Picking | 1.1 | `PickResult.depth` from a depth readback; a contributor (splats, glyphs) answering a pick |
| Rendering | rc.3 | HDR environments kept in float (`EnvironmentMap.fromHdr`), with `Environment3D(source:, rotation:, intensity:)`; shadows from area lights and per-light shadow settings (`LightShadow`); the colour space of a texture (`TextureColorSpace`); box-projected reflection probes; video and camera textures (`VideoTexture`); subsurface, hair and cloth lighting models, terrain layers and grass; post effects matched across the backends |
| Rendering | rc.3 or 1.1 | A shadow catcher and a backdrop behind the scene; an effect that reads the previous frame (`FullscreenEffect(history: true)`, in rc.3), for trails; `pbrLayeredFull` (1.1); a 32-bit float surface depth, so a scene can reach past the 65 504 m that half-float depth holds today |
| Stills and export | rc.3 | Stills with a transparent background (`capturePhoto(alpha: PhotoAlpha.keep)`); today a still is opaque |
| Stills and export | rc.3 or 1.1 | `FrameSequence` for frame-exact export; `WidgetTexture.into` |
| Stills and export | 1.x | Video encoders (H.264, HEVC) and a Rec.709 output. GIF, APNG and WebP export go to an extension package |
| Material language | rc.3 | `f3dmat 5`: `time`, `deltaTime`, `frame`, `fragCoord`; `cameraPosition`, `cameraRight`, `cameraUp` and `viewport` in the vertex block; `exp`, `atan2`, `reflect`, `refract`, `cross`; a `globals { … }` block; `sampleDepth(uv)` in a full-screen stage; `colormap(lut, value, lo, hi)` |
| Material language | 1.1 | Fixed-length uniform arrays; `dash`, `gap` and `flowSpeed` on the polyline material |
| Material language | 1.x | `out depth`, loops, cube and LOD sampling, the scene colour in a material; custom draw stages on every backend (`.f3dstage`); the compact vertex layout and a scalar attribute; a second instance buffer |
| Data visualisation | rc.3 | `LineSetNode`; `MeshNode.drawRange`, to draw part of one buffer; glTF `LINES`, `LINE_STRIP`, `LINE_LOOP` and `POINTS` read and drawn (rc.2 skipped them with a warning); `PointCloudNode`, live or from PLY and LAS; assessment and rules |
| Data visualisation | 1.1 | `EdgeSettings`: CAD-style edges, independent of the look |
| Data visualisation | 1.x | Volumes end to end (3D textures and compute on Impeller, a volume node, ray marching); isosurfaces extracted live on the GPU; a field with different spacing per axis; the globe, 3D Tiles and quantized-mesh terrain |
| XR | rc.3 | A WebXR runtime (hit tests, the floor); OpenXR on a headset; handing a model to AR Quick Look or Scene Viewer |
| XR | rc.3 or 1.1 | `ModelInstance.toDocument`, to send the configured variant to AR |
| XR | 1.x | Phone AR through ARKit and ARCore (planes, image and face tracking, the camera image), as packages of their own. rc.2 has the `XrSession` contract and one runtime, `HolderXrSession` in `flutter3d_stereo` (a phone in a holder) |
| Assets | rc.3 | Loading a GLB from an `https:` URL (`NetworkAssetSource`), and the model hub's client that downloads and caches `<uuid>@<n>` references; a model cache shared across widgets (`ModelAssetCache`, `Model3D(asset:)`); load states (`AssetLoadState`) for progress; hot reload of materials, levels, pipelines and textures in a running debug app |
| Assets | 1.x | An embedded `DeviceClass` |
| Platform | rc.3 | `Flutter3dScope`: one device, renderer and ticker shared by many views. On the web, one device shown in many widgets, so a page of cards stays under the browser's limit on live contexts, and a click on the view that no longer takes the keyboard focus. GPU drawing on Linux through wgpu, presented by copy. Measured pacing on phones, soaks, the iOS build size, time to the first frame, a Chromebook and a Windows session ([SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md) says what is measured) |
| Platform | rc.3 or 1.1 | Thermal headroom read on Android and iOS and fed to the quality policy; low-power mode; gamepad rumble; ASTC textures; 16-bit single-channel formats and float readback |
| Platform | 1.x | Zero-copy presentation (dma-buf, EGLImage) and the flutter-pi and elinux embedders; a pipeline cache; several windows; mesh booleans off the UI isolate on the web; zero-copy video and camera frames |
| Physics and extending | rc.3 | `QueryFilter` for every physics query; switching a body between dynamic and kinematic; joint motors; friction and restitution combine rules; the Rapier backend; device-loss and fault events for plugins; run conditions on systems; plugin manifest keys (`optionalDependsOn`, `conflicts`, `requires`); editor events, and data plugins loaded into a stock editor |
| Education | 1.x | LTI Deep Linking, and Names and Role Provisioning |
| Formats | extension package | 3MF; IFC and STEP; PDB and mmCIF; DICOM series; URDF and COLLADA, with a ROS bridge; VTK, VTU, EnSight and CGNS; LAZ, E57 and COPC point clouds; SCORM and cmi5 for an LMS; extruded 3D text; GIF, APNG and WebP export; the FFT of playing audio. The engine does not read or write these. A `ModelDecoder` registered through a plugin is the way in today ([Assets](/core/assets/)) |

Most of these have a way round in rc.2:

- **A widget over a point in the scene:** project the point with `projectPoint` or the camera's `viewProjection`, and place a Flutter widget there.
- **Orbit by code:** `OrbitController.animateTo(target:, distance:)` on the imperative controller.
- **Parts of a model:** `ModelInstance.materialNamed`, `indexOf` and `extrasOf`, and each mesh's `isVisible`. The cookbook's `show_one_floor.dart` shows one storey of a model at a time.
- **Taps and measurements:** `onTap` on `Mesh3D` and `Model3D`, or `Renderer.pick`. The cookbook's `measure_between_taps.dart` reads a distance in millimetres.
- **Screen readers:** `SceneSemantics` describes the parts an application names, as `SceneAnnouncement`s turned into semantic objects by `semanticObjectsFor`; games use `flutter3d_game_ui`.
- **A model from the network:** an `AssetSource` of your own, registered with `addSource`. The engine does not fetch an `https:` path.

## Strict semver, checked rather than promised

Every public name of every published package is in a committed snapshot under the package's `api/`, and CI compares the tree with it on every push. A name that changes without a major version fails the build. There is no "experimental" corner of the API that the promise leaves out: what is public is covered.

The command line is held the same way. `flutter3d help --surface` prints every subcommand, flag and `--json` key, `api/flutter3d_build.cli` commits that list, and the structure check fails when the two differ. A CI script calling `flutter3d convert` compiles against nothing, so without the snapshot it would be the last to find out.

The published packages are at one version, `1.0.0-rc.2`, the platform plugins `pad_input` and `flutter3d_pointer_lock` included, and they move together at a minor or a major. A patch goes only to the package that needs it. After 1.0.0 you may see `flutter3d_impeller` at 1.0.1 next to the rest at 1.0.0, and every `^1.0.0` reaches it. [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md) has the version policy in full, and which platforms each backend is supported on.

## Four backends behind one HAL

The renderer is written against `flutter3d_hardware`, a hardware abstraction layer that names no graphics API, and four packages implement it: Impeller through Flutter GPU on a device, WebGPU and WebGL2 in a browser, and a software rasteriser in plain Dart. `flutter3d_app` picks one at run time and falls back down the list, with a banner when it does, so an application names none of them.

`flutter3d_conformance` is the suite each backend passes, and the golden scenes are drawn on all four and held to reference images. The software rasteriser is the one I trust most for that, because it shares no driver, shading language or command buffer with the others. It is also why a widget test of your scene can draw a frame with no GPU at all. The [cookbook](https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook) builds every recipe that way in CI.

## A run that happens the same way twice

The simulation steps at a fixed rate, in ordered phases, on arithmetic chosen to round the same way on every machine. A run is its inputs on a tape, and the tape replays it: the same steps, the same world digest at every checkpoint. So a bug report can be a tape that a test reproduces, rollback netcode has something to roll back to, and a server can check a student's laboratory run by replaying it.

The C physics core is held to the same standard across compilers and targets. On the two recorded tapes, dart2js and dart2wasm agree with the native library on every one of the 22 digests; Android, iOS, Linux and MSVC are still to be measured, and until they are I am not claiming more than that. A laboratory that wants accuracy over replay picks the `accurate` profile, which says so in its capabilities. A game, and anything a server verifies, stays on the deterministic one.

## An agent works on the same documents you do

The level editor and the model editor are MCP servers as well as applications, plain Dart over stdio. An agent's edits go through the same commands as a person's and land in the same undo history, and the model editor's `view.render` tool hands the agent a picture of what it did. Every package also ships agent skills (what its API is for, and the mistakes it has already paid for), which `dart run skills@ get` installs into your project. The [home page](/#an-agent-in-two-minutes) has the configuration.

## Moving takes one command

```bash
dart pub global activate flutter3d_build 1.0.0-rc.2
dart pub global activate flutter3d_lints 1.0.0-rc.2
dart pub global run flutter3d_build:migrate --dry-run .
```

`migrate` moves your constraints to the candidate, runs `dart fix` with the fix data every package ships, and applies the rewrites that need the resolved code. Between 0.8 and this candidate the API changed in 2911 places, and 357 of them need a decision from you; each of those gets a TODO with a link to its entry in the [migration guide](/reference/migrating-to-1.0/), which counts them from the same table the tools read. A project on the October `1.0.0-rc.1` upload moves the same way. Your levels, effects and recordings keep working without a step of their own, because 1.0 reads every older version of each format.

## Why now rather than at 1.0.0

Because rc.2 is the contract. What you migrate to today is what 1.0.0 will be, apart from additions, and a problem you hit now is one I can still fix before it freezes. After 1.0.0, a fix that needs a break waits for 2.0.

- [Migrating from 0.8](/reference/migrating-to-1.0/): every change, and how each is carried out
- [Quickstart](/quickstart/): a new project on the candidate
- [What changed, by release](/changelog/)
