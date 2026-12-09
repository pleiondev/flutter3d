// Not a fixed step: `portableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The wgpu device that draws: a [GraphicsDevice] over wgpu-native, on
/// Direct3D 12, Vulkan or Metal — since 1.0.0-rc.3.
///
/// **The browser's WebGPU, natively.** wgpu-native implements webgpu.h, the
/// C face of the API `flutter3d_webgpu` drives through JavaScript, so this
/// device keeps that backend's shape: rasteriser state is accumulated and a
/// pipeline looked up at the draw, a uniform block lands in a frame arena
/// and rides on its bind group as a dynamic offset, a `sampler2D` is two
/// bindings, and the stages are the same WGSL with the same reflection
/// (`WebGpuSectionStages`, one model for both). What differs is
/// underneath: the calls cross `dart:ffi` into `csrc/f3d_wgpu_draw.c`, and
/// the frame is shown by copy (`readback`) rather than by a canvas. A pair
/// of stages with more blocks than the device allows dynamic offsets for
/// binds the first few at a fixed offset instead (`wgpuStaticBindings`), as
/// the browser's device does.
///
/// **Where it is for.** A desktop with no Impeller — Linux, where Flutter
/// GPU is off — draws through it on Vulkan instead of the software
/// rasteriser; a Windows build gets Direct3D 12.
///
/// **It computes, too.** A bundle's kernels load beside its stages and run
/// in compute passes (`WgpuComputeEncoder`, shared with the sidecar), over
/// storage buffers and storage textures, so a frame drawn here places its
/// compute steps on the device that draws it and nothing crosses to a
/// sidecar. A pass of either kind writes its start and end times where the
/// adapter has timestamp queries, and a batch of indexed draws reads its
/// arguments, and its count, from buffers (multi-draw-indirect).
///
/// **Four samples, and the rest of what wgpu has.** A render target of four
/// samples resolves through its pass or `resolveTexture`, as on the
/// browser's WebGPU, and an indexed draw reads its counts from a buffer.
/// Since 1.0.0-rc.4 a render stage reads and writes storage buffers and
/// storage textures its section names (`WebGpuStage.storage`), a pass
/// counts occlusion and replays render bundles, a dispatch reads its grid
/// from a buffer, and a buffer is mapped or read back at once. What wgpu
/// itself lacks is refused by name: separate stencil masks per face, a
/// viewport past the target, pipeline statistics on Metal, zero-copy
/// sharing.
///
/// **Multiview where the build can say the views.** Linked against
/// wgpu-native built with the `multiview` user define
/// (`tool/hook/wgpu_native_multiview.dart`), on an adapter that draws two
/// views at once, the device lists `DeviceFeature.multiview`: a pass with a
/// view mask draws views 0 to n-1 into the first n layers of its
/// attachments, and with view transforms each vertex stage is compiled
/// wrapped (`withWgslViewTransforms`) so one draw lands in every view.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor, UnsupportedCapabilityException;
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/backend.dart'
    show stageBindings, uniformBlocks;
import 'package:flutter3d_shaders/kernel.dart'
    show ComputeKernel, engineKernels, kernelsOf;
import 'package:flutter3d_shaders/translate.dart';

import 'wgpu_adapter.dart';
import 'wgpu_adapter_extension.dart';
import 'wgpu_bindings.dart' as w;
import 'wgpu_compositor_target.dart';
import 'wgpu_draw_bindings.dart' as d;
import 'wgpu_formats.dart';
import 'wgpu_kernels.dart';
import 'wgpu_open.dart';
import 'wgpu_static_bindings.dart';
import 'wgpu_surface.dart';
import 'wgsl_material_blocks.dart';
import 'wgsl_multiview.dart';

part 'wgpu_draw_pass.dart';

/// How a refusal from the drawing device names it.
const String wgpuDrawingBackendName = 'wgpu';

/// A texture: wgpu's image, what it was made as, and its views.
final class _Image {
  _Image(this.pointer, this.descriptor, this.wgpuFormat);

  Pointer<d.F3dWgpuImage> pointer;
  final TextureDescriptor descriptor;
  final int wgpuFormat;

  /// The whole texture as a binding samples it, made on first need.
  Pointer<Void> sampled = nullptr;

  /// One level of one layer as an attachment, by `level << 16 | layer`.
  final Map<int, Pointer<Void>> attachments = <int, Pointer<Void>>{};

  /// One level of the first layers as the attachment of a multiview pass,
  /// by `level << 16 | layers`.
  final Map<int, Pointer<Void>> layered = <int, Pointer<Void>>{};

  /// One level of the first layer as a kernel binds it — a 2D view — by
  /// level.
  final Map<int, Pointer<Void>> kernelViews = <int, Pointer<Void>>{};

  bool get isDepth => descriptor.format.isDepthOrStencil;

  bool get hasStencil =>
      descriptor.format == TextureFormat.s8UInt ||
      descriptor.format == TextureFormat.d24UnormS8Uint ||
      descriptor.format == TextureFormat.d32FloatS8UInt;

  bool get hasDepth => isDepth && descriptor.format != TextureFormat.s8UInt;
}

/// A buffer: wgpu's, and the bytes it was asked for.
final class _Buffer {
  _Buffer(this.pointer, this.length);

  Pointer<w.F3dWgpuBuffer> pointer;
  final int length;
}

/// One stage of a library: its reflection, and its module once compiled.
final class _Stage {
  _Stage(this.name, this.source, {required this.isVertex})
    : stage = packWgslMaterialBlocks(source);

  final String name;

  /// The stage as the section has it.
  final WebGpuStage source;

  /// What is compiled and bound: [source] with a material's own blocks in
  /// one binding (`packWgslMaterialBlocks`).
  final WebGpuStage stage;
  final bool isVertex;
  Pointer<Void> module = nullptr;

  /// Why the module would not compile, once it was tried and failed.
  String? refusal;

  /// The vertex stage placing each of a multiview pass's views through its
  /// matrix (`withWgslViewTransforms`), by the number of views; and why one
  /// would not compile.
  final Map<int, Pointer<Void>> viewModules = <int, Pointer<Void>>{};
  final Map<int, String> viewRefusals = <int, String>{};

  WebGpuBlock? blockNamed(String name) {
    for (final block in stage.blocks) {
      if (block.name == name) return block;
    }
    return null;
  }

  WebGpuSampler? samplerNamed(String name) {
    for (final sampler in stage.samplers) {
      if (sampler.name == name) return sampler;
    }
    return null;
  }

  WebGpuStorage? storageNamed(String name) {
    for (final entry in stage.storage) {
      if (entry.name == name) return entry;
    }
    return null;
  }
}

/// One binding of a group, in binding order, and which stages see it.
final class _Bound {
  const _Bound.block(this.block, this.visibility, {required this.bindable})
    : sampler = null,
      storage = null;

  const _Bound.sampler(this.sampler, this.visibility, {required this.bindable})
    : block = null,
      storage = null;

  /// A storage buffer or texture of a render stage — since 1.0.0-rc.4.
  const _Bound.storage(this.storage, this.visibility)
    : block = null,
      sampler = null,
      bindable = true;

  final WebGpuBlock? block;
  final WebGpuSampler? sampler;
  final WebGpuStorage? storage;
  final int visibility;
  final bool bindable;
}

/// One vertex buffer slot of a pipeline.
final class _VertexBuffer {
  const _VertexBuffer(this.stride, this.stepMode, this.attributes);

  final int stride;
  final VertexStepMode stepMode;

  /// Each attribute as (format, offset, location).
  final List<(VertexFormat, int, int)> attributes;
}

/// What a [PipelineHandle] carries: two stages, the vertex layout, the
/// bindings by name and by group, and the native pipelines built for it, one
/// a draw state.
final class _Pipeline {
  _Pipeline({
    required this.name,
    required this.vertex,
    required this.fragment,
    required this.buffers,
    required this.blocks,
    required this.samplers,
    required this.groups,
    required this.fragmentOutputs,
  });

  final String name;
  final _Stage vertex;
  final _Stage fragment;
  final List<_VertexBuffer> buffers;
  final Map<String, WebGpuBlock> blocks;
  final Map<String, WebGpuSampler> samplers;

  /// Each group's bindings, blocks then samplers, each in binding order.
  final List<List<_Bound>> groups;

  /// The colour locations the fragment stage writes, or null for all.
  final Set<int>? fragmentOutputs;

  /// Built pipelines, by the draw state's signature.
  final Map<String, Pointer<d.F3dWgpuPipeline>> built =
      <String, Pointer<d.F3dWgpuPipeline>>{};
}

/// Opens the drawing device on [backend] (the platform's own, in order, when
/// null), compiling [stages] as its library — the engine's WGSL, which
/// `flutter3d_webgpu/engine_shaders.dart` holds — or throws
/// [DeviceUnavailableException] saying why. Its size is [request]'s.
WgpuDevice openWgpuDevice({
  required DeviceRequest request,
  WebGpuSectionStages stages = const WebGpuSectionStages(),
  WgpuBackend? backend,
  bool fallbackAdapter = false,
}) {
  final passedOver = <BackendPassedOver>[];
  final gpu = openWgpuNative(
    backend: backend,
    fallbackAdapter: fallbackAdapter,
    request: request,
    passedOver: passedOver,
  );
  return WgpuDevice._(gpu, stages, request.width, request.height, passedOver);
}

/// A query set of the device's: wgpu's, and what it counts.
final class _Queries {
  _Queries(this.pointer, this.type, this.count);

  Pointer<w.F3dWgpuQuerySet> pointer;
  final QueryType type;
  final int count;
}

/// A range of a buffer in host memory: what `WgpuDevice.mapBuffer` hands
/// back, and what its `unmap` writes back for a map for writing.
final class _WgpuMapped extends MappedBuffer {
  _WgpuMapped(this._bytes, this._writeBack);

  final ByteData _bytes;
  final void Function()? _writeBack;
  bool _unmapped = false;

  @override
  ByteData get bytes {
    if (_unmapped) throw StateError('this range was unmapped');
    return _bytes;
  }

  @override
  void unmap() {
    if (_unmapped) return;
    _unmapped = true;
    _writeBack?.call();
  }
}

/// The wgpu device that draws; see the library comment.
final class WgpuDevice extends GraphicsDevice
    with SynchronousBufferReadback
    implements WgpuKernelHost {
  WgpuDevice._(
    this._gpu,
    WebGpuSectionStages stages,
    this.width,
    this.height,
    List<BackendPassedOver> passedOver,
  ) : _passedOver = List<BackendPassedOver>.unmodifiable(passedOver) {
    _library = _WgpuLibrary(this, stages, engine: true);
  }

  Pointer<w.F3dWgpu> _gpu;

  /// The size the device was opened at: the size a frame is drawn at when
  /// a caller asks for no other.
  final int width;

  /// See [width].
  final int height;

  final List<BackendPassedOver> _passedOver;

  late final _WgpuLibrary _library;

  Pointer<w.F3dWgpu> get _live {
    if (_gpu == nullptr) {
      throw StateError('$wgpuDrawingBackendName was disposed');
    }
    return _gpu;
  }

  @override
  String get backendName => wgpuDrawingBackendName;

  @override
  BackendId get backendId => BackendId.wgpu;

  /// The adapter wgpu opened, as it names itself, with its backend.
  WgpuAdapterInfo get adapterInfo => wgpuAdapterInfoOf(_live);

  /// [texture]'s `id<MTLTexture>` as a [NativeHandle] on Metal; null
  /// elsewhere. Not an export: nothing imports it back yet.
  NativeHandle? _metalTextureOf(TextureHandle texture) {
    final image = texture.backend;
    if (image is! _Image) return null;
    final address = d.f3d_wgpu_image_native_metal(image.pointer);
    return address == nullptr
        ? null
        : NativeHandle(NativeHandleKind.metalTexture, address.address);
  }

  @override
  late final Iterable<DeviceExtension> extensions = <DeviceExtension>[
    WgpuAdapterExtension(
      () => adapterInfo,
      _metalTextureOf,
      draws: true,
      surfaceOf: createSurface,
      compositorTargetOf: createCompositorTarget,
    ),
    if (_passedOver.isNotEmpty) AdaptersPassedOver(_passedOver),
    DeviceCaches(_cacheLines),
  ];

  /// What this device keeps to reuse, for `Renderer.memoryReport`: the
  /// samplers it made per description, the bind groups it assembled, and the
  /// chunks of the three frame arenas the uniforms, vertices and indices are
  /// staged in.
  List<DeviceCacheLine> _cacheLines() => <DeviceCacheLine>[
    DeviceCacheLine(label: 'samplers', count: _samplers.length),
    DeviceCacheLine(label: 'bind groups', count: _bindGroups.length),
    for (final (label, arena) in <(String, _Arena)>[
      ('uniform arena', _uniforms),
      ('vertex arena', _vertices),
      ('index arena', _indices),
    ])
      DeviceCacheLine(
        label: label,
        count: arena._chunks.length,
        bytes: arena._chunks.fold<int>(
          0,
          (int sum, _Buffer b) => sum + b.length,
        ),
      ),
  ];

  bool _has(int feature) => d.f3d_wgpu_has_feature(_live, feature) != 0;

  // The protected refusal, for the passes in `wgpu_draw_pass.dart`.
  DeviceResourceException _refuseResource(String operation, String reason) =>
      refuseResource(operation, reason);

  // ------------------------------------------------------------ what it is

  @override
  late final DeviceFeatures features = DeviceFeatures(<DeviceFeature>[
    DeviceFeature.manualMipmaps,
    DeviceFeature.cubeTextures,
    DeviceFeature.renderToMipLevel,
    DeviceFeature.stencil,
    DeviceFeature.independentBlend,
    DeviceFeature.textureArrays,
    DeviceFeature.texture3D,
    DeviceFeature.renderToArrayLayer,
    DeviceFeature.textureWrites,
    DeviceFeature.textureCopy,
    DeviceFeature.nonIndexedDraw,
    DeviceFeature.depthBias,
    DeviceFeature.depthBiasClamp,
    DeviceFeature.colorWriteMask,
    DeviceFeature.minMaxBlend,
    DeviceFeature.samplerCompare,
    DeviceFeature.samplerLodClamp,
    DeviceFeature.blendConstant,
    DeviceFeature.primitiveStrips,
    DeviceFeature.pointPrimitives,
    DeviceFeature.indexUint32,
    DeviceFeature.fractionalViewport,
    DeviceFeature.exactIntegerClear,
    // WGSL's `@builtin(frag_depth)` is core on every wgpu backend.
    DeviceFeature.fragmentDepth,
    DeviceFeature.baseVertexBaseInstance,
    DeviceFeature.float32Renderable,
    DeviceFeature.uniformBytes,
    DeviceFeature.multiDraw,
    DeviceFeature.buffers,
    DeviceFeature.bufferCopy,
    DeviceFeature.bufferTextureCopy,
    DeviceFeature.uniformBuffers,
    DeviceFeature.offscreenMultisample,
    DeviceFeature.alphaToCoverage,
    DeviceFeature.indirectDraw,
    // Since 1.0.0-rc.3: kernels, the storage they write, and batches of
    // indirect draws — a count buffer read on the GPU where the adapter
    // has the native feature, before the pass where it does not.
    DeviceFeature.compute,
    DeviceFeature.storageTextures,
    DeviceFeature.multiDrawIndirect,
    // Since 1.0.0-rc.4, the rest of what wgpu itself has: the dispatch and
    // the shapes WebGPU makes core, occlusion queries, bundles, storage in
    // the render stages, and reading a buffer back by map or at once
    // (`wgpuDevicePoll` waits, where the browser may not).
    DeviceFeature.indirectDispatch,
    DeviceFeature.cubeArrayTextures,
    DeviceFeature.texture1D,
    DeviceFeature.occlusionQuery,
    DeviceFeature.renderBundles,
    DeviceFeature.renderStageStorage,
    DeviceFeature.mappedBuffers,
    DeviceFeature.synchronousReadback,
    if (_has(WgpuFeature.indirectFirstInstance))
      DeviceFeature.indirectFirstInstance,
    if (_has(_addressModeClampToBorder)) DeviceFeature.samplerBorderColor,
    if (_has(WgpuFeature.timestampQuery)) DeviceFeature.timestampQuery,
    if (_has(WgpuFeature.float32Filterable)) DeviceFeature.float32Filterable,
    if (_has(WgpuFeature.float32Blendable)) DeviceFeature.float32Blendable,
    if (_has(WgpuFeature.rg11b10UfloatRenderable))
      DeviceFeature.rg11b10Renderable,
    if (_has(WgpuFeature.textureCompressionBC))
      DeviceFeature.textureCompressionBC,
    if (_has(WgpuFeature.textureCompressionETC2))
      DeviceFeature.textureCompressionETC2,
    if (_has(WgpuFeature.textureCompressionASTC))
      DeviceFeature.textureCompressionASTC,
    if (_has(WgpuFeature.depthClipControl)) DeviceFeature.depthClamp,
    // A float depth is what lets `RenderSettings.reversedDepth` keep its
    // precision to the horizon, so it is reported exactly where
    // [defaultDepthStencilFormat] is one, as on WebGPU and Impeller.
    if (_has(WgpuFeature.depth32FloatStencil8)) DeviceFeature.reversedDepth,
    // Only where the library was built over the wgpu-native that can be
    // told the views (the hook's `multiview` user define) and the adapter
    // draws two at least: Vulkan, Metal or Direct3D 12 that can.
    if (_multiviewViews > 1) DeviceFeature.multiview,
    // A multisampled multiview pass draws into multisampled array textures,
    // which wgpu allows only with `MULTISAMPLE_ARRAY` granted; the device
    // asks for it alongside multiview. Without it the renderer draws the
    // views one sample a pixel, and their edges are not those of the views
    // drawn apart.
    if (_multiviewViews > 1 && _has(_multisampleArray))
      DeviceFeature.multiviewMultisample,
  ]);

  /// `WGPUNativeFeature_MultisampleArray`.
  static const int _multisampleArray = 0x0003003A;

  /// `WGPUNativeFeature_AddressModeClampToBorder`.
  static const int _addressModeClampToBorder = 0x00030012;

  /// How many views one pass may draw, at most the 32 a view mask names:
  /// nought without multiview.
  late final int _multiviewViews = math.min(
    d.f3d_wgpu_multiview_views(_live),
    32,
  );

  @override
  late final DeviceLimits limits = () {
    final out = calloc<Uint64>(32);
    try {
      final n = d.f3d_wgpu_limits(_live, out, 32);
      int at(int i, int fallback) => i < n ? out[i] : fallback;
      return DeviceLimits(
        maxTextureDimension1D: at(0, 8192),
        maxTextureDimension2D: at(1, 8192),
        maxTextureDimension3D: at(2, 2048),
        maxTextureArrayLayers: at(3, 256),
        maxBindGroups: at(4, 4),
        maxSampledTexturesPerShaderStage: at(5, 16),
        maxSamplersPerShaderStage: at(6, 16),
        maxStorageBuffersPerShaderStage: at(7, 8),
        maxStorageTexturesPerShaderStage: at(8, 4),
        maxUniformBuffersPerShaderStage: at(9, 12),
        maxUniformBufferBindingSize: at(10, 65536),
        maxStorageBufferBindingSize: at(11, 134217728),
        maxBufferSize: at(12, 268435456),
        minUniformBufferOffsetAlignment: at(13, 256),
        minStorageBufferOffsetAlignment: at(14, 256),
        maxVertexBuffers: at(15, 8),
        maxVertexAttributes: at(16, 16),
        maxVertexBufferArrayStride: at(17, 2048),
        maxInterStageShaderVariables: at(18, 16),
        maxColorAttachments: math.min(at(19, 8), 8),
        maxColorAttachmentBytesPerSample: at(20, 32),
        // Four: the only count above one webgpu.h promises.
        maxSampleCount: 4,
        maxComputeWorkgroupStorageSize: at(21, 16384),
        maxComputeInvocationsPerWorkgroup: at(22, 256),
        maxComputeWorkgroupSizeX: at(23, 256),
        maxComputeWorkgroupSizeY: at(24, 256),
        maxComputeWorkgroupSizeZ: at(25, 64),
        maxComputeWorkgroupsPerDimension: at(26, 65535),
        maxMultiviewViews: _multiviewViews > 1 ? _multiviewViews : 0,
      );
    } finally {
      calloc.free(out);
    }
  }();

  /// How many uniform blocks one pipeline layout may bind with a dynamic
  /// offset (`maxDynamicUniformBuffersPerPipelineLayout`, the 28th word
  /// `f3d_wgpu_limits` writes): eight on Metal, webgpu.h's own floor. A
  /// pipeline over it binds the rest at a fixed offset
  /// ([wgpuStaticBindings]).
  late final int _maxDynamicUniforms = () {
    final out = calloc<Uint64>(32);
    try {
      final n = d.f3d_wgpu_limits(_live, out, 32);
      return n > 27 && out[27] > 0 ? out[27] : 8;
    } finally {
      calloc.free(out);
    }
  }();

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      wgpuTextureFormatSupport(format, has: _has);

  @override
  TextureFormat get defaultColorFormat => TextureFormat.r8g8b8a8UNormInt;

  @override
  TextureFormat get defaultDepthStencilFormat =>
      _has(WgpuFeature.depth32FloatStencil8)
      ? TextureFormat.d32FloatS8UInt
      : TextureFormat.d24UnormS8Uint;

  @override
  TextureFormat get hdrColorFormat => TextureFormat.r16g16b16a16Float;

  @override
  FramebufferOrigin get framebufferOrigin => FramebufferOrigin.topLeft;

  @override
  DepthRange get depthRange => DepthRange.zeroToOne;

  /// Four, the count the engine's goldens were drawn with.
  @override
  int get preferredSampleCount => 4;

  @override
  ShaderLibrary get shaders => _library;

  // ---------------------------------------------------------------- errors

  final StreamController<DeviceError> _errors =
      StreamController<DeviceError>.broadcast();

  /// What wgpu refused after the call: a pass or a copy that did not
  /// validate, and anything its uncaptured callback kept, each a
  /// [DeviceErrorKind.validation] with wgpu's words.
  @override
  Stream<DeviceError> get errors => _errors.stream;

  String _takeError() {
    final out = calloc<Uint8>(1024);
    try {
      final n = w.f3d_wgpu_take_error(_live, out, 1024);
      return utf8.decode(
        out.asTypedList(n < 1023 ? n : 1023),
        allowMalformed: true,
      );
    } finally {
      calloc.free(out);
    }
  }

  void _report(String operation, [String? message]) {
    final words = message ?? _takeError();
    if (words.isEmpty) return;
    final error = DeviceError(
      kind: DeviceErrorKind.validation,
      operation: operation,
      message: words,
      exception: refuseResource(operation, words),
    );
    if (!_errors.isClosed) _errors.add(error);
  }

  void _hearError() {
    if (_gpu == nullptr) return;
    _report('a call outside the device\'s scopes');
  }

  @override
  void beginFrame() {
    _hearLoss();
    _hearError();
    _uniforms.reset();
    _vertices.reset();
    _indices.reset();
  }

  @override
  void endFrame() {
    _hearLoss();
    _hearError();
  }

  @override
  void onFrameComplete(void Function() whenDone) {
    // Every submit has been waited on by the next readback; a frame is done
    // once the queue is idle, which the poll here waits for.
    if (_gpu != nullptr) w.f3d_wgpu_finish(_gpu);
    whenDone();
  }

  // ------------------------------------------------------------------ loss

  final StreamController<DeviceLoss> _lost =
      StreamController<DeviceLoss>.broadcast();

  bool _lostTold = false;

  @override
  Stream<DeviceLoss> get lost => _lost.stream;

  @override
  bool get isLost => _gpu == nullptr || _lostTold;

  void _hearLoss() {
    if (_gpu == nullptr || _lostTold) return;
    final out = calloc<Uint8>(512);
    try {
      if (w.f3d_wgpu_lost(_gpu, out, 512) == 0) return;
      _lostTold = true;
      final message = out.cast<Utf8>().toDartString();
      _lost.add(
        DeviceLoss(
          reason: DeviceLossReason.unknown,
          message: message.isEmpty ? 'wgpu lost the device' : message,
        ),
      );
    } finally {
      calloc.free(out);
    }
  }

  // --------------------------------------------------------------- arenas

  late final _Arena _uniforms = _Arena(this, d.wgpuUseUniform, 256);
  late final _Arena _vertices = _Arena(this, d.wgpuUseVertex, 4);
  late final _Arena _indices = _Arena(this, d.wgpuUseIndex, 4);

  /// A buffer of zeros an unbound uniform block reads.
  late final _Buffer _zeros = _makeBuffer(65536, d.wgpuUseUniform);

  _Buffer _makeBuffer(int length, int usage) {
    final pointer = d.f3d_wgpu_buffer_create_for(_live, length, usage);
    if (pointer == nullptr) {
      throw refuseResource('buffer', 'wgpu made no buffer of $length bytes');
    }
    final buffer = _Buffer(pointer, length);
    _buffers.add(buffer);
    return buffer;
  }

  void _write(_Buffer buffer, int offset, ByteData bytes) {
    final n = bytes.lengthInBytes;
    if (n == 0) return;
    final staged = calloc<Uint8>(n);
    try {
      staged
          .asTypedList(n)
          .setAll(0, bytes.buffer.asUint8List(bytes.offsetInBytes, n));
      w.f3d_wgpu_buffer_write(_live, buffer.pointer, offset, staged.cast(), n);
    } finally {
      calloc.free(staged);
    }
  }

  // ------------------------------------------------------------- textures

  final Set<_Image> _images = <_Image>{};
  final Set<_Buffer> _buffers = <_Buffer>{};

  int _usageOf(TextureDescriptor descriptor) {
    final u = descriptor.usage;
    // A multisampled texture is drawn into and resolved, never sampled or
    // copied: webgpu.h refuses it every other usage.
    if (descriptor.sampleCount > 1) return WgpuTextureUsage.renderAttachment;
    final transient = descriptor.storageMode == StorageMode.deviceTransient;
    return (u.contains(TextureUsage.sampled) && !transient
            ? WgpuTextureUsage.textureBinding
            : 0) |
        (u.contains(TextureUsage.renderTarget)
            ? WgpuTextureUsage.renderAttachment
            : 0) |
        (u.contains(TextureUsage.storage)
            ? WgpuTextureUsage.storageBinding
            : 0) |
        (transient ? 0 : WgpuTextureUsage.copySrc | WgpuTextureUsage.copyDst);
  }

  TextureHandle _allocate(TextureDescriptor descriptor, String call) {
    final format = wgpuTextureFormat(descriptor.format);
    final support = textureFormatSupport(descriptor.format);
    if (format == null || !support.sampled) {
      throw refuseResource(
        call,
        'this device has no ${descriptor.format.name} texture',
      );
    }
    if (descriptor.sampleCount != 1 &&
        (descriptor.sampleCount != 4 ||
            descriptor.dimension != TextureDimension.d2 ||
            descriptor.mipLevelCount != 1 ||
            descriptor.depthOrArrayLayers != 1 ||
            !support.multisample ||
            descriptor.usage.contains(TextureUsage.storage))) {
      throw ArgumentError.value(
        descriptor.sampleCount,
        'sampleCount',
        'a multisampled texture here is four samples, 2D, one level and one '
            'layer, not storage, in a format whose support says multisample',
      );
    }
    if (descriptor.usage.contains(TextureUsage.renderTarget) &&
        !support.renderable &&
        !support.depthStencil) {
      throw refuseResource(
        call,
        '${descriptor.format.name} is not renderable on this device',
      );
    }
    if (descriptor.usage.contains(TextureUsage.storage) && !support.storage) {
      throw refuseResource(
        call,
        '${descriptor.format.name} is not a storage format on this device',
      );
    }
    final maxDimension = switch (descriptor.dimension) {
      TextureDimension.d1 => limits.maxTextureDimension1D,
      TextureDimension.d3 => limits.maxTextureDimension3D,
      _ => limits.maxTextureDimension2D,
    };
    if (descriptor.width < 1 ||
        descriptor.height < 1 ||
        descriptor.width > maxDimension ||
        descriptor.height > maxDimension) {
      throw ArgumentError.value(
        '${descriptor.width}x${descriptor.height}',
        'descriptor',
        'is outside 1..$maxDimension texels a side',
      );
    }
    final pointer = d.f3d_wgpu_image_create(
      _live,
      wgpuTextureDimension(descriptor.dimension),
      format,
      _usageOf(descriptor),
      descriptor.width,
      descriptor.height,
      descriptor.depthOrArrayLayers,
      descriptor.mipLevelCount,
      descriptor.sampleCount,
    );
    if (pointer == nullptr) {
      throw refuseResource(call, _takeError());
    }
    final image = _Image(pointer, descriptor, format);
    _images.add(image);
    return wrapTexture(
      backend: image,
      width: descriptor.width,
      height: descriptor.height,
      format: descriptor.format,
      dimension: descriptor.dimension,
      depthOrArrayLayers: descriptor.depthOrArrayLayers,
      mipLevelCount: descriptor.mipLevelCount,
      sampleCount: descriptor.sampleCount,
      storageMode: descriptor.storageMode,
      usage: descriptor.usage,
      owner: this,
    );
  }

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    if (descriptor is! RenderTargetDescriptor) {
      features.require(DeviceFeature.textureWrites, backend: backendName);
      final shape = switch (descriptor.dimension) {
        TextureDimension.d2Array => DeviceFeature.textureArrays,
        TextureDimension.d3 => DeviceFeature.texture3D,
        TextureDimension.cube => DeviceFeature.cubeTextures,
        TextureDimension.cubeArray => DeviceFeature.cubeArrayTextures,
        TextureDimension.d1 => DeviceFeature.texture1D,
        _ => null,
      };
      if (shape != null) features.require(shape, backend: backendName);
    }
    descriptor.checkFeatures(features, backend: backendName);
    return _allocate(descriptor, 'createTexture');
  }

  @override
  void releaseTexture(TextureHandle texture) {
    final image = texture.backend;
    if (image is! _Image || !_images.remove(image)) return;
    _freeImage(image);
  }

  void _freeImage(_Image image) {
    // A bind group naming one of its views is no good to anybody now.
    _dropBindGroups();
    if (image.sampled != nullptr) d.f3d_wgpu_view_release(image.sampled);
    for (final view in <Pointer<Void>>[
      ...image.attachments.values,
      ...image.layered.values,
      ...image.kernelViews.values,
    ]) {
      d.f3d_wgpu_view_release(view);
    }
    image.attachments.clear();
    image.layered.clear();
    image.kernelViews.clear();
    d.f3d_wgpu_image_release(image.pointer);
    image.pointer = nullptr;
  }

  /// The whole of [image] as a binding samples it.
  Pointer<Void> _sampledView(_Image image) {
    if (image.sampled != nullptr) return image.sampled;
    final descriptor = image.descriptor;
    final view = d.f3d_wgpu_image_view(
      image.pointer,
      wgpuViewDimension(descriptor.dimension),
      image.hasDepth ? WgpuAspect.depthOnly : WgpuAspect.all,
      0,
      descriptor.mipLevelCount,
      0,
      descriptor.dimension == TextureDimension.d3
          ? 1
          : descriptor.depthOrArrayLayers,
    );
    if (view == nullptr) throw refuseResource('a view', _takeError());
    return image.sampled = view;
  }

  /// One level of one layer of [image], drawn into.
  Pointer<Void> _attachmentView(_Image image, int level, int layer) {
    final key = level << 16 | layer;
    final kept = image.attachments[key];
    if (kept != null) return kept;
    final view = d.f3d_wgpu_image_view(
      image.pointer,
      WgpuViewDimension.d2,
      WgpuAspect.all,
      level,
      1,
      layer,
      1,
    );
    if (view == nullptr) throw refuseResource('an attachment', _takeError());
    return image.attachments[key] = view;
  }

  /// Level [level] of the first layer of [image] as a kernel binds it: the
  /// texture it loads, or the image it writes.
  Pointer<Void> _kernelView(_Image image, int level) {
    final kept = image.kernelViews[level];
    if (kept != null) return kept;
    final view = d.f3d_wgpu_image_view(
      image.pointer,
      WgpuViewDimension.d2,
      WgpuAspect.all,
      level,
      1,
      0,
      1,
    );
    if (view == nullptr) throw refuseResource('a kernel\'s view', _takeError());
    return image.kernelViews[level] = view;
  }

  /// Level [level] of the first [layers] layers of [image], drawn into by a
  /// multiview pass: a 2D array view, a layer per view.
  Pointer<Void> _layersView(_Image image, int level, int layers) {
    final key = level << 16 | layers;
    final kept = image.layered[key];
    if (kept != null) return kept;
    final view = d.f3d_wgpu_image_view(
      image.pointer,
      WgpuViewDimension.d2Array,
      WgpuAspect.all,
      level,
      1,
      0,
      layers,
    );
    if (view == nullptr) throw refuseResource('an attachment', _takeError());
    return image.layered[key] = view;
  }

  /// Resolves the multisampled [from] into [level] and [layer] of [to] with
  /// a pass that draws nothing: it loads the samples, keeps them, and
  /// resolves at its end, as webgpu.h resolves anything.
  void _resolve(_Image from, _Image to, int level, int layer) {
    final views = calloc<Pointer<Void>>(2);
    try {
      views[0] = _attachmentView(from, 0, 0);
      views[1] = _attachmentView(to, level, layer);
      final words = _Words()
        ..add(1)
        ..add(0)
        ..add(1)
        ..add(WgpuOp.load)
        ..add(WgpuOp.store);
      for (var i = 0; i < 4; i++) {
        words.addDouble(0);
      }
      words
        ..add(0xFFFFFFFF)
        ..add(0);
      final pass = words.native(
        (Pointer<Uint32> at, int count) =>
            d.f3d_wgpu_render_begin(_live, at, count, views, 2),
      );
      if (pass == nullptr) {
        _report('resolveTexture', _takeError());
        return;
      }
      if (d.f3d_wgpu_render_end(pass) == 0) _report('resolveTexture');
    } finally {
      calloc.free(views);
    }
  }

  /// Bytes a row of [width] texels of [format] takes, and how many rows a
  /// [height]-texel image is, in blocks for a compressed format.
  static (int, int) _rows(TextureFormat format, int width, int height) {
    if (format.isCompressed) {
      final block = format.blockLayout;
      final wide = (width + block.blockWidth - 1) ~/ block.blockWidth;
      final high = (height + block.blockHeight - 1) ~/ block.blockHeight;
      return (wide * block.bytesPerBlock, high);
    }
    return (width * format.bytesPerTexel, height);
  }

  bool _upload(
    _Image image,
    ByteData bytes, {
    required int level,
    required int x,
    required int y,
    required int z,
    required int width,
    required int height,
    int layers = 1,
    int? bytesPerRow,
  }) {
    final format = image.descriptor.format;
    final (row, rows) = _rows(format, width, height);
    final stride = bytesPerRow ?? row;
    final n = bytes.lengthInBytes;
    final staged = calloc<Uint8>(n < 1 ? 1 : n);
    try {
      staged
          .asTypedList(n)
          .setAll(0, bytes.buffer.asUint8List(bytes.offsetInBytes, n));
      return d.f3d_wgpu_image_write(
            _live,
            image.pointer,
            level,
            x,
            y,
            z,
            width,
            height,
            layers,
            image.hasDepth && image.hasStencil
                ? WgpuAspect.depthOnly
                : WgpuAspect.all,
            staged.cast(),
            n,
            stride,
            rows,
          ) !=
          0;
    } finally {
      calloc.free(staged);
    }
  }

  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) {
    final levels = <ByteData>[pixels, ...?mipLevels];
    for (var level = 0; level < levels.length; level++) {
      final w = math.max(1, width >> level);
      final h = math.max(1, height >> level);
      final (row, rows) = _rows(format, w, h);
      if (levels[level].lengthInBytes != row * rows) {
        throw refuseResource(
          'createTextureFromPixels',
          '${levels[level].lengthInBytes} bytes are not level $level of a '
              '${width}x$height ${format.name} texture (${row * rows})',
        );
      }
    }
    final handle = _allocate(
      TextureDescriptor(
        width: width,
        height: height,
        format: format,
        mipLevelCount: levels.length,
        usage:
            TextureUsage.sampled |
            TextureUsage.copySource |
            TextureUsage.copyDestination,
      ),
      'createTextureFromPixels',
    );
    final image = handle.backend as _Image;
    for (var level = 0; level < levels.length; level++) {
      _upload(
        image,
        levels[level],
        level: level,
        x: 0,
        y: 0,
        z: 0,
        width: math.max(1, width >> level),
        height: math.max(1, height >> level),
      );
    }
    return handle;
  }

  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  }) {
    if (faces.length != 6) {
      throw refuseResource(
        'createCubeTextureFromPixels',
        'a cube has six faces, and ${faces.length} were given',
      );
    }
    final levels = <List<ByteData>>[faces, ...?mipLevels];
    for (var level = 0; level < levels.length; level++) {
      final s = math.max(1, size >> level);
      final (row, rows) = _rows(format, s, s);
      if (levels[level].length != 6 ||
          levels[level].any((ByteData f) => f.lengthInBytes != row * rows)) {
        throw refuseResource(
          'createCubeTextureFromPixels',
          'level $level is not six ${s}x$s ${format.name} faces',
        );
      }
    }
    final handle = _allocate(
      TextureDescriptor(
        width: size,
        height: size,
        format: format,
        dimension: TextureDimension.cube,
        depthOrArrayLayers: 6,
        mipLevelCount: levels.length,
        usage:
            TextureUsage.sampled |
            TextureUsage.copySource |
            TextureUsage.copyDestination,
      ),
      'createCubeTextureFromPixels',
    );
    final image = handle.backend as _Image;
    for (var level = 0; level < levels.length; level++) {
      final s = math.max(1, size >> level);
      for (var face = 0; face < 6; face++) {
        _upload(
          image,
          levels[level][face],
          level: level,
          x: 0,
          y: 0,
          z: face,
          width: s,
          height: s,
        );
      }
    }
    return handle;
  }

  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) {
    final maxLevels = (math.log(size) / math.ln2).floor() + 1;
    return _allocate(
      TextureDescriptor(
        width: size,
        height: size,
        format: format,
        dimension: TextureDimension.cube,
        depthOrArrayLayers: 6,
        mipLevelCount: math.min(mipLevels, maxLevels),
        usage:
            TextureUsage.sampled |
            TextureUsage.renderTarget |
            TextureUsage.copySource |
            TextureUsage.copyDestination,
      ),
      'createCubeRenderTarget',
    );
  }

  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) async {
    debugCheckLive(target, 'overwriteTexture');
    if (!readbackFormats.contains(target.format)) {
      throw refuseResource(
        'overwriteTexture',
        'TextureFormat.${target.format.name} is not one of readbackFormats',
      );
    }
    if (mipLevel != 0) {
      throw refuseResource(
        'overwriteTexture',
        'mip level $mipLevel is refused; only the base level (0) may be '
            'overwritten',
      );
    }
    final rect = region ?? ScreenRect.of(target);
    if (rect.x < 0 ||
        rect.y < 0 ||
        rect.x + rect.width > target.width ||
        rect.y + rect.height > target.height) {
      throw ArgumentError(
        'overwriteTexture: $rect does not fit inside a '
        '${target.width}x${target.height} texture',
      );
    }
    if (rgba.lengthInBytes != rect.width * rect.height * 4) {
      throw ArgumentError(
        'overwriteTexture: ${rgba.lengthInBytes} bytes does not match '
        '${rect.width}x${rect.height} RGBA8',
      );
    }
    final bytes = target.format == TextureFormat.b8g8r8a8UNormInt
        ? _swapRedBlue(rgba)
        : rgba;
    _upload(
      target.backend as _Image,
      bytes,
      level: 0,
      x: rect.x,
      y: rect.y,
      z: 0,
      width: rect.width,
      height: rect.height,
    );
  }

  @override
  void writeTexture(
    TextureHandle target,
    ByteData data, {
    TextureRegion? region,
    int mipLevel = 0,
    int? bytesPerRow,
  }) {
    features.require(DeviceFeature.textureWrites, backend: backendName);
    debugCheckLive(target, 'writeTexture');
    final image = target.backend as _Image;
    final w = math.max(1, target.width >> mipLevel);
    final h = math.max(1, target.height >> mipLevel);
    final r =
        region ??
        TextureRegion(
          width: w,
          height: h,
          depthOrArrayLayers: target.dimension == TextureDimension.d3
              ? math.max(1, target.depthOrArrayLayers >> mipLevel)
              : target.depthOrArrayLayers,
        );
    if (!_upload(
      image,
      data,
      level: mipLevel,
      x: r.x,
      y: r.y,
      z: r.z,
      width: r.width,
      height: r.height,
      layers: r.depthOrArrayLayers,
      bytesPerRow: bytesPerRow,
    )) {
      throw refuseResource('writeTexture', _takeError());
    }
  }

  static ByteData _swapRedBlue(ByteData rgba) {
    final to = Uint8List.fromList(Uint8List.sublistView(rgba));
    for (var i = 0; i + 3 < to.length; i += 4) {
      final r = to[i];
      to[i] = to[i + 2];
      to[i + 2] = r;
    }
    return ByteData.sublistView(to);
  }

  ByteData _read(
    _Image image, {
    required int level,
    required int layer,
    required int x,
    required int y,
    required int width,
    required int height,
  }) {
    final format = image.descriptor.format;
    final texel = format.bytesPerTexel;
    final n = width * height * texel;
    final out = calloc<Uint8>(n < 1 ? 1 : n);
    try {
      final ok = d.f3d_wgpu_image_read(
        _live,
        image.pointer,
        level,
        layer,
        x,
        y,
        width,
        height,
        image.hasDepth ? WgpuAspect.depthOnly : WgpuAspect.all,
        texel,
        out.cast(),
      );
      if (ok == 0) {
        _hearLoss();
        throw refuseResource('readback', 'wgpu would not copy the texture out');
      }
      return ByteData.sublistView(Uint8List.fromList(out.asTypedList(n)));
    } finally {
      calloc.free(out);
    }
  }

  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) {
    // What cannot be read is refused here, before any future exists.
    debugCheckLive(texture, 'readback');
    final image = texture.backend as _Image;
    if (texture.sampleCount != 1) {
      throw refuseResource(
        'readback',
        'a multisampled texture is read through the target it resolves into',
      );
    }
    if (readbackConverts(texture, region: region)) {
      return Future<ByteData>.sync(() => _converted(image));
    }
    final rect = readbackRegionOf(texture, region);
    return Future<ByteData>.sync(() {
      final bytes = _read(
        image,
        level: 0,
        layer: 0,
        x: rect.x,
        y: rect.y,
        width: rect.width,
        height: rect.height,
      );
      return texture.format == TextureFormat.b8g8r8a8UNormInt
          ? _swapRedBlue(bytes)
          : bytes;
    });
  }

  /// A whole float (or other) texture, converted to eight-bit RGBA on the
  /// host ([wgpuToRgba8]).
  ByteData _converted(_Image image) {
    final descriptor = image.descriptor;
    final format = descriptor.format;
    if (wgpuChannelReader(format) == null) {
      throw refuseResource(
        'readback',
        'the wgpu device has no conversion from ${format.name}',
      );
    }
    return wgpuToRgba8(
      _read(
        image,
        level: 0,
        layer: 0,
        x: 0,
        y: 0,
        width: descriptor.width,
        height: descriptor.height,
      ),
      format,
      descriptor.width * descriptor.height,
    );
  }

  @override
  Future<ByteData> readbackLevel(
    TextureCopyLocation source, {
    required int width,
    required int height,
  }) async {
    source.checkFeatures(features, backend: backendName);
    final texture = source.texture;
    if (texture.format.sampleKind == TextureSampleKind.depth) {
      throw refuse(DeviceFeature.depthReadback);
    }
    if (floatReadbackFormats.contains(texture.format)) {
      throw refuse(DeviceFeature.floatReadback);
    }
    checkReadbackLevel(source, width: width, height: height);
    return _read(
      texture.backend as _Image,
      level: source.mipLevel,
      layer: source.z,
      x: source.x,
      y: source.y,
      width: width,
      height: height,
    );
  }

  @override
  void releaseSampler(SamplerDescriptor sampler) {}

  // --------------------------------------------------------------- buffers

  /// A general buffer for what [descriptor] says it is for; every one can
  /// also be copied to and from, which is how the host reads and writes it.
  @override
  StorageBuffer createBuffer(
    BufferDescriptor descriptor, {
    ByteData? contents,
  }) {
    features.require(DeviceFeature.buffers, backend: backendName);
    descriptor.checkFeatures(features, backend: backendName);
    if (descriptor.lengthInBytes > limits.maxBufferSize) {
      throw ArgumentError.value(
        descriptor.lengthInBytes,
        'lengthInBytes',
        'is past maxBufferSize (${limits.maxBufferSize})',
      );
    }
    final u = descriptor.usage;
    final buffer = _makeBuffer(
      descriptor.lengthInBytes,
      (u.contains(BufferUsage.vertex) ? d.wgpuUseVertex : 0) |
          (u.contains(BufferUsage.index) ? d.wgpuUseIndex : 0) |
          (u.contains(BufferUsage.uniform) ? d.wgpuUseUniform : 0) |
          (u.contains(BufferUsage.storage) ? d.wgpuUseStorage : 0) |
          (u.contains(BufferUsage.indirect) ? d.wgpuUseIndirect : 0),
    );
    GeometryBuffer? view(BufferUsage use) => u.contains(use)
        ? wrapGeometry(
            backend: buffer,
            offsetInBytes: 0,
            lengthInBytes: descriptor.lengthInBytes,
          )
        : null;
    final handle = wrapStorageBuffer(
      backend: buffer,
      lengthInBytes: descriptor.lengthInBytes,
      usage: u,
      asVertices: view(BufferUsage.vertex),
      asIndices: view(BufferUsage.index),
      owner: this,
    );
    if (contents != null) writeBuffer(handle, 0, contents);
    return handle;
  }

  @override
  void writeBuffer(StorageBuffer target, int offsetInBytes, ByteData bytes) {
    features.require(DeviceFeature.buffers, backend: backendName);
    debugCheckLive(target, 'writeBuffer');
    final n = bytes.lengthInBytes;
    if (offsetInBytes < 0 || offsetInBytes + n > target.lengthInBytes) {
      throw ArgumentError(
        'writeBuffer: $n bytes at $offsetInBytes do not fit in '
        '${target.lengthInBytes}',
      );
    }
    _write(target.backend as _Buffer, offsetInBytes, bytes);
  }

  /// The bytes of [buffer] once every pass submitted before is done: the
  /// copy is started now and the device polled on later turns of the event
  /// loop, as the sidecar reads.
  @override
  Future<ByteData> readBuffer(StorageBuffer buffer) {
    debugCheckLive(buffer, 'readBuffer');
    if (!buffer.hostReadable) {
      throw ArgumentError.value(
        buffer.usage,
        'buffer',
        'was not made with BufferUsage.hostReadable',
      );
    }
    return _readAsync(buffer.backend as _Buffer, buffer.lengthInBytes);
  }

  Future<ByteData> _readAsync(_Buffer buffer, int n, {int offset = 0}) async {
    final read = w.f3d_wgpu_read_begin(_live, buffer.pointer, offset, n);
    if (read == nullptr) {
      throw refuseResource('readBuffer', 'wgpu made no staging buffer');
    }
    final out = calloc<Uint8>(n < 1 ? 1 : n);
    var turns = 0;
    try {
      while (true) {
        if (_gpu == nullptr) {
          throw StateError(
            '$wgpuDrawingBackendName was disposed during a read',
          );
        }
        final state = w.f3d_wgpu_read_poll(read, out.cast(), 0);
        if (state != 0) {
          if (state < 0) {
            _hearLoss();
            throw refuseResource('readBuffer', 'wgpu would not map the buffer');
          }
          return ByteData.sublistView(Uint8List.fromList(out.asTypedList(n)));
        }
        await Future<void>.delayed(
          ++turns < 1000 ? Duration.zero : const Duration(milliseconds: 1),
        );
      }
    } finally {
      calloc.free(out);
    }
  }

  @override
  void releaseStorageBuffer(StorageBuffer buffer) {
    final b = buffer.backend;
    if (b is! _Buffer || !_buffers.remove(b)) return;
    w.f3d_wgpu_buffer_release(b.pointer);
    b.pointer = nullptr;
  }

  // -------------------------------------------------------------- geometry

  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) {
    final buffer = _makeBuffer(
      bytes.lengthInBytes,
      usage == GeometryUsage.indices ? d.wgpuUseIndex : d.wgpuUseVertex,
    );
    _write(buffer, 0, bytes);
    return wrapGeometry(
      backend: buffer,
      offsetInBytes: 0,
      lengthInBytes: bytes.lengthInBytes,
      release: releaseGeometry,
    );
  }

  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) {
    debugCheckLive(target, 'overwriteGeometry');
    if (offsetInBytes < 0 ||
        offsetInBytes + bytes.lengthInBytes > target.lengthInBytes) {
      throw ArgumentError(
        'overwriteGeometry: ${bytes.lengthInBytes} bytes at $offsetInBytes '
        'do not fit in a ${target.lengthInBytes}-byte buffer',
      );
    }
    _write(
      target.backend as _Buffer,
      target.offsetInBytes + offsetInBytes,
      bytes,
    );
  }

  @override
  void releaseGeometry(GeometryBuffer geometry) {
    final buffer = geometry.backend;
    if (buffer is! _Buffer || !_buffers.remove(buffer)) return;
    w.f3d_wgpu_buffer_release(buffer.pointer);
    buffer.pointer = nullptr;
  }

  // -------------------------------------------------------------- shaders

  /// A bundle's stages (its `webgpu` section) and, since 1.0.0-rc.3, its
  /// kernels: a bundle of kernels alone needs no stages.
  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) async {
    final bundle = ShaderBundle.decode(bytes);
    final kernels = kernelsOf(bundle);
    final stages =
        kernels.isNotEmpty && bundle.section(ShaderBundle.webgpuSection) == null
        ? const WebGpuSectionStages()
        : webGpuStagesOf(bundle);
    final library = _WgpuLibrary(this, stages, engine: false)
      .._name = bundle.name;
    library._kernels.addAll(_compileKernels(bundle.name, kernels, const {}));
    return library;
  }

  // --------------------------------------------------------------- compute

  final Set<WgpuKernel> _liveKernels = <WgpuKernel>{};

  /// [kernels] compiled, [kept] reused where the source did not change.
  Map<String, WgpuKernel> _compileKernels(
    String bundle,
    Map<String, ComputeKernel> kernels,
    Map<String, WgpuKernel> kept,
  ) {
    final compiled = <String, WgpuKernel>{};
    try {
      for (final MapEntry(key: name, value: kernel) in kernels.entries) {
        final previous = kept[name];
        compiled[name] =
            previous != null && previous.kernel.source == kernel.source
            ? previous
            : WgpuKernel(
                kernel,
                compileWgpuKernel(
                  _live,
                  bundle,
                  kernel,
                  device: 'the wgpu device',
                ),
              );
      }
    } on Object {
      for (final made in compiled.values) {
        if (!kept.containsValue(made)) w.f3d_wgpu_kernel_release(made.pointer);
      }
      rethrow;
    }
    _liveKernels.addAll(compiled.values);
    return compiled;
  }

  @override
  ComputePipelineHandle createComputePipeline(ShaderHandle shader) {
    debugCheckLive(shader, 'createComputePipeline');
    if (shader.backend is! WgpuKernel) {
      throw ArgumentError.value(
        shader.name,
        'shader',
        'is not a kernel this device loaded',
      );
    }
    return wrapComputePipeline(
      backend: shader.backend,
      shader: shader,
      owner: this,
    );
  }

  @override
  void releaseComputePipeline(ComputePipelineHandle pipeline) {}

  @override
  ComputeEncoder beginComputePass({
    String? label,
    PassTimestampWrites? timestampWrites,
  }) {
    if (timestampWrites != null) _checkTimestamps(timestampWrites);
    return WgpuComputeEncoder(this, timestampWrites);
  }

  @override
  GraphicsDevice get device => this;

  /// A buffer of its own a dispatch reads the block from, bound as a
  /// uniform buffer, where the sidecar's are storage that binds as either.
  @override
  StorageBuffer uniformBlock(ByteData packed, int sizeInBytes) => createBuffer(
    BufferDescriptor(
      lengthInBytes: sizeInBytes,
      usage: BufferUsage.uniform | BufferUsage.copyDestination,
    ),
    contents: packed,
  );

  /// Runs [dispatches] as one pass over views of the device's images, or
  /// throws with what wgpu said.
  @override
  void submitDispatches(
    List<WgpuDispatch> dispatches,
    PassTimestampWrites? timestampWrites,
  ) {
    final writes = timestampWrites;
    final pass = writes == null
        ? w.f3d_wgpu_pass_begin(_live)
        : w.f3d_wgpu_pass_begin_timed(
            _live,
            (writes.querySet.backend as _Queries).pointer,
            writes.beginningOfPassIndex ?? 0xFFFFFFFF,
            writes.endOfPassIndex ?? 0xFFFFFFFF,
          );
    var ok = true;
    for (final dispatch in dispatches) {
      final n = dispatch.resources.length;
      final resources = calloc<Pointer<Void>>(n < 1 ? 1 : n);
      final offsets = calloc<Uint64>(n < 1 ? 1 : n);
      final sizes = calloc<Uint64>(n < 1 ? 1 : n);
      try {
        for (var i = 0; i < n; i++) {
          final r = dispatch.resources[i];
          resources[i] = switch (r.target) {
            final _Buffer b => b.pointer.cast(),
            final _Image image => _kernelView(image, r.level),
            _ => nullptr,
          };
          offsets[i] = r.offset;
          sizes[i] = r.size;
        }
        ok &=
            switch (dispatch.indirect) {
              final _Buffer arguments =>
                w.f3d_wgpu_pass_dispatch_views_indirect(
                  pass,
                  dispatch.kernel.pointer,
                  resources,
                  offsets,
                  sizes,
                  n,
                  arguments.pointer,
                  dispatch.indirectOffset,
                ),
              _ => w.f3d_wgpu_pass_dispatch_views(
                pass,
                dispatch.kernel.pointer,
                resources,
                offsets,
                sizes,
                n,
                dispatch.x,
                dispatch.y,
                dispatch.z,
              ),
            } !=
            0;
      } finally {
        calloc
          ..free(resources)
          ..free(offsets)
          ..free(sizes);
      }
    }
    final submitted = w.f3d_wgpu_pass_submit(pass) != 0;
    if (!ok || !submitted) {
      _hearLoss();
      throw refuseResource('submit', 'wgpu refused the pass: ${_takeError()}');
    }
  }

  // --------------------------------------------------------------- queries

  final Set<_Queries> _queries = <_Queries>{};

  /// A set of timestamps — since 1.0.0-rc.3, where the adapter has
  /// `timestamp-query` — or of occlusion counts, since 1.0.0-rc.4.
  /// Statistics are refused by their feature: wgpu-native has them on
  /// Vulkan and Direct3D 12 alone, as a native feature.
  @override
  QuerySet createQuerySet(QueryType type, int count) {
    features.require(type.feature, backend: backendName);
    final native = switch (type) {
      QueryType.timestamp => d.wgpuQueryTimestamp,
      QueryType.occlusion => d.wgpuQueryOcclusion,
      _ => throw refuse(type.feature),
    };
    if (count < 1 || count > 4096) {
      throw ArgumentError.value(count, 'count', 'is outside 1..4096');
    }
    final pointer = d.f3d_wgpu_query_set_create(_live, native, count);
    if (pointer == nullptr) throw refuseResource('a query set', _takeError());
    final queries = _Queries(pointer, type, count);
    _queries.add(queries);
    return wrapQuerySet(
      backend: queries,
      type: type,
      count: count,
      owner: this,
    );
  }

  void _checkTimestamps(PassTimestampWrites writes) {
    features.require(DeviceFeature.timestampQuery, backend: backendName);
    final set = writes.querySet;
    debugCheckLive(set, 'timestampWrites');
    if (set.type != QueryType.timestamp) {
      throw ArgumentError.value(
        set,
        'timestampWrites',
        'is not a timestamp set',
      );
    }
    for (final index in <int?>[
      writes.beginningOfPassIndex,
      writes.endOfPassIndex,
    ]) {
      if (index != null && (index < 0 || index >= set.count)) {
        throw RangeError.range(index, 0, set.count - 1, 'timestampWrites');
      }
    }
  }

  /// What each query holds once every pass submitted before is done: the
  /// nanoseconds of a timestamp, the samples an occlusion query counted;
  /// a query no pass wrote reads nought.
  @override
  Future<List<int>> readQueryResults(
    QuerySet querySet, {
    int first = 0,
    int? count,
  }) async {
    debugCheckLive(querySet, 'readQueryResults');
    final queries = querySet.backend as _Queries;
    final n = count ?? queries.count - first;
    if (first < 0 || n < 0 || first + n > queries.count) {
      throw RangeError(
        '$n queries from $first leave a set of ${queries.count}',
      );
    }
    if (n == 0) return const <int>[];
    final out = calloc<Uint64>(n);
    try {
      if (d.f3d_wgpu_query_read(queries.pointer, first, n, out) == 0) {
        _hearLoss();
        throw refuseResource('readQueryResults', _takeError());
      }
      return List<int>.unmodifiable(<int>[for (var i = 0; i < n; i++) out[i]]);
    } finally {
      calloc.free(out);
    }
  }

  @override
  void releaseQuerySet(QuerySet querySet) {
    final queries = querySet.backend;
    if (queries is! _Queries || !_queries.remove(queries)) return;
    d.f3d_wgpu_query_set_release(queries.pointer);
    queries.pointer = nullptr;
  }

  // --------------------------------------------------------------- bundles

  final Set<_Bundle> _bundles = <_Bundle>{};

  /// Draws recorded once into a wgpu render bundle, replayed into any pass
  /// whose attachments [descriptor] names — since 1.0.0-rc.4.
  @override
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) {
    features.require(DeviceFeature.renderBundles, backend: backendName);
    descriptor.checkFeatures(features, backend: backendName);
    for (final format in descriptor.colorFormats) {
      if (!textureFormatSupport(format).renderable) {
        throw ArgumentError.value(
          format,
          'colorFormats',
          'is not a colour attachment format here',
        );
      }
    }
    if (descriptor.colorFormats.length > limits.maxColorAttachments) {
      throw ArgumentError.value(
        descriptor.colorFormats.length,
        'colorFormats',
        'is past maxColorAttachments (${limits.maxColorAttachments})',
      );
    }
    return _WgpuBundle(this, descriptor);
  }

  @override
  void releaseRenderBundle(RenderBundle bundle) {
    final recorded = bundle.backend;
    if (recorded is! _Bundle || !_bundles.remove(recorded)) return;
    d.f3d_wgpu_bundle_release(recorded.pointer);
    recorded.pointer = nullptr;
  }

  // ------------------------------------------------------- buffers, mapped

  /// The range of [buffer] in host memory — since 1.0.0-rc.4, the staging
  /// path by copy: [MapMode.read] hands back the bytes once every pass
  /// submitted before is done, as [readBuffer] does; [MapMode.write] hands
  /// back the range as the buffer holds it now, and its `unmap` writes it
  /// back through the queue, ahead of every pass submitted after.
  @override
  Future<MappedBuffer> mapBuffer(
    StorageBuffer buffer,
    MapMode mode, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) async {
    features.require(DeviceFeature.mappedBuffers, backend: backendName);
    debugCheckLive(buffer, 'mapBuffer');
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    if (offsetInBytes < 0 ||
        size < 0 ||
        offsetInBytes + size > buffer.lengthInBytes ||
        offsetInBytes % 8 != 0 ||
        size % 4 != 0) {
      throw RangeError(
        'mapBuffer: $size bytes at $offsetInBytes (an offset a multiple of '
        '8, a size of 4) do not lie inside a ${buffer.lengthInBytes}-byte '
        'buffer',
      );
    }
    final wanted = switch (mode) {
      MapMode.read => BufferUsage.hostReadable,
      MapMode.write => BufferUsage.hostWritable,
      _ => throw refuseResource('mapBuffer', 'wgpu has no map mode $mode'),
    };
    if (!buffer.usage.contains(wanted)) {
      throw ArgumentError.value(
        buffer.usage,
        'buffer',
        'was not made with $wanted',
      );
    }
    final native = buffer.backend as _Buffer;
    final bytes = await _readAsync(native, size, offset: offsetInBytes);
    return _WgpuMapped(
      bytes,
      mode == MapMode.write
          ? () {
              if (native.pointer != nullptr) {
                _write(native, offsetInBytes, bytes);
              }
            }
          : null,
    );
  }

  /// The bytes of [buffer] in this turn, the device waited on until every
  /// pass submitted before is done — since 1.0.0-rc.4.
  @override
  ByteData readBufferSync(
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    features.require(DeviceFeature.synchronousReadback, backend: backendName);
    debugCheckLive(buffer, 'readBufferSync');
    if (!buffer.hostReadable) {
      throw ArgumentError.value(
        buffer.usage,
        'buffer',
        'was not made with BufferUsage.hostReadable',
      );
    }
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    if (offsetInBytes < 0 ||
        size < 0 ||
        offsetInBytes + size > buffer.lengthInBytes) {
      throw RangeError(
        'readBufferSync: $size bytes at $offsetInBytes do not lie inside a '
        '${buffer.lengthInBytes}-byte buffer',
      );
    }
    if (size == 0) return ByteData(0);
    final out = calloc<Uint8>(size);
    try {
      final read = w.f3d_wgpu_buffer_read(
        _live,
        (buffer.backend as _Buffer).pointer,
        offsetInBytes,
        out.cast(),
        size,
      );
      if (read == 0) {
        _hearLoss();
        throw refuseResource('readBufferSync', 'wgpu would not map the buffer');
      }
      return ByteData.sublistView(Uint8List.fromList(out.asTypedList(size)));
    } finally {
      calloc.free(out);
    }
  }

  /// Whether a count buffer is read on the GPU
  /// (`WGPUNativeFeature_MultiDrawIndirectCount`), rather than before the
  /// pass that draws.
  late final bool _gpuDrawCount = _has(_multiDrawIndirectCount);

  static const int _multiDrawIndirectCount = 0x00030004;

  /// The 32-bit count at [offset] of [buffer] as every pass submitted before
  /// left it: what a batch of draws without the native count reads.
  int _readCount(_Buffer buffer, int offset) {
    final out = calloc<Uint32>();
    try {
      if (w.f3d_wgpu_buffer_read(
            _live,
            buffer.pointer,
            offset,
            out.cast(),
            4,
          ) ==
          0) {
        throw refuseResource(
          'multiDrawIndirect',
          'wgpu would not map the count',
        );
      }
      return out.value;
    } finally {
      calloc.free(out);
    }
  }

  /// Compiles [stage]'s module, or records why it would not.
  Pointer<Void> _moduleOf(_Stage stage) {
    if (stage.module != nullptr || stage.refusal != null) return stage.module;
    final source = stage.stage.wgsl.toNativeUtf8().cast<Uint8>();
    final error = calloc<Uint8>(1024);
    try {
      final module = d.f3d_wgpu_module_create(_live, source, error, 1024);
      if (module == nullptr) {
        stage.refusal = error.cast<Utf8>().toDartString();
      }
      return stage.module = module;
    } finally {
      calloc
        ..free(source)
        ..free(error);
    }
  }

  /// [stage], a vertex stage, compiled to place each of [views] views
  /// through its matrix (`withWgslViewTransforms`), or nullptr with the
  /// reason recorded.
  Pointer<Void> _viewModuleOf(_Stage stage, int views) {
    final kept = stage.viewModules[views];
    if (kept != null || stage.viewRefusals.containsKey(views)) {
      return kept ?? nullptr;
    }
    final String wgsl;
    try {
      wgsl = withWgslViewTransforms(stage.stage.wgsl, views);
    } on WgslViewsException catch (e) {
      stage.viewRefusals[views] = 'its views cannot be placed: ${e.message}';
      return nullptr;
    }
    final source = wgsl.toNativeUtf8().cast<Uint8>();
    final error = calloc<Uint8>(1024);
    try {
      final module = d.f3d_wgpu_module_create(_live, source, error, 1024);
      if (module == nullptr) {
        stage.viewRefusals[views] = error.cast<Utf8>().toDartString();
        return nullptr;
      }
      return stage.viewModules[views] = module;
    } finally {
      calloc
        ..free(source)
        ..free(error);
    }
  }

  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) {
    final v = _stageOf(vertex, wantVertex: true);
    final f = _stageOf(fragment, wantVertex: false);
    final spec = layout ?? _derivedLayout(v.stage);
    final name = '${vertex.name}+${fragment.name}';
    return wrapPipeline(
      backend: _Pipeline(
        name: name,
        vertex: v,
        fragment: f,
        buffers: _resolvedBuffers(vertex.name, v.stage, spec),
        blocks: _merged<WebGpuBlock>(
          v.stage.blocks,
          f.stage.blocks,
          (WebGpuBlock b) => b.name,
          (WebGpuBlock a, WebGpuBlock b) =>
              a.sizeInBytes == b.sizeInBytes &&
              (a.group == b.group
                  ? a.binding == b.binding &&
                        a.offsetInBinding == b.offsetInBinding
                  : _laidOutAlike(a, b)),
          'uniform block',
          name,
        ),
        samplers: _merged<WebGpuSampler>(
          v.stage.samplers,
          f.stage.samplers,
          (WebGpuSampler s) => s.name,
          (WebGpuSampler a, WebGpuSampler b) =>
              a.group == b.group &&
              a.textureBinding == b.textureBinding &&
              a.samplerBinding == b.samplerBinding &&
              a.dimension == b.dimension &&
              a.comparison == b.comparison,
          'sampler',
          name,
        ),
        groups: _groupsOf(
          v,
          f,
          vertexKept: vertex.kept,
          fragmentKept: fragment.kept,
        ),
        fragmentOutputs: _fragmentOutputs(f.stage.wgsl),
      ),
      name: name,
      owner: this,
    );
  }

  @override
  void releasePipeline(PipelineHandle pipeline) {
    final p = pipeline.backend;
    if (p is! _Pipeline) return;
    _dropBindGroups();
    for (final built in p.built.values) {
      d.f3d_wgpu_pipeline_release(built);
    }
    p.built.clear();
  }

  _Stage _stageOf(ShaderHandle handle, {required bool wantVertex}) {
    final stage = handle.backend;
    if (stage is! _Stage) {
      throw StateError(
        'the stage "${handle.name}" was not compiled by the wgpu device, so '
        'there is no WGSL behind it',
      );
    }
    if (stage.isVertex != wantVertex) {
      throw StateError(
        'the ${wantVertex ? 'vertex' : 'fragment'} stage of a pipeline must '
        'be a ${wantVertex ? 'vertex' : 'fragment'} shader, and '
        '"${handle.name}" is not',
      );
    }
    return stage;
  }

  static VertexLayoutDescriptor _derivedLayout(WebGpuStage stage) {
    // A stage that reads no attribute (a full-screen triangle made from the
    // vertex index) reads no buffer: a slot in the layout would be one a
    // draw had to fill.
    if (stage.attributes.isEmpty) {
      return const VertexLayoutDescriptor(<BufferLayout>[]);
    }
    final ordered = <WebGpuAttribute>[...stage.attributes]
      ..sort((WebGpuAttribute a, WebGpuAttribute b) => a.location - b.location);
    var at = 0;
    final attributes = <InputAttribute>[];
    for (final attribute in ordered) {
      attributes.add(
        InputAttribute(
          name: attribute.name,
          format: attribute.format,
          offsetInBytes: at,
        ),
      );
      at += attribute.format.bytesPerElement;
    }
    return VertexLayoutDescriptor(<BufferLayout>[
      BufferLayout(strideInBytes: at, attributes: attributes),
    ]);
  }

  static List<_VertexBuffer> _resolvedBuffers(
    String stageName,
    WebGpuStage stage,
    VertexLayoutDescriptor layout,
  ) {
    final byName = <String, WebGpuAttribute>{
      for (final a in stage.attributes) a.name: a,
    };
    final fed = <String>{
      for (final b in layout.buffers)
        for (final a in b.attributes) a.name,
    };
    final missing = <String>[
      for (final a in stage.attributes)
        if (!fed.contains(a.name)) a.name,
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        'the vertex stage "$stageName" reads ${missing.join(', ')}, and the '
        'layout offered ${layout.buffers.length} buffer(s) naming none of '
        'them',
      );
    }
    return <_VertexBuffer>[
      for (final b in layout.buffers)
        _VertexBuffer(b.strideInBytes, b.stepMode, <(VertexFormat, int, int)>[
          for (final a in b.attributes)
            if (byName[a.name] case final WebGpuAttribute found)
              (a.format, a.offsetInBytes, found.location),
        ]),
    ];
  }

  /// Whether [a] and [b], one block declared by each stage in the group that
  /// stage owns, hold the same members at the same offsets. A material whose
  /// vertex stage reads its own parameters (a dashed line's `MaterialParams`,
  /// the grass sway's `GrassInfo`) declares the block once per stage; each
  /// copy is filled through the stage it is bound to, so the two are one
  /// block when laid out alike, and two different blocks otherwise.
  static bool _laidOutAlike(WebGpuBlock a, WebGpuBlock b) {
    if (a.members.length != b.members.length) return false;
    for (final (index, member) in a.members.indexed) {
      final other = b.members[index];
      if (member.name != other.name ||
          member.offsetInBytes != other.offsetInBytes ||
          member.sizeInBytes != other.sizeInBytes) {
        return false;
      }
    }
    return true;
  }

  static Map<String, T> _merged<T>(
    List<T> vertex,
    List<T> fragment,
    String Function(T) nameOf,
    bool Function(T, T) same,
    String what,
    String pipeline,
  ) {
    final merged = <String, T>{for (final v in vertex) nameOf(v): v};
    for (final f in fragment) {
      final seen = merged[nameOf(f)];
      if (seen != null && !same(seen, f)) {
        throw StateError(
          'the two stages of $pipeline both declare the $what '
          '"${nameOf(f)}" and put it in different places',
        );
      }
      merged[nameOf(f)] = f;
    }
    return merged;
  }

  static List<List<_Bound>> _groupsOf(
    _Stage vertex,
    _Stage fragment, {
    StageBindings? vertexKept,
    StageBindings? fragmentKept,
  }) {
    final blocks = <int, Map<int, WebGpuBlock>>{};
    final samplers = <int, Map<int, WebGpuSampler>>{};
    final storage = <int, Map<int, WebGpuStorage>>{};
    var highest = -1;
    for (final stage in <_Stage>[vertex, fragment]) {
      for (final b in stage.stage.blocks) {
        // A pack of a material's blocks is one binding: the widest of its
        // blocks stands for it, with the size of the whole.
        final slot = blocks[b.group] ??= <int, WebGpuBlock>{};
        final kept = slot[b.binding];
        if (kept == null || kept.bindingSizeInBytes < b.bindingSizeInBytes) {
          slot[b.binding] = b;
        }
        highest = math.max(highest, b.group);
      }
      for (final s in stage.stage.samplers) {
        (samplers[s.group] ??= <int, WebGpuSampler>{})[s.textureBinding] = s;
        highest = math.max(highest, s.group);
      }
      for (final s in stage.stage.storage) {
        (storage[s.group] ??= <int, WebGpuStorage>{})[s.binding] = s;
        highest = math.max(highest, s.group);
      }
    }
    bool hasStorage(_Stage s, WebGpuStorage x) => s.stage.storage.any(
      (WebGpuStorage o) => o.group == x.group && o.binding == x.binding,
    );
    bool hasBlock(_Stage s, WebGpuBlock b) => s.stage.blocks.any(
      (WebGpuBlock o) => o.group == b.group && o.binding == b.binding,
    );
    // Any block of a pack the stage keeps makes the binding one to fill.
    bool keepsBlock(_Stage s, WebGpuBlock b, StageBindings? kept) =>
        s.stage.blocks.any(
          (WebGpuBlock o) =>
              o.group == b.group &&
              o.binding == b.binding &&
              (kept?.blocks.contains(o.name) ?? true),
        );
    bool hasSampler(_Stage s, WebGpuSampler x) => s.stage.samplers.any(
      (WebGpuSampler o) =>
          o.group == x.group && o.textureBinding == x.textureBinding,
    );
    int visibility(bool v, bool f) =>
        (v ? WgpuStage.vertex : 0) | (f ? WgpuStage.fragment : 0);
    return <List<_Bound>>[
      for (var group = 0; group <= highest; group++)
        <_Bound>[
          for (final b
              in (blocks[group]?.values.toList() ?? <WebGpuBlock>[])
                ..sort((WebGpuBlock a, WebGpuBlock c) => a.binding - c.binding))
            _Bound.block(
              b,
              visibility(hasBlock(vertex, b), hasBlock(fragment, b)),
              bindable:
                  keepsBlock(vertex, b, vertexKept) ||
                  keepsBlock(fragment, b, fragmentKept),
            ),
          for (final s
              in (samplers[group]?.values.toList() ?? <WebGpuSampler>[])..sort(
                (WebGpuSampler a, WebGpuSampler c) =>
                    a.textureBinding - c.textureBinding,
              ))
            _Bound.sampler(
              s,
              visibility(hasSampler(vertex, s), hasSampler(fragment, s)),
              bindable:
                  (hasSampler(vertex, s) &&
                      (vertexKept?.samplers.contains(s.name) ?? true)) ||
                  (hasSampler(fragment, s) &&
                      (fragmentKept?.samplers.contains(s.name) ?? true)),
            ),
          for (final s
              in (storage[group]?.values.toList() ?? <WebGpuStorage>[])..sort(
                (WebGpuStorage a, WebGpuStorage c) => a.binding - c.binding,
              ))
            _Bound.storage(
              s,
              visibility(hasStorage(vertex, s), hasStorage(fragment, s)),
            ),
        ],
    ];
  }

  /// The `@location`s the fragment entry point of [wgsl] writes, or null
  /// where the text does not say.
  static Set<int>? _fragmentOutputs(String wgsl) {
    final entry = RegExp(r'@fragment\s+fn\s+\w+\s*\(([^{]*)\{')
        .firstMatch(wgsl);
    if (entry == null) return null;
    final header = entry.group(1)!;
    final arrow = header.lastIndexOf('->');
    if (arrow < 0) return const <int>{};
    final returned = header.substring(arrow + 2).trim();
    final location = RegExp(r'@location\s*\(\s*(\d+)[^)]*\)');
    if (returned.startsWith('@')) {
      final direct = location.firstMatch(returned);
      return direct == null
          ? const <int>{}
          : <int>{int.parse(direct.group(1)!)};
    }
    final type = RegExp(r'^\w+').firstMatch(returned)?.group(0);
    if (type == null) return null;
    final body = RegExp('struct\\s+${RegExp.escape(type)}\\s*\\{([^}]*)\\}')
        .firstMatch(wgsl);
    if (body == null) return null;
    return <int>{
      for (final m in location.allMatches(body.group(1)!))
        int.parse(m.group(1)!),
    };
  }

  // -------------------------------------------------------------- samplers

  final Map<SamplerDescriptor, Pointer<Void>> _samplers =
      <SamplerDescriptor, Pointer<Void>>{};

  Pointer<Void> _samplerFor(SamplerDescriptor options) {
    final kept = _samplers[options];
    if (kept != null) return kept;
    if (options.clampsToBorder) {
      features.require(
        DeviceFeature.samplerBorderColor,
        backend: backendName,
        reason:
            'the adapter has no clamp-to-border address mode '
            '(WGPUNativeFeature_AddressModeClampToBorder)',
      );
    }
    final words = calloc<Uint32>(11);
    final bits = ByteData(4);
    int floatBits(double v) {
      bits.setFloat32(0, v, Endian.little);
      return bits.getUint32(0, Endian.little);
    }

    final linear =
        options.minFilter == MinMagFilter.linear &&
        options.magFilter == MinMagFilter.linear &&
        options.mipFilter == MipFilter.linear;
    final anisotropy = linear
        ? math.max(1, math.min(options.anisotropy, 16))
        : 1;
    try {
      words
        ..[0] = wgpuAddressMode(options.widthAddressMode)
        ..[1] = wgpuAddressMode(options.heightAddressMode)
        ..[2] = wgpuAddressMode(options.depthAddressMode)
        ..[3] = wgpuFilter(options.magFilter)
        ..[4] = wgpuFilter(options.minFilter)
        ..[5] = wgpuMipFilter(options.mipFilter)
        ..[6] = floatBits(options.lodMinClamp)
        ..[7] = floatBits(math.min(options.lodMaxClamp, 32))
        ..[8] = options.compare == null ? 0 : wgpuCompare(options.compare!)
        ..[9] = anisotropy
        ..[10] = options.clampsToBorder
            ? wgpuBorderColor(
                options.borderColor ?? SamplerBorderColor.transparentBlack,
              )
            : 0;
      final sampler = d.f3d_wgpu_sampler_create(_live, words, 11);
      if (sampler == nullptr) throw refuseResource('a sampler', _takeError());
      return _samplers[options] = sampler;
    } finally {
      calloc.free(words);
    }
  }

  /// A white texel, or a zero depth, in the shape an unbound slot wants.
  final Map<(WebGpuTextureDimension, bool), TextureHandle> _blanks =
      <(WebGpuTextureDimension, bool), TextureHandle>{};

  Pointer<Void> _blankView(
    WebGpuTextureDimension dimension, {
    bool depth = false,
  }) {
    final blank = _blanks[(dimension, depth)] ??= () {
      final shape = switch (dimension) {
        WebGpuTextureDimension.cube => TextureDimension.cube,
        WebGpuTextureDimension.cubeArray => TextureDimension.cube,
        WebGpuTextureDimension.twoDimensionalArray => TextureDimension.d2Array,
        WebGpuTextureDimension.threeDimensional => TextureDimension.d3,
        WebGpuTextureDimension.oneDimensional => TextureDimension.d1,
        _ => TextureDimension.d2,
      };
      final layers = shape == TextureDimension.cube ? 6 : 1;
      final handle = _allocate(
        TextureDescriptor(
          width: 1,
          height: 1,
          format: depth
              ? TextureFormat.d32Float
              : TextureFormat.r8g8b8a8UNormInt,
          dimension: shape,
          depthOrArrayLayers: layers,
          usage: TextureUsage.sampled | TextureUsage.copyDestination,
        ),
        'a blank texture',
      );
      if (!depth) {
        for (var layer = 0; layer < layers; layer++) {
          _upload(
            handle.backend as _Image,
            ByteData.sublistView(Uint8List.fromList(<int>[255, 255, 255, 255])),
            level: 0,
            x: 0,
            y: 0,
            z: layer,
            width: 1,
            height: 1,
          );
        }
      }
      return handle;
    }();
    return _sampledView(blank.backend as _Image);
  }

  // ----------------------------------------------------------- bind groups

  final Map<String, Pointer<Void>> _bindGroups = <String, Pointer<Void>>{};

  void _dropBindGroups() {
    for (final group in _bindGroups.values) {
      d.f3d_wgpu_bind_group_release(group);
    }
    _bindGroups.clear();
  }

  // ---------------------------------------------------------------- passes

  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) {
    descriptor
      ..checkFeatures(features, backend: backendName)
      ..checkAttachmentLimit(limits.maxColorAttachments, backend: backendName);
    if (descriptor.timestampWrites case final writes?) {
      _checkTimestamps(writes);
    }
    return _WgpuPass(this, descriptor);
  }

  @override
  TransferEncoder beginTransferPass({String? label}) => _WgpuTransfer(this);

  // ------------------------------------------------------------------ end

  // ------------------------------------------------------------- surfaces

  final Set<_WgpuSurface> _surfaces = <_WgpuSurface>{};

  /// A surface over [window] that this device's frames are presented to,
  /// configured to [width] by [height] pixels — since 1.0.0-rc.4. Reached
  /// through any wrapper as `WgpuAdapterExtension.createSurface`.
  ///
  /// Throws [DeviceUnavailableException] saying why when wgpu makes no
  /// surface for [window], and a [DeviceResourceException] when it cannot
  /// be configured to that size.
  WgpuSurface createSurface(
    WgpuWindowHandle window, {
    required int width,
    required int height,
    bool usesVsync = true,
  }) {
    final (kind, display, handle) = switch (window) {
      WgpuMetalLayer(:final layer) => (d.wgpuWindowMetalLayer, 0, layer),
      WgpuXlibWindow(:final display, :final window) => (
        d.wgpuWindowXlib,
        display,
        window,
      ),
      WgpuWaylandSurface(:final display, :final surface) => (
        d.wgpuWindowWayland,
        display,
        surface,
      ),
      WgpuWin32Window(:final hinstance, :final hwnd) => (
        d.wgpuWindowWin32,
        hinstance,
        hwnd,
      ),
      _ => throw DeviceUnavailableException(
        'wgpu cannot show frames in a window of kind '
        '${window.runtimeType}: this build knows none',
        backend: wgpuDrawingBackendName,
      ),
    };
    final pointer = d.f3d_wgpu_surface_create(
      _live,
      kind,
      Pointer<Void>.fromAddress(display),
      handle,
    );
    if (pointer == nullptr) {
      throw DeviceUnavailableException(
        'wgpu cannot show frames in this window: ${_takeError()}',
        backend: wgpuDrawingBackendName,
      );
    }
    final surface = _WgpuSurface(this, pointer, usesVsync: usesVsync);
    _surfaces.add(surface);
    try {
      surface.resize(width, height);
    } on Object {
      surface.dispose();
      rethrow;
    }
    return surface;
  }

  // ------------------------------------------------- compositor targets

  final Set<_WgpuCompositorTarget> _targets = <_WgpuCompositorTarget>{};

  /// A target drawing this device's frames into a compositor's textures —
  /// since 1.0.0-rc.4. Reached through any wrapper as
  /// `WgpuAdapterExtension.createCompositorTarget`.
  WgpuCompositorTarget createCompositorTarget() {
    final pointer = d.f3d_wgpu_target_create(_live);
    if (pointer == nullptr) {
      throw refuseResource('createCompositorTarget', 'no memory for a target');
    }
    final target = _WgpuCompositorTarget(this, pointer);
    _targets.add(target);
    return target;
  }

  @override
  void dispose() {
    if (_gpu == nullptr) return;
    for (final surface in _surfaces.toList()) {
      surface.dispose();
    }
    for (final target in _targets.toList()) {
      target.dispose();
    }
    _dropBindGroups();
    for (final sampler in _samplers.values) {
      d.f3d_wgpu_sampler_release(sampler);
    }
    _samplers.clear();
    _library._release();
    for (final kernel in _liveKernels) {
      w.f3d_wgpu_kernel_release(kernel.pointer);
    }
    _liveKernels.clear();
    for (final queries in _queries) {
      d.f3d_wgpu_query_set_release(queries.pointer);
    }
    _queries.clear();
    for (final bundle in _bundles) {
      d.f3d_wgpu_bundle_release(bundle.pointer);
      bundle.pointer = nullptr;
    }
    _bundles.clear();
    for (final image in _images.toList()) {
      _freeImage(image);
    }
    _images.clear();
    for (final buffer in _buffers) {
      w.f3d_wgpu_buffer_release(buffer.pointer);
    }
    _buffers.clear();
    w.f3d_wgpu_close(_gpu);
    _gpu = nullptr;
    unawaited(_errors.close());
    _lost.add(
      const DeviceLoss(
        reason: DeviceLossReason.destroyed,
        message: 'the wgpu device was disposed',
      ),
    );
    unawaited(_lost.close());
  }
}

/// A window's drawable on [WgpuDevice]: see [WgpuSurface].
final class _WgpuSurface implements WgpuSurface {
  _WgpuSurface(this._device, this._pointer, {required this.usesVsync});

  final WgpuDevice _device;
  Pointer<d.F3dWgpuSurface> _pointer;

  @override
  final bool usesVsync;

  @override
  int width = 0;

  @override
  int height = 0;

  /// Set until the surface is first configured.
  bool _stale = true;

  Pointer<d.F3dWgpuSurface> get _live {
    if (_pointer == nullptr) {
      throw StateError('the wgpu surface was disposed');
    }
    return _pointer;
  }

  @override
  void resize(int width, int height) {
    if (width < 1 || height < 1) {
      throw ArgumentError.value(
        '${width}x$height',
        'size',
        'a surface is at least a pixel a side',
      );
    }
    if (!_stale && width == this.width && height == this.height) return;
    final format = d.f3d_wgpu_surface_configure(
      _live,
      width,
      height,
      usesVsync ? 1 : 0,
    );
    if (format == 0) {
      throw _device._refuseResource('configureSurface', _device._takeError());
    }
    this.width = width;
    this.height = height;
    _stale = false;
  }

  @override
  bool present(TextureHandle frame) {
    final surface = _live;
    final image = frame.backend;
    if (image is! _Image || !_device._images.contains(image)) {
      throw ArgumentError.value(
        frame,
        'frame',
        'is not a texture of the device this surface shows',
      );
    }
    if (!frame.usage.contains(TextureUsage.sampled) ||
        frame.sampleCount != 1 ||
        image.isDepth) {
      throw ArgumentError.value(
        frame,
        'frame',
        'is drawn onto the window by sampling it: a single-sample colour '
            'texture made with TextureUsage.sampled',
      );
    }
    final shown = d.f3d_wgpu_surface_present(surface, image.pointer);
    if (shown < 0) {
      throw _device._refuseResource('present', _device._takeError());
    }
    return shown == 1;
  }

  @override
  void dispose() {
    if (_pointer == nullptr) return;
    d.f3d_wgpu_surface_release(_pointer);
    _pointer = nullptr;
    _device._surfaces.remove(this);
  }
}

/// A compositor's textures on [WgpuDevice]: see [WgpuCompositorTarget].
final class _WgpuCompositorTarget implements WgpuCompositorTarget {
  _WgpuCompositorTarget(this._device, this._pointer);

  final WgpuDevice _device;
  Pointer<d.F3dWgpuTarget> _pointer;

  Pointer<d.F3dWgpuTarget> get _live {
    if (_pointer == nullptr) {
      throw StateError('the wgpu compositor target was disposed');
    }
    return _pointer;
  }

  /// [texture]'s image, which the target samples.
  _Image _sampled(TextureHandle texture, String name) {
    final image = texture.backend;
    if (image is! _Image || !_device._images.contains(image)) {
      throw ArgumentError.value(
        texture,
        name,
        'is not a texture of the device this target draws for',
      );
    }
    if (!texture.usage.contains(TextureUsage.sampled) ||
        texture.sampleCount != 1 ||
        image.isDepth) {
      throw ArgumentError.value(
        texture,
        name,
        'is sampled by the target: a single-sample colour texture made '
        'with TextureUsage.sampled',
      );
    }
    return image;
  }

  /// [texture] as wgpu sees it for this one draw.
  Pointer<d.F3dWgpuImage> _wrap(WgpuMetalTexture texture, String name) {
    final format = wgpuTextureFormat(texture.format);
    if (format == null || texture.address == 0) {
      throw ArgumentError.value(
        texture.format,
        name,
        texture.address == 0
            ? 'has no Metal texture behind it'
            : 'is a format wgpu has no name for',
      );
    }
    final image = d.f3d_wgpu_image_from_metal(
      _device._live,
      Pointer<Void>.fromAddress(texture.address),
      wgpuTextureDimension(TextureDimension.d2),
      format,
      WgpuTextureUsage.renderAttachment,
      texture.width,
      texture.height,
      texture.layers,
      1,
    );
    if (image == nullptr) {
      throw _device._refuseResource(
        'drawIntoCompositor',
        'wgpu would not wrap the $name texture: ${_device._takeError()}',
      );
    }
    return image;
  }

  @override
  void draw(
    TextureHandle frame, {
    required WgpuMetalTexture color,
    WgpuMetalTexture? depth,
    int layer = 0,
    TextureHandle? viewDepth,
    double near = 0.1,
    double far = double.infinity,
  }) {
    final target = _live;
    final image = _sampled(frame, 'frame');
    final distances = viewDepth == null
        ? null
        : _sampled(viewDepth, 'viewDepth');
    if (distances != null && depth == null) {
      throw ArgumentError.value(
        viewDepth,
        'viewDepth',
        'is written into a depth texture, and none was given',
      );
    }
    if (!(near > 0.0) || !(far > near)) {
      throw ArgumentError(
        'the planes are 0 < near < far, given near=$near far=$far',
      );
    }
    final into = _wrap(color, 'colour');
    try {
      final depthInto = depth == null ? nullptr : _wrap(depth, 'depth');
      try {
        final drawn = distances == null
            ? d.f3d_wgpu_target_draw(
                target,
                image.pointer,
                into,
                depthInto,
                layer,
                0.0,
              )
            : d.f3d_wgpu_target_draw_depth(
                target,
                image.pointer,
                into,
                depthInto,
                layer,
                distances.pointer,
                near,
                far.isInfinite ? 0.0 : far,
              );
        if (drawn != 1) {
          throw _device._refuseResource(
            'drawIntoCompositor',
            _device._takeError(),
          );
        }
      } finally {
        if (depthInto != nullptr) d.f3d_wgpu_image_release(depthInto);
      }
    } finally {
      d.f3d_wgpu_image_release(into);
    }
  }

  @override
  void finish() => w.f3d_wgpu_finish(_device._live);

  @override
  void dispose() {
    if (_pointer == nullptr) return;
    d.f3d_wgpu_target_release(_pointer);
    _pointer = nullptr;
    _device._targets.remove(this);
  }
}

/// A frame's bump allocator over buffers of one usage: what
/// `bindUniformBlock`, `bindVertexData` and `bindIndexData` land in, each
/// write at an offset of its own until the frame ends.
final class _Arena {
  _Arena(this._device, this._usage, this._alignment);

  final WgpuDevice _device;
  final int _usage;
  final int _alignment;
  static const int _chunk = 1 << 20;
  final List<_Buffer> _chunks = <_Buffer>[];
  int _current = 0;
  int _offset = 0;

  void reset() {
    _current = 0;
    _offset = 0;
  }

  /// [bytes], copied into the arena: the buffer and the offset they landed
  /// at.
  (_Buffer, int) write(ByteData bytes) {
    final n = bytes.lengthInBytes;
    final size = math.max(n, 4);
    if (_current < _chunks.length &&
        _offset + size > _chunks[_current].length) {
      _current++;
      _offset = 0;
    }
    if (_current >= _chunks.length) {
      _chunks.add(_device._makeBuffer(math.max(_chunk, size), _usage));
      _offset = 0;
    }
    final buffer = _chunks[_current];
    final at = _offset;
    _device._write(buffer, at, bytes);
    _offset = (at + size + _alignment - 1) ~/ _alignment * _alignment;
    return (buffer, at);
  }
}

/// A library of the device's: the engine's stages, or a loaded bundle's.
final class _WgpuLibrary with ShaderLibrary, LoadedShaderLibrary {
  _WgpuLibrary(
    this._device,
    WebGpuSectionStages stages, {
    required this._engine,
  }) {
    _take(stages);
  }

  final WgpuDevice _device;
  final bool _engine;
  String _name = 'flutter3d';
  final Map<String, _Stage> _stages = <String, _Stage>{};
  final Map<String, ShaderHandle> _handles = <String, ShaderHandle>{};

  /// The bundle's kernels, compiled at the load; the engine's own
  /// (`engineKernels`) compiled the first time each is asked for.
  final Map<String, WgpuKernel> _kernels = <String, WgpuKernel>{};

  WgpuKernel? _kernelNamed(String name) {
    final kept = _kernels[name];
    if (kept != null || !_engine) return kept;
    final kernel = engineKernels[name];
    if (kernel == null) return null;
    return _kernels[name] = _device._compileKernels(
      'flutter3d.engine_kernels',
      <String, ComputeKernel>{name: kernel},
      const <String, WgpuKernel>{},
    )[name]!;
  }

  void _take(WebGpuSectionStages stages) {
    for (final MapEntry(:key, :value) in stages.vertex.entries) {
      _stages[key] = _Stage(key, value, isVertex: true);
    }
    for (final MapEntry(:key, :value) in stages.fragment.entries) {
      _stages[key] = _Stage(key, value, isVertex: false);
    }
  }

  @override
  String get name => _name;

  @override
  ShaderHandle? operator [](String name) {
    final stage = _stages[name];
    if (stage == null) {
      final kernel = _kernelNamed(name);
      if (kernel == null) return null;
      return _handles.putIfAbsent(
        name,
        () => wrapShader(
          backend: kernel,
          name: name,
          release: (ShaderHandle h) => forgetShader(_handles, h),
        ),
      );
    }
    return _handles.putIfAbsent(
      name,
      () => wrapShader(
        backend: stage,
        name: name,
        kept: _engine ? stageBindings[name] : stage.stage.declared,
        layouts: _engine ? uniformBlocks[name] : null,
        release: (ShaderHandle h) => forgetShader(_handles, h),
      ),
    );
  }

  @override
  void refresh(ByteData bytes) {
    final bundle = ShaderBundle.decode(bytes);
    final kernels = kernelsOf(bundle);
    final stages =
        kernels.isNotEmpty && bundle.section(ShaderBundle.webgpuSection) == null
        ? const WebGpuSectionStages()
        : webGpuStagesOf(bundle);
    final compiled = _device._compileKernels(bundle.name, kernels, _kernels);
    for (final MapEntry(key: name, value: fresh) in compiled.entries) {
      final existing = _kernels[name];
      if (existing == null) {
        _kernels[name] = fresh;
      } else if (!identical(existing, fresh)) {
        // The handle keeps its kernel object; what runs under it moves.
        w.f3d_wgpu_kernel_release(existing.pointer);
        _device._liveKernels.remove(fresh);
        existing
          ..kernel = fresh.kernel
          ..pointer = fresh.pointer;
      }
    }
    final dropped = _handles.keys.where(
      (n) => !stages.names.contains(n) && !compiled.containsKey(n),
    );
    if (dropped.isNotEmpty) {
      throw ShaderBundleException(
        name: bundle.name,
        reason:
            'it no longer has the stage "${dropped.first}", which is already '
            'in use',
      );
    }
    for (final MapEntry(:key, :value) in <String, WebGpuStage>{
      ...stages.vertex,
      ...stages.fragment,
    }.entries) {
      final existing = _stages[key];
      if (existing == null) {
        _stages[key] = _Stage(
          key,
          value,
          isVertex: stages.vertex.containsKey(key),
        );
      } else if (existing.source.wgsl != value.wgsl) {
        // A pipeline built from the old module keeps drawing it until it is
        // linked again; the handle answers the new one from here on.
        _stages[key] = _Stage(key, value, isVertex: existing.isVertex);
        _handles.remove(key);
      }
    }
    _name = bundle.name;
  }

  void _release() {
    for (final stage in _stages.values) {
      if (stage.module != nullptr) d.f3d_wgpu_module_release(stage.module);
      stage.module = nullptr;
      stage.viewModules.values.forEach(d.f3d_wgpu_module_release);
      stage.viewModules.clear();
    }
  }

  WgpuDevice get device => _device;
}
