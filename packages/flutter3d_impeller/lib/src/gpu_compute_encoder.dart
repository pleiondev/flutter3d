/// [ComputeEncoder] over flutter_gpu's `ComputePass` — 1.0.0-rc.4, on a
/// Flutter whose flutter_gpu has one (flutter/flutter#193805) and a build
/// with the `impellerCompute` user define.
///
/// **Named at run time, never imported.** The pass, the pipeline and the
/// storage slot are types the floor's flutter_gpu does not have, so this
/// file reaches them through `dynamic`: it compiles on Flutter 3.50, where
/// nothing constructs it (`GpuRenderBackend` lists compute only where
/// `FlutterGpuReach` found the pass and the bundle carries the stages), and
/// runs on the Flutter that has them. The HAL is unchanged: each member
/// below is one call of flutter_gpu's.
///
/// **One command buffer, one pass**, as `GpuCommandEncoder` is for drawing:
/// [submit] hands it to the queue, and the frame counts it as it counts a
/// render pass, so `onFrameComplete` waits for it too. flutter_gpu orders the
/// passes and copies of a queue and synchronises a dispatch with what came
/// before it, so a draw submitted after this pass reads what it wrote.
// The whole file talks to flutter_gpu members the floor's SDK does not
// declare; see the library comment.
// ignore_for_file: avoid_dynamic_calls
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter3d_hardware/backend.dart'
    show checkDispatch, checkStorageBinding, debugCheckLive;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_buffer.dart';
import 'gpu_device.dart';
import 'gpu_formats.dart';
import 'gpu_frame.dart';
import 'gpu_texture.dart';

/// flutter_gpu's compute pipeline over [shader]'s `gpu.Shader`, made by the
/// running context: `GpuContext.createComputePipeline`.
Object createGpuComputePipeline(ShaderHandle shader) {
  final dynamic context = gpu.gpuContext;
  try {
    return context.createComputePipeline(shader.backend as gpu.Shader)
        as Object;
  } on Exception catch (error) {
    // flutter_gpu throws a bare Exception with the driver's words for a
    // stage that is not a compute stage or a workgroup past the device's.
    throw ArgumentError(
      'createComputePipeline: flutter_gpu would not build "${shader.name}": '
      '$error',
    );
  }
}

/// One flutter_gpu command buffer with its open `ComputePass`.
final class GpuComputeEncoder extends ComputeEncoder {
  /// A pass on a fresh command buffer, counted in [frame] until it is
  /// submitted.
  GpuComputeEncoder(this._backend, this._frame)
    : _buffer = gpu.gpuContext.createCommandBuffer() {
    _pass = (_buffer as dynamic).createComputePass();
    _frame.encoding++;
  }

  final GpuRenderBackend _backend;
  final GpuFrame _frame;
  final gpu.CommandBuffer _buffer;

  /// flutter_gpu's `ComputePass`.
  late final dynamic _pass;

  DeviceFeatures get _features => _backend.features;

  @override
  void bindPipeline(ComputePipelineHandle pipeline) {
    debugCheckLive(pipeline, 'bindPipeline');
    _pass.bindPipeline(pipeline.backend);
    // The contract forgets every binding; flutter_gpu keeps them across a
    // pipeline switch unless told.
    _pass.clearBindings();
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
    final backend = buffer.backend;
    if (backend is! GpuBuffer) {
      throw ArgumentError('bindStorageBuffer: this buffer was not made here');
    }
    final size = checkStorageBinding(
      buffer,
      _backend.limits,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
    final Object slot;
    try {
      slot = (shader.backend as dynamic).getStorageBufferSlot(name) as Object;
    } on ArgumentError {
      // flutter_gpu's word for a stage that declares no such buffer.
      return false;
    }
    _pass.bindStorageBuffer(
      slot,
      gpu.BufferView(
        backend.device,
        offsetInBytes: offsetInBytes,
        lengthInBytes: size,
      ),
    );
    // Bound to a stage that may write it: the host's copy no longer says
    // what it holds, and `readBuffer` reads it off the GPU.
    backend.writtenOnDevice = true;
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
    sampler?.checkFeatures(_features, backend: impellerBackendName);
    try {
      _pass.bindTexture(
        (shader.backend as gpu.Shader).getUniformSlot(slot),
        texture.gpuTexture,
        sampler: (sampler ?? SamplerDescriptor.linearRepeat).toGpu(),
      );
      return true;
    } on Exception catch (error) {
      // As on a render pass: flutter_gpu throws where the stage has no such
      // texture, and the contract answers false.
      if ('$error'.contains('Failed to bind texture')) return false;
      rethrow;
    }
  }

  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) {
    final layout = _backend.uniformLayout(
      shader.backend as gpu.Shader,
      blockName,
    );
    if (layout == null) return false;
    final size = layout.sizeInBytes;
    final data = _backend.uniformScratchFor(layout);
    members.forEach((name, values) {
      final offset = layout.offsetOf(name);
      if (offset == null) {
        throw StateError(
          'uniform block "$blockName" has no member "$name". The kernel '
          'and the caller disagree about this block.',
        );
      }
      if (offset + values.length * 4 > size) {
        throw StateError(
          'uniform block "$blockName" member "$name" wants '
          '${values.length} floats at byte $offset, past the block\'s $size '
          'bytes',
        );
      }
      data.setRange(offset ~/ 4, offset ~/ 4 + values.length, values);
    });
    _pass.bindUniform(
      layout.slot,
      _backend.emplace(ByteData.sublistView(data)),
    );
    return true;
  }

  @override
  bool bindUniformBytes(ShaderHandle shader, String blockName, ByteData bytes) {
    _features.require(DeviceFeature.uniformBytes, backend: impellerBackendName);
    final slot = (shader.backend as gpu.Shader).getUniformSlot(blockName);
    final size = slot.sizeInBytes;
    if (size == null || size == 0) return false;
    if (bytes.lengthInBytes > size) {
      throw StateError(
        'uniform block "$blockName" is $size bytes and was handed '
        '${bytes.lengthInBytes}',
      );
    }
    final block = Uint8List(size)
      ..setRange(
        0,
        bytes.lengthInBytes,
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    _pass.bindUniform(slot, _backend.emplace(ByteData.sublistView(block)));
    return true;
  }

  @override
  void dispatch(int x, [int y = 1, int z = 1]) {
    checkDispatch(_backend.limits, x, y, z);
    _pass.dispatch(x, y, z);
  }

  @override
  void submit() {
    _frame
      ..encoding -= 1
      ..outstanding += 1;
    _buffer.submit(
      completionCallback: (bool ok) {
        if (!ok) {
          _backend.noteRejectedSubmission();
          assert(() {
            debugPrint(
              'flutter3d: the GPU refused a compute command buffer; what its '
              'dispatches wrote is missing. See '
              'GpuRenderBackend.rejectedSubmissions.',
            );
            return true;
          }());
        }
        _frame
          ..outstanding -= 1
          ..settleIfDone();
      },
    );
  }
}

/// The first [length] bytes of [buffer] as the GPU holds them: copied into an
/// RGBA8 texture a texel per four bytes (`CommandBuffer.copyBufferToTexture`)
/// and read back through `asImage`, flutter_gpu having no read of a
/// `DeviceBuffer`. Bit for bit: an eight-bit texel is copied, not converted,
/// both ways.
// TODO(impeller): read the buffer itself once flutter_gpu has a DeviceBuffer
// read or map.
Future<ByteData> readGpuBuffer(
  GpuBuffer buffer,
  int length, {
  required void Function() onRejectedSubmission,
}) async {
  final texels = (length + 3) ~/ 4;
  if (texels == 0) return ByteData(0);
  // 4096 texels a row is under every limit this backend reports.
  const rowTexels = 4096;
  final width = texels < rowTexels ? texels : rowTexels;
  final rows = texels ~/ width;
  final rest = texels - rows * width;
  final texture = gpu.gpuContext.createTexture(
    gpu.StorageMode.devicePrivate,
    width,
    rows + (rest > 0 ? 1 : 0),
    format: gpu.PixelFormat.r8g8b8a8UNormInt,
    enableRenderTargetUsage: false,
  );
  final commands = gpu.gpuContext.createCommandBuffer()
    ..copyBufferToTexture(
      gpu.BufferView(
        buffer.device,
        offsetInBytes: 0,
        lengthInBytes: rows * width * 4,
      ),
      gpu.TextureRegion(texture, width: width, height: rows),
    );
  if (rest > 0) {
    commands.copyBufferToTexture(
      gpu.BufferView(
        buffer.device,
        offsetInBytes: rows * width * 4,
        lengthInBytes: rest * 4,
      ),
      gpu.TextureRegion(texture, y: rows, width: rest, height: 1),
    );
  }
  commands.submit(
    completionCallback: (bool ok) {
      if (!ok) onRejectedSubmission();
    },
  );
  final image = texture.asImage();
  try {
    final bytes = await image.toByteData();
    if (bytes == null) {
      throw StateError('readBuffer: flutter_gpu read no bytes off the GPU');
    }
    return ByteData.sublistView(
      Uint8List.fromList(bytes.buffer.asUint8List(bytes.offsetInBytes, length)),
    );
  } finally {
    image.dispose();
  }
}
