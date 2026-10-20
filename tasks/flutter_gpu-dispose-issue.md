# Draft: flutter_gpu issue for a native dispose

For Dmitrii to file at https://github.com/flutter/flutter/issues/new (label
`e: impeller`, `team-engine`; flutter_gpu issues are tracked there). Not
filed. Once it is, its link replaces "is to be filed and linked here" in
`SUPPORT.md` ("Flutter GPU") and goes into the comment above
`GpuRenderBackend.dispose` in
`packages/flutter3d_impeller/lib/src/gpu_device.dart`.

Checked against the flutter_gpu that Flutter 3.47.0 ships
(`bin/cache/pkg/flutter_gpu/lib/src/`, 2026-10-19): `Texture`,
`DeviceBuffer`, `RenderPipeline` and `ShaderLibrary` are
`NativeFieldWrapperClass1` subclasses, and none of them has a `dispose`
or any other call that frees its native side.

The two measurements below are blank on purpose: fill them from a run on
a real device before filing, or delete that paragraph.

---

**Title:** [flutter_gpu] Add `dispose()` to `Texture` and `DeviceBuffer` (and `RenderPipeline`) so GPU memory can be freed deterministically

### What is missing

flutter_gpu has no way to free a GPU resource. `GpuContext.createTexture`
and `createDeviceBuffer` allocate device memory, and the only way to give it
back is to drop every Dart reference and wait for the garbage collector to
finalize the wrapper. `dart:ui` has had `Image.dispose()` and
`Picture.dispose()` for this reason for years; flutter_gpu's objects have no
equivalent.

We'd like:

```dart
abstract base class Texture {
  /// Releases the texture's device memory now. Using the texture afterwards
  /// (binding, overwrite, asImage) throws a StateError.
  void dispose();
  bool get debugDisposed;
}
```

and the same on `DeviceBuffer` and `RenderPipeline`. A `dispose` called
while a submitted command buffer still references the resource can defer
the native release until that work completes, the way Impeller already
keeps resources alive for in-flight command buffers.

### Why it matters

I maintain flutter3d, a 3D engine whose Impeller backend is built on
flutter_gpu. Our hardware interface has `releaseTexture`, `releaseGeometry`
and `releasePipeline`, and on WebGL2 and WebGPU each of these frees at the
call. On flutter_gpu the same methods can only drop our reference and hope.
A few cases where that shows:

- **Loading and dropping models.** A scene that loads a large glTF, shows it
  and replaces it with another holds both sets of textures and vertex
  buffers until a GC happens to run. On a phone that's the difference
  between fitting in memory and being killed by the OS. We currently tell
  users to keep models they'll need again rather than reload them, which
  is advice that exists only because of this.
- **Render targets that follow the window size.** Resizing a window through
  many sizes makes a new color/depth target per size. Every old one waits
  for the collector.
- **Readback staging.** Reading a region back (an exposure meter, picking)
  copies into a staging texture. We pool them, but the pool has to be
  bounded, and every texture it evicts is again GPU memory only the
  collector can reclaim. When `copyTextureToTexture` or `submit` throws,
  the staging texture we took is lost the same way.

The Dart heap of these objects is tiny, so the collector has little reason
to run soon; the memory that matters is on the GPU side.
<!-- Confirm before filing: whether the wrappers report their native size
     to the Dart VM as external allocation. If they do, say so and soften
     the sentence above to "the collector runs on Dart-heap pressure and
     its own schedule, not when the GPU is short". -->

### Minimal repro

With Impeller and flutter_gpu enabled (`--enable-impeller
--enable-flutter-gpu`, or `FLTEnableFlutterGPU` in Info.plist), on macOS
or iOS:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 200 textures of 2048x2048 RGBA8, 16 MiB each, every one dropped at once.
  for (var i = 0; i < 200; i++) {
    gpu.gpuContext.createTexture(gpu.StorageMode.devicePrivate, 2048, 2048);
    // Nothing to call here: there is no texture.dispose().
  }
  runApp(const SizedBox());
}
```

Watch the process's GPU memory (Xcode's memory gauge, or `footprint` /
Instruments' Metal resource allocations): it climbs to roughly 3.2 GiB
and drops only when the collector runs. With a `dispose()` in the loop it
should stay near 16 MiB.

Measured on ____ (device, Flutter version): peak ____ MiB, back to ____ MiB
after ____ s / after a forced GC.

### Where this comes from in our code

- `GpuRenderBackend.dispose`, `releaseTexture`, `releaseGeometry`: no-ops
  with a comment saying there is no call to make
  (`packages/flutter3d_impeller/lib/src/gpu_device.dart`).
- `GpuPipeline.release` can only null its fields
  (`packages/flutter3d_impeller/lib/src/gpu_pipeline.dart`).
- The readback's staging pool is bounded because an evicted texture can't
  be freed (`packages/flutter3d_impeller/lib/src/staging_pool.dart`,
  `gpu_readback.dart`).

Source: https://github.com/pleiondev/flutter3d

### Alternatives we considered

- **Calling the collector.** There is no public API for that in a release
  build, and it would be a pause at the worst moment anyway.
- **Pooling everything.** We do it for staging textures. It caps the
  damage; it doesn't free anything, and a pool keyed by size grows with
  the number of sizes it has seen.
- **Reusing one big texture or buffer and sub-allocating.** Possible for
  buffers, but it means writing an allocator on top of a GPU API that
  already has one underneath.
