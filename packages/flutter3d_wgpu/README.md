# flutter3d_wgpu

wgpu-native for flutter3d, over [wgpu-native](https://github.com/gfx-rs/wgpu-native) through `dart:ffi`, as two devices. The compute sidecar (`WgpuSidecar`) is a `GraphicsDevice` that computes and draws nothing, beside a drawing device that has no compute. `WgpuDrawing`, since 1.0.0-rc.3, is a whole drawing device: the engine's WGSL on Direct3D 12, Vulkan or Metal, its frame shown by copy in a Flutter image (see [The device that draws](#the-device-that-draws)).

A frame's compute step runs where the frame can run it. The device that draws comes first, when it has compute (WebGPU does; Impeller will when flutter_gpu has compute pipelines). This package is second: a GPU beside the drawing device, on every native target. The CPU is last, through `flutter3d_cpu`. The order is the hardware layer's (`FrameCompute` in `flutter3d_hardware`), and nothing above it chooses: a frame-graph `ComputeStep` in `flutter3d_core` is told where it landed.

```dart
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';

final registry = DeviceRegistry<Object>();
registerWgpuSidecar(registry); // the sidecar
registerCpuBackend(registry); // the CPU, and the fallback backend
final device = await registry.open(width: 1280, height: 720);
// Frames drawn on `device` now compute on it, then the sidecar, then the
// CPU: a renderer's addComputeStep and addWorkload place there.
```

## The same kernels, the same bytes

A kernel is written once, in the kernel language (`kernel <N>`; a material's `compute` block is lowered to it), and travels in a shader bundle's kernel section. The sidecar loads it as WebGPU does: translated to WGSL by `flutter3d_shaders`, then compiled by wgpu. The four kernels of the conformance suite (a prefix sum, a particle step, a skinning pass and a blur from a texture into a storage texture) give the bytes the CPU gives on it; `test/sidecar_test.dart` runs them against the device.

That holds because the WGSL rounds every f32 sum, difference and product where the source rounds it. Metal's compiler fuses a multiply into the add beside it and reorders sums, and before the rounding the particle step came out one ulp off in eight values of sixteen hundred.

## The device that draws

`WgpuDrawing.open` gives the other half: a device that draws the engine's WGSL on Metal, Vulkan or Direct3D 12 and computes on the same device, so a frame drawn there places its compute steps there before the sidecar. Since 1.0.0-rc.4 it has what wgpu itself has: storage buffers and storage textures in render stages (named in the stage's `storage` reflection of the WebGPU section), multi-draw-indirect, timestamp and occlusion queries, render bundles, indirect dispatch, mapped and synchronous buffer reads, cube-array and 1D textures, and a border colour where the adapter clamps to one. It refuses by name only what wgpu lacks: separate stencil masks per face, a viewport past its target, pipeline statistics on Metal (wgpu-native has them on Vulkan and Direct3D 12), zero-copy sharing with another device, and multiview outside the build described below.

## Getting what it computed to the screen

`SharedBuffer` and `SharedTexture` in `flutter3d_hardware` hand the sidecar's output to the drawing device. Today they copy through host memory: flutter_gpu cannot make a texture over a native handle, so Impeller refuses the import, and a demand for zero copy is a `SharingException` that says which half is missing. On Metal the sidecar can already give its half: `WgpuSidecar.metalTextureOf` returns the `MTLTexture` behind a texture it made.

## Building

The build hook fetches the pinned wgpu-native release for the target, checks its sha256, and links the static library into `f3d_wgpu`, the small C surface in `csrc/`. The fetch is `tool/hook/wgpu_native.dart`, which `flutter3d_physics_native` keeps a copy of (a structure rule holds the two to the same bytes), so both link the same release. What it costs: `f3d_wgpu`, with wgpu-native in it, is about 11 MB (macOS arm64, 2026-10-13), and a download at the first build. Without a release for the target, or without a network, the hook says so and builds nothing; `WgpuSidecar.open` then refuses with the reason and the frame computes on the CPU. In the browser there is no sidecar: WebGPU computes for itself.

## Both eyes in one pass

The drawing device can draw several views of a frame in one pass, each into its own layer, which is how a headset's two eyes cost one scene pass instead of two. wgpu has multiview on Vulkan, Metal and Direct3D 12, but the released wgpu-native has no field to say which views a pass draws, so the release this package links cannot use it. An application that wants it asks for a build of the same release's source with that field added:

```yaml
# the application's pubspec.yaml
hooks:
  user_defines:
    flutter3d_wgpu:
      multiview: true
```

The hook then fetches the release's source (its sha256 pinned beside the binaries'), makes the two edits in `tool/hook/wgpu_native_multiview.dart` and builds it with cargo. That takes minutes the first time and needs cargo, the target's Rust standard library and libclang. Where any of them is missing the hook says so and links the release, and the device draws a stereo frame a view at a time as before. `xrDevices()` in `flutter3d_app` tries this device first for a headset, and only where it has multiview.
