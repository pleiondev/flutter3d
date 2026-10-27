/// WebGPU as an implementation of [GraphicsDevice].
///
/// The fourth backend, and the first one whose API disagrees with the contract
/// about *when* a pipeline exists. Where the two models differ the difference
/// is written down at the line where it bites; the largest of them is
/// `webgpu_encoder.dart`, and the second largest is the buffer lifetime scheme
/// at the top of `webgpu_resources.dart`.
///
/// Split by cohesive concern, the way `webgl_device.dart` is: [WebGpuTexture]
/// and [WebGpuGeometry] are the value types a handle carries
/// (`webgpu_types.dart`); [WebGpuShader], [WebGpuPipeline] and the libraries
/// over them are `webgpu_shaders.dart` and `webgpu_loaded_shaders.dart`;
/// allocation and teardown are `webgpu_resources.dart`;
/// [WebGpuPipelineSignature] and the map behind it are
/// `webgpu_pipeline_cache.dart`; [WebGpuEncoder] — one pass, accumulated and
/// resolved at the draw — is `webgpu_encoder.dart`.
///
/// **This device is itself the shader libraries' compiler.** They are written
/// without a browser binding so that name resolution, the vertex layout
/// arithmetic and every refusal can be asserted on the VM; the one thing they
/// cannot do without a device is turn WGSL into a module, and they reach it
/// through [WgslModuleCompiler], which this class implements over
/// `GPUDevice.createShaderModule`. Both libraries — the engine's own stages and
/// one loaded from a bundle — are handed this same seam, which is why
/// [loadShaders] is four lines.
///
/// **A few lines of DOM binding live here rather than in
/// `webgpu_interop.dart`.** This package depends on neither `package:web` nor
/// anything else that would hand it an element, and what presenting needs is
/// exactly three things: make a canvas, size it, and set five CSS properties on
/// it. They are private because nothing outside this file has any business
/// making the canvas a device draws into.
@JS()
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show ShaderDiagnostic;
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show EngineBundleStamp;
import 'package:web/web.dart' as web;

// Deferred: the whole engine's WGSL is most of what this package weighs in a
// web build, and a project whose hook wrote its own bundle never reads it.
import '../engine_shaders.dart' deferred as compiled;
import 'webgpu_bundle_section.dart';
import 'webgpu_compute.dart';
import 'webgpu_compute_stage.dart';
import 'webgpu_encoder.dart';
import 'webgpu_error_ledger.dart';
import 'webgpu_formats.dart';
import 'webgpu_image_decode.dart';
import 'webgpu_interop.dart';
import 'webgpu_layout_limits.dart';
import 'webgpu_loaded_shaders.dart';
import 'webgpu_pipeline_cache.dart';
import 'webgpu_project_shaders.dart';
import 'webgpu_resources.dart';
import 'webgpu_shaders.dart';
import 'webgpu_timer.dart';
import 'webgpu_transfer.dart';
import 'webgpu_types.dart';
import 'webgpu_xr.dart';

/// What this backend calls itself in a refusal.
const String _backend = 'WebGPU';

@JS('document')
external _Document get _document;

/// `window.matchMedia`, for whether the display reports a high dynamic range
/// — `R9`.
@JS('matchMedia')
external _MediaQueryList _matchMedia(String query);

extension type _MediaQueryList._(JSObject _) implements JSObject {
  external bool get matches;
}

extension type _Document._(JSObject _) implements JSObject {
  external JSObject createElement(String tag);
}

extension type _Canvas._(JSObject _) implements JSObject {
  external set width(int value);
  external set height(int value);
  // Read as well as written, because assigning either one resets the drawing
  // buffer: presenting compares before it resizes, and a frame the same size
  // as the last leaves the canvas alone.
  external int get width;
  external int get height;
  external _Style get style;
  external void remove();
}

extension type _Style._(JSObject _) implements JSObject {
  external set width(String value);
  external set height(String value);
  external set pointerEvents(String value);
  external set objectFit(String value);
  external set imageRendering(String value);
}

/// The one thing between the platform view registry and the canvas.
///
/// **The registry has no unregister and never will**, so the factory closure it
/// is handed lives for as long as the application does. What that closure holds
/// is this cell rather than the element, so `dispose` has somewhere to put a
/// null: the pin the platform keeps is then a pin on an empty box, and the
/// canvas — with the WebGPU context configured on it — is free.
///
/// The WebGL2 backend cannot do this half. Its canvas *is* the drawing surface,
/// so a factory that stopped handing it over would be a device that had already
/// stopped presenting; here the canvas only receives a copy of a finished
/// frame, and a disposed device has no frames to copy.
final class _CanvasSlot {
  _CanvasSlot(this.element);
  JSObject? element;
}

/// A bind group by what is in it, so two draws binding the same things get the
/// same group.
///
/// Identity throughout, and that is the point: a `GPUTextureView`, a
/// `GPUSampler` and a `GPUBuffer` have no value equality and want none — two
/// views of one texture are two objects a bind group tells apart. It works
/// because the things put in here are themselves cached: a texture makes its
/// view once, a sampler is one object per distinct `SamplerDescriptor`, and a
/// uniform block names the frame arena rather than a slice of it.
final class _BindGroupKey {
  _BindGroupKey(this.layout, this.resources);

  final GPUBindGroupLayout layout;
  final List<Object> resources;

  /// Whether [resource] is one of [resources], by identity.
  bool holds(Object resource) =>
      resources.any((Object held) => identical(held, resource));

  @override
  bool operator ==(Object other) {
    if (other is! _BindGroupKey) return false;
    if (!identical(other.layout, layout)) return false;
    if (other.resources.length != resources.length) return false;
    for (var i = 0; i < resources.length; i++) {
      if (!identical(other.resources[i], resources[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    identityHashCode(layout),
    Object.hashAll(resources.map(identityHashCode)),
  );
}

/// A stage pair by the identity of its two compiled modules.
final class _StagePairKey {
  const _StagePairKey(this.vertex, this.fragment);

  final Object vertex;
  final Object fragment;

  @override
  bool operator ==(Object other) =>
      other is _StagePairKey &&
      identical(other.vertex, vertex) &&
      identical(other.fragment, fragment);

  @override
  int get hashCode =>
      Object.hash(identityHashCode(vertex), identityHashCode(fragment));
}

/// WebGPU as a [GraphicsDevice], and as the compiler its shader libraries reach
/// a browser through.
final class WebGpuDevice extends GraphicsDevice
    with
        WgslModuleCompiler,
        EncodedImageUpload,
        PlatformTextures<web.HTMLVideoElement> {
  WebGpuDevice._(this._gpuDevice, this._canvas, this._context, this._stages)
    : _slot = _CanvasSlot(_canvas),
      _uniformArena = WebGpuFrameArena(
        _gpuDevice,
        usage: GpuBufferUsage.uniform,
        // Every implementation so far reports 256 for
        // `minUniformBufferOffsetAlignment`, and a dynamic offset that is not a
        // multiple of it is refused. Stated as a constant rather than read from
        // `limits` because a device that reported less would still accept 256,
        // and one that reported more is a device this arena would have to be
        // rebuilt for anyway.
        alignment: 256,
        label: 'flutter3d uniforms',
      ),
      _vertexArena = WebGpuFrameArena(
        _gpuDevice,
        usage: GpuBufferUsage.vertex,
        alignment: 4,
        label: 'flutter3d vertices',
      ),
      _indexArena = WebGpuFrameArena(
        _gpuDevice,
        usage: GpuBufferUsage.index,
        alignment: 4,
        label: 'flutter3d indices',
      ) {
    _zeroBlock = _gpuDevice.createBuffer(
      GPUBufferDescriptor(
        // 64 KiB is `maxUniformBufferBindingSize`'s guaranteed floor, so no
        // block a shader can declare is larger than this and one buffer covers
        // every unbound one. A WebGPU buffer starts zeroed, which is what makes
        // the fallback read like GL's: a block nobody filled is zeros rather
        // than whatever the last draw left in the arena.
        size: 1 << 16,
        usage: GpuBufferUsage.uniform | GpuBufferUsage.copyDst,
        label: 'flutter3d unbound block',
      ),
    );
    _watchBrowser();
  }

  // ------------------------------------------------------- what it can do

  /// Every capability, decided once from what the device was granted — see
  /// `webgpuDeviceFeatures`, which is where each answer and each absence is
  /// explained, and which runs on the VM.
  ///
  /// The answers the `supportsX` getters gave before 1.0 are these, read
  /// through `DeviceCapabilityForwarders`, and none of them moved:
  ///
  ///  * **`gpu-timestamps` and `timestamp-query`** where the adapter granted
  ///    `timestamp-query` — `H2`, written per labelled pass and read back a
  ///    frame or two later.
  ///  * **`compute`** always — `H6`: storage buffers, _pipelines built from the
  ///    generated compute table, passes encoded as they go, and a readback
  ///    through a mappable staging buffer.
  ///  * **`float32-filterable`** where the adapter granted it, which [open]
  ///    asks for whenever it is offered; `float32-renderable` is core, so
  ///    `supportsFloat32Filtering` answers exactly what it did.
  ///  * **`independent-blend`** always: every colour target in a WebGPU
  ///    pipeline carries its own equation, and the pipeline signature keys on
  ///    the list of them, so the index has always been honoured here — `R8`
  ///    only asked.
  ///  * **`offscreen-multisample`, `stencil`, `manual-mipmaps`** always.
  ///  * **`blend-constant` never, and the absence is a finding rather than a
  ///    limitation.** See `WebGpuEncoder.setBlendColor`, which is the refusal
  ///    it promises.
  ///  * **`wireframe` never**: WebGPU has no polygon fill mode at all. A
  ///    wireframe here is line primitives and an index buffer built for them,
  ///    which is the renderer's decision — the same answer WebGL2 gives for the
  ///    same reason.
  ///  * **`alpha-to-coverage`** always — `P7`: a pipeline's
  ///    `alphaToCoverageEnabled`, wherever the pass multisamples, which the
  ///    scene pass does at four.
  ///  * **`cube-textures`** always: a cube is a six-layer texture with a
  ///    `"cube"` view over it, and the sky pass needs one.
  ///  * **`render-to-mip-level`** always, and what it turns on is reflection
  ///    probes.
  ///
  /// **The false `render-to-mip-level` used to be was honest when it was
  /// written and had stopped being so.** It was written beside a
  /// [createCubeRenderTarget] that answered null: a probe needs a cube to draw
  /// six views into *and* a chain to convolve them down,
  /// `ReflectionProbeNode.supportedOn` asks for both, and answering yes to the
  /// second while the first was missing would have handed the renderer a probe
  /// and got a crash where a skip belonged. The cube arrived later — the
  /// conformance suite would not let `supportsCubeTextures` promise a face a
  /// pass could name and then hand back nothing — and the answer stayed false,
  /// which by then described no missing work at all. A refusal that outlives
  /// its reason is worse than the gap it once guarded, because nobody goes
  /// looking behind it.
  ///
  /// **There was nothing left to build.** The chain a probe wants is not a
  /// `generateMipmap` — this API has none, and the engine never asks a device
  /// for one. `Renderer._prefilterProbe` writes every level itself, as an
  /// ordinary full-screen pass whose colour target names a face and a level,
  /// and on this backend both of those are one mechanism: `baseArrayLayer`
  /// picks the face and `baseMipLevel` picks the level on a plain 2D view,
  /// which `WebGpuTexture.attachmentView` has always made. The pass's initial
  /// viewport covers the *level* rather than the texture, because WebGPU takes
  /// it from the view's own size, so §7.2's last rule needs no arithmetic here
  /// either.
  ///
  /// What said so is the picture rather than the reading: `probe-car` records
  /// through this backend and lands on Impeller's reference at nought of a
  /// hundred and seventy-two thousand eight hundred pixels, worst channel zero.
  /// `test/reflection_probe_test.dart` asks the question the capability
  /// actually promises: that a mirror ball between a red wall and a blue one
  /// shows each on its own side.
  @override
  late final DeviceFeatures features = webgpuDeviceFeatures(
    granted: (String feature) => _gpuDevice.features.has(feature),
  );

  /// The device's own limits, as granted — [open] asks for no raised ones,
  /// so these are what the adapter gives every device by default — with
  /// three answers of this backend's own:
  ///
  ///  * **`maxColorAttachments` is four — `gfx-50n`.** The specification's
  ///    guaranteed floor, which no device may report below. A constant rather
  ///    than the device's number, because here the floor is the promise and
  ///    it is what `maxColorAttachments` has always answered: a WebGPU device
  ///    that offered fewer would not be a WebGPU device.
  ///  * **`maxSamplerAnisotropy` is sixteen**, which is what this API's
  ///    `maxAnisotropy` tops out at. A sampler asking for more is clamped by
  ///    [_samplerFor] rather than refused.
  ///  * **`maxSampleCount` is four**, the only count above one WebGPU offers.
  @override
  late final DeviceLimits limits = () {
    final l = _gpuDevice.limits;
    return DeviceLimits(
      maxTextureDimension1D: l.maxTextureDimension1D,
      maxTextureDimension2D: l.maxTextureDimension2D,
      maxTextureDimension3D: l.maxTextureDimension3D,
      maxTextureArrayLayers: l.maxTextureArrayLayers,
      maxColorAttachments: 4,
      maxColorAttachmentBytesPerSample: l.maxColorAttachmentBytesPerSample,
      maxSampleCount: 4,
      maxSamplerAnisotropy: 16,
      maxBindGroups: l.maxBindGroups,
      maxSampledTexturesPerShaderStage: l.maxSampledTexturesPerShaderStage,
      maxSamplersPerShaderStage: l.maxSamplersPerShaderStage,
      maxStorageBuffersPerShaderStage: l.maxStorageBuffersPerShaderStage,
      maxStorageTexturesPerShaderStage: l.maxStorageTexturesPerShaderStage,
      maxUniformBuffersPerShaderStage: l.maxUniformBuffersPerShaderStage,
      maxUniformBufferBindingSize: l.maxUniformBufferBindingSize,
      maxStorageBufferBindingSize: l.maxStorageBufferBindingSize,
      maxBufferSize: l.maxBufferSize,
      minUniformBufferOffsetAlignment: l.minUniformBufferOffsetAlignment,
      minStorageBufferOffsetAlignment: l.minStorageBufferOffsetAlignment,
      maxVertexBuffers: l.maxVertexBuffers,
      maxVertexAttributes: l.maxVertexAttributes,
      maxVertexBufferArrayStride: l.maxVertexBufferArrayStride,
      maxInterStageShaderVariables: l.maxInterStageShaderVariables,
      maxComputeWorkgroupStorageSize: l.maxComputeWorkgroupStorageSize,
      maxComputeInvocationsPerWorkgroup: l.maxComputeInvocationsPerWorkgroup,
      maxComputeWorkgroupSizeX: l.maxComputeWorkgroupSizeX,
      maxComputeWorkgroupSizeY: l.maxComputeWorkgroupSizeY,
      maxComputeWorkgroupSizeZ: l.maxComputeWorkgroupSizeZ,
      maxComputeWorkgroupsPerDimension: l.maxComputeWorkgroupsPerDimension,
    );
  }();

  final Map<TextureFormat, TextureFormatSupport> _formatSupport =
      <TextureFormat, TextureFormatSupport>{};

  final StreamController<GpuFrameTimings> _timings =
      StreamController<GpuFrameTimings>.broadcast();
  late final WebGpuTimer _timer = WebGpuTimer(_gpuDevice);

  /// Whether this frame's labelled passes are timed: while something listens
  /// on [gpuTimings], on a device that grants the timestamps.
  bool get _timing =>
      _timings.hasListener && features.has(DeviceFeature.gpuTimestamps);

  /// Hands one frame's timings to [gpuTimings], unless the device was
  /// disposed while the GPU was still writing them.
  void _reportTimings(GpuFrameTimings timings) {
    if (!_timings.isClosed) _timings.add(timings);
  }

  /// The staging buffers [readBuffer] and a read [mapBuffer] copy through,
  /// kept between reads — since 1.0.0-rc.1.
  late final WebGpuStagingPool _staging = WebGpuStagingPool(_gpuDevice);

  late final bool _hdrDisplay = () {
    try {
      return _matchMedia('(dynamic-range: high)').matches;
    } on Object {
      return false;
    }
  }();

  /// The format the canvas is configured for now: the frame's, since
  /// presenting is a copy and a copy needs the two to match.
  TextureFormat _canvasFormat = TextureFormat.r8g8b8a8UNormInt;

  /// The browser's device. The encoder beside this one records into it,
  /// through [WebGpuDeviceInternals].
  final GPUDevice _gpuDevice;

  final _Canvas _canvas;

  final GPUCanvasContext _context;

  final _CanvasSlot _slot;

  final WebGpuSectionStages _stages;

  /// The engine's stages this device was opened over: those [open] was
  /// handed, else the `webgpu` section of the project's bundle, else the
  /// table this package was compiled with — since 1.0.0-rc.3.
  ///
  /// What `webGpuMaterialHostOf` and `webGpuFullscreenUvLocationOf` take,
  /// so a material loaded while the game runs is spliced into the stage
  /// this device draws with. **Handing these over is also what keeps the
  /// compiled table out of a page that never reads it**: the calls that
  /// default to the table name it, and dart2js then ships all of it in
  /// `main.dart.js` beside the project's bundle.
  WebGpuSectionStages get engineStages => _stages;

  /// The engine's own stages, compiled on first use.
  ///
  /// **Lazy, where the first version of this file compiled all thirty-nine at
  /// `create`.** A scene binds a handful of them, and compiling the rest is a
  /// pause the frame pays for shaders it never draws with. `late final` rather
  /// than an initialiser because the library is handed `this` as its compiler,
  /// and `this` does not exist yet in an initialiser list.
  late final WebGpuShaderLibrary _library = WebGpuShaderLibrary(this, _stages);

  /// Where a uniform block written this frame lands. See
  /// `webgpu_resources.dart` for why one arena reset per frame is safe.
  final WebGpuFrameArena _uniformArena;

  /// The buffers a uniform block is filled in before `queue.writeBuffer`
  /// copies it, one per block size, for the device's life.
  final UniformScratch _uniformScratch = UniformScratch();

  /// Where `PassEncoder.bindVertexData`'s bytes land.
  final WebGpuFrameArena _vertexArena;

  /// Where `PassEncoder.bindIndexData`'s bytes land.
  final WebGpuFrameArena _indexArena;

  /// Real _pipelines, by the signature that produced each. Shared across passes:
  /// the signature already carries the attachment formats and the sample count.
  final WebGpuPipelineCache<GPURenderPipeline> _pipelines =
      WebGpuPipelineCache<GPURenderPipeline>();

  final Map<_StagePairKey, WebGpuBindingLayouts> _bindingLayouts =
      <_StagePairKey, WebGpuBindingLayouts>{};

  final Map<SamplerDescriptor, GPUSampler> _samplers =
      <SamplerDescriptor, GPUSampler>{};

  final Map<_BindGroupKey, GPUBindGroup> _bindGroups =
      <_BindGroupKey, GPUBindGroup>{};

  final List<WebGpuTexture> _textures = <WebGpuTexture>[];

  /// The mip pass for browser-decoded images, made on the first one.
  late final WebGpuMipBuilder _mips = WebGpuMipBuilder(_gpuDevice);
  final List<GPUBuffer> _buffers = <GPUBuffer>[];

  late final GPUBuffer _zeroBlock;

  bool _disposed = false;

  // -------------------------------------------------------- error scopes

  /// Every verdict the browser still owes and every complaint it made, handed
  /// over at [beginFrame] — see `webgpu_error_ledger.dart`.
  final WebGpuErrorLedger _ledger = WebGpuErrorLedger(backend: _backend);

  /// The stage pairs whose bind group layouts were refused, and why — see
  /// [_bindingsFor]. Kept for the device's life: a pair's modules are the
  /// library's, and a reload that fixes a stage compiles new ones, which are
  /// a new pair.
  final WebGpuLayoutRefusals _layoutRefusals = WebGpuLayoutRefusals();

  /// What [webgpuLayoutProblem] holds a layout to: the limits this device
  /// was granted.
  late final WebGpuLayoutLimits _layoutLimits = () {
    final l = _gpuDevice.limits;
    return WebGpuLayoutLimits(
      maxBindGroups: l.maxBindGroups,
      maxDynamicUniformBuffersPerPipelineLayout:
          l.maxDynamicUniformBuffersPerPipelineLayout,
      maxUniformBuffersPerShaderStage: l.maxUniformBuffersPerShaderStage,
      maxSampledTexturesPerShaderStage: l.maxSampledTexturesPerShaderStage,
      maxSamplersPerShaderStage: l.maxSamplersPerShaderStage,
    );
  }();

  final Set<String> _reportedUnbound = <String>{};

  final Map<_BlankKey, WebGpuTexture> _blanks = <_BlankKey, WebGpuTexture>{};

  /// What an unbound comparison slot samples with: a comparison slot takes a
  /// comparison sampler, whatever is behind it.
  static const SamplerDescriptor _blankComparison = SamplerDescriptor(
    compare: CompareFunction.lessEqual,
  );
  // ------------------------------------------------------------- resources

  /// Whether `deviceTransient` targets are allocated as WebGPU transient
  /// attachments — `H7`. Asked of the browser once, since the answer is a
  /// property of its API and not of this device.
  late final bool _transientAttachments = gpuKnowsTransientAttachments();

  /// How many live handles stand for each pair and layout; see
  /// [releasePipeline].
  final WebGpuPipelineHolders _holders = WebGpuPipelineHolders();

  /// The stages each live handle [createPipeline] made stands for, taken out
  /// at its release so a second release counts nothing.
  final Expando<WebGpuStages> _heldStages = Expando<WebGpuStages>(
    'held stages',
  );

  /// How many draw states [createPipelineAsync] warms a new pair in, at most:
  /// the most recently built distinct ones.
  static const int warmStateLimit = 32;

  /// The draw states this device has built a pipeline in, by
  /// `WebGpuDrawState.stateKey`, oldest first.
  final Map<Object, WebGpuDrawState> _drawStates = <Object, WebGpuDrawState>{};

  int _warmed = 0;

  int _warmRefused = 0;

  /// Whether a draw that meets a state no pipeline was built in yet builds
  /// it off the frame, through `createRenderPipelineAsync`, and is skipped
  /// until it arrives — for one frame at most, after which it is built in
  /// place (`WebGpuPipelineCache.forDraw`).
  ///
  /// **Null, the default, defers once this device has shown a frame**
  /// ([copyToCanvas]). Before that nothing is on the screen to stutter, and
  /// a frame drawn once and read back — a golden, a thumbnail, a capture —
  /// would come back without the draws it met first; after it, a level that
  /// brings in a new material no longer stalls the frame that draws it
  /// first. True defers from the first frame and false never does.
  bool? deferPipelineBuilds;

  /// Whether [copyToCanvas] has run.
  bool _presented = false;

  /// The frame being drawn, counted by [beginFrame], which is how a draw
  /// waiting on a build knows a frame has gone by.
  int _frame = 0;

  int _deferredDraws = 0;

  int _deferredBuilds = 0;

  bool _isLost = false;

  final StreamController<DeviceLoss> _lost =
      StreamController<DeviceLoss>.broadcast();

  final StreamController<DeviceError> _deviceErrors =
      StreamController<DeviceError>.broadcast();

  /// The platform view type this device's canvas is registered under.
  ///
  /// The registry has no unregister and never will, so the factory closure
  /// outlives [dispose] whatever anybody does. What it holds is [_CanvasSlot]
  /// rather than the element, so the pin the platform keeps is a pin on a box
  /// this device is able to empty — which, together with unconfiguring the
  /// context and destroying the device, is a genuinely complete teardown. The
  /// WebGL2 backend cannot get that far and says so.
  late final String viewType = _register();

  /// The formats [_readConverted] will draw into an eight-bit target rather
  /// than refuse.
  ///
  /// **The float ones and only those**, because they are the ones the contract
  /// sends here: the whole of a float target is converted. The one-channel
  /// float comes back as `(r, 0, 0, 1)`, which is what a shader sampling it
  /// reads and so is not an invention.
  ///
  /// The eight-bit and two-channel `UNormInt` layouts are deliberately absent.
  /// Nothing in the engine renders into `r8unorm` or `rg8unorm` and reads it
  /// back, so a conversion for them would be a path with no caller and no test —
  /// and the question of what the other three backends put in the missing
  /// channels has never been asked, let alone answered the same way three times.
  static const Set<TextureFormat> _convertibleFormats = <TextureFormat>{
    TextureFormat.r16g16b16a16Float,
    TextureFormat.r32g32b32a32Float,
    TextureFormat.r32Float,
    TextureFormat.r11g11b10UFloat,
  };

  /// The conversion shader, compiled once for the life of the device.
  ///
  /// Written here rather than taken from the stage table, deliberately: this
  /// device is opened over whatever [WebGpuSectionStages] it is handed — the
  /// conformance harness hands it one, a game hands it another — so a readback
  /// that named an engine stage would work in one of those and not the other.
  /// Nine lines of WGSL that belong to the backend are the smaller dependency.
  ///
  /// [compileModule] is the same seam every other module goes through, so a
  /// browser's opinion of this text reaches [debugDrainErrors] like any other.
  ///
  /// **`textureLoad` and no sampler at all**, which is what keeps the whole
  /// question of filtering — and of `float32-filterable` — out of the picture:
  /// the target is the source's own size, `@builtin(position)` in a WebGPU
  /// fragment stage is the framebuffer coordinate with the origin at the top
  /// left, and `textureLoad` takes texel coordinates from the same corner. One
  /// texel in, one texel out, and nothing to turn over.
  ///
  /// **The clamp is the colour target's rather than this shader's**, and it was
  /// written here first: `return clamp(texel, ...)` survived being deleted,
  /// because writing an `f32` into an `rgba8unorm` attachment is specified to
  /// clamp to `[0, 1]` before it quantises. So the range is held by the choice
  /// of intermediate format, which is the thing `a value outside the range
  /// clamps rather than wrapping` actually guards.
  late final GPUShaderModule _conversionModule =
      compileModule('readback conversion', r'''
@group(0) @binding(0) var source: texture_2d<f32>;

@vertex
fn vs_main(@builtin(vertex_index) index: u32) -> @builtin(position) vec4<f32> {
    let x = f32(i32(index) / 2) * 4.0 - 1.0;
    let y = f32(i32(index) & 1) * 4.0 - 1.0;
    return vec4<f32>(x, y, 0.0, 1.0);
}

@fragment
fn fs_main(@builtin(position) at: vec4<f32>) -> @location(0) vec4<f32> {
    return textureLoad(source, vec2<i32>(at.xy), 0);
}
''')
          as GPUShaderModule;

  final Map<String, GPUBindGroupLayout> _conversionLayouts =
      <String, GPUBindGroupLayout>{};

  final Map<String, GPURenderPipeline> _conversionPipelines =
      <String, GPURenderPipeline>{};

  /// What [format] can be used for on what this device was granted — see
  /// `webgpuTextureFormatSupport`. Its `sampled` is what
  /// `supportsTextureFormat` answers.
  ///
  /// **Two questions, and the second is asked of the device rather than of a
  /// table.** A spelling is not permission: `bc7-rgba-unorm` is a name the
  /// specification defines and a device that did not request
  /// `texture-compression-bc` refuses it at allocation and at sampling alike.
  /// [open] asks the adapter which of the three families it carries and
  /// requests exactly those, so what came back is what this reads —
  /// `_gpuDevice.features`, not the list of wants. A device may be granted less
  /// than it asked for, and a capability answering from a wish is how a loader
  /// is told to upload a texture the browser will not take.
  ///
  /// Three formats answer none whatever any adapter carries —
  /// [TextureFormat.a8UNormInt] and the two HDR ASTC layouts — because WebGPU
  /// has no spelling for them at all. See [gpuTextureFormat], which is where
  /// that is written down.
  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      _formatSupport[format] ??= webgpuTextureFormatSupport(
        format,
        granted: (String feature) => _gpuDevice.features.has(feature),
      );

  @override
  Stream<GpuFrameTimings> get gpuTimings => _timings.stream;

  /// What it offers beyond the HAL: [WebGpuXrCanvas], the canvas a WebXR
  /// session copies its frames from.
  @override
  late final Iterable<DeviceExtension> extensions = <DeviceExtension>[
    webGpuXrCanvasOf(this),
  ];

  @override
  ComputePipelineHandle createComputePipeline(ShaderHandle shader) {
    final stage = shader.backend;
    if (stage is! WebGpuComputeShader) {
      throw ArgumentError.value(
        shader.name,
        'shader',
        'is not a compute stage on this device',
      );
    }
    return wrapComputePipeline(
      owner: this,
      backend: _guard(
        'the compute pipeline for ${shader.name}',
        () => webgpuCreateComputePipeline(_gpuDevice, stage),
      ),
      shader: shader,
    );
  }

  /// [createComputePipeline] through `createComputePipelineAsync`: a compute
  /// pipeline has no draw state, so the whole of it is realised here, off
  /// the calling turn, and a pipeline the browser refuses completes the
  /// future with the error rather than surfacing later at
  /// [debugDrainErrors].
  @override
  Future<ComputePipelineHandle> createComputePipelineAsync(
    ShaderHandle shader,
  ) async {
    final stage = shader.backend;
    if (stage is! WebGpuComputeShader) {
      throw ArgumentError.value(
        shader.name,
        'shader',
        'is not a compute stage on this device',
      );
    }
    final pipeline = await webgpuCreateComputePipelineAsync(_gpuDevice, stage);
    return wrapComputePipeline(owner: this, backend: pipeline, shader: shader);
  }

  @override
  ComputeEncoder beginComputePass({
    String? label,
    PassTimestampWrites? timestampWrites,
  }) {
    if (timestampWrites != null) {
      features.require(DeviceFeature.timestampQuery, backend: _backend);
    }
    return WebGpuComputeEncoder(
      _gpuDevice,
      features: features,
      samplerFor: _samplerFor,
      label: label,
      timestampWrites: _timestampWritesOf(timestampWrites),
      limits: limits,
      uniforms: _uniformArena,
    );
  }

  /// The caller's [writes] as the API takes them, after the set is checked
  /// to count time.
  GPURenderPassTimestampWrites? _timestampWritesOf(
    PassTimestampWrites? writes,
  ) {
    if (writes == null) return null;
    final set = writes.querySet;
    if (set.type != QueryType.timestamp) {
      throw ArgumentError.value(
        set,
        'timestampWrites',
        'names a ${set.type.name} query set; timestamps go in a timestamp one',
      );
    }
    return gpuTimestampWrites(
      (set.backend as WebGpuQueries).set,
      writes.beginningOfPassIndex,
      writes.endOfPassIndex,
    );
  }

  @override
  Future<ByteData> readBuffer(StorageBuffer buffer) =>
      webgpuReadBuffer(_gpuDevice, buffer, staging: _staging);

  @override
  void releaseStorageBuffer(StorageBuffer buffer) =>
      (buffer.backend as WebGpuStorage).buffer.destroy();

  /// `rgba16float` on a display the browser says has a high dynamic range —
  /// `R9` — asked once, when the device is made. A frame in it is presented
  /// through a canvas configured for extended tone mapping; see
  /// [copyToCanvas].
  @override
  List<TextureFormat> get hdrOutputFormats => _hdrDisplay
      ? const <TextureFormat>[TextureFormat.r16g16b16a16Float]
      : const <TextureFormat>[];

  /// Turns [wgsl] into a `GPUShaderModule`, and asks the browser what it
  /// thought of it.
  ///
  /// **Nothing is thrown for text that does not compile, and nothing can be.**
  /// A module is created whether or not the code was valid, the same way a
  /// pipeline is created whether or not the descriptor was — and a bad shader
  /// is not an error scope's business at all: `createShaderModule` succeeds,
  /// and the complaint arrives at the first pipeline built from it as
  /// `[Invalid ShaderModule "X"] is invalid due to a previous error`, naming
  /// neither the line nor what was wrong with it. `getCompilationInfo` has the
  /// line and the column and is a promise, so the verdict cannot reach a caller
  /// standing here. It goes to [errors] at the next [beginFrame] as a
  /// [ShaderCompileException] instead (see `webgpu_error_ledger.dart`), and a
  /// test — `open_test.dart` is the one that asks a browser what it makes of
  /// the generated WGSL — reads it sooner from [debugDrainErrors]. The WGSL a
  /// translator produced is WGSL nobody typed.
  ///
  /// Every module this backend ever compiles goes through here, the engine's
  /// stages and a loaded bundle's alike, so a stage that arrives broken at half
  /// past a reload is reported in the same words as one that shipped broken.
  @override
  Object compileModule(String name, String wgsl) {
    final module = _gpuDevice.createShaderModule(
      GPUShaderModuleDescriptor(code: wgsl, label: name),
    );
    _ledger.track(
      module.getCompilationInfo().toDart.then((GPUCompilationInfo info) {
        for (final message in info.messages.toDart) {
          if (message.type != 'error') continue;
          final line = message.lineNum;
          final lines = wgsl.split('\n');
          _ledger.complainOfShader(
            name,
            'line $line, column ${message.linePos}: ${message.message}',
            // WebGPU counts both from one, and zero when it names no place.
            diagnostic: ShaderDiagnostic(
              message.message,
              line: line > 0 ? line : null,
              column: message.linePos > 0 ? message.linePos : null,
              excerpt: line > 0 && line <= lines.length
                  ? lines[line - 1]
                  : null,
            ),
          );
        }
      }),
    );
    return module;
  }

  /// Opens a device over a canvas of [width] by [height], with the engine's
  /// own [stages] unless others are given — WGSL translated from
  /// `flutter3d_shaders`, beside the reflection a `GPUShaderModule` cannot be
  /// asked for.
  ///
  /// **Without [stages], the project's own bundle comes first**: the `webgpu`
  /// section of [EngineBundleStamp.projectAsset], which `flutter3d_build`'s
  /// hook writes with the stages the project needs, read through [loadAsset]
  /// (the application's asset bundle when null). Where the project has no
  /// such bundle, or its bundle has no `webgpu` section (a build on a machine
  /// without glslang and naga), the table `tool/generate_shaders.dart` wrote
  /// is loaded instead, as a deferred part of the program a web build fetches
  /// only then. A bundle that is there and cannot be read is a
  /// [ShaderBundleException] naming the asset.
  ///
  /// **Asynchronous, and it is the one place the fourth backend costs anything
  /// outside itself.** `requestAdapter` and `requestDevice` are both promises,
  /// so a WebGPU device cannot be built by a constructor the way the other
  /// three are. Nothing in `flutter3d_hardware` says how a device is made — the
  /// contract starts once one exists — so this costs the contract nothing and
  /// costs whatever chooses a backend an `await`.
  ///
  /// **Throws a [DeviceUnavailableException]** for a browser with no
  /// `navigator.gpu`, for one that hands back no adapter — a machine whose GPU
  /// is blocklisted, which is the common case on an old driver and looks
  /// identical from Dart — and for a canvas that will not give a `webgpu`
  /// context. It answered null before 1.0, and `openWebGpu` turned the null
  /// into this sentence; a caller's move is still to pick another backend,
  /// which `DeviceRegistry.open` does with it.
  ///
  /// **The features are asked for rather than assumed, and only the ones this
  /// adapter admits to having.** A WebGPU device gets exactly what it requested:
  /// sampling a BC7 texture on a device that did not ask for
  /// `texture-compression-bc` is a validation error, not a slow path. The other
  /// half of that rule is the trap — `requestDevice` asked for a feature the
  /// adapter does not carry **rejects the promise** rather than handing back a
  /// device without it, so a list of wants written as a constant is a game that
  /// does not start on the first machine that lacks one of them. The adapter is
  /// asked, the intersection is requested, and [textureFormatSupport] then
  /// answers from `_gpuDevice.features` — what was granted — rather than from
  /// this list, because the two are not the same thing.
  ///
  /// **The stage-binding limits are the adapter's own** (M3): a device asked
  /// for none keeps WebGPU's minimums, 16 sampled textures and 16 samplers a
  /// stage, and the engine's `Pbr` stage alone binds most of them, so a lit model's
  /// own textures ran into a pipeline-layout limit the adapter did not have.
  /// [webgpuRequiredLimits] asks for what the adapter reports, which it
  /// always grants; what a bundle may count on everywhere is the minimum
  /// (`MaterialStageBudget`), which the build holds a material to. Since
  /// 1.0.0-rc.1 that includes the uniform blocks with a dynamic offset in
  /// one pipeline layout, and the bind groups, storage buffers and storage
  /// textures (`webgpuRequestedLimits`): every uniform block here has a
  /// dynamic offset, and a pair of 9 was refused at WebGPU's 8 on an
  /// adapter that had 10. A pair over what the adapter really has is refused
  /// once, by name and limit, on [pipelineRefusals] (see `bindingsFor`).
  ///
  /// `GpuFeature.requested` is the list: filtering of 32-bit float textures,
  /// the full-precision depth-stencil format, the three block-compression
  /// families a KTX2 asset arrives in, timestamps, and since 1.0 everything
  /// `webgpuDeviceFeatures` reports behind an adapter feature — unclipped
  /// depth, indirect first instance, dual-source and float32 blending,
  /// `rg11b10ufloat` targets, `f16`, subgroups, clip distances and
  /// multi-draw-indirect.
  ///
  /// **[request] reaches the browser**: its `powerPreference` goes to
  /// `requestAdapter` ([webgpuPowerPreference]; the browser's own default
  /// for [PowerPreference.none] and for no request — before 1.0.0-rc.2 this
  /// asked for `high-performance` whatever was wanted) and its `label`
  /// names the `GPUDevice` ([webgpuDeviceLabel]). `validation` is ignored:
  /// WebGPU always validates. Its `requiredFeatures` and `requiredLimits`
  /// are held by `DeviceRequest.checkSatisfiedBy` once the device is open.
  static Future<WebGpuDevice> open({
    required int width,
    required int height,
    WebGpuSectionStages? stages,
    Future<ByteData?> Function(String key)? loadAsset,
    DeviceRequest? request,
  }) async {
    const unavailable = DeviceUnavailableException(
      'WebGPU is not available in this browser. The engine needs '
      'navigator.gpu and an adapter it will hand out — a browser without '
      'WebGPU, and a machine whose GPU the browser has blocklisted, fail '
      'here the same way.',
      backend: _backend,
    );
    final gpu = gpuNavigator.gpu;
    if (gpu == null) throw unavailable;
    final adapter = await gpu.requestAdapter(switch (webgpuPowerPreference(
      request,
    )) {
      null => GPURequestAdapterOptions(),
      final String preference => GPURequestAdapterOptions(
        powerPreference: preference,
      ),
    }).toDart;
    if (adapter == null) throw unavailable;
    // **The stages once there is an adapter, not before.** A browser without
    // WebGPU falls back to WebGL2, and reading them first made that page
    // fetch the WebGPU bundle it can never use beside WebGL2's own.
    final engineStages = stages ?? await _engineStages(loadAsset ?? _loadAsset);
    final wanted = <String>[
      for (final feature in GpuFeature.requested)
        if (adapter.features.has(feature)) feature,
    ];
    final created = await adapter
        .requestDevice(
          GPUDeviceDescriptor(
            label: webgpuDeviceLabel(request),
            requiredFeatures: gpuStrings(wanted),
            requiredLimits: gpuRequiredLimits(
              webgpuRequiredLimits(adapter.limits),
            ),
          ),
        )
        .toDart;

    final canvas = _document.createElement('canvas') as _Canvas
      ..width = width
      ..height = height;
    final context = GpuCanvas(canvas).getContext('webgpu');
    if (context == null) {
      created.destroy();
      throw const DeviceUnavailableException(
        'WebGPU gave no `webgpu` context for the canvas.',
        backend: _backend,
      );
    }
    context.configure(
      GPUCanvasConfiguration(
        device: created,
        // **Not `getPreferredCanvasFormat`**, and that is a decision rather
        // than an oversight. Presenting here is a texture-to-texture copy, and
        // a copy demands the two formats match; the engine's frame is
        // [defaultColorFormat], so a canvas configured as the machine's
        // preferred `bgra8unorm` would need a whole blit pass to reach. The
        // browser converts on composite instead, once, off the frame's path.
        format: gpuTextureFormat(TextureFormat.r8g8b8a8UNormInt)!,
        // `COPY_DST` and not `RENDER_ATTACHMENT`, for the same reason.
        usage: GpuTextureUsage.copyDst,
        alphaMode: _canvasAlphaMode,
      ),
    );
    return WebGpuDevice._(created, canvas, context, engineStages);
  }

  /// The engine's stages for [open] handed none: the project's bundle's
  /// `webgpu` section where [load] finds one, the compiled table otherwise.
  static Future<WebGpuSectionStages> _engineStages(
    Future<ByteData?> Function(String key) load,
  ) async {
    final project = await loadProjectWebGpuStages(load);
    if (project != null) return project;
    await compiled.loadLibrary();
    return compiled.webGpuEngineShaders;
  }

  /// An asset of the application's, or null for one it does not carry.
  static Future<ByteData?> _loadAsset(String key) async {
    try {
      return await rootBundle.load(key);
    } on FlutterError {
      return null;
    } on Exception {
      return null;
    }
  }

  /// Runs [body] with a validation scope open, filing whatever the browser
  /// says in the ledger [beginFrame] empties.
  ///
  /// **Without this pair nothing WebGPU rejects can ever be seen from Dart.**
  /// The API validates asynchronously: `createRenderPipeline` hands back a
  /// pipeline object whether or not the descriptor was legal, and the complaint
  /// arrives later, on the console, where no Dart program will meet it. A
  /// backend that means to report a refusal has to bracket the call.
  ///
  /// Synchronous in and synchronous out, so the object can be handed on while
  /// the verdict settles behind it — which is what makes this affordable at
  /// all. It is used on the calls that are rare and expensive: making a
  /// texture, a buffer, a pipeline, a bind group, and submitting a pass.
  /// Wrapping a per-draw call would add a promise per draw.
  ///
  /// [refused], when given, hears the browser's verdict instead of the
  /// ledger: a pipeline the browser would not build is a refusal the frame
  /// draws past, not a complaint the next [beginFrame] throws.
  ///
  /// **Inside an application's scope** ([pushErrorScope]) that catches
  /// validation, the verdict goes to that scope instead of the ledger: this
  /// guard's own scope is the innermost, so the browser hands it the error,
  /// and the application's would otherwise never see it. The handle [body]
  /// made, when it made one of the engine's, is the error's subject.
  T _guard<T>(
    String what,
    T Function() body, {
    void Function(String message)? refused,
  }) {
    final scope = _scopes.catching(DeviceErrorKind.validation);
    _gpuDevice.pushErrorScope(GpuErrorFilter.validation);
    final T result;
    try {
      result = body();
    } catch (_) {
      // Popped either way: an unbalanced scope makes the *next* pop answer for
      // this call's errors, which reports the mistake against whatever ran
      // afterwards.
      _ledger.track(_gpuDevice.popErrorScope().toDart.then((GPUError? _) {}));
      rethrow;
    }
    final subject = switch (result) {
      TextureHandle() ||
      GeometryBuffer() ||
      StorageBuffer() ||
      PipelineHandle() ||
      ComputePipelineHandle() ||
      QuerySet() => result,
      _ => null,
    };
    final verdict = _gpuDevice.popErrorScope().toDart.then((GPUError? error) {
      if (error == null) return;
      if (refused != null) {
        refused(error.message);
      } else if (scope != null) {
        scope.file(_scopes, what, error.message, subject: subject);
      } else {
        _ledger.complain(what, error.message, subject: subject);
      }
    });
    _ledger.track(verdict);
    scope?.track(verdict);
    return result;
  }

  /// The application's scopes, beside the browser's; see [pushErrorScope].
  final WebGpuErrorScopes _scopes = WebGpuErrorScopes(backend: _backend);

  /// The browser's own scope for [filter], and one kept here that this
  /// device's guarded calls file into — since 1.0.0-rc.3. An error either
  /// catches does not reach [errors]: the browser hands an error to the
  /// innermost scope that admits it, and only an error no scope caught is
  /// `uncapturederror`.
  @override
  void pushErrorScope(DeviceErrorFilter filter) {
    _scopes.push(filter);
    _gpuDevice.pushErrorScope(filter.name);
  }

  /// What the matching [pushErrorScope] caught: the guarded calls' verdicts
  /// made inside it, then the browser's own, once every one has arrived.
  @override
  Future<List<DeviceError>> popErrorScope() => _scopes.pop(
    () => _gpuDevice.popErrorScope().toDart.then(
      (GPUError? error) => error?.message,
    ),
  );

  /// [_guard] for the browser's pipeline in one draw state, built for
  /// [handle]'s pair.
  ///
  /// **The browser answers later.** `createRenderPipeline` hands back an
  /// object whether or not it could build it, and says so on the error
  /// scope. A refusal then goes to [pipelineRefusals] against [handle] and
  /// the object leaves the cache, so the next draw in [signature]'s state
  /// builds it again — until the record leaves the pipeline refused and the
  /// encoder skips its draws. The draws already encoded with the refused
  /// object are the browser's to drop, which it does by invalidating their
  /// pass: one frame, not every frame.
  ///
  /// A pipeline refused because the browser refused its pair's layouts
  /// first is that refusal, told once for the pair ([_tellLayoutRefusal])
  /// rather than as a link failure that names no limit.
  GPURenderPipeline _guardPipeline(
    PipelineHandle handle,
    WebGpuPipelineSignature signature,
    GPURenderPipeline Function() body,
  ) => _guard(
    'the pipeline for $signature',
    body,
    refused: (String message) {
      _pipelines.forget(signature);
      final pipeline = handle.backend as WebGpuPipeline;
      if (_layoutRefusalOf(pipeline) != null) {
        _tellLayoutRefusal(handle, pipeline);
        return;
      }
      pipelineRefusals.report(
        handle,
        PipelineRefusedException(
          pipeline: handle.name,
          backend: _backend,
          reason: _isLost
              ? PipelineRefusalReason.deviceLost
              : PipelineRefusalReason.link,
          detail: message,
        ),
      );
    },
  );

  /// Everything the browser complained about since the last drain, or null when
  /// it complained about nothing.
  ///
  /// Asynchronous because the verdicts are: every scope [_guard] opened is a
  /// promise, and this waits for the ones outstanding before answering. A test
  /// that draws and then asks gets the truth, and takes what it read: the next
  /// [beginFrame] does not report it again. Production does not need to ask;
  /// [errors] carries the same complaints as typed refusals.
  Future<String?> debugDrainErrors({String where = ''}) =>
      _ledger.debugDrain(where);

  // -------------------------------------------------------- the caches

  /// The bind group layouts [pipeline]'s stage pair needs, made once.
  ///
  /// Keyed on the pair's compiled modules rather than on the pipeline object,
  /// because the layouts come out of the two stages' reflection and nothing
  /// else: two _pipelines over one pair with different vertex layouts are two
  /// _pipelines and one set of bind group layouts.
  ///
  /// **Not on the pair's name.** A reload replaces the code *and* the
  /// reflection behind a name, and a layered library answers a name the
  /// engine's library also answers; a name-keyed cache handed either of those
  /// the layouts of whichever pair was drawn first.
  ///
  /// **Null when the pair's layouts are refused**, and refused for good: by
  /// [webgpuLayoutProblem] before the browser is asked, when they are over
  /// one of this device's limits, or by the browser on the error scope. The
  /// refusal is kept in [_layoutRefusals] by the pair, which outlives every
  /// handle given back for it, so a renderer that makes and releases a
  /// pipeline over the pair every second does not make the layouts again
  /// every second and have them refused again; [_tellLayoutRefusal] reports
  /// it once.
  WebGpuBindingLayouts? _bindingsFor(WebGpuPipeline pipeline) {
    final key = _StagePairKey(pipeline.vertexModule, pipeline.fragmentModule);
    if (_layoutRefusals.isRefused(key)) return null;
    final cached = _bindingLayouts[key];
    if (cached != null) return cached;
    final problem = webgpuLayoutProblem(
      pipeline.name,
      pipeline.groups,
      _layoutLimits,
    );
    if (problem != null) {
      _layoutRefusals.refuse(key, problem);
      return null;
    }
    return _bindingLayouts[key] = _guard(
      'the bind group layouts of ${pipeline.name}',
      () => WebGpuBindingLayouts.of(
        _gpuDevice,
        pipeline,
        staticBindings: webgpuStaticBindings(
          pipeline.groups,
          _layoutLimits.maxDynamicUniformBuffersPerPipelineLayout,
        ),
      ),
      refused: (String message) => _layoutRefusals.refuse(key, message),
    );
  }

  /// Why [pipeline]'s pair has no bind group layouts on this device, or null
  /// when it has them or has not been asked for them yet.
  String? _layoutRefusalOf(WebGpuPipeline pipeline) => _layoutRefusals.reasonOf(
    _StagePairKey(pipeline.vertexModule, pipeline.fragmentModule),
  );

  /// Reports, on [pipelineRefusals] against [handle], that [pipeline]'s pair
  /// has no bind group layouts — **once per pair**, not once per handle or
  /// per draw. No rebuild changes a limit, so the pipeline is left refused at
  /// once; a later handle over the same pair is skipped at its draws without
  /// being told again.
  void _tellLayoutRefusal(PipelineHandle handle, WebGpuPipeline pipeline) {
    final reason = _layoutRefusals.tell(
      _StagePairKey(pipeline.vertexModule, pipeline.fragmentModule),
    );
    if (reason == null) return;
    pipelineRefusals.report(
      handle,
      PipelineRefusedException(
        pipeline: handle.name,
        backend: _backend,
        reason: _isLost
            ? PipelineRefusalReason.deviceLost
            : PipelineRefusalReason.other,
        detail: reason,
      ),
      retry: false,
    );
  }

  /// The sampler object for [options], made once per distinct description.
  ///
  /// **This is where all of the WebGL2 backend's sampler trouble disappears.**
  /// In GL the filter and the wrap modes are properties of the *texture*, so
  /// that backend sets four `texParameteri` on every bind and one image bound
  /// twice with two descriptions keeps whichever came last. WebGPU has real
  /// sampler objects compared by value, `SamplerDescriptor` already is a value,
  /// and so a map is the whole of it.
  ///
  /// [SamplerDescriptor.anisotropy] is clamped to `limits.maxSamplerAnisotropy` rather than
  /// refused, which is the contract's own rule: a caller may ask for sixteen
  /// without asking first.
  ///
  /// Since 1.0 every field reaches the descriptor: the third axis is
  /// [SamplerDescriptor.depthAddressMode] (a 2D or cube texture ignores it, so
  /// no existing sampler samples differently), the level clamps are the
  /// options' own — their defaults are the whole chain the constants here
  /// always asked for — and a compare function makes a comparison sampler,
  /// which is a different kind of object in this API. A border colour is
  /// refused, by [webgpuCheckSampler], before anything is made.
  GPUSampler _samplerFor(SamplerDescriptor options) {
    final cached = _samplers[options];
    if (cached != null) return cached;
    webgpuCheckSampler(features, options);
    final anisotropy = options.anisotropy > limits.maxSamplerAnisotropy
        ? limits.maxSamplerAnisotropy
        : options.anisotropy;
    final compare = options.compare;
    return _samplers[options] = _gpuDevice.createSampler(
      compare == null
          ? GPUSamplerDescriptor(
              addressModeU: gpuAddressMode(options.widthAddressMode),
              addressModeV: gpuAddressMode(options.heightAddressMode),
              addressModeW: gpuAddressMode(options.depthAddressMode),
              magFilter: gpuFilterMode(options.magFilter),
              minFilter: gpuFilterMode(options.minFilter),
              mipmapFilter: gpuMipmapFilterMode(options.mipFilter),
              lodMinClamp: options.lodMinClamp,
              lodMaxClamp: options.lodMaxClamp,
              maxAnisotropy: anisotropy,
              label: options.toString(),
            )
          : GPUSamplerDescriptor.comparison(
              addressModeU: gpuAddressMode(options.widthAddressMode),
              addressModeV: gpuAddressMode(options.heightAddressMode),
              addressModeW: gpuAddressMode(options.depthAddressMode),
              magFilter: gpuFilterMode(options.magFilter),
              minFilter: gpuFilterMode(options.minFilter),
              mipmapFilter: gpuMipmapFilterMode(options.mipFilter),
              compare: gpuCompareFunction(compare),
              lodMinClamp: options.lodMinClamp,
              lodMaxClamp: options.lodMaxClamp,
              maxAnisotropy: anisotropy,
              label: options.toString(),
            ),
    );
  }

  /// The bind group for one `@group` of [layouts], assembled from what the pass
  /// has bound and cached by what went into it.
  ///
  /// A binding the pass never filled gets a neutral resource rather than being
  /// left out: WebGPU refuses an incomplete group outright. An unfilled block
  /// reads the zeroed buffer and an unfilled sampler a white texel.
  ///
  /// **And says so, into [debugDrainErrors].** The contract makes a declared
  /// slot left unbound the caller's mistake, and this is the one backend that
  /// sees every stage's declarations at the draw. It used to fill the hole in
  /// silence, which made it the backend that drew cleanly through the 0.7.2
  /// regression that Metal failed on natively.
  GPUBindGroup _bindGroupFor(
    WebGpuBindingLayouts layouts,
    int group,
    Map<int, WebGpuSlice>? blocks,
    Map<int, GPUTextureView>? views,
    Map<int, GPUSampler>? samplers,
  ) {
    final shape = layouts.shapes[group];
    final resources = <Object>[];
    final entries = <GPUBindGroupEntry>[];
    for (final bound in shape.blocks) {
      final block = bound.block;
      final slice = blocks?[block.binding];
      final filled = slice?.buffer;
      if (filled == null && bound.bindable) {
        _unbound('uniform block "${block.name}"');
      }
      final buffer = filled ?? _zeroBlock;
      resources.add(buffer);
      entries.add(
        GPUBindGroupEntry.buffer(
          binding: block.binding,
          // Offset zero and the block's own size: the offset a draw actually
          // wants rides on `setBindGroup` instead, which is what
          // `hasDynamicOffset` bought. A block without one carries its
          // draw's offset here.
          resource: GPUBufferBinding(
            buffer: buffer,
            offset: layouts.isDynamic(group, block.binding)
                ? 0
                : slice?.offset ?? 0,
            size: block.bindingSizeInBytes,
          ),
        ),
      );
    }
    for (final bound in shape.samplers) {
      final sampler = bound.sampler;
      final filledView = views?[sampler.textureBinding];
      if (filledView == null && bound.bindable) {
        _unbound('sampler "${sampler.name}"');
      }
      final view =
          filledView ??
          _blankView(sampler.dimension, depth: sampler.comparison);
      final object =
          samplers?[sampler.samplerBinding] ??
          _samplerFor(
            sampler.comparison
                ? _blankComparison
                : SamplerDescriptor.linearRepeat,
          );
      resources
        ..add(view)
        ..add(object);
      entries
        ..add(
          GPUBindGroupEntry.textureView(
            binding: sampler.textureBinding,
            resource: view,
          ),
        )
        ..add(
          GPUBindGroupEntry.sampler(
            binding: sampler.samplerBinding,
            resource: object,
          ),
        );
    }
    GPUBindGroup make() => _guard(
      'a bind group for group $group',
      () => _gpuDevice.createBindGroup(
        GPUBindGroupDescriptor(
          layout: layouts.groups[group],
          entries: entries.toJS,
          label: 'group $group',
        ),
      ),
    );
    // A group with a block at a fixed offset is this draw's alone: the next
    // draw's copy sits elsewhere in the arena, so caching it would only keep
    // a group per draw alive for the life of the device.
    if (layouts.holdsStatic(group)) return make();
    return _bindGroups[_BindGroupKey(layouts.groups[group], resources)] ??=
        make();
  }

  /// Reports a declared slot a draw left unbound, once per slot per device, so
  /// a mistake repeated every frame is one line and not a flood.
  void _unbound(String what) {
    if (_reportedUnbound.add(what)) {
      _ledger.complain(what, 'declared, and nothing was bound to it');
    }
  }

  /// One white texel — or one zero depth, for a comparison slot — in the
  /// shape a slot with nothing bound to it wants.
  ///
  /// Made on first need rather than at startup, because a bundle whose stages
  /// declare no sampler never asks — and because a device that allocated for a
  /// case that never happens is a device counting resources it did not need.
  GPUTextureView _blankView(
    WebGpuTextureDimension dimension, {
    bool depth = false,
  }) => (_blanks[_BlankKey(dimension, depth: depth)] ??= webgpuCreateBlank(
    _gpuDevice,
    _textures,
    dimension,
    depth: depth,
  )).sampledView;

  /// How the canvas composites the frame's alpha.
  ///
  /// **Premultiplied, as the other three presenters show a frame.** A view
  /// whose drawn alpha is below one shows what is behind it — a product on
  /// a page, a model over a camera's picture — and the frame's colour is
  /// already multiplied by its alpha, which is what a multisampled edge
  /// over a transparent clear resolves to. The canvas was `opaque` before,
  /// so a clear alpha of nought showed black here and the page everywhere
  /// else.
  static const String _canvasAlphaMode = 'premultiplied';

  /// The alpha mode the browser says the canvas is configured with, or null
  /// before it is. Diagnostic: what `present_alpha_test.dart` reads, since
  /// a test cannot see what the page composites.
  String? get debugCanvasAlphaMode => _context.getConfiguration()?.alphaMode;

  /// How many distinct sampler objects this device has made.
  ///
  /// Diagnostic, and the number that says whether [_samplerFor] is doing its
  /// job: a frame binding a hundred textures with `SamplerDescriptor.linearRepeat`
  /// should leave this at one. Read by `webgpu_draw_test.dart`, which is the
  /// only way to tell a cache hit from an allocation that happened to look the
  /// same.
  int get debugSamplerCount => _samplers.length;

  /// How many distinct bind groups this device has assembled. Diagnostic, for
  /// the reason [debugSamplerCount] is: the dynamic offset on a uniform block
  /// exists to keep this number small, and nothing else would notice if it
  /// stopped working.
  int get debugBindGroupCount => _bindGroups.length;

  /// Every GPU object this device owns and would have to release: the textures
  /// and geometry it handed out, the frame arenas and fallbacks it made for
  /// itself, and the modules, layouts, samplers, bind groups and _pipelines it
  /// cached.
  ///
  /// **Not zero on a fresh device**, unlike the WebGL2 backend's count of the
  /// same name, and the difference is a fact about the two APIs rather than
  /// about the two implementations: this one allocates three arena buffers and
  /// a zeroed block before it is asked for anything. What it is for is the same
  /// — a leak is a number that climbs while a frame repeats — and it falls to
  /// zero after [dispose] just the same.
  int get debugTrackedResourceCount =>
      _textures.length +
      _buffers.length +
      _uniformArena.bufferCount +
      _vertexArena.bufferCount +
      _indexArena.bufferCount +
      (_disposed ? 0 : 1) +
      _library.debugTrackedModuleCount +
      _bindingLayouts.length +
      _samplers.length +
      _bindGroups.length +
      _pipelines.length;

  // ------------------------------------------------------- the conventions

  /// Top left, like Metal and Impeller and unlike OpenGL. WebGPU's framebuffer
  /// coordinates start at the top left corner and its attachments are written
  /// from there, so nothing has to be turned over anywhere: an uploaded image
  /// and a rendered one are the same way up, which is the pair the WebGL2
  /// backend has to keep apart with a flag on every texture.
  @override
  FramebufferOrigin get framebufferOrigin => FramebufferOrigin.topLeft;

  /// Near at zero, far at one. The engine builds its projections for this and
  /// corrects at the boundary for a backend that says otherwise, so this is the
  /// case that needs no correction.
  @override
  DepthRange get depthRange => DepthRange.zeroToOne;

  @override
  TextureFormat get defaultColorFormat => TextureFormat.r8g8b8a8UNormInt;

  /// `depth32float-stencil8` where the adapter granted it, and
  /// `depth24plus-stencil8` where it did not — `A2.8`. A float is what lets
  /// `RenderSettings.reversedDepth` keep its precision to the horizon, which
  /// is why [features] reports `DeviceFeature.reversedDepth` exactly where
  /// this answers the first; `depth24plus` may be stored either way, and the
  /// browser does not say which.
  @override
  TextureFormat get defaultDepthStencilFormat =>
      _gpuDevice.features.has(GpuFeature.depth32FloatStencil8)
      ? TextureFormat.d32FloatS8UInt
      : TextureFormat.d24UnormS8Uint;

  @override
  TextureFormat get hdrColorFormat => TextureFormat.r16g16b16a16Float;

  /// Four, which is the only multisample count above one WebGPU guarantees.
  @override
  int get preferredSampleCount => 4;

  // The superseded `supportsX` getters, `maxAnisotropy`,
  // `maxColorAttachments` and `supportsTextureFormat` are answered by
  // `DeviceCapabilityForwarders` from [features], [limits] and
  // [textureFormatSupport]; the prose that explained each answer moved there.

  @override
  ShaderLibrary get shaders => _library;

  TextureHandle _createTarget(RenderTargetDescriptor spec) => _guard(
    'a ${spec.width}x${spec.height} ${spec.format.name} target',
    () => webgpuCreateTexture(
      _gpuDevice,
      _textures,
      spec,
      transientAttachments: _transientAttachments,
    ),
  );
  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) =>
      _guard(
        'a ${width}x$height ${format.name} image',
        () => webgpuCreateTextureFromPixels(
          _gpuDevice,
          _textures,
          width: width,
          height: height,
          format: format,
          pixels: pixels,
          mipLevels: mipLevels,
        ),
      ) ??
      (throw refuseResource(
        'createTextureFromPixels',
        'the pixels (or a mip level) are not the size a ${width}x$height '
            '${format.name} texture needs, or this device has no spelling '
            'for the format',
      ));

  /// Decoded by the browser, copied in with `copyExternalImageToTexture`,
  /// and given a chain drawn level by level on the GPU — `A4.16`. See
  /// `webgpu_image_decode.dart`.
  ///
  /// [maxDimension] is held to the device's own `maxTextureDimension2D` as
  /// well, so no cap still means an image the device can allocate. An image
  /// the browser will not decode is refused with a
  /// `DeviceResourceException`.
  @override
  Future<TextureHandle> decodeTexture(
    Uint8List encoded, {
    bool mipmaps = false,
    int? maxDimension,
  }) async {
    final limit = limits.maxTextureDimension2D;
    final cap = maxDimension == null || maxDimension > limit
        ? limit
        : maxDimension;
    return await webgpuCreateTextureFromEncodedImage(
          _gpuDevice,
          _textures,
          _mips,
          encoded,
          mipmaps: mipmaps,
          guard: _guard,
          maxDimension: cap,
        ) ??
        (throw refuseResource(
          'decodeTexture',
          'the browser would not decode these ${encoded.length} bytes as an '
              'image',
        ));
  }

  /// A `<video>` element's current frame as an RGBA8 texture of its size,
  /// copied on the GPU with `copyExternalImageToTexture`: no trip through
  /// host memory. [overwriteFromPlatformImage] brings each later frame in.
  ///
  /// Refused with a `DeviceResourceException` for an element with no frame
  /// yet.
  @override
  TextureHandle textureFromPlatformImage(
    web.HTMLVideoElement image, {
    String? label,
  }) {
    final (width, height) = _videoSize(image, 'textureFromPlatformImage');
    final texture = createTexture(
      TextureDescriptor(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
        label: label ?? 'video ${width}x$height',
      ),
    );
    overwriteFromPlatformImage(texture, image);
    return texture;
  }

  /// [image]'s current frame into [target] with
  /// `copyExternalImageToTexture`, straight alpha, top row first.
  @override
  void overwriteFromPlatformImage(
    TextureHandle target,
    web.HTMLVideoElement image,
  ) {
    final (width, height) = _videoSize(image, 'overwriteFromPlatformImage');
    final backend = target.backend;
    if (backend is! WebGpuTexture ||
        target.format != TextureFormat.r8g8b8a8UNormInt ||
        target.width != width ||
        target.height != height ||
        !target.usage.contains(TextureUsage.copyDestination) ||
        !target.usage.contains(TextureUsage.renderTarget)) {
      throw webgpuRefusal(
        'overwriteFromPlatformImage',
        'the target is not an RGBA8 texture of the video\'s ${width}x$height '
            'that can be copied and drawn into (it is '
            '${target.width}x${target.height} ${target.format.name}, '
            '${target.usage})',
      );
    }
    _gpuDevice.queue.copyExternalImageToTexture(
      GPUCopyExternalImageSourceInfo(source: image, flipY: false),
      GPUCopyExternalImageDestInfo(
        texture: backend.texture,
        mipLevel: 0,
        premultipliedAlpha: false,
      ),
      GPUExtent3DDict(width: width, height: height, depthOrArrayLayers: 1),
    );
  }

  /// [video]'s size, refusing an element with no frame yet
  /// (`HAVE_CURRENT_DATA`, 2), for [call].
  static (int, int) _videoSize(web.HTMLVideoElement video, String call) {
    final width = video.videoWidth;
    final height = video.videoHeight;
    if (width == 0 || height == 0 || video.readyState < 2) {
      throw webgpuRefusal(
        call,
        'the video has no frame yet (readyState ${video.readyState}, '
        '${width}x$height); wait for its loadeddata event',
      );
    }
    return (width, height);
  }

  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) async {
    if (!readbackFormats.contains(target.format)) {
      throw webgpuRefusal(
        'overwriteTexture',
        'overwriteTexture: TextureFormat.${target.format.name} is not one '
            'of readbackFormats — the two this call, like readback, insists on.',
      );
    }
    if (mipLevel != 0) {
      throw webgpuRefusal(
        'overwriteTexture',
        'overwriteTexture: mip level $mipLevel is refused; only the base '
            'level (0) may be overwritten.',
      );
    }
    final rect =
        region ?? ScreenRect(width: target.width, height: target.height);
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
    _guard(
      'a ${rect.width}x${rect.height} region overwrite',
      () => webgpuOverwriteTexture(_gpuDevice, target, rgba, rect),
    );
  }

  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  }) =>
      _guard(
        'a ${size}x$size ${format.name} cube',
        () => webgpuCreateCubeTextureFromPixels(
          _gpuDevice,
          _textures,
          size: size,
          format: format,
          faces: faces,
          mipLevels: mipLevels,
        ),
      ) ??
      (throw refuseResource(
        'createCubeTextureFromPixels',
        'six ${size}x$size ${format.name} faces (and a chain of six a '
            'level, each half the last) were not what was given, or this '
            'device has no spelling for the format',
      ));

  /// A cube a pass may aim at one face and one level of.
  ///
  /// **This used to be null, and the conformance suite is what said it could
  /// not stay null** — and since 1.0 nothing here answers null: a format
  /// with no renderable spelling is refused with a `DeviceResourceException`. The argument for the null was that a cube a probe can
  /// draw into is only useful beside a chain it can filter into, so the two
  /// should arrive together — but `DeviceFeature.cubeTextures` answering true is a
  /// promise about more than sampling: the suite reads it as "a pass can name a
  /// face of a cube", clears three of them and reads them back, and a backend
  /// that answered true and then handed back no cube failed that check rather
  /// than declining it. It was a gap wearing a refusal's clothes.
  ///
  /// The chain arrived with it and went unclaimed for a while: [mipLevels] has
  /// been honoured here since the cube was, and `DeviceFeature.renderToMipLevel` went on
  /// saying no. Both halves `ReflectionProbeNode.supportedOn` asks for are yes
  /// now. Six array layers and a view per face and level is
  /// `webgpu_resources.dart`'s whole answer.
  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) =>
      _guard(
        'a ${size}x$size ${format.name} cube target',
        () => webgpuCreateCubeRenderTarget(
          _gpuDevice,
          _textures,
          size: size,
          format: format,
          mipLevels: mipLevels,
        ),
      ) ??
      (throw refuseResource(
        'createCubeRenderTarget',
        'this device has no renderable spelling for ${format.name}',
      ));

  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) => _guard(
    'a ${bytes.lengthInBytes}-byte ${usage.name} buffer',
    () => webgpuUploadGeometry(
      _gpuDevice,
      _buffers,
      bytes,
      usage,
      release: releaseGeometry,
    ),
  );

  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) => _guard(
    'a ${bytes.lengthInBytes}-byte overwrite at $offsetInBytes',
    () => webgpuOverwriteGeometry(_gpuDevice, target, offsetInBytes, bytes),
  );

  /// Records the stage pair, its layout and the reflection a bind group will
  /// need. Nothing is built: see [WebGpuPipeline], and `webgpu_encoder.dart`
  /// for what a draw does with it.
  ///
  /// The contract calls this expensive and tells callers to cache. Here it is
  /// nearly free and the expense moves to the first draw of each distinct
  /// state — which is not a contract change, but it does make the advice
  /// describe the other end of the frame.
  ///
  /// **The two stages' modules are captured, not looked up again.** That is
  /// what keeps [loadShaders]'s reload promise: a bundle refreshed under a
  /// renderer replaces the code behind a `ShaderHandle`, and a pipeline built
  /// before the refresh goes on drawing the code it was built from until
  /// `Renderer.relinkShaders` builds another. A frame in between is the old
  /// picture rather than a missing one.
  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) => _held(
    createWebGpuPipeline(vertex, fragment, layout: layout, owner: this),
  );

  /// [handle], counted among the handles over its stages and layout until
  /// [releasePipeline] gives it back.
  PipelineHandle _held(PipelineHandle handle) {
    final stages = _stagesOf(handle.backend as WebGpuPipeline);
    _holders.hold(stages);
    _heldStages[handle] = stages;
    return handle;
  }

  static WebGpuStages _stagesOf(WebGpuPipeline pipeline) => WebGpuStages(
    vertexModule: pipeline.vertexModule,
    fragmentModule: pipeline.fragmentModule,
    vertexLayout: pipeline.layoutFingerprint,
  );

  /// Forgets what was built for [pipeline]'s pair and layout once no other
  /// handle stands for them: every `GPURenderPipeline` the draws built in
  /// whatever state, and — when the pair has no handle left under any
  /// layout — its bind group layouts and the bind groups made from them.
  ///
  /// WebGPU has no `destroy` for a pipeline, a layout or a bind group; they
  /// go with their last reference, and the device's caches were that
  /// reference for the life of the device. `createPipeline` is nearly free
  /// here and a renderer may ask for one pair twice, so the count keeps a
  /// second handle drawing after the first is given back.
  @override
  void releasePipeline(PipelineHandle pipeline) {
    final stages = _heldStages[pipeline];
    if (stages == null) return;
    _heldStages[pipeline] = null;
    if (!_holders.release(stages)) return;
    _pipelines.forgetStages(stages);
    if (_holders.holdsPair(stages)) return;
    final layouts = _bindingLayouts.remove(
      _StagePairKey(stages.vertexModule!, stages.fragmentModule!),
    );
    if (layouts == null) return;
    _bindGroups.removeWhere(
      (_BindGroupKey key, GPUBindGroup _) => layouts.groups.any(
        (GPUBindGroupLayout g) => identical(g, key.layout),
      ),
    );
  }

  /// [createPipeline], and the real pipelines it will need **built off the
  /// calling turn**, through `createRenderPipelineAsync`.
  ///
  /// **What can be realised up front, and what cannot.** A pipeline here is
  /// a stage pair until a draw says the rest: the targets it draws into, the
  /// blend, the depth test, the cull, the stencil. Those are baked into a
  /// `GPURenderPipeline`, one per distinct state, and none of them is in
  /// this call. So the pair is recorded as [createPipeline] records it, and
  /// then **warmed**: built asynchronously in every draw state this device
  /// has already built a pipeline in (the most recent
  /// [warmStateLimit] of them), and kept in the same cache a draw looks in.
  /// A draw in one of those states then finds its pipeline ready; a draw in
  /// a state nobody drew before builds it synchronously, as always.
  ///
  /// The future completes when the warming has settled. A pipeline the
  /// browser refuses in one of those states is skipped — the state was a
  /// guess, and a draw that really asks for it builds it and reports a
  /// refusal on [pipelineRefusals] — while a pair that cannot be recorded at all (two
  /// fragment stages, a stage from another backend, a layout that misses an
  /// input) completes the future with the error.
  @override
  Future<PipelineHandle> createPipelineAsync(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) async {
    final handle = _held(
      createWebGpuPipeline(vertex, fragment, layout: layout, owner: this),
    );
    final pipeline = handle.backend as WebGpuPipeline;
    // A pair whose layouts are refused has nothing to warm: its draws are
    // skipped, and the first of them reports why.
    final layouts = _bindingsFor(pipeline);
    if (layouts == null) return handle;
    await Future.wait(<Future<void>>[
      for (final state in _drawStates.values.toList())
        _warm(pipeline, layouts, state.forPipeline(pipeline)),
    ]);
    return handle;
  }

  /// Builds [pipeline] in [state] through `createRenderPipelineAsync`, unless
  /// a draw already built it, and keeps it where a draw looks.
  Future<void> _warm(
    WebGpuPipeline pipeline,
    WebGpuBindingLayouts layouts,
    WebGpuDrawState state,
  ) async {
    if (_pipelines.contains(state.signature)) return;
    try {
      final built = await _gpuDevice
          .createRenderPipelineAsync(
            webgpuRenderPipelineDescriptor(pipeline, layouts, state),
          )
          .toDart;
      if (_disposed) return;
      _pipelines.offer(state.signature, built);
      _warmed++;
    } on Object {
      // A guess the pair cannot be drawn in; see `createPipelineAsync`.
      _warmRefused++;
    }
  }

  /// Remembers [state] as one a new pair is warmed in — called by a draw that
  /// builds a pipeline, not by every draw.
  void _rememberDrawState(WebGpuDrawState state) {
    final key = state.stateKey;
    _drawStates
      ..remove(key)
      ..[key] = state;
    if (_drawStates.length > warmStateLimit) {
      _drawStates.remove(_drawStates.keys.first);
    }
  }

  /// How many pipelines [createPipelineAsync] built ahead of a draw, and how
  /// many states it tried that the browser refused, for a test.
  int get debugWarmedPipelines => _warmed;

  /// How many warm builds [createPipelineAsync] tried that the browser
  /// refused, a count; see [debugWarmedPipelines].
  int get debugWarmRefused => _warmRefused;

  /// What [deferPipelineBuilds] decides for the frame being drawn.
  bool get defersPipelineBuilds => deferPipelineBuilds ?? _presented;

  /// How many draws were skipped while their pipeline was built off the
  /// frame, and how many of those builds arrived before the fallback, for
  /// a test.
  int get debugDeferredDraws => _deferredDraws;

  /// How many of the builds sent off the frame arrived before the fallback,
  /// a count; see [debugDeferredDraws].
  int get debugDeferredBuilds => _deferredBuilds;

  /// The pipeline a draw uses for [signature], built for [handle]'s pair
  /// from [descriptor]: built, sent off the frame, or built in place when
  /// the frame that sent it has passed. Null skips the draw.
  GPURenderPipeline? _pipelineForDraw(
    PipelineHandle handle,
    WebGpuPipelineSignature signature,
    GPURenderPipelineDescriptor Function() descriptor,
  ) {
    final built = _pipelines.forDraw(
      signature,
      frame: _frame,
      defer: defersPipelineBuilds,
      build: () => _guardPipeline(
        handle,
        signature,
        () => _gpuDevice.createRenderPipeline(descriptor()),
      ),
      buildLater: () => _buildLater(handle, signature, descriptor()),
    );
    if (built == null) _deferredDraws++;
    return built;
  }

  /// Builds [descriptor] through `createRenderPipelineAsync` and offers it
  /// to the cache; a refusal goes to [pipelineRefusals] against [handle], as
  /// one on the error scope does, and the state stops being waited for.
  void _buildLater(
    PipelineHandle handle,
    WebGpuPipelineSignature signature,
    GPURenderPipelineDescriptor descriptor,
  ) {
    unawaited(
      _gpuDevice
          .createRenderPipelineAsync(descriptor)
          .toDart
          .then(
            (GPURenderPipeline built) {
              // Not waited for any more: built in place by the fallback, or its
              // pipeline was given back meanwhile (`releasePipeline`).
              if (_disposed || !_pipelines.isPending(signature)) return;
              _pipelines.offer(signature, built);
              _deferredBuilds++;
            },
            onError: (Object error) {
              if (_disposed || !_pipelines.isPending(signature)) return;
              _pipelines.settle(signature);
              pipelineRefusals.report(
                handle,
                PipelineRefusedException(
                  pipeline: handle.name,
                  backend: _backend,
                  reason: _isLost
                      ? PipelineRefusalReason.deviceLost
                      : PipelineRefusalReason.link,
                  detail: '$error',
                  cause: error,
                ),
              );
            },
          ),
    );
  }

  /// The bundle's own WGSL, compiled by this device, as a library that can be
  /// reloaded.
  ///
  /// **Four lines, because the two halves meet at [compileModule].** The
  /// section codec is `webgpu_bundle_section.dart`, the refusals and the reload
  /// are `webgpu_loaded_shaders.dart`, and what this device contributes is the
  /// one thing neither can do without a browser: turning text into a module.
  /// The library is built synchronously and the future is the signature's, not
  /// a promise of work — nothing here waits on the GPU, and a browser's opinion
  /// of the WGSL arrives at [debugDrainErrors] the way [compileModule]
  /// describes.
  ///
  /// Refuses by name — [ShaderBundleException] — for a bundle with no section for
  /// this backend, a section that is not the document the codec reads, and one
  /// written to a version of that document this build does not know.
  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) async =>
      WebGpuLoadedShaderLibrary.load(this, bytes);

  @override
  String get backendName => _backend;

  @override
  BackendId get backendId => BackendId.webgpu;

  // -------------------------------------------------- 1.0: loss and labels

  /// The device's `lost` promise, as [GraphicsDevice.lost]: one event, never
  /// recoverable — a WebGPU device that is lost stays lost, and the
  /// application opens another. [dispose] is reported here too, as
  /// `DeviceLossReason.destroyed`, before the stream closes.
  ///
  /// **Watched from the moment the device exists**, where it used to start
  /// with the first listener: [isLost] is for the caller that subscribed
  /// late, and a device nobody listened to answered false after its GPU was
  /// gone.
  @override
  Stream<DeviceLoss> get lost => _lost.stream;

  @override
  bool get isLost => _isLost;

  /// What the browser refused after the call returned, at the start of the
  /// frame after — the ledger's [DeviceError]s, since 1.0.0-rc.1. A loss
  /// goes to [lost] instead, and the refusals before it are dropped.
  @override
  Stream<DeviceError> get errors => _deviceErrors.stream;

  /// Starts listening to the browser: the `lost` promise, and
  /// `uncapturederror` for every error no [_guard] scope caught — a per-draw
  /// call, an allocation that did not fit, the implementation's own failure.
  /// Those go to the ledger like any other complaint and are reported on
  /// [errors] at the next [beginFrame]; unheard, they reach the console and
  /// nothing else.
  void _watchBrowser() {
    unawaited(
      _gpuDevice.lost.toDart.then((GPUDeviceLostInfo info) {
        if (_isLost) return;
        _isLost = true;
        if (_lost.isClosed) return;
        _lost.add(
          DeviceLoss(
            reason: info.reason == 'destroyed'
                ? DeviceLossReason.destroyed
                : DeviceLossReason.unknown,
            message: info.message,
          ),
        );
      }),
    );
    _gpuDevice.addEventListener(
      'uncapturederror',
      (GPUUncapturedErrorEvent event) {
        _ledger.complain('a call outside any error scope', event.error.message);
      }.toJS,
    );
  }

  /// Passes the label to the browser, which names the object in its own
  /// validation errors and in a frame capture, and keeps it for [labelOf].
  @override
  void setLabel(Object resource, String label) {
    super.setLabel(resource, label);
    final backend = switch (resource) {
      TextureHandle(:final backend) => backend,
      StorageBuffer(:final backend) => backend,
      QuerySet(:final backend) => backend,
      ComputePipelineHandle(:final backend) => backend,
      _ => null,
    };
    switch (backend) {
      case WebGpuTexture(:final texture):
        texture.label = label;
      case WebGpuStorage(:final buffer):
        buffer.label = label;
      case GPUQuerySet():
        backend.label = label;
      case WebGpuComputePipeline(:final pipeline):
        pipeline.label = label;
    }
  }

  @override
  void releaseTexture(TextureHandle texture) {
    final backend = texture.backend;
    if (backend is! WebGpuTexture) return;
    if (!webgpuReleaseTexture(backend, _textures)) return;
    // The bind groups that named this texture go with it. The cache is keyed
    // by identity, so nothing would ever ask for them again — but it holds
    // them, and through them a destroyed texture's view, for the life of the
    // device: every resize remakes the full-screen targets and would leave one
    // more generation of groups behind.
    final views = backend.madeViews.toList();
    if (views.isNotEmpty) {
      _bindGroups.removeWhere(
        (_BindGroupKey key, GPUBindGroup _) => key.resources.any(
          (Object it) => views.any((GPUTextureView v) => identical(it, v)),
        ),
      );
    }
  }

  @override
  void releaseGeometry(GeometryBuffer geometry) =>
      webgpuReleaseGeometry(geometry.backend, _buffers);

  /// Drops the `GPUSampler` made for [sampler], and every cached bind group
  /// that holds it, so the object can be collected: WebGPU has no
  /// `destroy` for a sampler. The next bind of an equal description makes
  /// a new one.
  @override
  void releaseSampler(SamplerDescriptor sampler) {
    final gone = _samplers.remove(sampler);
    if (gone == null) return;
    _bindGroups.removeWhere((_BindGroupKey key, _) => key.holds(gone));
  }

  // ---------------------------------------------------------------- frame

  /// Rewinds the three frame arenas, then hands over what the browser said
  /// since the last frame.
  ///
  /// This is the member `GraphicsDevice.beginFrame` exists for, and the one
  /// backend of the four with something real to do in it. See
  /// `webgpu_resources.dart` for why rewinding under a frame the GPU has not
  /// finished with is safe, which is the only surprising thing about it.
  ///
  /// **Reports what the browser refused on [errors]**, once, at the start of
  /// the frame after the call: a [DeviceError] carrying a
  /// [ShaderCompileException] for WGSL that did not compile, or a
  /// [DeviceResourceException] for any other refusal — the earliest a
  /// synchronous caller can hear an answer that arrives as a promise.
  /// **Never thrown, since 1.0.0-rc.1**, as the contract now says of every
  /// backend's `beginFrame`: a throw here failed the frame that happened to
  /// start next, for a call it never made. Nothing is reported once the
  /// device is lost; [lost] says that.
  @override
  void beginFrame() {
    _frame++;
    _timer.endFrame(_timing ? _reportTimings : null);
    _uniformArena.reset();
    _vertexArena.reset();
    _indexArena.reset();
    _reportHeard();
  }

  /// Hands over on [errors] what the browser has said since the frame began
  /// — since 1.0.0-rc.3, so a refusal that settled during the frame is
  /// reported at its end rather than at the start of the next. A verdict
  /// still on its way is reported by the next [beginFrame], as before.
  @override
  void endFrame() => _reportHeard();

  void _reportHeard() {
    final error = _ledger.takeFrame(deviceLost: _isLost);
    if (error != null && !_deviceErrors.isClosed) _deviceErrors.add(error);
  }

  @override
  void onFrameComplete(void Function() whenDone) {
    unawaited(
      _gpuDevice.queue.onSubmittedWorkDone().toDart.then((JSAny? _) {
        whenDone();
      }),
    );
  }

  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) {
    // `gfx-50n`. WebGPU validates this itself and reports it on the device's
    // error scope, which arrives asynchronously and after the frame; the
    // throw says the same thing where the caller still is.
    descriptor
      ..checkAttachmentLimit(
        limits.maxColorAttachments,
        backend: 'this WebGPU device',
      )
      // Layers, levels, the occlusion set and timestamp writes, refused by
      // the feature they need before any handle is looked at.
      ..checkFeatures(features, backend: _backend);
    final occlusion = descriptor.occlusionQuerySet;
    if (occlusion != null && occlusion.type != QueryType.occlusion) {
      throw ArgumentError.value(
        occlusion,
        'occlusionQuerySet',
        'is a ${occlusion.type.name} query set',
      );
    }
    final label = descriptor.label;
    // The caller's own timestamp writes win over `H2`'s per-pass timing: a
    // pass writes into one set, and the caller asked for theirs by name.
    final timestamps =
        _timestampWritesOf(descriptor.timestampWrites) ??
        (_timing && label != null ? _timer.next(label) : null);
    return WebGpuEncoder(this, descriptor, timestampWrites: timestamps);
  }

  // --------------------------------------------------------------- output

  /// Copies [frame] into the canvas the browser composites.
  ///
  /// `WebGpuFramePresenter` in this same package calls this, then
  /// [applyCanvasStyle], before building the `HtmlElementView` that shows
  /// [viewType].
  ///
  /// **A copy rather than a render**, because `getCurrentTexture` is valid only
  /// for the task it was asked in and cannot be held across an `await`. The
  /// engine's target already exists and the copy is one command on an encoder
  /// submitted immediately — the same one GPU copy the WebGL2 backend's
  /// presenting blit is, arrived at from the other side.
  void copyToCanvas(TextureHandle frame) {
    _presented = true;
    // **The canvas takes the frame's size, and the clamp below is no longer the
    // thing that reconciles them.** A frame is as big as the surface asked for
    // — `SceneSurface` renders at the layout size times the device pixel ratio
    // — while the canvas was made once, at whatever `openDevice` was given.
    // Those are different numbers on any display with a ratio above one, and a
    // texture-to-texture copy cannot scale: it took the frame's top-left corner
    // the size of the canvas, and CSS then stretched that corner over the whole
    // element. What the player saw was a magnified crop whose optical centre
    // sat below and to the right of the middle of the screen — so a shot down
    // the camera's axis landed there rather than under the crosshair, which is
    // drawn at the centre by Flutter.
    //
    // Resizing the canvas is what makes the copy one-to-one; the scaling is
    // CSS's, which is what `objectFit` in [applyCanvasStyle] has always been
    // for. The WebGPU context keeps its configuration across a resize and
    // hands back a texture of the new size, so nothing has to be
    // reconfigured here.
    if (_canvas.width != frame.width || _canvas.height != frame.height) {
      _canvas
        ..width = frame.width
        ..height = frame.height;
    }
    // `R9`: an extended-range frame needs a canvas of its format, composited
    // with extended tone mapping; a standard one goes back to the canvas it
    // had. Reconfigured only when the format changes.
    if (frame.format != _canvasFormat) {
      final extended = frame.format != TextureFormat.r8g8b8a8UNormInt;
      _context.configure(
        GPUCanvasConfiguration(
          device: _gpuDevice,
          format: gpuTextureFormat(frame.format)!,
          usage: GpuTextureUsage.copyDst,
          alphaMode: _canvasAlphaMode,
          toneMapping: GPUCanvasToneMapping(
            mode: extended ? 'extended' : 'standard',
          ),
        ),
      );
      _canvasFormat = frame.format;
    }
    final target = _context.getCurrentTexture();
    final source = frame.backend as WebGpuTexture;
    final width = frame.width < target.width ? frame.width : target.width;
    final height = frame.height < target.height ? frame.height : target.height;
    _guard('the copy that presents a frame', () {
      final encoder = _gpuDevice.createCommandEncoder()
        ..copyTextureToTexture(
          GPUTexelCopyTextureInfo(
            texture: source.texture,
            mipLevel: 0,
            origin: GPUOrigin3DDict(x: 0, y: 0, z: 0),
            aspect: 'all',
          ),
          GPUTexelCopyTextureInfo(
            texture: target,
            mipLevel: 0,
            origin: GPUOrigin3DDict(x: 0, y: 0, z: 0),
            aspect: 'all',
          ),
          GPUExtent3DDict(width: width, height: height, depthOrArrayLayers: 1),
        );
      _gpuDevice.queue.submit(<GPUCommandBuffer>[encoder.finish()].toJS);
    });
  }

  /// Styles the canvas through CSS, honouring [fit] and [quality] the way
  /// Flutter would if it composited these pixels itself.
  ///
  /// A method here rather than a public canvas, because this package depends
  /// on neither `package:web` nor anything else that would hand an element to
  /// a caller outside this file — see this file's own top-of-file doc comment.
  /// `WebGlDevice` exposes its canvas directly for the same job because its
  /// canvas already depends on `package:web`; this device's does not, and
  /// keeping `_Canvas`/`_Style` private is what lets it stay that way.
  void applyCanvasStyle({
    BoxFit fit = BoxFit.fill,
    FilterQuality quality = FilterQuality.none,
  }) {
    _canvas.style
      ..width = '100%'
      ..height = '100%'
      // A display surface, not a control. Left interactive, the canvas takes
      // the pointer events over it and the Flutter widgets above the platform
      // view never see them — which reads as an application whose camera does
      // not turn while its keyboard works fine.
      ..pointerEvents = 'none'
      ..objectFit = switch (fit) {
        BoxFit.contain => 'contain',
        BoxFit.cover => 'cover',
        BoxFit.fill => 'fill',
        BoxFit.fitWidth ||
        BoxFit.fitHeight ||
        BoxFit.none ||
        BoxFit.scaleDown => 'contain',
      }
      ..imageRendering = quality == FilterQuality.none ? 'pixelated' : 'auto';
  }

  String _register() {
    final type = 'flutter3d-webgpu-${identityHashCode(this)}';
    final slot = _slot;
    ui_web.platformViewRegistry.registerViewFactory(
      type,
      (int viewId) => slot.element ?? _document.createElement('div'),
    );
    return type;
  }

  /// The texture's pixels, premultiplied RGBA8, rows from the top.
  ///
  /// **A copy for the eight-bit layouts and a conversion pass for a float one,
  /// because WebGPU's copy has no opinion about format.** `glReadPixels` is
  /// asked for RGBA and UNSIGNED_BYTE and the driver converts on the way out;
  /// `copyTextureToBuffer` hands over the bytes as they are stored, so a
  /// `rgba16float` target copied straight out is half-floats wearing the name of
  /// a picture. The contract names this method as *the* way to read a float
  /// target — `GraphicsDevice.readback` refuses one above every backend and says
  /// so — and a backend that answered null here left the contract with no answer
  /// at all on this API.
  ///
  /// So a float target is drawn into an `r8g8b8a8UNormInt` target of the same
  /// size by [_toEightBit] and the copy is made from that. **The price is a
  /// full-screen pass and a second allocation per call**, both of which are why
  /// the eight-bit path is still a plain copy: every golden this repository
  /// records reads back the frame, and the frame is already eight-bit. A value
  /// outside `[0, 1]` is clamped rather than wrapped — by the `rgba8unorm`
  /// target rather than by the shader, see [_conversionModule] — which is what
  /// the software rasteriser's own float-to-byte does and what a caller
  /// comparing against a PNG is asking for.
  ///
  /// Refused with a `DeviceResourceException` where the texture has nothing
  /// to read:
  ///
  ///  * an attachment-only allocation — this backend's translation of
  ///    `deviceTransient` tile memory, which holds nothing after the pass;
  ///  * a **multisampled** target, which is a refusal shared with every other
  ///    backend rather than one of this backend's own. `readbackRegionOf`
  ///    refuses it for `readback` in words — "has no pixels to copy until a pass
  ///    resolves it" — GL cannot `readPixels` a multisampled read framebuffer,
  ///    and here it is refused twice over: a multisampled target is allocated
  ///    without `TEXTURE_BINDING`, so the conversion pass could not sample one
  ///    either. Read the resolve target;
  ///  * a cube or any other non-2D texture, which is a readback of six pictures
  ///    where the interface names one;
  ///  * a block-compressed texture, which has no eight-bit bytes to hand back
  ///    and cannot be sampled into a target through a pass that assumes one
  ///    texel is one texel;
  ///  * an sRGB layout, and this one is a decision rather than a gap.
  ///    `readbackFormats` leaves the sRGB twins out because the backends
  ///    disagree about whether a readback decodes: one hands back the stored
  ///    bytes and another the linear values they stand for. A conversion pass
  ///    here would sample the texture, which *decodes*, and so would invent a
  ///    third answer. The caller's move is the one that message already names —
  ///    read the same texture through its non-sRGB layout.
  Future<ByteData> _readConverted(TextureHandle texture) async {
    final backend = texture.backend;
    if (backend is! WebGpuTexture || !backend.sampleable) {
      throw refuseResource(
        'readback',
        'the texture is an attachment-only allocation with nothing to read',
      );
    }
    if (texture.sampleCount != 1 ||
        texture.type != TextureType.texture2D ||
        texture.dimension != TextureDimension.d2) {
      throw refuseResource(
        'readback',
        'only a single-sampled 2D texture can be read back',
      );
    }
    if (readbackFormats.contains(texture.format)) {
      return _copyBack(
        backend,
        ScreenRect.of(texture),
        bgra: texture.format == TextureFormat.b8g8r8a8UNormInt,
      );
    }
    if (!_convertibleFormats.contains(texture.format)) {
      throw refuseResource(
        'readback',
        'there is no conversion from ${texture.format.name} to RGBA8 here',
      );
    }
    final converted = _toEightBit(texture, backend);
    try {
      return await _copyBack(
        converted.backend as WebGpuTexture,
        ScreenRect.of(converted),
      );
    } finally {
      releaseTexture(converted);
    }
  }

  /// [texture] drawn into a fresh `r8g8b8a8UNormInt` target of the same size.
  ///
  /// The caller owns what comes back and releases it — [_readConverted] does, in a
  /// `finally`, so a copy that throws does not leak a full-size target.
  TextureHandle _toEightBit(TextureHandle texture, WebGpuTexture source) {
    final target = createTexture(
      RenderTargetDescriptor(
        width: texture.width,
        height: texture.height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final layout = _conversionLayout(_sampleTypeOf(texture.format));
    _guard('the readback conversion of a ${texture.format.name} target', () {
      final group = _gpuDevice.createBindGroup(
        GPUBindGroupDescriptor(
          layout: layout,
          label: 'readback conversion source',
          entries: <GPUBindGroupEntry>[
            GPUBindGroupEntry.textureView(
              binding: 0,
              resource: source.sampledView,
            ),
          ].toJS,
        ),
      );
      final encoder = _gpuDevice.createCommandEncoder();
      final pass = encoder.beginRenderPass(
        GPURenderPassDescriptor(
          label: 'readback conversion',
          colorAttachments: <GPURenderPassColorAttachment>[
            GPURenderPassColorAttachment(
              view: (target.backend as WebGpuTexture).attachmentView(),
              clearValue: GPUColorDict(r: 0, g: 0, b: 0, a: 0),
              loadOp: 'clear',
              storeOp: 'store',
            ),
          ].toJS,
        ),
      );
      pass
        ..setPipeline(_conversionPipeline(_sampleTypeOf(texture.format)))
        ..setBindGroup(0, group)
        ..draw(3)
        ..end();
      _gpuDevice.queue.submit(<GPUCommandBuffer>[encoder.finish()].toJS);
    });
    return target;
  }

  /// Which sample type a bind group layout has to claim for [format].
  ///
  /// **`float` and `unfilterable-float` are not interchangeable, and the wrong
  /// one is a pipeline that never draws.** A 32-bit float texture's sample type
  /// is `unfilterable-float` on a device that was not granted
  /// `float32-filterable` and `float` on one that was, so this is a question
  /// about the device rather than about the format. Sixteen-bit float is
  /// filterable on every device and is always `float`.
  ///
  /// The conversion shader reads with `textureLoad` and binds no sampler at all,
  /// so filtering never happens either way — but the *layout* still has to name
  /// the type the view actually has.
  String _sampleTypeOf(TextureFormat format) =>
      (format == TextureFormat.r32g32b32a32Float ||
              format == TextureFormat.r32Float) &&
          !_gpuDevice.features.has(GpuFeature.float32Filterable)
      ? 'unfilterable-float'
      : 'float';

  /// The one-entry layout the conversion binds its source through, one per
  /// distinct [sampleType] — which on a device with `float32-filterable` is one
  /// for every format.
  GPUBindGroupLayout _conversionLayout(String sampleType) =>
      _conversionLayouts[sampleType] ??= _gpuDevice.createBindGroupLayout(
        GPUBindGroupLayoutDescriptor(
          label: 'readback conversion $sampleType',
          entries: <GPUBindGroupLayoutEntry>[
            GPUBindGroupLayoutEntry.texture(
              binding: 0,
              visibility: GpuShaderStage.fragment,
              texture: GPUTextureBindingLayout(
                sampleType: sampleType,
                viewDimension: '2d',
                multisampled: false,
              ),
            ),
          ].toJS,
        ),
      );

  GPURenderPipeline _conversionPipeline(String sampleType) =>
      _conversionPipelines[sampleType] ??= _guard(
        'the readback conversion pipeline',
        () => _gpuDevice.createRenderPipeline(
          GPURenderPipelineDescriptor.withoutDepth(
            label: 'readback conversion $sampleType',
            layout: _gpuDevice.createPipelineLayout(
              GPUPipelineLayoutDescriptor(
                label: 'readback conversion $sampleType',
                bindGroupLayouts: <GPUBindGroupLayout>[
                  _conversionLayout(sampleType),
                ].toJS,
              ),
            ),
            vertex: GPUVertexState(
              module: _conversionModule,
              entryPoint: 'vs_main',
            ),
            fragment: GPUFragmentState(
              module: _conversionModule,
              entryPoint: 'fs_main',
              targets: <GPUColorTargetState>[
                GPUColorTargetState.opaque(
                  format: gpuTextureFormat(TextureFormat.r8g8b8a8UNormInt)!,
                  writeMask: GpuColorWrite.all,
                ),
              ].toJS,
            ),
            // No culling, so the covering triangle's winding is not a decision
            // this pass has to get right on a backend whose framebuffer y runs
            // down.
            primitive: GPUPrimitiveState(
              topology: 'triangle-list',
              cullMode: 'none',
              frontFace: 'ccw',
            ),
          ),
        ),
      );

  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) {
    if (readbackConverts(texture, region: region)) {
      return _readConverted(texture);
    }
    // The contract's own refusals, decided above every backend. Called first
    // and synchronously, because a refusal that arrives as a failed future is a
    // readback that was accepted.
    final rect = readbackRegionOf(texture, region);
    return _copyBack(
      texture.backend as WebGpuTexture,
      rect,
      bgra: texture.format == TextureFormat.b8g8r8a8UNormInt,
    );
  }

  /// [rect] copied out through a staging buffer, repacked to the width the
  /// contract promises.
  ///
  /// **No rows are turned over here, and that is the whole of the difference
  /// from the WebGL2 backend's readback.** That one flips, because GL hands
  /// back rows from the bottom of a framebuffer and the contract states images
  /// from the top. WebGPU's origin *is* the top left, so a copy of it kept in
  /// order is already what was promised — and a flip carried across "just in
  /// case" would give a frame that reads back correctly and presents upside
  /// down, which is the pair this engine has pulled apart once already.
  ///
  /// [bgra] says the texture stores its channels blue first. The copy hands
  /// over the bytes as stored, and the contract promises RGBA — the order
  /// Impeller's `toByteData(rawRgba)` and every other backend answer in — so
  /// the swap is made here, on the way out.
  Future<ByteData> _copyBack(
    WebGpuTexture texture,
    ScreenRect rect, {
    bool bgra = false,
  }) async {
    // `copyTextureToBuffer` will not write rows packed tighter than 256 bytes,
    // whatever the region is — so the copy is made wide and the answer is
    // repacked. The editor's one-pixel pick is the case where the padding is
    // 252 bytes out of 256.
    final stride = paddedBytesPerRow(rect.width);
    final staging = _gpuDevice.createBuffer(
      GPUBufferDescriptor(
        size: stride * rect.height,
        usage: GpuBufferUsage.copyDst | GpuBufferUsage.mapRead,
        label: 'readback ${rect.width}x${rect.height}',
      ),
    );
    // Destroyed on every path out, the refused ones included: a copy that
    // throws or a map that rejects — a lost device — would otherwise leave
    // one staging buffer per failed readback for the life of the device.
    try {
      _guard('the readback copy of $rect', () {
        final encoder = _gpuDevice.createCommandEncoder()
          ..copyTextureToBuffer(
            GPUTexelCopyTextureInfo(
              texture: texture.texture,
              mipLevel: 0,
              origin: GPUOrigin3DDict(x: rect.x, y: rect.y, z: 0),
              aspect: 'all',
            ),
            GPUTexelCopyBufferInfo(
              buffer: staging,
              offset: 0,
              bytesPerRow: stride,
              rowsPerImage: rect.height,
            ),
            GPUExtent3DDict(
              width: rect.width,
              height: rect.height,
              depthOrArrayLayers: 1,
            ),
          );
        _gpuDevice.queue.submit(<GPUCommandBuffer>[encoder.finish()].toJS);
      });

      await staging.mapAsync(GpuMapMode.read).toDart;
      final mapped = staging.getMappedRange().toDart.asUint8List();
      final out = Uint8List(rect.width * rect.height * 4);
      final row = rect.width * 4;
      for (var y = 0; y < rect.height; y++) {
        out.setRange(y * row, (y + 1) * row, mapped, y * stride);
      }
      staging.unmap();
      if (bgra) swapRedAndBlue(out);
      return ByteData.sublistView(out);
    } finally {
      staging.destroy();
    }
  }

  // ------------------------------------------------- 1.0: the rest of a GPU

  /// Any shape — `webgpuCreateTextureWithDescriptor` checks what the browser
  /// would otherwise refuse asynchronously; the features each shape needs are
  /// refused here first.
  ///
  /// A [RenderTargetDescriptor] is the pool's 2D target, made as it always
  /// was; any other descriptor is the general form, `textureWrites`.
  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    if (descriptor is RenderTargetDescriptor) return _createTarget(descriptor);
    features.require(DeviceFeature.textureWrites, backend: _backend);
    final shape = switch (descriptor.dimension) {
      TextureDimension.d2Array => DeviceFeature.textureArrays,
      TextureDimension.d3 => DeviceFeature.texture3D,
      TextureDimension.cube => DeviceFeature.cubeTextures,
      TextureDimension.cubeArray => DeviceFeature.cubeArrayTextures,
      TextureDimension.d1 || TextureDimension.d2 => null,
      _ => throw webgpuRefusal(
        'createTexture',
        'WebGPU cannot allocate a ${descriptor.dimension} texture',
      ),
    };
    if (shape != null) features.require(shape, backend: _backend);
    if (descriptor.usage.contains(TextureUsage.storage)) {
      features.require(DeviceFeature.storageTextures, backend: _backend);
    }
    descriptor.checkFeatures(features, backend: _backend);
    return _guard(
      'a texture $descriptor',
      () => webgpuCreateTextureWithDescriptor(
        _gpuDevice,
        _textures,
        descriptor,
        limits: limits,
        support: textureFormatSupport(descriptor.format),
      ),
    );
  }

  /// `queue.writeTexture`, which takes any row stride.
  @override
  void writeTexture(
    TextureHandle target,
    ByteData data, {
    TextureRegion? region,
    int mipLevel = 0,
    int? bytesPerRow,
  }) {
    features.require(DeviceFeature.textureWrites, backend: _backend);
    _guard(
      'a write into a ${target.format.name} texture',
      () => webgpuWriteTexture(
        _gpuDevice,
        target,
        data,
        region: region,
        level: mipLevel,
        bytesPerRow: bytesPerRow,
      ),
    );
  }

  /// A general buffer. Its host usages are realised as `gpuBufferUsageOf`
  /// says — a real mapping where WebGPU allows one beside the rest, a staging
  /// copy or a queue write where it does not.
  @override
  StorageBuffer createBuffer(
    BufferDescriptor descriptor, {
    ByteData? contents,
  }) {
    features.require(DeviceFeature.buffers, backend: _backend);
    descriptor.checkFeatures(features, backend: _backend);
    if (descriptor.lengthInBytes > limits.maxBufferSize) {
      throw ArgumentError.value(
        descriptor.lengthInBytes,
        'lengthInBytes',
        'is past maxBufferSize (${limits.maxBufferSize})',
      );
    }
    return _guard(
      'a ${descriptor.lengthInBytes}-byte buffer',
      () => webgpuCreateBuffer(_gpuDevice, descriptor, contents: contents),
    );
  }

  /// `queue.writeBuffer`, from an offset that is a multiple of four. A length
  /// that is not one is allowed only where it runs to the end of the buffer,
  /// whose allocation was rounded up to four: anywhere else the padding
  /// `writeBuffer` needs would land on bytes the caller did not name.
  @override
  void writeBuffer(StorageBuffer target, int offsetInBytes, ByteData bytes) {
    if (!features.has(DeviceFeature.compute)) {
      features.require(DeviceFeature.buffers, backend: _backend);
    }
    final end = offsetInBytes + bytes.lengthInBytes;
    if (offsetInBytes < 0 || end > target.lengthInBytes) {
      throw ArgumentError(
        'writeBuffer: $offsetInBytes + ${bytes.lengthInBytes} does not fit '
        'inside a ${target.lengthInBytes}-byte buffer',
      );
    }
    if (offsetInBytes % 4 != 0 ||
        (bytes.lengthInBytes % 4 != 0 && end != target.lengthInBytes)) {
      throw ArgumentError(
        'writeBuffer: offset $offsetInBytes and length '
        '${bytes.lengthInBytes} must be multiples of 4 short of the end',
      );
    }
    if (!target.usage.contains(BufferUsage.copyDestination)) {
      throw ArgumentError.value(
        target.usage,
        'target',
        'was not made with BufferUsage.copyDestination',
      );
    }
    _gpuDevice.queue.writeBuffer(
      (target.backend as WebGpuStorage).buffer,
      offsetInBytes,
      gpuWritableBytes(bytes).toJS,
    );
  }

  @override
  QuerySet createQuerySet(QueryType type, int count) {
    switch (type) {
      case QueryType.occlusion:
        features.require(DeviceFeature.occlusionQuery, backend: _backend);
      case QueryType.timestamp:
        features.require(
          DeviceFeature.timestampQuery,
          backend: _backend,
          reason: 'the adapter did not offer timestamp-query',
        );
      case QueryType.pipelineStatistics:
        // TODO(webgpu): pipeline statistics — not in the WebGPU
        // specification; a `"pipeline-statistics"` query type behind a
        // feature would unblock it.
        features.require(
          DeviceFeature.pipelineStatisticsQuery,
          backend: _backend,
          reason: 'WebGPU has no pipeline statistics queries',
        );
    }
    if (count < 1 || count > 4096) {
      throw ArgumentError.value(count, 'count', 'WebGPU takes 1 to 4096');
    }
    return wrapQuerySet(
      owner: this,
      backend: WebGpuQueries(
        _guard(
          'a query set of $count',
          () => _gpuDevice.createQuerySet(
            GPUQuerySetDescriptor(
              type: type == QueryType.occlusion ? 'occlusion' : 'timestamp',
              count: count,
              label: '${type.name} x$count',
            ),
          ),
        ),
      ),
      type: type,
      count: count,
    );
  }

  @override
  Future<List<int>> readQueryResults(
    QuerySet querySet, {
    int first = 0,
    int? count,
  }) {
    final n = count ?? querySet.count - first;
    if (first < 0 || n < 0 || first + n > querySet.count) {
      throw RangeError(
        'readQueryResults: $n queries from $first leave a set of '
        '${querySet.count}',
      );
    }
    return webgpuReadQueries(_gpuDevice, querySet, first, n);
  }

  @override
  void releaseQuerySet(QuerySet querySet) =>
      (querySet.backend as WebGpuQueries).set.destroy();

  @override
  TransferEncoder beginTransferPass({String? label}) => WebGpuTransferEncoder(
    _gpuDevice,
    features: features,
    guard: _guard,
    label: label,
  );

  /// `mapAsync`, on the buffer itself where it was made mappable and through
  /// a staging copy or a queue write where its other usages rule that out —
  /// see `gpuBufferUsageOf`.
  @override
  Future<MappedBuffer> mapBuffer(
    StorageBuffer buffer,
    MapMode mode, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) async {
    features.require(DeviceFeature.mappedBuffers, backend: _backend);
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    webgpuCheckRange(buffer, offsetInBytes, size, what: 'mapBuffer');
    switch (mode) {
      case MapMode.read:
        if (!buffer.usage.contains(BufferUsage.hostReadable) &&
            !buffer.hostReadable) {
          throw ArgumentError.value(
            buffer.usage,
            'buffer',
            'was not made with BufferUsage.hostReadable',
          );
        }
        final mapped = await webgpuMapRead(
          _gpuDevice,
          buffer,
          offsetInBytes,
          size,
          staging: _staging,
        );
        return WebGpuMappedBuffer(mapped.bytes, mapped.release);
      case MapMode.write:
        if (!buffer.usage.contains(BufferUsage.hostWritable)) {
          throw ArgumentError.value(
            buffer.usage,
            'buffer',
            'was not made with BufferUsage.hostWritable',
          );
        }
        return webgpuMapWrite(_gpuDevice, buffer, offsetInBytes, size);
      default:
        throw webgpuRefusal('mapBuffer', 'WebGPU has no map mode $mode');
    }
  }

  // Not a `SynchronousBufferReadback`, by design and not as a gap: WebGPU
  // has no synchronous readback — every map is a promise, so that a page
  // cannot stall on its GPU. A caller wants `readBuffer` or `mapBuffer`.

  @override
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) {
    features.require(DeviceFeature.renderBundles, backend: _backend);
    descriptor.checkFeatures(features, backend: _backend);
    for (final format in descriptor.colorFormats) {
      if (!textureFormatSupport(format).renderable) {
        throw ArgumentError.value(
          format,
          'colorFormats',
          'is not a colour attachment format here',
        );
      }
    }
    return WebGpuBundleEncoder(this, descriptor);
  }

  /// Releases everything: the textures and buffers handed out, the arenas, the
  /// caches, the canvas's configuration and the device itself.
  ///
  /// **This backend can finish the job, and the WebGL2 one cannot.** There the
  /// canvas is the drawing surface and the platform view registry pins it for
  /// the life of the application; the most that backend can do is remove the
  /// element and ask `WEBGL_lose_context` to free the context behind it. Here
  /// the canvas is a copy target, the factory holds an emptiable slot rather
  /// than the element, `unconfigure` gives back the swap chain and
  /// `GPUDevice.destroy` gives back the device — so what is left afterwards is
  /// a closure over a null.
  ///
  /// **A second call does nothing**, as on every backend: a renderer and
  /// the owner that opened the device can both let go of it, and the
  /// conformance check "a second dispose does nothing" holds each backend to
  /// that. It threw a `StateError` before.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (!_isLost) {
      _isLost = true;
      _lost.add(
        const DeviceLoss(
          reason: DeviceLossReason.destroyed,
          message: 'the WebGPU device was disposed',
        ),
      );
    }
    unawaited(_lost.close());
    unawaited(_deviceErrors.close());
    unawaited(_timings.close());
    webgpuDisposePersistentResources(_textures, _buffers);
    _blanks.clear();
    _uniformArena.dispose();
    _staging.dispose();
    _vertexArena.dispose();
    _indexArena.dispose();
    _zeroBlock.destroy();
    // Pipelines, layouts, samplers and bind groups have no `destroy` of their
    // own: they belong to the device and die with it. Forgetting them is what
    // makes the resource count fall to zero, and what stops a caller holding
    // this device from holding them too.
    _pipelines.clear();
    _holders.clear();
    _drawStates.clear();
    _bindingLayouts.clear();
    _layoutRefusals.clear();
    _samplers.clear();
    _bindGroups.clear();
    _conversionLayouts.clear();
    _conversionPipelines.clear();
    _library.forget();

    _context.unconfigure();
    _canvas.remove();
    _slot.element = null;
    _gpuDevice.destroy();
  }
}

/// The device's own objects, for the rest of this backend: the encoder,
/// the allocators and the presenter. Not exported — `flutter3d_webgpu_web.dart`
/// shows `WebGpuDevice` alone — so no WebGPU type is in the package's API.
extension WebGpuDeviceInternals on WebGpuDevice {
  /// The browser's device every object of this backend is made on.
  GPUDevice get gpuDevice => _gpuDevice;

  /// Where `PassEncoder.bindIndexData`'s bytes land, reset every frame.
  WebGpuFrameArena get indexArena => _indexArena;

  /// Where a uniform block written this frame lands, reset every frame.
  WebGpuFrameArena get uniformArena => _uniformArena;

  /// The per-size buffers a uniform block is filled in before the queue
  /// copies it, kept for the device's life.
  UniformScratch get uniformScratch => _uniformScratch;

  /// Where `PassEncoder.bindVertexData`'s bytes land, reset every frame.
  WebGpuFrameArena get vertexArena => _vertexArena;

  /// The built render pipelines, by the signature that produced each.
  WebGpuPipelineCache<GPURenderPipeline> get pipelines => _pipelines;

  /// Returns the bind group for `@group(group)` of [layouts] from what the
  /// pass bound, cached by its contents. An unfilled slot gets a neutral
  /// resource and a complaint in `debugDrainErrors`.
  GPUBindGroup bindGroupFor(
    WebGpuBindingLayouts layouts,
    int group,
    Map<int, WebGpuSlice>? blocks,
    Map<int, GPUTextureView>? views,
    Map<int, GPUSampler>? samplers,
  ) => _bindGroupFor(layouts, group, blocks, views, samplers);

  /// Returns the sampler for [options], made once per distinct description.
  /// Throws, through `webgpuCheckSampler`, where [options] clamps an axis to
  /// the border or names state the device's features lack.
  GPUSampler samplerFor(SamplerDescriptor options) => _samplerFor(options);

  /// Returns the bind group layouts of [pipeline]'s pair, made once; null
  /// when they are refused, for good, over a limit or by the browser.
  WebGpuBindingLayouts? bindingsFor(WebGpuPipeline pipeline) =>
      _bindingsFor(pipeline);

  /// Returns why [pipeline]'s pair has no layouts, or null when it has them
  /// or has not been asked for them yet.
  String? layoutRefusalOf(WebGpuPipeline pipeline) =>
      _layoutRefusalOf(pipeline);

  /// Reports against [handle] that [pipeline]'s pair has no layouts, once
  /// per pair however many handles or draws meet it.
  void tellLayoutRefusal(PipelineHandle handle, WebGpuPipeline pipeline) =>
      _tellLayoutRefusal(handle, pipeline);

  /// Remembers [state] as one a newly made pipeline pair is warmed in; the
  /// oldest goes past `warmStateLimit`.
  void rememberDrawState(WebGpuDrawState state) => _rememberDrawState(state);

  /// Runs [body] in a validation scope and files whatever the browser says
  /// about [what] in the ledger `beginFrame` empties; returns [body]'s
  /// result at once.
  T guard<T>(String what, T Function() body) => _guard(what, body);

  /// Returns the pipeline a draw uses for [signature], built from
  /// [descriptor] in place or off the frame; null skips the draw.
  GPURenderPipeline? pipelineForDraw(
    PipelineHandle handle,
    WebGpuPipelineSignature signature,
    GPURenderPipelineDescriptor Function() descriptor,
  ) => _pipelineForDraw(handle, signature, descriptor);
}

/// The limits [WebGpuDevice.open] asks a device for: the [adapter]'s own
/// value of each of [webgpuRequestedLimits], so a lit model's own textures
/// and blocks have the room the adapter has rather than WebGPU's minimum. An
/// adapter grants every value it reports, so the request never fails a
/// device that would otherwise open.
Map<String, int> webgpuRequiredLimits(GPUSupportedLimits adapter) =>
    <String, int>{
      for (final name in webgpuRequestedLimits) name: adapter.named(name),
    };

/// Which blank a slot with nothing bound samples: its dimension, and whether
/// it is a depth texture.
final class _BlankKey {
  const _BlankKey(this.dimension, {required this.depth});

  final WebGpuTextureDimension dimension;
  final bool depth;

  @override
  bool operator ==(Object other) =>
      other is _BlankKey &&
      other.dimension == dimension &&
      other.depth == depth;

  @override
  int get hashCode => Object.hash(dimension, depth);
}
