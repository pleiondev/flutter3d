/// Video and camera frames as a texture a material samples: [VideoTexture].
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show PlatformTextures;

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
/// video is not. A browser's `<video>` element is copied on the GPU
/// instead, through [writePlatformImage]; frames a native platform keeps
/// on the GPU, shared without a copy, arrive through `PlatformTextures` in
/// a later minor.
///
/// **Or converted on the GPU, given a [renderer].** A YUV frame's planes
/// are then uploaded as they are, the luma as a one-channel texture and the
/// chroma as a two-channel one at half size (a three-plane frame's U and V
/// interleaved into it on the way), and the renderer's `VideoPlanes` stage
/// draws them into [texture] by the same equation the host conversion
/// uses: the Dart pass over every pixel becomes a copy of the planes' rows.
/// It needs a device that writes textures in their own format
/// (`DeviceFeature.textureWrites`) and samples the two plane formats, and
/// a renderer whose bundle holds the stage; elsewhere frames are converted
/// on the host as before. [convertsOnGpu] says which. RGBA and BGRA frames
/// are copied either way.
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
  /// [colorSpace]; YUV frames converted on the GPU through [renderer] where
  /// the device can, on the host otherwise.
  VideoTexture(
    this.device, {
    required this.width,
    required this.height,
    this.colorSpace = TextureColorSpace.srgb,
    Renderer? renderer,
  }) : _rgba = Uint8List(_checked(width, height) * 4),
       _planesStage = _gpuStage(device, renderer),
       _renderer = renderer {
    _texture = TextureColorSpace.assign(
      // One a pass can draw into and a copy can land in wherever the
      // device makes such textures: the GPU conversion draws into it, and a
      // platform image is copied into it.
      !device.features.has(DeviceFeature.textureWrites)
          ? device.createTextureFromPixels(
              width: width,
              height: height,
              format: TextureFormat.r8g8b8a8UNormInt,
              pixels: ByteData.sublistView(_rgba),
            )
          : _drawable(device, width, height, _rgba),
      colorSpace,
    );
  }

  /// An RGBA8 texture a pass draws into, cleared to [black] as the
  /// uploaded one starts.
  static TextureHandle _drawable(
    GraphicsDevice device,
    int width,
    int height,
    Uint8List black,
  ) {
    final created = device.createTexture(
      TextureDescriptor(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
        label: 'VideoTexture',
      ),
    );
    unawaited(device.overwriteTexture(created, ByteData.sublistView(black)));
    return created;
  }

  /// [renderer]'s `VideoPlanes` stage, when [device] can feed it: it writes
  /// textures in their own format, samples one- and two-channel eight-bit
  /// textures and draws into an RGBA8 one; null otherwise.
  static ShaderHandle? _gpuStage(GraphicsDevice device, Renderer? renderer) {
    if (renderer == null ||
        !identical(renderer.device, device) ||
        !device.features.has(DeviceFeature.textureWrites) ||
        !device.textureFormatSupport(TextureFormat.r8UNormInt).sampled ||
        !device.textureFormatSupport(TextureFormat.r8g8UNormInt).sampled ||
        !device
            .textureFormatSupport(TextureFormat.r8g8b8a8UNormInt)
            .renderable) {
      return null;
    }
    return renderer.shaders['VideoPlanes'];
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

  /// The stage YUV frames are drawn through, or null where they are
  /// converted on the host.
  final ShaderHandle? _planesStage;
  final Renderer? _renderer;

  /// The luma and chroma planes, made at the first YUV frame drawn on the
  /// GPU, and the rows they are packed into when the frame's strides are
  /// not the textures' own.
  TextureHandle? _luma;
  TextureHandle? _chroma;
  Uint8List? _lumaRows;
  Uint8List? _chromaRows;

  /// `VideoPlanesInfo`, the stage's block: three rows of the colour
  /// equation and a switch for NV21's order.
  final Map<String, Float32List> _planesInfo = <String, Float32List>{
    'red': Float32List(4),
    'green': Float32List(4),
    'blue': Float32List(4),
    'params': Float32List(4),
  };

  /// Whether YUV frames are converted on the GPU rather than on the host.
  bool get convertsOnGpu => _planesStage != null;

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
      final stage = _planesStage;
      final layout = frame.layout;
      if (stage != null &&
          !identical(layout, VideoLayout.rgba) &&
          !identical(layout, VideoLayout.bgra)) {
        _drawPlanes(frame, stage);
      } else {
        convertVideoFrame(frame, _rgba);
        await device.overwriteTexture(texture, ByteData.sublistView(_rgba));
      }
      _framesWritten++;
      return true;
    } finally {
      _writing = false;
    }
  }

  /// [frame]'s planes written as they are into the plane textures, and
  /// drawn into [texture] through [stage].
  void _drawPlanes(VideoFrame frame, ShaderHandle stage) {
    final planes = frame.planes;
    final chromaWidth = (width + 1) >> 1;
    final chromaHeight = (height + 1) >> 1;
    final luma = planes[0];
    _checkPlane(luma, width, height, 1, 'luma');
    final lumaTexture = _luma ??= _planeTexture(
      width,
      height,
      TextureFormat.r8UNormInt,
    );
    final chromaTexture = _chroma ??= _planeTexture(
      chromaWidth,
      chromaHeight,
      TextureFormat.r8g8UNormInt,
    );

    // The luma as tight rows: the plane itself when its rows are.
    final lumaBytes = luma.rowStride == width
        ? Uint8List.sublistView(luma.bytes, 0, width * height)
        : _packRows(
            luma,
            _lumaRows ??= Uint8List(width * height),
            width,
            height,
          );

    // The chroma as tight pairs: NV12's and NV21's own plane when its rows
    // are tight, otherwise gathered by the strides, U and V interleaved for
    // a three-plane frame.
    final pairs = _chromaRows ??= Uint8List(chromaWidth * chromaHeight * 2);
    final Uint8List chromaBytes;
    if (planes.length == 2) {
      final chroma = planes[1];
      final stride = chroma.pixelStride == 1 ? 2 : chroma.pixelStride;
      _checkPlane(chroma, chromaWidth, chromaHeight, stride, 'chroma');
      chromaBytes = stride == 2 && chroma.rowStride == chromaWidth * 2
          ? Uint8List.sublistView(chroma.bytes, 0, pairs.length)
          : _gather(chroma, 0, chroma, 1, stride, stride, pairs, chromaWidth);
    } else {
      final (u, v) = (planes[1], planes[2]);
      _checkPlane(u, chromaWidth, chromaHeight, u.pixelStride, 'U');
      _checkPlane(v, chromaWidth, chromaHeight, v.pixelStride, 'V');
      chromaBytes = _gather(
        u,
        0,
        v,
        0,
        u.pixelStride,
        v.pixelStride,
        pairs,
        chromaWidth,
      );
    }
    device
      ..writeTexture(lumaTexture, ByteData.sublistView(lumaBytes))
      ..writeTexture(chromaTexture, ByteData.sublistView(chromaBytes));

    _fillPlanesInfo(frame);
    _renderer!.drawFullscreen(
      FullscreenDraw(
        target: texture,
        fragment: stage,
        textures: <String, TextureHandle>{
          'luma_texture': lumaTexture,
          'chroma_texture': chromaTexture,
        },
        uniforms: <String, Map<String, Float32List>>{
          'VideoPlanesInfo': _planesInfo,
        },
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
  }

  TextureHandle _planeTexture(int w, int h, TextureFormat format) =>
      device.createTexture(
        TextureDescriptor(
          width: w,
          height: h,
          format: format,
          usage: TextureUsage.sampled | TextureUsage.copyDestination,
          label: 'VideoTexture plane',
        ),
      );

  /// The rows of the affine matrix the stage reads, from [frame]'s
  /// equation and range, in texel units (nought to one): the host
  /// conversion's numbers, offsets folded in.
  void _fillPlanesInfo(VideoFrame frame) {
    final kr = frame.matrix.kr;
    final kb = frame.matrix.kb;
    final kg = 1.0 - kr - kb;
    final yScale = frame.fullRange ? 1.0 : 255.0 / 219.0;
    final cScale = frame.fullRange ? 1.0 : 255.0 / 224.0;
    final yOffset = frame.fullRange ? 0.0 : 16.0 / 255.0;
    const centre = 128.0 / 255.0;
    final rv = 2.0 * (1.0 - kr) * cScale;
    final bu = 2.0 * (1.0 - kb) * cScale;
    final gu = 2.0 * kb * (1.0 - kb) / kg * cScale;
    final gv = 2.0 * kr * (1.0 - kr) / kg * cScale;
    final base = -yScale * yOffset;
    _planesInfo['red']!.setAll(0, <double>[
      yScale,
      0.0,
      rv,
      base - rv * centre,
    ]);
    _planesInfo['green']!.setAll(0, <double>[
      yScale,
      -gu,
      -gv,
      base + (gu + gv) * centre,
    ]);
    _planesInfo['blue']!.setAll(0, <double>[
      yScale,
      bu,
      0.0,
      base - bu * centre,
    ]);
    _planesInfo['params']![0] = identical(frame.layout, VideoLayout.nv21)
        ? 1.0
        : 0.0;
  }

  /// [image]'s current picture copied into [texture] on the GPU, with no
  /// trip through host memory: a browser's `<video>` element
  /// (`HTMLVideoElement` from `package:web`) on the WebGL2 and WebGPU
  /// devices, called once per frame the page shows.
  ///
  ///     final screen = VideoTexture(device, width: 1280, height: 720);
  ///     // Each frame, once the element has one:
  ///     if (screen.copiesPlatformImage(video)) screen.writePlatformImage(video);
  ///
  /// The device copies it as it is (`PlatformTextures.overwriteFromPlatformImage`):
  /// the picture is the browser's own decode, already RGB, and lands at the
  /// top-left of [texture]: one of [width] × [height] fills it, a larger
  /// one is refused. Throws an [UnsupportedError] where the device takes
  /// no such image ([copiesPlatformImage] says: on the web the type of
  /// every DOM image is the same `JSObject`, so the device is asked about
  /// the object itself, and a canvas or an `ImageBitmap` is told no rather
  /// than failing inside the copy), the device's `DeviceResourceException`
  /// for an element with no frame yet or too large; a [StateError] once
  /// disposed.
  void writePlatformImage<I extends Object>(I image) {
    if (_disposed) throw StateError('this VideoTexture was disposed');
    final copier = device;
    if (copier is! PlatformTextures<I> || !copier.takesPlatformImage(image)) {
      throw UnsupportedError(
        '${device.backendName} copies no such $I into a texture; read its '
        'pixels and write a VideoFrame instead',
      );
    }
    copier.overwriteFromPlatformImage(texture, image);
    _framesWritten++;
  }

  /// Whether [writePlatformImage] takes [image] on this device: an image of
  /// its type, of a kind the device lists
  /// (`PlatformTextures.takesPlatformImage`).
  bool copiesPlatformImage<I extends Object>(I image) => switch (device) {
    final PlatformTextures<I> copier => copier.takesPlatformImage(image),
    _ => false,
  };

  /// Gives [texture] back to the device. A material still holding it must
  /// be given another first.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    device.releaseTexture(texture);
    if (_luma case final TextureHandle luma) device.releaseTexture(luma);
    if (_chroma case final TextureHandle chroma) device.releaseTexture(chroma);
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

/// [plane]'s first [samples] bytes of each of [rows] rows, packed tight
/// into [into].
Uint8List _packRows(VideoPlane plane, Uint8List into, int samples, int rows) {
  for (var row = 0; row < rows; row++) {
    into.setRange(
      row * samples,
      row * samples + samples,
      plane.bytes,
      row * plane.rowStride,
    );
  }
  return into;
}

/// [first]'s and [second]'s samples (from [firstOffset] and [secondOffset],
/// [firstStride] and [secondStride] bytes apart) interleaved in pairs into
/// [into], [samples] pairs a row.
Uint8List _gather(
  VideoPlane first,
  int firstOffset,
  VideoPlane second,
  int secondOffset,
  int firstStride,
  int secondStride,
  Uint8List into,
  int samples,
) {
  final rows = into.length ~/ (samples * 2);
  var out = 0;
  for (var row = 0; row < rows; row++) {
    final a = row * first.rowStride + firstOffset;
    final b = row * second.rowStride + secondOffset;
    for (var c = 0; c < samples; c++) {
      into[out] = first.bytes[a + c * firstStride];
      into[out + 1] = second.bytes[b + c * secondStride];
      out += 2;
    }
  }
  return into;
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
