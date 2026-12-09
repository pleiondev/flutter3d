<!--
Release notes for `v1.0.0-rc.4` (draft).

The text of the GitHub Release for the tag `v1.0.0-rc.4`, to publish
with `gh release edit v1.0.0-rc.4 --notes-file` (see
`tasks/1.0-publish.md`). This comment is for us and GitHub does not show it; the
rest of the file is the release. Facts come from the tree as of 2026-12-09
(branch `R4` at `5aa581d40`, not tagged yet): the `1.0.0-rc.4` sections of
the package CHANGELOGs, `flutter3d_build/lib/migrations/1.0.0-rc.3_to_rc.4.yaml`
(16 entries: 12 `none`, 4 `enumToClass`, none `manual`), README, SUPPORT.md,
ROADMAP.md and `git log v1.0.0-rc.3..R4`. 65 published packages, the
new one `flutter3d_window`; `flutter3d_demo_content` is not published.
No open questions are left in it.

Things in the tree that disagree with this text and may need a pass
before the tag: ROADMAP.md says the rc.3 to rc.4 table's `to:` is not
chosen (the table says `to: 1.0.0-rc.4`) and lists what the tag waits for
(the rest of the freeze passes, room in the HAL, the window on Linux and
Windows, proof on hardware); SUPPORT.md still says the Flame bridges are
`now at 1.0.0-rc.3`, and its Not measured yet section says before rc.3
is published.
-->

## flutter3d 1.0.0-rc.4

This is the fourth release candidate of flutter3d 1.0. rc.3 was about
breadth; rc.4 is about wgpu as a backend that needs no Flutter, and about
the contract before it freezes. A scene can now run in a window of its own
with `dart run`, the wgpu drawing device has most of what wgpu has, and
visionOS draws an immersive space through it in the simulator. rc.4 also
breaks API, on purpose: breaking changes are allowed in rc.4 and rc.5 and
nowhere after them. The section on moving from rc.3 lists every one.

All 65 packages are at `1.0.0-rc.4`. One of them is new: `flutter3d_window`.
pub.dev does not make a prerelease the default, so ask for the candidate
by name:

```yaml
dependencies:
  flutter3d: ^1.0.0-rc.4
  flutter3d_app: ^1.0.0-rc.4
```

The same constraint admits 1.0.0 when it comes.

**Flutter 3.50.0 and Dart 3.14.0 are the floor now**, for every package;
rc.3 asked for 3.47.0 and 3.12.0. Flutter 3.50's flutter_gpu has 2D
texture arrays and binding sets, so no part of the Impeller backend asks
the running Flutter whether it has them, and Dart 3.14 is the Dart that
Flutter 3.50 comes with. CI runs Flutter 3.50.2 stable and Dart 3.14.2,
and the floor itself has a job of its own. `flutter3d doctor` tells you
when your Flutter or Dart is below the floor.

### Coming from 1.0.0-rc.3

```bash
dart pub global activate flutter3d_build 1.0.0-rc.4
dart pub global activate flutter3d_lints 1.0.0-rc.4
dart pub global run flutter3d_build:migrate --dry-run .
```

Move to Flutter 3.50 or newer first; on 3.47 to 3.49 the packages do not
resolve.

The table from rc.3 to rc.4 has 16 entries, and none of them is by hand.
Twelve need nothing from you: the floors, the version constants and
the new `MemoryCategory.caches`. Four are the closed sets that became open, and for those
`migrate` gives a `switch` with no wildcard one that throws, with a TODO
that points at the guide.

In rc.3's notes I said rc.4 would change no API that rc.3 published. That
did not hold: the freeze passes found closed sets that have to be open
before 1.0, and the floors moved. This is what the **Breaking:** lines in
the CHANGELOGs come to:

- **The floors.** Every package asks for Flutter `>=3.50.0` where it
  names Flutter, and Dart `>=3.14.0 <4.0.0`. `flutter3d_build`'s
  `flutterFloor` is `'3.50.0'`, `dartFloor` is `'3.14.0'` and
  `dartTested` is `'3.14.2'`, and the projects `init` writes ask for the
  same.
- **Four closed sets are open.** `flutter3d_game`'s `CloudFetch` and
  `CloudPut` are `abstract final` classes instead of sealed ones, so a
  minor can add an answer a store gives (a conflict, a write accepted and
  not yet kept); the cases and their fields are unchanged, and `SaveSync`
  reports an answer it has no step for as `SyncOutcome.refused`.
  `flame_flutter3d`'s `GridHeading` and `flutter3d_core`'s
  `ShadowCasterFaces` are classes with constants instead of enums; their
  constants, `values`, `name` and `byName` are as they were, and `index`
  is gone. A `switch` over any of the four needs a wildcard.
- **`TextureType.values` grows by `texture2DArray`** at its end,
  flutter_gpu's value from Flutter 3.50. The set was already open, so a
  `switch` over it has a default; a copy of the list adds it.
- **Versions move.** `pluginAuthorMcpVersion`, `editorMcpVersion`,
  `modelMcpVersion`, `projectMcpVersion`, `simMcpVersion` and
  `renderMcpVersion` are `'1.0.0-rc.4'`, and
  `flutter3dBuildVersionConstraint` is `'^1.0.0-rc.4'`. A client that
  compared one with a literal reads the new number.
- **`webGpuEngineShaders` is declared in `flutter3d_shaders`**
  (`engine_wgsl.dart`), so the native wgpu device can be opened over it
  without Flutter. `flutter3d_webgpu`'s `engine_shaders.dart` exports it
  under the same name, and code that imports it compiles and runs
  unchanged; only a tool that reads declarations sees the move.

One change is not a break today but changes how to read a version: the
Flame bridges (`flame_flutter3d`, `flame_flutter3d_audio`,
`flame_multiplayer`, `flame_multiplayer_dashwire`) go out with the engine
up to 1.0.0, and after it their major follows Flame's. They ask for the
engine with a caret on its major, so every 1.x of the engine resolves
under them.

Every entry, with what to do about it, is in the
[migration guide](https://flutter3d.pleion.dev/reference/migrating-to-1.0/).

### Coming from 0.8

The same commands. `migrate` reads the release your project is on from
its `pubspec.lock` and applies every table after it in one run.
From 0.8 to rc.4 the API changed in 3305 places, 387 of them left to
you; 392 are backend internals no application called.

### What is new

The full list is in each package's CHANGELOG, under `1.0.0-rc.4`. These
are the ones I expect people to notice first.

- **A scene in a window of its own, in plain Dart.** `flutter3d_window`
  (new) opens a GLFW window through `dart:ffi` and runs the wgpu drawing
  device, the renderer, a fixed-step `EngineLoop` and its input in it
  until the window is closed. `runWindowed` starts it and `dart run` ends
  cleanly; there is no Flutter anywhere in the graph. `WindowInput` maps
  keys, the mouse and any gamepad with a standard mapping onto the
  engine's input model. It runs on macOS so far; elsewhere `runWindowed`
  refuses with `WindowUnavailableException`, saying there is no window.
- **The wgpu drawing device presents into a surface and has what wgpu
  has.** `WgpuDrawing.createSurface` draws into a window's native handle,
  and a frame in flight during a resize is stretched rather than
  refused. The device gained occlusion queries, render bundles, storage
  buffers and textures in render stages, indirect dispatch, mapped and
  synchronous buffer reads, cube-array and 1D textures, and border
  colours. Its conformance run on Metal went from 109 passed and 16
  declined to 118 and 7, and the seven are what wgpu-native lacks there.
- **wgpu on Vulkan is in CI.** The drawing device's contract suite and
  its golden set run on Mesa's lavapipe in the `test` stage
  (`wgpu-lavapipe`, `goldens-wgpu`), on Mesa 26 or later, and in a
  matching GitHub Actions job. Of the 130 scenes, 127 are within 0.42% of
  Impeller's frame; the other three are held to budgets of their own on
  lavapipe only. The GitHub job is new with this tag; its first run is the tag's.
- **visionOS draws an immersive space through wgpu (experimental).** A
  native visionOS app opens a full `ImmersiveSpace` through
  CompositorServices, and the engine's `Renderer` draws each frame from
  Dart, through each view's pose and projection, into the compositor's
  textures with `WgpuDrawing.createCompositorTarget`, depth included.
  `examples/visionos_immersive` ran so in the visionOS 27.0 simulator: one
  view, a lit floor and a cube. It has not run on a device yet, two eyes
  have not been drawn, and the Flutter engine it uses is the
  iOS-simulator binary relabelled for visionOS, which is not a build
  Flutter supports. It is outside the support table, with no promise of a
  fix. Separately, an iOS build of the engine installs and draws through
  Impeller on visionOS as an iPad app (Best effort); tvOS does not run
  the engine.
- **Compute runs where the device has it, and in Dart where it does
  not.** A frame's compute goes to the drawing device when it has compute
  shaders (WebGPU in the browser, the wgpu device), then to the wgpu
  sidecar on the desktops, then to the CPU executor, the kernels
  translated to Dart. `platformDevices()` now registers the sidecar on
  the desktops and the CPU executor in the browser, so Impeller on
  Flutter stable computes on the GPU beside it and WebGL2 computes in
  Dart instead of reporting compute unsupported. Android and iOS on
  Impeller compute on the CPU. `BackendChoice.computeExecutors` says
  where a device's frames computed, for a bug report.
- **Compute on Impeller, behind a flag.** With
  `hooks: user_defines: flutter3d_impeller: impellerCompute: true` and a
  Flutter whose flutter_gpu has the compute pass (beta from
  3.51.0-0.1.pre), the build hook translates the engine's compute stages
  to GLSL (`ComputeKernel.toGlsl`) and compiles them with `impellerc`, and
  the device computes on Metal and Vulkan. On stable nothing changes and
  a compute call says what is missing. Nothing about it is promised on
  stable yet.
- **The first step off Flutter.** `flutter3d_foundation` has its own
  `LogicalPoint`, `LogicalSize` and `LogicalRect`, and `ValueSignal` and
  `SettableSignal` where a package without Flutter used `ValueListenable`
  and `ValueNotifier`; `flutter3d` crosses each to Flutter's and back.
  `KeyCode` in `flutter3d_sim` is one table of keys for a Flutter view
  and a GLFW window, numbered as Flutter's `LogicalKeyboardKey.keyId`, so
  saved bindings mean the same key in both. Every package is now either
  plain Dart or a named Flutter adapter; `flutter3d_samples` declares no
  Flutter SDK any more.
- **Windows tries wgpu first.** On Windows `flutter3d_app` tries wgpu,
  then Impeller, then the software rasteriser; rc.3 tried Impeller
  first. Linux keeps Impeller, then wgpu, then the CPU.
- **Long sessions hold bounded caches.** A frame capture keeps at most
  64 MiB of pixels unless you say otherwise, anisotropic sampler variants
  are capped at 64, `FieldPass` keeps at most 16 kernels linked, and
  `ProjectModelDocument` lets old mesh versions go. `MemoryReport.counters`
  says what the caches hold and what they let go, and a report has a
  `MemoryCategory.caches` of its own, filled by WebGPU, wgpu, WebGL and
  Impeller. Pipelines moved there from `shaders`.
- **A device that does not open says why.** `DeviceReport` lists every
  backend tried and each reason it was turned down (a refusal, a missing
  feature, a short limit), on `DeviceUnavailableException.report`,
  `BackendChoice.report` and `Flutter3dViewFailure.deviceReport`.
- **`flutter3d_effects` builds from the pub cache.** rc.3's build hook
  looked for a package config above the package and failed for any app
  that depended on it from pub.dev; rc.4 keeps the bundles the archive
  ships.
- **A view sets its frames in flight.** `ViewSettings.pacing` sets the
  renderer's pacing before each frame, so a phone game asks for two
  frames in flight without reaching into the renderer. Frame pacing is
  held by tests on the software rasteriser and on wgpu.

### The support policy

SUPPORT.md now has the rules for after 1.0, so they are written down
before anyone depends on them:

- **Which releases get fixes.** The newest minor gets every fix, as a
  patch. The minor before it gets fixes for crashes, data loss and
  security problems for three months after its successor ships.
- **There is no LTS in 1.x** unless users ask for one. If one is ever
  named, it is named in SUPPORT.md and its CHANGELOG on the day it ships,
  with the date its fixes stop.
- **The Flutter floor** moves only in a minor, never in a patch, and a
  1.x minor may raise it as far as the Flutter stable current when it
  ships. A project on an older Flutter keeps resolving the minor before.
- **On Windows, wgpu-native is the path the engine stands behind**, then
  Impeller, then the CPU. Neither Direct3D 11 nor Direct3D 12 is promised
  by name: wgpu picks the API on a given machine, and Flutter picks it
  under Impeller.
- **Deprecations** stay until the next major, and at least six months
  after the release that deprecated them.

### What is not proven yet

- **Phones and the Chromebook.** rc.3's notes said the phone matrix and
  the Chromebook run are what rc.4 is for. Neither is in the tree. They move to rc.5.
- **Windows.** Nobody has played a game on Windows yet; the Windows
  session from rc.3's list has not happened. Direct3D 12 has its golden
  run on WARP configured and it has not run.
- **The window on Linux and Windows.** `flutter3d_window` runs on macOS
  only, and only the Metal layer has been drawn into. The wgpu device on
  Vulkan has run on lavapipe only, not on a Linux machine with a GPU.
- **visionOS on a device.** The immersive space has run in the simulator
  only, with one view.
- **Compute on Impeller** is checked on Metal with Flutter
  3.51.0-0.3.pre. Windows and Linux on the sidecar are checked by code.
- **The model hub.** rc.3's notes said the public hub server and its
  mirror go up in rc.4. The server is built and not deployed; the 1.0.0
  tag waits for it.
- **Tests.** The tree has 17761 tests across 66 packages and 17
  applications. Both tests that failed at the rc.3 tag are fixed:
  `share_ghost`'s server builds again, and `temporal_contact_shadow`
  never passed its copied threshold, so it now counts the pixels that
  move over a whole period, against a measured bound.
- **Nightly.** rc.4 goes out on a green structure check and the suites of
  the packages it changed; the GPU nightly has not run on the tagged
  commit yet.
- **The rest of the freeze.** ROADMAP.md lists passes still to do:
  privatizing symbols nobody outside uses, cutting the MCP tool list,
  room in the HAL and the second step off Flutter. They go to rc.5, the last
  candidate where an API may break.

### Links

- Packages: [pleion.dev on pub.dev](https://pub.dev/publishers/pleion.dev/packages)
- Documentation: <https://flutter3d.pleion.dev>
- [Migrating to 1.0](https://flutter3d.pleion.dev/reference/migrating-to-1.0/)
- Questions go to [Discussions](https://github.com/pleiondev/flutter3d/discussions),
  bugs to an [issue](https://github.com/pleiondev/flutter3d/issues/new/choose).
  Every one gets a first answer within three working days.
