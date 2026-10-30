/// A device that records rather than draws, and the shader library it answers
/// every name with.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'backend_handles.dart';
import 'synchronous_readback.dart';
import 'testing_fake_compute.dart';
import 'testing_fake_pass.dart';
import 'testing_recorded.dart';

/// A bundle that has every stage anybody asks for, except the ones it is told
/// to withhold.
///
/// Withholding matters: `ParticleContributor` draws nothing when its stages are
/// missing, and that path had never been exercised.
final class FakeShaderLibrary with ShaderLibrary {
  /// Creates a library answering every name except those in [missing], each
  /// stage carrying [stageBindings].
  FakeShaderLibrary({this.missing = const <String>{}, this.stageBindings});

  /// Stage names the library answers null for, as a bundle without them would.
  final Set<String> missing;

  /// Handed to every stage as `ShaderHandle.kept`, the way a real backend
  /// hands the compiled bundle's table — `gfx-92n`.
  final Map<String, StageBindings>? stageBindings;
  final Map<String, ShaderHandle> _handles = <String, ShaderHandle>{};

  @override
  ShaderHandle? operator [](String name) => missing.contains(name)
      ? null
      : _handles.putIfAbsent(
          name,
          () => wrapShader(
            backend: name,
            name: name,
            kept: stageBindings?[name],
            release: (ShaderHandle h) => forgetShader(_handles, h),
          ),
        );
}

/// What [FakeBackend.loadShaders] hands back: the bundle's own names, answered
/// with handles that survive a reload.
///
/// A fake keeps the one promise that matters about a loaded library — a
/// handle already handed out is the same handle after [refresh] — because the
/// renderer holds its vertex stages for its lifetime and a test of the reload
/// path needs a device that behaves the way the three real ones do.
final class FakeLoadedShaderLibrary with ShaderLibrary, LoadedShaderLibrary {
  /// Creates a loaded library over [bundle], answering every stage name.
  FakeLoadedShaderLibrary(ShaderBundle bundle) : _bundle = bundle;

  ShaderBundle _bundle;
  final Map<String, ShaderHandle> _handles = <String, ShaderHandle>{};

  /// How many times [refresh] has been called, for a test that wants to know
  /// an editor's watcher fired.
  int refreshes = 0;

  @override
  String get name => _bundle.name;

  /// The stages the last accepted bundle claimed.
  Iterable<String> get names => _bundle.names;

  @override
  ShaderHandle? operator [](String name) => _bundle.names.contains(name)
      ? _handles.putIfAbsent(
          name,
          () => wrapShader(
            backend: name,
            name: name,
            release: (ShaderHandle h) => forgetShader(_handles, h),
          ),
        )
      : null;

  @override
  void refresh(ByteData bytes) {
    final bundle = ShaderBundle.decode(bytes);
    // The other half of the promise, kept the way the real backends keep it:
    // a bundle that dropped a stage somebody holds is refused, naming it.
    final dropped = _handles.keys
        .where((String n) => !bundle.names.contains(n))
        .toList();
    if (dropped.isNotEmpty) {
      throw ShaderBundleException(
        name: bundle.name,
        reason:
            'it no longer has the stage${dropped.length == 1 ? '' : 's'} '
            '${dropped.map((String n) => '"$n"').join(', ')}, which '
            '${dropped.length == 1 ? 'is' : 'are'} already in use',
      );
    }
    _bundle = bundle;
    refreshes++;
  }
}

/// A device that records rather than draws.
///
/// **Its capabilities are a [DeviceFeatures] set like every backend's**, built
/// from the constructor's flags. The 0.9 surface is off unless a test
/// names it in `extraFeatures`; a feature named there is *recorded* — each
/// call becomes a [RecordedCall] in the pass or in [calls] — and a feature
/// not named is refused with [UnsupportedCapabilityException], exactly as a real
/// backend without it refuses. **Compute is recorded, not run**, since
/// 1.0.0-rc.1: `FakeBackend(compute: true)` reports `DeviceFeature.compute`,
/// makes compute pipelines and opens a [FakeComputePass] that records every
/// bind and dispatch ([computePasses]), so a `ComputeStep` can be tested for
/// what it encodes; `extraFeatures` still may not name compute.
final class FakeBackend extends GraphicsDevice with SynchronousBufferReadback {
  // The 0.8 cycle's half of the contract, declared in 0.8.0 and not built
  // here yet — see the end of `GraphicsDevice`. Each answer is the one that
  // makes a caller take its fallback.

  @override
  ComputePipelineHandle createComputePipeline(ShaderHandle shader) {
    if (!_compute) throw _noCompute();
    calls.add(RecordedCall('createComputePipeline', arguments: shader));
    return _born(
      wrapComputePipeline(
        owner: this,
        backend: 'fake compute ${_serial++}',
        shader: shader,
      ),
    );
  }

  @override
  void releaseComputePipeline(ComputePipelineHandle pipeline) {
    _live.remove(pipeline);
    calls.add(RecordedCall('releaseComputePipeline', arguments: pipeline));
  }

  @override
  ComputeEncoder beginComputePass({
    String? label,
    PassTimestampWrites? timestampWrites,
  }) {
    if (!_compute) throw _noCompute();
    if (timestampWrites != null) {
      features.require(DeviceFeature.timestampQuery, backend: _name);
    }
    final pass = FakeComputePass(limits: limits, label: label);
    computePasses.add(pass);
    return pass;
  }

  /// [maxAnisotropy], [maxColorAttachments] and [maxMultiviewViews] become
  /// [limits]; the flags and [extraFeatures] become [features]. See the class
  /// doc for what a feature named in [extraFeatures] does on a fake.
  ///
  /// [maxMultiviewViews] (nought by default; since 1.0.0-rc.3) is what a
  /// fake naming `DeviceFeature.multiview` draws at once: nought keeps a
  /// renderer on its pass per view, as a device reporting the feature with
  /// no views must.
  FakeBackend({
    Set<String> missingShaders = const <String>{},
    bool supportsWireframe = true,
    bool supportsAlphaToCoverage = true,
    bool supportsStencil = true,
    bool supportsRenderToMip = true,
    this.unsupportedFormats = const <TextureFormat>{},
    int maxAnisotropy = 16,
    int maxColorAttachments = 2,
    int maxMultiviewViews = 0,
    this.stageBindings,
    this.framebufferOrigin = FramebufferOrigin.topLeft,
    Iterable<DeviceFeature> extraFeatures = const <DeviceFeature>[],
    this.refusingPipelines = const <String>{},
    this.refusedBuilds,
    bool compute = false,
    this.extensions = const <DeviceExtension>[],
  }) : assert(
         !extraFeatures.contains(DeviceFeature.compute),
         'compute is the constructor\'s compute: true, which records it',
       ),
       _compute = compute,
       shaders = FakeShaderLibrary(
         missing: missingShaders,
         stageBindings: stageBindings,
       ),
       limits = compute
           ? DeviceLimits(
               maxSamplerAnisotropy: maxAnisotropy,
               maxColorAttachments: maxColorAttachments,
               maxMultiviewViews: maxMultiviewViews,
             )
           : DeviceLimits(
               maxSamplerAnisotropy: maxAnisotropy,
               maxColorAttachments: maxColorAttachments,
               maxMultiviewViews: maxMultiviewViews,
               maxComputeWorkgroupStorageSize: 0,
               maxComputeInvocationsPerWorkgroup: 0,
               maxComputeWorkgroupSizeX: 0,
               maxComputeWorkgroupSizeY: 0,
               maxComputeWorkgroupSizeZ: 0,
               maxComputeWorkgroupsPerDimension: 0,
             ),
       _features = DeviceFeatures(<DeviceFeature>{
         DeviceFeature.offscreenMultisample,
         // Recorded, not evaluated: this device blends nothing, so the honest
         // answer is the one that lets a caller under test set the constant
         // and be recorded doing it.
         DeviceFeature.blendConstant,
         DeviceFeature.blendConstantAlpha,
         // What every drawing backend in the repository lists since
         // 1.0.0-rc.1, so a caller under test can name them and be
         // recorded doing it.
         DeviceFeature.primitiveStrips,
         DeviceFeature.pointPrimitives,
         DeviceFeature.indexUint32,
         // Recorded, as the blend constant's alpha pair is: three of the
         // four drawing backends have a mask pair per face and clear an
         // integer target exactly.
         DeviceFeature.separateStencilMasks,
         DeviceFeature.exactIntegerClear,
         // Since 1.0.0-rc.3, as every drawing backend but Impeller's OpenGL
         // ES path lists it. A test of that path takes it away through
         // `MaskedDevice`.
         DeviceFeature.fragmentDepth,
         // True, because a fake has nothing to be incapable with. The real
         // answer is a device property, and the backends disagree.
         DeviceFeature.manualMipmaps,
         DeviceFeature.cubeTextures,
         // Settable for the same reason as wireframe: the interesting case
         // is the backend that says no — flutter_gpu on OpenGL ES — and the
         // renderer is supposed to build a probe without a chain there.
         if (supportsRenderToMip) DeviceFeature.renderToMipLevel,
         // Settable, because the interesting case is the backend that says
         // no — OpenGL ES has no `glPolygonMode`, and the engine is supposed
         // to decline its own wireframe setting rather than let the request
         // reach a backend that would refuse it mid-frame.
         if (supportsWireframe) DeviceFeature.wireframe,
         // Settable: two of the four real backends say no, and the engine is
         // meant to draw the hard alpha test there and report it.
         if (supportsAlphaToCoverage) DeviceFeature.alphaToCoverage,
         // Settable: the case worth a test is the device that says no, where
         // the x-ray stage has to draw nothing rather than configure a test
         // against an attachment with no stencil in it.
         if (supportsStencil) DeviceFeature.stencil,
         if (compute) ...<DeviceFeature>[
           DeviceFeature.compute,
           DeviceFeature.buffers,
           DeviceFeature.renderStageStorage,
         ],
         ...extraFeatures,
       });

  /// Whether this fake records compute — the constructor's `compute`.
  final bool _compute;

  /// Every compute pass opened, in order, for a test that asks what a step
  /// bound and dispatched. Since 1.0.0-rc.1.
  final List<FakeComputePass> computePasses = <FakeComputePass>[];

  /// What this fake reports. Mutable only through [supportsOffscreenMsaa]'s
  /// setter, the one capability tests flip after construction.
  DeviceFeatures _features;

  /// Sixteen taps and two attachments unless the constructor said otherwise
  /// — `gfx-50n`. **Two is a parameter because the device it stands in for
  /// cannot be asked**: Impeller on OpenGL ES aborts rather than refusing, so
  /// there is no way to run the no-MRT path on the hardware that has it.
  /// This fake answers what a pass was *opened* with; `CpuDevice`, which
  /// takes the same number, answers what came out the other end as pixels.
  @override
  final DeviceLimits limits;

  /// The backend name a refusal from this fake carries.
  static const String _name = 'FakeBackend';

  /// Every device-level 0.9 call, in order, for a test that wants to know a
  /// buffer was written or a copy recorded. Pass-level calls go into the
  /// pass's own `commands`.
  final List<RecordedCall> calls = <RecordedCall>[];

  /// What each stage declares, by name, or null to accept every bind.
  ///
  /// Given it, every pass this device opens holds binds to the contract and
  /// writes each declared slot a draw left unbound to [bindingViolations]. The
  /// engine's own map is compiled from the real bundle: `stageBindings` in
  /// `flutter3d_shaders`. This is what lets a missing or misdirected bind fail
  /// on the VM instead of on the one backend that happens to crash on it.
  final Map<String, StageBindings>? stageBindings;

  /// Declared slots left unbound at a draw, across every pass. See
  /// [stageBindings].
  final List<String> bindingViolations = <String>[];

  @override
  final FakeShaderLibrary shaders;

  /// The formats this fake says it cannot sample, so a test can be the
  /// device that has no BC7 and see what a loader does about it.
  final Set<TextureFormat> unsupportedFormats;

  /// Every library [loadShaders] has handed out, in order, so a test can
  /// reach the one an application holds and count its refreshes.
  final List<FakeLoadedShaderLibrary> loadedLibraries =
      <FakeLoadedShaderLibrary>[];

  /// Every cube a pass may draw into, with the level count it was asked for,
  /// so a test can see that a probe allocated what it meant to.
  final List<FakeCubeTarget> createdCubeRenderTargets = <FakeCubeTarget>[];

  /// The engine's own convention by default, so a fake never exercises the
  /// remap. The backends that need the other one are covered by running
  /// them; a test that pins what the engine hands such a backend asks for
  /// [FramebufferOrigin.bottomLeft].
  @override
  final FramebufferOrigin framebufferOrigin;

  /// Every pass ever opened, in the order it was opened.
  final List<FakePass> passes = <FakePass>[];

  /// The description of every render target the device made, in order. A target
  /// the pool reused is not made again, so this shows pooling working.
  final List<RenderTargetDescriptor> createdTextures =
      <RenderTargetDescriptor>[];

  /// How many times `beginFrame` was called, a count.
  int frames = 0;

  /// How many times `endFrame` was called, a count — since 1.0.0-rc.3. A
  /// renderer that ends every frame it began leaves it equal to [frames].
  int endedFrames = 0;

  /// What each `beginFrameWith` was told, in order — since 1.0.0-rc.3.
  final List<DeviceFrameInfo> frameInfos = <DeviceFrameInfo>[];

  int _serial = 0;

  /// Frames whose work the GPU has not "finished".
  ///
  /// Held rather than run, so a test can decide when a frame is over — which is
  /// the whole question the renderer's finished-frame textures turn on.
  final List<void Function()> pendingFrames = <void Function()>[];

  /// Whether [onFrameComplete] runs its callback at once.
  ///
  /// True by default, so every test that does not care about this sees a
  /// backend that finishes as it goes.
  bool completesImmediately = true;

  /// Pixel uploads, in order, so a test can assert what reached the device.
  final List<RenderTargetDescriptor> uploadedTextures =
      <RenderTargetDescriptor>[];

  /// The bytes of each of those, for a test that cares what colour it was.
  final List<ByteData> uploadedPixels = <ByteData>[];

  /// The chain each of those came with — null for an upload that brought
  /// none — so a test can tell a base level from a base level and its mips.
  final List<List<ByteData>?> uploadedMipLevels = <List<ByteData>?>[];

  /// Every call [overwriteTexture] has recorded, in order — wiring, not
  /// content, the same promise [uploadedPixels] already makes for a whole
  /// upload.
  final List<FakeTextureOverwrite> overwrittenTextures =
      <FakeTextureOverwrite>[];

  /// Every pair linked so far, by name and in order, so a test can tell
  /// whether a frame linked anything — a renderer that relinked drops every
  /// pipeline it held and links each one again, and one it forgot to drop
  /// shows up here as a link that did not happen.
  final List<String> linkedPipelines = <String>[];

  /// Pipelines, by name, that this fake's driver will not link — the
  /// lazily linking OpenGL ES driver a phone falls back to, which accepts a
  /// pipeline at `createPipeline` and refuses it at the first draw.
  ///
  /// A draw with one is skipped and reported to [pipelineRefusals], as the
  /// contract on `PassEncoder.draw` says; the next draw builds it again,
  /// until it is left refused.
  final Set<String> refusingPipelines;

  /// How many builds of a pipeline in [refusingPipelines] fail before one
  /// links; null for every build. One is the driver that refused once and
  /// links at the rebuild.
  final int? refusedBuilds;

  /// What the fake offers beyond the HAL, as the constructor was handed
  /// it — since 1.0.0-rc.3, for a test of a caller that asks
  /// `extension<T>()`.
  @override
  final Iterable<DeviceExtension> extensions;

  /// How many times each pipeline in [refusingPipelines] was built at a
  /// draw, refused or not: what a test holds the rebuild bound to.
  final Map<String, int> pipelineBuilds = <String, int>{};

  /// The pipelines built at a draw and linked, which need no build again.
  final Set<PipelineHandle> _linkedAtDraw = Set<PipelineHandle>.identity();

  /// Recorded with its usage, because a backend exists that cannot change its
  /// mind about one later.
  final List<GeometryUsage> uploads = <GeometryUsage>[];

  /// Every call [overwriteGeometry] has recorded, in order — a test asks this
  /// rather than the bytes themselves, because this backend keeps none: it
  /// records wiring, not content, the same promise [uploads] already makes.
  final List<FakeGeometryOverwrite> overwrites = <FakeGeometryOverwrite>[];

  /// Every readback asked for, in order: which texture and which region.
  ///
  /// Recorded because the thing worth testing about a readback off a device is
  /// that it was asked for at all, of the right texture, for the right pixel —
  /// what comes back is the backend's business, and this one has no pixels.
  final List<FakeReadback> readbacks = <FakeReadback>[];

  /// What a readback answers, or null for a region of zeros.
  ///
  /// A test that wants the renderer to *act* on a readback — an exposure that
  /// climbs, a pick that finds something — sets this to hand back the bytes
  /// the pass would have produced.
  ByteData Function(TextureHandle texture, ScreenRect region)? answerReadback;

  /// Called with each render pass as it is asked for, before it is opened:
  /// what it throws is what [beginRenderPass] throws.
  ///
  /// A test that wants a frame to fail on the engine's side — a device that
  /// goes away halfway through, after some passes have already run — throws
  /// from here for the pass it picks.
  void Function(RenderPassDescriptor descriptor)? onBeginRenderPass;

  bool _isDisposed = false;

  final StreamController<DeviceError> _errors =
      StreamController<DeviceError>.broadcast();

  final StreamController<DeviceLoss> _lost =
      StreamController<DeviceLoss>.broadcast();

  bool _isLost = false;

  /// What was handed back one at a time, in the order it was handed back.
  ///
  /// Recorded rather than ignored because the thing worth testing about a
  /// release is that it happened at all: the leak this contract exists for is
  /// a caller that reallocates and never calls it, which is invisible to a
  /// backend whose own release is a no-op.
  final List<TextureHandle> releasedTextures = <TextureHandle>[];

  /// Every geometry buffer released, in order.
  final List<GeometryBuffer> releasedGeometry = <GeometryBuffer>[];

  final Set<Object> _live = Set<Object>.identity();

  /// Zeros of the buffer's length: a fake keeps no bytes. Refused for a
  /// buffer that was not made host-readable, as every backend refuses it.
  @override
  Future<ByteData> readBuffer(StorageBuffer buffer) async {
    features.require(DeviceFeature.buffers, backend: _name);
    if (!buffer.hostReadable) {
      throw ArgumentError.value(buffer, 'buffer', 'is not hostReadable');
    }
    return ByteData(buffer.lengthInBytes);
  }

  @override
  void releaseStorageBuffer(StorageBuffer buffer) {
    _live.remove(buffer);
    calls.add(RecordedCall('releaseStorageBuffer', arguments: buffer));
  }

  static UnsupportedCapabilityException _noCompute() =>
      UnsupportedCapabilityException(
        DeviceFeature.compute,
        backend: _name,
        reason: 'a fake runs no compute stage',
      );

  @override
  Future<MappedBuffer> mapBuffer(
    StorageBuffer buffer,
    MapMode mode, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) async {
    features.require(DeviceFeature.mappedBuffers, backend: _name);
    final size = sizeInBytes ?? buffer.lengthInBytes - offsetInBytes;
    calls.add(
      RecordedCall(
        'mapBuffer',
        arguments: (
          mode: mode,
          offsetInBytes: offsetInBytes,
          sizeInBytes: size,
        ),
      ),
    );
    return FakeMapping(ByteData(size));
  }

  @override
  ByteData readBufferSync(
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) {
    features.require(DeviceFeature.synchronousReadback, backend: _name);
    return ByteData(sizeInBytes ?? buffer.lengthInBytes - offsetInBytes);
  }

  @override
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) {
    features.require(DeviceFeature.renderBundles, backend: _name);
    descriptor.checkFeatures(features, backend: _name);
    return FakePass.bundle(descriptor, features: features);
  }

  @override
  List<TextureFormat> get hdrOutputFormats => const <TextureFormat>[];

  @override
  DeviceFeatures get features => _features;

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      format == TextureFormat.unknown || unsupportedFormats.contains(format)
      ? TextureFormatSupport.none
      : const TextureFormatSupport(
          sampled: true,
          filterable: true,
          renderable: true,
          blendable: true,
          multisample: true,
          resolve: true,
          depthStencil: true,
        );

  /// True, and settable so a test can be the device that answers no —
  /// `gfx-20n`.
  ///
  /// The reason it is worth setting: a frame that stops multisampling because
  /// the device cannot and a frame that stops because something reads the
  /// surface buffer look identical from outside, and
  /// `FrameResult.antiAliasing` exists to tell them apart. A fake that could
  /// only say yes leaves half of that untested.
  set supportsOffscreenMsaa(bool supported) => _features = supported
      ? _features.union(const <DeviceFeature>[
          DeviceFeature.offscreenMultisample,
        ])
      : _features.without(const <DeviceFeature>[
          DeviceFeature.offscreenMultisample,
        ]);

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    if (descriptor is RenderTargetDescriptor) return _createTarget(descriptor);
    features.require(DeviceFeature.textureWrites, backend: _name);
    final shape = switch (descriptor.dimension) {
      TextureDimension.d2Array => DeviceFeature.textureArrays,
      TextureDimension.d3 => DeviceFeature.texture3D,
      TextureDimension.cube => DeviceFeature.cubeTextures,
      TextureDimension.cubeArray => DeviceFeature.cubeArrayTextures,
      TextureDimension.d1 => DeviceFeature.texture1D,
      TextureDimension.d2 => null,
      _ => throw refuseResource(
        'createTexture',
        'the fake backend cannot allocate a ${descriptor.dimension} texture',
      ),
    };
    if (shape != null) features.require(shape, backend: _name);
    if (descriptor.usage.contains(TextureUsage.storage)) {
      features.require(DeviceFeature.storageTextures, backend: _name);
    }
    calls.add(RecordedCall('createTexture', arguments: descriptor));
    return _born(
      wrapTexture(
        owner: this,
        backend: 'fake ${_serial++}',
        width: descriptor.width,
        height: descriptor.height,
        format: descriptor.format,
        sampleCount: descriptor.sampleCount,
        storageMode: descriptor.storageMode,
        dimension: descriptor.dimension,
        depthOrArrayLayers: descriptor.depthOrArrayLayers,
        mipLevelCount: descriptor.mipLevelCount,
        usage: descriptor.usage,
      ),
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
    features.require(DeviceFeature.textureWrites, backend: _name);
    calls.add(
      RecordedCall(
        'writeTexture',
        arguments: (
          target: target,
          bytes: data.lengthInBytes,
          region: region,
          mipLevel: mipLevel,
        ),
      ),
    );
  }

  @override
  StorageBuffer createBuffer(
    BufferDescriptor descriptor, {
    ByteData? contents,
  }) {
    features.require(DeviceFeature.buffers, backend: _name);
    if (descriptor.usage.contains(BufferUsage.storage)) {
      features.require(DeviceFeature.renderStageStorage, backend: _name);
    }
    calls.add(RecordedCall('createBuffer', arguments: descriptor));
    final serial = _serial++;
    GeometryBuffer? view(BufferUsage usage) => descriptor.usage.contains(usage)
        ? wrapGeometry(
            backend: 'fake buffer $serial',
            offsetInBytes: 0,
            lengthInBytes: descriptor.lengthInBytes,
          )
        : null;
    return _born(
      wrapStorageBuffer(
        owner: this,
        backend: 'fake buffer $serial',
        lengthInBytes: descriptor.lengthInBytes,
        asIndices: view(BufferUsage.index),
        asVertices: view(BufferUsage.vertex),
        usage: descriptor.usage,
      ),
    );
  }

  @override
  void writeBuffer(StorageBuffer target, int offsetInBytes, ByteData bytes) {
    features.require(DeviceFeature.buffers, backend: _name);
    if (offsetInBytes < 0 ||
        offsetInBytes + bytes.lengthInBytes > target.lengthInBytes) {
      throw ArgumentError(
        'writeBuffer: $offsetInBytes + ${bytes.lengthInBytes} does not fit '
        'inside a ${target.lengthInBytes}-byte buffer',
      );
    }
    calls.add(
      RecordedCall(
        'writeBuffer',
        arguments: (
          offsetInBytes: offsetInBytes,
          lengthInBytes: bytes.lengthInBytes,
        ),
      ),
    );
  }

  @override
  QuerySet createQuerySet(QueryType type, int count) {
    features.require(type.feature, backend: _name);
    calls.add(
      RecordedCall('createQuerySet', arguments: (type: type, count: count)),
    );
    return _born(
      wrapQuerySet(
        owner: this,
        backend: 'fake queries ${_serial++}',
        type: type,
        count: count,
      ),
    );
  }

  /// Zeros: nothing was drawn, so nothing passed and no time went by.
  @override
  Future<List<int>> readQueryResults(
    QuerySet querySet, {
    int first = 0,
    int? count,
  }) async => List<int>.filled(count ?? querySet.count - first, 0);

  @override
  void releaseQuerySet(QuerySet querySet) {
    _live.remove(querySet);
    calls.add(RecordedCall('releaseQuerySet', arguments: querySet));
  }

  @override
  TransferEncoder beginTransferPass({String? label}) =>
      FakeTransfer(features, calls);

  /// Decodes the bundle — so bytes that are not one are refused the way every
  /// real backend refuses them — and answers its names. No section is read:
  /// a fake compiles nothing, which is also the software rasteriser's answer.
  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) async {
    final library = FakeLoadedShaderLibrary(ShaderBundle.decode(bytes));
    loadedLibraries.add(library);
    return library;
  }

  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) {
    createdCubeRenderTargets.add(
      FakeCubeTarget(size: size, format: format, mipLevels: mipLevels),
    );
    return _born(
      wrapTexture(
        owner: this,
        backend: 'fake cube ${_serial++}',
        width: size,
        height: size,
        format: format,
        type: TextureType.textureCube,
      ),
    );
  }

  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    // Recorded by no fake and refused by none: this backend answers the shape
    // of a call, not the contents of a texture.
    List<List<ByteData>>? mipLevels,
  }) => faces.length == 6
      ? _born(
          wrapTexture(
            owner: this,
            backend: const Object(),
            width: size,
            height: size,
            format: format,
            type: TextureType.textureCube,
          ),
        )
      : throw refuseResource(
          'createCubeTextureFromPixels',
          'a cube has six faces and ${faces.length} were given',
        );

  @override
  DepthRange get depthRange => DepthRange.zeroToOne;

  @override
  TextureFormat get hdrColorFormat => TextureFormat.r16g16b16a16Float;

  @override
  int get preferredSampleCount => 4;

  @override
  TextureFormat get defaultColorFormat => TextureFormat.b8g8r8a8UNormInt;

  @override
  TextureFormat get defaultDepthStencilFormat => TextureFormat.d24UnormS8Uint;

  TextureHandle _createTarget(RenderTargetDescriptor spec) {
    createdTextures.add(spec);
    return _born(
      wrapTexture(
        owner: this,
        backend: 'fake ${_serial++}',
        width: spec.width,
        height: spec.height,
        format: spec.format,
        sampleCount: spec.sampleCount,
        storageMode: spec.storageMode,
      ),
    );
  }

  @override
  void onFrameComplete(void Function() whenDone) {
    if (completesImmediately) {
      whenDone();
      return;
    }
    pendingFrames.add(whenDone);
  }

  /// Lets the oldest unfinished frame complete.
  void finishOldestFrame() {
    if (pendingFrames.isEmpty) return;
    pendingFrames.removeAt(0)();
  }

  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) {
    final spec = RenderTargetDescriptor(
      width: width,
      height: height,
      format: format,
      storageMode: StorageMode.hostVisible,
    );
    uploadedTextures.add(spec);
    uploadedPixels.add(pixels);
    uploadedMipLevels.add(mipLevels);
    return createTexture(spec);
  }

  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) async {
    if (!readbackFormats.contains(target.format)) {
      throw refuseResource(
        'overwriteTexture',
        'TextureFormat.${target.format.name} is not one '
            'of readbackFormats — the two this call, like readback, insists on.',
      );
    }
    if (mipLevel != 0) {
      throw refuseResource(
        'overwriteTexture',
        'mip level $mipLevel is refused; only the base '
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
    overwrittenTextures.add(
      FakeTextureOverwrite(
        format: target.format,
        region: rect,
        mipLevel: mipLevel,
      ),
    );
  }

  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) {
    final name = '${vertex.name}+${fragment.name}';
    linkedPipelines.add(name);
    return _born(wrapPipeline(owner: this, backend: name, name: name));
  }

  /// Whether a draw with [pipeline] goes ahead: builds it at its first draw
  /// as a lazy driver does, and reports a refusal instead of throwing. A
  /// pipeline [pipelineRefusals] leaves refused is skipped whatever linked.
  bool _linksAtDraw(PipelineHandle pipeline) {
    if (pipelineRefusals.isRefused(pipeline)) return false;
    if (!refusingPipelines.contains(pipeline.name)) return true;
    if (_linkedAtDraw.contains(pipeline)) return true;
    final builds = pipelineBuilds.update(
      pipeline.name,
      (int n) => n + 1,
      ifAbsent: () => 1,
    );
    if (builds > (refusedBuilds ?? builds)) {
      _linkedAtDraw.add(pipeline);
      return true;
    }
    pipelineRefusals.report(
      pipeline,
      PipelineRefusedException(
        pipeline: pipeline.name,
        backend: _name,
        reason: PipelineRefusalReason.link,
        detail: "the fake's driver will not link it",
      ),
    );
    return false;
  }

  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) {
    uploads.add(usage);
    return _born(_geometry(bytes, release: releaseGeometry));
  }

  GeometryBuffer _geometry(
    ByteData bytes, {
    void Function(GeometryBuffer)? release,
  }) => wrapGeometry(
    backend: 'uploaded ${_serial++}',
    offsetInBytes: 0,
    lengthInBytes: bytes.lengthInBytes,
    release: release,
  );

  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) {
    if (offsetInBytes < 0 ||
        offsetInBytes + bytes.lengthInBytes > target.lengthInBytes) {
      throw ArgumentError(
        'overwriteGeometry: $offsetInBytes + ${bytes.lengthInBytes} does not '
        'fit inside a ${target.lengthInBytes}-byte buffer',
      );
    }
    overwrites.add(
      FakeGeometryOverwrite(
        backend: target.backend,
        offsetInBytes: target.offsetInBytes + offsetInBytes,
        lengthInBytes: bytes.lengthInBytes,
      ),
    );
  }

  @override
  void beginFrame() => frames++;

  /// Keeps [frame] in [frameInfos], then counts the frame as [beginFrame]
  /// does.
  @override
  void beginFrameWith(DeviceFrameInfo frame) {
    frameInfos.add(frame);
    super.beginFrameWith(frame);
  }

  @override
  void endFrame() => endedFrames++;

  /// Refuses what the contract refuses, records the rest, and answers zeros
  /// unless [answerReadback] says otherwise. A whole texture outside
  /// [readbackFormats] is "converted" to zeros of its size, and recorded as a
  /// readback of all of it.
  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) {
    final resolved = readbackConverts(texture, region: region)
        ? ScreenRect.of(texture)
        : readbackRegionOf(texture, region);
    readbacks.add(FakeReadback(texture: texture, region: resolved));
    final answer = answerReadback;
    return Future<ByteData>.value(
      answer == null
          ? ByteData(resolved.width * resolved.height * 4)
          : answer(texture, resolved),
    );
  }

  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) {
    onBeginRenderPass?.call(descriptor);
    // `gfx-50n`. The fake refuses what a real device would refuse, because a
    // fake that accepted more would let a test record a pass no backend could
    // open — and a test that passes on a device nobody has is worse than no
    // test.
    descriptor
      ..checkAttachmentLimit(
        limits.maxColorAttachments,
        backend: 'this fake device',
      )
      ..checkFeatures(features, backend: _name);
    final pass = FakePass(
      descriptor,
      stageBindings: stageBindings,
      violations: bindingViolations,
      features: features,
      links: _linksAtDraw,
    );
    passes.add(pass);
    return pass;
  }

  /// Whether [dispose] has been called, for a test that wants to assert a
  /// device was actually torn down rather than merely dropped.
  bool get isDisposed => _isDisposed;

  /// Says [DeviceLossReason.destroyed] on [lost] the first time, as every
  /// backend owes for its own dispose, and closes [lost] and [errors].
  @override
  void dispose() {
    if (!_isDisposed) {
      _isLost = true;
      _lost.add(
        const DeviceLoss(
          reason: DeviceLossReason.destroyed,
          message: 'the fake device was disposed',
        ),
      );
    }
    _isDisposed = true;
    _live.clear();
    unawaited(_lost.close());
    unawaited(_errors.close());
  }

  /// Reports [error] on [errors], as a backend whose API answers late would
  /// — for a test of whoever listens.
  void reportError(DeviceError error) => _errors.add(error);

  @override
  Stream<DeviceError> get errors => _errors.stream;

  /// Loses the device as a backend would, for a test of whoever listens to
  /// [lost]: [isLost] becomes true unless [loss] is the `restored` event that
  /// ends a recoverable loss, and [loss] goes out on [lost].
  void lose(DeviceLoss loss) {
    _isLost = !loss.restored;
    _lost.add(loss);
  }

  @override
  Stream<DeviceLoss> get lost => _lost.stream;

  @override
  bool get isLost => _isLost;

  @override
  void releaseTexture(TextureHandle texture) {
    _live.remove(texture);
    releasedTextures.add(texture);
  }

  @override
  void releaseGeometry(GeometryBuffer geometry) {
    _live.remove(geometry);
    releasedGeometry.add(geometry);
  }

  @override
  void releasePipeline(PipelineHandle pipeline) => _live.remove(pipeline);

  /// Every handle this device made and nobody has given back yet, oldest
  /// first: textures, geometry buffers, buffers, pipelines and query sets.
  ///
  /// **What a leak looks like on a fake.** A real backend's leak is memory
  /// that never comes back, which no test sees; here it is a handle still in
  /// this list after the test has torn down what it built. A handle leaves it
  /// when its `dispose` (or the device's `release…`) runs, and the list
  /// empties when the device itself is disposed, since that ends them all.
  /// A view (`StorageBuffer.asIndices`, `GeometryBuffer.slice`) is its
  /// buffer's, not a handle of its own, and is never listed.
  List<Object> get liveHandles => List<Object>.unmodifiable(_live);

  /// How many handles [liveHandles] holds.
  int get liveHandleCount => _live.length;

  T _born<T extends Object>(T handle) {
    _live.add(handle);
    return handle;
  }
}

/// One cube render target a [FakeBackend] was asked for, as
/// [FakeBackend.createdCubeRenderTargets] lists it.
final class FakeCubeTarget {
  /// A cube [size] texels on a side, in [format], with [mipLevels] levels.
  const FakeCubeTarget({
    required this.size,
    required this.format,
    required this.mipLevels,
  });

  /// The side of each face, in texels.
  final int size;

  /// What each texel holds.
  final TextureFormat format;

  /// How many mip levels it was asked for, the base one counted.
  final int mipLevels;

  @override
  bool operator ==(Object other) =>
      other is FakeCubeTarget &&
      other.size == size &&
      other.format == format &&
      other.mipLevels == mipLevels;

  @override
  int get hashCode => Object.hash(size, format, mipLevels);

  @override
  String toString() =>
      'FakeCubeTarget($size, ${format.name}, mipLevels: $mipLevels)';
}

/// One overwrite of a texture a [FakeBackend] recorded, as
/// [FakeBackend.overwrittenTextures] lists it: wiring, not content.
final class FakeTextureOverwrite {
  /// [region] of level [mipLevel] of a texture in [format] written.
  const FakeTextureOverwrite({
    required this.format,
    required this.region,
    required this.mipLevel,
  });

  /// The format of the texture written.
  final TextureFormat format;

  /// The texels written, the whole texture when the call named none.
  final ScreenRect region;

  /// The mip level written.
  final int mipLevel;

  @override
  bool operator ==(Object other) =>
      other is FakeTextureOverwrite &&
      other.format == format &&
      other.region == region &&
      other.mipLevel == mipLevel;

  @override
  int get hashCode => Object.hash(format, region, mipLevel);

  @override
  String toString() =>
      'FakeTextureOverwrite(${format.name}, $region, mipLevel: $mipLevel)';
}

/// One overwrite of a geometry buffer a [FakeBackend] recorded, as
/// [FakeBackend.overwrites] lists it: wiring, not content.
final class FakeGeometryOverwrite {
  /// [lengthInBytes] bytes written at [offsetInBytes] of [backend].
  const FakeGeometryOverwrite({
    required this.backend,
    required this.offsetInBytes,
    required this.lengthInBytes,
  });

  /// The backend object of the buffer written, shared by every slice of it.
  final Object backend;

  /// Where the write starts, in bytes from the start of [backend]: a slice's
  /// own offset added in.
  final int offsetInBytes;

  /// How many bytes were written.
  final int lengthInBytes;

  @override
  bool operator ==(Object other) =>
      other is FakeGeometryOverwrite &&
      other.backend == backend &&
      other.offsetInBytes == offsetInBytes &&
      other.lengthInBytes == lengthInBytes;

  @override
  int get hashCode => Object.hash(backend, offsetInBytes, lengthInBytes);

  @override
  String toString() =>
      'FakeGeometryOverwrite($lengthInBytes bytes at $offsetInBytes)';
}

/// One readback a [FakeBackend] was asked for, as [FakeBackend.readbacks]
/// lists it.
final class FakeReadback {
  /// [region] of [texture] read back.
  const FakeReadback({required this.texture, required this.region});

  /// The texture read.
  final TextureHandle texture;

  /// The texels read, resolved: the whole texture when the call named none.
  final ScreenRect region;

  @override
  bool operator ==(Object other) =>
      other is FakeReadback &&
      other.texture == texture &&
      other.region == region;

  @override
  int get hashCode => Object.hash(texture, region);

  @override
  String toString() => 'FakeReadback($texture, $region)';
}
