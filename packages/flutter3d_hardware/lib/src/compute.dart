/// Compute: storage buffers, compute pipelines and the encoder that dispatches
/// them — `H6`.
///
/// **In the contract whole, before every backend runs it.** Every interface
/// here is implemented by each backend package, which is pinned to this one by
/// a caret range, so what grows arrives with a default body. WebGPU, the wgpu
/// sidecar and the software rasteriser run it; WebGL2 leaves
/// `DeviceFeature.compute` out of its features and refuses the creators with
/// `UnsupportedCapabilityException`. Impeller runs it since 1.0.0-rc.4 on a
/// Flutter whose flutter_gpu has the compute pass (flutter/flutter#193805,
/// Flutter beta from 3.51), behind its `impellerCompute` user define, as a
/// mapping onto that pass with no change here; on Flutter stable it refuses
/// as WebGL2 does.
///
/// **What a pass promises.** Storage writes of one dispatch are visible to the
/// next in the same pass, and passes are ordered by submission. A pass runs
/// when it is submitted, so a `writeBuffer` made while it is open lands before
/// its dispatches, as a GPU queue orders them; every encoder checks a storage
/// range and a dispatch size at the call (`checkStorageBinding`,
/// `checkDispatch` in `backend.dart`).
library;

import 'dart:typed_data';

import 'capabilities.dart';
import 'encoder_defaults.dart';
import 'geometry_buffer.dart';
import 'graphics_device.dart';
import 'resources.dart';
import 'sampler.dart';
import 'shader.dart';
import 'texture.dart';

/// A buffer a compute stage reads and writes.
///
/// [backend] is the backend's own object, exactly as a `TextureHandle`
/// carries its texture: nothing above the backend looks inside it.
final class StorageBuffer {
  StorageBuffer._(
    this._release, {
    required this.backend,
    required this.lengthInBytes,
    required this.usage,
    this.asIndices,
    this.asVertices,
  }) : hostReadable = usage.contains(BufferUsage.hostReadable);

  final void Function(StorageBuffer)? _release;

  /// Gives this back to the device that made it, once: what `dispose` means
  /// on every handle. **A second call is a mistake**: an assertion in a debug
  /// build, nothing in a release one. A handle a backend made without naming
  /// its device (a test's fake, a view) has nothing to give back, and is not
  /// checked.
  void dispose() {
    assert(
      !_disposed || _release == null,
      '$this was disposed twice. A handle has one owner, and only the owner '
      'disposes it.',
    );
    if (_disposed) return;
    _disposed = true;
    _release?.call(this);
  }

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;
  bool _disposed = false;

  /// The same memory as a vertex buffer a draw can bind, when it was made
  /// with [BufferUsage.vertex] through `GraphicsDevice.createBuffer` — a
  /// compute pass writes particles and a draw reads them, nothing crossing
  /// back to the CPU. Null otherwise. Released with this buffer.
  final GeometryBuffer? asVertices;

  /// What it was made for: whatever `createBuffer` was asked for.
  final BufferUsage usage;

  /// The backend's own buffer object. See `TextureHandle.backend`.
  final Object backend;

  /// The size it was created with, in bytes.
  final int lengthInBytes;

  /// Whether `GraphicsDevice.readBuffer` may read it back. Asked at creation
  /// because a GPU buffer that can be mapped for reading is a different
  /// allocation from one that cannot, on every API that has either.
  ///
  /// Read from [usage], the one source of truth: whether it has
  /// [BufferUsage.hostReadable]. Set from it and nothing else, so it cannot
  /// disagree with [usage].
  final bool hostReadable;

  /// The same memory as an index buffer a draw can bind, when it was asked
  /// for with `bindableAsIndices` — `H11`: a compute pass writes a draw's
  /// order and the draw reads it, and nothing crosses back to the CPU. Null
  /// otherwise. Released with this buffer, never through `releaseGeometry`.
  ///
  /// Asked at creation for [hostReadable]'s reason: WebGPU names `INDEX` in
  /// a buffer's usage when it is made, as `uploadGeometry` already found.
  final GeometryBuffer? asIndices;
}

/// A compiled compute stage, ready to dispatch.
final class ComputePipelineHandle {
  ComputePipelineHandle._(
    this._release, {
    required this.backend,
    required this.shader,
  });

  final void Function(ComputePipelineHandle)? _release;

  /// Gives this back to the device that made it, once: what `dispose` means
  /// on every handle. **A second call is a mistake**: an assertion in a debug
  /// build, nothing in a release one. A handle a backend made without naming
  /// its device (a test's fake, a view) has nothing to give back, and is not
  /// checked.
  void dispose() {
    assert(
      !_disposed || _release == null,
      '$this was disposed twice. A handle has one owner, and only the owner '
      'disposes it.',
    );
    if (_disposed) return;
    _disposed = true;
    _release?.call(this);
  }

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;
  bool _disposed = false;

  /// The backend's own pipeline object. See `TextureHandle.backend`.
  final Object backend;

  /// The stage it was built from.
  final ShaderHandle shader;
}

/// Records one compute pass: bindings, then dispatches, then [submit].
///
/// The same shape as a render pass's encoder, and the same rules: a binding
/// the stage does not declare answers false rather than throwing, and
/// [bindPipeline] forgets every binding made before it.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
abstract base class ComputeEncoder {
  /// Makes [pipeline] the one the next [dispatch] runs, and forgets every
  /// binding.
  void bindPipeline(ComputePipelineHandle pipeline);

  /// Binds [buffer] to the storage binding [name] of [shader]. False when
  /// the stage declares no such binding.
  ///
  /// [offsetInBytes] and [sizeInBytes] bind a range of it — a multiple of
  /// `DeviceLimits.minStorageBufferOffsetAlignment` from the start, to the end
  /// by default. Since 0.9; every backend that binds storage at all honours
  /// the range, and refuses one that does not lie inside the buffer with a
  /// [RangeError].
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  });

  /// Binds [texture] to the sampled-texture binding [slot] of [shader], with
  /// [sampler] (null meaning `SamplerDescriptor.linearRepeat`, as for a render
  /// pass). False when the stage declares no such binding.
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  });

  /// Binds level [mipLevel] of [texture] as the storage texture [name] of
  /// [shader]. False when the stage declares no such binding.
  ///
  /// `DeviceFeature.storageTextures`, and `readWriteStorageTextures` for
  /// [StorageTextureAccess.readWrite]; the texture's format must answer
  /// `storage` (or `storageReadWrite`) in `textureFormatSupport`, and it must
  /// have been made with [TextureUsage.storage]. A backend without the
  /// feature throws `UnsupportedCapabilityException`.
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) => refuseByDefault(this, DeviceFeature.storageTextures);

  /// Fills the uniform block [blockName] of [shader] from [bytes], laid out the
  /// way the compiled stage lays the block out (std140 for the engine's
  /// bundles). For integer and packed members a float map cannot carry.
  /// False when the stage declares no such block. `DeviceFeature.uniformBytes`.
  bool bindUniformBytes(
    ShaderHandle shader,
    String blockName,
    ByteData bytes,
  ) => refuseByDefault(this, DeviceFeature.uniformBytes);

  /// Runs the bound pipeline over the grid [arguments] holds at
  /// [offsetInBytes] — see `dispatchIndirectArguments` for the twelve bytes.
  /// The buffer must have been made with [BufferUsage.indirect].
  /// `DeviceFeature.indirectDispatch`.
  void dispatchIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) =>
      refuseByDefault(this, DeviceFeature.indirectDispatch);

  /// Starts counting into query [queryIndex] of [querySet], a
  /// [QueryType.pipelineStatistics] set —
  /// `DeviceFeature.pipelineStatisticsQuery`. Only
  /// [PipelineStatistic.computeShaderInvocations] counts in a compute pass.
  void beginPipelineStatisticsQuery(QuerySet querySet, int queryIndex) =>
      refuseByDefault(this, DeviceFeature.pipelineStatisticsQuery);

  /// Stops the query [beginPipelineStatisticsQuery] opened.
  void endPipelineStatisticsQuery() =>
      refuseByDefault(this, DeviceFeature.pipelineStatisticsQuery);

  /// Binds the uniform block [blockName] of [shader], by member name, exactly as
  /// `PassEncoder.bindUniformBlock` does. False when the stage declares no
  /// such block.
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  );

  /// Runs the bound pipeline over a grid of `x × y × z` workgroups.
  void dispatch(int x, [int y = 1, int z = 1]);

  /// Hands the pass to the queue. Nothing recorded after this reaches it.
  void submit();

  // ------------------------------------------------------------------------
  // 1.0: debug groups. Bodies that do nothing, so an encoder written before
  // them keeps compiling, and a backend whose API has no markers is right to
  // leave them alone.
  // ------------------------------------------------------------------------

  /// Opens a named group around the commands recorded until the matching
  /// [popDebugGroup], for a GPU debugger or a frame capture to show as one
  /// node. Groups nest. Does nothing on a backend without markers.
  void pushDebugGroup(String label) {}

  /// Closes the group the last [pushDebugGroup] opened.
  void popDebugGroup() {}

  /// Marks one point in the command stream with [label].
  void insertDebugMarker(String label) {}
}

/// A [StorageBuffer] over a backend's own [backend] buffer — for a backend,
/// from `package:flutter3d_hardware/backend.dart`. [owner]'s
/// `releaseStorageBuffer` is what the handle's `dispose` calls.
///
/// **Say what it is for with [usage].** [hostReadable] is the pre-1.0 way to
/// say one bit of it, kept for 1.x and still read when [usage] is absent
/// (no backend here passes it): the buffer is then [BufferUsage.standardStorage], with
/// [BufferUsage.hostReadable] when it is true. When both are given they must
/// agree, or this throws an [ArgumentError] rather than make a handle whose
/// usage says something else.
StorageBuffer wrapStorageBuffer({
  required Object backend,
  required int lengthInBytes,
  bool? hostReadable,
  GeometryBuffer? asIndices,
  GeometryBuffer? asVertices,
  BufferUsage? usage,
  GraphicsDevice? owner,
}) {
  if (hostReadable != null &&
      usage != null &&
      hostReadable != usage.contains(BufferUsage.hostReadable)) {
    throw ArgumentError(
      'wrapStorageBuffer was told hostReadable: $hostReadable and $usage, '
          'which disagree. Say it with usage alone.',
      'hostReadable',
    );
  }
  return StorageBuffer._(
    owner?.releaseStorageBuffer,
    backend: backend,
    lengthInBytes: lengthInBytes,
    usage:
        usage ??
        (hostReadable ?? false
            ? BufferUsage.standardStorage | BufferUsage.hostReadable
            : BufferUsage.standardStorage),
    asIndices: asIndices,
    asVertices: asVertices,
  );
}

/// A [ComputePipelineHandle] over a backend's own [backend] pipeline, for a
/// backend; see [wrapStorageBuffer].
ComputePipelineHandle wrapComputePipeline({
  required Object backend,
  required ShaderHandle shader,
  GraphicsDevice? owner,
}) => ComputePipelineHandle._(
  owner?.releaseComputePipeline,
  backend: backend,
  shader: shader,
);
