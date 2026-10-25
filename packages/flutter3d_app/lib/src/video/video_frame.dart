import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

/// One row-major plane of a frame: its bytes, how far apart its rows are and
/// how far apart its samples are within a row.
///
/// **What a camera hands over, as it hands it.** Android's
/// `YUV_420_888` planes carry a row stride wider than the picture and, for
/// chroma, a pixel stride of two; iOS's BGRA buffer pads its rows. Neither
/// is copied to be tidied before it reaches `VideoTexture`.
@immutable
final class VideoPlane {
  /// [bytes] whose rows start [rowStride] bytes apart and whose samples
  /// are [pixelStride] bytes apart within a row.
  const VideoPlane(this.bytes, {required this.rowStride, this.pixelStride = 1});

  /// The plane's bytes, from the first sample of the first row.
  final Uint8List bytes;

  /// Bytes from the start of one row to the start of the next.
  final int rowStride;

  /// Bytes from one sample to the next within a row: 1 for a plane of its
  /// own, 2 for one channel of an interleaved chroma plane.
  final int pixelStride;
}

/// Which colour equation turns a frame's luma and chroma into red, green and
/// blue: the standard the video was mastered in.
///
/// **An open set**, a final class with const instances, so a standard added
/// in a minor breaks nobody's `switch`.
@immutable
final class YuvMatrix {
  const YuvMatrix._(this.name, this.kr, this.kb);

  /// Standard definition (BT.601): most camera streams and older video.
  static const YuvMatrix bt601 = YuvMatrix._('bt601', 0.299, 0.114);

  /// High definition (BT.709): what an HD or a phone's recorded video is.
  static const YuvMatrix bt709 = YuvMatrix._('bt709', 0.2126, 0.0722);

  /// Ultra high definition (BT.2020).
  static const YuvMatrix bt2020 = YuvMatrix._('bt2020', 0.2627, 0.0593);

  /// Every value this version names, in declaration order; a later
  /// version appends.
  static const List<YuvMatrix> values = <YuvMatrix>[bt601, bt709, bt2020];

  /// The value called [name], or null for a name this version does not
  /// know.
  static YuvMatrix? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The name it is written down as.
  final String name;

  /// Red's weight in luma.
  final double kr;

  /// Blue's weight in luma.
  final double kb;

  @override
  String toString() => 'YuvMatrix.$name';
}

/// One frame of video or of a camera, in host memory, in the layout its
/// source delivered it: what a `VideoTexture` is written with.
///
/// **Four layouts**: [VideoFrame.rgba] and [VideoFrame.bgra] (an iOS camera,
/// a decoded still), [VideoFrame.twoPlane] (NV12 and NV21: a luma plane and
/// one interleaved chroma plane at half size, what Android's and most
/// decoders' output is) and [VideoFrame.threePlane] (I420, and Android's
/// `YUV_420_888` with its own strides).
@immutable
final class VideoFrame {
  /// Red, green, blue, alpha bytes, [rowStride] bytes a row (four a pixel
  /// when not given).
  VideoFrame.rgba(
    Uint8List pixels, {
    required this.width,
    required this.height,
    int? rowStride,
  }) : layout = VideoLayout.rgba,
       planes = <VideoPlane>[
         VideoPlane(pixels, rowStride: rowStride ?? width * 4, pixelStride: 4),
       ],
       matrix = YuvMatrix.bt601,
       fullRange = false;

  /// Blue, green, red, alpha bytes, as an iOS camera's `bgra8888` stream
  /// hands them, [rowStride] bytes a row.
  VideoFrame.bgra(
    Uint8List pixels, {
    required this.width,
    required this.height,
    int? rowStride,
  }) : layout = VideoLayout.bgra,
       planes = <VideoPlane>[
         VideoPlane(pixels, rowStride: rowStride ?? width * 4, pixelStride: 4),
       ],
       matrix = YuvMatrix.bt601,
       fullRange = false;

  /// A full-size [luma] plane and a half-size [chroma] plane of interleaved
  /// pairs — U then V (NV12), or V then U when [vFirst] (NV21) — read by
  /// [matrix], in the video range (16–235) unless [fullRange].
  VideoFrame.twoPlane({
    required VideoPlane luma,
    required VideoPlane chroma,
    required this.width,
    required this.height,
    bool vFirst = false,
    this.matrix = YuvMatrix.bt601,
    this.fullRange = false,
  }) : layout = vFirst ? VideoLayout.nv21 : VideoLayout.nv12,
       planes = <VideoPlane>[luma, chroma];

  /// A full-size [luma] plane and half-size [u] and [v] planes, each with
  /// its own strides: I420, or Android's `YUV_420_888` as the camera plugin
  /// hands its three planes over. Read by [matrix], in the video range
  /// unless [fullRange].
  VideoFrame.threePlane({
    required VideoPlane luma,
    required VideoPlane u,
    required VideoPlane v,
    required this.width,
    required this.height,
    this.matrix = YuvMatrix.bt601,
    this.fullRange = false,
  }) : layout = VideoLayout.i420,
       planes = <VideoPlane>[luma, u, v];

  /// The picture's width, in pixels.
  final int width;

  /// The picture's height, in pixels.
  final int height;

  /// How [planes] hold the picture.
  final VideoLayout layout;

  /// The planes, in the order [layout] names them.
  final List<VideoPlane> planes;

  /// The colour equation a YUV frame is read by; unused for RGB.
  final YuvMatrix matrix;

  /// Whether a YUV frame's luma runs 0–255 rather than the video range's
  /// 16–235.
  final bool fullRange;
}

/// How a [VideoFrame]'s planes hold its picture.
///
/// **An open set**, as [YuvMatrix] is: a layout a minor adds (10-bit P010,
/// a 4:2:2 stream) breaks nobody's `switch`.
@immutable
final class VideoLayout {
  const VideoLayout._(this.name);

  /// One plane of red, green, blue, alpha.
  static const VideoLayout rgba = VideoLayout._('rgba');

  /// One plane of blue, green, red, alpha.
  static const VideoLayout bgra = VideoLayout._('bgra');

  /// Luma, then interleaved U and V at half size.
  static const VideoLayout nv12 = VideoLayout._('nv12');

  /// Luma, then interleaved V and U at half size.
  static const VideoLayout nv21 = VideoLayout._('nv21');

  /// Luma, then U, then V, each at half size.
  static const VideoLayout i420 = VideoLayout._('i420');

  /// Every value this version names, in declaration order; a later
  /// version appends.
  static const List<VideoLayout> values = <VideoLayout>[
    rgba,
    bgra,
    nv12,
    nv21,
    i420,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static VideoLayout? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The name it is written down as.
  final String name;

  @override
  String toString() => 'VideoLayout.$name';
}
