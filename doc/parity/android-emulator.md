# The conformance checks on an Android emulator

Item 7 of the field review: the checks of `flutter3d_conformance` on Impeller
through both of its Android backends on a software GPU, the strict drivers a
phone's are measured against, run where CI can run them. This is the first
run, on the development Mac, before the forge's `android-emulator` job has
run once.

## How it is run

```sh
packages/flutter3d_impeller/tool/android_emulator_conformance.sh gles vulkan \
  --report build/conformance/android-emulator.tsv
```

The script boots a headless emulator (`-no-window`, no snapshot) for each
backend, in the GPU mode that gives it, and runs `tool/conformance.sh
--android` against it, which builds `packages/flutter3d/example` with the
Impeller backend named in its manifest (`android/app/build.gradle.kts`) and
fails a run the engine drew with the other backend.

| mode | emulator GPU | the guest's driver | Impeller |
|---|---|---|---|
| `gles` | `swangle_indirect` | ANGLE 2.1.1 (fbf66f49c7cc) on SwiftShader Vulkan 1.3.0, OpenGL ES 3.1 | OpenGL ES |
| `vulkan` | `swiftshader_indirect` | SwiftShader Vulkan 1.3.0 (LLVM 10) | Vulkan |

Machine: Apple silicon Mac, Android emulator 37.1.11 (build 15917651), system
image `android-35;google_apis;arm64-v8a` revision 9, Flutter 3.47.0 (engine
5f77625673), debug build, tree at `534da6de2` with the harness changes of the
commit that adds this page. 2026-10-26.

## What came back

| mode | passed | failed | declined | left out |
|---|---|---|---|---|
| `gles` | 22 | 44 | 55 | 1, which aborts the process |
| `vulkan` | 64 | 2 | 55 | 3, which crash the emulator |

Neither is green. Both runs are complete lists only because the harness can
now leave a check out (`FLUTTER3D_CONFORMANCE_SKIP`) and name the check a
crash happened in; run whole, the first time, each went down inside a check
and reported nothing.

### Vulkan

The two failures:

- **a stencil test keeps what it should**: the mark is never written (red),
  so `setToReferenceValue` or the `equal` test against one is not honoured.
- **every format answer is honest**: a format the device answers as
  supported fails at `createTexture` ("Texture creation failed").

Left out: **an object id survives the draw and the readback**, **a batch's
copies each write their own object id** and **the depth stage writes the id
and the surface's depth**. Each takes the emulator's own process down with a
segmentation fault on the host, twice in a row on the first; whether the id
target's format is what SwiftShader's host side trips on is the next
question.

The two NaN checks of this release, the bloom's and the depth of field's,
pass.

### OpenGL ES

Almost every check that reads back a picture drawn into a render target
fails with the target still black, the clear included ("4096 of 4096
pixels are not the clear colour"), while a texture uploaded and read back
keeps its rows. So the passes into an offscreen target draw nothing here;
the NaN checks fail with the rest of them for that reason, not on their
own. Two causes are already visible in the device log:

- **Shaders that are not GLSL ES 1.00.** Impeller's GLES backend compiles
  the bundle's `#version 100` output, and three stages the checks drew fail
  there: `post/probe_prefilter.frag` clamps an `int` (no integer `clamp` in
  ES 1.00), and the morph vertex stages (`lib/morph.glsl`,
  `lib/morph_instanced.glsl`) take an integer `%`, which is ES 3.00. The
  same integer `clamp` is in `lib/surface.glsl`, the skinned vertex stages,
  `lib/contributor_lights.glsl`, SMAA and the contact shadow, which these
  checks do not draw. A GLES phone, the Adreno 650 class R0.1 adds, would
  refuse them all the same way.
- **A blit the backend cannot encode aborts the process.** The check of two
  video planes (`r8g8UNormInt` chroma) reaches a blit Impeller's GLES
  backend rejects ("Invalid texture format") and then `FATAL`s
  (`blit_pass_gles.cc:88`), taking the application with it, though the
  device answered that it samples that format. That check is the one left
  out of the run above.

## The second run

Same machine, emulator and system image, tree at `dbc117862`, with
nothing left out. 2026-10-27.

| mode | passed | failed | declined | left out |
|---|---|---|---|---|
| `gles` | 64 | 0 | 57 | none |
| `vulkan` | 69 | 0 | 52 | none |

Both are green, and the device log of the GLES run has no shader compile
or link error (the first run had three of each).

- **The black targets were the readback, not the passes.** flutter_gpu
  draws on the raster thread's GL context, and `asImage().toByteData()`
  converted on the IO context, which read the raster context's texture
  with no fence between them. On OpenGL ES the readback now draws the
  texture into a picture on the raster thread and reads that.
- **Every stage is GLSL ES 1.00 now.** 56 of the 140 stages were not, as
  the bundle compiles them for GLES; `flutter3d_impeller`'s
  `gles_language_test` holds all of them to glslang's ES 100 check.
- **The video plane blit no longer aborts.** Impeller's GLES backend has
  no format for `r8g8UNormInt`; the device answers none for it there, and
  the check declines.
- **Vulkan's stencil failure** was SwiftShader taking a disabled blend's
  leftover zero/one factors for a draw that writes no colour;
  `setBlend(null)` resets them. **The format failure** was
  `d24UnormS8Uint`, which SwiftShader does not have; the answer is now
  probed by allocating. **The three host crashes** were SwiftShader
  reading the id checks' unbound `ClipInfo` block, which the checks now
  bind.

On this path the GLES device lists no `primitiveStrips` (Impeller never
enables primitive restart there), a pick has no depth or position (one
colour attachment), and `r8g8` and eight-bit sRGB textures are refused.

The same list with *a fragment stage writes the depth it is stored at*
added, tree at `149e03dbd`, 2026-10-27: OpenGL ES 64 passed, 0 failed, 58
declined, and Vulkan 70 passed, 0 failed, 52 declined. The new check passes
on Vulkan and declines on OpenGL ES, whose GLSL ES 1.00 has no
`gl_FragDepth`, so that device does not list `DeviceFeature.fragmentDepth`
and the renderer draws every shadow caster into a redrawn tile there.

## Windows through ANGLE

`tool/conformance.sh --windows` runs the same list through Impeller's OpenGL
ES backend on ANGLE, which draws through Direct3D 11 (WARP on a runner with
no GPU); the forge's `windows-angle` job runs it. It has not run yet.
