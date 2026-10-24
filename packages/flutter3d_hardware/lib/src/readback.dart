/// What `GraphicsDevice.readback` may be asked for, decided in one place.
///
/// **Nothing here may import a graphics API** — `tool/structure.dart` holds it.
///
/// Three backends implement the readback and every one of them has to refuse
/// the same requests for the same reasons: tile memory holds nothing after the
/// pass, a multisampled texture has no pixels to copy until it is resolved, a
/// cube has six pictures and the interface names one, a region past the edge
/// of the texture is a driver error on one backend and a silent short read on
/// another, and a texture that is not eight-bit RGBA has no bytes of the shape
/// the contract promises. Written three times those checks would drift, and
/// the first place they would drift is the message — which is the part a
/// caller reads.
library;

import 'dart:math' as math;

import 'formats.dart';
import 'render_pass_descriptor.dart';
import 'texture.dart';
import 'transfer.dart';

/// The formats a readback hands back as they are: four bytes per pixel, one
/// per channel, which is what `GraphicsDevice.readback` promises.
///
/// **Any other format is refused rather than converted, and the refusal is
/// what keeps three backends answering alike.** Asked for a half-float target
/// — the engine's own HDR colour — WebGL2's `readPixels(RGBA, UNSIGNED_BYTE)`
/// is an `INVALID_OPERATION` that leaves the pack buffer at the zeros it was
/// made with, so the future completes successfully with a black picture;
/// flutter_gpu would convert through `toByteData` and answer with the picture;
/// the software rasteriser would clamp its floats and answer with a third
/// thing. A caller with a float texture reads the whole of it back, which each
/// backend converts on its own path and is allowed to be slow
/// ([readbackConverts]), or draws it into an eight-bit target first, which is
/// what the luminance pass does.
///
/// **Two layouts and not four**, which is the same argument applied a second
/// time. The sRGB twins were in here on the grounds that they are eight bits
/// per channel too, and that is the wrong test: the question is whether three
/// backends hand back the same *bytes*, and for an sRGB texture nothing said
/// they would. flutter_gpu reads through `asImage().toByteData(rawRgba)`,
/// which is entitled to hand back the linear values the encoding stands for;
/// WebGL2's `readPixels` hands back the encoded bytes as they sit; the
/// software rasteriser rounds its own linear floats. Nothing in this
/// repository asked — every readback target the engine declares is
/// `r8g8b8a8UNormInt` — so a format admitted here was a promise no check ever
/// made and no caller ever tested. BGRA stays because it is the default colour
/// format of a backend that has one, and because a swizzle is a layout rather
/// than a conversion: the same four bytes in a different order.
///
/// These are the formats every device reads back, unchanged in 1.x, and
/// `GraphicsDevice.readback` always answers RGBA8. Other formats do not
/// arrive through it: they come with a new member taking a
/// `TextureCopyLocation` and an extent, whose default body refuses, gated
/// by `DeviceFeature.floatReadback` and `DeviceFeature.depthReadback`
/// (reserved since 1.0.0-rc.2).
const Set<TextureFormat> readbackFormats = <TextureFormat>{
  TextureFormat.r8g8b8a8UNormInt,
  TextureFormat.b8g8r8a8UNormInt,
};

/// The sRGB twins of [readbackFormats], refused with a reason of their own.
///
/// A separate message because the caller's next move is different: a caller
/// with a half-float target has to draw it into an eight-bit one, and a caller
/// with an sRGB target has to decide which bytes it wants (the encoded ones or
/// the linear values) and draw into a `UNormInt` target that holds them; the HAL has no texture views to reinterpret one in place — a
/// different mistake and a different fix, which the one message could not
/// say.
const Set<TextureFormat> _srgbReadbackFormats = <TextureFormat>{
  TextureFormat.r8g8b8a8UNormIntSRGB,
  TextureFormat.b8g8r8a8UNormIntSRGB,
};

/// Whether a readback of [texture] — the whole of it when [region] is null —
/// goes through the backend's converting path rather than copying the bytes
/// as they are: a whole texture in a format outside [readbackFormats], the
/// engine's half-float colour among them. Never an sRGB twin, whole or not:
/// [readbackRegionOf] refuses those with their own reason, and a whole one
/// answered true here was converted instead of refused.
///
/// A backend asks this first, converts when it is true and calls
/// [readbackRegionOf] when it is not, so which requests convert is the
/// interface's decision and not whichever backend happened to be running.
bool readbackConverts(TextureHandle texture, {ScreenRect? region}) =>
    region == null &&
    !readbackFormats.contains(texture.format) &&
    !_srgbReadbackFormats.contains(texture.format) &&
    texture.storageMode != StorageMode.deviceTransient &&
    texture.sampleCount == 1 &&
    texture.type == TextureType.texture2D;

/// The region a readback of [texture] will copy, or an [ArgumentError] saying
/// why there is none.
///
/// Null [region] means the whole texture. A backend calls this first and then
/// copies exactly what comes back, so the refusal is the interface's rather
/// than a property of whichever backend happened to be running.
ScreenRect readbackRegionOf(TextureHandle texture, ScreenRect? region) {
  _checkReadable(texture);
  if (texture.type != TextureType.texture2D) {
    throw ArgumentError.value(
      texture,
      'texture',
      'is a ${texture.type.name}, and a readback reads one picture. Only a '
          'texture2D can be read back',
    );
  }
  final resolved = region ?? ScreenRect.of(texture);
  if (resolved.width <= 0 ||
      resolved.height <= 0 ||
      resolved.x < 0 ||
      resolved.y < 0 ||
      resolved.x + resolved.width > texture.width ||
      resolved.y + resolved.height > texture.height) {
    throw ArgumentError.value(
      resolved,
      'region',
      'does not lie inside the ${texture.width}x${texture.height} texture',
    );
  }
  return resolved;
}

/// The float colour formats `GraphicsDevice.readbackLevel` reads as their
/// own texels where a device has `DeviceFeature.floatReadback`, and refuses
/// by that feature where it does not — since 1.0.0-rc.3.
const Set<TextureFormat> floatReadbackFormats = <TextureFormat>{
  TextureFormat.r16Float,
  TextureFormat.r16g16Float,
  TextureFormat.r16g16b16a16Float,
  TextureFormat.r32Float,
  TextureFormat.r32g32Float,
  TextureFormat.r32g32b32a32Float,
  TextureFormat.r11g11b10UFloat,
};

/// Throws an [ArgumentError] when `GraphicsDevice.readbackLevel` cannot read
/// a [width] × [height] box from [source] at all — since 1.0.0-rc.3.
///
/// What [readbackRegionOf] refuses, for the same reasons and in the same
/// words (an sRGB twin, a format outside [readbackFormats], a transient or
/// multisampled texture), and a level, a layer or a box the texture does
/// not have. A cube's faces and an array's layers are layers here; a 3D
/// texture's slices are too. The features a format needs are asked before
/// this, by the caller: a float format refused here is one the device
/// already said it reads.
void checkReadbackLevel(
  TextureCopyLocation source, {
  required int width,
  required int height,
  Set<TextureFormat> alsoReads = const <TextureFormat>{},
}) {
  final texture = source.texture;
  if (!alsoReads.contains(texture.format)) _checkReadable(texture);
  if (source.mipLevel < 0 || source.mipLevel >= texture.mipLevelCount) {
    throw ArgumentError.value(
      source.mipLevel,
      'mipLevel',
      'is not one of the ${texture.mipLevelCount} levels of the texture',
    );
  }
  if (source.z < 0 || source.z >= texture.depthOrArrayLayers) {
    throw ArgumentError.value(
      source.z,
      'z',
      'is not one of the ${texture.depthOrArrayLayers} layers of the texture',
    );
  }
  final levelWidth = math.max(1, texture.width >> source.mipLevel);
  final levelHeight = math.max(1, texture.height >> source.mipLevel);
  if (width <= 0 ||
      height <= 0 ||
      source.x < 0 ||
      source.y < 0 ||
      source.x + width > levelWidth ||
      source.y + height > levelHeight) {
    throw ArgumentError.value(
      '$width x $height from (${source.x}, ${source.y})',
      'extent',
      'does not lie inside level ${source.mipLevel}, '
          '${levelWidth}x$levelHeight',
    );
  }
}

/// What every readback refuses whatever it names: a format with no bytes
/// of the promised shape, tile memory, an unresolved multisampled texture.
void _checkReadable(TextureHandle texture) {
  if (_srgbReadbackFormats.contains(texture.format)) {
    throw ArgumentError.value(
      texture,
      'texture',
      'is ${texture.format.name}, and a readback of an sRGB texture is not '
          'the same bytes on every backend: one hands back what is stored and '
          'another is entitled to decode it to linear on the way out. Draw '
          'it into an r8g8b8a8UNormInt or b8g8r8a8UNormInt target holding '
          'the bytes you want, and read that back',
    );
  }
  if (!readbackFormats.contains(texture.format)) {
    throw ArgumentError.value(
      texture,
      'texture',
      'is ${texture.format.name}, and a readback of a region hands back '
          'eight-bit RGBA as it is stored: a region of a float target is an '
          'error that leaves zeros on one backend and a conversion on another, '
          'and those are not the same answer. Read back the whole texture, '
          'which is converted, or draw this one into an r8g8b8a8UNormInt '
          'target first',
    );
  }
  if (texture.storageMode == StorageMode.deviceTransient) {
    throw ArgumentError.value(
      texture,
      'texture',
      'lives in tile memory (deviceTransient), which holds nothing once the '
          'pass that wrote it has ended. Read back a devicePrivate or '
          'hostVisible texture',
    );
  }
  if (texture.sampleCount != 1) {
    throw ArgumentError.value(
      texture,
      'texture',
      'is multisampled (x${texture.sampleCount}) and has no pixels to copy '
          'until a pass resolves it. Read back the resolve target',
    );
  }
}
