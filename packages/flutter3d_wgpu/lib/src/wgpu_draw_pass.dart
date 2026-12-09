part of 'wgpu_draw_device.dart';

/// Words as the C side reads them, and the native copy of them.
final class _Words {
  final List<int> _words = <int>[];
  final ByteData _bits = ByteData(8);

  void add(int word) => _words.add(word & 0xFFFFFFFF);

  void addFloat(double value) {
    _bits.setFloat32(0, value, Endian.little);
    _words.add(_bits.getUint32(0, Endian.little));
  }

  void addDouble(double value) {
    _bits.setFloat64(0, value, Endian.little);
    _words
      ..add(_bits.getUint32(0, Endian.little))
      ..add(_bits.getUint32(4, Endian.little));
  }

  int get length => _words.length;

  /// The words in native memory, for [use]; freed when it returns.
  T native<T>(T Function(Pointer<Uint32> words, int count) use) {
    final out = calloc<Uint32>(_words.isEmpty ? 1 : _words.length);
    try {
      for (var i = 0; i < _words.length; i++) {
        out[i] = _words[i];
      }
      return use(out, _words.length);
    } finally {
      calloc.free(out);
    }
  }

  @override
  String toString() => _words.join(',');
}

/// A slice of a buffer a draw reads.
typedef _Slice = ({_Buffer buffer, int offset, int length});

/// What a render pass and a render bundle record alike on the wgpu device:
/// the rasteriser state and the bindings accumulated, and a pipeline and
/// bind groups resolved at each draw, as the browser's WebGPU backend does.
/// [_WgpuPass] opens its attachments at once and submits; [_WgpuBundle]
/// (since 1.0.0-rc.4) names the attachments it will be replayed against and
/// is finished into a native bundle.
abstract base class _WgpuRecorder extends PassEncoder {
  _WgpuRecorder._pass(this._device, RenderPassDescriptor descriptor)
    : _viewMask = descriptor.viewMask ?? 0,
      _viewTransforms = descriptor.viewTransforms {
    // A multiview pass draws views 0 to n-1 into the first n layers of each
    // attachment: what wgpu draws without `SELECTIVE_MULTIVIEW`, which Metal
    // does not offer.
    final layers = _viewMask.bitLength;
    if (_viewMask != 0 && _viewMask != (1 << layers) - 1) {
      throw UnsupportedCapabilityException(
        DeviceFeature.multiview,
        backend: wgpuDrawingBackendName,
        reason:
            'wgpu draws the views of one pass from view 0 up without a gap, '
            'and the mask 0x${_viewMask.toRadixString(16)} leaves one',
      );
    }
    _viewCount = layers;
    void checkLayers(TextureHandle texture) {
      if (layers > texture.depthOrArrayLayers) {
        throw ArgumentError(
          'beginRenderPass: a pass of $layers views draws into $layers layers '
          'of each attachment, and one has ${texture.depthOrArrayLayers}',
        );
      }
    }

    final views = <Pointer<Void>>[];
    final words = _Words();
    var width = 0;
    var height = 0;
    words.add(descriptor.colors.length);
    for (final color in descriptor.colors) {
      debugCheckLive(color.texture, 'beginRenderPass');
      final image = color.texture.backend as _Image;
      final layer =
          image.descriptor.dimension == TextureDimension.cube ||
              image.descriptor.dimension == TextureDimension.cubeArray
          ? color.layer * 6 + color.face
          : color.layer;
      if (layers > 0) checkLayers(color.texture);
      views.add(
        layers > 0
            ? _device._layersView(image, color.mipLevel, layers)
            : _device._attachmentView(image, color.mipLevel, layer),
      );
      final at = views.length - 1;
      _sampleCount = color.texture.sampleCount;
      var resolveAt = 0xFFFFFFFF;
      if (color.resolveTexture case final resolve?) {
        debugCheckLive(resolve, 'beginRenderPass');
        if (color.texture.sampleCount <= 1 ||
            resolve.sampleCount != 1 ||
            resolve.format != color.texture.format ||
            resolve.width !=
                math.max(1, image.descriptor.width >> color.mipLevel) ||
            resolve.height !=
                math.max(1, image.descriptor.height >> color.mipLevel)) {
          throw ArgumentError(
            'beginRenderPass: a resolve target is single-sampled, of the '
            'multisampled attachment\'s format and size',
          );
        }
        // A multiview pass resolves every view into its layer: the resolve
        // target is attached as the same run of layers as the samples.
        if (layers > 0) checkLayers(resolve);
        views.add(
          layers > 0
              ? _device._layersView(resolve.backend as _Image, 0, layers)
              : _device._attachmentView(resolve.backend as _Image, 0, 0),
        );
        resolveAt = views.length - 1;
      }
      _colorFormats.add(image.wgpuFormat);
      _blends.add(null);
      _masks.add(ColorWriteMask.all);
      width = math.max(1, image.descriptor.width >> color.mipLevel);
      height = math.max(1, image.descriptor.height >> color.mipLevel);
      final clear = (color.clearValue ?? ClearColor.transparentBlack).channels;
      words
        ..add(at)
        ..add(resolveAt)
        ..add(wgpuLoadOp(color.loadAction))
        ..add(wgpuStoreOp(color.storeAction));
      for (final channel in clear) {
        words.addDouble(channel.toDouble());
      }
      words.add(0xFFFFFFFF);
    }
    final depth = descriptor.depth;
    if (depth == null) {
      words.add(0);
    } else {
      debugCheckLive(depth.texture, 'beginRenderPass');
      final image = depth.texture.backend as _Image;
      final layer = image.descriptor.dimension == TextureDimension.cube
          ? depth.layer * 6 + depth.face
          : depth.layer;
      if (layers > 0) checkLayers(depth.texture);
      views.add(
        layers > 0
            ? _device._layersView(image, depth.mipLevel, layers)
            : _device._attachmentView(image, depth.mipLevel, layer),
      );
      _depthFormat = image.wgpuFormat;
      _hasDepthAspect = image.hasDepth;
      _hasStencilAspect = image.hasStencil;
      _depthReadOnly = depth.depthReadOnly || !image.hasDepth;
      _stencilReadOnly = depth.stencilReadOnly || !image.hasStencil;
      if (descriptor.colors.isEmpty) {
        _sampleCount = depth.texture.sampleCount;
        width = math.max(1, image.descriptor.width >> depth.mipLevel);
        height = math.max(1, image.descriptor.height >> depth.mipLevel);
      }
      final depthWritable = image.hasDepth && !depth.depthReadOnly;
      final stencilWritable = image.hasStencil && !depth.stencilReadOnly;
      words
        ..add(1)
        ..add(views.length - 1)
        ..add(depthWritable ? wgpuLoadOp(depth.loadAction) : WgpuOp.undefined)
        ..add(depthWritable ? WgpuOp.store : WgpuOp.undefined)
        ..addFloat(depth.clearValue)
        ..add(image.hasDepth && depth.depthReadOnly ? 1 : 0)
        ..add(
          stencilWritable
              ? wgpuLoadOp(depth.stencilLoadAction)
              : WgpuOp.undefined,
        )
        ..add(
          stencilWritable
              ? wgpuStoreOp(depth.stencilStoreAction)
              : WgpuOp.undefined,
        )
        ..add(StencilState.narrowReference(depth.stencilClearValue))
        ..add(image.hasStencil && depth.stencilReadOnly ? 1 : 0);
    }
    // The views the pass draws at once, nought for one (ABI 6).
    words.add(_viewMask);
    _width = width;
    _height = height;
    // Each view's matrix, end to end, where the wrapped vertex stages read
    // them: written once for the pass.
    final transforms = _viewTransforms;
    if (transforms != null) {
      _transformSlice = _device._uniforms.write(
        ByteData.sublistView(
          Float32List.fromList(<double>[
            for (final matrix in transforms) ...matrix,
          ]),
        ),
      );
    }
    final viewArray = calloc<Pointer<Void>>(views.isEmpty ? 1 : views.length);
    try {
      for (var i = 0; i < views.length; i++) {
        viewArray[i] = views[i];
      }
      final writes = descriptor.timestampWrites;
      final occlusion = descriptor.occlusionQuerySet;
      _occlusion = occlusion;
      _pass = words.native(
        (Pointer<Uint32> at, int count) => d.f3d_wgpu_render_begin_queried(
          _device._live,
          at,
          count,
          viewArray,
          views.length,
          writes == null
              ? nullptr
              : (writes.querySet.backend as _Queries).pointer,
          writes?.beginningOfPassIndex ?? 0xFFFFFFFF,
          writes?.endOfPassIndex ?? 0xFFFFFFFF,
          occlusion == null ? nullptr : (occlusion.backend as _Queries).pointer,
        ),
      );
    } finally {
      calloc.free(viewArray);
    }
    if (_pass == nullptr) {
      throw _device._refuseResource('beginRenderPass', _device._takeError());
    }
  }

  /// A bundle recording for the attachments [descriptor] names: nothing is
  /// opened, and what is recorded is kept until [_WgpuBundle.finish].
  _WgpuRecorder._bundle(this._device, RenderBundleDescriptor descriptor)
    : _viewMask = 0,
      _viewTransforms = null {
    _viewCount = 0;
    _width = 0;
    _height = 0;
    _sampleCount = descriptor.sampleCount;
    for (final format in descriptor.colorFormats) {
      final native = wgpuTextureFormat(format);
      if (native == null) {
        throw ArgumentError.value(
          format,
          'colorFormats',
          'is not a colour attachment format here',
        );
      }
      _colorFormats.add(native);
      _blends.add(null);
      _masks.add(ColorWriteMask.all);
    }
    final depth = descriptor.depthStencilFormat;
    var depthFormat = 0;
    if (depth != null) {
      depthFormat =
          wgpuTextureFormat(depth) ??
          (throw ArgumentError.value(
            depth,
            'depthStencilFormat',
            'is not a depth format here',
          ));
      _depthFormat = depthFormat;
      _hasStencilAspect =
          depth == TextureFormat.s8UInt ||
          depth == TextureFormat.d24UnormS8Uint ||
          depth == TextureFormat.d32FloatS8UInt;
      _hasDepthAspect = depth != TextureFormat.s8UInt;
      _depthReadOnly = !_hasDepthAspect;
      _stencilReadOnly = !_hasStencilAspect;
    }
    final formats = calloc<Uint32>(math.max(1, _colorFormats.length));
    try {
      for (var i = 0; i < _colorFormats.length; i++) {
        formats[i] = _colorFormats[i];
      }
      _pass = d.f3d_wgpu_bundle_begin(
        _device._live,
        formats,
        _colorFormats.length,
        depthFormat,
        _sampleCount,
        0,
        0,
      );
    } finally {
      calloc.free(formats);
    }
    if (_pass == nullptr) {
      throw _device._refuseResource(
        'createRenderBundleEncoder',
        _device._takeError(),
      );
    }
  }

  final WgpuDevice _device;
  late final Pointer<d.F3dWgpuRender> _pass;

  /// `RenderPassDescriptor.occlusionQuerySet`: null for a pass opened
  /// without one, and for a bundle.
  QuerySet? _occlusion;

  /// Whether this records a bundle, which refuses what belongs to a pass.
  bool get _isBundle => false;

  /// The views the pass draws at once, a bit each; nought for one.
  final int _viewMask;

  /// How many: the layers of each attachment it draws into.
  late final int _viewCount;

  /// `RenderPassDescriptor.viewTransforms`, and where the pass wrote them.
  final List<Float32List>? _viewTransforms;
  (_Buffer, int)? _transformSlice;

  /// Each pipeline's bind groups as this pass binds them: its own, and
  /// where the pass places its views through their matrices, empty groups
  /// up to [wgslViewTransformsGroup] and that group holding the matrices.
  final Map<_Pipeline, List<List<_Bound>>> _groupLists =
      <_Pipeline, List<List<_Bound>>>{};

  /// Each pipeline's blocks bound at a fixed offset, by group
  /// ([_staticOf]).
  final Map<_Pipeline, List<Set<int>>> _staticLists =
      <_Pipeline, List<Set<int>>>{};

  /// The bind groups made for one draw alone, released when the pass is
  /// submitted ([_groupFor]).
  final List<Pointer<Void>> _drawGroups = <Pointer<Void>>[];

  List<List<_Bound>> _groupsOf(_Pipeline pipeline) =>
      _groupLists[pipeline] ??= _viewTransforms == null
      ? pipeline.groups
      : <List<_Bound>>[
          ...pipeline.groups,
          for (var g = pipeline.groups.length; g < wgslViewTransformsGroup; g++)
            const <_Bound>[],
          <_Bound>[
            _Bound.block(
              WebGpuBlock(
                name: wgslViewTransformsName,
                group: wgslViewTransformsGroup,
                binding: 0,
                sizeInBytes: 64 * _viewCount,
                members: const <WebGpuBlockMember>[],
              ),
              WgpuStage.vertex,
              bindable: true,
            ),
          ],
        ];
  late final int _width;
  late final int _height;

  final List<int> _colorFormats = <int>[];

  /// Samples per texel of every attachment: one, or four when multisampled.
  int _sampleCount = 1;
  bool _alphaToCoverage = false;
  int? _depthFormat;
  bool _hasDepthAspect = false;
  bool _hasStencilAspect = false;
  bool _depthReadOnly = true;
  bool _stencilReadOnly = true;
  bool _submitted = false;

  // The accumulated state.
  _Pipeline? _pipeline;
  PipelineHandle? _handle;
  PrimitiveType _primitive = PrimitiveType.triangle;
  CullMode _cull = CullMode.none;
  WindingOrder _winding = WindingOrder.counterClockwise;
  CompareFunction _depthCompare = CompareFunction.always;
  bool _depthWrite = true;
  DepthBias _depthBias = DepthBias.none;
  bool _unclippedDepth = false;
  StencilState? _stencilFront;
  StencilState? _stencilBack;
  final List<BlendState?> _blends = <BlendState?>[];
  final List<ColorWriteMask> _masks = <ColorWriteMask>[];

  // The bindings.
  final Map<int, _Slice> _vertexBuffers = <int, _Slice>{};
  int _vertexCount = 0;
  _Slice? _indexBuffer;
  IndexType _indexType = IndexType.int32;
  int _indexCount = 0;
  final Map<int, Map<int, (_Buffer, int)>> _blocks =
      <int, Map<int, (_Buffer, int)>>{};
  final Map<int, Map<int, Pointer<Void>>> _views =
      <int, Map<int, Pointer<Void>>>{};
  final Map<int, Map<int, Pointer<Void>>> _samplers =
      <int, Map<int, Pointer<Void>>>{};

  /// What the storage bindings of the render stages were handed, by group
  /// and binding: a buffer's slice, or a view of a level of an image.
  final Map<int, Map<int, Object>> _storage = <int, Map<int, Object>>{};

  /// What the pass last set, so a run of draws in one state sets it once.
  Pointer<d.F3dWgpuPipeline> _setPipeline = nullptr;

  DeviceFeatures get _features => _device.features;
  String get _backend => _device.backendName;

  void _open() {
    if (_submitted) {
      throw StateError(
        _isBundle
            ? 'this bundle was finished; record a new one'
            : 'this render pass was submitted; record a new one',
      );
    }
  }

  // ------------------------------------------------------------- the state

  @override
  void setViewport(PassViewport viewport) {
    _open();
    viewport.checkFeatures(_features, backend: _backend);
    d.f3d_wgpu_render_viewport(
      _pass,
      viewport.x,
      viewport.y,
      viewport.width,
      viewport.height,
      viewport.minDepth,
      viewport.maxDepth,
    );
  }

  @override
  void setScissor(ScreenRect rect) {
    _open();
    final x = rect.x.clamp(0, _width);
    final y = rect.y.clamp(0, _height);
    final right = (rect.x + rect.width).clamp(x, _width);
    final bottom = (rect.y + rect.height).clamp(y, _height);
    d.f3d_wgpu_render_scissor(_pass, x, y, right - x, bottom - y);
  }

  @override
  void setPrimitiveType(PrimitiveType type) {
    type.checkFeatures(_features, backend: _backend);
    _primitive = type;
  }

  /// Fill only: webgpu.h has no polygon mode.
  @override
  void setPolygonMode(PolygonMode mode) {
    if (mode == PolygonMode.fill) return;
    throw const UnsupportedCapabilityException(
      DeviceFeature.wireframe,
      backend: wgpuDrawingBackendName,
      reason: 'webgpu.h has no polygon fill mode',
    );
  }

  @override
  void setCullMode(CullMode mode) => _cull = mode;

  @override
  void setWindingOrder(WindingOrder order) => _winding = order;

  @override
  void setDepthWrite({required bool enabled}) => _depthWrite = enabled;

  @override
  void setDepthCompare(CompareFunction compare) => _depthCompare = compare;

  @override
  void setStencil(StencilState front, {StencilState? back}) {
    StencilState.checkFaces(front, back, _features, backend: _backend);
    _stencilFront = front;
    _stencilBack = back ?? front;
  }

  @override
  void setStencilReference(int value) {
    _open();
    d.f3d_wgpu_render_stencil_reference(
      _pass,
      StencilState.narrowReference(value),
    );
  }

  void _checkAttachment(int attachment) {
    if (attachment < 0 || attachment >= _blends.length) {
      throw ArgumentError.value(
        attachment,
        'attachment',
        'is not one of this pass\'s ${_blends.length} colour attachments',
      );
    }
  }

  @override
  void setBlend(BlendState? state, {int attachment = 0}) {
    _checkAttachment(attachment);
    if (state != null) {
      if (state.usesBlendAlpha) {
        _features.require(
          DeviceFeature.blendConstantAlpha,
          backend: _backend,
          reason:
              'webgpu.h cannot form the constant\'s alpha in the colour '
              'equation',
        );
      }
      if (state.usesDualSource) {
        _features.require(DeviceFeature.dualSourceBlending, backend: _backend);
      }
      if (state.usesMinMax) {
        _features.require(DeviceFeature.minMaxBlend, backend: _backend);
      }
      state.checkFeatures(_features, backend: _backend);
    }
    _blends[attachment] = state;
  }

  /// Part of the pipeline in webgpu.h, and only where the pass multisamples:
  /// a pass of one sample draws as if it were off.
  @override
  void setAlphaToCoverage({required bool enabled}) =>
      _alphaToCoverage = enabled;

  @override
  void setBlendColor(LinearColor color) {
    _open();
    _features.require(DeviceFeature.blendConstant, backend: _backend);
    d.f3d_wgpu_render_blend_constant(_pass, color.r, color.g, color.b, color.a);
  }

  @override
  void setDepthBias(DepthBias bias) {
    bias.checkFeatures(_features, backend: _backend);
    _depthBias = bias;
  }

  @override
  void setColorWriteMask(ColorWriteMask mask, {int attachment = 0}) {
    _features.require(DeviceFeature.colorWriteMask, backend: _backend);
    _checkAttachment(attachment);
    _masks[attachment] = mask;
  }

  @override
  void setDepthClamp({required bool enabled}) {
    _features.require(DeviceFeature.depthClamp, backend: _backend);
    _unclippedDepth = enabled;
  }

  // ---------------------------------------------------------- the bindings

  @override
  void bindPipeline(PipelineHandle pipeline) {
    _open();
    debugCheckLive(pipeline, 'bindPipeline');
    _pipeline = pipeline.backend as _Pipeline;
    _handle = pipeline;
    _forgetBindings();
  }

  @override
  void bindVertexBuffer(
    GeometryBuffer buffer,
    int vertexCount, {
    int slot = 0,
  }) {
    debugCheckLive(buffer, 'bindVertexBuffer');
    _vertexBuffers[slot] = (
      buffer: buffer.backend as _Buffer,
      offset: buffer.offsetInBytes,
      length: buffer.lengthInBytes,
    );
    if (slot == 0) _vertexCount = vertexCount;
  }

  @override
  void bindVertexData(ByteData bytes, int vertexCount, {int slot = 0}) {
    final (buffer, offset) = _device._vertices.write(bytes);
    _vertexBuffers[slot] = (
      buffer: buffer,
      offset: offset,
      length: bytes.lengthInBytes,
    );
    if (slot == 0) _vertexCount = vertexCount;
  }

  @override
  void bindIndexBuffer(GeometryBuffer buffer, IndexType type, int indexCount) {
    debugCheckLive(buffer, 'bindIndexBuffer');
    type.checkFeatures(_features, backend: _backend);
    _indexBuffer = (
      buffer: buffer.backend as _Buffer,
      offset: buffer.offsetInBytes,
      length: buffer.lengthInBytes,
    );
    _indexType = type;
    _indexCount = indexCount;
  }

  @override
  void bindIndexData(ByteData bytes, IndexType type, int indexCount) {
    type.checkFeatures(_features, backend: _backend);
    final (buffer, offset) = _device._indices.write(bytes);
    _indexBuffer = (
      buffer: buffer,
      offset: offset,
      length: bytes.lengthInBytes,
    );
    _indexType = type;
    _indexCount = indexCount;
  }

  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) {
    if (!shader.mayBindBlock(blockName)) return false;
    final block = (shader.backend as _Stage).blockNamed(blockName);
    if (block == null) return false;
    final data = Float32List((block.sizeInBytes + 3) ~/ 4);
    for (final MapEntry(:key, :value) in members.entries) {
      final member = block.member(key);
      if (member == null) {
        throw StateError(
          'uniform block "${block.name}" has no member "$key". It has: '
          '${block.members.map((WebGpuBlockMember m) => m.name).join(', ')}. '
          'The engine and the shader disagree about this block',
        );
      }
      final at = member.offsetInBytes ~/ 4;
      if (at + value.length > data.length) {
        throw StateError(
          'uniform block "$blockName" member "$key" wants ${value.length} '
          'floats at offset $at, past the block\'s ${data.length}. std140 '
          'pads array elements to sixteen bytes',
        );
      }
      data.setRange(at, at + value.length, value);
    }
    _land(block, ByteData.sublistView(data));
    return true;
  }

  @override
  bool bindUniformBytes(ShaderHandle shader, String blockName, ByteData bytes) {
    _features.require(DeviceFeature.uniformBytes, backend: _backend);
    if (!shader.mayBindBlock(blockName)) return false;
    final block = (shader.backend as _Stage).blockNamed(blockName);
    if (block == null) return false;
    if (bytes.lengthInBytes > block.sizeInBytes) {
      throw ArgumentError.value(
        bytes.lengthInBytes,
        'bytes',
        'is longer than the ${block.sizeInBytes}-byte block "$blockName"',
      );
    }
    final padded = Uint8List(block.sizeInBytes)
      ..setRange(
        0,
        bytes.lengthInBytes,
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    _land(block, ByteData.sublistView(padded));
    return true;
  }

  void _land(WebGpuBlock block, ByteData data) {
    (_blocks[block.group] ??= <int, (_Buffer, int)>{})[block.binding] = _device
        ._uniforms
        .write(block.isPacked ? _packed(block, data) : data);
  }

  /// The whole binding a packed block of a material's own shares with the
  /// others (`packWgslMaterialBlocks`): [data] laid in at the block's place,
  /// beside what the others were last filled with, so binding the blocks
  /// one at a time by name fills the one buffer the stage reads.
  ByteData _packed(WebGpuBlock block, ByteData data) {
    final key = block.group << 16 | block.binding;
    final whole = switch (_packs[key]) {
      final Uint8List kept when kept.length == block.bindingSizeInBytes => kept,
      _ => _packs[key] = Uint8List(block.bindingSizeInBytes),
    };
    whole.setRange(
      block.offsetInBinding,
      block.offsetInBinding + data.lengthInBytes,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    return ByteData.sublistView(whole);
  }

  /// The packs of a material's own blocks being filled, by
  /// `group << 16 | binding`; emptied with the bindings.
  final Map<int, Uint8List> _packs = <int, Uint8List>{};

  @override
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  }) {
    debugCheckLive(texture, 'bindTexture');
    sampler?.checkFeatures(_features, backend: _backend);
    if (!shader.mayBindSampler(slot)) return false;
    final declared = (shader.backend as _Stage).samplerNamed(slot);
    if (declared == null) return false;
    final options = sampler ?? SamplerDescriptor.linearRepeat;
    if ((options.compare != null) != declared.comparison) {
      throw ArgumentError.value(
        options,
        'sampler',
        declared.comparison
            ? '"$slot" is a comparison slot; pass a sampler with a compare '
                  'function'
            : '"$slot" is an ordinary sampler slot and takes no compare '
                  'function',
      );
    }
    if (texture.sampleCount != 1) {
      throw ArgumentError.value(
        texture,
        'texture',
        'the "$slot" slot was handed a multisampled texture; sample the '
            'texture it resolves into',
      );
    }
    final image = texture.backend as _Image;
    (_views[declared.group] ??=
        <int, Pointer<Void>>{})[declared.textureBinding] = _device._sampledView(
      image,
    );
    (_samplers[declared.group] ??=
        <int, Pointer<Void>>{})[declared.samplerBinding] = _device._samplerFor(
      options,
    );
    return true;
  }

  /// The block read from [buffer]'s range: the buffer goes into the block's
  /// slot and [offsetInBytes] rides on the bind group as its dynamic
  /// offset, which is why it is a multiple of the uniform alignment.
  @override
  bool bindUniformBuffer(
    ShaderHandle shader,
    String blockName,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _features.require(DeviceFeature.uniformBuffers, backend: _backend);
    debugCheckLive(buffer, 'bindUniformBuffer');
    if (!buffer.usage.contains(BufferUsage.uniform)) {
      throw ArgumentError.value(
        buffer.usage,
        'buffer',
        'was not made with BufferUsage.uniform',
      );
    }
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    if (offsetInBytes < 0 ||
        size < 0 ||
        offsetInBytes + size > buffer.lengthInBytes) {
      throw RangeError(
        '$size bytes from $offsetInBytes do not lie inside a '
        '${buffer.lengthInBytes}-byte buffer',
      );
    }
    final alignment = _device.limits.minUniformBufferOffsetAlignment;
    if (offsetInBytes % alignment != 0) {
      throw ArgumentError.value(
        offsetInBytes,
        'offsetInBytes',
        'is not a multiple of minUniformBufferOffsetAlignment ($alignment)',
      );
    }
    if (!shader.mayBindBlock(blockName)) return false;
    final block = (shader.backend as _Stage).blockNamed(blockName);
    if (block == null) return false;
    if (block.isPacked) {
      throw ArgumentError.value(
        blockName,
        'blockName',
        "shares one binding with the material's other blocks on wgpu; "
            'fill it with bindUniformBytes',
      );
    }
    if (size < block.sizeInBytes ||
        offsetInBytes + block.sizeInBytes > buffer.lengthInBytes) {
      throw ArgumentError.value(
        size,
        'sizeInBytes',
        'does not cover the ${block.sizeInBytes}-byte block "$blockName"',
      );
    }
    (_blocks[block.group] ??= <int, (_Buffer, int)>{})[block.binding] = (
      buffer.backend as _Buffer,
      offsetInBytes,
    );
    return true;
  }

  /// A range of [buffer] as the storage binding [name] of a render stage —
  /// since 1.0.0-rc.4, from the stage's own reflection
  /// (`WebGpuStage.storage`): false for a name it does not declare, or a
  /// storage texture by that name.
  @override
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open();
    _features.require(DeviceFeature.renderStageStorage, backend: _backend);
    debugCheckLive(buffer, 'bindStorageBuffer');
    final size = checkStorageBinding(
      buffer,
      _device.limits,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
    final declared = (shader.backend as _Stage).storageNamed(name);
    if (declared == null || declared.isTexture) return false;
    (_storage[declared.group] ??= <int, Object>{})[declared.binding] = (
      buffer: buffer.backend as _Buffer,
      offset: offsetInBytes,
      length: sizeInBytes == null ? 0 : size,
    );
    return true;
  }

  /// Level [mipLevel] of [texture] as the storage texture [name] of a
  /// render stage — since 1.0.0-rc.4; its format and access are the ones the
  /// stage declares.
  @override
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) {
    _open();
    _features.require(DeviceFeature.renderStageStorage, backend: _backend);
    if (access == StorageTextureAccess.readWrite) {
      _features.require(
        DeviceFeature.readWriteStorageTextures,
        backend: _backend,
      );
    }
    debugCheckLive(texture, 'bindStorageTexture');
    if (!texture.usage.contains(TextureUsage.storage)) {
      throw ArgumentError.value(
        texture.usage,
        'texture',
        'a storage texture is made with TextureUsage.storage',
      );
    }
    if (mipLevel < 0 || mipLevel >= texture.mipLevelCount) {
      throw RangeError.range(
        mipLevel,
        0,
        texture.mipLevelCount - 1,
        'mipLevel',
      );
    }
    final declared = (shader.backend as _Stage).storageNamed(name);
    if (declared == null || !declared.isTexture) return false;
    if (declared.textureFormat != texture.format || declared.access != access) {
      throw ArgumentError.value(
        texture,
        'texture',
        'the stage declares "$name" as ${declared.textureFormat?.name} with '
            '${declared.access.name} access, and was handed '
            '${texture.format.name} with ${access.name}',
      );
    }
    (_storage[declared.group] ??= <int, Object>{})[declared.binding] = _device
        ._kernelView(texture.backend as _Image, mipLevel);
    return true;
  }

  @override
  void clearBindings() => _forgetBindings();

  void _forgetBindings() {
    _vertexBuffers.clear();
    _vertexCount = 0;
    _indexBuffer = null;
    _indexCount = 0;
    _blocks.clear();
    _packs.clear();
    _views.clear();
    _samplers.clear();
    _storage.clear();
  }

  // ------------------------------------------------------------- the draws

  @override
  void draw({int instanceCount = 1, int firstIndex = 0, int? indexCount}) {
    _open();
    if (_indexBuffer == null) {
      final count = indexCount ?? _vertexCount - firstIndex;
      if (count <= 0 || instanceCount <= 0) return;
      if (!_prepare()) return;
      d.f3d_wgpu_render_draw(_pass, count, instanceCount, firstIndex, 0);
      return;
    }
    drawIndexed(
      IndexedDraw(
        indexCount: indexCount,
        firstIndex: firstIndex,
        instanceCount: instanceCount,
      ),
    );
  }

  @override
  void drawIndexed(IndexedDraw draw) {
    _open();
    draw.checkFeatures(_features, backend: _backend);
    if (draw.usesBaseVertexOrInstance) {
      _features.require(
        DeviceFeature.baseVertexBaseInstance,
        backend: _backend,
      );
    }
    final window = indexWindow(
      _indexCount,
      firstIndex: draw.firstIndex,
      indexCount: draw.indexCount,
    );
    if (draw.instanceCount <= 0 || window.count <= 0) return;
    final indices = _indexBuffer;
    if (indices == null) {
      throw StateError(
        'an indexed draw with no index buffer bound; drawNonIndexed draws '
        'without one',
      );
    }
    if (!_prepare()) return;
    d.f3d_wgpu_render_index_buffer(
      _pass,
      indices.buffer.pointer,
      wgpuIndexFormat(_indexType),
      indices.offset,
      indices.length - indices.length % wgpuIndexSize(_indexType),
    );
    d.f3d_wgpu_render_draw_indexed(
      _pass,
      window.count,
      draw.instanceCount,
      window.first,
      draw.baseVertex,
      draw.firstInstance,
    );
  }

  /// An indexed draw whose twenty bytes of counts [arguments] holds, against
  /// the bound index buffer; wgpu reads them when the pass runs.
  @override
  void drawIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) {
    _open();
    _features.require(DeviceFeature.indirectDraw, backend: _backend);
    debugCheckLive(arguments, 'drawIndirect');
    if (!arguments.usage.contains(BufferUsage.indirect)) {
      throw ArgumentError.value(
        arguments.usage,
        'arguments',
        'an indirect buffer is made with BufferUsage.indirect',
      );
    }
    if (offsetInBytes % 4 != 0 ||
        offsetInBytes < 0 ||
        offsetInBytes + 20 > arguments.lengthInBytes) {
      throw RangeError(
        'twenty bytes from $offsetInBytes, a multiple of 4, do not lie inside '
        'a ${arguments.lengthInBytes}-byte buffer',
      );
    }
    final indices = _indexBuffer;
    if (indices == null) {
      throw StateError(
        'an indirect draw is indexed, and no index buffer is bound',
      );
    }
    if (!_prepare()) return;
    d.f3d_wgpu_render_index_buffer(
      _pass,
      indices.buffer.pointer,
      wgpuIndexFormat(_indexType),
      indices.offset,
      indices.length - indices.length % wgpuIndexSize(_indexType),
    );
    d.f3d_wgpu_render_draw_indirect(
      _pass,
      (arguments.backend as _Buffer).pointer,
      offsetInBytes,
      1,
    );
  }

  /// [drawCount] indexed draws of twenty bytes each from [offsetInBytes] of
  /// [arguments], in one call — since 1.0.0-rc.3. A [countBuffer] is read by
  /// the GPU where the adapter has the native count (Direct3D 12, Vulkan
  /// 1.2); elsewhere (Metal) its value is read when the call is recorded,
  /// which is what it holds when the pass runs, since nothing in a render
  /// pass on this device writes a buffer.
  @override
  void multiDrawIndirect(
    StorageBuffer arguments,
    int drawCount, {
    int offsetInBytes = 0,
    StorageBuffer? countBuffer,
    int countOffsetInBytes = 0,
  }) {
    _open();
    _features.require(DeviceFeature.multiDrawIndirect, backend: _backend);
    void check(StorageBuffer buffer, int offset, int length, String what) {
      debugCheckLive(buffer, 'multiDrawIndirect');
      if (!buffer.usage.contains(BufferUsage.indirect)) {
        throw ArgumentError.value(
          buffer.usage,
          what,
          'an indirect buffer is made with BufferUsage.indirect',
        );
      }
      if (offset % 4 != 0 ||
          offset < 0 ||
          offset + length > buffer.lengthInBytes) {
        throw RangeError(
          '$length bytes of $what from $offset, a multiple of 4, do not lie '
          'inside a ${buffer.lengthInBytes}-byte buffer',
        );
      }
    }

    if (drawCount < 0) {
      throw ArgumentError.value(drawCount, 'drawCount', 'is negative');
    }
    check(arguments, offsetInBytes, drawCount * 20, 'arguments');
    if (countBuffer != null && _isBundle) {
      throw StateError(
        'a bundle cannot record a multi-draw with a count buffer; replay it '
        'in the pass instead',
      );
    }
    if (countBuffer != null) {
      check(countBuffer, countOffsetInBytes, 4, 'countBuffer');
    }
    final indices = _indexBuffer;
    if (indices == null) {
      throw StateError(
        'an indirect draw is indexed, and no index buffer is bound',
      );
    }
    final counted = countBuffer?.backend as _Buffer?;
    final draws = counted == null || _device._gpuDrawCount
        ? drawCount
        : math.min(drawCount, _device._readCount(counted, countOffsetInBytes));
    if (draws == 0 || !_prepare()) return;
    d.f3d_wgpu_render_index_buffer(
      _pass,
      indices.buffer.pointer,
      wgpuIndexFormat(_indexType),
      indices.offset,
      indices.length - indices.length % wgpuIndexSize(_indexType),
    );
    d.f3d_wgpu_render_multi_draw_indirect(
      _pass,
      (arguments.backend as _Buffer).pointer,
      offsetInBytes,
      draws,
      counted != null && _device._gpuDrawCount ? counted.pointer : nullptr,
      countOffsetInBytes,
    );
  }

  /// One [drawIndexed] per entry, as the contract allows.
  @override
  void multiDraw(List<IndexedDraw> draws) {
    for (final entry in draws) {
      entry.checkFeatures(_features, backend: _backend);
    }
    _features.require(DeviceFeature.multiDraw, backend: _backend);
    for (final draw in draws) {
      drawIndexed(draw);
    }
  }

  @override
  void drawNonIndexed({
    required int vertexCount,
    int firstVertex = 0,
    int instanceCount = 1,
    int firstInstance = 0,
  }) {
    _open();
    _features.require(DeviceFeature.nonIndexedDraw, backend: _backend);
    if (firstInstance != 0) {
      _features.require(
        DeviceFeature.baseVertexBaseInstance,
        backend: _backend,
      );
    }
    if (vertexCount <= 0 || instanceCount <= 0) return;
    if (!_prepare()) return;
    d.f3d_wgpu_render_draw(
      _pass,
      vertexCount,
      instanceCount,
      firstVertex,
      firstInstance,
    );
  }

  /// The pipeline, the bind groups and the vertex buffers this draw's state
  /// resolves to, set on the pass; false, with nothing set, when the
  /// pipeline is refused and the draw is skipped.
  bool _prepare() {
    final pipeline = _pipeline;
    final handle = _handle;
    if (pipeline == null || handle == null) {
      throw StateError('a draw with no pipeline bound');
    }
    final refusals = _device.pipelineRefusals;
    if (refusals.isRefused(handle)) return false;
    final built = _built(pipeline, handle);
    if (built == null) return false;
    if (built != _setPipeline) {
      d.f3d_wgpu_render_pipeline(_pass, built);
      _setPipeline = built;
    }
    final groups = _groupsOf(pipeline);
    for (var group = 0; group < groups.length; group++) {
      final (bindGroup, offsets) = _groupFor(pipeline, groups, built, group);
      if (bindGroup == nullptr) return false;
      final dynamic = calloc<Uint32>(offsets.isEmpty ? 1 : offsets.length);
      try {
        for (var i = 0; i < offsets.length; i++) {
          dynamic[i] = offsets[i];
        }
        d.f3d_wgpu_render_bind_group(
          _pass,
          group,
          bindGroup,
          dynamic,
          offsets.length,
        );
      } finally {
        calloc.free(dynamic);
      }
    }
    for (final MapEntry(key: slot, value: slice) in _vertexBuffers.entries) {
      if (slot >= pipeline.buffers.length) continue;
      d.f3d_wgpu_render_vertex_buffer(
        _pass,
        slot,
        slice.buffer.pointer,
        slice.offset,
        slice.length,
      );
    }
    return true;
  }

  /// The native pipeline for [pipeline] in this draw's state, built the
  /// first time the state is asked for; null, with the refusal reported,
  /// when a module or the pipeline will not build.
  Pointer<d.F3dWgpuPipeline>? _built(
    _Pipeline pipeline,
    PipelineHandle handle,
  ) {
    final words = _pipelineWords(pipeline);
    final key = words.toString();
    final kept = pipeline.built[key];
    if (kept != null) return kept;
    final refusals = _device.pipelineRefusals;
    final placed = _viewTransforms != null;
    if (placed && pipeline.groups.length > wgslViewTransformsGroup) {
      refusals.report(
        handle,
        PipelineRefusedException(
          pipeline: pipeline.name,
          backend: wgpuDrawingBackendName,
          reason: PipelineRefusalReason.link,
          detail:
              'its stages bind ${pipeline.groups.length} groups, and a '
              'multiview pass reads its view transforms from group '
              '$wgslViewTransformsGroup',
        ),
        retry: false,
      );
      return null;
    }
    final vertex = placed
        ? _device._viewModuleOf(pipeline.vertex, _viewCount)
        : _device._moduleOf(pipeline.vertex);
    final fragment = _device._moduleOf(pipeline.fragment);
    final notCompiled =
        (placed
            ? pipeline.vertex.viewRefusals[_viewCount]
            : pipeline.vertex.refusal) ??
        pipeline.fragment.refusal;
    if (notCompiled != null || vertex == nullptr || fragment == nullptr) {
      refusals.report(
        handle,
        PipelineRefusedException(
          pipeline: pipeline.name,
          backend: wgpuDrawingBackendName,
          reason: PipelineRefusalReason.compile,
          detail: notCompiled ?? 'a module did not compile',
        ),
        retry: false,
      );
      return null;
    }
    final entry = webGpuEntryPoint.toNativeUtf8().cast<Uint8>();
    final error = calloc<Uint8>(1024);
    try {
      final made = words.native(
        (Pointer<Uint32> at, int count) => d.f3d_wgpu_pipeline_create(
          _device._live,
          vertex,
          entry,
          fragment,
          entry,
          at,
          count,
          error,
          1024,
        ),
      );
      if (made == nullptr) {
        refusals.report(
          handle,
          PipelineRefusedException(
            pipeline: pipeline.name,
            backend: wgpuDrawingBackendName,
            reason: PipelineRefusalReason.link,
            detail: error.cast<Utf8>().toDartString(),
          ),
        );
        return null;
      }
      return pipeline.built[key] = made;
    } finally {
      calloc
        ..free(entry)
        ..free(error);
    }
  }

  /// The blocks of each of [pipeline]'s groups this pass binds at a fixed
  /// offset: none unless the pair has more blocks than the device allows
  /// dynamic offsets for ([wgpuStaticBindings]).
  List<Set<int>> _staticOf(_Pipeline pipeline) =>
      _staticLists[pipeline] ??= wgpuStaticBindings(<List<int>>[
        for (final group in _groupsOf(pipeline))
          <int>[
            for (final bound in group)
              if (bound.block case final WebGpuBlock block) block.binding,
          ],
      ], _device._maxDynamicUniforms);

  _Words _pipelineWords(_Pipeline pipeline) {
    final groups = _groupsOf(pipeline);
    final fixed = _staticOf(pipeline);
    final words = _Words()..add(groups.length);
    for (final (index, group) in groups.indexed) {
      final entries = <List<int>>[
        for (final bound in group)
          if (bound.block case final WebGpuBlock block)
            <int>[
              block.binding,
              bound.visibility,
              WgpuBindingKind.uniform,
              if (fixed[index].contains(block.binding)) 0 else 1,
              block.bindingSizeInBytes,
            ]
          else if (bound.sampler
              case final WebGpuSampler sampler) ...<List<int>>[
            <int>[
              sampler.textureBinding,
              bound.visibility,
              WgpuBindingKind.texture,
              sampler.comparison ? WgpuSampleType.depth : WgpuSampleType.float,
              wgpuBindingDimension(sampler.dimension),
            ],
            <int>[
              sampler.samplerBinding,
              bound.visibility,
              WgpuBindingKind.sampler,
              sampler.comparison
                  ? WgpuSamplerBinding.comparison
                  : WgpuSamplerBinding.filtering,
              0,
            ],
          ] else if (bound.storage case final WebGpuStorage storage)
            storage.textureFormat == null
                ? <int>[
                    storage.binding,
                    bound.visibility,
                    WgpuBindingKind.storage,
                    storage.access == StorageTextureAccess.readOnly ? 1 : 0,
                    0,
                  ]
                : <int>[
                    storage.binding,
                    bound.visibility,
                    WgpuBindingKind.storageTexture,
                    wgpuStorageAccess(storage.access),
                    wgpuTextureFormat(storage.textureFormat!) ?? 0,
                  ],
      ];
      words.add(entries.length);
      for (final entry in entries) {
        entry.forEach(words.add);
      }
    }
    words.add(pipeline.buffers.length);
    for (final buffer in pipeline.buffers) {
      words
        ..add(buffer.stride)
        ..add(wgpuStepMode(buffer.stepMode))
        ..add(buffer.attributes.length);
      for (final (format, offset, location) in buffer.attributes) {
        words
          ..add(wgpuVertexFormat(format))
          ..add(offset)
          ..add(location);
      }
    }
    words
      ..add(wgpuTopology(_primitive))
      ..add(wgpuIsStrip(_primitive) ? wgpuIndexFormat(_indexType) : 0)
      ..add(wgpuFrontFace(_winding))
      ..add(wgpuCullMode(_cull))
      ..add(_unclippedDepth ? 1 : 0);
    final depthFormat = _depthFormat;
    if (depthFormat == null) {
      words.add(0);
    } else {
      final front = _hasStencilAspect
          ? (_stencilFront ?? StencilState.disabled)
          : StencilState.disabled;
      final back = _hasStencilAspect
          ? (_stencilBack ?? front)
          : StencilState.disabled;
      final writes = _hasDepthAspect && _depthWrite && !_depthReadOnly;
      words
        ..add(1)
        ..add(depthFormat)
        ..add(writes ? WgpuOptionalBool.yes : WgpuOptionalBool.no)
        ..add(
          _hasDepthAspect
              ? wgpuCompare(_depthCompare)
              : wgpuCompare(CompareFunction.always),
        );
      for (final face in <StencilState>[front, back]) {
        words
          ..add(wgpuCompare(face.compare))
          ..add(wgpuStencilOperation(face.failOp))
          ..add(wgpuStencilOperation(face.depthFailOp))
          ..add(wgpuStencilOperation(face.passOp));
      }
      words
        ..add(front.readMask)
        ..add(_stencilReadOnly ? 0 : front.writeMask)
        ..add(_hasDepthAspect ? _depthBias.constant : 0)
        ..addFloat(_hasDepthAspect ? _depthBias.slopeScale : 0)
        ..addFloat(_hasDepthAspect ? _depthBias.clamp : 0);
    }
    words
      ..add(_sampleCount)
      ..add(_alphaToCoverage && _sampleCount > 1 ? 1 : 0)
      ..add(_colorFormats.length);
    final outputs = pipeline.fragmentOutputs;
    for (var i = 0; i < _colorFormats.length; i++) {
      final blend = _blends[i];
      int factor(BlendOperation op, BlendFactor f) =>
          op == BlendOperation.min || op == BlendOperation.max
          ? 0x02
          : (wgpuBlendFactor(f) ??
                (throw _device._refuseResource(
                  'setBlend',
                  'webgpu.h cannot form the blend factor $f',
                )));
      words
        ..add(_colorFormats[i])
        ..add(blend == null ? 0 : 1);
      if (blend == null) {
        words
          ..add(1)
          ..add(0x02)
          ..add(0x01)
          ..add(1)
          ..add(0x02)
          ..add(0x01);
      } else {
        words
          ..add(wgpuBlendOperation(blend.colorOperation))
          ..add(factor(blend.colorOperation, blend.sourceColorFactor))
          ..add(factor(blend.colorOperation, blend.destinationColorFactor))
          ..add(wgpuBlendOperation(blend.alphaOperation))
          ..add(factor(blend.alphaOperation, blend.sourceAlphaFactor))
          ..add(factor(blend.alphaOperation, blend.destinationAlphaFactor));
      }
      words.add(outputs != null && !outputs.contains(i) ? 0 : _masks[i].bits);
    }
    // The views it draws in one pass, the pass's own mask (ABI 6).
    return words..add(_viewMask);
  }

  /// The bind group for [group] of [pipeline] as built in [built], with the
  /// dynamic offsets of its uniform blocks in binding order. A binding the
  /// pass never filled gets a neutral resource: zeros for a block, a white
  /// texel (or a zero depth) for a texture, linear and repeat for a sampler.
  ///
  /// A block bound at a fixed offset ([_staticOf]) carries this draw's
  /// offset in the group itself, so the group is this draw's alone: made
  /// for it, kept until the pass is submitted and released then, rather
  /// than cached for the life of the device a group per draw.
  (Pointer<Void>, List<int>) _groupFor(
    _Pipeline pipeline,
    List<List<_Bound>> groups,
    Pointer<d.F3dWgpuPipeline> built,
    int group,
  ) {
    final fixed = _staticOf(pipeline)[group];
    final bindings = <int>[];
    final resources = <Pointer<Void>>[];
    final offsets = <int>[];
    final sizes = <int>[];
    final dynamic = <int>[];
    for (final bound in groups[group]) {
      if (bound.block case final WebGpuBlock block) {
        final filled =
            group == wgslViewTransformsGroup &&
                block.name == wgslViewTransformsName
            ? _transformSlice
            : _blocks[group]?[block.binding];
        final buffer = filled?.$1 ?? _device._zeros;
        bindings.add(block.binding);
        resources.add(buffer.pointer.cast());
        sizes.add(block.bindingSizeInBytes);
        if (fixed.contains(block.binding)) {
          offsets.add(filled?.$2 ?? 0);
        } else {
          offsets.add(0);
          dynamic.add(filled?.$2 ?? 0);
        }
      } else if (bound.sampler case final WebGpuSampler sampler) {
        final view =
            _views[group]?[sampler.textureBinding] ??
            _device._blankView(sampler.dimension, depth: sampler.comparison);
        final object =
            _samplers[group]?[sampler.samplerBinding] ??
            _device._samplerFor(
              sampler.comparison
                  ? const SamplerDescriptor(compare: CompareFunction.less)
                  : SamplerDescriptor.linearRepeat,
            );
        bindings
          ..add(sampler.textureBinding)
          ..add(sampler.samplerBinding);
        resources
          ..add(view)
          ..add(object);
        offsets
          ..add(0)
          ..add(0);
        sizes
          ..add(0)
          ..add(0);
      } else if (bound.storage case final WebGpuStorage storage) {
        final handed = _storage[group]?[storage.binding];
        if (handed == null) {
          throw StateError(
            'a draw with the storage ${storage.isTexture ? 'texture' : 'buffer'} '
            '"${storage.name}" of ${pipeline.name} unbound',
          );
        }
        bindings.add(storage.binding);
        switch (handed) {
          case final _Slice slice:
            resources.add(slice.buffer.pointer.cast());
            offsets.add(slice.offset);
            sizes.add(slice.length);
          case final Pointer<Void> view:
            resources.add(view);
            offsets.add(0);
            sizes.add(0);
        }
      }
    }
    final key =
        '${built.address}/$group/'
        '${resources.map((Pointer<Void> p) => p.address).join(',')}/'
        '${offsets.join(',')}/${sizes.join(',')}';
    final kept = fixed.isEmpty ? _device._bindGroups[key] : null;
    if (kept != null) return (kept, dynamic);
    final n = bindings.length;
    final b = calloc<Uint32>(n < 1 ? 1 : n);
    final r = calloc<Pointer<Void>>(n < 1 ? 1 : n);
    final o = calloc<Uint64>(n < 1 ? 1 : n);
    final s = calloc<Uint64>(n < 1 ? 1 : n);
    try {
      for (var i = 0; i < n; i++) {
        b[i] = bindings[i];
        r[i] = resources[i];
        o[i] = offsets[i];
        s[i] = sizes[i];
      }
      final made = d.f3d_wgpu_bind_group_create(built, group, b, r, o, s, n);
      if (made == nullptr) {
        _device._report('a bind group for group $group of ${pipeline.name}');
        return (nullptr, dynamic);
      }
      if (fixed.isEmpty) {
        _device._bindGroups[key] = made;
      } else {
        _drawGroups.add(made);
      }
      return (made, dynamic);
    } finally {
      calloc
        ..free(b)
        ..free(r)
        ..free(o)
        ..free(s);
    }
  }

  /// Lets go of the bind groups made for one draw each: the queue, or the
  /// finished bundle, holds what it was handed.
  void _releaseDrawGroups() {
    _drawGroups
      ..forEach(d.f3d_wgpu_bind_group_release)
      ..clear();
  }
}

/// A render pass on the wgpu device: the attachments opened at once, the
/// draws recorded as [_WgpuRecorder] records them, the occlusion queries
/// and the bundles a pass replays (since 1.0.0-rc.4), and a submit.
final class _WgpuPass extends _WgpuRecorder with CommandEncoder {
  _WgpuPass(super.device, super.descriptor) : super._pass();

  /// The query [beginOcclusionQuery] opened, or null.
  int? _openQuery;

  @override
  void beginOcclusionQuery(int queryIndex) {
    _open();
    _features.require(DeviceFeature.occlusionQuery, backend: _backend);
    final set = _occlusion;
    if (set == null) {
      throw StateError(
        'beginOcclusionQuery in a pass opened without an occlusionQuerySet',
      );
    }
    if (_openQuery != null) {
      throw StateError('an occlusion query is already open in this pass');
    }
    if (queryIndex < 0 || queryIndex >= set.count) {
      throw RangeError.range(queryIndex, 0, set.count - 1, 'queryIndex');
    }
    _openQuery = queryIndex;
    d.f3d_wgpu_render_begin_occlusion(_pass, queryIndex);
  }

  @override
  void endOcclusionQuery() {
    _open();
    if (_openQuery == null) {
      throw StateError('endOcclusionQuery with no occlusion query open');
    }
    _openQuery = null;
    d.f3d_wgpu_render_end_occlusion(_pass);
  }

  /// Replays [bundles]; each must have been recorded for this pass's
  /// attachment formats and sample count. wgpu unsets the pass's pipeline
  /// and bindings afterwards, and the accumulated bindings go with them.
  @override
  void executeBundles(List<RenderBundle> bundles) {
    _open();
    _features.require(DeviceFeature.renderBundles, backend: _backend);
    final natives = <Pointer<Void>>[];
    for (final bundle in bundles) {
      debugCheckLive(bundle, 'executeBundles');
      final recorded = bundle.backend;
      if (recorded is! _Bundle || recorded.pointer == nullptr) {
        throw ArgumentError.value(
          bundle,
          'bundles',
          'was not recorded on this device',
        );
      }
      final wanted = bundle.descriptor;
      final depth = wanted.depthStencilFormat;
      final same =
          wanted.sampleCount == _sampleCount &&
          (depth == null ? null : wgpuTextureFormat(depth)) == _depthFormat &&
          wanted.colorFormats.length == _colorFormats.length &&
          Iterable<int>.generate(_colorFormats.length).every(
            (int i) =>
                wgpuTextureFormat(wanted.colorFormats[i]) == _colorFormats[i],
          );
      if (!same) {
        throw ArgumentError.value(
          bundle,
          'bundles',
          'was recorded for other attachments than this pass has',
        );
      }
      natives.add(recorded.pointer);
    }
    if (natives.isEmpty) return;
    final array = calloc<Pointer<Void>>(natives.length);
    try {
      for (var i = 0; i < natives.length; i++) {
        array[i] = natives[i];
      }
      d.f3d_wgpu_render_execute_bundles(_pass, array, natives.length);
    } finally {
      calloc.free(array);
    }
    _forgetBindings();
    _setPipeline = nullptr;
  }

  @override
  void submit() {
    _open();
    if (_openQuery != null) {
      throw StateError('the pass ends with an occlusion query still open');
    }
    _submitted = true;
    final ended = d.f3d_wgpu_render_end(_pass);
    _releaseDrawGroups();
    if (ended == 0) {
      _device._hearLoss();
      _device._report('a render pass');
    }
  }
}

/// A recorded bundle: wgpu's, released with its handle or the device.
final class _Bundle {
  _Bundle(this.pointer);

  Pointer<Void> pointer;
}

/// Draws recorded into a wgpu render bundle — since 1.0.0-rc.4,
/// `createRenderBundleEncoder`.
///
/// **A bundle reads the frame arenas as a pass does**, so its transient
/// vertices and uniform blocks are the bytes as they stood when it was
/// recorded only until the next `beginFrame` rewinds the arenas: a bundle
/// replayed across frames binds geometry and buffers the device holds, as
/// on the browser's WebGPU.
final class _WgpuBundle extends _WgpuRecorder with RenderBundleEncoder {
  _WgpuBundle(WgpuDevice device, this._descriptor)
    : super._bundle(device, _descriptor);

  final RenderBundleDescriptor _descriptor;

  @override
  bool get _isBundle => true;

  Never _passOnly(String what) => throw StateError(
    '$what belongs to a pass, not to a bundle: wgpu records none in one',
  );

  @override
  void setViewport(PassViewport viewport) => _passOnly('setViewport');

  @override
  void setScissor(ScreenRect rect) => _passOnly('setScissor');

  @override
  void setStencilReference(int value) => _passOnly('setStencilReference');

  @override
  void setBlendColor(LinearColor color) => _passOnly('setBlendColor');

  @override
  void beginOcclusionQuery(int queryIndex) => _passOnly('beginOcclusionQuery');

  @override
  void endOcclusionQuery() => _passOnly('endOcclusionQuery');

  @override
  void beginPipelineStatisticsQuery(QuerySet querySet, int queryIndex) =>
      _passOnly('beginPipelineStatisticsQuery');

  @override
  void endPipelineStatisticsQuery() => _passOnly('endPipelineStatisticsQuery');

  @override
  void executeBundles(List<RenderBundle> bundles) =>
      _passOnly('executeBundles');

  @override
  RenderBundle finish({String? label}) {
    _open();
    _submitted = true;
    final made = d.f3d_wgpu_bundle_finish(_pass);
    _releaseDrawGroups();
    if (made == nullptr) {
      _device._hearLoss();
      throw _device._refuseResource('finish', _device._takeError());
    }
    final bundle = _Bundle(made);
    _device._bundles.add(bundle);
    return wrapRenderBundle(
      backend: bundle,
      descriptor: _descriptor,
      label: label ?? _descriptor.label,
      owner: _device,
    );
  }
}

/// A transfer pass on the wgpu device: copies recorded in order, submitted
/// together.
final class _WgpuTransfer extends TransferEncoder {
  _WgpuTransfer(this._device);

  final WgpuDevice _device;
  final List<void Function(Pointer<d.F3dWgpuEncoder>)> _copies =
      <void Function(Pointer<d.F3dWgpuEncoder>)>[];
  bool _submitted = false;

  static _Words _location(TextureCopyLocation at) {
    final image = at.texture.backend as _Image;
    return _Words()
      ..add(at.mipLevel)
      ..add(at.x)
      ..add(at.y)
      ..add(at.z)
      ..add(image.hasDepth ? WgpuAspect.depthOnly : WgpuAspect.all);
  }

  @override
  void copyTextureToTexture(
    TextureCopyLocation source,
    TextureCopyLocation destination, {
    required int width,
    required int height,
    int depthOrArrayLayers = 1,
  }) {
    if (_submitted) throw StateError('this transfer pass was submitted');
    source.checkFeatures(_device.features, backend: _device.backendName);
    destination.checkFeatures(_device.features, backend: _device.backendName);
    _device.features.require(
      DeviceFeature.textureCopy,
      backend: _device.backendName,
    );
    debugCheckLive(source.texture, 'copyTextureToTexture');
    debugCheckLive(destination.texture, 'copyTextureToTexture');
    // The same format, or the two halves of an sRGB pair: a copy moves the
    // stored bytes, which those two lay out alike.
    if (_linear(source.texture.format) != _linear(destination.texture.format)) {
      throw ArgumentError(
        'copyTextureToTexture: a ${source.texture.format.name} texture is '
        'copied into another of the same format, not '
        '${destination.texture.format.name}',
      );
    }
    final from = source.texture.backend as _Image;
    final to = destination.texture.backend as _Image;
    final fromAt = _location(source);
    final toAt = _location(destination);
    _copies.add(
      (Pointer<d.F3dWgpuEncoder> encoder) => fromAt.native(
        (Pointer<Uint32> a, int _) => toAt.native(
          (Pointer<Uint32> b, int _) => d.f3d_wgpu_encoder_copy_image(
            encoder,
            from.pointer,
            a,
            to.pointer,
            b,
            width,
            height,
            depthOrArrayLayers,
          ),
        ),
      ),
    );
  }

  static TextureFormat _linear(TextureFormat format) => switch (format) {
    TextureFormat.r8g8b8a8UNormIntSRGB => TextureFormat.r8g8b8a8UNormInt,
    TextureFormat.b8g8r8a8UNormIntSRGB => TextureFormat.b8g8r8a8UNormInt,
    _ => format,
  };

  void _open() {
    if (_submitted) throw StateError('this transfer pass was submitted');
  }

  void _range(StorageBuffer buffer, int offset, int size, String call) {
    debugCheckLive(buffer, call);
    if (offset < 0 || size < 0 || offset + size > buffer.lengthInBytes) {
      throw RangeError(
        '$call: $size bytes at $offset do not lie inside a '
        '${buffer.lengthInBytes}-byte buffer',
      );
    }
    if (offset % 4 != 0 || size % 4 != 0) {
      throw ArgumentError(
        '$call: offsets and sizes are multiples of four bytes; $size at '
        '$offset is not',
      );
    }
  }

  @override
  void copyBufferToBuffer(
    StorageBuffer source,
    int sourceOffset,
    StorageBuffer destination,
    int destinationOffset,
    int size,
  ) {
    _open();
    _device.features.require(
      DeviceFeature.bufferCopy,
      backend: _device.backendName,
    );
    _range(source, sourceOffset, size, 'copyBufferToBuffer');
    _range(destination, destinationOffset, size, 'copyBufferToBuffer');
    final from = source.backend as _Buffer;
    final to = destination.backend as _Buffer;
    _copies.add(
      (Pointer<d.F3dWgpuEncoder> encoder) => d.f3d_wgpu_encoder_copy_buffer(
        encoder,
        from.pointer,
        sourceOffset,
        to.pointer,
        destinationOffset,
        size,
      ),
    );
  }

  @override
  void clearBuffer(
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open();
    _device.features.require(
      DeviceFeature.bufferCopy,
      backend: _device.backendName,
    );
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    _range(buffer, offsetInBytes, size, 'clearBuffer');
    final target = buffer.backend as _Buffer;
    _copies.add(
      (Pointer<d.F3dWgpuEncoder> encoder) => d.f3d_wgpu_encoder_clear_buffer(
        encoder,
        target.pointer,
        offsetInBytes,
        size,
      ),
    );
  }

  /// A row stride that is not a multiple of 256 is refused, as webgpu.h
  /// refuses it for a copy between a buffer and a texture.
  static void _checkStride(int bytesPerRow) {
    if (bytesPerRow > 0 && bytesPerRow % 256 == 0) return;
    throw ArgumentError.value(
      bytesPerRow,
      'bytesPerRow',
      'must be a positive multiple of 256 for a copy between a buffer and '
          'a texture; lay the rows out padded, or write from the host with '
          'writeTexture, which takes any stride',
    );
  }

  @override
  void copyBufferToTexture(
    StorageBuffer source,
    BufferTextureLayout layout,
    TextureCopyLocation destination, {
    required int width,
    required int height,
    int depthOrArrayLayers = 1,
  }) {
    _open();
    destination.checkFeatures(_device.features, backend: _device.backendName);
    _device.features.require(
      DeviceFeature.bufferTextureCopy,
      backend: _device.backendName,
    );
    debugCheckLive(source, 'copyBufferToTexture');
    debugCheckLive(destination.texture, 'copyBufferToTexture');
    _checkStride(layout.bytesPerRow);
    final from = source.backend as _Buffer;
    final to = destination.texture.backend as _Image;
    final at = _location(destination);
    final rows = layout.rowsPerImage ?? height;
    _copies.add(
      (Pointer<d.F3dWgpuEncoder> encoder) => at.native(
        (Pointer<Uint32> location, int _) =>
            d.f3d_wgpu_encoder_copy_buffer_to_image(
              encoder,
              from.pointer,
              layout.offsetInBytes,
              layout.bytesPerRow,
              rows,
              to.pointer,
              location,
              width,
              height,
              depthOrArrayLayers,
            ),
      ),
    );
  }

  @override
  void copyTextureToBuffer(
    TextureCopyLocation source,
    StorageBuffer destination,
    BufferTextureLayout layout, {
    required int width,
    required int height,
    int depthOrArrayLayers = 1,
  }) {
    _open();
    source.checkFeatures(_device.features, backend: _device.backendName);
    _device.features.require(
      DeviceFeature.bufferTextureCopy,
      backend: _device.backendName,
    );
    debugCheckLive(source.texture, 'copyTextureToBuffer');
    debugCheckLive(destination, 'copyTextureToBuffer');
    _checkStride(layout.bytesPerRow);
    final from = source.texture.backend as _Image;
    final to = destination.backend as _Buffer;
    final at = _location(source);
    final rows = layout.rowsPerImage ?? height;
    _copies.add(
      (Pointer<d.F3dWgpuEncoder> encoder) => at.native(
        (Pointer<Uint32> location, int _) =>
            d.f3d_wgpu_encoder_copy_image_to_buffer(
              encoder,
              from.pointer,
              location,
              to.pointer,
              layout.offsetInBytes,
              layout.bytesPerRow,
              rows,
              width,
              height,
              depthOrArrayLayers,
            ),
      ),
    );
  }

  /// Resolves recorded among the copies: each runs, as a pass of its own,
  /// before the copy at its index.
  final Map<int, List<void Function()>> _resolves =
      <int, List<void Function()>>{};

  /// An empty render pass that loads [source]'s samples, keeps them, and
  /// resolves them into [destination], in order with the copies around it.
  @override
  void resolveTexture(
    TextureCopyLocation source,
    TextureCopyLocation destination,
  ) {
    _open();
    _device.features.require(
      DeviceFeature.offscreenMultisample,
      backend: _device.backendName,
    );
    debugCheckLive(source.texture, 'resolveTexture');
    debugCheckLive(destination.texture, 'resolveTexture');
    final a = source.texture;
    final b = destination.texture;
    if (a.sampleCount <= 1 ||
        b.sampleCount != 1 ||
        a.format != b.format ||
        a.width >> source.mipLevel != b.width >> destination.mipLevel ||
        a.height >> source.mipLevel != b.height >> destination.mipLevel) {
      throw ArgumentError(
        'resolveTexture: the source must be multisampled, the destination '
        'single-sampled, and the two one format and size',
      );
    }
    final from = a.backend as _Image;
    final to = b.backend as _Image;
    (_resolves[_copies.length] ??= <void Function()>[]).add(
      () => _device._resolve(from, to, destination.mipLevel, destination.z),
    );
  }

  @override
  void submit() {
    if (_submitted) throw StateError('this transfer pass was submitted');
    _submitted = true;
    Pointer<d.F3dWgpuEncoder>? encoder;
    void flush() {
      final open = encoder;
      if (open == null) return;
      encoder = null;
      if (d.f3d_wgpu_encoder_submit(open) == 0) {
        _device._report('a transfer pass');
      }
    }

    for (var i = 0; i <= _copies.length; i++) {
      for (final resolve in _resolves[i] ?? const <void Function()>[]) {
        flush();
        resolve();
      }
      if (i == _copies.length) break;
      _copies[i](encoder ??= d.f3d_wgpu_encoder_begin(_device._live));
    }
    flush();
  }
}
