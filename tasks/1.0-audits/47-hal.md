# 47. The HAL and the backends after 4.4E and 5W (4.7b, 2026-10-25)

Read-only audit of R3 at `16c1a28ef` against `v1.0.0-rc.2` (`50b3e6a89`).
Scope: `flutter3d_hardware` (HAL.md included), `flutter3d_impeller`, `flutter3d_webgl`, `flutter3d_webgpu`, `flutter3d_cpu`, `flutter3d_wgpu`, `flutter3d_conformance` (HAL checks), `examples/flutter3d_backend_null`, and the one `endFrame` call in `flutter3d_core`'s `renderer.dart`. Method: `git diff v1.0.0-rc.2..R3` over each package's `lib/` and `api/*.api` (snapshots regenerated 2026-10-25 13:24), then each new shape read in source.

## 1. Additivity against rc.2

**I found no non-addition in scope.** `1.0.0-rc.2_to_rc.3.yaml` correctly has no entry for these packages, and no **Breaking:** line is owed.

| Package | Removed lines in api diff | What they are | Verdict |
|---|---|---|---|
| flutter3d_hardware | 2 | `DeviceError(…, this.subject)` gains an optional param; `FakeBackend(…, this.extensions)` (testing library) gains one too | additive |
| flutter3d_webgl | 1 | `WebGlDevice` (final) also mixes in `PlatformTextures<web.HTMLVideoElement>` | additive |
| flutter3d_webgpu | 1 | `WebGpuDevice` (final) also mixes in `PlatformTextures<web.HTMLVideoElement>` | additive |
| flutter3d_cpu | 2 | `PbrShader with CpuScreenDerivatives`; `atlasDistance(…, {scale})`, both in `builtin.dart`, which its header puts outside semver for applications | additive |
| flutter3d_conformance | 2 | `conformanceReport(…, {manifest})`; `pluginCheckNames` const grew | additive |
| flutter3d_wgpu | 0 | 77 lines added | additive |
| flutter3d_impeller, flutter3d_conformance_render | 0 | no api change | n/a |

Every member that `GraphicsDevice` gains has a body:
- `beginFrameWith(DeviceFrameInfo)` calls `beginFrame()`.
- `endFrame()` does nothing.
- `pushErrorScope` and `popErrorScope` are kept by the base class.
- `readbackLevel` goes through `readback` or a buffer copy.
- `extensions` is empty, and `extension<T>()` answers from it.

`PlatformTextures.overwriteFromPlatformImage` refuses by default. A backend written against rc.2, including the null example (untouched), still compiles and behaves as before. `MaskedDevice`, `RecordingDevice` and `ValidatingDevice` forward each new member. `flutter3d_core`'s 55 removed api lines are 4.7a's and 4.7d's to check. The renderer's frame ends add no signature.

## 2. New shapes that would freeze badly (blockers)

| # | Where | What | Fix |
|---|---|---|---|
| 47b-1 | `flutter3d_wgpu/lib/src/wgsl_stages.dart:123` (also `:390`, `flutter3d_app/lib/src/wgpu_engine_stages.dart:57`) | `WgslTextureDimension` is a public enum describing a section that carries a version and is expected to grow; any new case breaks an exhaustive switch. | A final class with constants, `values` and a lookup, like `WgpuBackend`. |
| 47b-2 | `flutter3d_wgpu/lib/flutter3d_wgpu.dart:111-151`; `wgpu_drawing_device.dart:23-27` | `WgpuDrawing.open` requires `width` and `height` beside a `DeviceRequest` that already requires both: two sources for the size and no rule for which wins. | Take the size from the request. |
| 47b-3 | `flutter3d_webgl/lib/src/webgl_xr.dart:19`; `flutter3d_webgpu/lib/src/webgpu_xr.dart:48`; `flutter3d_app/lib/src/xr/web_xr_session_web.dart:1151-1159` | The web XR canvas sources are public extensions reached by casting to the concrete device class, the cast rc.3's own `DeviceExtension` replaces; under a `ValidatingDevice` WebXR silently falls back to a readback every frame. | Publish each as a `DeviceExtension` (`WebGlXrCanvas`, `WebGpuXrCanvas`) and read it with `device.extension<T>()`. |

## 3. Shapes checked and found sound

- **`DeviceFrameInfo`**: a final class, `frameId` required and `targetPresentTime` optional, so it can gain a field. It is not named `FrameInfo` or `FrameTiming`, as the plan asked.
- **`DeviceErrorFilter`, `HalRule`, `NativeHandleKind.dmaBuf`/`eglImage`**: open sets (private constructor, `values`, `byName`).
- **`DeviceError.subject`**: optional `Object?`.
- **`popErrorScope()`**: answers `Future<List<DeviceError>>`.
- **`DeviceExtension`**: abstract base, reached by type through any wrapper.
- **`AdaptersPassedOver`, `BackendChoice`, `BackendPassedOver`**: final classes. `BackendPassedOver` can gain an optional `error` later.
- **`ValidatingDevice`**: a final class with a factory. `onViolation` receives the whole `HalContractViolation`, which works as its context. `pushDeclared` belongs to a final class, so it can gain named parameters.
- **The HAL checks**: `frameChecks` and the video-plane check join the standard suite and decline by feature.
- **`registerWgpuDrawingBackend`**: a registration in the existing style.

## 4. Not blockers, but worth deciding before 1.0

- **`overwriteFromPlatformImage(TextureHandle, I)` has no options.** WebGPU's `copyExternalImageToTexture` takes an origin, a mip level, flipY and premultiplication. A later option would need a second member, because backends override this one. That is acceptable under the mixin's own rule ("a member a minor adds breaks no backend"), but the decision should be deliberate.
- **`readbackLevel(TextureCopyLocation, {width, height})` reads one layer.** That matches the copies' shape. If a depth or layer count is ever needed, it has to be a new member, since backends override this one.
- **`WgpuDrawingDevice` can be extended by outsiders.** It is an `abstract base class` with a public constructor, while its doc says only the native device extends it. Whatever it gains later must have a body.
- **The wgpu reflection model is public only to copy webgpu's table into it.** `WgslStage`, `WgslBlock`, `WgslBlockMember`, `WgslSampler` and `WgslAttribute` are public so that `flutter3d_app/lib/src/wgpu_engine_stages.dart` can rebuild webgpu's table, whose types are unexported. One shared reflection model, in `flutter3d_shaders` or `flutter3d_hardware`, would freeze one model instead of two.
- **The section's writer and reader do not match.** `wgsl_section.dart` writes no `comparison` and only `2d`/`cube`, but the reader accepts all of them. Additive, but the reader is ahead of the writer.
- **Some calls still match on the concrete class, so they miss through a wrapper:**
  - `sidecarAdapterInfo` (`sidecar_native.dart:33`) still uses `is WgpuComputeDevice`.
  - The renderer finds `ValidatingDevice` by class (`renderer.dart:6650`), so `RecordingDevice(ValidatingDevice(x))` loses the declared-use checks.
  - `BackendChoice.of` answers null for a wrapped device.
  - Presenters dispatch by device type, so a wrapped device has no presenter.

  These are behaviour, not shape. The first two could move to a `DeviceExtension` later as an addition.
- **On the web, `PlatformTextures<web.HTMLVideoElement>` erases to `PlatformTextures<JSObject>`.** `copiesPlatformImage` therefore answers true for any JS object. An `ImageBitmap` then fails inside `webgl_video.dart:18` on `videoWidth`, rather than with the documented `DeviceResourceException`. This is a bug fix for the 5A owner: check the object's kind and refuse by name.
- **The default device changes on Linux and Windows.** `platformDevices` now tries wgpu before the CPU there. This is the plan's 5W, and flutter3d_app's CHANGELOG says so. A custom `DeviceRegistry` opts out.
- **The CPU clip helpers are new and public in `builtin.dart`** (`clipInfoBlock`, `clipStages`, `clippedAway`, `withClipBlock`). They go with the clip block when it folds into FragInfo, which is that row's work.

## 5. Not done

- No tests run (the audit is read-only).
- `api_against_pub.sh` was not run; the snapshot diffs stood in for it.
- No hardware proof: the wgpu device on D3D12 (R0.6) and on Linux GPU or lavapipe is still R0's and 5W's.

## Resolved at integration (4.7Z, 2026-10-25)

- 47b-1, 47b-2, 47b-3: row fix-4.7b. At integration `WgslTextureDimension`'s `wireName`/`byWireName` became `name`/`byName` (the section's spelling is the stable name), so the set carries what every open set carries.
- The CPU clip helpers: row D-clip removed `clipStages` and `withClipBlock`; `clippedAway` takes the block it reads.
- Still open, not blockers: the options-less `overwriteFromPlatformImage`, the duplicate public reflection model in flutter3d_wgpu, the class-matched calls that miss through a wrapper, and the `ImageBitmap` refusal on the web.
