/// What a device can do, as one typed answer instead of a getter per question.
///
/// **Why this replaced the `supportsX` getters.** Fifteen booleans and three
/// numbers had grown on `GraphicsDevice` one capability at a time, each added
/// when a caller first needed to ask, and each a new member every backend had
/// to implement. A capability the interface had not thought of yet had no
/// place to be reported at all, so a backend that *could* do something had no
/// way to say so, and a caller had no way to find out short of trying. A
/// [DeviceFeatures] set is open: a feature added in a later release is a new
/// constant, every backend that does not list it answers false without being
/// touched, and a caller asks one question in one shape.
///
/// The reference model is WebGPU's — features and limits, named the way its
/// specification names them where it has a name — because it is the portable
/// intersection of Metal, Vulkan and Direct3D 12 that somebody else has already
/// argued over. Where this engine needs a word WebGPU does not have (a backend
/// that cannot attach a mip level, a context with no stencil), the feature is
/// the engine's own and says so.
///
/// **An unsupported feature is a refusal, never a substitution.** Every call a
/// feature gates throws [UnsupportedCapabilityException] — a [CapabilityException]
/// that names the feature and the backend — on a device that does not list
/// it. The
/// conformance check `every capability a device reports is honest` holds both
/// directions: a listed feature must work, an unlisted one must refuse.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Capability, CapabilityException, UnsupportedCapabilityException;
import 'package:meta/meta.dart';

import 'formats.dart';

/// Whether a [DeviceFeature] has calls behind it yet.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class FeatureStability {
  const FeatureStability._(this.name);

  /// Part of the 1.0 contract: its calls exist, are promised under semver,
  /// and change only with a major version. A backend that lacks it refuses
  /// them with [UnsupportedCapabilityException] — which is a complete answer, and the
  /// one a later backend release turns into "yes" without the API moving.
  static const FeatureStability stable = FeatureStability._('stable');

  /// Named so that nothing else takes the name, and implemented nowhere. No
  /// backend may report one — [DeviceFeatures] refuses it — and no call exists
  /// for it yet. Giving one its calls is additive: a minor release adds the
  /// calls and turns it [stable], and every backend that does not list it is
  /// unaffected.
  static const FeatureStability reserved = FeatureStability._('reserved');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<FeatureStability> values = <FeatureStability>[
    stable,
    reserved,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static FeatureStability? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'FeatureStability.$name';
}

/// One optional capability of a device.
///
/// **A final class with const instances, not an enum**, so that a capability
/// added later is not a breaking change to every `switch` written against the
/// list — the same shape `LightingModel` has, and for the same reason. Compare
/// by identity or by [name]; both are stable.
///
/// **A [Capability]**, so that a refusal of one is the foundation's
/// [UnsupportedCapabilityException], the one every layer throws.
@immutable
final class DeviceFeature extends Capability {
  const DeviceFeature._(this.name, this.stability);

  /// The stable identifier: WebGPU's spelling where WebGPU has the feature,
  /// the engine's own otherwise. Used in reports, snapshots and refusals.
  @override
  final String name;

  /// A device answers through its features, so a caller asks there first.
  @override
  String get askedBy => '`GraphicsDevice.features`';

  /// Whether its calls are promised, still moving, or not built anywhere.
  final FeatureStability stability;

  // ---------------------------------------------------------------- stable
  // The capabilities the `supportsX` getters asked about before 0.9, each
  // under the name it is reported by now. Their getters forward here.

  /// A multisampled offscreen target can be allocated and resolved. Was
  /// `supportsOffscreenMsaa`.
  static const offscreenMultisample = DeviceFeature._(
    'offscreen-multisample',
    FeatureStability.stable,
  );

  /// `PassEncoder.setBlendColor` reaches the hardware, and the two
  /// colour-reading constant factors (`BlendFactor.blendColor`,
  /// `BlendFactor.oneMinusBlendColor`) may be named: WebGPU's `constant` and
  /// `one-minus-constant`, which read the constant channel by channel. Was
  /// `supportsBlendColor`.
  ///
  /// **The colour pair only, since 1.0.0-rc.1.** It named all four
  /// constant-reading factors, and WebGPU, which has no factor that reads the
  /// constant's alpha for every channel, could list none of them. The alpha
  /// pair is [blendConstantAlpha].
  static const blendConstant = DeviceFeature._(
    'blend-constant',
    FeatureStability.stable,
  );

  /// A texture with a hand-supplied mip chain samples correctly. Was
  /// `supportsMipmaps`.
  static const manualMipmaps = DeviceFeature._(
    'manual-mipmaps',
    FeatureStability.stable,
  );

  /// Cube textures can be created, sampled and drawn into face by face. Was
  /// `supportsCubeTextures`.
  static const cubeTextures = DeviceFeature._(
    'cube-textures',
    FeatureStability.stable,
  );

  /// A pass can draw into a mip level below the base. Was
  /// `supportsRenderToMip`.
  static const renderToMipLevel = DeviceFeature._(
    'render-to-mip-level',
    FeatureStability.stable,
  );

  /// `PolygonMode.line` draws edges. Was `supportsWireframe`.
  static const wireframe = DeviceFeature._(
    'wireframe',
    FeatureStability.stable,
  );

  /// `PassEncoder.setAlphaToCoverage` spreads alpha over a multisampled
  /// pixel's samples. Was `supportsAlphaToCoverage`.
  static const alphaToCoverage = DeviceFeature._(
    'alpha-to-coverage',
    FeatureStability.stable,
  );

  /// The depth attachment carries a stencil `PassEncoder.setStencil` tests
  /// against. Was `supportsStencil`.
  static const stencil = DeviceFeature._('stencil', FeatureStability.stable);

  /// Each labelled pass is timed on the GPU and reported through
  /// `GraphicsDevice.gpuTimings`. Was `supportsGpuTimestamps`. Explicit
  /// query sets are [timestampQuery].
  static const gpuTimestamps = DeviceFeature._(
    'gpu-timestamps',
    FeatureStability.stable,
  );

  /// Compute pipelines, storage buffers, compute passes and buffer readback.
  /// Was `supportsCompute`.
  static const compute = DeviceFeature._('compute', FeatureStability.stable);

  /// A 32-bit float texture samples with linear filtering. WebGPU's
  /// `float32-filterable`. Half of what `supportsFloat32Filtering` asked.
  static const float32Filterable = DeviceFeature._(
    'float32-filterable',
    FeatureStability.stable,
  );

  /// A 32-bit float texture can be a colour attachment. The other half of
  /// what `supportsFloat32Filtering` asked — that getter answers true only
  /// when a device has both.
  static const float32Renderable = DeviceFeature._(
    'float32-renderable',
    FeatureStability.stable,
  );

  /// Each colour attachment of a pass blends with its own state. Was
  /// `supportsIndependentBlend`.
  static const independentBlend = DeviceFeature._(
    'independent-blend',
    FeatureStability.stable,
  );

  // ------------------------------------------------------------- since 1.0
  // What WebGPU and WebGL2 can do between them and the contract could not
  // express before 1.0. Every one has its calls; a backend lacking one
  // refuses them by name.

  /// `TextureDimension.d2Array` textures: created, sampled, written.
  static const textureArrays = DeviceFeature._(
    '2d-array-textures',
    FeatureStability.stable,
  );

  /// `TextureDimension.d3` textures: created, sampled, written.
  static const texture3D = DeviceFeature._(
    '3d-textures',
    FeatureStability.stable,
  );

  /// `TextureDimension.cubeArray` textures. Optional in WebGL2 (absent),
  /// core in WebGPU.
  static const cubeArrayTextures = DeviceFeature._(
    'cube-array-textures',
    FeatureStability.stable,
  );

  /// A pass can draw into one layer of an array texture or one slice of a 3D
  /// texture — `ColorTarget.layer` above zero.
  static const renderToArrayLayer = DeviceFeature._(
    'render-to-array-layer',
    FeatureStability.stable,
  );

  /// `GraphicsDevice.createTexture` and
  /// `GraphicsDevice.writeTexture`: any format, level and layer, not only the
  /// RGBA8 base level `overwriteTexture` takes. Colour formats: a depth or
  /// stencil texture is filled by a pass, and `writeTexture` refuses one
  /// with an [ArgumentError], as WebGPU does.
  static const textureWrites = DeviceFeature._(
    'texture-writes',
    FeatureStability.stable,
  );

  /// `GraphicsDevice.createBuffer` and `GraphicsDevice.writeBuffer` for the
  /// buffer usages that are not storage — vertex, index, uniform, copy, map.
  /// Storage usage additionally needs [compute] or [renderStageStorage].
  /// `GraphicsDevice.readBuffer` of a buffer made here with
  /// `BufferUsage.hostReadable` belongs to this feature too, so a device
  /// with buffers and no compute can still read one back.
  static const buffers = DeviceFeature._('buffers', FeatureStability.stable);

  /// `TransferEncoder.copyBufferToBuffer` and `TransferEncoder.clearBuffer`.
  static const bufferCopy = DeviceFeature._(
    'buffer-copy',
    FeatureStability.stable,
  );

  /// `TransferEncoder.copyTextureToTexture`.
  static const textureCopy = DeviceFeature._(
    'texture-copy',
    FeatureStability.stable,
  );

  /// `TransferEncoder.copyBufferToTexture` and
  /// `TransferEncoder.copyTextureToBuffer`.
  static const bufferTextureCopy = DeviceFeature._(
    'buffer-texture-copy',
    FeatureStability.stable,
  );

  /// A compute stage writes (or only reads) a texture —
  /// `ComputeEncoder.bindStorageTexture` with `StorageTextureAccess.writeOnly`
  /// or `readOnly`, in a format whose `TextureFormatSupport.storage` is true.
  static const storageTextures = DeviceFeature._(
    'storage-textures',
    FeatureStability.stable,
  );

  /// `StorageTextureAccess.readWrite`, in a format whose
  /// `TextureFormatSupport.storageReadWrite` is true.
  static const readWriteStorageTextures = DeviceFeature._(
    'read-write-storage-textures',
    FeatureStability.stable,
  );

  /// Storage buffers and storage textures bound to a render pipeline's
  /// stages — `PassEncoder.bindStorageBuffer` and
  /// `PassEncoder.bindStorageTexture`.
  static const renderStageStorage = DeviceFeature._(
    'render-stage-storage',
    FeatureStability.stable,
  );

  /// `PassEncoder.drawIndirect`: an indexed draw whose counts a buffer holds,
  /// written by a compute pass and never read back.
  static const indirectDraw = DeviceFeature._(
    'indirect-draw',
    FeatureStability.stable,
  );

  /// `ComputeEncoder.dispatchIndirect`: a dispatch whose grid a buffer holds.
  static const indirectDispatch = DeviceFeature._(
    'indirect-dispatch',
    FeatureStability.stable,
  );

  /// An indirect draw honours a non-zero first instance. WebGPU's
  /// `indirect-first-instance`.
  static const indirectFirstInstance = DeviceFeature._(
    'indirect-first-instance',
    FeatureStability.stable,
  );

  /// `PassEncoder.drawNonIndexed`: vertices drawn in order, no index buffer.
  static const nonIndexedDraw = DeviceFeature._(
    'non-indexed-draw',
    FeatureStability.stable,
  );

  /// `PassEncoder.setDepthBias`: constant and slope-scaled depth offset.
  static const depthBias = DeviceFeature._(
    'depth-bias',
    FeatureStability.stable,
  );

  /// `PassEncoder.setColorWriteMask`: channels a draw leaves alone.
  static const colorWriteMask = DeviceFeature._(
    'color-write-mask',
    FeatureStability.stable,
  );

  /// `PassEncoder.setDepthClamp`: depth clamped to the range instead of
  /// clipped. WebGPU's `depth-clip-control` (`unclippedDepth`).
  static const depthClamp = DeviceFeature._(
    'depth-clip-control',
    FeatureStability.stable,
  );

  /// `BlendOperation.min` and `BlendOperation.max`.
  static const minMaxBlend = DeviceFeature._(
    'min-max-blend',
    FeatureStability.stable,
  );

  /// The four `BlendFactor`s that read a fragment's second output. WebGPU's
  /// `dual-source-blending`.
  static const dualSourceBlending = DeviceFeature._(
    'dual-source-blending',
    FeatureStability.stable,
  );

  /// `SamplerDescriptor.compare`: a sampler that answers a depth comparison.
  static const samplerCompare = DeviceFeature._(
    'sampler-compare',
    FeatureStability.stable,
  );

  /// `SamplerDescriptor.lodMinClamp` and `SamplerDescriptor.lodMaxClamp`.
  static const samplerLodClamp = DeviceFeature._(
    'sampler-lod-clamp',
    FeatureStability.stable,
  );

  /// `SamplerDescriptor.borderColor`: clamp to a border colour. Not in WebGPU
  /// or WebGL2; Metal and Vulkan have it.
  static const samplerBorderColor = DeviceFeature._(
    'sampler-border-color',
    FeatureStability.stable,
  );

  /// Occlusion query sets — `QueryType.occlusion`,
  /// `PassEncoder.beginOcclusionQuery`.
  static const occlusionQuery = DeviceFeature._(
    'occlusion-query',
    FeatureStability.stable,
  );

  /// Timestamp query sets — `QueryType.timestamp`, `PassTimestampWrites`.
  /// WebGPU's `timestamp-query`.
  static const timestampQuery = DeviceFeature._(
    'timestamp-query',
    FeatureStability.stable,
  );

  /// Every BC format `TextureFormat` names samples on this device — BC1, BC3,
  /// BC5 and BC7, with their sRGB variants — which is what WebGPU's
  /// `texture-compression-bc` means. A device with only part of the family
  /// (WebGL2 with BPTC alone) does not report this, and says per format
  /// through `textureFormatSupport`.
  static const textureCompressionBC = DeviceFeature._(
    'texture-compression-bc',
    FeatureStability.stable,
  );

  /// ETC2 samples on this device. WebGPU's `texture-compression-etc2`.
  static const textureCompressionETC2 = DeviceFeature._(
    'texture-compression-etc2',
    FeatureStability.stable,
  );

  /// ASTC LDR samples on this device. WebGPU's `texture-compression-astc`.
  static const textureCompressionASTC = DeviceFeature._(
    'texture-compression-astc',
    FeatureStability.stable,
  );

  /// ASTC HDR samples on this device.
  static const textureCompressionASTCHdr = DeviceFeature._(
    'texture-compression-astc-hdr',
    FeatureStability.stable,
  );

  /// A 32-bit float attachment blends. WebGPU's `float32-blendable`.
  static const float32Blendable = DeviceFeature._(
    'float32-blendable',
    FeatureStability.stable,
  );

  /// `TextureFormat.r11g11b10UFloat` is a colour attachment. WebGPU's
  /// `rg11b10ufloat-renderable`.
  static const rg11b10Renderable = DeviceFeature._(
    'rg11b10ufloat-renderable',
    FeatureStability.stable,
  );

  /// Shaders may use 16-bit floats. WebGPU's `shader-f16`. A shader-language
  /// feature: a bundle needing it is refused by `loadShaders` where it is
  /// absent, and no call here is gated by it.
  static const shaderF16 = DeviceFeature._(
    'shader-f16',
    FeatureStability.stable,
  );

  /// Subgroup operations in compute and fragment stages. WebGPU's
  /// `subgroups`. A shader-language feature, as [shaderF16].
  static const subgroups = DeviceFeature._(
    'subgroups',
    FeatureStability.stable,
  );

  /// User clip distances in a vertex stage. WebGPU's `clip-distances`. A
  /// shader-language feature, as [shaderF16].
  static const clipDistances = DeviceFeature._(
    'clip-distances',
    FeatureStability.stable,
  );

  /// `PassEncoder.bindUniformBytes` and `ComputeEncoder.bindUniformBytes`: a
  /// block filled from laid-out bytes rather than named float members, for
  /// integer and packed uniforms. The nearest portable thing to push
  /// constants; see [immediateData] for the real one.
  static const uniformBytes = DeviceFeature._(
    'uniform-bytes',
    FeatureStability.stable,
  );

  /// `GraphicsDevice.mapBuffer`: a buffer range mapped into host memory for
  /// reading or writing — the staging-buffer path. WebGPU's `mapAsync`.
  static const mappedBuffers = DeviceFeature._(
    'mapped-buffers',
    FeatureStability.stable,
  );

  /// `GraphicsDevice.readBufferSync`: a buffer read back in the calling
  /// turn, stalling until the GPU is done with it. WebGL2's
  /// `getBufferSubData`; WebGPU has no such call by design.
  static const synchronousReadback = DeviceFeature._(
    'synchronous-readback',
    FeatureStability.stable,
  );

  /// [QueryType.pipelineStatistics] query sets and
  /// `PassEncoder.beginPipelineStatisticsQuery`.
  static const pipelineStatisticsQuery = DeviceFeature._(
    'pipeline-statistics-query',
    FeatureStability.stable,
  );

  /// `GraphicsDevice.createRenderBundleEncoder` and
  /// `PassEncoder.executeBundles`: draws recorded once, replayed often.
  static const renderBundles = DeviceFeature._(
    'render-bundles',
    FeatureStability.stable,
  );

  /// `PassEncoder.multiDraw`: several indexed draws in one call. WebGL2's
  /// `WEBGL_multi_draw`.
  static const multiDraw = DeviceFeature._(
    'multi-draw',
    FeatureStability.stable,
  );

  /// `PassEncoder.multiDrawIndirect`: many indirect draws from one call,
  /// optionally with a GPU-written count. WebGPU's `multi-draw-indirect`.
  static const multiDrawIndirect = DeviceFeature._(
    'multi-draw-indirect',
    FeatureStability.stable,
  );

  /// A non-zero `IndexedDraw.baseVertex` or `IndexedDraw.firstInstance` on a
  /// direct draw. Core in WebGPU; WebGL2's
  /// `WEBGL_draw_instanced_base_vertex_base_instance`.
  static const baseVertexBaseInstance = DeviceFeature._(
    'base-vertex-base-instance',
    FeatureStability.stable,
  );

  /// A reversed projection keeps its precision here: clip space puts depth
  /// in `[0, 1]` (`GraphicsDevice.depthRange` is `DepthRange.zeroToOne`) and
  /// `GraphicsDevice.defaultDepthStencilFormat` stores floating point.
  ///
  /// **A property of two answers the device already gives, not a call.**
  /// Any device draws a reversed projection — near at one, far at nought,
  /// cleared to nought and tested with `greater` — and draws it correctly.
  /// What this says is whether doing so *gains* anything. A float's
  /// precision follows its exponent, so with near at one and far at nought
  /// the precision lost to a perspective divide is handed back as the
  /// distance grows; with depth stored in 24 fixed bits, or squeezed into
  /// `[-1, 1]` first, the two cancel nowhere and the reversal buys nothing.
  ///
  /// Metal and Vulkan through Impeller where the context's depth format is
  /// `d32FloatS8UInt`, WebGPU, WebGL2 with `EXT_clip_control`, and the
  /// software rasteriser, whose depth is a float everywhere.
  static const reversedDepth = DeviceFeature._(
    'reversed-depth',
    FeatureStability.stable,
  );

  /// `PassEncoder.setViewport` takes a rectangle that starts left of or
  /// above the target and reaches past its far edges, and draws what of it
  /// falls on the target — the scissor and the target cut it, as any
  /// viewport is cut. A target can then be one window of a larger frame,
  /// drawn through that frame's own projection: a tile of a photo is the
  /// photo's pixels rather than a crop's.
  ///
  /// **What moving the corner by whole pixels changes.** On the software
  /// rasteriser, nothing but where the fragments land: it measures window
  /// positions from the viewport's corner and adds the corner to the pixel's
  /// whole-number index, so every input a fragment gets is the bits the
  /// unmoved viewport gave it. WebGL2 adds the corner in the viewport
  /// transform, in floats, before the hardware snaps positions to its
  /// sub-pixel grid; a position that lands within a float's rounding of a
  /// grid line can snap the other way, and nowhere else does it differ.
  ///
  /// Not listed by WebGPU, whose `setViewport` must lie inside the
  /// attachment, nor by Impeller, which promises nothing about a viewport
  /// outside the target on Metal. A tile there is drawn through a crop of
  /// the projection instead, and is the frame's pixels to within rounding.
  static const viewportBeyondTarget = DeviceFeature._(
    'viewport-beyond-target',
    FeatureStability.stable,
  );

  /// One render pass draws several views: `RenderPassDescriptor.viewMask`
  /// names them, every attachment is an array texture with a layer per
  /// view, and a stage reads which view it is drawing as its view index
  /// (`gl_ViewIndex`, `@builtin(view_index)`). How many views one pass may
  /// draw is `DeviceLimits.maxMultiviewViews`.
  ///
  /// **The shape for stereo and for XR.** WebGL2 lists it where the context
  /// offers `OVR_multiview2`; the wgpu device (since 1.0.0-rc.3) where its
  /// build links the wgpu-native that can be told the views (the `multiview`
  /// user define of `flutter3d_wgpu`) and the adapter draws two at once on
  /// Vulkan, Metal or Direct3D 12; the software rasteriser when its
  /// constructor asks. WebGPU has no multiview yet, and Impeller none:
  /// flutter_gpu has no 2D array texture, no layered render target and no
  /// view index in its stages. A pass that names a view mask on such
  /// a device is refused with this feature named, and `ViewPasses` draws the
  /// same views as one pass per view instead, each into its own layer, which
  /// every device with [renderToArrayLayer] can.
  static const multiview = DeviceFeature._(
    'multiview',
    FeatureStability.stable,
  );

  /// A texture is handed to another device, or another API, without a copy:
  /// `GraphicsDevice.exportTexture` answers a `NativeHandle` for it (an
  /// `MTLTexture` or an IOSurface on Apple platforms, an `AHardwareBuffer`
  /// on Android, Vulkan external memory elsewhere) and
  /// `GraphicsDevice.importTexture` makes a texture over one.
  ///
  /// A device lists it when it can do both halves for at least one
  /// `NativeHandleKind`, and says which in `GraphicsDevice.shareableKinds`.
  /// Where two devices have no kind in common, `SharedTexture` copies
  /// through host memory instead, which every device can.
  static const sharedTextures = DeviceFeature._(
    'shared-textures',
    FeatureStability.stable,
  );

  /// [sharedTextures] for buffers: `GraphicsDevice.exportBuffer` and
  /// `GraphicsDevice.importBuffer`, and `SharedBuffer` with the copy through
  /// host memory where the two devices have no kind in common.
  static const sharedBuffers = DeviceFeature._(
    'shared-buffers',
    FeatureStability.stable,
  );

  /// A `GpuFence` one device signals and another waits on, so work on two
  /// queues is ordered without the CPU waiting for either: `MTLSharedEvent`
  /// on Apple platforms, a Vulkan external semaphore elsewhere.
  /// `GraphicsDevice.createFence`, `signalFence`, `waitFence`, `exportFence`
  /// and `importFence`.
  static const sharedFences = DeviceFeature._(
    'shared-fences',
    FeatureStability.stable,
  );

  /// `TextureDimension.d1` textures: one row of texels, created, sampled,
  /// written. Core in WebGPU; WebGL2 has none (OpenGL ES never had one), and
  /// a caller there makes a 2D texture one texel high.
  static const texture1D = DeviceFeature._(
    '1d-textures',
    FeatureStability.stable,
  );

  /// A non-zero `DepthBias.clamp`: the depth offset is capped at the clamp.
  /// Needs [depthBias] too. Core in WebGPU; WebGL2's `polygonOffset` has no
  /// clamp, so a device there refuses a clamp rather than draw unclamped.
  static const depthBiasClamp = DeviceFeature._(
    'depth-bias-clamp',
    FeatureStability.stable,
  );

  // 1.0.0-rc.1: capabilities every backend was assumed to have, named now,
  // because a feature that gates a call 1.0 backends already accept can
  // never be added later — the honesty check would then fail a 1.0 backend
  // that does not list it.

  /// `PrimitiveType.triangleStrip` and `PrimitiveType.lineStrip` assemble
  /// as strips, with **primitive restart always on**: an all-ones index
  /// (`0xFFFF` for `IndexType.int16`, `0xFFFFFFFF` for `IndexType.int32`) in
  /// an indexed strip ends it, and the next index starts a new one, as WebGPU
  /// and WebGL2 always do. A list topology has no restart, and an all-ones
  /// index in one is undefined (WebGL2 restarts on it there too), so none is
  /// written into a list.
  static const primitiveStrips = DeviceFeature._(
    'primitive-strips',
    FeatureStability.stable,
  );

  /// `PrimitiveType.point` draws each vertex as one pixel-sized point. A
  /// point's size is one pixel on every backend; a stage that writes another
  /// size is not honoured everywhere (WebGPU has none), so nothing may rely
  /// on it.
  static const pointPrimitives = DeviceFeature._(
    'point-primitives',
    FeatureStability.stable,
  );

  /// `IndexType.int32` indices bind and draw. Every backend here has them;
  /// Impeller's OpenGL ES path is the one API with a capability for it.
  static const indexUint32 = DeviceFeature._(
    'index-uint32',
    FeatureStability.stable,
  );

  /// `BlendFactor.blendAlpha` and `BlendFactor.oneMinusBlendAlpha`: GL's
  /// `CONSTANT_ALPHA` pair, which read the constant's alpha for every
  /// channel. Needs [blendConstant] too, for the setter. Not in WebGPU.
  static const blendConstantAlpha = DeviceFeature._(
    'blend-constant-alpha',
    FeatureStability.stable,
  );

  /// A `PassViewport` whose rectangle is not whole pixels. WebGPU's
  /// `setViewport` takes floats; WebGL2's `viewport` and flutter_gpu's
  /// `PassViewport` take integers, and a backend there refuses a fraction rather
  /// than round it. The depth range needs no feature: every backend has it.
  static const fractionalViewport = DeviceFeature._(
    'fractional-viewport',
    FeatureStability.stable,
  );

  /// `PassEncoder.bindUniformBuffer`: a range of a buffer made with
  /// `BufferUsage.uniform` bound as a stage's uniform block, rather than the
  /// block filled from members or bytes at every bind. flutter_gpu's
  /// `bindUniform(slot, BufferView)`, WebGPU's uniform buffer binding.
  static const uniformBuffers = DeviceFeature._(
    'uniform-buffers',
    FeatureStability.stable,
  );

  // 1.0.0-rc.1, too: promises one standard cannot keep, named before the
  // freeze for the reason the block above `primitiveStrips` gives.

  /// A `PassEncoder.setStencil` whose back face reads or writes other bits
  /// than its front: `StencilState.readMask` and `writeMask` per face.
  /// Vulkan, Metal, OpenGL ES and flutter_gpu state them per face; WebGPU
  /// has one pair per pipeline, and so has Direct3D 12 without
  /// `IndependentFrontAndBackStencilRefMaskSupported`. WebGL takes them per
  /// face and then refuses every draw whose faces differ. A backend without it
  /// refuses differing masks (`StencilState.checkFaces`) rather than draw
  /// both faces with the front's. The compare and the three operations are
  /// per face everywhere and need nothing.
  static const separateStencilMasks = DeviceFeature._(
    'separate-stencil-masks',
    FeatureStability.stable,
  );

  /// A `ClearColor.uint` or `ClearColor.sint` clears every channel exactly,
  /// past 2^24 too: an `r32UInt` id buffer cleared to 16777217 holds
  /// 16777217. WebGL2's `clearBufferuiv`, WebGPU's clear value and the
  /// software rasteriser carry the integer; flutter_gpu takes a float32
  /// `Vector4`, which holds integers exactly only up to 2^24. Without it,
  /// `RenderPassDescriptor.checkFeatures` refuses an integer clear with a
  /// channel past 2^24 rather than clear to the nearest float.
  static const exactIntegerClear = DeviceFeature._(
    'exact-integer-clear',
    FeatureStability.stable,
  );

  // 1.0.0-rc.3.

  /// A fragment stage writes the depth stored for its fragment
  /// (`gl_FragDepth`, `@builtin(frag_depth)`, a Dart stage's
  /// `FragmentContext.fragDepth`) in place of the depth the rasteriser
  /// interpolated. Metal, Vulkan, desktop GL, WebGL2, WebGPU and the
  /// software rasteriser all can; GLSL ES 1.00 cannot, so Impeller's OpenGL
  /// ES path, which compiles every stage as ES 1.00, does not list it.
  ///
  /// **A shader-language feature, as [shaderF16]: no call is gated by it.**
  /// It tells the renderer which of two ways to draw a thing it can draw
  /// either way. Without it the directional shadow's static casters are
  /// not kept in an atlas of their own and copied into each redrawn tile,
  /// since the copy would carry their depth in colour only and a dynamic
  /// caster behind one of them would write over its shadow; every caster
  /// is drawn into the tile instead, which is exact and slower.
  static const fragmentDepth = DeviceFeature._(
    'fragment-depth',
    FeatureStability.stable,
  );

  // --------------------------------------------------------------- reserved
  // Named, not built. No backend may report these and no call exists yet.

  /// Ray queries against an acceleration structure from any stage.
  static const rayQuery = DeviceFeature._(
    'ray-query',
    FeatureStability.reserved,
  );

  /// Task and mesh stages in place of vertex assembly.
  static const meshShaders = DeviceFeature._(
    'mesh-shaders',
    FeatureStability.reserved,
  );

  /// Resources indexed from a shader by number rather than bound by name.
  static const bindlessResources = DeviceFeature._(
    'bindless-resources',
    FeatureStability.reserved,
  );

  /// Bytes recorded straight into the command stream for a draw — push
  /// constants. WebGPU's `immediate-data` proposal; see `uniformBytes` for
  /// what is portable today.
  static const immediateData = DeviceFeature._(
    'immediate-data',
    FeatureStability.reserved,
  );

  // 1.0: the names the directions after it need, taken now so that a minor
  // gives each its calls without anything else having used the name.

  /// Shading at a coarser rate than one invocation per pixel over parts of
  /// a target: Vulkan's fragment shading rate, Metal's rasterization rate
  /// maps, Direct3D's variable rate shading. For foveated rendering.
  static const variableRateShading = DeviceFeature._(
    'variable-rate-shading',
    FeatureStability.reserved,
  );

  /// Resolve modes for a multisampled depth attachment (the sample at zero,
  /// the minimum, the maximum), where today only colour resolves.
  static const depthResolve = DeviceFeature._(
    'depth-resolve',
    FeatureStability.reserved,
  );

  /// A second queue that runs compute beside the frame's drawing, ordered
  /// against it by [sharedFences]' fences rather than by submission order.
  static const asyncCompute = DeviceFeature._(
    'async-compute',
    FeatureStability.reserved,
  );

  /// 64-bit integers in a stage, with 64-bit atomics on storage buffers.
  static const shaderInt64 = DeviceFeature._(
    'shader-int64',
    FeatureStability.reserved,
  );

  /// Rasterization that covers every pixel a triangle touches at all, not
  /// only those whose centre it covers: for voxelization and occlusion.
  static const conservativeRasterization = DeviceFeature._(
    'conservative-rasterization',
    FeatureStability.reserved,
  );

  /// A test that discards a fragment whose stored depth lies outside a
  /// range, for light culling and stencil-shadow bounds.
  static const depthBounds = DeviceFeature._(
    'depth-bounds',
    FeatureStability.reserved,
  );

  /// A presenter that shows the frame in a high dynamic range or wide gamut
  /// colour space (extended sRGB, Display P3, BT.2100 PQ or HLG) instead of
  /// sRGB.
  static const presenterColorSpaces = DeviceFeature._(
    'presenter-color-spaces',
    FeatureStability.reserved,
  );

  // 1.0.0-rc.1: the names Direct3D 12 has and the other three standards
  // have not yet, taken before the freeze so a minor can give each its calls.

  /// Work the GPU schedules for itself: a graph of nodes, each a compute
  /// (or mesh) shader that launches records into the nodes after it, with
  /// no round trip through the CPU between them. Direct3D 12's work graphs
  /// (Agility SDK 1.613); Vulkan has an AMD extension, Metal and WebGPU
  /// nothing. On Vulkan and Metal a backend would run the graph as a chain
  /// of indirect dispatches. Reserved so that a GPU-driven pipeline above
  /// the HAL has a name to ask for; whether it becomes a call here or a
  /// layer of its own is not decided.
  static const workGraphs = DeviceFeature._(
    'work-graphs',
    FeatureStability.reserved,
  );

  /// The GPU records which mip levels and regions of a texture a sampling
  /// draw actually touched, into a feedback texture the host reads: the
  /// input a texture streamer decides residency from. Direct3D 12's sampler
  /// feedback (MinMip and MipRegionUsed maps); Vulkan, Metal and WebGPU have
  /// no equivalent, and a backend there would derive the same answer from
  /// a shader that writes it out. Useful only beside sparse (tiled)
  /// textures, which arrive in a minor of their own.
  static const samplerFeedback = DeviceFeature._(
    'sampler-feedback',
    FeatureStability.reserved,
  );

  // 1.0.0-rc.2: the readback formats past RGBA8, named before the freeze so
  // the readback by level that a minor adds can be gated by them.

  /// Reading a float colour texture (`r16Float`, `r32Float`, `rgba16Float`
  /// and their kin) back to the host as its own texels, not converted to
  /// RGBA8 as `GraphicsDevice.readback` converts every format. Arrives with
  /// a new member that takes a `TextureCopyLocation` and an extent and
  /// refuses by default; `readback` itself stays RGBA8.
  static const floatReadback = DeviceFeature._(
    'float-readback',
    FeatureStability.reserved,
  );

  /// Reading a depth texture back to the host as depth values, for picking
  /// and occlusion tools. WebGL2 cannot read depth at all, and WebGPU copies
  /// only `depth32float` and `depth16unorm` out of a texture. Arrives with
  /// the same new member as [floatReadback].
  static const depthReadback = DeviceFeature._(
    'depth-readback',
    FeatureStability.reserved,
  );

  // 1.0.0-rc.3: named before the freeze, so the minor that binds a
  // material's resources as one object gates it by this name.

  /// A material's uniform ranges and textures made once into one immutable
  /// set and bound with one call per draw: Vulkan's descriptor sets, Metal's
  /// argument buffers, WebGPU's bind groups, flutter_gpu's `BindingSet`
  /// (flutter/flutter#190400, in Flutter 3.50). Today every backend binds
  /// each block and texture by name per draw, which is what this saves.
  /// `GpuRenderBackend.upstreamFeatures` on Impeller says whether the
  /// running Flutter has the sets before the floor carries them.
  static const bindingSets = DeviceFeature._(
    'binding-sets',
    FeatureStability.reserved,
  );

  /// A [multiview] pass draws into multisampled attachments and resolves
  /// them, every layer into its layer — since 1.0.0-rc.3: a
  /// `RenderPassDescriptor.viewMask` pass whose colour attachment is a
  /// multisampled 2D array texture with a single-sampled one of as many
  /// layers as its `ColorTarget.resolveTexture`.
  ///
  /// **What a headset's scene pass needs to keep its edges.** Without it a
  /// renderer drawing the views in one pass draws them with one sample a
  /// pixel, or goes back to a pass per view to multisample. Vulkan, Metal
  /// and Direct3D 12 can; wgpu draws it where the adapter allows
  /// multisampled array textures (`MULTISAMPLE_ARRAY`). WebGL2's
  /// `OVR_multiview2` has no multisampled form, and `OCULUS_multiview`,
  /// which has, is a browser's on Quest alone.
  static const multiviewMultisample = DeviceFeature._(
    'multiview-multisample',
    FeatureStability.stable,
  );

  /// Every feature this version of the contract names, in declaration order.
  ///
  /// What a capability report lists and what the conformance honesty check
  /// walks. A later version appends; nothing is ever removed from it.
  static const List<DeviceFeature> values = <DeviceFeature>[
    offscreenMultisample,
    blendConstant,
    manualMipmaps,
    cubeTextures,
    renderToMipLevel,
    wireframe,
    alphaToCoverage,
    stencil,
    gpuTimestamps,
    compute,
    float32Filterable,
    float32Renderable,
    independentBlend,
    textureArrays,
    texture3D,
    cubeArrayTextures,
    renderToArrayLayer,
    textureWrites,
    buffers,
    bufferCopy,
    textureCopy,
    bufferTextureCopy,
    storageTextures,
    readWriteStorageTextures,
    renderStageStorage,
    indirectDraw,
    indirectDispatch,
    indirectFirstInstance,
    nonIndexedDraw,
    depthBias,
    colorWriteMask,
    depthClamp,
    minMaxBlend,
    dualSourceBlending,
    samplerCompare,
    samplerLodClamp,
    samplerBorderColor,
    occlusionQuery,
    timestampQuery,
    textureCompressionBC,
    textureCompressionETC2,
    textureCompressionASTC,
    textureCompressionASTCHdr,
    float32Blendable,
    rg11b10Renderable,
    shaderF16,
    subgroups,
    clipDistances,
    uniformBytes,
    mappedBuffers,
    synchronousReadback,
    pipelineStatisticsQuery,
    renderBundles,
    multiDraw,
    multiDrawIndirect,
    baseVertexBaseInstance,
    reversedDepth,
    rayQuery,
    meshShaders,
    bindlessResources,
    immediateData,
    viewportBeyondTarget,
    multiview,
    sharedTextures,
    sharedBuffers,
    sharedFences,
    variableRateShading,
    depthResolve,
    asyncCompute,
    shaderInt64,
    conservativeRasterization,
    depthBounds,
    presenterColorSpaces,
    texture1D,
    depthBiasClamp,
    primitiveStrips,
    pointPrimitives,
    indexUint32,
    blendConstantAlpha,
    fractionalViewport,
    uniformBuffers,
    separateStencilMasks,
    exactIntegerClear,
    workGraphs,
    samplerFeedback,
    floatReadback,
    depthReadback,
    fragmentDepth,
    bindingSets,
    multiviewMultisample,
  ];

  /// The feature called [name], or null for a name this version does not
  /// know — which is what a report written by a newer version carries.
  static DeviceFeature? byName(String name) {
    for (final feature in values) {
      if (feature.name == name) return feature;
    }
    return null;
  }

  @override
  String toString() => 'DeviceFeature($name)';
}

/// The features one device has: a set that answers [has], and that can say
/// what it refuses in words a caller can act on.
@immutable
final class DeviceFeatures {
  /// The features in [features]. Throws an [ArgumentError] for a
  /// [FeatureStability.reserved] one: nothing implements those, so a device
  /// listing one would be reporting something no call can deliver.
  DeviceFeatures(Iterable<DeviceFeature> features)
    : _features = Set<DeviceFeature>.unmodifiable(features) {
    final reserved = _features
        .where((DeviceFeature f) => f.stability == FeatureStability.reserved)
        .map((DeviceFeature f) => f.name)
        .toList();
    if (reserved.isNotEmpty) {
      throw ArgumentError(
        'reserved features cannot be reported — nothing implements '
        '${reserved.join(', ')} yet',
      );
    }
  }

  /// A device that has none: what a fake starts from.
  static final DeviceFeatures none = DeviceFeatures(const <DeviceFeature>[]);

  final Set<DeviceFeature> _features;

  /// Whether the device has [feature].
  bool has(DeviceFeature feature) => _features.contains(feature);

  /// Every feature the device has, in [DeviceFeature.values] order.
  List<DeviceFeature> get all => <DeviceFeature>[
    for (final feature in DeviceFeature.values)
      if (_features.contains(feature)) feature,
  ];

  /// Every feature this version names that the device does not have,
  /// reserved ones included — what a report prints as "no".
  List<DeviceFeature> get missing => <DeviceFeature>[
    for (final feature in DeviceFeature.values)
      if (!_features.contains(feature)) feature,
  ];

  /// These features and [more].
  DeviceFeatures union(Iterable<DeviceFeature> more) =>
      DeviceFeatures(<DeviceFeature>{..._features, ...more});

  /// These features without [fewer] — what a test fake narrows a real
  /// device's answer with.
  DeviceFeatures without(Iterable<DeviceFeature> fewer) {
    final drop = fewer.toSet();
    return DeviceFeatures(_features.where((f) => !drop.contains(f)));
  }

  /// Throws [UnsupportedCapabilityException] unless the device has [feature].
  ///
  /// **For a backend, on the way into every call [feature] gates**, so that
  /// all of them refuse in the same words. [backend] names the backend as a
  /// person would ("WebGL2", "the software rasteriser"); [reason] says why
  /// this one does not have it, and is the part a reader acts on.
  void require(
    DeviceFeature feature, {
    required String backend,
    String? reason,
  }) {
    if (has(feature)) return;
    throw UnsupportedCapabilityException(
      feature,
      backend: backend,
      reason: reason,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceFeatures &&
      other._features.length == _features.length &&
      other._features.containsAll(_features);

  @override
  int get hashCode => Object.hashAllUnordered(_features);

  @override
  String toString() =>
      'DeviceFeatures(${all.map((DeviceFeature f) => f.name).join(', ')})';
}

/// How much of everything a device has: sizes, counts and alignments.
///
/// The defaults are WebGPU's guaranteed minimums, which is what a portable
/// caller may assume without asking; a backend constructs one with the
/// numbers it actually has. Compute limits are zero on a device without
/// [DeviceFeature.compute] — a backend says so rather than inheriting the
/// defaults.
@immutable
final class DeviceLimits {
  /// Creates limits with every one not named at WebGPU's guaranteed minimum,
  /// except [maxImmediateDataSize] and [maxMultiviewViews], which default to
  /// zero.
  const DeviceLimits({
    this.maxTextureDimension1D = 8192,
    this.maxTextureDimension2D = 8192,
    this.maxTextureDimension3D = 2048,
    this.maxTextureArrayLayers = 256,
    this.maxColorAttachments = 8,
    this.maxColorAttachmentBytesPerSample = 32,
    this.maxSampleCount = 4,
    this.maxSamplerAnisotropy = 16,
    this.maxBindGroups = 4,
    this.maxSampledTexturesPerShaderStage = 16,
    this.maxSamplersPerShaderStage = 16,
    this.maxStorageBuffersPerShaderStage = 8,
    this.maxStorageTexturesPerShaderStage = 4,
    this.maxUniformBuffersPerShaderStage = 12,
    this.maxUniformBufferBindingSize = 65536,
    this.maxStorageBufferBindingSize = 134217728,
    this.maxBufferSize = 268435456,
    this.minUniformBufferOffsetAlignment = 256,
    this.minStorageBufferOffsetAlignment = 256,
    this.maxVertexBuffers = 8,
    this.maxVertexAttributes = 16,
    this.maxVertexBufferArrayStride = 2048,
    this.maxInterStageShaderVariables = 16,
    this.maxComputeWorkgroupStorageSize = 16384,
    this.maxComputeInvocationsPerWorkgroup = 256,
    this.maxComputeWorkgroupSizeX = 256,
    this.maxComputeWorkgroupSizeY = 256,
    this.maxComputeWorkgroupSizeZ = 64,
    this.maxComputeWorkgroupsPerDimension = 65535,
    this.maxImmediateDataSize = 0,
    this.maxMultiviewViews = 0,
  });

  /// WebGPU's guaranteed minimums, which the constructor's defaults are.
  ///
  /// For a portable caller deciding what it may assume without asking a
  /// device, and for a third-party backend comparing what it reports against
  /// the baseline.
  static const DeviceLimits webgpuDefaults = DeviceLimits();

  /// The widest 1D texture, in texels; 8192 by default.
  final int maxTextureDimension1D;

  /// The widest or tallest 2D or cube texture, in texels; 8192 by default.
  final int maxTextureDimension2D;

  /// The largest side of a 3D texture, in texels; 2048 by default.
  final int maxTextureDimension3D;

  /// The most layers an array texture may have, a count; 256 by default.
  final int maxTextureArrayLayers;

  /// How many colour attachments one pass may open. What
  /// `GraphicsDevice.maxColorAttachments` forwards to.
  final int maxColorAttachments;

  /// The most bytes one sample may take across every colour attachment of a
  /// pass together; 32 by default. Four RGBA16F targets fit; five do not.
  final int maxColorAttachmentBytesPerSample;

  /// The largest sample count a multisampled target may have.
  final int maxSampleCount;

  /// The most taps a sampler may take; one for a device that filters
  /// isotropically only. What `GraphicsDevice.maxAnisotropy` forwards to.
  final int maxSamplerAnisotropy;

  /// The most bind groups a pipeline may use, a count; 4 by default.
  final int maxBindGroups;

  /// The most sampled textures one stage may bind, a count; 16 by default.
  final int maxSampledTexturesPerShaderStage;

  /// The most samplers one stage may bind, a count; 16 by default.
  final int maxSamplersPerShaderStage;

  /// The most storage buffers one stage may bind, a count; 8 by default.
  final int maxStorageBuffersPerShaderStage;

  /// The most storage textures one stage may bind, a count; 4 by default.
  final int maxStorageTexturesPerShaderStage;

  /// The most uniform blocks one stage may bind, a count; 12 by default.
  final int maxUniformBuffersPerShaderStage;

  /// The largest uniform block binding, in bytes; 65536 by default.
  final int maxUniformBufferBindingSize;

  /// The largest storage buffer binding, in bytes; 134217728 (128 MiB) by
  /// default.
  final int maxStorageBufferBindingSize;

  /// The largest buffer the device will make, in bytes; 268435456 (256 MiB) by
  /// default.
  final int maxBufferSize;

  /// What a uniform buffer binding's offset must be a multiple of, in bytes;
  /// 256 by default.
  final int minUniformBufferOffsetAlignment;

  /// What a storage buffer binding's offset must be a multiple of, in bytes;
  /// 256 by default.
  final int minStorageBufferOffsetAlignment;

  /// The most vertex buffer slots a pipeline may read, a count; 8 by default.
  final int maxVertexBuffers;

  /// The most vertex attributes a pipeline may declare across its buffers, a
  /// count; 16 by default.
  final int maxVertexAttributes;

  /// The largest stride of one vertex buffer, in bytes; 2048 by default.
  final int maxVertexBufferArrayStride;

  /// The most four-component values the vertex stage may pass to the fragment
  /// stage, a count; 16 by default.
  final int maxInterStageShaderVariables;

  /// The most workgroup-shared memory one compute workgroup may use, in bytes;
  /// 16384 by default, zero without compute.
  final int maxComputeWorkgroupStorageSize;

  /// The most invocations in one workgroup, the product of its three sizes, a
  /// count; 256 by default, zero without compute.
  final int maxComputeInvocationsPerWorkgroup;

  /// The largest workgroup size along x, in invocations; 256 by default, zero
  /// without compute.
  final int maxComputeWorkgroupSizeX;

  /// The largest workgroup size along y, in invocations; 256 by default, zero
  /// without compute.
  final int maxComputeWorkgroupSizeY;

  /// The largest workgroup size along z, in invocations; 64 by default, zero
  /// without compute.
  final int maxComputeWorkgroupSizeZ;

  /// The most workgroups one dispatch may name along each axis, a count; 65535
  /// by default, zero without compute.
  final int maxComputeWorkgroupsPerDimension;

  /// Bytes of immediate data (push constants) a draw may carry. Zero
  /// everywhere: [DeviceFeature.immediateData] is reserved.
  final int maxImmediateDataSize;

  /// How many views one pass may draw through `RenderPassDescriptor.viewMask`
  /// — the highest view index plus one. Zero on a device without
  /// [DeviceFeature.multiview] (WebGPU, Impeller, and wgpu over the released
  /// wgpu-native); WebGPU's minimums say nothing about it, so nothing is
  /// assumed.
  final int maxMultiviewViews;

  /// Every limit by its WebGPU name, in declaration order — what a capability
  /// report prints and what [==] compares.
  Map<String, int> toMap() => <String, int>{
    'maxTextureDimension1D': maxTextureDimension1D,
    'maxTextureDimension2D': maxTextureDimension2D,
    'maxTextureDimension3D': maxTextureDimension3D,
    'maxTextureArrayLayers': maxTextureArrayLayers,
    'maxColorAttachments': maxColorAttachments,
    'maxColorAttachmentBytesPerSample': maxColorAttachmentBytesPerSample,
    'maxSampleCount': maxSampleCount,
    'maxSamplerAnisotropy': maxSamplerAnisotropy,
    'maxBindGroups': maxBindGroups,
    'maxSampledTexturesPerShaderStage': maxSampledTexturesPerShaderStage,
    'maxSamplersPerShaderStage': maxSamplersPerShaderStage,
    'maxStorageBuffersPerShaderStage': maxStorageBuffersPerShaderStage,
    'maxStorageTexturesPerShaderStage': maxStorageTexturesPerShaderStage,
    'maxUniformBuffersPerShaderStage': maxUniformBuffersPerShaderStage,
    'maxUniformBufferBindingSize': maxUniformBufferBindingSize,
    'maxStorageBufferBindingSize': maxStorageBufferBindingSize,
    'maxBufferSize': maxBufferSize,
    'minUniformBufferOffsetAlignment': minUniformBufferOffsetAlignment,
    'minStorageBufferOffsetAlignment': minStorageBufferOffsetAlignment,
    'maxVertexBuffers': maxVertexBuffers,
    'maxVertexAttributes': maxVertexAttributes,
    'maxVertexBufferArrayStride': maxVertexBufferArrayStride,
    'maxInterStageShaderVariables': maxInterStageShaderVariables,
    'maxComputeWorkgroupStorageSize': maxComputeWorkgroupStorageSize,
    'maxComputeInvocationsPerWorkgroup': maxComputeInvocationsPerWorkgroup,
    'maxComputeWorkgroupSizeX': maxComputeWorkgroupSizeX,
    'maxComputeWorkgroupSizeY': maxComputeWorkgroupSizeY,
    'maxComputeWorkgroupSizeZ': maxComputeWorkgroupSizeZ,
    'maxComputeWorkgroupsPerDimension': maxComputeWorkgroupsPerDimension,
    'maxImmediateDataSize': maxImmediateDataSize,
    'maxMultiviewViews': maxMultiviewViews,
  };

  @override
  bool operator ==(Object other) {
    if (other is! DeviceLimits) return false;
    final mine = toMap();
    final theirs = other.toMap();
    return mine.keys.every((String k) => mine[k] == theirs[k]);
  }

  @override
  int get hashCode => Object.hashAll(toMap().values);

  @override
  String toString() => 'DeviceLimits(${toMap()})';
}

/// What one [TextureFormat] can be used for on one device.
///
/// WebGPU's per-format capability table, asked per device: a format can be
/// sampled without being filterable, rendered to without being blendable, and
/// so on, and each "no" is a different fallback for the caller.
@immutable
final class TextureFormatSupport {
  /// Creates a support entry; every use not named is false.
  const TextureFormatSupport({
    this.sampled = false,
    this.filterable = false,
    this.renderable = false,
    this.blendable = false,
    this.multisample = false,
    this.resolve = false,
    this.depthStencil = false,
    this.storage = false,
    this.storageReadWrite = false,
  });

  /// A format the device has nothing for.
  static const TextureFormatSupport none = TextureFormatSupport();

  /// A texture in it can be created and sampled. What
  /// `GraphicsDevice.supportsTextureFormat` forwards to.
  final bool sampled;

  /// A sampler may filter it linearly.
  final bool filterable;

  /// It can be a colour attachment.
  final bool renderable;

  /// A colour attachment in it can blend.
  final bool blendable;

  /// A multisampled texture can be made in it.
  final bool multisample;

  /// A multisampled attachment can resolve into it.
  final bool resolve;

  /// It can be a depth or stencil attachment.
  final bool depthStencil;

  /// A compute stage can bind it as a storage texture, write-only or
  /// read-only — [DeviceFeature.storageTextures].
  final bool storage;

  /// A compute stage can bind it read-write —
  /// [DeviceFeature.readWriteStorageTextures].
  final bool storageReadWrite;

  /// The uses as names, for a report.
  List<String> get uses => <String>[
    if (sampled) 'sampled',
    if (filterable) 'filterable',
    if (renderable) 'renderable',
    if (blendable) 'blendable',
    if (multisample) 'multisample',
    if (resolve) 'resolve',
    if (depthStencil) 'depth-stencil',
    if (storage) 'storage',
    if (storageReadWrite) 'storage-read-write',
  ];

  @override
  bool operator ==(Object other) =>
      other is TextureFormatSupport &&
      other.sampled == sampled &&
      other.filterable == filterable &&
      other.renderable == renderable &&
      other.blendable == blendable &&
      other.multisample == multisample &&
      other.resolve == resolve &&
      other.depthStencil == depthStencil &&
      other.storage == storage &&
      other.storageReadWrite == storageReadWrite;

  @override
  int get hashCode => Object.hash(
    sampled,
    filterable,
    renderable,
    blendable,
    multisample,
    resolve,
    depthStencil,
    storage,
    storageReadWrite,
  );

  @override
  String toString() => 'TextureFormatSupport(${uses.join(', ')})';
}
