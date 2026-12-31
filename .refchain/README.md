# CI on the refchain host

`ci.yml` here says which job runs on which runner and when;
`tool/refchain_ci.sh` says what each job does and how it lives inside the
runner's sandbox. This page is what the runners need from whoever administers
them, which a job cannot install for itself because it is not root.

## Where each check runs

| job | runner | what | when |
|---|---|---|---|
| `fast` | linux | `tool/ci.sh --fast`: structure, format, analysis, the plain-Dart suites | every push; the merge request check |
| `full-checks` | linux | `tool/ci.sh --no-benchmarks --part checks`: structure, the shader tables and generators, Impeller on Linux under Xvfb, analysis, the publish check with `dart_apitool`, the services, the tools, the plugin templates | heads of main, 1.0.0, R3 |
| `full-packages` | linux | `--part packages`: every package's suite | heads of main, 1.0.0, R3 |
| `full-browsers-apps` | linux | `--part browsers,apps`: the browser suites in Chrome, the examples, the applications, the web build | heads of main, 1.0.0, R3 |
| `full-corpus-apps`, `full-corpus-site` | linux | `--part corpus-apps`, `--part corpus-site`: the 0.8.5 migration corpus, its applications and examples, and its guide pages | heads of main, 1.0.0, R3 |
| `benchmarks` | linux | the `benchmark` tag (wall-clock thresholds among it) and the frame's allocation count, alone on a runner that takes one job at a time | heads of main, 1.0.0, R3, after the rest; records, holds nothing |
| `goldens-cpu` | linux | the golden scenes through the software backend, under Xvfb | heads of main, 1.0.0, R3 |
| `wgpu-lavapipe` | linux | the wgpu drawing device through the contract suite, and the engine's frame drawn and copied, on Vulkan through Mesa's lavapipe (Mesa 26 or later) | heads of main, 1.0.0, R3 |
| `windows-native` | windows | the native physics suite under MSVC, the wgpu sidecar and drawing device (the contract suite among it) on WARP | heads of main, 1.0.0, R3 |
| `gpu` | macos | the Impeller goldens, the conformance harness, the sample plugin on WebGL2, WebGPU and Impeller | heads of main, 1.0.0, R3 |
| `goldens-modeler`, `goldens-showcase` | linux | the applications' `golden` tag | heads of main, 1.0.0 |
| `floor` | linux | `tool/ci.sh --fast` on Flutter 3.50.0 | heads of main, 1.0.0 |
| `flat-dart` | linux | `tool/flat_dart_check.sh` with Dart alone | heads of main, 1.0.0 |
| `builds-web` | linux | every application's web build | heads of main, 1.0.0 |
| `desktop-linux`, `desktop-windows` | linux, windows | six desktop applications | heads of main, 1.0.0 |
| `android` | linux | four demos' debug APKs | heads of main, 1.0.0 |
| `godot` | linux | the Godot import check | heads of main, 1.0.0 |
| `tapes` | linux, windows | the physics tapes' digest column and the versioned tapes' (`doc/parity/versioned-tapes.md`), clang and MSVC | heads of main, 1.0.0 |
| `ios` | macos | four demos for iOS, unsigned | heads of main, 1.0.0 |
| `pacing` | macos | frame pacing through Impeller | heads of main, 1.0.0, after the rest |
| `goldens-webgl`, `goldens-webgpu` | linux | the browser golden sets on SwiftShader | by hand; hold nothing yet |
| `goldens-wgpu` | linux | the wgpu golden set through wgpu-native on lavapipe, under Xvfb, each scene held to Impeller's at the parity line and three to lavapipe's own budget (`flutter3d_app/test/wgpu_parity_test.dart`); needs `libvulkan1` and `mesa-vulkan-drivers` 26 or later | heads of main, 1.0.0, R3 |
| `hook-matrix` | linux, windows, macos | the physics core's build hook for every target of its table the runner has a compiler for | heads of main, 1.0.0, R3 |
| `wgpu-multiview` | macos | wgpu-native built with multiview by the hook (cargo, libclang) and a stereo pair drawn in one pass on Metal, held to the pair drawn apart | by hand; holds nothing until it has passed once |
| `android-emulator` | macos | the conformance checks in a headless Android emulator, through OpenGL ES (ANGLE over SwiftShader) and Vulkan (SwiftShader) | by hand; holds nothing until it has passed once |
| `windows-angle` | windows | the conformance checks through ANGLE on WARP | by hand; holds nothing until it has passed once |

The browser golden sets were recorded by a Mac's GPU, and SwiftShader is a
different rasteriser. A trial in an x86-64 Ubuntu container (Chrome for
Testing 155 under emulation, 2026-10-20) drew 93 of the 97 WebGL2 scenes and
94 WebGPU ones: 13 of each pass the Mac's references as they stand, half
differ in under 0.03 % of their pixels and nine in ten in under 0.27 %. The
rest are scenes that accumulate over frames or sample derivatives:
`taa-railing*`, `motion-blur-spin`, `anisotropic-floor`, and on WebGPU
`velocity-shapes` (3.8 %), `cascade-walk` (13.6 %) and `motion-blur-spin`
(28.6 %). The emulated Chrome also stalled on four and three scenes past 300
seconds, which the runner's own x86-64 should not. Until a run on the runner
itself says the same, those jobs are by hand and hold nothing. The answer
then is a budget for the software rasteriser in `golden_runner.dart` (a pixel
fraction near 0.3 %, and the temporal scenes left to the Mac), not a set
re-recorded on the runner: the references are the hardware's pictures and
should stay so. The WebGPU set has a flake of its own besides, on the Mac
too: one or two scenes a full run (`velocity-shapes`, `taa-converge`,
`motion-blur-spin`) capture a frame from another phase of their animation
and pass when run alone. Until the harness is fixed the jobs stay optional.

The applications' `golden` tag is the other way round: the modeller's
tutorial screenshots are references drawn on Linux, x86-64, and fail on a Mac
by design. They are recorded with `tool/goldens_linux.sh`, which runs this
same job in a container of the runner's Ubuntu.

## Linux runner (x86-64, Ubuntu 26.04, 4 vCPU, 7 GB)

Already there: clang, cmake, ninja, pkg-config, git, curl, unzip, Xvfb, the
GTK 3 headers, Mesa (llvmpipe, lavapipe) and Chrome's libraries. Everything
else the jobs download themselves into their cache, at pinned versions held to
a SHA-256: Flutter, Chrome for Testing, glslang, naga (built once with the
runner's cargo), DXC, the glTF validator, Godot, a JDK and the Android SDK.
What is left only root can install:

```sh
sudo apt-get install -y --no-install-recommends \
  xz-utils libclang-rt-dev liblzma-dev libasound2-dev ffmpeg python3-pil
```

`libclang-rt-dev` is AddressSanitizer's runtime, which the native physics
suite links and `clang` only recommends; `ffmpeg` and Pillow are for the
replay-video test and the icon check. A job that finds one missing names it
before it builds anything.

**Mesa 26 or later** for `wgpu-lavapipe` and `goldens-wgpu`, both in `test`.
Mesa 25.0.7's lavapipe returns the wrong texel for an anisotropic sampler
read with no derivatives, and the contract suite's check "a sampler asking
for more anisotropy than there is is accepted" fails on it; 26.2.8 passes
whole (2026-12-09, `tool/wgpu_vulkan_docker.sh`). Both jobs read the
version of `mesa-vulkan-drivers` first and stop with that reason on an older
one, so a runner whose Ubuntu ships an older Mesa needs a newer
`mesa-vulkan-drivers` before they can pass.

The machine runs one job at a time (`parallel = 1`), for this repository and
for the others it serves: the `test-platforms` stage is hours of it. Seven
gigabytes are why: Flutter tests two files at a time on four cores, dart2js
wants two or three, and the Android job caps Gradle at 3 GB in its own Gradle
home, since the applications ask for 8.

## Windows runner (x86-64, Windows Server 2025, 4 cores, 8 GB)

The steps run as the user `refchain-step` in Git for Windows' bash
(`C:\Program Files\Git\bin\bash.exe`, found there by the runner without
being on the PATH), and write only the checkout, `C:\refchain\ci\target`,
`cargo-home` and `step-home`. Already there: Git, Visual Studio Build Tools
2022 with the C++ tools and the Windows SDK. As an administrator, in
PowerShell:

```powershell
# flutter build windows takes CMake from Visual Studio's own component,
# not from C:\Program Files\CMake.
& "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vs_installer.exe" modify `
  --installPath "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools" `
  --add Microsoft.VisualStudio.Component.VC.CMake.Project --quiet --norestart
# Flutter's Windows builds need symlinks, which a non-administrator may
# create only in developer mode.
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /t REG_DWORD /f /v AllowDevelopmentWithoutDevLicense /d 1
reg add "HKLM\SYSTEM\CurrentControlSet\Control\FileSystem" /t REG_DWORD /f /v LongPathsEnabled /d 1
# Checked out with CRLF, the tapes and the generated files differ from what
# is committed; the job refuses to run on such a checkout.
git config --system core.autocrlf false
git config --system core.longpaths true
```

WARP, the software Direct3D 12 adapter, is part of Windows. Nothing else is
needed: no Flutter, PowerShell 7, ninja or clang; the jobs clone their own
Flutter, and MSVC builds what the native hooks compile.

The runner must be a real Windows machine. The cross runner the host also
has (Linux with `cross = "windows"`) answers to `os: windows` and cannot build
a Flutter application; the jobs say so and stop.

## macOS runner

Nothing beyond what the machine already has: Xcode with its command-line
tools and CocoaPods. The jobs open windows (`gpu`, `pacing`), so the runner
has to run in the logged-in session, as its LaunchAgent does.

## Registering the runners for this group

A runner takes a group's jobs only if its key is a member of the group and
registered as a runner there. While none is, every job waits with "нет
раннера этой ОС". For each of the three runner keys (`RUNNER` is its
address):

```sh
TOKEN=$(git-remote-refchain --print-token | cut -d' ' -f2)
curl -fsS -X PUT -H "Authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"role":"reader"}' https://git.pleion.dev/api/v1/git/groups/pleiondev/members/$RUNNER
curl -fsS -X PUT -H "Authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"os":"linux","label":"linux"}' https://git.pleion.dev/api/v1/git/groups/pleiondev/runners/$RUNNER
```

with `"os"` (and the label, which only names the runner) set to `linux`,
`windows` or `macos` for the runner in question. Not `deploy`: a runner with
that label takes nothing but deployment jobs.

The `full-*` jobs are `tool/ci.sh --no-benchmarks` in parts, because the
whole of it ran past the forge's six hours on the Linux runner; each part
builds the workspace and the shader bundles first, about ten minutes, and
`test/ci_parts_test.dart` holds that the parts are every step once.

The 0.8.5 migration steps in `full-corpus-*` read the tag `v0.8.5`, so the
tags have to be on the host as well as the branches: `git push refchain
--tags`.

## What this replaces on GitHub

Once the forge's jobs are green, these GitHub Actions jobs ask nothing the
forge does not:

- `ci.yml`: `check`, `flat-dart`, `floor`, `render`, `render-apps`,
  `desktop`, `physics-native-windows`, `wgpu-warp`, `lavapipe` (both
  `wgpu-lavapipe` and `goldens-wgpu`), `godot`, `macos`, `pacing`,
  `android` (the debug half), `build-plan` and `build`
- `fast_suites.yml`, as `floor` calls it
- `tape_parity.yml` on main (not on tags: the forge's stages here run on
  branches)
- `nightly.yml`: `linux-impeller` (a step of `full-checks`). The `gpu` job
  here is the half of the night that needs a GPU, which `tool/nightly.sh`
  starts; the Galaxy A55 pacing is that script's own, since it needs the
  phone

They stay where they are for now, and these have no forge counterpart yet:
`canary.yml` and `nightly-badge.yml` (the forge has no schedule),
`site.yml` and `editor_release.yml` (they publish with GitHub's credentials),
and the signed release APK in `ci.yml`'s `android`.
