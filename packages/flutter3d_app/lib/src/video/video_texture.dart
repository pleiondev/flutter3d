/// Video and camera frames as a texture a material samples: [VideoTexture].
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';

import 'video_frame.dart';

/// A texture that shows the latest frame of a video or a camera: a screen
/// in a room, a product on a live feed, a camera's picture on a plane.
///
///     final screen = VideoTexture(device, width: 1280, height: 720);
///     material.albedo = screen.texture;
///     ...
///     // Each frame the camera plugin streams (`startImageStream`):
///     screen.write(VideoFrame.threePlane(
///       luma: VideoPlane(image.planes[0].bytes,
///           rowStride: image.planes[0].bytesPerRow),
///       u: VideoPlane(image.planes[1].bytes,
///           rowStride: image.planes[1].bytesPerRow,
///           pixelStride: image.planes[1].bytesPerPixel!),
///       v: VideoPlane(image.planes[2].bytes,
///           rowStride: image.planes[2].bytesPerRow,
///           pixelStride: image.planes[2].bytesPerPixel!),
///       width: image.width,
///       height: image.height,
///     ));
///
/// **One texture for the whole stream.** It is made once, at [width] ×
/// [height], and every [write] overwrites it in place
/// (`GraphicsDevice.overwriteTexture`), so a material holding [texture]
/// shows each new frame with no rebinding, and nothing is allocated per
/// frame but what the device's own write needs.
///
/// **By copy, converted on the host.** A frame arrives in host memory in
/// the layout its source delivered (RGBA, BGRA, NV12, NV21, I420 with any
/// strides; [VideoFrame]), is converted to RGBA8 here, and uploaded. A
/// two-plane frame is read by its own colour equation ([YuvMatrix]) and
/// range. The cost is a pass over the pixels in Dart and an upload per
/// frame: a 720p camera at 30 frames a second is well within a phone, a 4K
/// video is not. Frames the platform keeps on the GPU, shared without a
/// copy, arrive through `PlatformTextures` in a later minor.
///
/// **Late frames are dropped, not queued.** A [write] asked while the last
/// is still going to the device answers false and does nothing, so a camera
/// streaming faster than the device takes frames shows the newest it can
/// rather than falling further behind.
///
/// **What its texels mean** is [colorSpace], recorded on [texture]
/// (`TextureColorSpace.assign`): sRGB by default, as video is encoded, so
/// a colour slot decodes it; linear for a source that delivers linear
/// light.
///
/// The texture is this object's: [dispose] gives it back to the device.
final class VideoTexture {
  /// A black texture of [width] × [height] on [device], whose texels are
  /// [colorSpace].
  VideoTexture(
    this.device, {
    required this.width,
    required this.height,
    this.colorSpace = TextureColorSpace.srgb,
  }) : _rgba = Uint8List(_checked(width, height) * 4) {
    _texture = TextureColorSpace.assign(
      device.createTextureFromPixels(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(_rgba),
      ),
      colorSpace,
    );
  }

  static int _checked(int width, int height) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError(
        'a VideoTexture is at least 1x1, not ${width}x$height',
      );
    }
    return width * height;
  }

  /// The device the texture is on.
  final GraphicsDevice device;

  /// The frame's width, in pixels; every frame written must be this wide.
  final int width;

  /// The frame's height, in pixels.
  final int height;

  /// What the texels mean to a colour slot.
  final TextureColorSpace colorSpace;

  /// The texture a material samples, the same handle for every frame.
  TextureHandle get texture => _texture;
  late final TextureHandle _texture;

  /// The converted frame, reused for every write.
  final Uint8List _rgba;

  bool _writing = false;
  bool _disposed = false;

  /// How many frames have reached the texture.
  int get framesWritten => _framesWritten;
  int _framesWritten = 0;

  /// How many frames [write] dropped because the one before was still
  /// going to the device.
  int get framesDropped => _framesDropped;
  int _framesDropped = 0;

  /// Converts [frame] and writes it into [texture], visible from the next
  /// pass; answers false, writing nothing, while the previous write is
  /// still going. Throws an [ArgumentError] for a frame of another size,
  /// and a [StateError] once disposed.
  Future<bool> write(VideoFrame frame) async {
    if (_disposed) throw StateError('this VideoTexture was disposed');
    if (frame.width != width || frame.height != height) {
      throw ArgumentError(
        'a ${frame.width}x${frame.height} frame does not fit a '
        '${width}x$height VideoTexture; make one of the new size',
      );
    }
    if (_writing) {
      _framesDropped++;
      return false;
    }
    _writing = true;
    try {
      convertVideoFrame(frame, _rgba);
      await device.overwriteTexture(texture, ByteData.sublistView(_rgba));
      _framesWritten++;
      return true;
    } finally {
      _writing = false;
    }
  }

  /// Gives [texture] back to the device. A material still holding it must
  /// be given another first.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    device.releaseTexture(texture);
  }
}

/// [frame] as RGBA8 into [into], `width × height × 4` bytes, row-major from
/// the top: the conversion [VideoTexture.write] runs, for a caller that
/// uploads the bytes itself.
///
/// Throws an [ArgumentError] when [into] is the wrong size or a plane is
/// too short for the frame its strides describe.
void convertVideoFrame(VideoFrame frame, Uint8List into) {
  final width = frame.width;
  final height = frame.height;
  if (into.length != width * height * 4) {
    throw ArgumentError(
      'a ${width}x$height frame converts into ${width * height * 4} bytes, '
      'not ${into.length}',
    );
  }
  final layout = frame.layout;
  if (identical(layout, VideoLayout.rgba) ||
      identical(layout, VideoLayout.bgra)) {
    _packed(frame, into, swap: identical(layout, VideoLayout.bgra));
    return;
  }
  final planes = frame.planes;
  final luma = planes[0];
  final (
    VideoPlane u,
    int uOffset,
    VideoPlane v,
    int vOffset,
  ) = switch (layout) {
    VideoLayout.nv12 => (planes[1], 0, planes[1], 1),
    VideoLayout.nv21 => (planes[1], 1, planes[1], 0),
    _ => (planes[1], 0, planes[2], 0),
  };
  // A two-plane frame's chroma samples are pairs: two bytes apart unless
  // the plane says otherwise.
  final interleaved = planes.length == 2;
  final uStride = interleaved && u.pixelStride == 1 ? 2 : u.pixelStride;
  final vStride = interleaved && v.pixelStride == 1 ? 2 : v.pixelStride;
  _checkPlane(luma, width, height, 1, 'luma');
  final chromaWidth = (width + 1) >> 1;
  final chromaHeight = (height + 1) >> 1;
  _checkPlane(u, chromaWidth, chromaHeight, uStride, 'U', offset: uOffset);
  _checkPlane(v, chromaWidth, chromaHeight, vStride, 'V', offset: vOffset);

  // Fixed point, sixteen bits of fraction: the equations from the matrix's
  // weights, with the video range's offsets and scales folded in.
  final kr = frame.matrix.kr;
  final kb = frame.matrix.kb;
  final kg = 1.0 - kr - kb;
  final yScale = frame.fullRange ? 1.0 : 255.0 / 219.0;
  final cScale = frame.fullRange ? 1.0 : 255.0 / 224.0;
  final yOffset = frame.fullRange ? 0 : 16;
  int fixed(double value) => (value * 65536.0).round();
  final ky = fixed(yScale);
  final rv = fixed(2.0 * (1.0 - kr) * cScale);
  final bu = fixed(2.0 * (1.0 - kb) * cScale);
  final gu = fixed(2.0 * kb * (1.0 - kb) / kg * cScale);
  final gv = fixed(2.0 * kr * (1.0 - kr) / kg * cScale);

  final yBytes = luma.bytes;
  final uBytes = u.bytes;
  final vBytes = v.bytes;
  var out = 0;
  for (var row = 0; row < height; row++) {
    final yRow = row * luma.rowStride;
    final cRow = row >> 1;
    final uRow = cRow * u.rowStride + uOffset;
    final vRow = cRow * v.rowStride + vOffset;
    for (var column = 0; column < width; column++) {
      final c = column >> 1;
      final y = (yBytes[yRow + column] - yOffset) * ky;
      final cu = uBytes[uRow + c * uStride] - 128;
      final cv = vBytes[vRow + c * vStride] - 128;
      into[out] = _clamp((y + rv * cv + 32768) >> 16);
      into[out + 1] = _clamp((y - gu * cu - gv * cv + 32768) >> 16);
      into[out + 2] = _clamp((y + bu * cu + 32768) >> 16);
      into[out + 3] = 255;
      out += 4;
    }
  }
}

int _clamp(int value) => value < 0 ? 0 : (value > 255 ? 255 : value);

void _packed(VideoFrame frame, Uint8List into, {required bool swap}) {
  final plane = frame.planes.single;
  final width = frame.width;
  _checkPlane(plane, width, frame.height, 4, 'pixel');
  final bytes = plane.bytes;
  var out = 0;
  for (var row = 0; row < frame.height; row++) {
    final start = row * plane.rowStride;
    if (!swap) {
      into.setRange(out, out + width * 4, bytes, start);
      out += width * 4;
      continue;
    }
    for (var at = start; at < start + width * 4; at += 4) {
      into[out] = bytes[at + 2];
      into[out + 1] = bytes[at + 1];
      into[out + 2] = bytes[at];
      into[out + 3] = bytes[at + 3];
      out += 4;
    }
  }
}

/// Throws when [plane] is too short for [rows] rows of [samples] samples
/// [pixelStride] bytes apart, starting [offset] bytes in.
void _checkPlane(
  VideoPlane plane,
  int samples,
  int rows,
  int pixelStride,
  String name, {
  int offset = 0,
}) {
  final needed =
      (rows - 1) * plane.rowStride + offset + (samples - 1) * pixelStride + 1;
  if (plane.bytes.length < needed) {
    throw ArgumentError(
      'the $name plane holds ${plane.bytes.length} bytes; its strides and the '
      'frame size need $needed',
    );
  }
}
