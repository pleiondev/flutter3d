/// Two screens in a room: one plays a video's RGBA frames, the other a
/// phone camera's YUV frames with the camera's own row padding, each into
/// one texture that a material keeps.
///
/// Quoted by `video_on_surface.md` and shown whole in the Source tab.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `video-on-surface` page: a test card that scrolls, played on the left
/// screen from RGBA frames and on the right from NV12 frames the way a
/// camera hands them over. Its check is that frames reached both textures
/// and that each texture says what its texels mean.
final class VideoOnSurfaceDemo extends ShowcaseDemo {
  /// Which space the left screen's frames are declared in:
  /// 0 for sRGB, as video is encoded, 1 for linear light.
  int space = 0;

  /// Whether the card scrolls.
  bool playing = true;

  /// The frames' width, in pixels: small, since they are made in Dart here.
  static const int frameWidth = 64;

  /// The frames' height, in pixels.
  static const int frameHeight = 36;

  /// Bytes a row of the camera's planes, padded past the picture's width
  /// as a camera's buffers usually are.
  static const int rowStride = frameWidth + 16;

  late final VideoTexture _video;
  late final VideoTexture _linearVideo;
  late final VideoTexture _feed;
  late final RenderMaterial _left;

  final Uint8List _rgba = Uint8List(frameWidth * frameHeight * 4);
  final Uint8List _luma = Uint8List(rowStride * frameHeight);
  final Uint8List _chroma = Uint8List(rowStride * frameHeight ~/ 2);
  double _time = 0.0;

  /// The video texture whose space [space] names.
  VideoTexture get _shown => space == 0 ? _video : _linearVideo;

  /// How many frames the left and right screens have taken.
  (int, int) get framesWritten => (_shown.framesWritten, _feed.framesWritten);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 4.2
      ..yaw = 0.0
      ..pitch = 0.1;
  }

  @override
  Future<void> prepare(DemoContext context) async {
    // #region textures
    // One texture each for the whole stream, made once and overwritten in
    // place, so the materials below never rebind.
    _video = VideoTexture(
      context.device,
      width: frameWidth,
      height: frameHeight,
    );
    _linearVideo = VideoTexture(
      context.device,
      width: frameWidth,
      height: frameHeight,
      colorSpace: TextureColorSpace.linear,
    );
    // Given the renderer, YUV frames convert on the GPU where the device
    // can draw into the texture; on the host elsewhere.
    _feed = VideoTexture(
      context.device,
      width: frameWidth,
      height: frameHeight,
      renderer: context.renderer,
    );
    // #endregion textures
    await _writeFrames();
  }

  @override
  Scene build(DemoContext context) {
    final DeviceMesh panel = DeviceMesh.upload(
      context.device,
      const PlaneShape(width: 1.6, depth: 0.9).build(),
    );
    final Quaternion upright = Quaternion.axisAngle(
      Vector3(1.0, 0.0, 0.0),
      math.pi / 2,
    );
    // #region screens
    _left = RenderMaterial(
      name: 'video',
      lighting: LightingModel.unlit,
      albedo: _shown.texture,
      doubleSided: true,
    );
    final RenderMaterial right = RenderMaterial(
      name: 'camera feed',
      lighting: LightingModel.unlit,
      albedo: _feed.texture,
      doubleSided: true,
    );
    // #endregion screens
    return Scene()
      ..add(
        MeshNode(panel, _left, name: 'video screen')
          ..setRotation(upright)
          ..setPosition(-0.9, 0.0, 0.0),
      )
      ..add(
        MeshNode(panel, right, name: 'camera screen')
          ..setRotation(upright)
          ..setPosition(0.9, 0.0, 0.0),
      );
  }

  @override
  void update(DemoContext context, double dt) {
    if (playing) _time += dt;
    _left.albedo = _shown.texture;
    // #region stream
    // A write that arrives while the last is still going to the device is
    // dropped rather than queued, so a fast source shows its newest frame.
    unawaited(_writeFrames());
    // #endregion stream
  }

  /// The next frame of the card, written to every screen.
  Future<void> _writeFrames() async {
    _paint(_time);
    // #region rgba
    final VideoFrame frame = VideoFrame.rgba(
      _rgba,
      width: frameWidth,
      height: frameHeight,
    );
    // #endregion rgba
    // #region yuv
    final VideoFrame fromCamera = VideoFrame.twoPlane(
      luma: VideoPlane(_luma, rowStride: rowStride),
      chroma: VideoPlane(_chroma, rowStride: rowStride),
      width: frameWidth,
      height: frameHeight,
      matrix: YuvMatrix.bt709,
    );
    // #endregion yuv
    await Future.wait(<Future<bool>>[
      _video.write(frame),
      _linearVideo.write(frame),
      _feed.write(fromCamera),
    ]);
  }

  /// The card at [time]: seven bars at three quarters, scrolling, written
  /// once as RGBA and once as NV12 in the video range by BT.709.
  void _paint(double time) {
    const List<(double, double, double)> bars = <(double, double, double)>[
      (0.75, 0.75, 0.75),
      (0.75, 0.75, 0.0),
      (0.0, 0.75, 0.75),
      (0.0, 0.75, 0.0),
      (0.75, 0.0, 0.75),
      (0.75, 0.0, 0.0),
      (0.0, 0.0, 0.75),
    ];
    final int scroll = (time * 12).floor();
    for (var y = 0; y < frameHeight; y++) {
      for (var x = 0; x < frameWidth; x++) {
        final int bar = ((x + scroll) * bars.length ~/ frameWidth) % 7;
        final (double r, double g, double b) = bars[bar];
        final int at = (y * frameWidth + x) * 4;
        _rgba
          ..[at] = (r * 255).round()
          ..[at + 1] = (g * 255).round()
          ..[at + 2] = (b * 255).round()
          ..[at + 3] = 255;
        // BT.709 in the video range: luma 16 to 235, chroma 16 to 240.
        final double luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        _luma[y * rowStride + x] = (16 + 219 * luma).round();
        if (x.isEven && y.isEven) {
          final int pair = (y ~/ 2) * rowStride + x;
          _chroma
            ..[pair] = (128 + 224 * (b - luma) / 1.8556).round()
            ..[pair + 1] = (128 + 224 * (r - luma) / 1.5748).round();
        }
      }
    }
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Left frames are',
      options: const <String>['sRGB, as video is', 'linear light'],
      index: () => space,
      onChanged: (int index) => space = index,
    ),
    ToggleControl(
      'Play',
      value: () => playing,
      onChanged: (bool value) => playing = value,
    ),
  ];

  @override
  void dispose() {
    _video.dispose();
    _linearVideo.dispose();
    _feed.dispose();
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 2) {
      throw StateError('the two screens were not drawn');
    }
    final (int left, int right) = framesWritten;
    if (left < 1 || right < 1) {
      throw StateError('no frame reached a screen: $left and $right');
    }
    // Each texture carries the space it was made in, which is what a colour
    // slot reads when it is bound.
    if (TextureColorSpace.of(_video.texture) != TextureColorSpace.srgb ||
        TextureColorSpace.of(_linearVideo.texture) !=
            TextureColorSpace.linear) {
      throw StateError('a video texture lost the space it was made in');
    }
  }
}
