# Support

What flutter3d runs on, how well each combination is looked after, and which
releases get fixes. From 1.0.0 the packages follow strict semver; the reasons
behind each promise here are in
[`tasks/1.0-stability.md`](tasks/1.0-stability.md), and the rules a change to
the API is held to are in [CONTRIBUTING.md](CONTRIBUTING.md#the-api-is-a-snapshot).

`dart run tool/structure.dart` checks this file against the tree: every
published pubspec declares `platforms:`, the table of packages below says the
same thing each pubspec says, and every package that implements
`GraphicsDevice` is named here as a backend.

## Where to ask, and when to expect an answer

- **A question, or an idea:** [Discussions](https://github.com/pleiondev/flutter3d/discussions),
  in Q&A for "how do I" and Ideas for what flutter3d should do next.
- **A bug:** an [issue](https://github.com/pleiondev/flutter3d/issues/new/choose).
  A recorded run (`run.verify`, in SECURITY.md) or a scene that shows it is
  the report that gets fixed fastest.
- **A vulnerability:** never in public. [SECURITY.md](SECURITY.md) says how.

Every issue and every discussion gets a first answer within three working
days. That first answer may only be "reproduced, it is on the list"; a fix
comes when the release rules below allow it, not on a deadline.

## Platforms and backends

Four levels, and the difference between the first two is whether a machine
checks it on every push:

- **CI**: tested on every push by `.github/workflows/ci.yml` or `tool/ci.sh`.
  A regression fails the build.
- **Supported**: works and is fixed in a patch when it breaks, but what
  proves it is a person with a device, not CI. CI may still build it.
- **Best effort**: built, and expected to work, with nobody having played
  it yet. A report is welcome and a fix may wait for a minor.
- **No**: does not work, or does not exist on that platform.

One more mark stands for a cell whose level is not decided yet: **To verify**
means expected to work, with a run on real hardware planned and not yet
done. It is read as Best effort until that run says otherwise.

| Platform | Impeller (Metal) | Impeller (Vulkan) | Impeller (OpenGL ES) | WebGL2 | WebGPU | CPU |
|---|---|---|---|---|---|---|
| macOS | Supported | No | No | | | Supported |
| iOS | Best effort | No | No | | | Best effort |
| visionOS (as an iPad app) | Best effort | No | No | | | Best effort |
| tvOS | No | No | No | | | No |
| Android | No | Supported | Best effort | | | Best effort |
| Windows | No | Best effort | Best effort | | | Best effort |
| Linux | No | No | No | | | CI |
| Web (Chrome) | | | | CI | Supported | Best effort |
| Web (Chrome on Windows) | | | | To verify in the Windows session (ANGLE on Direct3D 11) | To verify in the Windows session (Dawn on Direct3D 12) | Best effort |
| Web (Safari, Firefox) | | | | Best effort | Best effort | Best effort |

A blank cell is a backend that cannot exist there: Impeller is not in the
browser, and the browser APIs are not on a native platform.

**The backends are packages.** Impeller is `flutter3d_impeller`, WebGL2 is
`flutter3d_webgl`, WebGPU is `flutter3d_webgpu`, the software rasteriser is
`flutter3d_cpu`, and wgpu-native is `flutter3d_wgpu`, which holds the compute
sidecar and, since 1.0.0-rc.3, `WgpuDrawing`, the device that draws (below,
under Linux and Windows). The engine names none of them (a structure rule holds that),
and `flutter3d_conformance` runs one suite against each.

What sits behind each level:

- **macOS, Metal.** The golden sets are recorded and compared here through
  `packages/flutter3d/tool/golden.sh`, by hand, on a Mac with a GPU. CI's
  `macos` job resolves, analyses and runs the structure scan, and its `pacing`
  job plays a recorded run through Impeller and fails on a frame over 50 ms;
  that job reports and does not block yet, because no hosted runner has shown
  it can drive the GPU. The night (`tool/nightly.sh`)
  runs what a hosted runner cannot on one Mac with a GPU: the Impeller
  goldens, conformance on Metal, the sample plugin's render checks and pacing
  on the Mac, then, with a Galaxy A55 on USB, the shooter, the platformer and
  the racing game on it, where a p99 over 33.3 ms turns the night red. The
  Mac's ledger counts the green nights in a row against the seven 1.0.0 waits
  for. README's nightly badge is GitHub's half (`nightly.yml`: Impeller on
  Linux through OpenGL ES), which has no GPU in it and counts no nights; it
  says "stale" after 48 hours without a run. Last run by hand
  on 2026-10-27 at `d9884be27`, on an Apple-silicon Mac:
  `flutter3d_impeller/tool/conformance.sh` 72 passed, 0 failed, 49
  declined (the 121 checks; the declines are what flutter_gpu does not
  have, such as compute, multiview and array layers), and the Impeller
  golden set as it stood that day, 124 of 124 scenes with 0 differing pixels.
  It holds 130 scenes now, and that run predates the last six.
- **iOS, Metal.** CI builds four demos with `flutter build ios --no-codesign`.
  They run clean in the simulator; no physical device has run them. The
  release IPA of `flutter3d_app/example` is 12.1 MiB against a 25 MB
  target (`tool/ipa_size.sh`, 2026-10-27; the quickstart has the bytes).
- **visionOS, Metal, as an iPad app.** Flutter builds no visionOS target of
  its own; an iOS app runs on Apple Vision Pro in its iPad compatibility
  mode, with the iOS engine, so the shader bundle's iOS Metal variant is the
  one it loads and the build hooks see an iOS target. Nothing in the bundle
  or the hooks is visionOS's own. Checked on 2026-12-09 with Flutter 3.50.2
  and Xcode 27.0: `apps/flutter3d_demo_dungeon` built with
  `flutter build ios --simulator --debug`, installed with `simctl install`
  in the visionOS 27.0 simulator (Apple Vision Pro) and played its first
  room through Impeller; no headset has run it. A visionOS-native app
  (immersive space, RealityKit) is not what this is.
- **visionOS, immersive space through wgpu: experimental.** Not a level of
  the table: a path outside the release, with no promise of a fix. A native
  visionOS app opens a full `ImmersiveSpace` (CompositorServices), wgpu-native
  built for visionOS from the pinned release's source with flutter3d's edits
  (`packages/flutter3d_wgpu/tool/build_wgpu_native_visionos.dart`) is the
  drawing device, and a headless Flutter engine, its iOS-simulator binary
  relabelled for visionOS, runs the Dart: the engine's `Renderer` draws the
  scene through each view's pose and projection from CompositorServices, and
  `WgpuDrawing.createCompositorTarget` (ABI 10) draws the frame into the
  drawable's colour and its distances into the drawable's depth.
  `examples/visionos_immersive` ran so in the visionOS 27.0 simulator on
  2026-12-09 (mono, one view, a lit floor and cube); no headset has run it,
  two eyes have not been drawn, and the relabelled engine is not a build
  Flutter supports.
- **tvOS: no.** Flutter has no tvOS target and ships no tvOS engine, and an
  iOS app does not install on Apple TV: the tvOS 27.0 simulator refuses the
  same `Runner.app` because it declares device families 1 and 2 and the
  device is family 3 (2026-12-09). The shader bundle itself would serve a
  third-party tvOS embedder through the iOS Metal variant; nobody has tried
  one.
- **Android, Vulkan.** CI builds four demos as APKs. The release APK of
  `flutter3d_app/example` for arm64 is 29.8 MiB against a 32 MiB target,
  raised from 20 MiB because on mobile the app links wgpu-native beside
  Impeller and its selected shaders are 7.3 MB (2026-10-27; the quickstart
  has the bytes). The platformer has been
  played on a Galaxy A55, where Impeller chose Vulkan by itself. Impeller's
  OpenGL ES fallback has not run on a real device. **It needs OpenGL ES 3**
  (since 1.0.0-rc.5): on a device with ES 2 alone no stage compiles and
  Impeller draws nothing. Wireframe is missing there, and the device says so
  through `features`.
  On an emulator's software GPUs both backends pass every conformance check
  they are asked (2026-10-27, `doc/parity/android-emulator.md`): OpenGL ES
  through ANGLE on SwiftShader 64 passed, 0 failed, 58 declined, and Vulkan
  on SwiftShader 70 passed, 0 failed, 52 declined. Those runs were of
  stages in GLSL ES 1.00; since 1.0.0-rc.5 Impeller's OpenGL ES path
  compiles every engine stage as GLSL ES 3.00 (held by
  `flutter3d_impeller`'s `gles_language_test` through glslang), and no
  conformance run of those is recorded yet. The stages leave the
  `gl_FragDepth` write out there, so the path does not list
  `DeviceFeature.fragmentDepth`, and the renderer draws every caster into
  each redrawn shadow tile there instead of copying a static atlas. The same
  path has no primitive strips, picks without a depth, and refuses `r8g8`
  and eight-bit sRGB textures, which a video texture answers by converting
  on the host.
- **Windows.** CI builds the five games and the editor, and runs the native
  physics core's tests under MSVC. The racing and shooter tapes are played
  on that MSVC build on every push to main and held to the Mac's digests
  (`.github/workflows/tape_parity.yml`, the MSVC/x64 column of
  `doc/parity/c-core.md`; Linux x64 with clang beside it). Nobody has played
  a game on Windows yet.
  **Which API Impeller draws through there is Flutter's choice**, not
  flutter3d's: Flutter 3.47 made Impeller the default renderer on Windows
  ([flutter#188140](https://github.com/flutter/flutter/pull/188140), in the
  [3.47.0 release notes](https://docs.flutter.dev/release/release-notes/release-notes-3.47.0)),
  and where a machine has no usable Vulkan it falls back to OpenGL ES
  through ANGLE on Direct3D 11
  ([flutter#187288](https://github.com/flutter/flutter/pull/187288), same
  release, which fixed a black screen on that path). Which of the two a
  given machine takes, and whether `flutter_gpu` behaves the same on both,
  is checked in the Windows session (D56); until then both cells stay Best
  effort. That session also runs the WebGPU and WebGL2 suites in Chrome on
  a real GPU, which is Dawn on Direct3D 12 and ANGLE on Direct3D 11.
  What it installs, plays and writes down is fixed beforehand in
  [`doc/windows-session.md`](doc/windows-session.md), with the report form
  at its end; a filled-in report goes under `doc/windows/`, and a Windows
  cell in the table above changes only together with one.
  Direct3D 12 itself is already in CI in one place: the wgpu sidecar's
  compute and sharing checks run on `windows-latest` through WARP, the
  software Direct3D 12 adapter (the `wgpu-warp` job), which also runs the
  wgpu drawing device's contract suite and its golden set against the
  Metal and Impeller sets.
  **On Windows, wgpu-native is the path the engine stands behind, and
  Impeller comes second.** Neither Direct3D 11 nor Direct3D 12 is promised
  by name: wgpu picks the API on a given machine, and Flutter picks it under
  Impeller. Since 1.0.0-rc.4 that is also the order `flutter3d_app` tries
  them in there: wgpu, then Impeller, then the CPU.
- **Linux.** Every test suite in the repository runs here, and the `render`
  job draws every golden scene through the CPU backend under Xvfb. The
  embedder keeps Flutter GPU off unless the engine is given
  `--enable-flutter-gpu`, and Impeller's OpenGL ES backend refused the
  shaders that read `gl_VertexID`; since 1.0.0-rc.1 no stage reads it on that
  target (the index is an attribute there), and `tool/ci.sh` runs the
  conformance harness through Impeller under Xvfb on every Linux run. Until
  that run is green and a game has been played on a Linux desktop, a Linux
  game draws through the CPU backend unless its runner turns Flutter GPU on.
- **Linux and Windows, wgpu-native (since 1.0.0-rc.3).** `flutter3d_wgpu`
  also draws: the engine's WGSL on Vulkan, Direct3D 12 or Metal, presented
  by copy into a Flutter image, with no runner code. `flutter3d_app` offers
  it on Linux after Impeller and before the CPU, and on Windows first,
  before Impeller (since 1.0.0-rc.4; it was second there in rc.3). The whole
  conformance suite passes on it on Metal here, with four samples and
  indirect draws, and its golden set (all 130 scenes, recorded on Metal;
  the grass stages' blocks past the device's dynamic-offset limit are bound
  statically) holds against Impeller's. On Vulkan it has run on Mesa's
  lavapipe only, in a Linux arm64 container on a Mac on 2026-12-09
  (`tool/wgpu_vulkan_docker.sh`, the same as `wgpu-lavapipe` and
  `goldens-wgpu` in .refchain/ci.yml). The contract suite passes whole on
  Mesa 26.2.8; Mesa 25.0.7, Debian trixie's, fails one check, an
  anisotropic sampler read with no derivatives, which returns the wrong
  texel there and the right one on 26.2.8 and on Metal. All 130 recorded
  scenes draw; against Impeller, 127 are within 0.42% of the frame (59 with
  no pixel past the channel tolerance against the Metal set, the rest
  under 0.22% but for the two scenes whose Metal set is already further,
  `alpha-to-coverage` 0.565% and `billboard-labels` 0.494%), and three are
  past it, each lavapipe's own: `taa-railing-kdop16` 1.98% (bar edges; the
  same scene is wgpu's one gap to Impeller on Metal too, 0.11%),
  `motion-blur-spin` 0.86% (speckle inside the blur, where fifteen filtered
  reads a pixel meet llvmpipe's filtering arithmetic) and
  `anisotropic-floor` 0.50% on Mesa 25.0.7, 1.07% on 26.2.8 (the distant
  floor, where the anisotropic footprint is the implementation's choice).
  `flutter3d_app/test/wgpu_parity_test.dart` makes that comparison for any
  adapter's frames, and both runs are in the refchain host's `test` stage
  since 1.0.0-rc.4 (`wgpu-lavapipe`, `goldens-wgpu`): every scene is held
  to the 0.42% line but those three, which on lavapipe only are held to
  budgets a little above what was measured (2.1%, 0.95% and 1.15%), and the
  runner needs Mesa 26 or later. Direct3D 12 has the same golden run on WARP configured
  (`wgpu-warp` on GitHub, `goldens-wgpu-dx12` on the refchain host) and has
  not run yet. So Linux stays at "GPU, presented by copy: to verify" and
  Windows where it is until a Linux machine with a GPU and a Windows
  machine on Direct3D 12 have drawn the set. The
  drawing device computes too, and a frame places its compute there before
  the sidecar; since 1.0.0-rc.4 it also has storage in render stages,
  multi-draw-indirect, timestamp and occlusion queries, render bundles,
  indirect dispatch, mapped and synchronous buffer reads, cube arrays, 1D
  textures and border colours, and the conformance suite declines on Metal
  only what wgpu itself lacks there: separate stencil masks per face, a
  viewport past the target, pipeline statistics (Vulkan and Direct3D 12
  only), zero-copy sharing (no external memory in wgpu-native's C API), and
  multiview outside the build that asks for it.
- **Web, WebGL2.** `flutter test --platform chrome` runs the conformance suite
  and the parity comparison in headless Chrome, and CI builds the dungeon demo
  with `--wasm`. The WebGL2 device converts a YUV video frame on the host,
  since it cannot write a texture in the planes' formats; a `<video>`
  element is still copied on the GPU.
- **Web, WebGPU.** The default backend of a browser build since 1.0.0, with
  WebGL2 as the fallback when no adapter is handed out. Its golden set is
  compared by hand in Chrome with a GPU. CI runs the same suite, but headless
  Chrome on the runner returns no adapter, so the suite declines there rather
  than drawing. That is why it is not marked CI.
- **CPU.** Plain Dart, so it runs wherever Dart does, and its output is the
  same bits on every machine: it uses only the arithmetic IEEE 754 rounds one
  way. It is marked CI only where CI runs it.

**The native physics core** (`flutter3d_physics_native`) is not a graphics
backend, but it is native code: CI tests it on Linux, on Windows under MSVC,
and in Chrome as WebAssembly under both dart2js and dart2wasm, with and
without threads.

**Rapier** (`flutter3d_physics_rapier`, since 1.0.0-rc.3) is a second
physics backend over the same contract, built by its hook from a pinned
prebuilt release where the checksum matches and by `cargo` where Rust is
installed; with neither it builds nothing and `RapierPhysics.isAvailable` is
false. In the browser it runs as WebAssembly under dart2js and dart2wasm,
bit for bit the native library's steps, once `await RapierPhysics.load()`
has fetched the module. The prebuilt table names macOS (arm64 and x86_64)
and iOS (device, and the arm64 simulator); every other target builds with
`cargo` until the release workflow fills the table, and a build that finds
no prebuilt file says which target, which release and why before it falls
back.

**XR (since 1.0.0-rc.3).** WebXR: immersive VR and AR and inline on WebGL2
and WebGPU through `WebXrSession`; a session begins from a user gesture,
the picture is copied into the browser's layer and shown one browser frame
late; depth occlusion is in and proven headless, not yet on a device, and
light estimation, scene meshes, eye gaze and layers are refused.
OpenXR (Quest, Android XR, Pico; SteamVR or Monado on Windows and Linux)
through `flutter3d_openxr`: built and tested headless, the frame copied
through host memory, not yet measured on a headset; its Windows and Linux
shim has not been compiled here.
Both eyes in one pass: Quest Browser and WebXR through WebGL2
`OVR_multiview2`; native OpenXR (Quest, Android XR, SteamVR/Monado) through
wgpu when the app sets `hooks: user_defines: flutter3d_wgpu: multiview: true`
(needs cargo and libclang at build time) and passes `xrDevices()` to
`Flutter3dView`; Impeller draws the eyes a viewport at a time. The wgpu
multiview build was compiled and drew a stereo pair in one pass on an Apple
M3 Pro through Metal (2026-12-07); wgpu has no multisampled array textures
on Metal, so there the pass draws a sample a pixel and the frame says so.
Not yet run on Vulkan or Direct3D 12, nor on a headset.

**What the device says (since 1.0.0-rc.3).** The thermal state is read on
iOS, macOS and Android 11 and later, the thermal headroom on Android 12
and later, Low Power Mode on iOS and macOS only. Gamepad rumble works on
Android, iOS, macOS and in Chrome, not on Windows or Linux. ASTC textures
are built only when a project asks for them; a hook never picks them by
itself.

**Compute on Impeller.** `flutter_gpu` on the supported Flutter stable has
no compute pass; flutter3d computes on the wgpu sidecar there on the
desktops, and on the CPU on Android and iOS (the table below). Upstream
merged one (flutter/flutter#193805, 2026-10-26), and it is on Flutter beta
from 3.51.0-0.1.pre. Since 1.0.0-rc.4 a build on such a beta computes on
Impeller behind a flag, the user define `impellerCompute` (see "Flutter
GPU" below); this is not promised on any stable until a stable carries the
pass. On Flutter stable the Impeller device leaves `DeviceFeature.compute`
out of `features`, and a compute call is refused with
`UnsupportedCapabilityException` naming the missing pass. Our own proposal
([docs/upstream/flutter_gpu_compute_pass.md](docs/upstream/flutter_gpu_compute_pass.md))
is superseded and will not be filed.

**Where compute runs (since 1.0.0-rc.4).** A frame's compute goes to the
first of three places that takes its kernels: the device that draws, where
it has compute shaders; the wgpu sidecar beside it, on the desktops; the
CPU executor, the kernels translated to Dart, everywhere. The application's
`platformDevices()` registers the sidecar and the CPU executor; nothing
above the hardware layer chooses.

| Backend | Compute runs | Checked |
|---|---|---|
| WebGPU (browser) | directly, on the device (WGSL) | headless Chrome on a Mac |
| wgpu drawing device (Linux, Windows) | directly, on the device (WGSL) | on Metal on a Mac |
| Software rasteriser | directly, on itself, in Dart | VM |
| Impeller, Flutter stable, macOS, Windows, Linux | on the wgpu sidecar (Metal, Direct3D 12, Vulkan); on the CPU where wgpu will not start | `--enable-impeller` on Metal on a Mac; Windows and Linux by code |
| Impeller, Flutter beta with `impellerCompute` (Metal, Vulkan) | the engine's own stages directly on Impeller; kernels loaded at run time beside it, as on stable | the engine's stages on Metal, Flutter 3.51.0-0.3.pre |
| Impeller, Flutter stable, Android and iOS | on the CPU, in Dart | by code, with a stand-in device |
| Impeller on OpenGL ES (Android) | on the CPU, in Dart: OpenGL ES has no compute, on beta too | by code |
| WebGL2 (browser) | on the CPU, in Dart; no sidecar in a browser | headless Chrome on a Mac |

The conformance kernels (a prefix sum, a particle step, skinning, a blur and
a uniform block with a shared tile) give the same bytes on every row,
held by `flutter3d_app/test/compute_matrix_test.dart` and
`compute_matrix_web_test.dart`, which also run them on every other
executor the frame has. Kernels that divide or use `sqrt`, `sin`, `cos` or
`pow` stay within `kernelTolerances` instead. Where a frame's compute went
is in `BackendChoice.of(device)`: `computeExecutors`, in the order they are
tried, `computePassedOver` for a sidecar that would not start, and
`describe()` for a bug report; a step whose kernels one device refused is
a `ComputeFallback` on `FrameCompute.fallbacks`. A browser build that runs
no compute, or only on WebGPU, can leave the CPU executor out with
`--dart-define=FLUTTER3D_CPU_COMPUTE=false`.

**Hub references** (`hub:<uuid>@<n>`, `HubAssetSource`) are for examples
and prototypes; an application in production vendors its models with
`flutter3d doctor vendor <reference>`. Until models.pleion.dev and its
mirror are deployed, a hub reference reads only from a device's cache. A
refusal names the host that gave it, and a 429 from the hub sends the
client to the mirror.

### Not measured yet

Some numbers an application team asks for before choosing an engine have
not been taken yet. Nothing here claims them; each is measured on real
hardware before rc.5 is published, and written here when it is:

- **Long runs.** No soak has been recorded: not two hours on a phone, not
  a kiosk-like scene left for a working day on Windows or in Chrome. A view
  meant to run for weeks should be watched through `Renderer.memoryReport()`
  until those graphs exist.
- **Time to the first frame on phones.** Cold start to the first presented
  frame on an Android phone and an iPhone, with and without `warmUp`, is
  not recorded. Chrome's is, on a Mac: `doc/pacing/first-frame-chrome.md`.
- **Heat.** How quality holds up as a phone warms has not been measured.
  The quality policy reads the device's thermal pressure when the
  application hands it to `AdaptiveQuality.recordFrame(thermalPressure:)`;
  no phone has yet shown it lowering a tier before it throttles.
- **Chromebooks.** No low-end Chromebook has run a scene; WebGL2 there is
  Best effort like any other browser. The Chromebook run and the phone
  matrix gate 1.0.0-rc.4, not rc.3.

## Packages and platforms

What each published package declares in its pubspec. Packages without `web`
run on Flutter's native platforms; most of the ones marked that way reach
`dart:io` or `dart:isolate` from a public library, and the comment above
`platforms:` in the pubspec says where.

| Package | Platforms |
|---|---|
| `flutter3d` | android, ios, linux, macos, web, windows |
| `flutter3d_app` | android, ios, linux, macos, web, windows |
| `flutter3d_audio` | android, ios, linux, macos, web, windows |
| `flutter3d_audio_core` | android, ios, linux, macos, web, windows |
| `flutter3d_build` | linux, macos, windows |
| `flutter3d_build_hooks` | linux, macos, windows |
| `flutter3d_camera` | android, ios, linux, macos, web, windows |
| `flutter3d_conformance` | android, ios, linux, macos, web, windows |
| `flutter3d_conformance_render` | android, ios, linux, macos, web, windows |
| `flutter3d_core` | android, ios, linux, macos, web, windows |
| `flutter3d_cpu` | android, ios, linux, macos, web, windows |
| `flutter3d_editor_core` | android, ios, linux, macos, web, windows |
| `flutter3d_editor_play` | linux, macos, windows |
| `flutter3d_editor_widgets` | android, ios, linux, macos, web, windows |
| `flutter3d_education` | android, ios, linux, macos, web, windows |
| `flutter3d_education_lti` | android, ios, linux, macos, web, windows |
| `flutter3d_effects` | android, ios, linux, macos, web, windows |
| `flutter3d_elements` | android, ios, linux, macos, web, windows |
| `flutter3d_fields` | android, ios, linux, macos, web, windows |
| `flutter3d_foundation` | android, ios, linux, macos, web, windows |
| `flutter3d_game` | android, ios, linux, macos, web, windows |
| `flutter3d_game_kit` | android, ios, linux, macos, web, windows |
| `flutter3d_game_physics` | android, ios, linux, macos, web, windows |
| `flutter3d_game_platformer` | android, ios, linux, macos, web, windows |
| `flutter3d_game_racing` | android, ios, linux, macos, web, windows |
| `flutter3d_game_shooter` | android, ios, linux, macos, web, windows |
| `flutter3d_game_strategy` | android, ios, linux, macos, web, windows |
| `flutter3d_game_ui` | android, ios, linux, macos, web, windows |
| `flutter3d_hardware` | android, ios, linux, macos, web, windows |
| `flutter3d_hub` | android, ios, linux, macos, web, windows |
| `flutter3d_impeller` | android, ios, linux, macos, windows |
| `flutter3d_level_scene` | android, ios, linux, macos, web, windows |
| `flutter3d_lints` | linux, macos, windows |
| `flutter3d_matter` | android, ios, linux, macos, web, windows |
| `flutter3d_mcp` | android, ios, linux, macos, windows |
| `flutter3d_mesh` | android, ios, linux, macos, web, windows |
| `flutter3d_model_core` | android, ios, linux, macos, windows |
| `flutter3d_net` | android, ios, linux, macos, web, windows |
| `flutter3d_net_webrtc` | android, ios, linux, macos, web, windows |
| `flutter3d_openxr` | android, linux, macos, windows |
| `flutter3d_particles` | android, ios, linux, macos, web, windows |
| `flutter3d_physics` | android, ios, linux, macos, web, windows |
| `flutter3d_physics_native` | android, ios, linux, macos, web, windows |
| `flutter3d_physics_rapier` | android, ios, linux, macos, web, windows |
| `flutter3d_plugin_api` | android, ios, linux, macos, web, windows |
| `flutter3d_plugin_runtime` | android, ios, linux, macos, web, windows |
| `flutter3d_post` | android, ios, linux, macos, web, windows |
| `flutter3d_samples` | android, ios, linux, macos, web, windows |
| `flutter3d_shaders` | android, ios, linux, macos, windows |
| `flutter3d_sim` | android, ios, linux, macos, web, windows |
| `flutter3d_sim_mcp` | linux, macos, windows |
| `flutter3d_stereo` | android, ios, linux, macos, web, windows |
| `flutter3d_testing` | android, ios, linux, macos, windows |
| `flutter3d_viewer_kit` | android, ios, linux, macos, web, windows |
| `flutter3d_voxel` | android, ios, linux, macos, web, windows |
| `flutter3d_webgl` | web |
| `flutter3d_webgpu` | web |
| `flutter3d_wgpu` | android, ios, linux, macos, windows |
| `flutter3d_window` | macos |
| `flame_flutter3d` | android, ios, linux, macos, web, windows |
| `flame_flutter3d_audio` | android, ios, linux, macos, web, windows |
| `flame_multiplayer` | android, ios, linux, macos, web, windows |
| `flame_multiplayer_dashwire` | android, ios, linux, macos, web, windows |
| `pad_input` | android, ios, linux, macos, web, windows |
| `flutter3d_pointer_lock` | android, ios, linux, macos, web, windows |

The desktop-only packages are tools for the machine a game is made on: the
build hook, the MCP servers an agent starts over stdio, the editor's Play
button, and the lints the analysis server runs. A game for a phone still uses
them while it is built; they never ship inside it.

## Versions

**Strict semver from 1.0.0.** A patch fixes bugs and adds nothing that
breaks. A minor adds. A break comes only in a major, after a deprecation.
Every public name is covered, with no experimental exceptions, and the
snapshot in each package's `api/` is what a release is compared against.
So is what a project builds with but never compiles against: the keys it
sets under `hooks: user_defines:`, the asset paths it bundles from
`flutter3d_generated/`, and the `dart run` entry points and `flutter3d`
flags its scripts call (`api/<package>.build` and
`api/flutter3d_build.cli`; CONTRACTS.md, "Build configuration", says
where the line is).
The bases code outside implements (a drawing device, a physics or audio
backend, a model decoder or writer, a network transport, storage, a
plugin) gain members in a minor only with a default body, so an
implementation written against 1.0 compiles against every 1.x; a structure
rule and one outside implementation of each, compiled in CI, hold that.

**Every public enum and sealed type is either open or closed for good**,
decided before 1.0.0 and held by a structure rule. An open set gains
members in a minor, so a `switch` over one in your code needs a wildcard
case. A set closed for good gains nothing before a major, and its doc says
why it cannot grow.

**`vector_math` is part of the contract.** The engine's signatures carry
its `Vector3`, `Matrix4` and `Quaternion`, and every package that uses it
asks for `vector_math: ^2.2.0`. If `vector_math` ships a major and the
engine moves to it, that is a major of the engine; its minors and patches
change nothing here.

**The engine ships under one major.minor.** The 65 packages of the shelf
share a major and a minor, now the release candidate `1.0.0-rc.3`, and ask
for `'>=1.0.0-rc.3 <1.1.0'` of each other, one minor, so a 1.1 of one never
resolves under a 1.0 of another; an application asks with a caret. A minor
or a major moves all of them together, the Flame bridges only up to 1.0.0
(below). A patch goes only to the package
that needs it, so after 1.0.0 `flutter3d_impeller` can be at 1.0.1 beside
the rest at 1.0.0: every sibling's `'>=1.0.0 <1.1.0'` reaches it, and
nobody downloads every unchanged package again for one fix. So read the
shelf's number as `1.0`, and each package's own patch from its CHANGELOG. Among them are the packages the candidate
brings: the game parts (`flutter3d_game_kit`, `flutter3d_game_physics`,
`flutter3d_game_ui`, `flutter3d_camera`), `flutter3d_build_hooks`, the post-processing families (`flutter3d_post`), the
foundation types every package shares (`flutter3d_foundation`), what a world
is made of (`flutter3d_matter`), the elements' simulation out of the effects
(`flutter3d_elements`), and
`flutter3d_mcp` and `flutter3d_education`, which took in four packages of
the 0.8 shelf (`flutter3d_lti` is `flutter3d_education_lti` now, outside
the promise, below). That constraint
admits the final 1.0.0 too, so it stays when 1.0.0 follows. The candidate
already keeps the promise above. **The interface packages are in lockstep
with the engine:** `flutter3d_plugin_api` and `flutter3d_hardware` carry
the engine's number and are released with it. Every engine package pins
`flutter3d_plugin_api` within its own minor, like any other sibling;
`flutter3d_hardware`, which has no internal library, is asked for with a
caret by every backend (`HAL.md`). A plugin or an
outside backend asks for them with a caret on the oldest minor whose API
it uses (`flutter3d_plugin_api: ^1.3.0`) and resolves on every later 1.x.
What a plugin may rely on across minors is held by `PluginApiVersion`,
which an engine checks at install and which moves its minor in the release
that adds to the plugin API (`flutter3d_plugin_api/API.md`, "The plugin
API version"). The file format schemas keep numbers of their own, each in
its file. The Wasm plugin ABI (`wasmPluginAbi` in
`flutter3d_plugin_runtime`, now 3, with render modules from 3; a host runs
a module of ABI 1 to 3) is numbered on its own as well: a module states
the ABI it was written for, and only a change to what a module may import
or export moves it. `pad_input` and `flutter3d_pointer_lock` name no
sibling and still carry the shelf's number: they are released with the
engine, so the number says which engine they go with.

**The Flame bridges are numbered after Flame:** `flame_flutter3d`,
`flame_flutter3d_audio`, `flame_multiplayer` and
`flame_multiplayer_dashwire`. Their API names Flame's types (`Component`,
`FlameGame`, `Vector2`), so a major of Flame is a major of theirs, and on
the engine's number Flame 2.0 would make every package 2.0. Up to 1.0.0
they go out as candidates with the engine, now at `1.0.0-rc.4`, and 1.0.0
ships with it. From then on each bridge has a number of its own: its
**major follows Flame's** (Flame 1.x, bridge 1.x; Flame 2.0, bridge 2.0.0,
and the engine stays where it is), and its minor and patch follow the
bridge's own changes, held to the same semver as the engine. A bridge
takes a new major only for a major of Flame or a break of its own, which
its CHANGELOG labels. Read a bridge's version as the Flame major it
works with, not as the engine it goes with: a bridge asks for the engine
with a caret on its major (`flutter3d: ^1.0.0-rc.3`), not within a minor,
so every 1.x of the engine resolves under it, and it names its Flame
(`flame: ^1.38.2`) in its pubspec. The bridges are uploaded after every
engine package and no engine package depends on one, so a release of
Flame holds nothing of the engine back. `flame_multiplayer` and
`flame_multiplayer_dashwire` name no Flame type yet; they are bridges by
name and by the games they serve, and keep the bridges' line with them.
`dart run tool/structure.dart` holds all of it: the caret, the order, and
the engine's number up to 1.0.0.

**Four packages are outside the 1.0
promise:** `flame_multiplayer_dashwire`, `flutter3d_lints`,
`flutter3d_editor_play` and `flutter3d_education_lti`. Their signatures
carry types of packages that are before 1.0 or take a major a year
(dashwire, `analysis_server_plugin` and the analyzer, `vm_service`,
pointycastle), so a release of one of those may break theirs in a minor;
their CHANGELOGs label such a break, and each still moves with its line's
releases: the last three with the engine's, `flame_multiplayer_dashwire`
with the bridges'. The number says what they go with, not that they are
held to its promise. One part of `flutter3d_lints` is held to it all the
same: the command line of `dart run flutter3d_lints:migrate`, its options,
exit codes and `--json` document, which `flutter3d migrate` runs in a
project and reads (`api/flutter3d_lints.cli`, CONTRACTS "Tools and the
command line"), and the names of its rules. Each of the four says it is
outside the promise in the first sentence of its pubspec description and
its README.

**One library follows another package's major:**
`package:flutter3d_audio/soloud.dart`, whose `adoptSoLoud` takes
`flutter_soloud`'s `SoLoud` engine. A major of `flutter_soloud` changes
that signature, so the library changes with it, in a minor of
`flutter3d_audio` that its CHANGELOG labels; the package's main library
names no `flutter_soloud` type and keeps the engine's promise.

**Which releases get fixes:**

- The newest minor gets every fix, as a patch.
- The minor before it gets fixes for crashes, data loss and security
  problems for three months after its successor is released.
- A major before the current one is treated as the minor before: its last
  minor gets those fixes for three months after the next major ships, and
  then nothing.

A fix to an older minor is a patch, so it keeps that minor's Flutter floor,
except for the `flutter3d_impeller` repair under "Flutter GPU" below.

**There is no LTS in 1.x** unless users ask for one: no 1.x minor gets a
longer window than the two above. If one is ever named, it is named here and
in its CHANGELOG on the day it ships, with the date its fixes stop, and its
fixes are patches like any other, so they do not raise its Flutter floor.

**Deprecations.** A deprecated name stays until the next major, and at least
six months after the release that deprecated it: a major that comes sooner
keeps the name. Each `@Deprecated` names the version it came in, the major it
goes in, and its replacement, and a structure rule checks the wording.

## The Flutter and Dart SDKs

- **The floor** every pubspec declares is Dart `>=3.14.0 <4.0.0` and, where a
  package names Flutter, `flutter: '>=3.50.0'`: the repository builds on
  Flutter 3.50, and the Dart floor is the 3.14 that Flutter 3.50 comes with,
  so every package is on language version 3.14. A structure rule keeps every
  package, and `doctor`'s `flutterFloor` and `dartFloor`, on the same floor.
  The Flutter floor was 3.44.0 until 1.0.0-rc.3, when the Impeller backend,
  which needs flutter_gpu API from 3.47, brought the rest up to 3.47.0; after
  rc.3 it moved to 3.50.0, whose flutter_gpu has 2D texture arrays and
  binding sets, so no part of the backend asks the running Flutter whether
  it has them. The Dart floor was 3.12.0 until rc.3 and moved to 3.14.0 with
  it.
- **What CI runs** is Flutter 3.50.2 on the stable channel, and Dart 3.14.2
  with no Flutter for the plain Dart packages (the `flat-dart` job). The
  floor itself, Flutter 3.50.0, has a job of its own (`floor`): analysis and
  the plain-Dart suites, through `tool/ci.sh --fast`. The applications, the
  browser suites and the goldens run on 3.50.2 only.
- **The next Flutter** is watched by a weekly canary
  (`.github/workflows/canary.yml`) that runs the same analysis and suites on
  the beta channel and opens an issue when it goes red, closing it when beta
  is green again.
- **Supported** is the Flutter stable CI runs and every stable release after
  it within the same Flutter major. A new Flutter stable is taken into CI in
  the next minor at the latest.
- **Raising the floor** is a minor, never a patch, with the one exception
  below. A 1.x minor may raise the Flutter floor as far as the Flutter
  stable that is current when it ships, and that is not a break: a project
  on an older Flutter keeps resolving the minor before it.
- **When minors ship.** After 1.0.0 a minor follows each Flutter stable
  release, two to four weeks after it, so about once a quarter.

## Flutter GPU

`flutter_gpu` is reached only from `flutter3d_impeller`. The hardware layer
and the engine name no graphics API, and structure rules hold both. After
1.0.0, every Flutter stable release is followed within two weeks by a patch
of `flutter3d_impeller` for it, and that patch changes no API. When a
Flutter release changes `flutter_gpu`, the repair is a patch of
`flutter3d_impeller` alone (1.0.1 beside the rest at 1.0.0, as "Versions"
above allows), and no other package's API or version changes. If that repair
cannot compile against the older Flutter, the patch raises
`flutter3d_impeller`'s own Flutter floor, which is the one exception to the
rule above, and its CHANGELOG says so.

**On Impeller, GPU memory returns through Dart's garbage collector.**
`flutter_gpu` has no call that frees a buffer or a texture, so `dispose` on
the Impeller backend drops the engine's last reference and the memory goes
back when the collector finds the object, not at the call. WebGL2 and WebGPU
free at `dispose`; the CPU backend's buffers are ordinary Dart memory. A scene that loads and drops large models on a
phone can therefore hold more GPU memory for a while than it uses; keep
models you will need again rather than reloading them. A request to
`flutter_gpu` for a native dispose is to be filed and linked here.

**Impeller reports a device loss only as its own `dispose`.** flutter_gpu
exposes no device-lost event, so a lost Metal or Vulkan device behind
Impeller is not told on `GraphicsDevice.lost` (filed with the flutter_gpu
dispose issue upstream). The wgpu sidecar reports wgpu-native's
device-lost callback as `DeviceLossReason.unknown` since 1.0.0-rc.2.

**Compute on Impeller, on Flutter beta only.** Set the user define in the
application's pubspec (or the workspace's):

```yaml
hooks:
  user_defines:
    flutter3d_impeller:
      impellerCompute: true
    my_game:            # the application's own name, for flutter3d_build's hook
      impellerCompute: true
```

The first key is for the bundle `flutter3d_impeller` ships; the second
for a project whose engine bundle is written by `flutter3d_build`'s hook
(`flutter3d_generated/shaders/`), which the device loads instead of the
shipped one. Both hooks compile the stages only on a Flutter with the
pass and read anything but a bool as a build error.

The Impeller device lists `DeviceFeature.compute` when all three of these
hold, and refuses every compute call with
`UnsupportedCapabilityException` naming the one that does not:

- the Flutter it is built and run with has flutter_gpu's compute pass
  (flutter/flutter#193805: Flutter beta from 3.51.0-0.1.pre, no stable yet);
- the context runs compute: Metal or Vulkan. Impeller's OpenGL ES backend
  has no compute, and is refused by name;
- the engine's bundle carries its compute stages. The hook that writes it
  (`flutter3d_impeller`'s, or `flutter3d_build`'s for a project bundle)
  compiles them in with the define and only on a Flutter with the
  pass, so the same pubspec builds on stable, where the define is ignored
  with a line in the build log.

What computes there: the engine's own compute stages (the splat sort and
the prefix sum), translated from the kernel language to GLSL and compiled
by `impellerc` at build time. A bundle of kernels loaded at run time
(`loadShaders` with kernel-language source) is refused on Impeller, since
nothing compiles it on the device, and a frame places that step on the wgpu
sidecar or the CPU. A compute pass binds storage buffers, uniform blocks and
sampled textures; storage textures, indirect dispatch and timestamp writes
are refused, as flutter_gpu's pass has none of them. Reading a buffer a
compute pass wrote goes through a copy into a texture, since a
`DeviceBuffer` has no read. Checked: the compute conformance checks
and the GPU splat sort against the CPU's on Metal on a Mac with Flutter
3.51.0-0.3.pre; Vulkan is not run yet.

A capability Impeller does not have yet is in the hardware interface anyway.
The Impeller device leaves it out of `features`, and a call to it throws
`UnsupportedCapabilityException`. When Flutter GPU gains it, it is filled in without a
change to the API.
