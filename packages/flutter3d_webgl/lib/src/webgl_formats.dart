/// Translation between the engine's vocabulary and WebGL2's constants.
///
/// The counterpart to `flutter3d_impeller`'s `gpu_formats.dart`, and written to the
/// same rule: one `switch` per enum, no `default`, so a value added to the HAL
/// is a compile error here rather than a wrong picture on one backend only.
///
/// Where a value has no WebGL2 equivalent it throws rather than degrading. A
/// silent fallback is the defect this project has been bitten by repeatedly: it
/// compiles, it runs, and it renders wrong only for the scenes that use it.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgl_types.dart' show webglBackendName, webglRefusal;

/// The comparison function, as `gl.depthFunc` wants it.
int compareFunctionToGl(CompareFunction f) => switch (f) {
  CompareFunction.never => web.WebGLRenderingContext.NEVER,
  CompareFunction.always => web.WebGLRenderingContext.ALWAYS,
  CompareFunction.less => web.WebGLRenderingContext.LESS,
  CompareFunction.equal => web.WebGLRenderingContext.EQUAL,
  CompareFunction.lessEqual => web.WebGLRenderingContext.LEQUAL,
  CompareFunction.greater => web.WebGLRenderingContext.GREATER,
  CompareFunction.notEqual => web.WebGLRenderingContext.NOTEQUAL,
  CompareFunction.greaterEqual => web.WebGLRenderingContext.GEQUAL,
};

/// What a stencil operation is called in GL.
int stencilOperationToGl(StencilOperation op) => switch (op) {
  StencilOperation.keep => web.WebGLRenderingContext.KEEP,
  StencilOperation.zero => web.WebGLRenderingContext.ZERO,
  StencilOperation.setToReferenceValue => web.WebGLRenderingContext.REPLACE,
  StencilOperation.incrementClamp => web.WebGLRenderingContext.INCR,
  StencilOperation.decrementClamp => web.WebGLRenderingContext.DECR,
  StencilOperation.invert => web.WebGLRenderingContext.INVERT,
  StencilOperation.incrementWrap => web.WebGLRenderingContext.INCR_WRAP,
  StencilOperation.decrementWrap => web.WebGLRenderingContext.DECR_WRAP,
  _ => throw webglRefusal(
    'stencilOperationToGl',
    'WebGL2 has no stencil operation for $op',
  ),
};

/// Which faces the rasteriser discards.
///
/// Null means culling is switched off entirely — `gl.disable(CULL_FACE)` —
/// because WebGL has no "cull nothing" face constant.
int? cullModeToGl(CullMode mode) => switch (mode) {
  CullMode.none => null,
  CullMode.frontFace => web.WebGLRenderingContext.FRONT,
  CullMode.backFace => web.WebGLRenderingContext.BACK,
  _ => throw webglRefusal('cullModeToGl', 'WebGL2 has no cull face for $mode'),
};

/// The `frontFace` constant for [order]: `CW` or `CCW`.
int windingOrderToGl(WindingOrder order) => switch (order) {
  WindingOrder.clockwise => web.WebGLRenderingContext.CW,
  WindingOrder.counterClockwise => web.WebGLRenderingContext.CCW,
};

/// The draw mode for [type]. Throws a `DeviceResourceException` for a type
/// WebGL2 has no primitive for.
int primitiveTypeToGl(PrimitiveType type) => switch (type) {
  PrimitiveType.triangle => web.WebGLRenderingContext.TRIANGLES,
  PrimitiveType.triangleStrip => web.WebGLRenderingContext.TRIANGLE_STRIP,
  PrimitiveType.line => web.WebGLRenderingContext.LINES,
  PrimitiveType.lineStrip => web.WebGLRenderingContext.LINE_STRIP,
  PrimitiveType.point => web.WebGLRenderingContext.POINTS,
  _ => throw webglRefusal(
    'primitiveTypeToGl',
    'WebGL2 has no primitive for $type',
  ),
};

/// The blend function constant for [factor], the dual-source ones as
/// `WEBGL_blend_func_extended`'s values. Throws a `DeviceResourceException` for
/// a factor WebGL2 has no constant for.
int blendFactorToGl(BlendFactor factor) => switch (factor) {
  BlendFactor.zero => web.WebGLRenderingContext.ZERO,
  BlendFactor.one => web.WebGLRenderingContext.ONE,
  BlendFactor.sourceColor => web.WebGLRenderingContext.SRC_COLOR,
  BlendFactor.oneMinusSourceColor =>
    web.WebGLRenderingContext.ONE_MINUS_SRC_COLOR,
  BlendFactor.sourceAlpha => web.WebGLRenderingContext.SRC_ALPHA,
  BlendFactor.oneMinusSourceAlpha =>
    web.WebGLRenderingContext.ONE_MINUS_SRC_ALPHA,
  BlendFactor.destinationColor => web.WebGLRenderingContext.DST_COLOR,
  BlendFactor.oneMinusDestinationColor =>
    web.WebGLRenderingContext.ONE_MINUS_DST_COLOR,
  BlendFactor.destinationAlpha => web.WebGLRenderingContext.DST_ALPHA,
  BlendFactor.oneMinusDestinationAlpha =>
    web.WebGLRenderingContext.ONE_MINUS_DST_ALPHA,
  BlendFactor.sourceAlphaSaturated =>
    web.WebGLRenderingContext.SRC_ALPHA_SATURATE,
  BlendFactor.blendColor => web.WebGLRenderingContext.CONSTANT_COLOR,
  BlendFactor.oneMinusBlendColor =>
    web.WebGLRenderingContext.ONE_MINUS_CONSTANT_COLOR,
  BlendFactor.blendAlpha => web.WebGLRenderingContext.CONSTANT_ALPHA,
  BlendFactor.oneMinusBlendAlpha =>
    web.WebGLRenderingContext.ONE_MINUS_CONSTANT_ALPHA,
  // `WEBGL_blend_func_extended`, which `package:web` has no binding for: the
  // values are the extension's own `GLenum`s, the same numbers GL ES's
  // `EXT_blend_func_extended` gives them. Reaching here without the
  // extension is refused earlier, in `WebGlEncoder.setBlend`.
  BlendFactor.source1Color => 0x88F9, // SRC1_COLOR_WEBGL
  BlendFactor.oneMinusSource1Color => 0x88FA, // ONE_MINUS_SRC1_COLOR_WEBGL
  BlendFactor.source1Alpha => 0x8589, // SRC1_ALPHA_WEBGL
  BlendFactor.oneMinusSource1Alpha => 0x88FB, // ONE_MINUS_SRC1_ALPHA_WEBGL,
  _ => throw webglRefusal(
    'blendFactorToGl',
    'WebGL2 has no blend factor for $factor',
  ),
};

/// Min and max are WebGL2 core (`EXT_blend_minmax` in WebGL1), so every
/// value has an answer here.
int blendOperationToGl(BlendOperation op) => switch (op) {
  BlendOperation.add => web.WebGLRenderingContext.FUNC_ADD,
  BlendOperation.subtract => web.WebGLRenderingContext.FUNC_SUBTRACT,
  BlendOperation.reverseSubtract =>
    web.WebGLRenderingContext.FUNC_REVERSE_SUBTRACT,
  BlendOperation.min => web.WebGL2RenderingContext.MIN,
  BlendOperation.max => web.WebGL2RenderingContext.MAX,
  _ => throw webglRefusal(
    'blendOperationToGl',
    'WebGL2 has no blend equation for $op',
  ),
};

/// `UNSIGNED_SHORT` or `UNSIGNED_INT` for [type]. Throws a
/// `DeviceResourceException` for any other index type.
int indexTypeToGl(IndexType type) => switch (type) {
  IndexType.int16 => web.WebGLRenderingContext.UNSIGNED_SHORT,
  IndexType.int32 => web.WebGLRenderingContext.UNSIGNED_INT,
  _ => throw webglRefusal(
    'indexTypeToGl',
    'WebGL2 has no index type for $type',
  ),
};

/// Bytes per index, for turning a count into a buffer length.
int indexSizeInBytes(IndexType type) => switch (type) {
  IndexType.int16 => 2,
  IndexType.int32 => 4,
  _ => throw webglRefusal('indexSizeInBytes', 'no index size for $type'),
};

/// How host bytes in one texture format are handed to `texSubImage2D`.
final class WebGlTransfer {
  /// The transfer [format] and [type], with [texelBytes] bytes per texel.
  const WebGlTransfer({
    required this.format,
    required this.type,
    required this.texelBytes,
  });

  /// The GL transfer format, such as `RGBA` or `RED_INTEGER`.
  final int format;

  /// The GL transfer type, such as `UNSIGNED_BYTE` or `HALF_FLOAT`.
  final int type;

  /// How many bytes one texel takes in the host's data.
  final int texelBytes;
}

/// How the host's bytes for [format] are handed to `texSubImage2D`: the
/// transfer format and type, and how many bytes one texel takes — or null for
/// a format this backend cannot fill from the host.
///
/// **The transfer pair is not the internal format, and each sized format
/// accepts exactly one.** `R32F` storage is filled by `RED`/`FLOAT`, `R8` by
/// `RED`/`UNSIGNED_BYTE`, `RG8` by `RG`/`UNSIGNED_BYTE`; anything else is an
/// `INVALID_OPERATION` that leaves the texture as it was allocated — sampling
/// as zeros, which reads as a feature that does nothing rather than as an
/// error. This used to answer four bytes and `RGBA`/`UNSIGNED_BYTE` for every
/// format it did not list, so a KTX2 `r32Sfloat` image — which
/// `supportsTextureFormat` said yes to — passed the size check and uploaded
/// nothing, and an `r8` one was refused for being a quarter of the size four
/// bytes a texel expected.
///
/// The depth formats answer the pairs WebGL2 accepts for them —
/// `DEPTH_COMPONENT` with `UNSIGNED_SHORT` or `FLOAT`, and `DEPTH_STENCIL`
/// with `UNSIGNED_INT_24_8` — so `GraphicsDevice.writeTexture` can fill one.
/// Null for `d32FloatS8UInt`, whose only transfer type
/// (`FLOAT_32_UNSIGNED_INT_24_8_REV`) WebGL2 accepts with no data at all,
/// and for everything [textureFormatToGl] refuses.
WebGlTransfer? webglTransferOf(TextureFormat format) => switch (format) {
  TextureFormat.r8g8b8a8SNormInt => WebGlTransfer(
    format: web.WebGLRenderingContext.RGBA,
    type: web.WebGLRenderingContext.BYTE,
    texelBytes: 4,
  ),
  TextureFormat.r8g8b8a8UInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.UNSIGNED_BYTE,
    texelBytes: 4,
  ),
  TextureFormat.r8g8b8a8SInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.BYTE,
    texelBytes: 4,
  ),
  TextureFormat.r16Float => WebGlTransfer(
    format: web.WebGL2RenderingContext.RED,
    type: web.WebGL2RenderingContext.HALF_FLOAT,
    texelBytes: 2,
  ),
  TextureFormat.r16g16Float => WebGlTransfer(
    format: web.WebGL2RenderingContext.RG,
    type: web.WebGL2RenderingContext.HALF_FLOAT,
    texelBytes: 4,
  ),
  TextureFormat.r16g16b16a16UInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.UNSIGNED_SHORT,
    texelBytes: 8,
  ),
  TextureFormat.r16g16b16a16SInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.SHORT,
    texelBytes: 8,
  ),
  TextureFormat.r32UInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RED_INTEGER,
    type: web.WebGLRenderingContext.UNSIGNED_INT,
    texelBytes: 4,
  ),
  TextureFormat.r32SInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RED_INTEGER,
    type: web.WebGLRenderingContext.INT,
    texelBytes: 4,
  ),
  TextureFormat.r32g32Float => WebGlTransfer(
    format: web.WebGL2RenderingContext.RG,
    type: web.WebGLRenderingContext.FLOAT,
    texelBytes: 8,
  ),
  TextureFormat.r32g32UInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RG_INTEGER,
    type: web.WebGLRenderingContext.UNSIGNED_INT,
    texelBytes: 8,
  ),
  TextureFormat.r32g32SInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RG_INTEGER,
    type: web.WebGLRenderingContext.INT,
    texelBytes: 8,
  ),
  TextureFormat.r32g32b32a32UInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.UNSIGNED_INT,
    texelBytes: 16,
  ),
  TextureFormat.r32g32b32a32SInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RGBA_INTEGER,
    type: web.WebGLRenderingContext.INT,
    texelBytes: 16,
  ),
  TextureFormat.r10g10b10a2UNormInt => WebGlTransfer(
    format: web.WebGLRenderingContext.RGBA,
    type: web.WebGL2RenderingContext.UNSIGNED_INT_2_10_10_10_REV,
    texelBytes: 4,
  ),
  TextureFormat.r11g11b10UFloat => WebGlTransfer(
    format: web.WebGLRenderingContext.RGB,
    type: web.WebGL2RenderingContext.UNSIGNED_INT_10F_11F_11F_REV,
    texelBytes: 4,
  ),
  TextureFormat.r9g9b9e5UFloat => WebGlTransfer(
    format: web.WebGLRenderingContext.RGB,
    type: web.WebGL2RenderingContext.UNSIGNED_INT_5_9_9_9_REV,
    texelBytes: 4,
  ),
  TextureFormat.d16UNormInt => WebGlTransfer(
    format: web.WebGLRenderingContext.DEPTH_COMPONENT,
    type: web.WebGLRenderingContext.UNSIGNED_SHORT,
    texelBytes: 2,
  ),
  TextureFormat.d32Float => WebGlTransfer(
    format: web.WebGLRenderingContext.DEPTH_COMPONENT,
    type: web.WebGLRenderingContext.FLOAT,
    texelBytes: 4,
  ),
  TextureFormat.d24UnormS8Uint => WebGlTransfer(
    format: web.WebGLRenderingContext.DEPTH_STENCIL,
    type: web.WebGL2RenderingContext.UNSIGNED_INT_24_8,
    texelBytes: 4,
  ),
  TextureFormat.r8UNormInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RED,
    type: web.WebGLRenderingContext.UNSIGNED_BYTE,
    texelBytes: 1,
  ),
  TextureFormat.r8g8UNormInt => WebGlTransfer(
    format: web.WebGL2RenderingContext.RG,
    type: web.WebGLRenderingContext.UNSIGNED_BYTE,
    texelBytes: 2,
  ),
  TextureFormat.r8g8b8a8UNormInt ||
  TextureFormat.r8g8b8a8UNormIntSRGB => WebGlTransfer(
    format: web.WebGLRenderingContext.RGBA,
    type: web.WebGLRenderingContext.UNSIGNED_BYTE,
    texelBytes: 4,
  ),
  TextureFormat.r16g16b16a16Float => WebGlTransfer(
    format: web.WebGLRenderingContext.RGBA,
    type: web.WebGL2RenderingContext.HALF_FLOAT,
    texelBytes: 8,
  ),
  TextureFormat.r32g32b32a32Float => WebGlTransfer(
    format: web.WebGLRenderingContext.RGBA,
    type: web.WebGLRenderingContext.FLOAT,
    texelBytes: 16,
  ),
  TextureFormat.r32Float => WebGlTransfer(
    format: web.WebGL2RenderingContext.RED,
    type: web.WebGLRenderingContext.FLOAT,
    texelBytes: 4,
  ),
  _ => null,
};

/// The sized internal format for `texStorage2D`.
///
/// Depth formats map to the nearest WebGL2 has: there is no `d24s8` under that
/// name, it is `DEPTH24_STENCIL8`, and `d32FloatS8UInt` is
/// `DEPTH32F_STENCIL8`. `s8UInt` alone is a renderbuffer-only format on WebGL2
/// and this engine never asks for one, so it throws rather than pretending.
int textureFormatToGl(TextureFormat format) => switch (format) {
  TextureFormat.r8UNormInt => web.WebGL2RenderingContext.R8,
  TextureFormat.r8g8UNormInt => web.WebGL2RenderingContext.RG8,
  TextureFormat.r8g8b8a8UNormInt => web.WebGL2RenderingContext.RGBA8,
  TextureFormat.r8g8b8a8UNormIntSRGB => web.WebGL2RenderingContext.SRGB8_ALPHA8,
  TextureFormat.r32g32b32a32Float => web.WebGL2RenderingContext.RGBA32F,
  TextureFormat.r16g16b16a16Float => web.WebGL2RenderingContext.RGBA16F,
  TextureFormat.d24UnormS8Uint => web.WebGL2RenderingContext.DEPTH24_STENCIL8,
  TextureFormat.d32FloatS8UInt => web.WebGL2RenderingContext.DEPTH32F_STENCIL8,
  TextureFormat.r32Float => web.WebGL2RenderingContext.R32F,
  TextureFormat.r8g8b8a8SNormInt => web.WebGL2RenderingContext.RGBA8_SNORM,
  TextureFormat.r8g8b8a8UInt => web.WebGL2RenderingContext.RGBA8UI,
  TextureFormat.r8g8b8a8SInt => web.WebGL2RenderingContext.RGBA8I,
  TextureFormat.r16Float => web.WebGL2RenderingContext.R16F,
  TextureFormat.r16g16Float => web.WebGL2RenderingContext.RG16F,
  TextureFormat.r16g16b16a16UInt => web.WebGL2RenderingContext.RGBA16UI,
  TextureFormat.r16g16b16a16SInt => web.WebGL2RenderingContext.RGBA16I,
  TextureFormat.r32UInt => web.WebGL2RenderingContext.R32UI,
  TextureFormat.r32SInt => web.WebGL2RenderingContext.R32I,
  TextureFormat.r32g32Float => web.WebGL2RenderingContext.RG32F,
  TextureFormat.r32g32UInt => web.WebGL2RenderingContext.RG32UI,
  TextureFormat.r32g32SInt => web.WebGL2RenderingContext.RG32I,
  TextureFormat.r32g32b32a32UInt => web.WebGL2RenderingContext.RGBA32UI,
  TextureFormat.r32g32b32a32SInt => web.WebGL2RenderingContext.RGBA32I,
  TextureFormat.r10g10b10a2UNormInt => web.WebGL2RenderingContext.RGB10_A2,
  TextureFormat.r11g11b10UFloat => web.WebGL2RenderingContext.R11F_G11F_B10F,
  TextureFormat.r9g9b9e5UFloat => web.WebGL2RenderingContext.RGB9_E5,
  TextureFormat.d16UNormInt => web.WebGL2RenderingContext.DEPTH_COMPONENT16,
  TextureFormat.d32Float => web.WebGL2RenderingContext.DEPTH_COMPONENT32F,
  // Deliberately unsupported, and loudly. `a8` and `b8g8r8a8` have no sized
  // internal format in WebGL2 — the byte order is fixed at RGBA. A backend
  // that quietly substituted RGBA8 for BGRA8 would swap red and blue in
  // every texture it touched.
  //
  // The compressed formats are a different kind of no, and a narrower one
  // than it looks: they throw *here* because this function is for
  // `texStorage2D`'s sized internal format, and a compressed format is never
  // a valid render target or a plain `texSubImage2D` upload — the same
  // refusal Impeller's own `enableRenderTargetUsage` gives them. An actual
  // compressed-texture upload goes through `compressedTextureFormatToGl`
  // instead, which resolves the same values against whatever extensions the
  // context has, rather than refusing them all unconditionally.
  TextureFormat.unknown ||
  TextureFormat.a8UNormInt ||
  TextureFormat.b8g8r8a8UNormInt ||
  TextureFormat.b8g8r8a8UNormIntSRGB ||
  TextureFormat.s8UInt ||
  TextureFormat.bc1RGBAUNormInt ||
  TextureFormat.bc1RGBAUNormIntSRGB ||
  TextureFormat.bc3RGBAUNormInt ||
  TextureFormat.bc3RGBAUNormIntSRGB ||
  TextureFormat.bc5RGUNormInt ||
  TextureFormat.bc7RGBAUNormInt ||
  TextureFormat.bc7RGBAUNormIntSRGB ||
  TextureFormat.etc2RGB8UNormInt ||
  TextureFormat.etc2RGB8UNormIntSRGB ||
  TextureFormat.etc2RGBA8UNormInt ||
  TextureFormat.etc2RGBA8UNormIntSRGB ||
  TextureFormat.astc4x4LDR ||
  TextureFormat.astc4x4LDRSRGB ||
  TextureFormat.astc8x8LDR ||
  TextureFormat.astc8x8LDRSRGB ||
  TextureFormat.astc4x4HDR ||
  TextureFormat.astc8x8HDR => throw webglRefusal(
    'createTexture',
    'WebGL2 has no sized internal format for TextureFormat.${format.name}. '
        'If the engine needs it, the HAL needs a capability query rather than '
        'this backend needs a substitute.',
  ),
  _ => throw webglRefusal(
    'textureFormatToGl',
    'WebGL2 has no internal format for $format',
  ),
};

/// The filter, as `gl.texParameteri` wants it.
int minMagFilterToGl(MinMagFilter filter) => switch (filter) {
  MinMagFilter.nearest => web.WebGLRenderingContext.NEAREST,
  MinMagFilter.linear => web.WebGLRenderingContext.LINEAR,
  _ => throw webglRefusal(
    'minMagFilterToGl',
    'WebGL2 has no filter for $filter',
  ),
};

/// The minification filter, with the mip filter folded in the way GL wants.
///
/// **GL puts the mip filter on the minification filter, and a plain `LINEAR`
/// samples the base level alone whatever level a shader asks for.** That is
/// the specification, not a driver: with `NEAREST` or `LINEAR` as the min
/// filter, mipmapping is off and `textureLod` picks between magnification and
/// minification and nothing else. So a sampler whose [mip] is
/// [MipFilter.linear] has to become `LINEAR_MIPMAP_LINEAR` here, or a
/// prefiltered cube — every level of which is a different roughness — reads
/// as a mirror at every roughness.
///
/// [MipFilter.nearest] on a texture with one level ([chained] false) is left
/// as the plain filter: it is [SamplerDescriptor]' default, it is what such a
/// texture is bound with, and a mipmap filter would change nothing there but
/// the driver's opinion of it. On a chain it is `*_MIPMAP_NEAREST`, the one
/// level nearest the footprint — the plain filter read the base level
/// whatever a level-of-detail clamp said, so `lodMinClamp` did nothing.
///
/// **What this does move.** Every sampler that says [MipFilter.linear] now
/// minifies through the chain, not only the probe's cube:
/// `SamplerDescriptor.trilinearRepeat` under the particle sprite and under a
/// level's tiling textures, and `samplerOptionsFor`, which pairs the filter
/// with `TextureSampling.useMipmaps` and so covers every model texture that
/// carries a chain. That is the filtering those assets asked for and this
/// backend was not giving; the recorded picture of a scene with such a
/// texture moves with it, and `particles-textured` is the one in the golden
/// set — see the note beside its budget in `test/cross_backend_test.dart`.
int minFilterToGl(
  MinMagFilter filter,
  MipFilter mip, {
  required bool chained,
}) => switch (mip) {
  MipFilter.linear when filter == MinMagFilter.nearest =>
    web.WebGLRenderingContext.NEAREST_MIPMAP_LINEAR,
  MipFilter.linear when filter == MinMagFilter.linear =>
    web.WebGLRenderingContext.LINEAR_MIPMAP_LINEAR,
  MipFilter.nearest when chained && filter == MinMagFilter.nearest =>
    web.WebGLRenderingContext.NEAREST_MIPMAP_NEAREST,
  MipFilter.nearest when chained && filter == MinMagFilter.linear =>
    web.WebGLRenderingContext.LINEAR_MIPMAP_NEAREST,
  MipFilter.nearest => minMagFilterToGl(filter),
  _ => throw webglRefusal(
    'minFilterToGl',
    'WebGL2 has no minification filter for ($filter, $mip)',
  ),
};

/// The wrap constant for [mode]. Throws an [UnsupportedCapabilityException] for
/// `clampToBorder`, which WebGL2 lacks, and a `DeviceResourceException` for a
/// mode it has no wrap for.
int addressModeToGl(SamplerAddressMode mode) => switch (mode) {
  SamplerAddressMode.clampToEdge => web.WebGLRenderingContext.CLAMP_TO_EDGE,
  SamplerAddressMode.repeat => web.WebGLRenderingContext.REPEAT,
  SamplerAddressMode.mirror => web.WebGLRenderingContext.MIRRORED_REPEAT,
  // `webglGateSampler` refuses a border axis before a bind gets here.
  SamplerAddressMode.clampToBorder => throw UnsupportedCapabilityException(
    DeviceFeature.samplerBorderColor,
    backend: webglBackendName,
    reason: 'WebGL2 has no CLAMP_TO_BORDER',
  ),
  _ => throw webglRefusal(
    'addressModeToGl',
    'WebGL2 has no wrap mode for $mode',
  ),
};

/// Whether WebGL2 can draw this polygon mode at all.
///
/// **It cannot draw [PolygonMode.line].** `glPolygonMode` does not exist in
/// OpenGL ES, and so not in WebGL: wireframe there means drawing line
/// primitives from a different index buffer, which is a decision for the
/// renderer and not a substitution a backend may make silently. The engine uses
/// it for `RenderSettings.wireframe`.
///
/// Returned as a question rather than thrown at the call site, because the
/// engine sets a polygon mode on every pass whether or not it wants wireframe.
/// Throwing would take down the ninety-nine percent case for the one percent.
bool canDrawPolygonMode(PolygonMode mode) => switch (mode) {
  PolygonMode.fill => true,
  PolygonMode.line => false,
  _ => false,
};

/// Which compressed-texture extensions this context's [getExtension] answered
/// for, queried once when the device is made.
///
/// **A query every real WebGL2 implementation answers, and it is still made.**
/// ETC2 is mandated by the OpenGL ES 3.0 core WebGL2 is built on, so
/// [etc2] is `true` everywhere in practice — but WebGL still requires calling
/// `getExtension` to unlock a format's tokens for `compressedTexImage2D`
/// regardless of what the underlying hardware guarantees, so skipping the
/// call would be assuming a WebGL-specific formality away rather than
/// answering a real question.
///
/// The other five vary by platform: [s3tc] (BC1/BC3) and [s3tcSrgb] are near-
/// universal on desktop and near-absent on mobile GPUs; [astc] is the
/// reverse; [rgtc] (BC5) and [bptc] (BC7) are newer and the least reliably
/// present of the six.
final class CompressedTextureSupport {
  /// An answer given outright; the device starts from all false until it has
  /// queried its context.
  const CompressedTextureSupport({
    required this.etc2,
    required this.s3tc,
    required this.s3tcSrgb,
    required this.rgtc,
    required this.bptc,
    required this.astc,
  });

  /// Asks [gl] for each extension, which also unlocks its formats' tokens for
  /// `compressedTexImage2D`.
  factory CompressedTextureSupport.query(web.WebGL2RenderingContext gl) =>
      CompressedTextureSupport(
        etc2: gl.getExtension('WEBGL_compressed_texture_etc') != null,
        s3tc: gl.getExtension('WEBGL_compressed_texture_s3tc') != null,
        s3tcSrgb: gl.getExtension('WEBGL_compressed_texture_s3tc_srgb') != null,
        rgtc: gl.getExtension('EXT_texture_compression_rgtc') != null,
        bptc: gl.getExtension('EXT_texture_compression_bptc') != null,
        astc: gl.getExtension('WEBGL_compressed_texture_astc') != null,
      );

  /// `WEBGL_compressed_texture_etc`: ETC2 and EAC, granted in practice
  /// everywhere.
  final bool etc2;

  /// `WEBGL_compressed_texture_s3tc`: BC1 to BC3, linear.
  final bool s3tc;

  /// `WEBGL_compressed_texture_s3tc_srgb`: BC1 to BC3 in sRGB.
  final bool s3tcSrgb;

  /// `EXT_texture_compression_rgtc`: BC4 and BC5.
  final bool rgtc;

  /// `EXT_texture_compression_bptc`: BC6H and BC7.
  final bool bptc;

  /// `WEBGL_compressed_texture_astc`: ASTC, common on mobile GPUs and rare on
  /// desktop.
  final bool astc;
}

/// What a WebGL2 context was granted at creation, as far as which formats it
/// can do what with — the input [webglTextureFormatSupport] answers from.
final class WebGlFormatCaps {
  /// What the context was granted, extension by extension, and the result of
  /// the multisample probe.
  const WebGlFormatCaps({
    required this.colorBufferFloat,
    required this.floatLinear,
    required this.floatBlend,
    required this.halfFloatMultisample,
    required this.compressed,
  });

  /// `EXT_color_buffer_float`: every float format, and `R11F_G11F_B10F`,
  /// becomes colour-renderable.
  final bool colorBufferFloat;

  /// `OES_texture_float_linear`: 32-bit float textures filter linearly.
  final bool floatLinear;

  /// `EXT_float_blend`: a 32-bit float attachment blends.
  final bool floatBlend;

  /// Whether a multisampled `RGBA16F` renderbuffer was proven to allocate —
  /// the probe `WebGlDevice` runs at creation, since mobile drivers
  /// advertise it and then refuse.
  final bool halfFloatMultisample;

  /// Which compressed families the context can sample.
  final CompressedTextureSupport compressed;
}

/// What [format] can be used for on a context with [caps] — the table
/// `GraphicsDevice.textureFormatSupport` answers.
///
/// **The OpenGL ES 3.0 format table, plus what the extensions add**, stated
/// per family rather than queried, because WebGL2 has no per-format query
/// beyond sample counts and that one lies on the drivers this backend has
/// met (see the multisample probe in `WebGlDevice.open`):
///
///  * The eight-bit unsigned normalised formats and `RGB10_A2` are
///    everything — sampled, filtered, drawn into, blended, multisampled.
///  * `RGBA8_SNORM` and `RGB9_E5` sample and filter but are not
///    colour-renderable in ES 3.0.
///  * Integer formats sample and draw, never filter or blend, and an ES 3.0
///    renderbuffer of an integer format may not be multisampled.
///  * Half floats and `R11F_G11F_B10F` filter in core and draw only with
///    `EXT_color_buffer_float`. Only `RGBA16F` has its multisampling proven,
///    so only it answers yes there; the others say no rather than guess.
///  * 32-bit floats filter only with `OES_texture_float_linear`, draw with
///    `EXT_color_buffer_float`, and blend with `EXT_float_blend` on top.
///  * Depth formats are depth attachments and sample, unfiltered: ES 3.0
///    makes a depth texture with a linear filter and no comparison
///    incomplete.
///  * A compressed format samples and filters where its extension was
///    granted, and does nothing else anywhere.
///
/// `sampled` is exactly what `supportsTextureFormat` answered before 1.0:
/// whether [textureFormatToGl] (or, for a compressed format,
/// [compressedTextureFormatToGl]) has a name for it.
TextureFormatSupport webglTextureFormatSupport(
  TextureFormat format,
  WebGlFormatCaps caps,
) {
  if (format.isCompressed) {
    try {
      compressedTextureFormatToGl(format, caps.compressed);
      return const TextureFormatSupport(sampled: true, filterable: true);
    } on DeviceResourceException {
      return TextureFormatSupport.none;
    }
  }
  const everything = TextureFormatSupport(
    sampled: true,
    filterable: true,
    renderable: true,
    blendable: true,
    multisample: true,
    resolve: true,
  );
  const sampleOnly = TextureFormatSupport(sampled: true, filterable: true);
  const integer = TextureFormatSupport(sampled: true, renderable: true);
  const depth = TextureFormatSupport(
    sampled: true,
    depthStencil: true,
    multisample: true,
  );
  final cbf = caps.colorBufferFloat;
  return switch (format) {
    TextureFormat.r8UNormInt ||
    TextureFormat.r8g8UNormInt ||
    TextureFormat.r8g8b8a8UNormInt ||
    TextureFormat.r8g8b8a8UNormIntSRGB ||
    TextureFormat.r10g10b10a2UNormInt => everything,
    TextureFormat.r8g8b8a8SNormInt ||
    TextureFormat.r9g9b9e5UFloat => sampleOnly,
    TextureFormat.r8g8b8a8UInt ||
    TextureFormat.r8g8b8a8SInt ||
    TextureFormat.r16g16b16a16UInt ||
    TextureFormat.r16g16b16a16SInt ||
    TextureFormat.r32UInt ||
    TextureFormat.r32SInt ||
    TextureFormat.r32g32UInt ||
    TextureFormat.r32g32SInt ||
    TextureFormat.r32g32b32a32UInt ||
    TextureFormat.r32g32b32a32SInt => integer,
    TextureFormat.r16g16b16a16Float => TextureFormatSupport(
      sampled: true,
      filterable: true,
      renderable: cbf,
      blendable: cbf,
      multisample: cbf && caps.halfFloatMultisample,
      resolve: cbf && caps.halfFloatMultisample,
    ),
    TextureFormat.r16Float ||
    TextureFormat.r16g16Float ||
    TextureFormat.r11g11b10UFloat => TextureFormatSupport(
      sampled: true,
      filterable: true,
      renderable: cbf,
      blendable: cbf,
    ),
    TextureFormat.r32Float ||
    TextureFormat.r32g32Float ||
    TextureFormat.r32g32b32a32Float => TextureFormatSupport(
      sampled: true,
      filterable: caps.floatLinear,
      renderable: cbf,
      blendable: cbf && caps.floatBlend,
    ),
    TextureFormat.d16UNormInt ||
    TextureFormat.d24UnormS8Uint ||
    TextureFormat.d32Float ||
    TextureFormat.d32FloatS8UInt => depth,
    // No sized internal format: see [textureFormatToGl]. The compressed tail
    // was answered above.
    _ => TextureFormatSupport.none,
  };
}

/// The WebGL2 internal format for a compressed [format], given what
/// [support] actually has — or a thrown, named refusal for the one it
/// needs.
///
/// **Numbers from the Khronos WebGL extension registry, not derived.**
/// `package:web` (1.1.1) generates typed constants for
/// `WEBGL_compressed_texture_{etc,s3tc,s3tc_srgb,astc}`, used below by name;
/// it generates none for `EXT_texture_compression_rgtc` (BC5) or
/// `EXT_texture_compression_bptc` (BC7), so those two are the literal
/// `GLenum` values from each extension's `extension.xml` in
/// `KhronosGroup/WebGL` — `COMPRESSED_RED_GREEN_RGTC2_EXT = 0x8DBD` and
/// `COMPRESSED_RGBA_BPTC_UNORM_EXT` / `COMPRESSED_SRGB_ALPHA_BPTC_UNORM_EXT`
/// = `0x8E8C` / `0x8E8D`.
///
/// Thrown rather than returning null, for the same reason [textureFormatToGl]
/// does: a silent substitution is unavailable here (there is no
/// almost-as-good compressed format to fall back to) and a silent *failure*
/// is the one this whole function exists to replace with a message naming
/// exactly which extension is missing.
int compressedTextureFormatToGl(
  TextureFormat format,
  CompressedTextureSupport support,
) {
  int need(bool has, String extension, int glEnum) {
    if (!has) {
      throw webglRefusal(
        'createTexture',
        'TextureFormat.${format.name} needs the WebGL2 extension '
            '"$extension", which this context does not have.',
      );
    }
    return glEnum;
  }

  return switch (format) {
    TextureFormat.bc1RGBAUNormInt => need(
      support.s3tc,
      'WEBGL_compressed_texture_s3tc',
      web.WEBGL_compressed_texture_s3tc.COMPRESSED_RGBA_S3TC_DXT1_EXT,
    ),
    TextureFormat.bc1RGBAUNormIntSRGB => need(
      support.s3tcSrgb,
      'WEBGL_compressed_texture_s3tc_srgb',
      web
          .WEBGL_compressed_texture_s3tc_srgb
          .COMPRESSED_SRGB_ALPHA_S3TC_DXT1_EXT,
    ),
    TextureFormat.bc3RGBAUNormInt => need(
      support.s3tc,
      'WEBGL_compressed_texture_s3tc',
      web.WEBGL_compressed_texture_s3tc.COMPRESSED_RGBA_S3TC_DXT5_EXT,
    ),
    TextureFormat.bc3RGBAUNormIntSRGB => need(
      support.s3tcSrgb,
      'WEBGL_compressed_texture_s3tc_srgb',
      web
          .WEBGL_compressed_texture_s3tc_srgb
          .COMPRESSED_SRGB_ALPHA_S3TC_DXT5_EXT,
    ),
    // EXT_texture_compression_rgtc: no package:web binding, see the doc
    // comment above.
    TextureFormat.bc5RGUNormInt => need(
      support.rgtc,
      'EXT_texture_compression_rgtc',
      0x8DBD,
    ),
    // EXT_texture_compression_bptc: no package:web binding, see the doc
    // comment above.
    TextureFormat.bc7RGBAUNormInt => need(
      support.bptc,
      'EXT_texture_compression_bptc',
      0x8E8C,
    ),
    TextureFormat.bc7RGBAUNormIntSRGB => need(
      support.bptc,
      'EXT_texture_compression_bptc',
      0x8E8D,
    ),
    TextureFormat.etc2RGB8UNormInt => need(
      support.etc2,
      'WEBGL_compressed_texture_etc',
      web.WEBGL_compressed_texture_etc.COMPRESSED_RGB8_ETC2,
    ),
    TextureFormat.etc2RGB8UNormIntSRGB => need(
      support.etc2,
      'WEBGL_compressed_texture_etc',
      web.WEBGL_compressed_texture_etc.COMPRESSED_SRGB8_ETC2,
    ),
    TextureFormat.etc2RGBA8UNormInt => need(
      support.etc2,
      'WEBGL_compressed_texture_etc',
      web.WEBGL_compressed_texture_etc.COMPRESSED_RGBA8_ETC2_EAC,
    ),
    TextureFormat.etc2RGBA8UNormIntSRGB => need(
      support.etc2,
      'WEBGL_compressed_texture_etc',
      web.WEBGL_compressed_texture_etc.COMPRESSED_SRGB8_ALPHA8_ETC2_EAC,
    ),
    TextureFormat.astc4x4LDR => need(
      support.astc,
      'WEBGL_compressed_texture_astc',
      web.WEBGL_compressed_texture_astc.COMPRESSED_RGBA_ASTC_4x4_KHR,
    ),
    TextureFormat.astc4x4LDRSRGB => need(
      support.astc,
      'WEBGL_compressed_texture_astc',
      web.WEBGL_compressed_texture_astc.COMPRESSED_SRGB8_ALPHA8_ASTC_4x4_KHR,
    ),
    TextureFormat.astc8x8LDR => need(
      support.astc,
      'WEBGL_compressed_texture_astc',
      web.WEBGL_compressed_texture_astc.COMPRESSED_RGBA_ASTC_8x8_KHR,
    ),
    TextureFormat.astc8x8LDRSRGB => need(
      support.astc,
      'WEBGL_compressed_texture_astc',
      web.WEBGL_compressed_texture_astc.COMPRESSED_SRGB8_ALPHA8_ASTC_8x8_KHR,
    ),
    // WebGL has no ASTC HDR extension — `WEBGL_compressed_texture_astc` is
    // LDR-only, and nothing else exposes the profile.
    TextureFormat.astc4x4HDR || TextureFormat.astc8x8HDR => throw webglRefusal(
      'createTexture',
      'TextureFormat.${format.name}: WebGL2 has no ASTC HDR extension.',
    ),
    _ => throw ArgumentError(
      'TextureFormat.${format.name} is not compressed; '
      'textureFormatToGl is for this.',
    ),
  };
}
