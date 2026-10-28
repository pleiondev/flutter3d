/// A live device that checks every call against the HAL's contract before
/// it reaches the backend — since 1.0.0-rc.3.
///
/// **Why.** The contract is written once and kept four ways, and what a
/// backend lets through differs: a disposed texture still draws on
/// Impeller, a write past a buffer's end is a WebGPU error a frame later,
/// a pass left open is a WebGL state leak, a draw with no pipeline throws
/// from somewhere in the software rasteriser. [ValidatingDevice] takes any
/// device and holds the caller to the same rules on all of them, at the
/// call, with the rule named: a plugin author or a backend author runs once
/// through it and learns what a lax backend would have let pass.
///
/// **What it checks**, each a [HalRule]:
///
///  * every handle is one this device made and has not given back
///    ([HalRule.handleReleased], [HalRule.handleForeign]);
///  * a frame's two ends match, and a frame ends with no pass, error scope
///    or declaration left open ([HalRule.frameUnbalanced],
///    [HalRule.openAtFrameEnd]);
///  * nothing is recorded into a pass after its `submit`
///    ([HalRule.passAfterSubmit]), and nothing is drawn without a pipeline
///    or without vertices to draw ([HalRule.drawWithoutPipeline],
///    [HalRule.drawWithoutVertices]);
///  * a write lands inside what it writes ([HalRule.outOfRange]);
///  * between [pushDeclared] and [popDeclared], what a user of the device
///    reads and writes is what it declared ([HalRule.undeclaredRead],
///    [HalRule.undeclaredWrite]) — a frame-graph node's `reads` and
///    `writes`, which the graph otherwise only orders by.
///
/// The feature gates are kept too: calls go through a `MaskedDevice` with
/// nothing masked, so a call a feature gates is refused by name on a device
/// without it even where the backend would have tried.
///
/// **What it does with a violation.** Every one is kept in [violations].
/// With no `onViolation`, it is thrown as a [HalContractViolation], an
/// [Error], before the call reaches the backend; with one, it is handed
/// there and the call goes on, for a debug overlay that wants the whole
/// list from a frame rather than its first mistake.
///
/// **What it does not check:** what a shader does with what it was bound
/// (a storage buffer bound to a kernel counts as a use, read or written),
/// work a backend does on its own (a staging buffer inside `readbackLevel`),
/// and a call made through an `extension<T>()`, which is outside the HAL by
/// definition.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:meta/meta.dart';

import 'backend_id.dart';
import 'capabilities.dart';
import 'command_encoder.dart';
import 'compute.dart';
import 'device_extension.dart';
import 'formats.dart';
import 'geometry_buffer.dart';
import 'gpu_timings.dart';
import 'graphics_device.dart';
import 'masked_device.dart';
import 'pipeline_descriptor.dart';
import 'pipeline_refusal.dart';
import 'resources.dart';
import 'sampler.dart';
import 'shader.dart';
import 'sharing.dart';
import 'synchronous_readback.dart';
import 'texture.dart';
import 'transfer.dart';
import 'vertex_layout_spec.dart';

/// A rule of the HAL's contract [ValidatingDevice] holds a caller to.
///
/// **An open set**: a class with constants, so a rule a later minor adds
/// does not break a `switch` written against this one.
@immutable
final class HalRule {
  const HalRule._(this.name);

  /// The stable name a report writes.
  final String name;

  /// A handle used after it was disposed or given back.
  static const HalRule handleReleased = HalRule._('handleReleased');

  /// A handle another device made, or one made before the device was
  /// wrapped.
  static const HalRule handleForeign = HalRule._('handleForeign');

  /// `beginFrame` while a frame is open, or `endFrame` with none open.
  static const HalRule frameUnbalanced = HalRule._('frameUnbalanced');

  /// A pass, an error scope or a declaration still open when the frame
  /// ends.
  static const HalRule openAtFrameEnd = HalRule._('openAtFrameEnd');

  /// A call on a pass after its `submit`.
  static const HalRule passAfterSubmit = HalRule._('passAfterSubmit');

  /// A draw before any pipeline was bound in the pass.
  static const HalRule drawWithoutPipeline = HalRule._('drawWithoutPipeline');

  /// `draw` with neither an index buffer nor a vertex buffer bound, so
  /// there is no count to draw.
  static const HalRule drawWithoutVertices = HalRule._('drawWithoutVertices');

  /// A write that does not fit in what it writes.
  static const HalRule outOfRange = HalRule._('outOfRange');

  /// A read, inside a declaration, of a resource it governs and does not
  /// name among its reads or writes.
  static const HalRule undeclaredRead = HalRule._('undeclaredRead');

  /// A write, inside a declaration, to a resource it governs and does not
  /// name among its writes.
  static const HalRule undeclaredWrite = HalRule._('undeclaredWrite');

  /// Every rule this version names, in declaration order. A later version
  /// appends.
  static const List<HalRule> values = <HalRule>[
    handleReleased,
    handleForeign,
    frameUnbalanced,
    openAtFrameEnd,
    passAfterSubmit,
    drawWithoutPipeline,
    drawWithoutVertices,
    outOfRange,
    undeclaredRead,
    undeclaredWrite,
  ];

  /// The rule called [name], or null for one this version does not know.
  static HalRule? byName(String name) {
    for (final rule in values) {
      if (rule.name == name) return rule;
    }
    return null;
  }

  @override
  String toString() => 'HalRule.$name';
}

/// A call that broke [rule]; see [ValidatingDevice].
///
/// An [Error], not an exception: it is a mistake in the caller, which a
/// correct program never makes, not a state of the device to recover from.
final class HalContractViolation extends Error {
  /// [call] broke [rule], as [message] says, while [user] (a declaration's
  /// name) held the device, when one did.
  HalContractViolation({
    required this.rule,
    required this.call,
    required this.message,
    required this.backend,
    this.user,
  });

  /// The rule broken.
  final HalRule rule;

  /// The call that broke it, as the HAL names it.
  final String call;

  /// What was wrong, in words.
  final String message;

  /// The device's `backendName`.
  final String backend;

  /// The name [ValidatingDevice.pushDeclared] was given for the innermost
  /// open declaration, or null outside one.
  final String? user;

  @override
  String toString() =>
      'HalContractViolation(${rule.name}) on $backend: $call'
      '${user == null ? '' : ' by $user'}: $message';
}

/// What a [ValidatingDevice] offers beyond the HAL: its declared-use
/// checks, reached as `device.extension<DeclaredUseChecks>()` through any
/// wrapper around it — since 1.0.0-rc.3. A frame-graph node's `reads` and
/// `writes` are pushed here around its work; a device that is not a
/// validator, nor wraps one, answers null and nothing is checked.
final class DeclaredUseChecks extends DeviceExtension {
  const DeclaredUseChecks._(this._device);

  final ValidatingDevice _device;

  /// `hardware.declaredUse`: the HAL's own facility, under the prefix the
  /// HAL keeps for itself.
  @override
  String get name => 'hardware.declaredUse';

  /// See [ValidatingDevice.pushDeclared].
  void pushDeclared(
    String user, {
    Iterable<Object> reads = const <Object>[],
    Iterable<Object> writes = const <Object>[],
    Iterable<Object>? governs,
  }) => _device.pushDeclared(
    user,
    reads: reads,
    writes: writes,
    governs: governs,
  );

  /// See [ValidatingDevice.popDeclared].
  void popDeclared() => _device.popDeclared();
}

/// One open [ValidatingDevice.pushDeclared].
final class _Declared {
  _Declared(this.user, this.reads, this.writes, this.governs);
  final String user;
  final Set<Object> reads;
  final Set<Object> writes;
  final Set<Object> governs;
}

/// What a resource is compared by: a handle's backend object, since a slice
/// of a buffer is a new handle around the same one.
Object _keyOf(Object resource) => switch (resource) {
  TextureHandle(:final backend) ||
  StorageBuffer(:final backend) ||
  GeometryBuffer(:final backend) => backend,
  _ => resource,
};

/// [inner], holding every caller to the HAL's contract; see the library
/// comment.
///
/// Disposing it disposes [inner]: the validator is the device the caller
/// holds. Handles are [inner]'s.
final class ValidatingDevice extends GraphicsDevice {
  /// [inner], checked. With no [onViolation], a violation is thrown as a
  /// [HalContractViolation] before the call reaches [inner]; with one, it
  /// is handed there and the call goes on. Either way it is kept in
  /// [violations].
  ///
  /// The answer mixes in `SynchronousBufferReadback` exactly when [inner]
  /// does, so a caller asking with `is` gets the same answer.
  factory ValidatingDevice(
    GraphicsDevice inner, {
    void Function(HalContractViolation violation)? onViolation,
  }) => inner is SynchronousBufferReadback
      ? _ValidatingReadbackDevice._(inner, onViolation)
      : ValidatingDevice._(inner, onViolation);

  ValidatingDevice._(this.inner, this._onViolation)
    : _through = MaskedDevice(inner, disabledFeatures: const <DeviceFeature>[]);

  /// The device every call that passes goes to.
  final GraphicsDevice inner;

  /// [inner] behind an empty mask: the feature gates, kept for every call.
  final MaskedDevice _through;

  final void Function(HalContractViolation violation)? _onViolation;

  /// Every violation seen, in order.
  List<HalContractViolation> get violations =>
      List<HalContractViolation>.unmodifiable(_violations);
  final List<HalContractViolation> _violations = <HalContractViolation>[];

  void _violate(HalRule rule, String call, String message) {
    final violation = HalContractViolation(
      rule: rule,
      call: call,
      message: message,
      backend: backendName,
      user: _declared.isEmpty ? null : _declared.last.user,
    );
    _violations.add(violation);
    final report = _onViolation;
    if (report == null) throw violation;
    report(violation);
  }

  // ------------------------------------------------------------ handles

  /// The backend objects of every handle made through this device.
  final Set<Object> _made = <Object>{};

  /// Those given back through this device.
  final Set<Object> _released = <Object>{};

  T _born<T extends Object>(T handle) {
    _made.add(_backendOf(handle));
    if (handle is StorageBuffer) {
      final vertices = handle.asVertices;
      final indices = handle.asIndices;
      if (vertices != null) _made.add(vertices.backend);
      if (indices != null) _made.add(indices.backend);
    }
    return handle;
  }

  static Object _backendOf(Object handle) => switch (handle) {
    TextureHandle(:final backend) ||
    GeometryBuffer(:final backend) ||
    StorageBuffer(:final backend) ||
    PipelineHandle(:final backend) ||
    ComputePipelineHandle(:final backend) => backend,
    _ => handle,
  };

  static bool _disposed(Object handle) => switch (handle) {
    TextureHandle(:final isDisposed) ||
    GeometryBuffer(:final isDisposed) ||
    StorageBuffer(:final isDisposed) ||
    PipelineHandle(:final isDisposed) ||
    ComputePipelineHandle(:final isDisposed) ||
    QuerySet(:final isDisposed) ||
    RenderBundle(:final isDisposed) => isDisposed,
    _ => false,
  };

  /// Holds [handle] to [HalRule.handleReleased] and [HalRule.handleForeign].
  void _live(Object handle, String call) {
    final backend = _backendOf(handle);
    if (_disposed(handle) || _released.contains(backend)) {
      _violate(
        HalRule.handleReleased,
        call,
        '$handle was given back; a handle may not be used once disposed',
      );
      return;
    }
    if (!identical(backend, handle) && !_made.contains(backend)) {
      _violate(
        HalRule.handleForeign,
        call,
        '$handle was not made by this device (or was made before it was '
        'wrapped); a handle is used only on the device that made it',
      );
    }
  }

  void _giveBack(Object handle) {
    final backend = _backendOf(handle);
    _made.remove(backend);
    _released.add(backend);
  }

  // -------------------------------------------------------- declarations

  final List<_Declared> _declared = <_Declared>[];

  /// Opens a declaration: until the matching [popDeclared], [user] (a
  /// frame-graph node's name, a plugin's) may read what [reads] and
  /// [writes] name and write what [writes] names, among the resources
  /// [governs] names — textures and storage buffers, compared by what they
  /// are rather than by which handle stands for them. A resource outside
  /// [governs] is not checked, so a node's own material textures pass; with
  /// [governs] left out it is [reads] and [writes] together, which catches a
  /// write to something declared read.
  ///
  /// Declarations nest, and the innermost one is the one checked.
  void pushDeclared(
    String user, {
    Iterable<Object> reads = const <Object>[],
    Iterable<Object> writes = const <Object>[],
    Iterable<Object>? governs,
  }) {
    final r = reads.map(_keyOf).toSet();
    final w = writes.map(_keyOf).toSet();
    _declared.add(
      _Declared(
        user,
        r,
        w,
        governs == null ? <Object>{...r, ...w} : governs.map(_keyOf).toSet(),
      ),
    );
  }

  /// Closes the declaration the last [pushDeclared] opened. A [StateError]
  /// when none is open.
  void popDeclared() {
    if (_declared.isEmpty) {
      throw StateError('popDeclared without an open pushDeclared');
    }
    _declared.removeLast();
  }

  void _reads(Object resource, String call) {
    if (_declared.isEmpty) return;
    final d = _declared.last;
    final key = _keyOf(resource);
    if (!d.governs.contains(key)) return;
    if (d.reads.contains(key) || d.writes.contains(key)) return;
    _violate(
      HalRule.undeclaredRead,
      call,
      '${d.user} reads $resource, which it did not declare',
    );
  }

  void _writes(Object resource, String call) {
    if (_declared.isEmpty) return;
    final d = _declared.last;
    final key = _keyOf(resource);
    if (!d.governs.contains(key) || d.writes.contains(key)) return;
    _violate(
      HalRule.undeclaredWrite,
      call,
      '${d.user} writes $resource, which it '
      '${d.reads.contains(key) ? 'declared only as read' : 'did not declare'}',
    );
  }

  /// A storage binding: read or written, the kernel decides.
  void _uses(Object resource, String call) {
    if (_declared.isEmpty) return;
    final d = _declared.last;
    final key = _keyOf(resource);
    if (!d.governs.contains(key)) return;
    if (d.reads.contains(key) || d.writes.contains(key)) return;
    _violate(
      HalRule.undeclaredRead,
      call,
      '${d.user} binds $resource for storage, which it did not declare',
    );
  }

  // -------------------------------------------------------------- frames

  bool _inFrame = false;
  int _scopesThisFrame = 0;
  final Set<_Tracked> _open = <_Tracked>{};

  @override
  void beginFrame() {
    _opening('beginFrame');
    _through.beginFrame();
  }

  @override
  void beginFrameWith(DeviceFrameInfo frame) {
    _opening('beginFrameWith');
    _through.beginFrameWith(frame);
  }

  void _opening(String call) {
    if (_inFrame) {
      _violate(
        HalRule.frameUnbalanced,
        call,
        'a frame is already open; every beginFrame is matched by one '
        'endFrame',
      );
    }
    _inFrame = true;
    _scopesThisFrame = 0;
  }

  @override
  void endFrame() {
    if (!_inFrame) {
      _violate(
        HalRule.frameUnbalanced,
        'endFrame',
        'no frame is open; endFrame answers a beginFrame',
      );
    }
    _inFrame = false;
    if (_open.isNotEmpty) {
      final names = _open.map((_Tracked p) => p.what).join(', ');
      _open.clear();
      _violate(
        HalRule.openAtFrameEnd,
        'endFrame',
        'the frame ends with $names not submitted',
      );
    }
    if (_scopesThisFrame > 0) {
      final n = _scopesThisFrame;
      _scopesThisFrame = 0;
      _violate(
        HalRule.openAtFrameEnd,
        'endFrame',
        'the frame ends with $n error scope${n == 1 ? '' : 's'} open',
      );
    }
    if (_declared.isNotEmpty) {
      final users = _declared.map((_Declared d) => d.user).join(', ');
      _declared.clear();
      _violate(
        HalRule.openAtFrameEnd,
        'endFrame',
        'the frame ends inside the declaration of $users',
      );
    }
    _through.endFrame();
  }

  @override
  void onFrameComplete(void Function() whenDone) =>
      _through.onFrameComplete(whenDone);

  @override
  void pushErrorScope(DeviceErrorFilter filter) {
    if (_inFrame) _scopesThisFrame++;
    _through.pushErrorScope(filter);
  }

  @override
  Future<List<DeviceError>> popErrorScope() {
    if (_scopesThisFrame > 0) _scopesThisFrame--;
    return _through.popErrorScope();
  }

  // ------------------------------------------------------------ identity

  @override
  String get backendName => inner.backendName;

  @override
  BackendId get backendId => inner.backendId;

  @override
  bool get isSoftware => inner.isSoftware;

  @override
  Stream<DeviceLoss> get lost => inner.lost;

  @override
  bool get isLost => inner.isLost;

  @override
  Stream<DeviceError> get errors => inner.errors;

  @override
  PipelineRefusals get pipelineRefusals => inner.pipelineRefusals;

  /// The declared-use checks ([DeclaredUseChecks]) first, then [inner]'s: a wrapper around this device
  /// (a recorder, a mask) hands both on, so the declared-use checks are
  /// reached through it as `extension<DeclaredUseChecks>()`.
  @override
  Iterable<DeviceExtension> get extensions => <DeviceExtension>[
    _declaredUse,
    ...inner.extensions,
  ];

  /// [pushDeclared] and [popDeclared] as a [DeviceExtension], for a caller
  /// that holds a wrapper of this device rather than this device.
  late final DeclaredUseChecks _declaredUse = DeclaredUseChecks._(this);

  /// [inner]'s, whose frame is the one shown.
  @override
  GraphicsDevice get presented => inner.presented;

  @override
  void setLabel(Object resource, String label) =>
      inner.setLabel(resource, label);

  @override
  String? labelOf(Object resource) => inner.labelOf(resource);

  // -------------------------------------------------------------- report

  @override
  DeviceFeatures get features => _through.features;

  @override
  DeviceLimits get limits => _through.limits;

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      _through.textureFormatSupport(format);

  @override
  int get preferredSampleCount => _through.preferredSampleCount;

  @override
  TextureFormat get defaultColorFormat => inner.defaultColorFormat;

  @override
  TextureFormat get defaultDepthStencilFormat =>
      inner.defaultDepthStencilFormat;

  @override
  TextureFormat get hdrColorFormat => inner.hdrColorFormat;

  @override
  List<TextureFormat> get hdrOutputFormats => inner.hdrOutputFormats;

  @override
  FramebufferOrigin get framebufferOrigin => inner.framebufferOrigin;

  @override
  DepthRange get depthRange => inner.depthRange;

  @override
  ShaderLibrary get shaders => inner.shaders;

  @override
  Stream<GpuFrameTimings> get gpuTimings => _through.gpuTimings;

  // ------------------------------------------------------------ textures

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) =>
      _born(_through.createTexture(descriptor));

  @override
  void releaseTexture(TextureHandle texture) {
    _live(texture, 'releaseTexture');
    _giveBack(texture);
    _through.releaseTexture(texture);
  }

  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) => _born(
    _through.createTextureFromPixels(
      width: width,
      height: height,
      format: format,
      pixels: pixels,
      mipLevels: mipLevels,
    ),
  );

  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  }) => _born(
    _through.createCubeTextureFromPixels(
      size: size,
      format: format,
      faces: faces,
      mipLevels: mipLevels,
    ),
  );

  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) => _born(
    _through.createCubeRenderTarget(
      size: size,
      format: format,
      mipLevels: mipLevels,
    ),
  );

  void _level(TextureHandle texture, int mipLevel, String call) {
    if (mipLevel < 0 || mipLevel >= texture.mipLevelCount) {
      _violate(
        HalRule.outOfRange,
        call,
        'mip level $mipLevel of $texture, which has '
        '${texture.mipLevelCount}',
      );
    }
  }

  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) {
    _live(target, 'overwriteTexture');
    _level(target, mipLevel, 'overwriteTexture');
    final r = region;
    if (r != null &&
        (r.x < 0 ||
            r.y < 0 ||
            r.x + r.width > target.width ||
            r.y + r.height > target.height)) {
      _violate(
        HalRule.outOfRange,
        'overwriteTexture',
        '$r leaves $target (${target.width} × ${target.height})',
      );
    }
    _writes(target, 'overwriteTexture');
    return _through.overwriteTexture(
      target,
      rgba,
      region: region,
      mipLevel: mipLevel,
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
    _live(target, 'writeTexture');
    _level(target, mipLevel, 'writeTexture');
    _writes(target, 'writeTexture');
    _through.writeTexture(
      target,
      data,
      region: region,
      mipLevel: mipLevel,
      bytesPerRow: bytesPerRow,
    );
  }

  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) {
    _live(texture, 'readback');
    _reads(texture, 'readback');
    return _through.readback(texture, region: region);
  }

  @override
  Future<ByteData> readbackLevel(
    TextureCopyLocation source, {
    required int width,
    required int height,
  }) {
    _live(source.texture, 'readbackLevel');
    _reads(source.texture, 'readbackLevel');
    return _through.readbackLevel(source, width: width, height: height);
  }

  @override
  void releaseSampler(SamplerDescriptor sampler) =>
      _through.releaseSampler(sampler);

  // ------------------------------------------------------------ geometry

  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) =>
      _born(_through.uploadGeometry(bytes, usage));

  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) {
    _live(target, 'overwriteGeometry');
    if (offsetInBytes < 0 ||
        offsetInBytes + bytes.lengthInBytes > target.lengthInBytes) {
      _violate(
        HalRule.outOfRange,
        'overwriteGeometry',
        '${bytes.lengthInBytes} bytes at $offsetInBytes do not fit in '
            '$target',
      );
    }
    _through.overwriteGeometry(target, offsetInBytes, bytes);
  }

  @override
  void releaseGeometry(GeometryBuffer geometry) {
    _live(geometry, 'releaseGeometry');
    _giveBack(geometry);
    _through.releaseGeometry(geometry);
  }

  // ------------------------------------------------------------- shaders

  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) =>
      _through.loadShaders(bytes);

  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) => _born(_through.createPipeline(vertex, fragment, layout: layout));

  @override
  Future<PipelineHandle> createPipelineAsync(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) async => _born(
    await _through.createPipelineAsync(vertex, fragment, layout: layout),
  );

  @override
  PipelineHandle createPipelineFrom(PipelineDescriptor descriptor) =>
      _born(_through.createPipelineFrom(descriptor));

  @override
  Future<PipelineHandle> createPipelineFromAsync(
    PipelineDescriptor descriptor,
  ) async => _born(await _through.createPipelineFromAsync(descriptor));

  @override
  void releasePipeline(PipelineHandle pipeline) {
    _live(pipeline, 'releasePipeline');
    _giveBack(pipeline);
    _through.releasePipeline(pipeline);
  }

  // -------------------------------------------------------------- passes

  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) {
    for (final c in descriptor.colors) {
      _live(c.texture, 'beginRenderPass');
      _writes(c.texture, 'beginRenderPass');
      final resolve = c.resolveTexture;
      if (resolve != null) {
        _live(resolve, 'beginRenderPass');
        _writes(resolve, 'beginRenderPass');
      }
    }
    final depth = descriptor.depth;
    if (depth != null) {
      _live(depth.texture, 'beginRenderPass');
      if (depth.depthReadOnly && depth.stencilReadOnly) {
        _reads(depth.texture, 'beginRenderPass');
      } else {
        _writes(depth.texture, 'beginRenderPass');
      }
    }
    final pass = _ValidatingPass(
      this,
      _through.beginRenderPass(descriptor),
      'the render pass ${descriptor.label ?? ''}'.trimRight(),
    );
    _open.add(pass);
    return pass;
  }

  @override
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) => _through.createRenderBundleEncoder(descriptor);

  @override
  void releaseRenderBundle(RenderBundle bundle) =>
      _through.releaseRenderBundle(bundle);

  @override
  TransferEncoder beginTransferPass({String? label}) {
    final pass = _ValidatingTransfer(
      this,
      _through.beginTransferPass(label: label),
      'the transfer pass ${label ?? ''}'.trimRight(),
    );
    _open.add(pass);
    return pass;
  }

  /// Disposes [inner].
  @override
  void dispose() => _through.dispose();

  // ------------------------------------------------------------- compute

  @override
  ComputePipelineHandle createComputePipeline(ShaderHandle shader) =>
      _born(_through.createComputePipeline(shader));

  @override
  Future<ComputePipelineHandle> createComputePipelineAsync(
    ShaderHandle shader,
  ) async => _born(await _through.createComputePipelineAsync(shader));

  @override
  ComputePipelineHandle createComputePipelineFrom(
    ComputePipelineDescriptor descriptor,
  ) => _born(_through.createComputePipelineFrom(descriptor));

  @override
  Future<ComputePipelineHandle> createComputePipelineFromAsync(
    ComputePipelineDescriptor descriptor,
  ) async => _born(await _through.createComputePipelineFromAsync(descriptor));

  @override
  void releaseComputePipeline(ComputePipelineHandle pipeline) {
    _live(pipeline, 'releaseComputePipeline');
    _giveBack(pipeline);
    _through.releaseComputePipeline(pipeline);
  }

  @override
  ComputeEncoder beginComputePass({
    String? label,
    PassTimestampWrites? timestampWrites,
  }) {
    final pass = _ValidatingCompute(
      this,
      _through.beginComputePass(label: label, timestampWrites: timestampWrites),
      'the compute pass ${label ?? ''}'.trimRight(),
    );
    _open.add(pass);
    return pass;
  }

  // ------------------------------------------------------------- buffers

  @override
  StorageBuffer createBuffer(
    BufferDescriptor descriptor, {
    ByteData? contents,
  }) => _born(_through.createBuffer(descriptor, contents: contents));

  void _range(StorageBuffer buffer, int offset, int size, String call) {
    if (offset < 0 || size < 0 || offset + size > buffer.lengthInBytes) {
      _violate(
        HalRule.outOfRange,
        call,
        '$size bytes at $offset do not fit in a buffer of '
        '${buffer.lengthInBytes}',
      );
    }
  }

  @override
  void writeBuffer(StorageBuffer target, int offsetInBytes, ByteData bytes) {
    _live(target, 'writeBuffer');
    _range(target, offsetInBytes, bytes.lengthInBytes, 'writeBuffer');
    _writes(target, 'writeBuffer');
    _through.writeBuffer(target, offsetInBytes, bytes);
  }

  @override
  Future<ByteData> readBuffer(StorageBuffer buffer) {
    _live(buffer, 'readBuffer');
    _reads(buffer, 'readBuffer');
    return _through.readBuffer(buffer);
  }

  @override
  Future<MappedBuffer> mapBuffer(
    StorageBuffer buffer,
    MapMode mode, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _live(buffer, 'mapBuffer');
    _range(
      buffer,
      offsetInBytes,
      sizeInBytes ?? buffer.lengthInBytes - offsetInBytes,
      'mapBuffer',
    );
    if (mode == MapMode.write) {
      _writes(buffer, 'mapBuffer');
    } else {
      _reads(buffer, 'mapBuffer');
    }
    return _through.mapBuffer(
      buffer,
      mode,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }

  @override
  void releaseStorageBuffer(StorageBuffer buffer) {
    _live(buffer, 'releaseStorageBuffer');
    _giveBack(buffer);
    _through.releaseStorageBuffer(buffer);
  }

  // ------------------------------------------------------------- queries

  @override
  QuerySet createQuerySet(QueryType type, int count) =>
      _through.createQuerySet(type, count);

  @override
  Future<List<int>> readQueryResults(
    QuerySet querySet, {
    int first = 0,
    int? count,
  }) {
    _live(querySet, 'readQueryResults');
    return _through.readQueryResults(querySet, first: first, count: count);
  }

  @override
  void releaseQuerySet(QuerySet querySet) => _through.releaseQuerySet(querySet);

  // ------------------------------------------------------------- sharing

  @override
  Set<NativeHandleKind> get shareableKinds => _through.shareableKinds;

  @override
  NativeHandle exportTexture(TextureHandle texture, {NativeHandleKind? kind}) {
    _live(texture, 'exportTexture');
    return _through.exportTexture(texture, kind: kind);
  }

  @override
  TextureHandle importTexture(
    NativeHandle handle,
    TextureDescriptor descriptor,
  ) => _born(_through.importTexture(handle, descriptor));

  @override
  NativeHandle exportBuffer(StorageBuffer buffer, {NativeHandleKind? kind}) {
    _live(buffer, 'exportBuffer');
    return _through.exportBuffer(buffer, kind: kind);
  }

  @override
  StorageBuffer importBuffer(
    NativeHandle handle,
    BufferDescriptor descriptor,
  ) => _born(_through.importBuffer(handle, descriptor));

  @override
  GpuFence createFence() => _through.createFence();

  @override
  void signalFence(GpuFence fence, int value) =>
      _through.signalFence(fence, value);

  @override
  void waitFence(GpuFence fence, int value) => _through.waitFence(fence, value);

  @override
  NativeHandle exportFence(GpuFence fence, {NativeHandleKind? kind}) =>
      _through.exportFence(fence, kind: kind);

  @override
  GpuFence importFence(NativeHandle handle) => _through.importFence(handle);

  @override
  void releaseFence(GpuFence fence) => _through.releaseFence(fence);

  @override
  String toString() => 'ValidatingDevice($backendName)';
}

/// The validator over a device that reads buffers in the calling turn.
final class _ValidatingReadbackDevice extends ValidatingDevice
    with SynchronousBufferReadback {
  _ValidatingReadbackDevice._(super.inner, super.onViolation) : super._();

  @override
  ByteData readBufferSync(
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _live(buffer, 'readBufferSync');
    _reads(buffer, 'readBufferSync');
    return (inner as SynchronousBufferReadback).readBufferSync(
      buffer,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }
}

/// A pass the validator watches until it is submitted.
mixin _Tracked {
  ValidatingDevice get _device;

  /// How the pass is named in a violation.
  String get what;

  bool _submitted = false;

  void _open(String call) {
    if (_submitted) {
      _device._violate(
        HalRule.passAfterSubmit,
        call,
        '$what was submitted; nothing is recorded into a pass after',
      );
    }
  }

  void _close() {
    _open('submit');
    _submitted = true;
    _device._open.remove(this);
  }
}

/// A render pass of [_device]'s.
final class _ValidatingPass extends PassEncoder with CommandEncoder, _Tracked {
  _ValidatingPass(this._device, this._inner, this.what);

  @override
  final ValidatingDevice _device;
  final CommandEncoder _inner;

  @override
  final String what;

  bool _pipeline = false;
  bool _indices = false;
  bool _vertices = false;

  void _live(Object handle, String call) => _device._live(handle, call);

  void _drawing(String call, {bool needsVertices = false}) {
    _open(call);
    if (!_pipeline) {
      _device._violate(
        HalRule.drawWithoutPipeline,
        call,
        'no pipeline is bound in $what',
      );
    }
    if (needsVertices && !_indices && !_vertices) {
      _device._violate(
        HalRule.drawWithoutVertices,
        call,
        'neither an index buffer nor a vertex buffer is bound in $what, so '
        'draw has no count; drawNonIndexed takes one',
      );
    }
  }

  @override
  void setViewport(PassViewport viewport) {
    _open('setViewport');
    _inner.setViewport(viewport);
  }

  @override
  void setScissor(ScreenRect rect) {
    _open('setScissor');
    _inner.setScissor(rect);
  }

  @override
  void setPrimitiveType(PrimitiveType type) {
    _open('setPrimitiveType');
    _inner.setPrimitiveType(type);
  }

  @override
  void setPolygonMode(PolygonMode mode) {
    _open('setPolygonMode');
    _inner.setPolygonMode(mode);
  }

  @override
  void setCullMode(CullMode mode) {
    _open('setCullMode');
    _inner.setCullMode(mode);
  }

  @override
  void setWindingOrder(WindingOrder order) {
    _open('setWindingOrder');
    _inner.setWindingOrder(order);
  }

  @override
  void setDepthWrite({required bool enabled}) {
    _open('setDepthWrite');
    _inner.setDepthWrite(enabled: enabled);
  }

  @override
  void setDepthCompare(CompareFunction compare) {
    _open('setDepthCompare');
    _inner.setDepthCompare(compare);
  }

  @override
  void setStencil(StencilState front, {StencilState? back}) {
    _open('setStencil');
    _inner.setStencil(front, back: back);
  }

  @override
  void setStencilReference(int value) {
    _open('setStencilReference');
    _inner.setStencilReference(value);
  }

  @override
  void setBlend(BlendState? state, {int attachment = 0}) {
    _open('setBlend');
    _inner.setBlend(state, attachment: attachment);
  }

  @override
  void setAlphaToCoverage({required bool enabled}) {
    _open('setAlphaToCoverage');
    _inner.setAlphaToCoverage(enabled: enabled);
  }

  @override
  void setBlendColor(LinearColor color) {
    _open('setBlendColor');
    _inner.setBlendColor(color);
  }

  @override
  void bindPipeline(PipelineHandle pipeline) {
    _open('bindPipeline');
    _live(pipeline, 'bindPipeline');
    _pipeline = true;
    _inner.bindPipeline(pipeline);
  }

  @override
  void bindVertexBuffer(
    GeometryBuffer buffer,
    int vertexCount, {
    int slot = 0,
  }) {
    _open('bindVertexBuffer');
    _live(buffer, 'bindVertexBuffer');
    _vertices = true;
    _inner.bindVertexBuffer(buffer, vertexCount, slot: slot);
  }

  @override
  void bindVertexData(ByteData bytes, int vertexCount, {int slot = 0}) {
    _open('bindVertexData');
    _vertices = true;
    _inner.bindVertexData(bytes, vertexCount, slot: slot);
  }

  @override
  void bindIndexBuffer(GeometryBuffer buffer, IndexType type, int indexCount) {
    _open('bindIndexBuffer');
    _live(buffer, 'bindIndexBuffer');
    _indices = true;
    _inner.bindIndexBuffer(buffer, type, indexCount);
  }

  @override
  void bindIndexData(ByteData bytes, IndexType type, int indexCount) {
    _open('bindIndexData');
    _indices = true;
    _inner.bindIndexData(bytes, type, indexCount);
  }

  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) {
    _open('bindUniformBlock');
    return _inner.bindUniformBlock(shader, blockName, members);
  }

  @override
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  }) {
    _open('bindTexture');
    _live(texture, 'bindTexture');
    _device._reads(texture, 'bindTexture');
    return _inner.bindTexture(shader, slot, texture, sampler: sampler);
  }

  /// Clears the resources bound, as the contract says; the pipeline and
  /// the geometry stay.
  @override
  void clearBindings() {
    _open('clearBindings');
    _inner.clearBindings();
  }

  @override
  void draw({int instanceCount = 1, int firstIndex = 0, int? indexCount}) {
    _drawing('draw', needsVertices: true);
    _inner.draw(
      instanceCount: instanceCount,
      firstIndex: firstIndex,
      indexCount: indexCount,
    );
  }

  @override
  void drawIndexed(IndexedDraw draw) {
    _drawing('drawIndexed');
    _inner.drawIndexed(draw);
  }

  @override
  void multiDraw(List<IndexedDraw> draws) {
    _drawing('multiDraw');
    _inner.multiDraw(draws);
  }

  @override
  void multiDrawIndirect(
    StorageBuffer arguments,
    int drawCount, {
    int offsetInBytes = 0,
    StorageBuffer? countBuffer,
    int countOffsetInBytes = 0,
  }) {
    _drawing('multiDrawIndirect');
    _live(arguments, 'multiDrawIndirect');
    _device._reads(arguments, 'multiDrawIndirect');
    if (countBuffer != null) {
      _live(countBuffer, 'multiDrawIndirect');
      _device._reads(countBuffer, 'multiDrawIndirect');
    }
    _inner.multiDrawIndirect(
      arguments,
      drawCount,
      offsetInBytes: offsetInBytes,
      countBuffer: countBuffer,
      countOffsetInBytes: countOffsetInBytes,
    );
  }

  @override
  void executeBundles(List<RenderBundle> bundles) {
    _open('executeBundles');
    for (final bundle in bundles) {
      _live(bundle, 'executeBundles');
    }
    _inner.executeBundles(bundles);
  }

  @override
  void beginPipelineStatisticsQuery(QuerySet querySet, int queryIndex) {
    _open('beginPipelineStatisticsQuery');
    _live(querySet, 'beginPipelineStatisticsQuery');
    _inner.beginPipelineStatisticsQuery(querySet, queryIndex);
  }

  @override
  void endPipelineStatisticsQuery() {
    _open('endPipelineStatisticsQuery');
    _inner.endPipelineStatisticsQuery();
  }

  @override
  void setDepthBias(DepthBias bias) {
    _open('setDepthBias');
    _inner.setDepthBias(bias);
  }

  @override
  void setColorWriteMask(ColorWriteMask mask, {int attachment = 0}) {
    _open('setColorWriteMask');
    _inner.setColorWriteMask(mask, attachment: attachment);
  }

  @override
  void setDepthClamp({required bool enabled}) {
    _open('setDepthClamp');
    _inner.setDepthClamp(enabled: enabled);
  }

  @override
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open('bindStorageBuffer');
    _live(buffer, 'bindStorageBuffer');
    _device._uses(buffer, 'bindStorageBuffer');
    return _inner.bindStorageBuffer(
      shader,
      name,
      buffer,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }

  @override
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) {
    _open('bindStorageTexture');
    _live(texture, 'bindStorageTexture');
    if (access == StorageTextureAccess.readOnly) {
      _device._reads(texture, 'bindStorageTexture');
    } else {
      _device._writes(texture, 'bindStorageTexture');
    }
    return _inner.bindStorageTexture(
      shader,
      name,
      texture,
      mipLevel: mipLevel,
      access: access,
    );
  }

  @override
  bool bindUniformBytes(ShaderHandle shader, String blockName, ByteData bytes) {
    _open('bindUniformBytes');
    return _inner.bindUniformBytes(shader, blockName, bytes);
  }

  @override
  bool bindUniformBuffer(
    ShaderHandle shader,
    String blockName,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open('bindUniformBuffer');
    _live(buffer, 'bindUniformBuffer');
    _device._reads(buffer, 'bindUniformBuffer');
    return _inner.bindUniformBuffer(
      shader,
      blockName,
      buffer,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }

  @override
  void drawIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) {
    _drawing('drawIndirect');
    _live(arguments, 'drawIndirect');
    _device._reads(arguments, 'drawIndirect');
    _inner.drawIndirect(arguments, offsetInBytes: offsetInBytes);
  }

  @override
  void drawNonIndexed({
    required int vertexCount,
    int firstVertex = 0,
    int instanceCount = 1,
    int firstInstance = 0,
  }) {
    _drawing('drawNonIndexed');
    _inner.drawNonIndexed(
      vertexCount: vertexCount,
      firstVertex: firstVertex,
      instanceCount: instanceCount,
      firstInstance: firstInstance,
    );
  }

  @override
  void beginOcclusionQuery(int queryIndex) {
    _open('beginOcclusionQuery');
    _inner.beginOcclusionQuery(queryIndex);
  }

  @override
  void endOcclusionQuery() {
    _open('endOcclusionQuery');
    _inner.endOcclusionQuery();
  }

  @override
  void pushDebugGroup(String label) {
    _open('pushDebugGroup');
    _inner.pushDebugGroup(label);
  }

  @override
  void popDebugGroup() {
    _open('popDebugGroup');
    _inner.popDebugGroup();
  }

  @override
  void insertDebugMarker(String label) {
    _open('insertDebugMarker');
    _inner.insertDebugMarker(label);
  }

  @override
  void submit() {
    _close();
    _inner.submit();
  }
}

/// A compute pass of [_device]'s.
final class _ValidatingCompute extends ComputeEncoder with _Tracked {
  _ValidatingCompute(this._device, this._inner, this.what);

  @override
  final ValidatingDevice _device;
  final ComputeEncoder _inner;

  @override
  final String what;

  bool _pipeline = false;

  @override
  void bindPipeline(ComputePipelineHandle pipeline) {
    _open('bindPipeline');
    _device._live(pipeline, 'bindPipeline');
    _pipeline = true;
    _inner.bindPipeline(pipeline);
  }

  @override
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open('bindStorageBuffer');
    _device
      .._live(buffer, 'bindStorageBuffer')
      .._uses(buffer, 'bindStorageBuffer');
    return _inner.bindStorageBuffer(
      shader,
      name,
      buffer,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }

  @override
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  }) {
    _open('bindTexture');
    _device
      .._live(texture, 'bindTexture')
      .._reads(texture, 'bindTexture');
    return _inner.bindTexture(shader, slot, texture, sampler: sampler);
  }

  @override
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) {
    _open('bindStorageTexture');
    _device._live(texture, 'bindStorageTexture');
    if (access == StorageTextureAccess.readOnly) {
      _device._reads(texture, 'bindStorageTexture');
    } else {
      _device._writes(texture, 'bindStorageTexture');
    }
    return _inner.bindStorageTexture(
      shader,
      name,
      texture,
      mipLevel: mipLevel,
      access: access,
    );
  }

  @override
  bool bindUniformBytes(ShaderHandle shader, String blockName, ByteData bytes) {
    _open('bindUniformBytes');
    return _inner.bindUniformBytes(shader, blockName, bytes);
  }

  @override
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  ) {
    _open('bindUniformBlock');
    return _inner.bindUniformBlock(shader, blockName, members);
  }

  @override
  void dispatch(int x, [int y = 1, int z = 1]) {
    _open('dispatch');
    if (!_pipeline) {
      _device._violate(
        HalRule.drawWithoutPipeline,
        'dispatch',
        'no compute pipeline is bound in $what',
      );
    }
    _inner.dispatch(x, y, z);
  }

  @override
  void dispatchIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) {
    _open('dispatchIndirect');
    _device
      .._live(arguments, 'dispatchIndirect')
      .._reads(arguments, 'dispatchIndirect');
    _inner.dispatchIndirect(arguments, offsetInBytes: offsetInBytes);
  }

  @override
  void beginPipelineStatisticsQuery(QuerySet querySet, int queryIndex) {
    _open('beginPipelineStatisticsQuery');
    _inner.beginPipelineStatisticsQuery(querySet, queryIndex);
  }

  @override
  void endPipelineStatisticsQuery() {
    _open('endPipelineStatisticsQuery');
    _inner.endPipelineStatisticsQuery();
  }

  @override
  void pushDebugGroup(String label) {
    _open('pushDebugGroup');
    _inner.pushDebugGroup(label);
  }

  @override
  void popDebugGroup() {
    _open('popDebugGroup');
    _inner.popDebugGroup();
  }

  @override
  void insertDebugMarker(String label) {
    _open('insertDebugMarker');
    _inner.insertDebugMarker(label);
  }

  @override
  void submit() {
    _close();
    _inner.submit();
  }
}

/// A transfer pass of [_device]'s.
final class _ValidatingTransfer extends TransferEncoder with _Tracked {
  _ValidatingTransfer(this._device, this._inner, this.what);

  @override
  final ValidatingDevice _device;
  final TransferEncoder _inner;

  @override
  final String what;

  void _copy(Object from, Object to, String call) {
    _open(call);
    _device
      .._live(from, call)
      .._live(to, call)
      .._reads(from, call)
      .._writes(to, call);
  }

  @override
  void copyBufferToBuffer(
    StorageBuffer source,
    int sourceOffset,
    StorageBuffer destination,
    int destinationOffset,
    int size,
  ) {
    _copy(source, destination, 'copyBufferToBuffer');
    _device
      .._range(source, sourceOffset, size, 'copyBufferToBuffer')
      .._range(destination, destinationOffset, size, 'copyBufferToBuffer');
    _inner.copyBufferToBuffer(
      source,
      sourceOffset,
      destination,
      destinationOffset,
      size,
    );
  }

  @override
  void clearBuffer(
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    _open('clearBuffer');
    _device
      .._live(buffer, 'clearBuffer')
      .._range(
        buffer,
        offsetInBytes,
        sizeInBytes ?? buffer.lengthInBytes - offsetInBytes,
        'clearBuffer',
      )
      .._writes(buffer, 'clearBuffer');
    _inner.clearBuffer(
      buffer,
      offsetInBytes: offsetInBytes,
      sizeInBytes: sizeInBytes,
    );
  }

  @override
  void copyTextureToTexture(
    TextureCopyLocation source,
    TextureCopyLocation destination, {
    required int width,
    required int height,
    int depthOrArrayLayers = 1,
  }) {
    _copy(source.texture, destination.texture, 'copyTextureToTexture');
    _inner.copyTextureToTexture(
      source,
      destination,
      width: width,
      height: height,
      depthOrArrayLayers: depthOrArrayLayers,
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
    _copy(source, destination.texture, 'copyBufferToTexture');
    _inner.copyBufferToTexture(
      source,
      layout,
      destination,
      width: width,
      height: height,
      depthOrArrayLayers: depthOrArrayLayers,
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
    _copy(source.texture, destination, 'copyTextureToBuffer');
    _inner.copyTextureToBuffer(
      source,
      destination,
      layout,
      width: width,
      height: height,
      depthOrArrayLayers: depthOrArrayLayers,
    );
  }

  @override
  void resolveTexture(
    TextureCopyLocation source,
    TextureCopyLocation destination,
  ) {
    _copy(source.texture, destination.texture, 'resolveTexture');
    _inner.resolveTexture(source, destination);
  }

  @override
  void pushDebugGroup(String label) {
    _open('pushDebugGroup');
    _inner.pushDebugGroup(label);
  }

  @override
  void popDebugGroup() {
    _open('popDebugGroup');
    _inner.popDebugGroup();
  }

  @override
  void insertDebugMarker(String label) {
    _open('insertDebugMarker');
    _inner.insertDebugMarker(label);
  }

  @override
  void submit() {
    _close();
    _inner.submit();
  }
}
