/// A browser's `<video>` element copied into a `VideoTexture` on the GPU,
/// through each browser device's `PlatformTextures<HTMLVideoElement>`.
///
///     flutter test --platform chrome test/video_platform_image_web_test.dart
///
/// The video is a canvas's own stream, so the test needs no file: the canvas
/// is painted red, the element shows it, and the texture reads back red; the
/// canvas is painted green, and the next copy reads back green, into the
/// same texture. WebGL2 always; WebGPU where this browser opens it.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart' show WebGpuDevice;
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

const int _width = 16;
const int _height = 8;

/// A canvas painted [css], and a playing, muted video of its stream.
Future<(web.HTMLCanvasElement, web.HTMLVideoElement)> _video(String css) async {
  final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = _width
    ..height = _height;
  _paint(canvas, css);
  final video = web.document.createElement('video') as web.HTMLVideoElement
    ..muted = true
    ..srcObject = canvas.captureStream(60);
  await video.play().toDart;
  for (
    var i = 0;
    i < 200 && (video.readyState < 2 || video.videoWidth == 0);
    i++
  ) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return (canvas, video);
}

void _paint(web.HTMLCanvasElement canvas, String css) {
  (canvas.getContext('2d')! as web.CanvasRenderingContext2D)
    ..fillStyle = css.toJS
    ..fillRect(0, 0, _width, _height);
}

/// The RGB at the middle of [texture].
Future<List<int>> _middle(GraphicsDevice device, TextureHandle texture) async {
  final bytes = (await device.readback(texture)).buffer.asUint8List();
  final at = ((_height ~/ 2) * _width + _width ~/ 2) * 4;
  return bytes.sublist(at, at + 3);
}

/// Copies [video] into [screen] until the middle reads near [rgb], for up to
/// two seconds: the stream hands the element a new frame on its own clock.
Future<List<int>> _copyUntil(
  VideoTexture screen,
  web.HTMLVideoElement video,
  List<int> rgb,
) async {
  var got = <int>[];
  for (var i = 0; i < 200; i++) {
    screen.writePlatformImage(video);
    got = await _middle(screen.device, screen.texture);
    if (_isNear(got, rgb)) return got;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return got;
}

/// Within a video pipeline's rounding of [want]: the stream may pass the
/// canvas through YUV on its way to the element.
bool _isNear(List<int> got, List<int> want) {
  for (var c = 0; c < 3; c++) {
    if ((got[c] - want[c]).abs() > 24) return false;
  }
  return true;
}

Future<void> _holds(GraphicsDevice device) async {
  final (canvas, video) = await _video('rgb(255, 0, 0)');
  expect(video.videoWidth, _width, reason: 'the stream reached the element');
  final screen = VideoTexture(device, width: _width, height: _height);
  addTearDown(screen.dispose);
  expect(screen.copiesPlatformImage(video), isTrue);
  final texture = screen.texture;

  expect(await _copyUntil(screen, video, <int>[255, 0, 0]), _near(255, 0, 0));
  _paint(canvas, 'rgb(0, 255, 0)');
  expect(await _copyUntil(screen, video, <int>[0, 255, 0]), _near(0, 255, 0));
  expect(screen.texture, same(texture));
  expect(screen.framesWritten, greaterThanOrEqualTo(2));

  // A frame of another size is refused by the device, not stretched.
  final small = VideoTexture(device, width: 4, height: 4);
  addTearDown(small.dispose);
  expect(
    () => small.writePlatformImage(video),
    throwsA(isA<DeviceResourceException>()),
  );
}

Matcher _near(int r, int g, int b) => predicate<List<int>>(
  (List<int> got) => _isNear(got, <int>[r, g, b]),
  'within a video pipeline\'s rounding of [$r, $g, $b]',
);

void main() {
  test('a video element reaches a VideoTexture on WebGL2, frame after '
      'frame', () async {
    // Mutation: leave WebGlDevice without PlatformTextures<HTMLVideoElement>,
    // and writePlatformImage refuses the element.
    final device = await WebGlDevice.open(
      width: _width,
      height: _height,
      sources: webGlEngineShaders,
    );
    addTearDown(device.dispose);
    await _holds(device);
  });

  test('a video element reaches a VideoTexture on WebGPU, frame after '
      'frame', () async {
    final GraphicsDevice device;
    try {
      device = await WebGpuDevice.open(width: _width, height: _height);
    } on DeviceUnavailableException {
      markTestSkipped('this browser opens no WebGPU device');
      return;
    }
    addTearDown(device.dispose);
    await _holds(device);
  });
}
