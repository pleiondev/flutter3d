# CI on the refchain host

`ci.yml` here says which job runs on which runner and when;
`tool/refchain_ci.sh` says what each job does and how it lives inside the
runner's sandbox. This page is what the runners need from whoever administers
them, which a job cannot install for itself because it is not root.

## Where each check runs

| job | runner | what | when |
|---|---|---|---|
| `fast` | linux | `tool/ci.sh --fast`: structure, format, analysis, the plain-Dart suites | every push; the merge request check |
| `full` | linux | `tool/ci.sh`: every suite, the browser suites in Chrome, Impeller on Linux under Xvfb, the shader tables, the generators, the 0.8.5 migration corpus | heads of main, 1.0.0, 4.3Z |
| `goldens-cpu` | linux | the golden scenes through the software backend, under Xvfb | heads of main, 1.0.0, 4.3Z |
| `windows-native` | windows | the native physics suite under MSVC, the wgpu sidecar on WARP | heads of main, 1.0.0, 4.3Z |
| `gpu` | macos | the Impeller goldens, the conformance harness, the sample plugin on WebGL2, WebGPU and Impeller | heads of main, 1.0.0, 4.3Z |
| `goldens-modeler`, `goldens-showcase` | linux | the applications' `golden` tag | heads of main, 1.0.0 |
| `floor` | linux | `tool/ci.sh --fast` on Flutter 3.44.0 | heads of main, 1.0.0 |
| `flat-dart` | linux | `tool/flat_dart_check.sh` with Dart alone | heads of main, 1.0.0 |
| `builds-web` | linux | every application's web build | heads of main, 1.0.0 |
| `desktop-linux`, `desktop-windows` | linux, windows | six desktop applications | heads of main, 1.0.0 |
| `android` | linux | four demos' debug APKs | heads of main, 1.0.0 |
| `godot` | linux | the Godot import check | heads of main, 1.0.0 |
| `tapes` | linux, windows | the physics tapes' digest column, clang and MSVC | heads of main, 1.0.0 |
| `ios` | macos | four demos for iOS, unsigned | heads of main, 1.0.0 |
| `pacing` | macos | frame pacing through Impeller | heads of main, 1.0.0, after the rest |
| `goldens-webgl`, `goldens-webgpu` | linux | the browser golden sets on SwiftShader | by hand; hold nothing yet |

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
should stay so.

## Linux runner (x86-64, Ubuntu 24.04)

Everything else the jobs download themselves into their cache, at pinned
versions held to a SHA-256: Flutter, Chrome for Testing, glslang, naga
(built once with the runner's cargo), DXC, the glTF validator, Godot, a JDK
and the Android SDK.

```sh
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  git curl ca-certificates unzip xz-utils python3 python3-pil ffmpeg \
  clang libclang-rt-18-dev cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev libasound2-dev \
  xvfb libgl1-mesa-dri libegl1 libgles2 \
  libnss3 libatk1.0-0t64 libatk-bridge2.0-0t64 libcups2t64 libdrm2 libxkbcommon0 \
  libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libgbm1 libasound2t64 \
  libpango-1.0-0 libcairo2 libxshmfence1 libvulkan1 fonts-liberation
```

`cargo` has to be on the runner's PATH (it is, for the Rust jobs it already
runs): naga publishes no binaries.

## Windows runner (x86-64, Windows Server)

The steps run in Git for Windows' bash as the runner's step user. As an
administrator, in PowerShell:

```powershell
winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --override `
  "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
# Flutter's Windows builds need symlinks, which a non-administrator may
# create only in developer mode.
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /t REG_DWORD /f /v AllowDevelopmentWithoutDevLicense /d 1
# Checked out with CRLF, the tapes and the generated files differ from what
# is committed; the job refuses to run on such a checkout.
git config --system core.autocrlf false
git config --system core.longpaths true
```

The VCTools workload carries MSVC, the Windows SDK and CMake, which is
everything `flutter build windows` and the native suites ask for. WARP, the
software Direct3D 12 adapter, is part of Windows.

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

The 0.8.5 migration step in `full` reads the tag `v0.8.5`, so the tags have
to be on the host as well as the branches: `git push refchain --tags`.

## What this replaces on GitHub

Once the forge's jobs are green, these GitHub Actions jobs ask nothing the
forge does not:

- `ci.yml`: `check`, `flat-dart`, `floor`, `render`, `render-apps`,
  `desktop`, `physics-native-windows`, `wgpu-warp`, `godot`, `macos`,
  `pacing`, `android` (the debug half), `build-plan` and `build`
- `fast_suites.yml`, as `floor` calls it
- `tape_parity.yml` on main (not on tags: the forge's stages here run on
  branches)
- `nightly.yml`: `impeller` (the `gpu` job) and `linux-impeller` (a step of
  `full`); not the Galaxy A55 pacing, which needs the phone

They stay where they are for now, and these have no forge counterpart yet:
`canary.yml` and `nightly-badge.yml` (the forge has no schedule),
`site.yml` and `editor_release.yml` (they publish with GitHub's credentials),
and the signed release APK in `ci.yml`'s `android`.
