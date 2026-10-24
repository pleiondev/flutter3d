# Writing a compute kernel

A kernel is a small program that runs once per invocation over a grid, reads
and writes storage buffers and images, and is written once in the **kernel
language**. You hand it to the engine as source; the hardware layer decides
where it runs (the drawing device's compute, the wgpu sidecar beside it, or the
CPU with the kernel translated to Dart) and translates it there. You never
write WGSL or Dart for it, and you never say which device it runs on.

This page is the guide. The reference for each word is the dartdoc of
`ComputeKernel` in `package:flutter3d_shaders/kernel.dart`.

## A first kernel

```text
kernel 1
compute Scale {
  workgroup 64;
  buffer values: f32[] read_write;
  buffer factor: f32[] read;
  kernel {
    let i = id.x;
    if i >= len(values) { return; }
    values[i] = values[i] * factor[0];
  }
}
```

- `kernel 1` is the language version. Leave it out and the source is version
  1, whatever the build reading it is; a source newer than the build reading
  it is refused with both numbers.
- `workgroup x, y, z;` is how many invocations a workgroup runs. A dispatch of
  `n` workgroups along x runs `64 × n` invocations here, so every kernel
  checks its index against the data (`if i >= len(values) { return; }`).
- Bindings come next, in order: `buffer name: f32[] | i32[] | u32[]` (`read`
  by default, or `read_write`), `texture name: rgba8` (read with
  `load(t, x, y)`), `image name: rgba8` (written with `store(i, x, y, v)`).
  Kernel language 2 adds `atomic` buffers of `i32` or `u32`
  (`KernelBinding.atomic` says which); kernel language 3 adds the formats
  and blocks below.
- The body has `let`, `var`, assignment and `+=` and its kin, `if`/`else`,
  `for i in a .. b`, `break`, `continue` and `return`; the types `f32`, `i32`,
  `u32`, `bool` and `vec2` to `vec4`; WGSL's operators; and `len`, `width`,
  `height`, the conversions, `min`, `max`, `clamp`, `abs`, `floor`, `ceil`,
  `round`, `trunc`, `select`, `sqrt`, `sin`, `cos`, `pow`.

In versions 1 and 2 invocations are independent, and each element of a plain
buffer is written by one invocation. Version 3 lets a workgroup work together.

## Kernel language 3: a workgroup together

```text
kernel 3
compute Scan {
  workgroup 64;
  buffer values: u32[] read_write;
  uniform info { rounds: u32; scale: f32; }
  shared partial: u32[64];
  kernel {
    let t = local_id.x;
    let i = group_id.x * 64u + t;
    partial[t] = values[i];
    barrier();
    for k in 0u .. 6u {
      let offset = 1u << k;
      var add = 0u;
      if t >= offset { add = partial[t - offset]; }
      barrier();
      partial[t] = partial[t] + add;
      barrier();
    }
    values[i] = partial[t];
  }
}
```

- `shared name: f32[N];` (or `i32`, `u32`) is an array in workgroup memory:
  one per workgroup, zero when it starts, read and written by every
  invocation in it. All of a kernel's shared arrays together take at most
  16384 bytes, what every device that computes has.
- `barrier();` holds every invocation of the workgroup until all have reached
  it; what one wrote before it, to workgroup memory or to a buffer, is what
  the others read after it.
- `local_id` is the invocation's place in its workgroup and `group_id` the
  workgroup's place in the dispatch; `id` is still the global one.
- `uniform name { member: type; … }` is a uniform block of `f32`, `i32`, `u32`
  and `vec2` to `vec4` members, read as `name.member`. Bind it with
  `ComputeEncoder.bindUniformBlock(stage, 'name', {...})`: each member a
  float list, an integer member's value written as a whole number
  (`Float32List.fromList([3])` for a `u32` of 3). `KernelBinding.block` has
  the layout, and `KernelUniformBlock.pack` the bytes every placement makes
  of it.
- A `texture` or an `image` may be `rgba16float`, `rgba32float` or `r32float`
  as well as `rgba8`; `KernelBinding.textureFormat` says which, and the
  storage texture you bind must be that format. Only RGBA8 stores are
  rounded to a level by the kernel; a float format is the device's own
  conversion. The wgpu sidecar makes RGBA8 textures only, so it refuses a
  kernel with a float image at the load and the work goes to the next
  device.

**Where a barrier may stand.** Every invocation of a workgroup must reach a
barrier, and by the same way, as WGSL demands. So the `if`s and `for`s around
it are decided by values every invocation shares: literals, uniform block
members, `group_id`, `len`, `width`, `height`, and `let`s made of them. A
`var`, `id`, `local_id`, a buffer or workgroup memory is not such a value,
and neither is an f32 sum, difference or product. No invocation may have
returned, or left a loop, under a branch the others did not take before a
barrier it would have reached. The parser refuses a kernel that breaks this,
with the line, so a kernel it reads is one every GPU compiles. A `return`
after the last barrier is fine.

On the CPU a workgroup with a barrier runs in step: the statements that hold
a barrier run phase by phase over all its invocations, and the rest run per
invocation between them, so the CPU computes what the GPU does.

**The engine's own compute stages are version 3 kernels.** `PrefixSum` and
the splat sort's three passes are `engineKernels` in
`package:flutter3d_shaders/kernel.dart`, one source that WebGPU, the sidecar
and the CPU each translate. The conformance scan ("a compute pass scans a
buffer in place") runs it on all three and holds them to the same bytes.

## The portable profile

With nothing declared, a kernel must fit what every device that computes
offers, which is below WebGPU's defaults:

| Limit | Portable value |
|---|---|
| Invocations in one workgroup (`x × y × z`) | 128 |
| Storage buffers one kernel binds | 8 |

A kernel past the profile is refused on every device, with the reason, because
it would run on some machines and not on others. If you need more, declare
`ComputeRequirement.beyondPortableProfile` on the step or the workload; the
kernel is then held to each device's own `DeviceLimits`, and a device whose
limits fall short is passed over by name.

Every encoder also checks two things at the call, the same on every backend: a
storage binding starts at a multiple of `minStorageBufferOffsetAlignment`, and
a dispatch asks for at most `maxComputeWorkgroupsPerDimension` workgroups
along each axis. Both are a `RangeError` on the CPU exactly where WebGPU would
refuse them later in the browser.

## What is exact, and what is within a tolerance

Every placement computes these to the same bits: the integers, the f32 `+`,
`-` and `*`, the comparisons, `min`, `max`, `clamp`, `abs`, `floor`, `ceil`,
`round`, `trunc`, `select` and the conversions. The WGSL translation rounds
each f32 operation where it stands, so no compiler fuses a multiply-add or
reorders a sum, and the Dart translation rounds to f32 after each one.

Five operations are a GPU's own to within a tolerance. Each tolerance is
declared in `kernelTolerances` (`package:flutter3d_hardware`), WGSL's own
accuracy rounded up, and the conformance suite holds every device to it
against the Dart translation of the same kernel:

| Operation | Tolerance | Over |
|---|---|---|
| `/` | 3 ulp | a divisor of magnitude 2^-126 to 2^126 |
| `sqrt` | 5 ulp | every non-negative input |
| `sin` | 1/2048 absolute | inputs from -π to π |
| `cos` | 1/2048 absolute | inputs from -π to π |
| `pow` | 16 ulp | a positive base, with \|exponent × log2(base)\| at most 6 |

`ComputeKernel.inexactOperations` names the ones a kernel makes, read off its
typed tree: an integer division is exact on every placement and is not one.

A kernel that keeps to the exact operations gives the same bytes on the
device, the sidecar and the CPU. One that divides or calls `sqrt`, `sin`,
`cos` or `pow` gives results within these tolerances of each other.

## Requirements, not placements

Where a kernel runs is the hardware layer's to say. What a step or a workload
may say is what it **requires**, as `ComputeRequirement`s:

- `ComputeRequirement.bitExact`: the same bytes on every machine, for a game
  that replays a match, rolls a frame back or compares one peer's world with
  another's. Work that keeps to the exact operations runs anywhere. Work that
  uses one of the five above is placed only where they are computed the one
  way every machine computes them: the work's own host code, or a device that
  runs the kernels translated to Dart. A GPU is passed over, with that reason.
- `ComputeRequirement.beyondPortableProfile`: see the profile above.

```dart
final class Rollback extends ComputeWorkload {
  @override
  Set<ComputeRequirement> get requirements =>
      const <ComputeRequirement>{ComputeRequirement.bitExact};
  // ...
}
```

## When a kernel fails on a device

A kernel that fails to load on a GPU (bad WGSL from a translator, a limit the
adapter did not report) is passed over, and the work runs on the next device
the rule offers. That fallback is never silent: it is a `ComputeFallback` on
`FrameCompute.fallbacks`, an instant event on the timeline (`compute
fallback`) and a log line (`flutter3d.compute`), each with the reason; the
`PlacedWork` a placement answers lists every device passed over.

In a test, a debug build and a conformance run, the fallback throws a
`ComputeFallbackError` instead, so the bug is seen where it happens.
`FrameCompute.of(device).strict = false` turns that off for a test that means
to fall back. A refusal the machine decides (`CapabilityException`) falls back
quietly either way.

## Running a kernel: a step or a workload

A **`ComputeStep`** is a pass of the frame graph that computes. It names its
kernels and records its work on the site the layer chose:

```dart
final class Glow extends ComputeStep {
  @override
  String get name => 'glow';

  @override
  List<ResourceId> get writes => const <ResourceId>[ResourceId('glow')];

  @override
  late final List<ComputeKernel> kernels = ComputeKernel.parseAll(source);

  @override
  void record(ComputeContext context) {
    final stage = context.stage('Glow');
    context.beginPass()
      ..bindPipeline(pipelineFor(context.device, stage))
      ..bindStorageBuffer(stage, 'glow', glowOn(context.device))
      ..dispatch(groups)
      ..submit();
  }
}
```

Add it with `RendererSteps.addComputeStep`. A step on a device beside the
frame's (`context.isOnFrameDevice` false) hands its results to the drawing
device through `SharedBuffer` or `SharedTexture`. `examples/outside_plugin`
has a complete one, `HeatGlow`.

A **`ComputeWorkload`** is a simulation's step handed over as kernels and
buffers. The engine allocates the buffers where the workload lands, records
its frame through a `WorkloadRecorder`, and copies what it draws across. A
workload with an implementation of its own on the host (`hasHost`) runs that
where no GPU takes it. The recorder has **queue semantics on every executor**:
the frame's writes land before its first dispatch, whatever order they were
recorded in, as on a GPU queue.

## Testing a kernel

- **The numbers**: run it on `cpuComputeDevice()` from `flutter3d_cpu`. It is
  the Dart translation every other placement is held to, and it runs on the
  VM with no GPU.
- **A workload placed as on a GPU**: `cpuComputeDeviceStandingInForGpu()` from
  `package:flutter3d_cpu/testing.dart` makes the CPU device answer
  `isSoftware` false, so a workload with host code of its own is placed on it
  as on a GPU, and you can check its kernels against its host code.
- **What a step encodes**: `FakeBackend(compute: true)` from
  `package:flutter3d_hardware/testing.dart` records every bind and dispatch in
  `computePasses`, after the same range and dispatch checks a real encoder
  makes.
- **The tolerances and the bytes**: the conformance suite's `computeChecks`
  run the four exact kernels and the five tolerance checks on any device you
  hand them.
