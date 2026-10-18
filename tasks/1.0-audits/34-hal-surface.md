# 34. The HAL surface, rechecked (branch 1.0.0, 2026-10-18)

Step 4.3.6, the third recheck. This audit repeats audit 26 over the tree at
`c4961e843`, after 4.3C, 4.3D, 4.3S and 4.3R landed. It covers the contract in
`flutter3d_hardware`, its five backends (cpu, webgl, webgpu, impeller, the
wgpu sidecar), and whether each later change is additive or breaking,
measured against WebGPU, WebGL2 and flutter_gpu 3.47 and, new since 26,
against Direct3D 12 (`tasks/d3d12-review.md`, plan row 4.3S). Compute is
audit 27's subject and appears here only where it meets the render
contract.

This audit is read-only: no code was changed and no suite was run. The
tools were rg, fd and Read. Line numbers refer to today's working tree.
Paths under `packages/flutter3d_hardware/lib/src/` are given by file name
alone.

Severity:
- **BLOCKER**: only a major can change it after 1.0, so it must be fixed
  before rc.1;
- **RC2**: additive, so it can wait for rc.2 or a minor;
- **NOTE**: cosmetic.

## Verdict

Audit 26's one blocker and its ten SHOULD items are closed in the shapes
decisions 83–97 asked for:
- strips, points and 32-bit indices are features, and the CPU draws strips
  and points;
- the openers take a `DeviceRequest`;
- late errors go to `errors`, and `beginFrame` never throws;
- the clear colour is an immutable `ClearColor`;
- the blend constant is split into two features;
- the viewport is a `PassViewport` in doubles with a depth range;
- `bindUniformBuffer` exists;
- `PassState` has a field for every setter;
- the lifetime checks exist;
- D26's build half is wired.

The Direct3D 12 work of 4.3S is in place too: two reserved features, two
handle kinds, the `d3d12` section, the sidecar's adapter report, the WARP
job, the DXC lint, and a feature table in HAL.md whose 83 rows match
`DeviceFeature.values`.

The abstract-member counts have not moved: `GraphicsDevice` 24,
`PassEncoder` 20, `ComputeEncoder` 6, `TransferEncoder` 1. `DeviceFeature`
has grown from 75 to 83 values (70 stable, 13 reserved).

The HAL can freeze after three small fixes. Two of them are audit 26's
pattern again: a universal promise one backend silently fails, which no
feature can gate after 1.0. The third is a signature that freezes in a
shape unlike its neighbours.

| # | Blocker | Fix | Files |
|---|---|---|---|
| N1 | **Per-face stencil masks are dropped on WebGPU without a word.** `StencilState` carries `readMask` and `writeMask` per face (`render_pass_descriptor.dart:691-743`), and `setStencil(front, back:)` takes both faces (`command_encoder.dart:187-200`). WebGPU has one mask pair per pipeline, so its backend uses the front face's masks for both faces (`flutter3d_webgpu/lib/src/webgpu_encoder.dart:1072-1092`). Direct3D 12 behaves the same way without `OPTIONS14.IndependentFrontAndBackStencilRefMaskSupported`. CPU, WebGL2 (`webgl_encoder.dart:393-405`) and Impeller (`gpu_command_encoder.dart:180-187`) honour both faces. No check draws with different masks. A feature added after 1.0 would fail the honesty check for the three backends that accept the call today. | Add a stable feature `separate-stencil-masks`, listed by cpu, webgl and impeller. Add `StencilState.checkFaces(front, back, features, backend:)`, which every backend's `setStencil` calls and which refuses back-face masks that differ from the front's when the feature is absent. Add a stencil pixel check and the D3D12 row. | `capabilities.dart`, `render_pass_descriptor.dart`, the five encoders, `masked_device.dart`, `flutter3d_conformance/lib/src/stencil_checks.dart`, `output_checks.dart`, HAL.md (both tables) |
| N2 | **`ClearColor` promises exact integer clears that Impeller cannot give, and nothing checks them.** The type exists so that an `r32UInt` id clears exactly past 2^24 (`render_pass_descriptor.dart:189-197`). Impeller hands flutter_gpu a float32 `Vector4` (`flutter3d_impeller/lib/src/gpu_device.dart:1561-1579`, which says so in a comment). No conformance check clears an integer target, and the only integer-clear tests are codec and value tests in `flutter3d_hardware/test`. Nothing checks that a clear's kind matches the target's format. WebGL2 chooses `clearBufferuiv`, `clearBufferiv` or `clearBufferfv` by kind (`webgl_encoder.dart:198-219`), so a float clear on an integer target does nothing there, while WebGPU and CPU convert it by format. | Decide now, because narrowing the promise later changes its meaning. One option: Impeller emulates integer clears with a draw, and the promise stays as it is. The other: a stable feature `exact-integer-clear` (cpu, webgl, webgpu), with Impeller refusing an integer clear whose channel exceeds 2^24. Either way, `RenderPassDescriptor.checkFeatures` refuses a `ClearColorKind` that does not match the target format's sample type, with an `ArgumentError`, and a check clears `r32UInt` to 16777217 and reads it back. | `render_pass_descriptor.dart`, `capabilities.dart` (option 2), `flutter3d_impeller/lib/src/gpu_device.dart`, `flutter3d_conformance/lib/src/output_resource_checks.dart`, HAL.md |
| N3 | **`bindUniformBuffer` freezes with positional offset and size.** Its signature is `bindUniformBuffer(ShaderHandle stage, String blockName, StorageBuffer buffer, int offsetInBytes, int sizeInBytes)` (`command_encoder.dart:629-635`; snapshot line in the `PassEncoder` section). Every other range binding is `{int offsetInBytes = 0, int? sizeInBytes}`: `bindStorageBuffer` at `:590-596`, the compute twin, `mapBuffer`, `clearBuffer`. Backends override it, so it can never be reshaped. The doc also does not say that the size must cover the block's declared size, which is the rule Direct3D 12 CBVs (256-byte sizes) and WebGPU's `minBindingSize` both need. No backend implements it (HAL.md:1157), so nothing exercises the shape. This is cosmetic in effect. It is a blocker only because the freeze makes it permanent, and it is a ten-minute change. | Change it to `bindUniformBuffer(ShaderHandle shader, String blockName, StorageBuffer buffer, {int offsetInBytes = 0, int? sizeInBytes})`, where null means the rest of the buffer. State "at least the block's size, rounded up by the backend where its API needs it". | `command_encoder.dart`, `masked_device.dart`, `trace/recording_device.dart`, `testing_fake_pass.dart`, `flutter3d_conformance/lib/src/output_draw_checks.dart:837`, `capability_checks.dart:698`, HAL.md, CHANGELOG, `api/flutter3d_hardware.api` |

The other open items are RC2 or NOTE. The most important is N4. Since
`beginFrame` stopped throwing, a WGSL that fails to compile on WebGPU is
reported only on `errors`, and nothing in the engine or the app listens
there. That is a regression in what a developer sees, and it qualifies as a
bug after the freeze.

## 1. The contract, counted

Counted from `api/flutter3d_hardware.api` (2741 lines, five libraries).

| Type | Abstract at 26 (2026-10-14) | Abstract now | Note |
|---|---|---|---|
| `GraphicsDevice` | 24 | 24 | `errors`, `refuse`/`refuseResource` (`@protected`) and the sharing members all have bodies. |
| `PassEncoder` | 20 | 20 | `bindUniformBuffer` arrived with a refusing body. `setViewport` now takes a `PassViewport`. |
| `ComputeEncoder` / `TransferEncoder` | 6 / 1 | 6 / 1 | |
| `CommandEncoder`, `RenderBundleEncoder` | 1, 1 | 1, 1 | |
| `PlatformTextures<I>` | — | 0 | New mixin (`platform_textures.dart:27`) whose one member refuses by default. Impeller is the only implementer (`gpu_device.dart:51`). |
| `MaskedDevice` | — | — | `final class` in `testing.dart` (`masked_device.dart:109`). It must forward every member a minor adds, and its own doc says so (`:33-38`). |
| `DeviceFeature` | 75 (64 + 11) | 83 (70 + 13) | New stable features: `primitiveStrips`, `pointPrimitives`, `indexUint32`, `blendConstantAlpha`, `fractionalViewport`, `uniformBuffers` (`capabilities.dart:619-676`). New reserved features: `workGraphs`, `samplerFeedback` (`:760-786`). |

## 2. Audit 26's findings, today

| 26 | State | Evidence | Remaining, with class |
|---|---|---|---|
| **B1** topologies, restart, 32-bit indices | **Fixed** | Features at `capabilities.dart:619-650`. `PrimitiveTypeFeatures.checkFeatures` at `render_pass_descriptor.dart:319-345`. Restart is pinned at `command_encoder.dart:151-163`. CPU lists strips and points (`flutter3d_cpu/lib/src/cpu_device.dart:218-220`). The pixel and restart check is at `flutter3d_conformance/lib/src/refusal_checks.dart:147-227`. | The engine itself assumes `indexUint32` (N5, RC2). Impeller's listing is asserted from a comment, not probed (N10, RC2). |
| **S2** device-creation options | **Fixed** | `BackendOpener`/`ComputeOpener` take a `DeviceRequest` (`device_registry.dart:36, 52, 62-200`). `checkSatisfiedBy` is held by the registry. | No opener reads anything but the size (N6, RC2). |
| **S3** late errors | **Fixed** | `errors` at `graphics_device.dart:1047`; `DeviceError` at `:1097`. WebGPU reports at `webgpu_device.dart:1943-1961`. HAL.md:962-974. | Nothing listens (N4, RC2/bug). Stale docs (NOTE, §5). |
| **S4** clear value | **Fixed in shape** | `ClearColor` at `render_pass_descriptor.dart:189-317`. No `vector_math` type is left in the snapshot. | Exactness on Impeller and kind checking (**N2, BLOCKER**). The `vector_math: ^2.2.0` dependency is unused (`pubspec.yaml:41, 49`; no import in `lib/`) (NOTE). |
| **S5** blend constant | **Fixed** | `capabilities.dart:115-128, 652-658`. WebGPU lists `blendConstant` (`webgpu_formats.dart:330`). Check at `blend_checks.dart:122-168`. | Stale factor docs (NOTE, §5). |
| **S6** conformance compares output | **Partly fixed** | `output_checks.dart:20-82` names an output check for every stable 1.0 feature except the seven in `unmeasuredFeatures` (`:87-108`): `samplerCompare`, `dualSourceBlending`, `renderStageStorage`, `readWriteStorageTextures`, and three shader-language features. | `uniformBuffers` has a check (`output_draw_checks.dart:837`) that declines on all five backends, because none lists it. The viewport depth range, which needs no feature, has no check (N7). `samplerCompare` and `dualSourceBlending` need a stage in the bundle. All RC2. |
| **S7** lifetime and loss | **Fixed** | Null example at `examples/flutter3d_backend_null/lib/src/null_device.dart:461-470`. Sidecar at `flutter3d_wgpu/lib/src/wgpu_device.dart:853-893`. Checks for loss on dispose, a second dispose and sRGB at `output_resource_checks.dart:814-1017`. | The sidecar's loss is its own dispose only; the C side reports none (N11, RC2). |
| **S8** name collisions | **Fixed (doc)** | HAL.md:101-110, the guide, and the template's helpers. | Optional snapshot listing of newly introduced names not done (NOTE). |
| **S9** versioning | **Fixed** | HAL.md:81-90. `tasks/1.0-stability.md:46` is corrected. The caret rule is at `tool/structure/hal.dart:35-37`, and the `DeviceLimits` default rule at HAL.md:112-116. | The HAL itself pins `flutter3d_foundation: '>=1.0.0-rc.1 <1.1.0'` (`pubspec.yaml:44`) though it imports no internal library. HAL.md:88's "a 1.x minor never needs a backend republished" holds only for outside backends, since in-repo ones pin `flutter3d_shaders` and `flutter3d_foundation` to the minor (e.g. `flutter3d_impeller/pubspec.yaml:44, 58`). NOTE. |
| **S10** docs that overclaim | **Fixed** | The growth table names the six settled shapes (HAL.md:1343-1374). `BufferUsage.uniform` now has `bindUniformBuffer`. The `d1` doc is right (`resources.dart:34-39`). The stale "non-indexed absent" lines are gone. No `UnsupportedError(` remains in any backend's `lib/`, held by the rule at `tool/structure/hal.dart:65-80`. | New stale text (NOTE, §5). |
| **S11** D26 build half | **Fixed** | `flutter3d_build/lib/src/plugin_discovery.dart:611-662`, `backend_compilers.dart:36-39`, and `flutter3d_backend:` in the null example's pubspec (`:34`) and the template. | — |
| L1 texture views | Open | No view member (decision 93). | RC2 |
| L2 viewport depth range | **Fixed** | `PassViewport` (`render_pass_descriptor.dart:80-187`). All four drawing backends pass the range through (`webgpu_encoder.dart:1335-1344`, `webgl_encoder.dart:507-512`, `gpu_command_encoder.dart:76-90`, `cpu_encoder.dart:2190-2234`). | Unchecked (N7, RC2). |
| L3 buffer-bound uniform blocks | Shape landed | `command_encoder.dart:617-635`. | Signature (**N3**). No backend implements it (N8, RC2). |
| L4 readback by mip, layer or aspect | Open | `transfer.dart:55`: "a copy names no aspect". | RC2 |
| L5 device mip generation, blit, clear | By design | — | — |
| L6 platform textures | **Fixed (rc.1 half)** | `platform_textures.dart`. Impeller at `gpu_device.dart:51`; the widget surface at `flutter3d_app/lib/src/widget_surface/platform_texture.dart:33`. | Video and camera are rc.2 (D69). |
| L7 formats | Open | — | RC2 |
| L8 `PassState` setters | **Fixed** | `pass_state.dart:56-159`. | One blend and one write mask per state (N9, RC2). |
| L9 pipeline cache | Open | — | RC2 |
| L10 memory budget, error stream, sample mask | Error stream done | — | Budget and sample mask RC2. |
| L11 provoking vertex | Open | `flat` passes through the translator (`flutter3d_shaders/lib/src/glsl_to_wgsl.dart:908`). Nothing pins which vertex provides the value (GLES: last; WebGPU, Metal, Vulkan, D3D: first). | RC2: write "undefined unless the primitive's vertices agree" now. A later guarantee is then additive. |
| L12 partial features | Open | Impeller copies are still refused as a whole. | RC2 |
| L13 implementation lag | Partly | Decision 98's extensions are wired: `KHR_parallel_shader_compile`, `EXT_disjoint_timer_query_webgl2`, `WEBGL_multi_draw`, `OVR_multiview2`, `EXT_clip_control`, the compressed families. `WEBGL_polygon_mode` and `WEBGL_clip_cull_distance` are not. WebGPU still has no `renderStageStorage`. | RC2 |
| L14 one WebGL canvas per device | By design | — | — |

## 3. Direct3D 12 as a reference

Checked against `tasks/d3d12-review.md` §4's rc.1 list and plan row 4.3S.

| Item | State |
|---|---|
| The rule "every new feature says how it maps" and the vocabulary table | Present: HAL.md:1191-1245. The per-feature table at HAL.md:1247-1333 has 83 rows, the same number as `DeviceFeature.values` (`capabilities.dart:792-876`). A structure rule fails on a feature without a row (HAL.md:1207-1209). |
| `workGraphs`, `samplerFeedback` reserved | `capabilities.dart:771-786`. |
| D3D12 handle kinds and their refusal | `NativeHandleKind.d3d12SharedResource` and `d3d12SharedFence` (`sharing.dart:99-113`). `checkNativeImport` refuses a kind a device does not list (`sharing.dart:155-195`). No backend takes them. |
| `d3d12` section reserved | `shader_bundle.dart:253`. |
| The sidecar fixes and reports its backend | `flutter3d_wgpu/csrc/f3d_wgpu.c:174-265`. |
| WARP compute checks, HLSL lint through DXC | `.github/workflows/ci.yml:502-509` and `:127-143`. |

Measured against Direct3D 12, the frozen shapes hold except in two places.
Both are in the blocker table:
- **N1.** Direct3D 12 has one stencil mask pair for both faces unless
  `OPTIONS14` says otherwise, the same limit as WebGPU.
- **N3.** A constant buffer view's size is a multiple of 256 bytes, and the
  frozen `bindUniformBuffer` doc does not say who rounds.

Everything else the review raised is a backend cost or arrives in a minor:
- sampler-heap eviction;
- a 512-byte placement alignment for buffer-texture copies (HAL.md:1274
  states it);
- the strip cut value in the PSO key (HAL.md:1228);
- `SV_InstanceID` without its base (HAL.md:1236);
- a full DXR pipeline (no reserved name, and one can be added);
- a legacy DXGI shared-handle kind for Flutter's Windows texture registrar
  (a new `NativeHandleKind` constant).

## 4. New findings

The three blockers are in the table at the top. The rest follow.

**N4 (RC2; a bug once frozen). Late errors are heard by no one.**
WebGPU puts shader-compile and validation refusals on `errors` at the next
frame (`webgpu_device.dart:1842, 1953-1961`). `rg` finds no listener on
`device.errors` in `flutter3d_core`, `flutter3d_app` or `flutter3d`. The
broadcast controller (`:524-525`) drops events when nobody listens. A
plugin material whose WGSL fails to compile now shows no error anywhere in
a running app. Before 4.3C it was thrown at `beginFrame`.
Fix: the engine or `Flutter3dView` subscribes when it opens a device. It
calls `FlutterError.reportError` in debug builds and logs once per
operation in release builds, with a test through
`FakeBackend.reportError`. Files: `flutter3d_app/lib/src/view/flutter3d_view.dart`
and the renderer's device setup in `flutter3d_core`.

**N5 (RC2). The engine requires `indexUint32` and never asks for it.**
The full-screen and shadow triangles bind three or six indices as
`IndexType.int32`:
- `flutter3d_core/lib/src/engine/render/renderer_post_pass.dart:177, 1741`;
- `renderer_shadow_pass.dart:289, 1589, 1683, 1766, 1919`.

Particles and splats do the same:
- `flutter3d_particles/lib/src/particle_contributor.dart:343`;
- `splat_contributor.dart:836`.

A backend that leaves the feature out cannot draw a frame, and a
`MaskedDevice` without it shows that no fallback exists.
Fix: use `int16` for the identity index lists, and pick the width by count
where meshes do (`device_mesh.dart:150`). Add a golden through a mask
without `indexUint32`.

**N6 (RC2). `DeviceRequest`'s fields reach no API.**
Every registration passes only the size:
- `flutter3d_impeller/lib/src/gpu_backend_registration.dart:28`;
- `flutter3d_webgl/lib/src/webgl_backend_registration.dart:28`;
- `flutter3d_app/lib/src/backend_web.dart:96-99`;
- `flutter3d_wgpu/lib/flutter3d_wgpu.dart:82`.

WebGPU hard-codes `powerPreference: 'high-performance'` and the label
`flutter3d` (`webgpu_device.dart:864, 875`). `Flutter3dView` opens with a
width and a height only (`flutter3d_view.dart:564`), so an application
cannot pass a request through the widget.
Fix: WebGPU's and the sidecar's `open` take the request: power
preference, label, and `validation` as wgpu's instance flags. Add an
optional `deviceRequest` to the view and the `openDevice` sugar.

**N7 (RC2). The viewport depth range is universal and unchecked.**
HAL.md and `PassViewport` say the depth range "needs no feature"
(`capabilities.dart:660-667`), but the only viewport output checks are the
fractional one and the beyond-target one (`output_draw_checks.dart:417, 431`).
Fix: draw at clip depth 0.5 with `minDepth 0.25, maxDepth 0.75`, then test
against 0.4 and 0.6 with `less`.

**N8 (RC2). `uniformBuffers` is a 1.0 feature no backend implements.**
HAL.md:1157 reads `no` five times, so the frozen signature (N3) has never
been run.
Fix: implement it on WebGL2 (`bindBufferRange`), WebGPU (a bind-group
entry with an offset; the backend already binds its own ring this way) and
Impeller (`RenderPass.bindUniform(slot, BufferView)`). Do it with N3 if
there is time, because it proves the shape.

**N9 (RC2). `PassState` holds one attachment's blend and write mask.**
`blend` with `blendAttachment`, and `colorWriteMask` with
`colorWriteMaskAttachment` (`pass_state.dart:116-148`). HAL.md offers
`PassState` as the pipeline-object key for a Vulkan- or D3D12-shaped
backend, and that key needs every attachment.
Fix: add map fields, by attachment and with defaults. This is additive.

**N10 (RC2). Impeller's strip, restart and `uint32` listing is asserted, not probed.**
`gpu_capabilities.dart:134-139` lists all three unconditionally, on the
strength of a comment about Metal, Vulkan and GLES 3. Impeller's own
`capabilities.h` has `SupportsPrimitiveRestart` and
`Supports32BitPrimitiveIndices`. Removing a feature from a backend's list
is allowed later.
Fix: run the restart and `uint32` checks on the Impeller machine on Metal,
Vulkan and GLES before rc.1. Gate by context where flutter_gpu exposes the
answer.

**N11 (RC2). The sidecar never reports a real loss.**
`wgpu_device.dart:856-859` says the C side reports none.
Fix: wire wgpu-native's device-lost callback through `f3d_wgpu.c` into
`lost` with `DeviceLossReason.unknown`.

## 5. NOTEs

- `capabilities.dart:681` reads "LocalRay queries". This is left over from
  4.3N's `Ray` rename; it should say "Ray queries".
- Stale `beginFrame` wording in the WebGPU backend:
  - `webgpu_device.dart:744-748` says "It is thrown at the next
    [beginFrame]";
  - `:1033-1034` says "beginFrame hands the same complaints over as a typed
    refusal".

  Both should name `errors`.
- `formats.dart:672` says "before naming any of these four", and
  `:740-747` says the alpha pair "Needs `DeviceFeature.blendConstant`".
  The alpha pair needs `blendConstantAlpha` as well.
- HAL.md:5 says "one of its four backends", and HAL.md:85 says "the
  engine's own five".
- `pubspec.yaml:49` lists `vector_math`, which nothing in `lib/` imports,
  and the comment at `:41` still says "over `vector_math`". Drop it, so a
  `vector_math` major cannot touch the HAL. Make the foundation constraint
  a caret (`:44`) to match decision 91.
- Frozen naming that does not line up:
  - `IndexType.int16`/`int32` are unsigned, but the feature is
    `index-uint32` (`formats.dart:1127-1140`).
  - Wire names are camelCase for `PrimitiveType` (`'triangleStrip'`) and
    kebab-case for `DeviceFeature` and `PowerPreference` (`'low-power'`).

  This is cosmetic and permanent; rename now or accept it.
- `ClearColor`'s channels are typed `num` (`render_pass_descriptor.dart:241-250`).
- Parameter names differ between the two encoders: `PassEncoder` uses
  `shader`, `slot` and `blockName`; `ComputeEncoder` uses `stage`, `name`
  and `block`. They are positional, so only the docs differ.
- `DeviceRequest` is `@immutable` but keeps the caller's `Set` and `Map`
  without copying them (`device_registry.dart:64-111`).
  `requiredLimits` is keyed by strings; a typed form can come later.
- The CHANGELOG labels 4.3C's breaks "Breaking:" but not "(for outside
  backends)", which D25 asked for. "Strips, points and 32-bit indices are
  capabilities" and "The blend constant is two features" are unlabelled,
  though both oblige an outside backend to list features or call
  `checkFeatures` (`CHANGELOG.md:109-150`).
- `readQueryResults` returns nanosecond timestamps as `int`
  (`graphics_device.dart:690-700`). On the web that is a double, exact
  only to 2^53 ns (about 104 days of GPU uptime).
- S8's optional tool, which would list the names a minor introduces on the
  extended types, was not built.

## 6. What is good

- All six shapes that would have broken an outside backend after 1.0 were
  settled. Each is named in the growth table (HAL.md:1368-1374) and held by
  a structure rule ("the HAL keeps the shapes it settled before the
  freeze").
- `refuse()` everywhere, with a rule against `UnsupportedError` in backend
  `lib/` that has a negative fixture (`tool/structure/hal.dart:448-463`).
- The output-check table is read by the structure tool. A new 1.0 feature
  without a check, or without a reason why it has none, fails the
  repository's check (`output_checks.dart:1-11`).
- `MaskedDevice` lets every fallback branch and the honesty check run on
  the machine at hand. Its doc states plainly what it does not mask.
- The Direct3D 12 tables are exhaustive and held by a rule, and the
  review's claim that nothing frozen had to change holds, apart from N1 and
  N3.
