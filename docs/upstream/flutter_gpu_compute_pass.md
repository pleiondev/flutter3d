# Proposal: a `ComputePass` in `flutter_gpu`

**Superseded, and not to be filed.** Upstream merged a compute pass, compute
pipelines and binding sets into `flutter_gpu` on 2026-10-26
([flutter/flutter#193805](https://github.com/flutter/flutter/pull/193805),
closing #188480), and 2D texture arrays on 2026-09-24
([flutter/flutter#190036](https://github.com/flutter/flutter/pull/190036)).
Neither is on the supported Flutter stable yet. The Impeller backend finds
both at run time (`GpuRenderBackend.upstreamFeatures`, see
`packages/flutter3d_impeller/lib/src/gpu_upstream.dart`) and keeps refusing
them, with a message that says when they light up, until the one Flutter
floor carries them. What is left of this page's work is a check, when that
happens, that `ComputeEncoder` maps onto the merged `ComputePass` and binding
sets with no change to the HAL. The draft below is kept as the record of what
the engine asked for.

*A draft for the Flutter engine's issue tracker, written from flutter3d's side.
It was never filed.*

## The ask

`package:flutter_gpu` can draw but not compute. Impeller already has compute
inside the engine (`impeller/renderer/compute_pass.h`, a compute pipeline, and
impellerc compiling `.comp` stages to MSL and SPIR-V), but none of it reaches
Dart. We would like `flutter_gpu` to expose it: a compute pipeline made from a
compute shader in a shader bundle, and a compute pass on a command buffer that
binds storage buffers, uniforms and textures and dispatches workgroups.

## Why we need it

flutter3d is a 3D engine on Flutter with several drawing backends: Impeller
through `flutter_gpu`, WebGPU, WebGL2 and a software rasteriser. Compute is
part of the engine's contract (particles, the GPU splat sort for Gaussian
splats, skinning, material textures computed per frame, user kernels written
in our kernel language). On WebGPU it runs on the drawing device. On Impeller
it cannot, so today we run it on a second device: a wgpu "sidecar" opened
beside Flutter's, and the results come back to the frame through a texture
copy every frame. That works, and our conformance suite holds it to the same
bytes as the CPU, but it costs a second GPU device per app, a copy per frame
for anything the frame draws, a native library of a few megabytes, and a
platform list that is wgpu's rather than Flutter's. On iOS and Android it is
the reason a compute-heavy scene is slower on Impeller than the same scene in
a browser on the same phone.

We think we are not the only ones: anyone doing GPU particles, image
processing, or simulation on `flutter_gpu` is in the same place.

## A sketch of the API

Kept close to the render pass that exists, so it reads as the same library.

```dart
// gpu_context.dart
bool get doesSupportCompute;           // false on GLES, true on Metal and Vulkan
ComputePipeline createComputePipeline(Shader computeShader);

// shader.dart: a bundle entry of type compute, as impellerc already writes
// for `.comp` sources.
ShaderStage.compute

// command_buffer.dart
ComputePass createComputePass();

// compute_pass.dart
base class ComputePass {
  void bindPipeline(ComputePipeline pipeline);
  void bindStorageBuffer(UniformSlot slot, BufferView view); // read or read-write, as declared
  void bindUniform(UniformSlot slot, BufferView view);
  void bindTexture(UniformSlot slot, Texture texture, {SamplerOptions? sampler});
  void bindStorageTexture(UniformSlot slot, Texture texture); // writeonly
  void dispatch(int x, [int y = 1, int z = 1]);
}

// buffer.dart: a usage a storage binding can require.
DeviceBuffer createDeviceBuffer(StorageMode mode, int size, {bool storage = false});
```

The semantics we would rely on, all of which Impeller's compute pass already
has on Metal and Vulkan:

- Workgroup size from the shader (`local_size_x/y/z`), and the device's
  limits readable: invocations per workgroup, workgroup storage bytes,
  workgroups per dimension, storage buffers per stage.
- Workgroup (shared) memory and `barrier()` in the shader.
- Queue order: a compute pass submitted before a render pass in the same
  command buffer, or an earlier one, is complete before the render pass reads
  what it wrote. Today we would need nothing finer than that.
- A storage buffer that a render pass can then bind as a vertex or index
  buffer, so a sort or a skinning pass feeds a draw without a copy.

What we would not need in a first version: indirect dispatch, atomics on
textures, read-write storage textures, subgroups, timestamp queries inside a
compute pass. Each is useful later; none blocks the case above.

## What we can do on our side

- Our kernel language already translates every kernel to WGSL; adding a GLSL
  `.comp` translation for impellerc is a contained piece of work, and we would
  write it as soon as there is a pass to hand the result to.
- We keep a conformance suite that runs the same kernels on every placement
  and compares bytes, including the five operations a GPU computes within a
  tolerance. We would run it against the new pass on Metal and Vulkan and
  report what we find, and we are happy to contribute tests to the engine's
  own suite.
- We can test on the devices we have (macOS on Apple silicon, iOS, Android
  with Vulkan) and send numbers before and after for the splat sort and the
  particle step.

## Open questions for the engine team

- Is exposing the existing compute pass wanted, or is compute in `flutter_gpu`
  deliberately waiting for something (the GLES story, a different shape of
  API)? If the latter, what would you like a contribution to look like?
- Should `doesSupportCompute` be a feature flag on the context, as above, or
  a capability on the shader library?
- How should storage buffer usage be declared: a flag on `createDeviceBuffer`,
  or inferred from the first binding?

## Status here

Until there is a pass, flutter3d on Impeller computes on the wgpu sidecar,
and kernel language 3 (workgroup memory, barriers, uniform blocks) runs there
with the same bytes as on WebGPU and the CPU. A `ComputePass` in `flutter_gpu`
would let the Impeller backend drop the sidecar for the frame's own compute
and keep it only where a device has none.
