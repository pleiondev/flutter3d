// Not a fixed step: `portableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// What webgpu.h calls the things `flutter3d_hardware` names — since
/// 1.0.0-rc.3, for the drawing device.
///
/// **webgpu.h's own numbers.** The C side hands them to wgpu untouched, so
/// the table is here, in plain Dart and checked on any machine, against the
/// release `tool/hook/wgpu_native.dart` pins (`v29.0.1.1`): a release that
/// renumbered an enum would move `F3D_WGPU_ABI_VERSION` with it. The
/// browser's WebGPU spells the same values as strings, and
/// `flutter3d_webgpu`'s `webgpu_formats.dart` is that half; where the two
/// answer a question (a format's support, a factor WebGPU cannot form)
/// they answer it the same way, because it is one API.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'package:flutter3d_shaders/translate.dart';

/// `WGPUTextureFormat` values.
abstract final class WgpuFormat {
  /// The `r8Unorm` value.
  static const int r8Unorm = 0x01;

  /// The `r16Float` value.
  static const int r16Float = 0x09;

  /// The `rg8Unorm` value.
  static const int rg8Unorm = 0x0A;

  /// The `r32Float` value.
  static const int r32Float = 0x0E;

  /// The `r32Uint` value.
  static const int r32Uint = 0x0F;

  /// The `r32Sint` value.
  static const int r32Sint = 0x10;

  /// The `rg16Float` value.
  static const int rg16Float = 0x15;

  /// The `rgba8Unorm` value.
  static const int rgba8Unorm = 0x16;

  /// The `rgba8UnormSrgb` value.
  static const int rgba8UnormSrgb = 0x17;

  /// The `rgba8Snorm` value.
  static const int rgba8Snorm = 0x18;

  /// The `rgba8Uint` value.
  static const int rgba8Uint = 0x19;

  /// The `rgba8Sint` value.
  static const int rgba8Sint = 0x1A;

  /// The `bgra8Unorm` value.
  static const int bgra8Unorm = 0x1B;

  /// The `bgra8UnormSrgb` value.
  static const int bgra8UnormSrgb = 0x1C;

  /// The `rgb10a2Unorm` value.
  static const int rgb10a2Unorm = 0x1E;

  /// The `rg11b10Ufloat` value.
  static const int rg11b10Ufloat = 0x1F;

  /// The `rgb9e5Ufloat` value.
  static const int rgb9e5Ufloat = 0x20;

  /// The `rg32Float` value.
  static const int rg32Float = 0x21;

  /// The `rg32Uint` value.
  static const int rg32Uint = 0x22;

  /// The `rg32Sint` value.
  static const int rg32Sint = 0x23;

  /// The `rgba16Uint` value.
  static const int rgba16Uint = 0x26;

  /// The `rgba16Sint` value.
  static const int rgba16Sint = 0x27;

  /// The `rgba16Float` value.
  static const int rgba16Float = 0x28;

  /// The `rgba32Float` value.
  static const int rgba32Float = 0x29;

  /// The `rgba32Uint` value.
  static const int rgba32Uint = 0x2A;

  /// The `rgba32Sint` value.
  static const int rgba32Sint = 0x2B;

  /// The `stencil8` value.
  static const int stencil8 = 0x2C;

  /// The `depth16Unorm` value.
  static const int depth16Unorm = 0x2D;

  /// The `depth24PlusStencil8` value.
  static const int depth24PlusStencil8 = 0x2F;

  /// The `depth32Float` value.
  static const int depth32Float = 0x30;

  /// The `depth32FloatStencil8` value.
  static const int depth32FloatStencil8 = 0x31;

  /// The `bc1RgbaUnorm` value.
  static const int bc1RgbaUnorm = 0x32;

  /// The `bc1RgbaUnormSrgb` value.
  static const int bc1RgbaUnormSrgb = 0x33;

  /// The `bc3RgbaUnorm` value.
  static const int bc3RgbaUnorm = 0x36;

  /// The `bc3RgbaUnormSrgb` value.
  static const int bc3RgbaUnormSrgb = 0x37;

  /// The `bc5RgUnorm` value.
  static const int bc5RgUnorm = 0x3A;

  /// The `bc7RgbaUnorm` value.
  static const int bc7RgbaUnorm = 0x3E;

  /// The `bc7RgbaUnormSrgb` value.
  static const int bc7RgbaUnormSrgb = 0x3F;

  /// The `etc2Rgb8Unorm` value.
  static const int etc2Rgb8Unorm = 0x40;

  /// The `etc2Rgb8UnormSrgb` value.
  static const int etc2Rgb8UnormSrgb = 0x41;

  /// The `etc2Rgba8Unorm` value.
  static const int etc2Rgba8Unorm = 0x44;

  /// The `etc2Rgba8UnormSrgb` value.
  static const int etc2Rgba8UnormSrgb = 0x45;

  /// The `astc4x4Unorm` value.
  static const int astc4x4Unorm = 0x4A;

  /// The `astc4x4UnormSrgb` value.
  static const int astc4x4UnormSrgb = 0x4B;

  /// The `astc8x8Unorm` value.
  static const int astc8x8Unorm = 0x58;

  /// The `astc8x8UnormSrgb` value.
  static const int astc8x8UnormSrgb = 0x59;
}

/// `WGPUFeatureName` values the device asks about.
abstract final class WgpuFeature {
  /// The `depthClipControl` value.
  static const int depthClipControl = 0x02;

  /// The `depth32FloatStencil8` value.
  static const int depth32FloatStencil8 = 0x03;

  /// The `textureCompressionBC` value.
  static const int textureCompressionBC = 0x04;

  /// The `textureCompressionETC2` value.
  static const int textureCompressionETC2 = 0x06;

  /// The `textureCompressionASTC` value.
  static const int textureCompressionASTC = 0x07;

  /// The `timestampQuery` value.
  static const int timestampQuery = 0x09;

  /// The `indirectFirstInstance` value.
  static const int indirectFirstInstance = 0x0A;

  /// The `rg11b10UfloatRenderable` value.
  static const int rg11b10UfloatRenderable = 0x0C;

  /// The `float32Filterable` value.
  static const int float32Filterable = 0x0E;

  /// The `float32Blendable` value.
  static const int float32Blendable = 0x0F;

  /// The `dualSourceBlending` value.
  static const int dualSourceBlending = 0x11;
}

/// The `WGPUStorageTextureAccess` of [access] — since 1.0.0-rc.4, for a
/// storage texture a render stage declares.
int wgpuStorageAccess(StorageTextureAccess access) => switch (access) {
  StorageTextureAccess.writeOnly => 2,
  StorageTextureAccess.readOnly => 3,
  StorageTextureAccess.readWrite => 4,
};

/// The `WGPUSamplerBorderColor` of [color] — since 1.0.0-rc.4: wgpu's
/// three are the contract's three.
int wgpuBorderColor(SamplerBorderColor color) => switch (color) {
  SamplerBorderColor.opaqueBlack => 2,
  SamplerBorderColor.opaqueWhite => 3,
  _ => 1,
};

/// `WGPUTextureUsage` bits.
abstract final class WgpuTextureUsage {
  /// The `copySrc` value.
  static const int copySrc = 0x01;

  /// The `copyDst` value.
  static const int copyDst = 0x02;

  /// The `textureBinding` value.
  static const int textureBinding = 0x04;

  /// The `storageBinding` value.
  static const int storageBinding = 0x08;

  /// The `renderAttachment` value.
  static const int renderAttachment = 0x10;
}

/// `WGPUTextureDimension` values.
abstract final class WgpuDimension {
  /// The `d1` value.
  static const int d1 = 1;

  /// The `d2` value.
  static const int d2 = 2;

  /// The `d3` value.
  static const int d3 = 3;
}

/// `WGPUTextureViewDimension` values.
abstract final class WgpuViewDimension {
  /// The `d1` value.
  static const int d1 = 1;

  /// The `d2` value.
  static const int d2 = 2;

  /// The `d2Array` value.
  static const int d2Array = 3;

  /// The `cube` value.
  static const int cube = 4;

  /// The `cubeArray` value.
  static const int cubeArray = 5;

  /// The `d3` value.
  static const int d3 = 6;
}

/// `WGPUTextureAspect` values.
abstract final class WgpuAspect {
  /// The `all` value.
  static const int all = 1;

  /// The `stencilOnly` value, for a caller viewing a stencil aspect.
  static const int stencilOnly = 2;

  /// The `depthOnly` value.
  static const int depthOnly = 3;
}

/// `WGPUTextureSampleType` values.
abstract final class WgpuSampleType {
  /// The `float` value.
  static const int float = 2;

  /// The `unfilterableFloat` value.
  static const int unfilterableFloat = 3;

  /// The `depth` value.
  static const int depth = 4;

  /// The `sint` value.
  static const int sint = 5;

  /// The `uint` value.
  static const int uint = 6;
}

/// `WGPUSamplerBindingType` values.
abstract final class WgpuSamplerBinding {
  /// The `filtering` value.
  static const int filtering = 2;

  /// The `nonFiltering` value, for a caller binding an unfiltered sampler.
  static const int nonFiltering = 3;

  /// The `comparison` value.
  static const int comparison = 4;
}

/// `WGPUShaderStage` bits.
abstract final class WgpuStage {
  /// The `vertex` value.
  static const int vertex = 1;

  /// The `fragment` value.
  static const int fragment = 2;
}

/// `WGPULoadOp` and `WGPUStoreOp` values; nought is "undefined", what a
/// read-only aspect says.
abstract final class WgpuOp {
  /// The `undefined` value.
  static const int undefined = 0;

  /// The `load` value.
  static const int load = 1;

  /// The `clear` value.
  static const int clear = 2;

  /// The `store` value.
  static const int store = 1;

  /// The `discard` value.
  static const int discard = 2;
}

/// `WGPUOptionalBool` values.
abstract final class WgpuOptionalBool {
  /// The `no` value.
  static const int no = 0;

  /// The `yes` value.
  static const int yes = 1;
}

/// The binding kinds `f3d_wgpu_draw.c` lays a group out with.
abstract final class WgpuBindingKind {
  /// The `uniform` value.
  static const int uniform = 0;

  /// The `storage` value.
  static const int storage = 1;

  /// The `texture` value.
  static const int texture = 2;

  /// The `sampler` value.
  static const int sampler = 3;

  /// The `storageTexture` value.
  static const int storageTexture = 4;
}

/// The refusal a request the device has the feature for and still cannot
/// honour throws.
DeviceResourceException wgpuRefusal(String operation, String reason) =>
    DeviceResourceException(
      operation: operation,
      backend: 'wgpu',
      reason: reason,
    );

/// The `WGPUTextureFormat` for [format], or null where webgpu.h has none:
/// [TextureFormat.a8UNormInt] and the two HDR ASTC formats, as on the web.
int? wgpuTextureFormat(TextureFormat format) => switch (format) {
  TextureFormat.r8UNormInt => WgpuFormat.r8Unorm,
  TextureFormat.r8g8UNormInt => WgpuFormat.rg8Unorm,
  TextureFormat.r8g8b8a8UNormInt => WgpuFormat.rgba8Unorm,
  TextureFormat.r8g8b8a8UNormIntSRGB => WgpuFormat.rgba8UnormSrgb,
  TextureFormat.b8g8r8a8UNormInt => WgpuFormat.bgra8Unorm,
  TextureFormat.b8g8r8a8UNormIntSRGB => WgpuFormat.bgra8UnormSrgb,
  TextureFormat.r32g32b32a32Float => WgpuFormat.rgba32Float,
  TextureFormat.r16g16b16a16Float => WgpuFormat.rgba16Float,
  TextureFormat.r32Float => WgpuFormat.r32Float,
  TextureFormat.s8UInt => WgpuFormat.stencil8,
  TextureFormat.d24UnormS8Uint => WgpuFormat.depth24PlusStencil8,
  TextureFormat.d32FloatS8UInt => WgpuFormat.depth32FloatStencil8,
  TextureFormat.bc1RGBAUNormInt => WgpuFormat.bc1RgbaUnorm,
  TextureFormat.bc1RGBAUNormIntSRGB => WgpuFormat.bc1RgbaUnormSrgb,
  TextureFormat.bc3RGBAUNormInt => WgpuFormat.bc3RgbaUnorm,
  TextureFormat.bc3RGBAUNormIntSRGB => WgpuFormat.bc3RgbaUnormSrgb,
  TextureFormat.bc5RGUNormInt => WgpuFormat.bc5RgUnorm,
  TextureFormat.bc7RGBAUNormInt => WgpuFormat.bc7RgbaUnorm,
  TextureFormat.bc7RGBAUNormIntSRGB => WgpuFormat.bc7RgbaUnormSrgb,
  TextureFormat.etc2RGB8UNormInt => WgpuFormat.etc2Rgb8Unorm,
  TextureFormat.etc2RGB8UNormIntSRGB => WgpuFormat.etc2Rgb8UnormSrgb,
  TextureFormat.etc2RGBA8UNormInt => WgpuFormat.etc2Rgba8Unorm,
  TextureFormat.etc2RGBA8UNormIntSRGB => WgpuFormat.etc2Rgba8UnormSrgb,
  TextureFormat.astc4x4LDR => WgpuFormat.astc4x4Unorm,
  TextureFormat.astc4x4LDRSRGB => WgpuFormat.astc4x4UnormSrgb,
  TextureFormat.astc8x8LDR => WgpuFormat.astc8x8Unorm,
  TextureFormat.astc8x8LDRSRGB => WgpuFormat.astc8x8UnormSrgb,
  TextureFormat.r8g8b8a8SNormInt => WgpuFormat.rgba8Snorm,
  TextureFormat.r8g8b8a8UInt => WgpuFormat.rgba8Uint,
  TextureFormat.r8g8b8a8SInt => WgpuFormat.rgba8Sint,
  TextureFormat.r16Float => WgpuFormat.r16Float,
  TextureFormat.r16g16Float => WgpuFormat.rg16Float,
  TextureFormat.r16g16b16a16UInt => WgpuFormat.rgba16Uint,
  TextureFormat.r16g16b16a16SInt => WgpuFormat.rgba16Sint,
  TextureFormat.r32UInt => WgpuFormat.r32Uint,
  TextureFormat.r32SInt => WgpuFormat.r32Sint,
  TextureFormat.r32g32Float => WgpuFormat.rg32Float,
  TextureFormat.r32g32UInt => WgpuFormat.rg32Uint,
  TextureFormat.r32g32SInt => WgpuFormat.rg32Sint,
  TextureFormat.r32g32b32a32UInt => WgpuFormat.rgba32Uint,
  TextureFormat.r32g32b32a32SInt => WgpuFormat.rgba32Sint,
  TextureFormat.r10g10b10a2UNormInt => WgpuFormat.rgb10a2Unorm,
  TextureFormat.r11g11b10UFloat => WgpuFormat.rg11b10Ufloat,
  TextureFormat.r9g9b9e5UFloat => WgpuFormat.rgb9e5Ufloat,
  TextureFormat.d16UNormInt => WgpuFormat.depth16Unorm,
  TextureFormat.d32Float => WgpuFormat.depth32Float,
  _ => null,
};

/// The feature [format]'s family needs, or null for a core format.
int? wgpuFormatFeature(TextureFormat format) => switch (format) {
  TextureFormat.bc1RGBAUNormInt ||
  TextureFormat.bc1RGBAUNormIntSRGB ||
  TextureFormat.bc3RGBAUNormInt ||
  TextureFormat.bc3RGBAUNormIntSRGB ||
  TextureFormat.bc5RGUNormInt ||
  TextureFormat.bc7RGBAUNormInt ||
  TextureFormat.bc7RGBAUNormIntSRGB => WgpuFeature.textureCompressionBC,
  TextureFormat.etc2RGB8UNormInt ||
  TextureFormat.etc2RGB8UNormIntSRGB ||
  TextureFormat.etc2RGBA8UNormInt ||
  TextureFormat.etc2RGBA8UNormIntSRGB => WgpuFeature.textureCompressionETC2,
  TextureFormat.astc4x4LDR ||
  TextureFormat.astc4x4LDRSRGB ||
  TextureFormat.astc8x8LDR ||
  TextureFormat.astc8x8LDRSRGB => WgpuFeature.textureCompressionASTC,
  TextureFormat.d32FloatS8UInt => WgpuFeature.depth32FloatStencil8,
  _ => null,
};

/// What [format] can be used for on a device with the features [has]
/// answers true for: WebGPU's own table, as the browser's backend reads it,
/// four samples where the table multisamples (since 1.0.0-rc.3).
TextureFormatSupport wgpuTextureFormatSupport(
  TextureFormat format, {
  required bool Function(int feature) has,
}) {
  final family = wgpuFormatFeature(format);
  if (wgpuTextureFormat(format) == null || (family != null && !has(family))) {
    return TextureFormatSupport.none;
  }
  // wgpu holds a compressed texture to whole blocks (eight texels a side for
  // the ASTC 8x8 family); a size that is not is refused at allocation.
  if (format.isCompressed) {
    return const TextureFormatSupport(sampled: true, filterable: true);
  }
  final filter32 = has(WgpuFeature.float32Filterable);
  final blend32 = has(WgpuFeature.float32Blendable);
  final rg11 = has(WgpuFeature.rg11b10UfloatRenderable);
  TextureFormatSupport color({bool storage = false}) => TextureFormatSupport(
    sampled: true,
    filterable: true,
    renderable: true,
    blendable: true,
    multisample: true,
    resolve: true,
    storage: storage,
  );
  TextureFormatSupport integer({
    bool multisample = false,
    bool readWrite = false,
  }) => TextureFormatSupport(
    sampled: true,
    renderable: true,
    multisample: multisample,
    storage: true,
    storageReadWrite: readWrite,
  );
  const depth = TextureFormatSupport(
    sampled: true,
    multisample: true,
    depthStencil: true,
  );
  return switch (format) {
    TextureFormat.r8g8b8a8UNormInt ||
    TextureFormat.r16g16b16a16Float => color(storage: true),
    TextureFormat.r8UNormInt ||
    TextureFormat.r8g8UNormInt ||
    TextureFormat.r8g8b8a8UNormIntSRGB ||
    TextureFormat.b8g8r8a8UNormInt ||
    TextureFormat.b8g8r8a8UNormIntSRGB ||
    TextureFormat.r16Float ||
    TextureFormat.r16g16Float ||
    TextureFormat.r10g10b10a2UNormInt => color(),
    TextureFormat.r8g8b8a8SNormInt => const TextureFormatSupport(
      sampled: true,
      filterable: true,
      storage: true,
    ),
    TextureFormat.r8g8b8a8UInt ||
    TextureFormat.r8g8b8a8SInt ||
    TextureFormat.r16g16b16a16UInt ||
    TextureFormat.r16g16b16a16SInt => integer(multisample: true),
    TextureFormat.r32g32UInt ||
    TextureFormat.r32g32SInt ||
    TextureFormat.r32g32b32a32UInt ||
    TextureFormat.r32g32b32a32SInt => integer(),
    // Not multisampled: wgpu refuses four samples of these two.
    TextureFormat.r32UInt || TextureFormat.r32SInt => integer(readWrite: true),
    TextureFormat.r32Float => TextureFormatSupport(
      sampled: true,
      filterable: filter32,
      renderable: true,
      blendable: blend32,
      multisample: true,
      storage: true,
      storageReadWrite: true,
    ),
    TextureFormat.r32g32Float ||
    TextureFormat.r32g32b32a32Float => TextureFormatSupport(
      sampled: true,
      filterable: filter32,
      renderable: true,
      blendable: blend32,
      storage: true,
    ),
    TextureFormat.r11g11b10UFloat => TextureFormatSupport(
      sampled: true,
      filterable: true,
      renderable: rg11,
      blendable: rg11,
      multisample: rg11,
      resolve: rg11,
    ),
    TextureFormat.r9g9b9e5UFloat => const TextureFormatSupport(
      sampled: true,
      filterable: true,
    ),
    TextureFormat.s8UInt ||
    TextureFormat.d16UNormInt ||
    TextureFormat.d24UnormS8Uint ||
    TextureFormat.d32Float ||
    TextureFormat.d32FloatS8UInt => depth,
    _ => TextureFormatSupport.none,
  };
}

/// The texture sample type a binding of [format] declares.
int wgpuSampleTypeOf(TextureFormat format, {required bool filterable}) =>
    switch (format.sampleKind) {
      TextureSampleKind.depth => WgpuSampleType.depth,
      TextureSampleKind.uint ||
      TextureSampleKind.stencil => WgpuSampleType.uint,
      TextureSampleKind.sint => WgpuSampleType.sint,
      _ => filterable ? WgpuSampleType.float : WgpuSampleType.unfilterableFloat,
    };

/// The `WGPUTextureDimension` a texture of [dimension] is allocated as.
int wgpuTextureDimension(TextureDimension dimension) => switch (dimension) {
  TextureDimension.d1 => WgpuDimension.d1,
  TextureDimension.d3 => WgpuDimension.d3,
  _ => WgpuDimension.d2,
};

/// The view a whole texture of [dimension] is sampled through.
int wgpuViewDimension(TextureDimension dimension) => switch (dimension) {
  TextureDimension.d1 => WgpuViewDimension.d1,
  TextureDimension.d3 => WgpuViewDimension.d3,
  TextureDimension.d2Array => WgpuViewDimension.d2Array,
  TextureDimension.cube => WgpuViewDimension.cube,
  TextureDimension.cubeArray => WgpuViewDimension.cubeArray,
  _ => WgpuViewDimension.d2,
};

/// The view dimension a binding of [dimension] declares.
int wgpuBindingDimension(WebGpuTextureDimension dimension) =>
    switch (dimension) {
      WebGpuTextureDimension.cube => WgpuViewDimension.cube,
      WebGpuTextureDimension.oneDimensional => WgpuViewDimension.d1,
      WebGpuTextureDimension.twoDimensionalArray => WgpuViewDimension.d2Array,
      WebGpuTextureDimension.threeDimensional => WgpuViewDimension.d3,
      WebGpuTextureDimension.cubeArray => WgpuViewDimension.cubeArray,
      _ => WgpuViewDimension.d2,
    };

/// `WGPUBlendFactor`, or null for the two WebGPU cannot form.
int? wgpuBlendFactor(BlendFactor factor) => switch (factor) {
  BlendFactor.zero => 0x01,
  BlendFactor.one => 0x02,
  BlendFactor.sourceColor => 0x03,
  BlendFactor.oneMinusSourceColor => 0x04,
  BlendFactor.sourceAlpha => 0x05,
  BlendFactor.oneMinusSourceAlpha => 0x06,
  BlendFactor.destinationColor => 0x07,
  BlendFactor.oneMinusDestinationColor => 0x08,
  BlendFactor.destinationAlpha => 0x09,
  BlendFactor.oneMinusDestinationAlpha => 0x0A,
  BlendFactor.sourceAlphaSaturated => 0x0B,
  BlendFactor.blendColor => 0x0C,
  BlendFactor.oneMinusBlendColor => 0x0D,
  BlendFactor.source1Color => 0x0E,
  BlendFactor.oneMinusSource1Color => 0x0F,
  BlendFactor.source1Alpha => 0x10,
  BlendFactor.oneMinusSource1Alpha => 0x11,
  _ => null,
};

/// `WGPUBlendOperation`.
int wgpuBlendOperation(BlendOperation operation) => switch (operation) {
  BlendOperation.add => 1,
  BlendOperation.subtract => 2,
  BlendOperation.reverseSubtract => 3,
  BlendOperation.min => 4,
  BlendOperation.max => 5,
  _ => throw wgpuRefusal('blend', 'webgpu.h has no blend operation $operation'),
};

/// `WGPUCompareFunction`.
int wgpuCompare(CompareFunction compare) => switch (compare) {
  CompareFunction.never => 1,
  CompareFunction.less => 2,
  CompareFunction.equal => 3,
  CompareFunction.lessEqual => 4,
  CompareFunction.greater => 5,
  CompareFunction.notEqual => 6,
  CompareFunction.greaterEqual => 7,
  CompareFunction.always => 8,
};

/// `WGPUStencilOperation`.
int wgpuStencilOperation(StencilOperation operation) => switch (operation) {
  StencilOperation.keep => 1,
  StencilOperation.zero => 2,
  StencilOperation.setToReferenceValue => 3,
  StencilOperation.invert => 4,
  StencilOperation.incrementClamp => 5,
  StencilOperation.decrementClamp => 6,
  StencilOperation.incrementWrap => 7,
  StencilOperation.decrementWrap => 8,
  _ => throw wgpuRefusal('stencil', 'webgpu.h has no stencil op $operation'),
};

/// `WGPUPrimitiveTopology`.
int wgpuTopology(PrimitiveType type) => switch (type) {
  PrimitiveType.point => 1,
  PrimitiveType.line => 2,
  PrimitiveType.lineStrip => 3,
  PrimitiveType.triangle => 4,
  PrimitiveType.triangleStrip => 5,
  _ => throw wgpuRefusal('topology', 'webgpu.h has no topology for $type'),
};

/// Whether [type] is a strip, which names its index format in the pipeline.
bool wgpuIsStrip(PrimitiveType type) =>
    type == PrimitiveType.triangleStrip || type == PrimitiveType.lineStrip;

/// `WGPUCullMode`.
int wgpuCullMode(CullMode mode) => switch (mode) {
  CullMode.none => 1,
  CullMode.frontFace => 2,
  CullMode.backFace => 3,
  _ => throw wgpuRefusal('cull', 'webgpu.h has no cull mode $mode'),
};

/// `WGPUFrontFace`: counter-clockwise in clip space is `CCW`, as the
/// browser's backend measured.
int wgpuFrontFace(WindingOrder order) => switch (order) {
  WindingOrder.counterClockwise => 1,
  WindingOrder.clockwise => 2,
};

/// `WGPUIndexFormat`.
int wgpuIndexFormat(IndexType type) => switch (type) {
  IndexType.int16 => 1,
  IndexType.int32 => 2,
  _ => throw wgpuRefusal('index', 'webgpu.h has no index format $type'),
};

/// Bytes one index of [type] takes.
int wgpuIndexSize(IndexType type) => type == IndexType.int16 ? 2 : 4;

/// `WGPUVertexFormat` for the formats the engine's layouts name.
int wgpuVertexFormat(VertexFormat format) => switch (format) {
  VertexFormat.float32 => 0x1C,
  VertexFormat.float32x2 => 0x1D,
  VertexFormat.float32x3 => 0x1E,
  VertexFormat.float32x4 => 0x1F,
  VertexFormat.uint32 => 0x20,
  VertexFormat.uint32x2 => 0x21,
  VertexFormat.uint32x3 => 0x22,
  VertexFormat.uint32x4 => 0x23,
  VertexFormat.sint32 => 0x24,
  VertexFormat.sint32x2 => 0x25,
  VertexFormat.sint32x3 => 0x26,
  VertexFormat.sint32x4 => 0x27,
  _ => throw wgpuRefusal('vertex', 'webgpu.h has no vertex format $format'),
};

/// `WGPUVertexStepMode`.
int wgpuStepMode(VertexStepMode mode) =>
    mode == VertexStepMode.instance ? 2 : 1;

/// `WGPUAddressMode`; a border axis is refused by its feature.
int wgpuAddressMode(SamplerAddressMode mode) => switch (mode) {
  SamplerAddressMode.clampToEdge => 1,
  SamplerAddressMode.repeat => 2,
  SamplerAddressMode.mirror => 3,
  // `WGPUNativeAddressMode_ClampToBorder` — since 1.0.0-rc.4, on a
  // device granted the native feature; the device asks before it gets here.
  SamplerAddressMode.clampToBorder => 4,
  _ => throw wgpuRefusal('sampler', 'webgpu.h has no address mode $mode'),
};

/// `WGPUFilterMode`.
int wgpuFilter(MinMagFilter filter) => filter == MinMagFilter.linear ? 2 : 1;

/// `WGPUMipmapFilterMode`.
int wgpuMipFilter(MipFilter filter) => filter == MipFilter.linear ? 2 : 1;

/// `WGPULoadOp` for [action]: "don't care" clears, which cannot leak an
/// earlier frame.
int wgpuLoadOp(LoadAction action) =>
    action == LoadAction.load ? WgpuOp.load : WgpuOp.clear;

/// `WGPUStoreOp` for [action]: a resolve is the attachment's resolve
/// target, and the store says whether the multisampled image is kept.
int wgpuStoreOp(StoreAction action) =>
    action == StoreAction.store ||
        action == StoreAction.storeAndMultisampleResolve
    ? WgpuOp.store
    : WgpuOp.discard;

/// How one texel of [format] reads as red, green, blue and alpha, at a byte
/// offset of the texels it is handed; null for a format with no conversion.
/// A missing channel is nought and a missing alpha one.
List<double> Function(ByteData, int)? wgpuChannelReader(TextureFormat format) {
  double half(ByteData b, int at) =>
      _halfToDouble(b.getUint16(at, Endian.little));
  double single(ByteData b, int at) => b.getFloat32(at, Endian.little);
  double unorm(ByteData b, int at) => b.getUint8(at) / 255;
  return switch (format) {
    TextureFormat.r16g16b16a16Float => (ByteData b, int at) => <double>[
      half(b, at),
      half(b, at + 2),
      half(b, at + 4),
      half(b, at + 6),
    ],
    TextureFormat.r16g16Float => (ByteData b, int at) => <double>[
      half(b, at),
      half(b, at + 2),
      0,
      1,
    ],
    TextureFormat.r16Float => (ByteData b, int at) => <double>[
      half(b, at),
      0,
      0,
      1,
    ],
    TextureFormat.r32g32b32a32Float => (ByteData b, int at) => <double>[
      single(b, at),
      single(b, at + 4),
      single(b, at + 8),
      single(b, at + 12),
    ],
    TextureFormat.r32g32Float => (ByteData b, int at) => <double>[
      single(b, at),
      single(b, at + 4),
      0,
      1,
    ],
    TextureFormat.r32Float => (ByteData b, int at) => <double>[
      single(b, at),
      0,
      0,
      1,
    ],
    // Eleven, eleven and ten bits of unsigned float: five of exponent
    // each, and six, six and five of mantissa.
    TextureFormat.r11g11b10UFloat => (ByteData b, int at) {
      final bits = b.getUint32(at, Endian.little);
      double small(int value, int mantissaBits) {
        final exponent = value >> mantissaBits;
        final mantissa = value & ((1 << mantissaBits) - 1);
        final scale = 1 << mantissaBits;
        if (exponent == 0) return mantissa / scale * math.pow(2, -14);
        if (exponent == 31) return mantissa == 0 ? double.infinity : 0;
        return (1 + mantissa / scale) * math.pow(2, exponent - 15);
      }

      return <double>[
        small(bits & 0x7FF, 6),
        small((bits >> 11) & 0x7FF, 6),
        small((bits >> 22) & 0x3FF, 5),
        1,
      ];
    },
    TextureFormat.r10g10b10a2UNormInt => (ByteData b, int at) {
      final bits = b.getUint32(at, Endian.little);
      return <double>[
        (bits & 0x3FF) / 1023,
        ((bits >> 10) & 0x3FF) / 1023,
        ((bits >> 20) & 0x3FF) / 1023,
        ((bits >> 30) & 0x3) / 3,
      ];
    },
    TextureFormat.r8UNormInt => (ByteData b, int at) => <double>[
      unorm(b, at),
      0,
      0,
      1,
    ],
    TextureFormat.r8g8UNormInt => (ByteData b, int at) => <double>[
      unorm(b, at),
      unorm(b, at + 1),
      0,
      1,
    ],
    _ => null,
  };
}

double _halfToDouble(int bits) {
  final sign = (bits & 0x8000) != 0 ? -1.0 : 1.0;
  final exponent = (bits >> 10) & 0x1F;
  final mantissa = bits & 0x3FF;
  if (exponent == 0) return sign * mantissa * math.pow(2, -24);
  if (exponent == 31) {
    return mantissa == 0 ? sign * double.infinity : double.nan;
  }
  return sign * (1 + mantissa / 1024) * math.pow(2, exponent - 15);
}

/// [count] texels of [format] in [raw] as eight-bit RGBA: each channel
/// clamped to `[0, 1]` and rounded, NaN as nought — what `readback` hands
/// back for a format outside `readbackFormats`, on both wgpu devices.
ByteData wgpuToRgba8(ByteData raw, TextureFormat format, int count) {
  final channels = wgpuChannelReader(format)!;
  final out = Uint8List(count * 4);
  final texel = format.bytesPerTexel;
  for (var i = 0; i < count; i++) {
    final values = channels(raw, i * texel);
    for (var c = 0; c < 4; c++) {
      final v = values[c].isNaN ? 0.0 : values[c].clamp(0.0, 1.0);
      out[i * 4 + c] = (v * 255).round();
    }
  }
  return ByteData.sublistView(out);
}
