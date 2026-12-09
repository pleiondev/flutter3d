/// What both wgpu devices compute with — since 1.0.0-rc.3, when the drawing
/// device gained compute beside the sidecar.
///
/// **One kernel, one encoder, two devices.** A kernel is compiled the same
/// way on each (its WGSL, its bindings as `f3d_wgpu.h` kinds with the texel
/// format of a texture or an image above them), and a compute pass records
/// the same way: bindings by the kernel's names, each dispatch kept with
/// what was bound for it, the whole pass run on `submit`. What differs is
/// behind [WgpuKernelHost]: the sidecar binds its own textures and keeps
/// the bind groups it made, the drawing device binds views of its images
/// and makes a group a dispatch.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/kernel.dart';

import 'wgpu_bindings.dart' as w;
import 'wgpu_formats.dart' show wgpuTextureFormat;

/// The texel formats a kernel's texture or image may have on a wgpu device:
/// RGBA8, and the three floats of kernel language 3.
const Set<TextureFormat> wgpuKernelImageFormats = <TextureFormat>{
  TextureFormat.r8g8b8a8UNormInt,
  TextureFormat.r16g16b16a16Float,
  TextureFormat.r32g32b32a32Float,
  TextureFormat.r32Float,
};

/// A loaded kernel: its compiled pipeline, replaced under the handle on a
/// reload.
final class WgpuKernel {
  /// [kernel] compiled into [pointer].
  WgpuKernel(this.kernel, this.pointer);

  /// What the bundle said.
  ComputeKernel kernel;

  /// What wgpu compiled.
  Pointer<w.F3dWgpuKernel> pointer;
}

/// [binding]'s `f3d_wgpu.h` kind, its texel format above it for a texture or
/// an image; a [ShaderBundleException] naming [bundle] for a binding the
/// devices do not know, or a texel format outside [formats].
int wgpuKernelKind(
  String bundle,
  ComputeKernel kernel,
  KernelBinding binding, {
  required String device,
  Set<TextureFormat> formats = wgpuKernelImageFormats,
}) {
  int image(int kind) {
    final format = binding.textureFormat;
    final value = wgpuTextureFormat(format);
    if (!formats.contains(format) || value == null) {
      throw ShaderBundleException(
        name: bundle,
        reason:
            'the kernel "${kernel.name}" binds the '
            '${binding.kind == KernelBindingKind.image ? 'image' : 'texture'} '
            '"${binding.name}" as ${binding.element}, which $device does not '
            'make',
      );
    }
    return w.wgpuKind(kind, value);
  }

  return switch (binding.kind) {
    KernelBindingKind.buffer =>
      binding.writable ? w.wgpuStorage : w.wgpuReadOnly,
    KernelBindingKind.texture => image(w.wgpuTexture),
    KernelBindingKind.image => image(w.wgpuImage),
    KernelBindingKind.uniform => w.wgpuUniform,
    _ => throw ShaderBundleException(
      name: bundle,
      reason:
          'the kernel "${kernel.name}" binds a ${binding.kind.name}, which '
          '$device does not know',
    ),
  };
}

/// [kernel] compiled on [gpu], or a [ShaderBundleException] naming [bundle]
/// with wgpu's words.
Pointer<w.F3dWgpuKernel> compileWgpuKernel(
  Pointer<w.F3dWgpu> gpu,
  String bundle,
  ComputeKernel kernel, {
  required String device,
  Set<TextureFormat> formats = wgpuKernelImageFormats,
}) {
  final wgsl = kernel.toWgsl();
  final source = _cString(wgsl.code);
  final entry = _cString(wgsl.entryPoint);
  final kinds = calloc<Uint32>(
    wgsl.bindings.isEmpty ? 1 : wgsl.bindings.length,
  );
  final error = calloc<Uint8>(1024);
  try {
    for (final b in wgsl.bindings) {
      kinds[b.index] = wgpuKernelKind(
        bundle,
        kernel,
        b,
        device: device,
        formats: formats,
      );
    }
    final made = w.f3d_wgpu_kernel_create(
      gpu,
      source,
      entry,
      kinds,
      wgsl.bindings.length,
      error,
      1024,
    );
    if (made == nullptr) {
      throw ShaderBundleException(
        name: bundle,
        reason:
            'wgpu would not compile the kernel "${kernel.name}": '
            '${_cRead(error)}',
      );
    }
    return made;
  } finally {
    calloc
      ..free(source)
      ..free(entry)
      ..free(kinds)
      ..free(error);
  }
}

Pointer<Uint8> _cString(String text) {
  final bytes = utf8.encode(text);
  final out = calloc<Uint8>(bytes.length + 1);
  out.asTypedList(bytes.length).setAll(0, bytes);
  out[bytes.length] = 0;
  return out;
}

String _cRead(Pointer<Uint8> text) {
  var n = 0;
  while (n < 1023 && text[n] != 0) {
    n += 1;
  }
  return utf8.decode(text.asTypedList(n), allowMalformed: true);
}

/// One binding of a dispatch: a buffer with its range, or a texture with
/// the level a storage image writes.
final class WgpuBound {
  /// What [target] binds: a device's own buffer or texture object.
  const WgpuBound(
    this.target, {
    this.offset = 0,
    this.size = 0,
    this.level = 0,
  });

  /// The device's own object, null while unbound.
  final Object? target;

  /// A buffer's range: from [offset], [size] bytes (nought: to the end).
  final int offset;

  /// See [offset].
  final int size;

  /// The level of a storage texture written.
  final int level;
}

/// One dispatch: the kernel, what it bound, and the workgroups.
final class WgpuDispatch {
  /// A dispatch of [kernel] over [x] × [y] × [z] with [resources], or over
  /// the grid [indirect] holds at [indirectOffset] when it is given.
  const WgpuDispatch(
    this.kernel,
    this.resources,
    this.x,
    this.y,
    this.z, {
    this.indirect,
    this.indirectOffset = 0,
  });

  /// What runs.
  final WgpuKernel kernel;

  /// One per binding, in binding order.
  final List<WgpuBound> resources;

  /// The workgroups.
  final int x;

  /// See [x].
  final int y;

  /// See [x].
  final int z;

  /// The device's own buffer holding the grid, twelve bytes from
  /// [indirectOffset], for `ComputeEncoder.dispatchIndirect` — since
  /// 1.0.0-rc.4, on a device with `DeviceFeature.indirectDispatch`; null
  /// for a dispatch of [x] × [y] × [z].
  final Object? indirect;

  /// See [indirect].
  final int indirectOffset;
}

/// What a [WgpuComputeEncoder] asks of the device it records for.
abstract interface class WgpuKernelHost {
  /// The device: its features, limits and name.
  GraphicsDevice get device;

  /// A buffer holding a kernel's uniform block, released by the encoder
  /// once its pass is submitted.
  StorageBuffer uniformBlock(ByteData packed, int sizeInBytes);

  /// Runs [dispatches] as one pass, writing its times as [timestampWrites]
  /// says, or throws with what wgpu said.
  void submitDispatches(
    List<WgpuDispatch> dispatches,
    PassTimestampWrites? timestampWrites,
  );
}

/// A compute pass on a wgpu device; see the library comment.
final class WgpuComputeEncoder extends ComputeEncoder {
  /// A pass for [_host], writing its times as [_timestampWrites] says.
  WgpuComputeEncoder(this._host, [this._timestampWrites]);

  final WgpuKernelHost _host;
  final PassTimestampWrites? _timestampWrites;
  WgpuKernel? _kernel;
  List<WgpuBound> _bound = const <WgpuBound>[];
  final List<WgpuDispatch> _dispatches = <WgpuDispatch>[];

  GraphicsDevice get _device => _host.device;

  @override
  void bindPipeline(ComputePipelineHandle pipeline) {
    debugCheckLive(pipeline, 'bindPipeline');
    final kernel = pipeline.backend as WgpuKernel;
    _kernel = kernel;
    _bound = List<WgpuBound>.filled(
      kernel.kernel.bindings.length,
      const WgpuBound(null),
    );
  }

  KernelBinding? _binding(String name, KernelBindingKind kind) {
    final binding = _kernel?.kernel.binding(name);
    return binding != null && binding.kind == kind ? binding : null;
  }

  @override
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    debugCheckLive(buffer, 'bindStorageBuffer');
    final size = checkStorageBinding(
      buffer,
      _device.limits,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
    final binding = _binding(name, KernelBindingKind.buffer);
    if (binding == null) return false;
    _bound[binding.index] = WgpuBound(
      buffer.backend,
      offset: offsetInBytes,
      size: sizeInBytes == null ? 0 : size,
    );
    return true;
  }

  @override
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  }) {
    debugCheckLive(texture, 'bindTexture');
    // A kernel loads texels and samples nothing, but a sampler naming state
    // this device has no feature for is refused by it, as on every backend.
    sampler?.checkFeatures(_device.features, backend: _device.backendName);
    final binding = _binding(slot, KernelBindingKind.texture);
    if (binding == null) return false;
    _bound[binding.index] = WgpuBound(texture.backend);
    return true;
  }

  @override
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) {
    debugCheckLive(texture, 'bindStorageTexture');
    if (!texture.usage.contains(TextureUsage.storage)) {
      throw ArgumentError.value(
        texture.usage,
        'texture',
        'a storage texture is made with TextureUsage.storage',
      );
    }
    final binding = _binding(name, KernelBindingKind.image);
    if (binding == null) return false;
    if (texture.format != binding.textureFormat) {
      throw ArgumentError.value(
        texture.format,
        'texture',
        'the kernel "${_kernel!.kernel.name}" writes "$name" as '
            '${binding.element}',
      );
    }
    _bound[binding.index] = WgpuBound(texture.backend, level: mipLevel);
    return true;
  }

  /// Uniform blocks this pass wrote, released once it is submitted.
  final List<StorageBuffer> _blocks = <StorageBuffer>[];

  /// A kernel's uniform block (kernel language 3), packed by its own layout
  /// into a buffer of its own for this dispatch; false for a name the
  /// kernel declares no block under.
  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) {
    final binding = _binding(blockName, KernelBindingKind.uniform);
    final block = binding?.block;
    if (binding == null || block == null) return false;
    final buffer = _host.uniformBlock(block.pack(members), block.sizeInBytes);
    _blocks.add(buffer);
    _bound[binding.index] = WgpuBound(buffer.backend, size: block.sizeInBytes);
    return true;
  }

  @override
  void dispatch(int x, [int y = 1, int z = 1]) {
    if (_kernel == null) {
      throw StateError('dispatch before any compute pipeline was bound');
    }
    checkDispatch(_device.limits, x, y, z);
    final kernel = _ready();
    _dispatches.add(WgpuDispatch(kernel, List<WgpuBound>.of(_bound), x, y, z));
  }

  /// A dispatch over the grid [arguments] holds, read when the pass runs —
  /// since 1.0.0-rc.4, where the device lists
  /// `DeviceFeature.indirectDispatch`.
  @override
  void dispatchIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) {
    _device.features.require(
      DeviceFeature.indirectDispatch,
      backend: _device.backendName,
    );
    debugCheckLive(arguments, 'dispatchIndirect');
    if (!arguments.usage.contains(BufferUsage.indirect)) {
      throw ArgumentError.value(
        arguments.usage,
        'arguments',
        'an indirect buffer is made with BufferUsage.indirect',
      );
    }
    if (offsetInBytes % 4 != 0 ||
        offsetInBytes < 0 ||
        offsetInBytes + 12 > arguments.lengthInBytes) {
      throw RangeError(
        'twelve bytes from $offsetInBytes, a multiple of 4, do not lie inside '
        'a ${arguments.lengthInBytes}-byte buffer',
      );
    }
    final kernel = _ready();
    _dispatches.add(
      WgpuDispatch(
        kernel,
        List<WgpuBound>.of(_bound),
        0,
        0,
        0,
        indirect: arguments.backend,
        indirectOffset: offsetInBytes,
      ),
    );
  }

  /// The bound kernel, every one of its bindings filled; a [StateError]
  /// otherwise.
  WgpuKernel _ready() {
    final kernel = _kernel;
    if (kernel == null) {
      throw StateError('dispatch before any compute pipeline was bound');
    }
    for (final b in kernel.kernel.bindings) {
      if (_bound[b.index].target == null) {
        throw StateError(
          'dispatch of "${kernel.kernel.name}" with its ${b.kind.name} '
          '"${b.name}" unbound',
        );
      }
    }
    return kernel;
  }

  @override
  void submit() {
    final dispatches = List<WgpuDispatch>.of(_dispatches);
    _dispatches.clear();
    try {
      if (dispatches.isNotEmpty || _timestampWrites != null) {
        _host.submitDispatches(dispatches, _timestampWrites);
      }
    } finally {
      // The queue holds what it was handed; the blocks' buffers go back.
      for (final block in _blocks) {
        _device.releaseStorageBuffer(block);
      }
      _blocks.clear();
    }
  }
}
