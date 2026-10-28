/// A platform image's current picture into a texture, inside the context:
/// what `WebGlDevice`'s `PlatformTextures<JSObject>` runs.
///
/// The image arrives as a `JSObject`, because every DOM image type erases to
/// it, and is asked what it is before any member of one is read: an object
/// of a kind not in [webglPlatformImageKinds] is refused in the HAL's words,
/// not met by a `TypeError` on `videoWidth`.
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgl_resources.dart';
import 'webgl_types.dart';

/// The kinds of platform image this backend copies.
final Set<PlatformImageKind> webglPlatformImageKinds =
    Set<PlatformImageKind>.unmodifiable(<PlatformImageKind>[
      PlatformImageKind.htmlVideoElement,
    ]);

/// Whether [image] is of a kind in [webglPlatformImageKinds].
bool webglTakesPlatformImage(JSObject image) => webglPlatformImageKinds.any(
  (PlatformImageKind kind) => image.instanceOfString(kind.name),
);

/// `HTMLMediaElement.HAVE_CURRENT_DATA`: the element has a frame to show.
const int _haveCurrentData = 2;

/// [image] as the video element it must be, refusing any other object for
/// [call].
web.HTMLVideoElement webglVideoOf(JSObject image, String call) {
  if (!webglTakesPlatformImage(image)) {
    final kinds = webglPlatformImageKinds
        .map((PlatformImageKind kind) => kind.name)
        .join(', ');
    throw webglRefusal(
      call,
      'this device copies a $kinds and this image is none of them; read its '
      'pixels back and call createTextureFromPixels or overwriteTexture',
    );
  }
  return image as web.HTMLVideoElement;
}

/// [video]'s size, refusing an element with no frame yet, for [call].
(int, int) webglVideoSize(web.HTMLVideoElement video, String call) {
  final width = video.videoWidth;
  final height = video.videoHeight;
  if (width == 0 || height == 0 || video.readyState < _haveCurrentData) {
    throw webglRefusal(
      call,
      'the video has no frame yet (readyState ${video.readyState}, '
      '${width}x$height); wait for its loadeddata event',
    );
  }
  return (width, height);
}

/// [image]'s current frame written into [target] where [copy] puts it, with
/// `texSubImage2D` and no colour conversion, top row first in the
/// picture's terms: a texture a pass drew keeps its rows from the bottom,
/// so for one the frame goes in turned over, at the row that puts its top
/// at [PlatformImageCopy.y] counted from the top.
void webglCopyVideo(
  web.WebGL2RenderingContext gl,
  TextureHandle target,
  JSObject image, {
  PlatformImageCopy copy = const PlatformImageCopy(),
}) {
  const call = 'overwriteFromPlatformImage';
  final video = webglVideoOf(image, call);
  final (width, height) = webglVideoSize(video, call);
  final backend = target.backend;
  final texture = backend is WebGlTexture ? backend.texture : null;
  if (backend is! WebGlTexture ||
      texture == null ||
      target.dimension != TextureDimension.d2 ||
      target.format != TextureFormat.r8g8b8a8UNormInt ||
      !target.usage.contains(TextureUsage.copyDestination) ||
      !target.usage.contains(TextureUsage.renderTarget)) {
    throw webglRefusal(
      call,
      'the target is not a 2D RGBA8 texture that can be copied and drawn '
      'into (it is ${target.dimension.name} ${target.format.name}, '
      '${target.usage}${texture == null ? ', attachment-only' : ''})',
    );
  }
  final level = copy.mipLevel;
  final columns = webglLevelSize(target.width, level);
  final rows = webglLevelSize(target.height, level);
  if (level >= backend.levels ||
      copy.x + width > columns ||
      copy.y + height > rows) {
    throw webglRefusal(
      call,
      'the video\'s ${width}x$height does not fit at (${copy.x}, ${copy.y}) '
      'of level $level of a ${target.width}x${target.height} texture with '
      '${backend.levels} level(s)',
    );
  }
  webglBindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, texture);
  gl
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL,
      backend.rendered ? 1 : 0,
    )
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_PREMULTIPLY_ALPHA_WEBGL,
      copy.premultipliedAlpha ? 1 : 0,
    )
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_COLORSPACE_CONVERSION_WEBGL,
      web.WebGLRenderingContext.NONE,
    )
    ..texSubImage2D(
      web.WebGLRenderingContext.TEXTURE_2D,
      level,
      copy.x,
      backend.rendered ? rows - copy.y - height : copy.y,
      web.WebGLRenderingContext.RGBA.toJS,
      web.WebGLRenderingContext.UNSIGNED_BYTE.toJS,
      video,
    )
    // Put back as every other upload expects them.
    ..pixelStorei(web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL, 0)
    ..pixelStorei(web.WebGLRenderingContext.UNPACK_PREMULTIPLY_ALPHA_WEBGL, 0)
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_COLORSPACE_CONVERSION_WEBGL,
      web.WebGLRenderingContext.BROWSER_DEFAULT_WEBGL,
    );
}

/// The texels of a level [level] of an edge [base] long: halved per level,
/// never below one.
int webglLevelSize(int base, int level) {
  final size = level < 31 ? base >> level : 0;
  return size < 1 ? 1 : size;
}
