/// What flutter_gpu can do, as one [DeviceFeatures] set, one [DeviceLimits]
/// and a [TextureFormatSupport] per format.
///
/// **Every answer here is either a flutter_gpu query or a statement about what
/// its Dart API exposes**, and each "no" names what flutter_gpu lacks at the
/// place it is decided. The one exception is [metalOnMac], which is a statement
/// about the platform and says so. The legacy `supportsX` getters read these
/// through `DeviceCapabilityForwarders`, and each of them answers exactly what
/// it answered before 1.0.
library;

import 'dart:io' show Platform;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_formats.dart';
import 'gpu_upstream.dart' show FlutterGpuComputeLimits;

/// The name this backend refuses in, as `UnsupportedCapabilityException.backend`.
const String impellerBackendName = 'Impeller';

/// Whether this context is Impeller's Metal backend on a Mac, where every GPU
/// family Metal runs on — Apple silicon and the Intel and AMD parts alike —
/// samples `r32Float` and `rgba32Float` with linear filtering, renders into
/// them and blends them. Metal's feature-set tables promise all three for the
/// `Mac2` family, and Impeller on macOS runs on nothing but Metal.
///
/// **Inferred, and that is stated rather than hidden**, the way the
/// attachment limit in [impellerLimits] is: flutter_gpu names no backend. The
/// platform is the main half. The other two are what Metal answers and the
/// paths a Mac could otherwise be on do not both answer: render-to-mip, which
/// flutter_gpu documents as false on its OpenGL ES path, and a float
/// depth-stencil, which is what the Metal context chooses.
///
/// iOS is left out on purpose. Its Apple families filter 32-bit floats only
/// from some chips on, and flutter_gpu does not say which family it is on;
/// Vulkan on Android or Linux varies by driver, so neither is claimed.
// TODO(impeller): a per-format capability query in flutter_gpu (filterable,
// renderable and blendable per PixelFormat) would replace this inference and
// give iOS and Vulkan their answers too.
bool get metalOnMac {
  final context = gpu.gpuContext;
  return Platform.isMacOS &&
      context.doesSupportFramebufferRenderMipmap &&
      context.defaultDepthStencilFormat == gpu.PixelFormat.d32FloatS8UInt;
}

/// The features flutter_gpu exposes on the running context.
///
/// [cubesWork] is the probe `GpuRenderBackend` makes, because flutter_gpu
/// reports no capability for cube textures. [compute] is the backend's
/// answer from `FlutterGpuReach` and its bundle (see `gpu_upstream.dart`).
DeviceFeatures impellerFeatures({
  required bool cubesWork,
  bool compute = false,
}) {
  final context = gpu.gpuContext;
  return DeviceFeatures(<DeviceFeature>[
    // flutter_gpu's own answer.
    if (context.doesSupportOffscreenMSAA) DeviceFeature.offscreenMultisample,
    // blendConstant: not a property of the hardware — Metal and Vulkan both
    // have the constant — but of what flutter_gpu exposes, which is no setter
    // for it. See `GpuCommandEncoder.setBlendColor`, and the refusal in
    // `setBlend` that this absence promises.
    // TODO(impeller): flutter_gpu's RenderPass has no blend-constant setter
    // (no `InternalFlutterGpu_RenderPass_SetBlendColor`) — unblocked by an
    // upstream RenderPass.setBlendConstant.
    if (context.doesSupportManuallyMippedTextures) DeviceFeature.manualMipmaps,
    if (cubesWork) DeviceFeature.cubeTextures,
    // flutter_gpu's own answer: true on Metal and Vulkan, false on its OpenGL
    // ES path, where a `ColorAttachment.mipLevel` other than zero is refused.
    // A cube *face* is attachable everywhere — the same capability's note
    // says so — which is why this gates the probe's chain and not the probe.
    if (context.doesSupportFramebufferRenderMipmap)
      DeviceFeature.renderToMipLevel,
    // flutter_gpu's `setPolygonMode` reaches Metal's and Vulkan's fill mode;
    // OpenGL ES has no `glPolygonMode`, and Impeller's GLES path draws a
    // line request filled. flutter_gpu names no backend, so the GLES path is
    // told the one way it tells itself: it is where render-to-mip is false.
    // Inferred, as [metalOnMac] is, and said so.
    // TODO(impeller): a backend or polygon-mode query in flutter_gpu would
    // replace the inference.
    if (context.doesSupportFramebufferRenderMipmap) DeviceFeature.wireframe,
    // alphaToCoverage — `P7`: flutter_gpu exposes no alpha-to-coverage and
    // no sample mask.
    // TODO(impeller): no alpha-to-coverage in flutter_gpu's pipeline state —
    // unblocked by an upstream RenderPass/pipeline alpha-to-coverage flag.
    //
    // flutter_gpu's depth-stencil format is documented never to be
    // depth-only, so a device that names one has a stencil beside its depth;
    // one that answers `unknown` has neither, and the x-ray stage stays off.
    if (context.defaultDepthStencilFormat != gpu.PixelFormat.unknown)
      DeviceFeature.stencil,
    // gpuTimestamps, timestampQuery, occlusionQuery, pipelineStatisticsQuery:
    // TODO(impeller): flutter_gpu has no query objects of any kind — no timer,
    // occlusion or statistics query — unblocked by an upstream query-set API.
    //
    // Compute, since 1.0.0-rc.4: flutter_gpu's ComputePass
    // (flutter/flutter#193805), on a Flutter that has it, a Metal or Vulkan
    // context, and a bundle built with the `impellerCompute` user define.
    if (compute) DeviceFeature.compute,
    // What needs more than that pass offers (storage textures, indirect
    // dispatch, render-stage storage):
    // TODO(impeller): flutter_gpu's ComputePass binds sampled textures and
    // storage buffers only, and has no indirect dispatch — unblocked by an
    // upstream storage-texture binding and dispatchIndirect.
    //
    // float32Filterable / float32Renderable / float32Blendable: flutter_gpu
    // answers `supportsTextureFormat` true for every uncompressed format
    // without asking the device, so it has no per-format answer to give.
    // Claimed on Metal on a Mac, where the hardware promises all three —
    // see [metalOnMac] — and nowhere else. A sun map in 32-bit floats is
    // what turns on, and it is the map the browser's WebGPU draws on the
    // same Mac; with only half floats here the two stored their depth at
    // different precisions and disagreed on every shadow's edge.
    // TODO(impeller): the rest is unblocked by a per-format capability
    // query in flutter_gpu (filterable / renderable / blendable per
    // PixelFormat).
    if (metalOnMac) ...<DeviceFeature>[
      DeviceFeature.float32Filterable,
      DeviceFeature.float32Renderable,
      DeviceFeature.float32Blendable,
    ],
    //
    // `R8`: flutter_gpu takes a `colorAttachmentIndex` on both blend setters,
    // and `GpuCommandEncoder.setBlend` has always passed the index through.
    DeviceFeature.independentBlend,
    // The 1.0 surface flutter_gpu genuinely offers.
    //
    // `createTexture` and `writeTexture`: `CommandBuffer
    // .copyBufferToTexture` takes any region of any level of any slice.
    DeviceFeature.textureWrites,
    // A 1D texture is a 2D one a texel high, made by the same call.
    DeviceFeature.texture1D,
    // `createBuffer` and `writeBuffer`: a host-visible `DeviceBuffer`,
    // overwritten and flushed in place.
    DeviceFeature.buffers,
    // `RenderPass.draw` is a draw with no index buffer.
    DeviceFeature.nonIndexedDraw,
    // `multiDraw` is a loop of `drawIndexed`, which the contract allows.
    DeviceFeature.multiDraw,
    // `RenderPass.bindUniform` takes a buffer view of laid-out bytes.
    DeviceFeature.uniformBytes,
    // Since 1.0.0-rc.3: the same `bindUniform` takes a view of any
    // `DeviceBuffer`, not only the per-frame HostBuffer's, so a buffer made
    // with `BufferUsage.uniform` binds as the block in place — see
    // `GpuCommandEncoder.bindUniformBuffer`.
    DeviceFeature.uniformBuffers,
    // Since 1.0.0-rc.1, named for what every flutter_gpu path already
    // drew: strips, points, and `uint32` indices. Strips only where a strip
    // restarts at an all-ones index, which the contract promises: Metal and
    // Vulkan do; Impeller's OpenGL ES backend never enables
    // `GL_PRIMITIVE_RESTART_FIXED_INDEX`, which OpenGL ES 3 leaves off, so
    // two strips broken by 0xFFFF drew as one joined by two stray triangles
    // on the Android emulator. The GLES path is told as `impellerLimits`
    // tells it.
    if (context.doesSupportFramebufferRenderMipmap)
      DeviceFeature.primitiveStrips,
    DeviceFeature.pointPrimitives,
    DeviceFeature.indexUint32,
    // `setStencilConfig` takes a `targetFace`, and each face's config
    // carries its own read and write masks.
    DeviceFeature.separateStencilMasks,
    // Per family, flutter_gpu's own answer.
    if (context.supportsTextureCompression(gpu.TextureCompressionFamily.bc))
      DeviceFeature.textureCompressionBC,
    if (context.supportsTextureCompression(gpu.TextureCompressionFamily.etc2))
      DeviceFeature.textureCompressionETC2,
    if (context.supportsTextureCompression(gpu.TextureCompressionFamily.astc))
      DeviceFeature.textureCompressionASTC,
    if (context.supportsTextureCompression(
      gpu.TextureCompressionFamily.astcHdr,
    ))
      DeviceFeature.textureCompressionASTCHdr,
    // `A2.8`: clip depth is `[0, 1]` on every flutter_gpu path — impellerc
    // turns it round for OpenGL ES itself — so what decides whether a
    // reversed projection gains anything is the depth format the context
    // chose. A float on Metal; on Vulkan whatever the driver offers, and on
    // the OpenGL ES path 24 fixed bits, where it would gain nothing.
    if (context.defaultDepthStencilFormat == gpu.PixelFormat.d32FloatS8UInt)
      DeviceFeature.reversedDepth,
    // Since 1.0.0-rc.3: Metal and Vulkan write `gl_FragDepth`. On the OpenGL
    // ES path `shadow_copy.frag` leaves it out, as it had to while the
    // bundle was GLSL ES 1.00; ES 3.00 has it and it is untried there. The
    // renderer then draws every caster into a redrawn shadow tile rather
    // than copy the static ones in without their depth. The GLES path is
    // told as `primitiveStrips` tells it.
    if (context.doesSupportFramebufferRenderMipmap) DeviceFeature.fragmentDepth,
    // Not `viewportBeyondTarget`: flutter_gpu hands a viewport to Metal,
    // Vulkan and OpenGL ES as it is, and Metal's validation holds a viewport
    // inside the render target. A window of a larger frame is drawn here
    // through a crop of its projection.
    //
    // Everything else is absent, and each call it gates refuses with a
    // TODO(impeller) at the refusal: array, 3D and cube-array textures and
    // rendering into a layer (flutter_gpu's TextureType on the supported
    // Flutter stable is 2D, 2D multisample, cube and external only; 2D
    // arrays merged as flutter/flutter#190036 and are found at run time by
    // `GpuRenderBackend.upstreamFeatures`); buffer-to-buffer copies, texture
    // copies past level 0 slice 0 and texture-to-buffer copies whose buffer
    // nothing can read; storage textures and buffers; indirect and
    // multi-indirect draws; depth bias, colour write masks and depth clamp
    // (no RenderPass setter for any of them); min/max and dual-source blend;
    // comparison, LOD-clamped and border samplers (flutter_gpu's
    // SamplerDescriptor has none of the three); mapped buffers and synchronous
    // readback (a DeviceBuffer has no read path); render bundles; a base
    // vertex or first instance; rg11b10 rendering; and the shader-language
    // features, which impellerc reports nothing about.
  ]);
}

/// The limits flutter_gpu reports or implies on the running context.
///
/// Where flutter_gpu publishes nothing, the WebGPU default stands on Metal
/// and Vulkan — the floor a portable caller may already assume — and a
/// lower one on the OpenGL ES path, whose drivers need not reach WebGPU's;
/// what this backend cannot do at all is zero (or one, for "one layer").
/// [maxSamplerAnisotropy] and [minimumUniformByteAlignment] are
/// flutter_gpu's own answers, read from the context when not handed in.
///
/// [compute] is flutter_gpu's own answer about compute
/// (`flutterGpuComputeLimits`) where the device computes, and null, every
/// compute limit nought, where it does not.
DeviceLimits impellerLimits({
  required bool renderToMip,
  required bool msaa,
  int? maxSamplerAnisotropy,
  int? minimumUniformByteAlignment,
  FlutterGpuComputeLimits? compute,
}) => DeviceLimits(
  // flutter_gpu publishes no texture size and no uniform block size.
  // On the OpenGL ES path (inferred from `renderToMip`, as
  // `maxColorAttachments` below explains) the uniform block is OpenGL
  // ES 3.0's guaranteed `GL_MAX_UNIFORM_BLOCK_SIZE`, 16384 bytes, not
  // WebGPU's 64 KiB. The texture side is 4096, Vulkan's guaranteed
  // `maxImageDimension2D` and what every GLES 3 driver Impeller runs on
  // reports, rather than ES 3.0's literal 2048: `createTexture` refuses
  // past this limit, and 2048 would refuse a phone's own framebuffer.
  maxTextureDimension2D: renderToMip ? 8192 : 4096,
  maxUniformBufferBindingSize: renderToMip ? 65536 : 16384,
  // No 3D and no array textures — see `impellerFeatures`.
  maxTextureDimension3D: 0,
  maxTextureArrayLayers: 1,
  // Four where this backend is not on its OpenGL ES path, one where it is
  // — `gfx-50n`, `L5`.
  //
  // **Inferred, and that is stated rather than hidden.** flutter_gpu
  // publishes no MRT capability and no backend name, so there is nothing
  // here to ask directly. `doesSupportFramebufferRenderMipmap` is the
  // closest published fact: flutter_gpu's own documentation says it is
  // true on Metal and Vulkan and false on the OpenGL ES path, which is
  // the same split the attachment limit falls on.
  //
  // **A probe is not available**, and this is the unusual part. Every
  // other uncertain capability in this backend is settled by trying it
  // and catching — see `_probeCubes`. Trying a second attachment on GLES
  // reaches an `FML_CHECK`, so the probe that would answer the question
  // is the same call that ends the process. An inference from a
  // neighbouring capability is what is left.
  //
  // Four where it is not, which is the floor both allow — Metal eight,
  // Vulkan's `maxColorAttachments` at least four on every conformant
  // device. Until `L5` this said two, because two was all the engine had
  // ever opened; the albedo buffer is a third, and the number published
  // is now what the two APIs guarantee rather than what the engine
  // happened to use.
  maxColorAttachments: renderToMip ? 4 : 1,
  // Four is the count this engine's goldens were recorded with, and the
  // one flutter_gpu's offscreen MSAA is built around.
  maxSampleCount: msaa ? 4 : 1,
  // flutter_gpu's own answer: sixteen on every Metal and Vulkan device
  // this has run on, and one where the driver has no anisotropic sampler.
  // A sampler asking for more than this is clamped inside `bindTexture`,
  // which is flutter_gpu's documented behaviour and not a courtesy of
  // this layer.
  maxSamplerAnisotropy:
      maxSamplerAnisotropy ?? gpu.gpuContext.maxSamplerAnisotropy,
  // Storage buffers in a compute stage where the device computes: WebGPU's
  // defaults, flutter_gpu publishing no count and no size. No storage
  // textures — see `impellerFeatures`.
  maxStorageBuffersPerShaderStage: compute == null ? 0 : 8,
  maxStorageTexturesPerShaderStage: 0,
  maxStorageBufferBindingSize: compute == null ? 0 : 134217728,
  // flutter_gpu's own answer, which the transient allocators also round
  // every write to.
  minUniformBufferOffsetAlignment:
      minimumUniformByteAlignment ?? gpu.gpuContext.minimumUniformByteAlignment,
  minStorageBufferOffsetAlignment: compute?.storageAlignment ?? 256,
  // `RenderPass._kMaxVertexBufferSlots`, which flutter_gpu keeps equal to
  // `impeller::kMaxVertexBuffers`.
  maxVertexBuffers: 16,
  // flutter_gpu's own answers where the device computes; nought elsewhere.
  maxComputeWorkgroupStorageSize: compute?.sharedBytes ?? 0,
  maxComputeInvocationsPerWorkgroup: compute?.invocations ?? 0,
  maxComputeWorkgroupSizeX: compute?.sizeX ?? 0,
  maxComputeWorkgroupSizeY: compute?.sizeY ?? 0,
  maxComputeWorkgroupSizeZ: compute?.sizeZ ?? 0,
  maxComputeWorkgroupsPerDimension: compute?.groups ?? 0,
);

/// [claimed] held to what the device allocates, by [allocates] — a texture
/// of the format, four by four, as a render target or not and with the
/// samples named — which answers whether flutter_gpu made it.
///
/// **flutter_gpu's yes is a constant for an uncompressed format**, and a
/// Vulkan driver need not have every format it names: Vulkan requires one of
/// `D24_UNORM_S8_UINT` and `D32_SFLOAT_S8_UINT`, not both, and SwiftShader
/// (the Android emulator's Vulkan) has the second alone. `d24UnormS8Uint`
/// answered depthStencil there and `createTexture` threw "Texture creation
/// failed". So each claim is tried once: an attachment the device will not
/// make leaves the format sampled at most, a multisampled one it will not
/// make takes the multisample and the resolve away, and a format it makes
/// in no form answers none. Vulkan refuses at allocation; the OpenGL ES path
/// allocates at the first write and Metal's validation aborts rather than
/// refusing, so those two are answered by [glesHasNoFormatFor] and
/// [metalHasNoFormatFor] instead (see [probesByAllocation]).
TextureFormatSupport probeFormatSupport(
  TextureFormatSupport claimed,
  bool Function({required bool renderTarget, required int samples}) allocates,
) {
  if (claimed == TextureFormatSupport.none) return claimed;
  final attachable = claimed.renderable || claimed.depthStencil;
  if (attachable && allocates(renderTarget: true, samples: 1)) {
    final multisample =
        claimed.multisample && allocates(renderTarget: true, samples: 4);
    return TextureFormatSupport(
      sampled: claimed.sampled,
      filterable: claimed.filterable,
      renderable: claimed.renderable,
      blendable: claimed.blendable,
      multisample: multisample,
      resolve: claimed.resolve && multisample,
      depthStencil: claimed.depthStencil,
      storage: claimed.storage,
      storageReadWrite: claimed.storageReadWrite,
    );
  }
  if (!claimed.sampled || !allocates(renderTarget: false, samples: 1)) {
    return TextureFormatSupport.none;
  }
  return TextureFormatSupport(
    sampled: true,
    filterable: claimed.filterable,
    storage: claimed.storage,
    storageReadWrite: claimed.storageReadWrite,
  );
}

/// The formats flutter_gpu names that Impeller's OpenGL ES backend cannot
/// hold as themselves (its `ToPixelFormatGLES`, Flutter 3.47).
///
/// - `r8g8UNormInt`, `d32FloatS8UInt` and `unknown` have no GL format there.
///   The texture is made, because a GLES texture is allocated at its first
///   write; the write is then a blit the backend cannot encode, and Impeller
///   ends the process (`blit_pass_gles.cc`, "Must be able to encode GL
///   commands without error"). A video frame's chroma plane went down that
///   way on the Android emulator, on a device that had answered that it
///   samples the format.
/// - The two eight-bit sRGB formats are allocated as plain `GL_RGBA`, so a
///   texel is sampled as it is stored and nothing is encoded on the way in:
///   a format that says sRGB and behaves as linear.
const Set<TextureFormat> glesHasNoFormatFor = <TextureFormat>{
  TextureFormat.unknown,
  TextureFormat.r8g8UNormInt,
  TextureFormat.r8g8b8a8UNormIntSRGB,
  TextureFormat.b8g8r8a8UNormIntSRGB,
  TextureFormat.d32FloatS8UInt,
};

/// Whether Impeller draws through Metal here: on macOS and iOS it has no
/// other backend.
bool get impellerOnMetal => Platform.isMacOS || Platform.isIOS;

/// The formats flutter_gpu names that Impeller's Metal backend cannot be
/// trusted to allocate.
///
/// `d24UnormS8Uint` is `MTLPixelFormatDepth24Unorm_Stencil8`, which iOS
/// never has and a Mac has only on some Intel-era GPUs; Apple silicon does
/// not. Where it is missing, Metal's validation layer, which a debug build
/// runs, ends the process at the allocation ("MTLTextureDescriptor has
/// invalid pixelFormat (255)") rather than failing it, so the format cannot
/// be probed. flutter_gpu does not say which GPU it is on, so the format
/// answers none on every Metal device; a Mac that has it keeps the float
/// depth-stencil Impeller chooses there anyway.
const Set<TextureFormat> metalHasNoFormatFor = <TextureFormat>{
  TextureFormat.d24UnormS8Uint,
};

/// Whether a format's answer is held to an allocation by
/// [probeFormatSupport].
///
/// Only on Vulkan: a compressed format keeps flutter_gpu's per-family
/// answer, the OpenGL ES path (no [DeviceFeature.renderToMipLevel])
/// allocates at the first write and is answered by [glesHasNoFormatFor],
/// and Metal's validation layer aborts on a format it lacks instead of
/// refusing it, so Metal is answered by [metalHasNoFormatFor].
///
/// **A compressed format is never probed, on purpose.** On Flutter 3.47
/// Impeller's Vulkan context never enables the drivers' compression
/// features, so flutter_gpu answers no for ETC2, ASTC and BC on Vulkan
/// (flutter/flutter#189303, fixed in 3.50), and an allocation might still
/// succeed for a format the sampler then cannot read. Keeping the family's
/// no is what sends a universal-block KTX2 to RGBA8 there
/// (`chooseUniversalTarget`): more memory, and a texture that samples. On
/// 3.50 the same answer turns to yes and the blocks are kept.
bool probesByAllocation({
  required bool compressed,
  required bool renderToMip,
  required bool metal,
}) => !compressed && renderToMip && !metal;

/// What [format] can be used for, from flutter_gpu's own answers.
///
/// `sampled` is `gpuContext.supportsTextureFormat` — flutter_gpu's own
/// answer, which is per compression family underneath: BC on a desktop GPU,
/// ETC2 and ASTC on a mobile one, all three on Apple silicon, and its
/// `formats.dart` says to ask before allocating. An uncompressed format is a
/// yes today because the capability surface does not vary by format there;
/// that is flutter_gpu's statement, and this repeats it rather than restating
/// it as a table of its own. The other uses follow from the format and from
/// [features]: a 32-bit float format is filterable, renderable and blendable
/// exactly where [features] lists the three float32 features, for the reason
/// `impellerFeatures` gives.
///
/// **On the OpenGL ES path flutter_gpu's yes is not Impeller's.** Its answer
/// for an uncompressed format is a constant, and Impeller's GLES backend has
/// no GL format at all for some of them: see [glesHasNoFormatFor]. Those
/// answer [TextureFormatSupport.none] there, which is what
/// `GpuRenderBackend.createTexture` then refuses by.
TextureFormatSupport impellerFormatSupport(
  TextureFormat format,
  DeviceFeatures features,
) {
  // No format is never a texture's, on any path: `TextureFormat.unknown`
  // is what a backend answers for one it cannot describe.
  if (format == TextureFormat.unknown) return TextureFormatSupport.none;
  // TODO(impeller): the nineteen `extendedTextureFormats` have no
  // flutter_gpu PixelFormat — unblocked when flutter_gpu gains them.
  if (!format.isMirrored) return TextureFormatSupport.none;
  // The OpenGL ES path, inferred as `impellerLimits` infers it.
  if (!features.has(DeviceFeature.renderToMipLevel) &&
      glesHasNoFormatFor.contains(format)) {
    return TextureFormatSupport.none;
  }
  if (impellerOnMetal && metalHasNoFormatFor.contains(format)) {
    return TextureFormatSupport.none;
  }
  final pixel = format.toGpu();
  final sampled = gpu.gpuContext.supportsTextureFormat(pixel);
  if (!sampled) return TextureFormatSupport.none;
  final float32 =
      format == TextureFormat.r32Float ||
      format == TextureFormat.r32g32b32a32Float;
  final color = !format.isDepthOrStencil && !format.isCompressed;
  final renderable =
      color &&
      (!float32 || features.has(DeviceFeature.float32Renderable)) &&
      gpu.gpuContext.supportsTextureFormat(pixel, renderTarget: true);
  final depthStencil =
      format.isDepthOrStencil &&
      gpu.gpuContext.supportsTextureFormat(pixel, renderTarget: true);
  final msaa = features.has(DeviceFeature.offscreenMultisample);
  return TextureFormatSupport(
    sampled: true,
    filterable:
        !format.isDepthOrStencil &&
        !format.isInteger &&
        (!float32 || features.has(DeviceFeature.float32Filterable)),
    renderable: renderable,
    blendable:
        renderable &&
        !format.isInteger &&
        (!float32 || features.has(DeviceFeature.float32Blendable)),
    multisample: msaa && (renderable || depthStencil),
    resolve: msaa && renderable,
    depthStencil: depthStencil,
  );
}
