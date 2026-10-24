/// The engine's own compute stages, written in the kernel language — 1.0,
/// since kernel language 3.
///
/// **One source, every placement.** These four were GLSL compute shaders,
/// each translated by glslang and naga into WGSL for WebGPU and written a
/// second time by hand in Dart for the software rasteriser, and the
/// sidecar, which runs kernels only, could run none of them. Read from this
/// source, each is the same tree on every placement: WGSL for WebGPU and
/// the sidecar, a Dart kernel for the CPU, and the same bytes from each.
///
/// The names, the bindings and the uniform block are the GLSL's, so a
/// caller binds `Values`, `SortKeys` or `SortInfo` as it did.
///
/// * `PrefixSum`: an inclusive prefix sum over 1024 unsigned integers in
///   one workgroup of 256 invocations, four each, the partial sums scanned
///   in workgroup memory by doubling — the conformance probe a barrier
///   that does not hold cannot pass.
/// * `SplatSortCount`, `SplatSortScan`, `SplatSortScatter`: one 8-bit pass
///   of the GPU splat sort's radix sort. `SortInfo.sort` is the count, the
///   shift, the number of 256-key tiles and the mode (0: a key's splat is
///   its own index; 1: read it from `SortOrderIn`; 2: as 1, and write the
///   six indices of its quad instead of the key and the splat).
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart' show ShaderBundle;

import 'compute_kernel.dart';

/// The source of [engineKernels], in kernel language 3.
const String engineKernelSource = r'''
kernel 3
// The engine's own compute stages.

compute PrefixSum {
  workgroup 256;
  buffer Values: u32[] read_write;
  shared partial: u32[256];
  kernel {
    let i = local_id.x;
    let base = i * 4u;
    let s0 = Values[base];
    let s1 = s0 + Values[base + 1u];
    let s2 = s1 + Values[base + 2u];
    let s3 = s2 + Values[base + 3u];
    partial[i] = s3;
    barrier();
    for k in 0u .. 8u {
      let offset = 1u << k;
      var add = 0u;
      if i >= offset { add = partial[i - offset]; }
      barrier();
      partial[i] = partial[i] + add;
      barrier();
    }
    var before = 0u;
    if i > 0u { before = partial[i - 1u]; }
    Values[base] = before + s0;
    Values[base + 1u] = before + s1;
    Values[base + 2u] = before + s2;
    Values[base + 3u] = before + s3;
  }
}

compute SplatSortCount {
  workgroup 256;
  buffer SortKeys: u32[] read;
  buffer SortCounts: u32[] read_write;
  uniform SortInfo { sort: vec4; }
  shared digits: u32[256];
  kernel {
    let count = u32(SortInfo.sort.x);
    let shift = u32(SortInfo.sort.y);
    let tiles = u32(SortInfo.sort.z);
    let tile = group_id.x;
    let t = local_id.x;
    let i = tile * 256u + t;
    var digit = 256u;
    if i < count { digit = (SortKeys[i] >> shift) & 255u; }
    digits[t] = digit;
    barrier();
    var n = 0u;
    for j in 0u .. 256u {
      if digits[j] == t { n += 1u; }
    }
    SortCounts[t * tiles + tile] = n;
  }
}

compute SplatSortScan {
  workgroup 256;
  buffer SortCounts: u32[] read_write;
  uniform SortInfo { sort: vec4; }
  shared partial: u32[256];
  kernel {
    let total = 256u * u32(SortInfo.sort.z);
    let t = local_id.x;
    var carry = 0u;
    for chunk in 0u .. (total + 1023u) / 1024u {
      let at = chunk * 1024u + t * 4u;
      var v0 = 0u;
      var v1 = 0u;
      var v2 = 0u;
      var v3 = 0u;
      if at < total { v0 = SortCounts[at]; }
      if at + 1u < total { v1 = SortCounts[at + 1u]; }
      if at + 2u < total { v2 = SortCounts[at + 2u]; }
      if at + 3u < total { v3 = SortCounts[at + 3u]; }
      partial[t] = v0 + v1 + v2 + v3;
      barrier();
      for k in 0u .. 8u {
        let offset = 1u << k;
        var add = 0u;
        if t >= offset { add = partial[t - offset]; }
        barrier();
        partial[t] = partial[t] + add;
        barrier();
      }
      var before = carry;
      if t > 0u { before = carry + partial[t - 1u]; }
      if at < total { SortCounts[at] = before; }
      if at + 1u < total { SortCounts[at + 1u] = before + v0; }
      if at + 2u < total { SortCounts[at + 2u] = before + v0 + v1; }
      if at + 3u < total { SortCounts[at + 3u] = before + v0 + v1 + v2; }
      carry += partial[255];
      // Every invocation has read the chunk's total before the next chunk
      // writes over it.
      barrier();
    }
  }
}

compute SplatSortScatter {
  workgroup 256;
  buffer SortKeysIn: u32[] read;
  buffer SortOrderIn: u32[] read;
  buffer SortOffsets: u32[] read;
  buffer SortKeysOut: u32[] read_write;
  buffer SortOrderOut: u32[] read_write;
  uniform SortInfo { sort: vec4; }
  shared digits: u32[256];
  kernel {
    let count = u32(SortInfo.sort.x);
    let shift = u32(SortInfo.sort.y);
    let tiles = u32(SortInfo.sort.z);
    let mode = u32(SortInfo.sort.w);
    let tile = group_id.x;
    let t = local_id.x;
    let i = tile * 256u + t;
    let live = i < count;
    var key = 0u;
    var digit = 256u;
    if live {
      key = SortKeysIn[i];
      digit = (key >> shift) & 255u;
    }
    digits[t] = digit;
    barrier();
    if live {
      var rank = 0u;
      for j in 0u .. t {
        if digits[j] == digit { rank += 1u; }
      }
      let slot = SortOffsets[digit * tiles + tile] + rank;
      var splat = i;
      if mode != 0u { splat = SortOrderIn[i]; }
      if mode == 2u {
        for k in 0u .. 6u { SortOrderOut[slot * 6u + k] = splat * 6u + k; }
      } else {
        SortKeysOut[slot] = key;
        SortOrderOut[slot] = splat;
      }
    }
  }
}
''';

/// The engine's compute stages, read from [engineKernelSource], by name:
/// what a backend's built-in library answers `PrefixSum` and the splat
/// sort's stages with.
final Map<String, ComputeKernel> engineKernels =
    Map<String, ComputeKernel>.unmodifiable(<String, ComputeKernel>{
      for (final kernel in ComputeKernel.parseAll(engineKernelSource))
        kernel.name: kernel,
    });

/// [engineKernels] as one bundle, `flutter3d.engine_kernels`: what
/// `GraphicsDevice.loadShaders` takes on a device that computes kernels
/// and ships no stage of its own.
ShaderBundle engineKernelBundle() =>
    kernelBundle('flutter3d.engine_kernels', engineKernels.values);
