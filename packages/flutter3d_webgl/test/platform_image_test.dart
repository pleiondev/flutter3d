/// `WebGlDevice` as `PlatformTextures<JSObject>`: it asks what an image is
/// before reading it, and copies a video frame where `PlatformImageCopy`
/// puts it, the right way up in any target.
///
///     flutter test --platform chrome test/platform_image_test.dart
///
/// Every DOM image erases to `JSObject`, so the type test passes a canvas
/// or an `ImageBitmap` as readily as a video. The device has to say no to
/// one in its own words (`DeviceResourceException`), which is what a caller
/// written to the HAL catches; a `TypeError` from `videoWidth` was what it
/// met before.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

const int _width = 16;
const int _height = 8;

/// A canvas painted red on its top half and blue on its bottom half.
web.HTMLCanvasElement _canvas() {
  final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = _width
    ..height = _height;
  (canvas.getContext('2d')! as web.CanvasRenderingContext2D)
    ..fillStyle = 'rgb(255, 0, 0)'.toJS
    ..fillRect(0, 0, _width, _height / 2)
    ..fillStyle = 'rgb(0, 0, 255)'.toJS
    ..fillRect(0, _height / 2, _width, _height / 2);
  return canvas;
}

/// A playing, muted video of [canvas]'s stream, once it has a frame.
Future<web.HTMLVideoElement> _video(web.HTMLCanvasElement canvas) async {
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
  return video;
}

/// The RGB of texel ([x], [y]) of [texture], rows counted from the top.
Future<List<int>> _texel(
  GraphicsDevice device,
  TextureHandle texture,
  int x,
  int y,
) async {
  final bytes = (await device.readback(texture)).buffer.asUint8List();
  final at = (y * texture.width + x) * 4;
  return bytes.sublist(at, at + 3);
}

bool _isNear(List<int> got, List<int> want) {
  for (var c = 0; c < 3; c++) {
    if ((got[c] - want[c]).abs() > 40) return false;
  }
  return true;
}

/// Copies [video] with [copy] until texel ([x], [y]) reads near [rgb]: the
/// stream hands the element its frame on its own clock.
Future<List<int>> _copyUntil(
  WebGlDevice device,
  TextureHandle target,
  web.HTMLVideoElement video,
  PlatformImageCopy copy,
  (int, int) at,
  List<int> rgb,
) async {
  var got = <int>[];
  for (var i = 0; i < 200; i++) {
    device.overwriteFromPlatformImage(target, video, copy: copy);
    got = await _texel(device, target, at.$1, at.$2);
    if (_isNear(got, rgb)) return got;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return got;
}

void main() {
  late WebGlDevice device;
  setUp(() async {
    device = await WebGlDevice.open(
      width: _width,
      height: _height,
      sources: webGlEngineShaders,
    );
  });
  tearDown(() => device.dispose());

  test('a canvas and an ImageBitmap are refused in the HAL\'s words', () async {
    // Mutation: drop the `instanceOfString` check in `webglVideoOf`, and
    // `videoWidth` on a bitmap reads undefined: a TypeError, not this.
    final canvas = _canvas();
    final bitmap = await web.window.createImageBitmap(canvas).toDart;
    final target = device.createTexture(
      const TextureDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    addTearDown(() => device.releaseTexture(target));
    expect(device.platformImageKinds, {PlatformImageKind.htmlVideoElement});
    for (final JSObject image in <JSObject>[canvas, bitmap]) {
      expect(device.takesPlatformImage(image), isFalse);
      expect(
        () => device.textureFromPlatformImage(image),
        throwsA(
          isA<DeviceResourceException>().having(
            (DeviceResourceException e) => e.reason,
            'reason',
            contains('HTMLVideoElement'),
          ),
        ),
      );
      expect(
        () => device.overwriteFromPlatformImage(target, image),
        throwsA(isA<DeviceResourceException>()),
      );
    }
    expect(device.takesPlatformImage(await _video(canvas)), isTrue);
  });

  test('a frame lands where the copy puts it, top row first, in a texture '
      'a pass would draw into', () async {
    // Mutation: pass `copy.y` to texSubImage2D unturned for a drawn target,
    // and the red half lands at the bottom of the region.
    final video = await _video(_canvas());
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: _width * 2,
        height: _height * 2,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    addTearDown(() => device.releaseTexture(target));
    const copy = PlatformImageCopy(x: 8, y: 2);
    // The top row of the picture is red, at row 2 of the target.
    expect(
      _isNear(
        await _copyUntil(
          device,
          target,
          video,
          copy,
          (12, 2),
          <int>[255, 0, 0],
        ),
        <int>[255, 0, 0],
      ),
      isTrue,
    );
    // Its bottom row is blue, at row 2 + 7, not mirrored about the
    // target's middle.
    expect(
      _isNear(await _texel(device, target, 12, 9), <int>[0, 0, 255]),
      isTrue,
    );
    // Outside the region the target keeps what it had.
    expect(await _texel(device, target, 2, 2), <int>[0, 0, 0]);
  });

  test('a copy that does not fit, or a target that cannot take one, is '
      'refused as on WebGPU', () async {
    // Mutation: drop the usage check, and WebGL2 copies into a texture
    // WebGPU would refuse.
    final video = await _video(_canvas());
    final whole = device.createTexture(
      const TextureDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final sampledOnly = device.createTexture(
      const TextureDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.r8g8b8a8UNormInt,
        usage: TextureUsage.sampled,
      ),
    );
    addTearDown(() {
      device
        ..releaseTexture(whole)
        ..releaseTexture(sampledOnly);
    });
    for (final copy in const <PlatformImageCopy>[
      PlatformImageCopy(x: 1),
      PlatformImageCopy(y: 1),
      PlatformImageCopy(mipLevel: 1),
    ]) {
      expect(
        () => device.overwriteFromPlatformImage(whole, video, copy: copy),
        throwsA(isA<DeviceResourceException>()),
        reason: '$copy',
      );
    }
    expect(
      () => device.overwriteFromPlatformImage(sampledOnly, video),
      throwsA(isA<DeviceResourceException>()),
    );
    device.overwriteFromPlatformImage(whole, video);
  });
}
