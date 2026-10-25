/// A `<video>` element's current frame into a texture, inside the context:
/// what `WebGlDevice`'s `PlatformTextures<web.HTMLVideoElement>` runs.
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgl_resources.dart';
import 'webgl_types.dart';

/// `HTMLMediaElement.HAVE_CURRENT_DATA`: the element has a frame to show.
const int _haveCurrentData = 2;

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

/// [video]'s current frame written into level zero of [target] with
/// `texSubImage2D`, straight alpha and no colour conversion, top row first
/// in the picture's terms: a texture a pass drew keeps its rows from the
/// bottom, so for one the frame goes in turned over.
void webglCopyVideo(
  web.WebGL2RenderingContext gl,
  TextureHandle target,
  web.HTMLVideoElement video,
) {
  final (width, height) = webglVideoSize(video, 'overwriteFromPlatformImage');
  final backend = target.backend as WebGlTexture;
  final texture = backend.texture;
  if (texture == null ||
      target.format != TextureFormat.r8g8b8a8UNormInt ||
      target.width != width ||
      target.height != height) {
    throw webglRefusal(
      'overwriteFromPlatformImage',
      'the target is not an RGBA8 texture of the video\'s ${width}x$height '
          '(it is ${target.width}x${target.height} ${target.format.name}'
          '${texture == null ? ', attachment-only' : ''})',
    );
  }
  webglBindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, texture);
  gl
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL,
      backend.rendered ? 1 : 0,
    )
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_COLORSPACE_CONVERSION_WEBGL,
      web.WebGLRenderingContext.NONE,
    )
    ..texSubImage2D(
      web.WebGLRenderingContext.TEXTURE_2D,
      0,
      0,
      0,
      web.WebGLRenderingContext.RGBA.toJS,
      web.WebGLRenderingContext.UNSIGNED_BYTE.toJS,
      video,
    )
    // Put back as every other upload expects them.
    ..pixelStorei(web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL, 0)
    ..pixelStorei(
      web.WebGLRenderingContext.UNPACK_COLORSPACE_CONVERSION_WEBGL,
      web.WebGLRenderingContext.BROWSER_DEFAULT_WEBGL,
    );
}
