# Upstream: what we have filed against flutter/flutter

*Verified 2026-09-18 with `gh pr list` and `gh issue list --author @me`. This
document exists because the work was invisible: five pull requests and seven
issues were open against the Flutter engine and no document in this
repository mentioned any of them. A survey looking for "our upstream patches"
found nothing in `doc/` and concluded there were none, which was wrong by
twelve filings.*

Numbers here are checked against GitHub, not recalled. Two filings an
earlier survey attributed to us — `#190871` and `#191829` — are **not** ours;
they do not appear under our authorship and must not be cited as our
evidence.

## Pull requests

*Rechecked 2026-10-30 with `gh pr list --author @me --state all`.*

| # | Title | State | Opened | Review |
|---|---|---|---|---|
| 194166 | [Flutter GPU] defaultColorFormat stays usable with wide gamut on Metal | draft | 2026-10-11 | required |
| 194165 | [Flutter GPU] Validate render targets, buffer binds and scissors in Dart | draft | 2026-10-11 | required |
| 194164 | [Flutter GPU] Build pipelines with each color attachment's own format | draft | 2026-10-11 | required |
| 194163 | [Flutter GPU] draw() before bindPipeline throws instead of crashing | draft | 2026-10-11 | required |
| 194162 | [Flutter GPU] DeviceBuffer.flush() with defaults flushes the whole buffer | draft | 2026-10-11 | required |
| 194161 | [engine] Replace fml::Status and fml::StatusOr with absl | **merged** | 2026-10-11 | — |
| 194160 | [Impeller] Read back wrapped GL textures instead of the default framebuffer | draft | 2026-10-11 | required |
| 193769 | [Flutter GPU] Shader bundle records compute workgroup size and storage buffer bindings | closed | — | — |
| 192539 | [Impeller] Key the Vulkan framebuffer cache on the whole attachment set | open | 2026-09-10 | required |
| 192536 | [Impeller] Refuse a Vulkan render target with no color attachment | draft | 2026-09-10 | required |
| 192475 | [Impeller] Let a render pass set the blend constant | draft | 2026-09-09 | required |
| 192423 | [engine_tool] Allow a dot in GN target names | **merged** 2026-09-18 | 2026-09-08 | — |
| 192398 | [Flutter GPU] Reuse HostBuffer blocks after a block boundary, and view only the write | draft | 2026-09-07 | required |

Two have merged: `#192423` after its changes were made, and `#194161`. Of the
ten still open, nine are drafts, and Flutter's triage does not review drafts;
only `#192539` is out of draft, and it has had no reviewer since 2026-10-10.
Every open one rebases onto master of 2026-10-30; six needed a conflict
resolved, five of them mechanical (test lists, fixture lists, fields beside
`RenderPass.end()`), and `#192475` had to move its OpenGL ES half into the
blend-state cache master introduced.

`#194160`'s issue (`#194150`) was closed upstream as hypothetical until it
has a reproduction that does not go through the HAL directly; the interop
toolkit's wrapped GL texture is the path that would give one.

There is no `CODEOWNERS` entry for `engine/src/flutter/lib/gpu`, so nobody is
auto-assigned.

## Issues

| # | Title | State | Comments |
|---|---|---|---|
| 194171 | [Flutter GPU] A render target with two color attachments aborts the process on OpenGL ES | open | — |
| 194156 | [Flutter GPU] `GpuContext.defaultColorFormat` returns `PixelFormat.unknown` with wide gamut on Metal | open | — |
| 194155 | [Flutter GPU] `RenderPass` accepts invalid attachments, buffer ranges and scissors without an error | open | — |
| 194154 | [Flutter GPU] Every color attachment of a pipeline gets attachment 0's format | open | — |
| 194153 | [Flutter GPU] `RenderPass.draw()` before `bindPipeline()` crashes the process | open | — |
| 194152 | [Flutter GPU] `DeviceBuffer.flush()` with default arguments flushes a range of `SIZE_MAX` bytes | open | — |
| 194151 | [fml] `fml::Status` keeps a `std::string_view`, so a status built from a runtime string dangles | closed | — |
| 194150 | [Impeller] GLES: copying a wrapped texture to a buffer reads the default framebuffer | closed (hypothetical) | 2 |
| 194149 | [Flutter GPU] `FlutterGpuCommandBufferTest` aborts in debug builds | open | — |
| 194142 | [Flutter GPU] Read textures created by another graphics API without a copy | closed | — |
| 192538 | [Impeller/flutter_gpu] The Vulkan framebuffer cache is keyed on the color attachment alone | open | 5 |
| 192535 | [Impeller/flutter_gpu] A render target with only a depth attachment crashes | open | 1 |
| 192449 | [Flutter GPU] No way to sample a depth texture | open | 0 |
| 192422 | [engine_tool] `et` rejects every Dart test target because their names contain a dot | closed (fixed by #192423) | 2 |
| 192397 | [Flutter GPU] `BlendFactor.blendColor` and the three factors beside it silently do nothing | open | 4 |
| 192396 | [Flutter GPU] Uniform and texture bindings survive `bindPipeline` | open | 1 |
| 192392 | [Flutter GPU] `HostBuffer` never reuses a block after a boundary crossing | open | 1 |

## What this ledger is for, and the three rules that come out of it

**1. The deliverable is the filing, never the merge.** The shipping
arithmetic, measured on a change by the area owner himself
(render-to-mip-level: merged 2026-06-09, stable 2026-08-12): 64 days, best
case, and that is for someone with commit rights. Feature work is explicitly
excluded from the cherry-pick shortcut, so the path is master → ~2 weeks to
beta → up to a quarter of betas before promotion, with review as the
unbounded term. Nothing in this repository may depend on a filing landing.

**2. Do not file a sixth pull request on the theory that cheap correlates
with landing.** Chase the five that exist: rebase each onto master so the
diff is current, and ping once at the two-week mark. The class of filing that
*has* moved for us is the crash report — `#192397` drew three comments,
`#192538` drew four — while the capability request `#192449` has drawn none in
ten days. If something new is filed, file it as the crash it is, not as the
feature we want.

**3. Keep `#192449` open and forbid the dependency.** Sampled depth textures
is the most defensible of our filings on merit and it unlocks no
postprocessing step we want. Worse, if it lands it will tempt us to throw
away `surface.a`, which carries view-axis depth in metres and is exactly what
a thin-lens circle-of-confusion needs. Every post row keeps reading
`surface.a`. This is recorded as a row (`gfx-58n`) so the temptation has an
answer attached.

**`gfx-58n` landed 2026-09-18, as a rule rather than a paragraph.** "The
surface buffer keeps carrying depth in metres" is one of the thirty-six
checks `tool/structure.dart` runs: it fails if `lib/color.glsl` stops writing
`ViewDepth()` into the channel, and it fails if any shader declares a depth
sampler. A rule can be read by somebody who never opened this document, which
is the difference between an answer attached and an answer written down.

**`gfx-51n` landed with it, and the survey's version of the fact was wrong.**
The row was recorded as "`texelFetch` aborts impellerc at the default GLES
target and compiles only with `--gles-language-version=300`". The bundle
builds today with fragment stages that would have contradicted that, and
`lib/morph.glsl` carries the bisected account: impellerc crashes on
`texelFetch` in a *vertex* stage — SIGABRT, exit 134, no diagnostic — while a
fragment stage compiles it. The rule enforces the narrower claim, which is the
one with evidence behind it, and it ignores comments so that the file
documenting the constraint is not the file it flags.

## Why a runtime engine patch cannot be a feature of our packages

A `flutter_gpu` or Impeller runtime change compiles into
`libflutter`/`Flutter.framework`. Every developer and every CI job would need
`--local-engine` plus a matching per-ABI build, and a consumer running
`flutter build` against stock stable cannot get it at all. Our packages are
published to pub.dev; a pubspec constrains SDK versions and nothing else. So
a runtime patch is a demo, a benchmark, or a proof attached to a pull
request.

`impellerc` is the one exception, and it is why the only engine-shaped row
worth writing is a compiler row. It is a prebuilt **host-only** binary —
`shader_bundle_build.dart` resolves
`$SDK/bin/cache/artifacts/engine/<platform>/impellerc` — and a bundle it
produces loads on a stock engine while `ShaderBundleFormatVersion` stays 2.
We ship the built bundle as a package asset. A patch confined to
`impeller/compiler` changes our build machine and nothing a user runs.

The one such patch: `compiler.cc` reads a single `gles_language_version`
field for both the GLES and the desktop-GL target, so
`--gles-language-version=300` emits an illegal `#version 300` for desktop GL.
Worth writing only as the safety belt on passing that flag in our own build,
which is not an engine change at all.

## The advantage none of this buys

`flutter_gpu` and `flutter_scene` are written by the same person. Anything we
land upstream reaches the engine they consume at the same moment it reaches
ours, and their `render_pass_compat.dart` — a `try`/`NoSuchMethodError` shim
in a published 0.23.0 package — means adopting a new API costs them one
implementation and no SDK floor bump. It costs us four backends and up to 176
re-recorded golden frames, three sets of which cannot be recorded on this
machine.

So the lead time on a public patch is zero or negative for us. File upstream
because a bug should be fixed for everyone, which is a good enough reason.
Do not file upstream expecting an advantage.
