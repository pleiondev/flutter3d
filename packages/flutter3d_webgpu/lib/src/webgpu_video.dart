/// A platform image's current picture into a texture on the GPU: what
/// `WebGpuDevice`'s `PlatformTextures<JSObject>` runs.
///
/// The image arrives as a `JSObject`, because every DOM image type erases to
/// it, and is asked what it is before any member of one is read: an object
/// of a kind not in [webgpuPlatformImageKinds] is refused in the HAL's
/// words, not met by a `TypeError` on `videoWidth`. The target checks are
/// the WebGL2 device's, word for word, so one texture is taken or refused
/// alike on both.
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgpu_formats.dart' show webgpuRefusal;
import 'webgpu_interop.dart';
import 'webgpu_types.dart';

/// The kinds of platform image this backend copies.
final Set<PlatformImageKind> webgpuPlatformImageKinds =
    Set<PlatformImageKind>.unmodifiable(<PlatformImageKind>[
      PlatformImageKind.htmlVideoElement,
    ]);

/// Whether [image] is of a kind in [webgpuPlatformImageKinds].
bool webgpuTakesPlatformImage(JSObject image) => webgpuPlatformImageKinds.any(
  (PlatformImageKind kind) => image.instanceOfString(kind.name),
);

/// `HTMLMediaElement.HAVE_CURRENT_DATA`: the element has a frame to show.
const int _haveCurrentData = 2;

/// [image] as the video element it must be, refusing any other object for
/// [call].
web.HTMLVideoElement webgpuVideoOf(JSObject image, String call) {
  if (!webgpuTakesPlatformImage(image)) {
    final kinds = webgpuPlatformImageKinds
        .map((PlatformImageKind kind) => kind.name)
        .join(', ');
    throw webgpuRefusal(
      call,
      'this device copies a $kinds and this image is none of them; read its '
      'pixels back and call createTextureFromPixels or overwriteTexture',
    );
  }
  return image as web.HTMLVideoElement;
}

/// [video]'s size, refusing an element with no frame yet, for [call].
(int, int) webgpuVideoSize(web.HTMLVideoElement video, String call) {
  final width = video.videoWidth;
  final height = video.videoHeight;
  if (width == 0 || height == 0 || video.readyState < _haveCurrentData) {
    throw webgpuRefusal(
      call,
      'the video has no frame yet (readyState ${video.readyState}, '
      '${width}x$height); wait for its loadeddata event',
    );
  }
  return (width, height);
}

/// [image]'s current frame written into [target] where [copy] puts it, with
/// `copyExternalImageToTexture`, top row first: a WebGPU texture keeps its
/// rows from the top whether it was drawn or uploaded, so nothing is turned
/// over.
void webgpuCopyVideo(
  GPUQueue queue,
  TextureHandle target,
  JSObject image, {
  PlatformImageCopy copy = const PlatformImageCopy(),
}) {
  const call = 'overwriteFromPlatformImage';
  final video = webgpuVideoOf(image, call);
  final (width, height) = webgpuVideoSize(video, call);
  final backend = target.backend;
  if (backend is! WebGpuTexture ||
      target.dimension != TextureDimension.d2 ||
      target.format != TextureFormat.r8g8b8a8UNormInt ||
      !target.usage.contains(TextureUsage.copyDestination) ||
      !target.usage.contains(TextureUsage.renderTarget)) {
    throw webgpuRefusal(
      call,
      'the target is not a 2D RGBA8 texture that can be copied and drawn '
      'into (it is ${target.dimension.name} ${target.format.name}, '
      '${target.usage})',
    );
  }
  final level = copy.mipLevel;
  if (level >= target.mipLevelCount ||
      copy.x + width > webgpuLevelSize(target.width, level) ||
      copy.y + height > webgpuLevelSize(target.height, level)) {
    throw webgpuRefusal(
      call,
      'the video\'s ${width}x$height does not fit at (${copy.x}, ${copy.y}) '
      'of level $level of a ${target.width}x${target.height} texture with '
      '${target.mipLevelCount} level(s)',
    );
  }
  queue.copyExternalImageToTexture(
    GPUCopyExternalImageSourceInfo(source: video, flipY: false),
    GPUCopyExternalImageDestInfo(
      texture: backend.texture,
      mipLevel: level,
      origin: GPUOrigin3DDict(x: copy.x, y: copy.y, z: 0),
      premultipliedAlpha: copy.premultipliedAlpha,
    ),
    GPUExtent3DDict(width: width, height: height, depthOrArrayLayers: 1),
  );
}

/// The texels of level [level] of an edge [base] long: halved per level,
/// never below one.
int webgpuLevelSize(int base, int level) {
  final size = level < 31 ? base >> level : 0;
  return size < 1 ? 1 : size;
}
