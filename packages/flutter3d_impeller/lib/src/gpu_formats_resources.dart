/// Storage modes, texture types and pixel formats: the engine's vocabulary for
/// what a texture *is*, translated to and from flutter_gpu's.
///
/// See the library comment on `gpu_formats.dart` for the two rules every
/// mapping here is held to, and for why a reverse mapping exists for these and
/// not for pass and pipeline state.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_refusal.dart' show impellerRefusal;

/// Maps the engine's [StorageMode] to its `package:flutter_gpu` equivalent.
extension StorageModeToGpu on StorageMode {
  /// Returns flutter_gpu's storage mode of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.StorageMode toGpu() => switch (this) {
    StorageMode.hostVisible => gpu.StorageMode.hostVisible,
    StorageMode.devicePrivate => gpu.StorageMode.devicePrivate,
    StorageMode.deviceTransient => gpu.StorageMode.deviceTransient,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no storage mode for $this',
    ),
  };
}

/// Maps `package:flutter_gpu`'s storage mode back to the engine's
/// [StorageMode].
extension StorageModeFromGpu on gpu.StorageMode {
  /// Returns the engine's storage mode of the same name; every value has one.
  StorageMode toEngine() => switch (this) {
    gpu.StorageMode.hostVisible => StorageMode.hostVisible,
    gpu.StorageMode.devicePrivate => StorageMode.devicePrivate,
    gpu.StorageMode.deviceTransient => StorageMode.deviceTransient,
  };
}

/// Maps the engine's [TextureType] to its `package:flutter_gpu` equivalent —
/// one-way, unlike its neighbours: [TextureHandle] carries the engine's type,
/// so nothing ever reads one back off a device.
extension TextureTypeToGpu on TextureType {
  /// Returns flutter_gpu's texture type of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.TextureType toGpu() => switch (this) {
    TextureType.texture2D => gpu.TextureType.texture2D,
    TextureType.texture2DMultisample => gpu.TextureType.texture2DMultisample,
    TextureType.textureCube => gpu.TextureType.textureCube,
    TextureType.textureExternalOES => gpu.TextureType.textureExternalOES,
    TextureType.texture2DArray => gpu.TextureType.texture2DArray,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no texture type for $this',
    ),
  };
}

/// Maps the engine's [TextureFormat] to `package:flutter_gpu`'s
/// `PixelFormat` — same values, different name on that side.
extension TextureFormatToGpu on TextureFormat {
  /// Returns flutter_gpu's pixel format of the same name. Throws
  /// [unmirroredFormat]'s refusal for an extended format flutter_gpu has no
  /// `PixelFormat` for, and a [DeviceResourceException] for any other value it
  /// lacks.
  gpu.PixelFormat toGpu() => switch (this) {
    TextureFormat.unknown => gpu.PixelFormat.unknown,
    TextureFormat.a8UNormInt => gpu.PixelFormat.a8UNormInt,
    TextureFormat.r8UNormInt => gpu.PixelFormat.r8UNormInt,
    TextureFormat.r8g8UNormInt => gpu.PixelFormat.r8g8UNormInt,
    TextureFormat.r8g8b8a8UNormInt => gpu.PixelFormat.r8g8b8a8UNormInt,
    TextureFormat.r8g8b8a8UNormIntSRGB => gpu.PixelFormat.r8g8b8a8UNormIntSRGB,
    TextureFormat.b8g8r8a8UNormInt => gpu.PixelFormat.b8g8r8a8UNormInt,
    TextureFormat.b8g8r8a8UNormIntSRGB => gpu.PixelFormat.b8g8r8a8UNormIntSRGB,
    TextureFormat.r32g32b32a32Float => gpu.PixelFormat.r32g32b32a32Float,
    TextureFormat.r16g16b16a16Float => gpu.PixelFormat.r16g16b16a16Float,
    TextureFormat.r32Float => gpu.PixelFormat.r32Float,
    TextureFormat.s8UInt => gpu.PixelFormat.s8UInt,
    TextureFormat.d24UnormS8Uint => gpu.PixelFormat.d24UnormS8Uint,
    TextureFormat.d32FloatS8UInt => gpu.PixelFormat.d32FloatS8UInt,
    TextureFormat.bc1RGBAUNormInt => gpu.PixelFormat.bc1RGBAUNormInt,
    TextureFormat.bc1RGBAUNormIntSRGB => gpu.PixelFormat.bc1RGBAUNormIntSRGB,
    TextureFormat.bc3RGBAUNormInt => gpu.PixelFormat.bc3RGBAUNormInt,
    TextureFormat.bc3RGBAUNormIntSRGB => gpu.PixelFormat.bc3RGBAUNormIntSRGB,
    TextureFormat.bc5RGUNormInt => gpu.PixelFormat.bc5RGUNormInt,
    TextureFormat.bc7RGBAUNormInt => gpu.PixelFormat.bc7RGBAUNormInt,
    TextureFormat.bc7RGBAUNormIntSRGB => gpu.PixelFormat.bc7RGBAUNormIntSRGB,
    TextureFormat.etc2RGB8UNormInt => gpu.PixelFormat.etc2RGB8UNormInt,
    TextureFormat.etc2RGB8UNormIntSRGB => gpu.PixelFormat.etc2RGB8UNormIntSRGB,
    TextureFormat.etc2RGBA8UNormInt => gpu.PixelFormat.etc2RGBA8UNormInt,
    TextureFormat.etc2RGBA8UNormIntSRGB =>
      gpu.PixelFormat.etc2RGBA8UNormIntSRGB,
    TextureFormat.astc4x4LDR => gpu.PixelFormat.astc4x4LDR,
    TextureFormat.astc4x4LDRSRGB => gpu.PixelFormat.astc4x4LDRSRGB,
    TextureFormat.astc8x8LDR => gpu.PixelFormat.astc8x8LDR,
    TextureFormat.astc8x8LDRSRGB => gpu.PixelFormat.astc8x8LDRSRGB,
    TextureFormat.astc4x4HDR => gpu.PixelFormat.astc4x4HDR,
    TextureFormat.astc8x8HDR => gpu.PixelFormat.astc8x8HDR,
    // TODO(impeller): flutter_gpu's PixelFormat has none of these nineteen —
    // they arrive when it gains the matching values (its `formats.dart` is
    // the enum to watch), and each is then one more line above.
    TextureFormat.r8g8b8a8SNormInt ||
    TextureFormat.r8g8b8a8UInt ||
    TextureFormat.r8g8b8a8SInt ||
    TextureFormat.r16Float ||
    TextureFormat.r16g16Float ||
    TextureFormat.r16g16b16a16UInt ||
    TextureFormat.r16g16b16a16SInt ||
    TextureFormat.r32UInt ||
    TextureFormat.r32SInt ||
    TextureFormat.r32g32Float ||
    TextureFormat.r32g32UInt ||
    TextureFormat.r32g32SInt ||
    TextureFormat.r32g32b32a32UInt ||
    TextureFormat.r32g32b32a32SInt ||
    TextureFormat.r10g10b10a2UNormInt ||
    TextureFormat.r11g11b10UFloat ||
    TextureFormat.r9g9b9e5UFloat ||
    TextureFormat.d16UNormInt ||
    TextureFormat.d32Float => throw unmirroredFormat(this),
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no pixel format for $this',
    ),
  };
}

/// The refusal for a [TextureFormat] flutter_gpu has no `PixelFormat` for —
/// `extendedTextureFormats`. Named, so that the message says which one, and
/// thrown before anything is allocated: `textureFormatSupport` answers
/// [TextureFormatSupport.none] for every one of them, so a caller that asked
/// first never gets here.
DeviceResourceException unmirroredFormat(TextureFormat format) =>
    impellerRefusal(
      'createTexture',
      'TextureFormat.${format.name} has no flutter_gpu PixelFormat. '
          'textureFormatSupport answers none for it on this backend; ask '
          'before allocating.',
    );

/// Maps `package:flutter_gpu`'s `PixelFormat` back to the engine's
/// [TextureFormat].
extension TextureFormatFromGpu on gpu.PixelFormat {
  /// Returns the engine's texture format of the same name; every value has one.
  TextureFormat toEngine() => switch (this) {
    gpu.PixelFormat.unknown => TextureFormat.unknown,
    gpu.PixelFormat.a8UNormInt => TextureFormat.a8UNormInt,
    gpu.PixelFormat.r8UNormInt => TextureFormat.r8UNormInt,
    gpu.PixelFormat.r8g8UNormInt => TextureFormat.r8g8UNormInt,
    gpu.PixelFormat.r8g8b8a8UNormInt => TextureFormat.r8g8b8a8UNormInt,
    gpu.PixelFormat.r8g8b8a8UNormIntSRGB => TextureFormat.r8g8b8a8UNormIntSRGB,
    gpu.PixelFormat.b8g8r8a8UNormInt => TextureFormat.b8g8r8a8UNormInt,
    gpu.PixelFormat.b8g8r8a8UNormIntSRGB => TextureFormat.b8g8r8a8UNormIntSRGB,
    gpu.PixelFormat.r32g32b32a32Float => TextureFormat.r32g32b32a32Float,
    gpu.PixelFormat.r16g16b16a16Float => TextureFormat.r16g16b16a16Float,
    gpu.PixelFormat.r32Float => TextureFormat.r32Float,
    gpu.PixelFormat.s8UInt => TextureFormat.s8UInt,
    gpu.PixelFormat.d24UnormS8Uint => TextureFormat.d24UnormS8Uint,
    gpu.PixelFormat.d32FloatS8UInt => TextureFormat.d32FloatS8UInt,
    gpu.PixelFormat.bc1RGBAUNormInt => TextureFormat.bc1RGBAUNormInt,
    gpu.PixelFormat.bc1RGBAUNormIntSRGB => TextureFormat.bc1RGBAUNormIntSRGB,
    gpu.PixelFormat.bc3RGBAUNormInt => TextureFormat.bc3RGBAUNormInt,
    gpu.PixelFormat.bc3RGBAUNormIntSRGB => TextureFormat.bc3RGBAUNormIntSRGB,
    gpu.PixelFormat.bc5RGUNormInt => TextureFormat.bc5RGUNormInt,
    gpu.PixelFormat.bc7RGBAUNormInt => TextureFormat.bc7RGBAUNormInt,
    gpu.PixelFormat.bc7RGBAUNormIntSRGB => TextureFormat.bc7RGBAUNormIntSRGB,
    gpu.PixelFormat.etc2RGB8UNormInt => TextureFormat.etc2RGB8UNormInt,
    gpu.PixelFormat.etc2RGB8UNormIntSRGB => TextureFormat.etc2RGB8UNormIntSRGB,
    gpu.PixelFormat.etc2RGBA8UNormInt => TextureFormat.etc2RGBA8UNormInt,
    gpu.PixelFormat.etc2RGBA8UNormIntSRGB =>
      TextureFormat.etc2RGBA8UNormIntSRGB,
    gpu.PixelFormat.astc4x4LDR => TextureFormat.astc4x4LDR,
    gpu.PixelFormat.astc4x4LDRSRGB => TextureFormat.astc4x4LDRSRGB,
    gpu.PixelFormat.astc8x8LDR => TextureFormat.astc8x8LDR,
    gpu.PixelFormat.astc8x8LDRSRGB => TextureFormat.astc8x8LDRSRGB,
    gpu.PixelFormat.astc4x4HDR => TextureFormat.astc4x4HDR,
    gpu.PixelFormat.astc8x8HDR => TextureFormat.astc8x8HDR,
  };
}
