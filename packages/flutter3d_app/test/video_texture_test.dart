/// `VideoTexture`: a frame of a video or a camera in the layout its source
/// delivered, converted and written into one texture a material keeps.
/// Known colours through NV12, NV21, three planes with Android's strides,
/// BGRA with padded rows, both colour equations and both ranges; a frame
/// of the wrong size refused; a late frame dropped; the colour space kept;
/// and the same frames drawn through the renderer's `VideoPlanes` stage,
/// which agree with the host's conversion texel for texel.
///
///     flutter test test/video_texture_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/backend.dart' show wrapTexture;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show PlatformImageCopy, PlatformImageKind, PlatformTextures;
import 'package:flutter3d_hardware/testing.dart' show MaskedDevice;
import 'package:flutter_test/flutter_test.dart';

/// A device whose platform image is a `String`, taking only `'video'`: the
/// shape of a browser device, whose images are all `JSObject`.
final class _Kinds extends GraphicsDevice with PlatformTextures<String> {
  final List<String> copied = <String>[];

  @override
  String get backendName => 'a kinds fake';

  @override
  DeviceFeatures get features => DeviceFeatures.none;

  @override
  Set<PlatformImageKind> get platformImageKinds => <PlatformImageKind>{
    const PlatformImageKind('video'),
  };

  @override
  bool takesPlatformImage(String image) => image == 'video';

  @override
  void overwriteFromPlatformImage(
    TextureHandle target,
    String image, {
    PlatformImageCopy copy = const PlatformImageCopy(),
  }) => copied.add(image);

  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) => wrapTexture(
    backend: Object(),
    width: width,
    height: height,
    format: format,
  );

  @override
  void releaseTexture(TextureHandle texture) {}

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} was not expected');
}

CpuDevice _device() => CpuDevice(
  width: 4,
  height: 4,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// The RGBA of the pixel at [x], [y] of [texture].
Future<List<int>> _pixel(
  GraphicsDevice device,
  TextureHandle texture,
  int x,
  int y,
  int width,
) async {
  final bytes = (await device.readback(texture)).buffer.asUint8List();
  final at = (y * width + x) * 4;
  return bytes.sublist(at, at + 4);
}

/// A 2×2 NV12 frame of one colour: luma [y] everywhere, one chroma pair.
VideoFrame _nv12(
  int y,
  int u,
  int v, {
  bool vFirst = false,
  YuvMatrix matrix = YuvMatrix.bt601,
  bool fullRange = false,
}) => VideoFrame.twoPlane(
  luma: VideoPlane(Uint8List.fromList(<int>[y, y, y, y]), rowStride: 2),
  chroma: VideoPlane(
    Uint8List.fromList(vFirst ? <int>[v, u] : <int>[u, v]),
    rowStride: 2,
  ),
  width: 2,
  height: 2,
  vFirst: vFirst,
  matrix: matrix,
  fullRange: fullRange,
);

Matcher _near(List<int> rgba) => pairwiseCompare<int, int>(
  rgba,
  (int expected, int actual) => (expected - actual).abs() <= 2,
  'within 2 of',
);

void main() {
  test('the video range\'s white and black are white and black', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 2, height: 2);
    await screen.write(_nv12(235, 128, 128));
    expect(
      await _pixel(device, screen.texture, 1, 1, 2),
      _near(<int>[255, 255, 255, 255]),
    );
    await screen.write(_nv12(16, 128, 128));
    expect(
      await _pixel(device, screen.texture, 0, 0, 2),
      _near(<int>[0, 0, 0, 255]),
    );
  });

  test('red by BT.601 in NV12, and the same red with its chroma swapped in '
      'NV21', () async {
    // Mutation: read V where U is, and red comes out blue.
    final device = _device();
    final screen = VideoTexture(device, width: 2, height: 2);
    await screen.write(_nv12(81, 90, 240));
    expect(
      await _pixel(device, screen.texture, 0, 0, 2),
      _near(<int>[255, 0, 0, 255]),
    );
    await screen.write(_nv12(81, 90, 240, vFirst: true));
    expect(
      await _pixel(device, screen.texture, 0, 0, 2),
      _near(<int>[255, 0, 0, 255]),
    );
  });

  test('BT.709 and the full range read by their own equations', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 2, height: 2);
    // BT.709's red in the video range.
    await screen.write(_nv12(63, 102, 240, matrix: YuvMatrix.bt709));
    expect(
      await _pixel(device, screen.texture, 0, 0, 2),
      _near(<int>[255, 0, 0, 255]),
    );
    // Full-range mid grey stays mid grey; in the video range it would not.
    await screen.write(_nv12(128, 128, 128, fullRange: true));
    expect(
      await _pixel(device, screen.texture, 0, 0, 2),
      _near(<int>[128, 128, 128, 255]),
    );
  });

  test('three planes with Android\'s strides: padded rows, chroma two '
      'bytes apart', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 2, height: 2);
    // Rows of 4 bytes for 2 luma samples; U and V interleaved in one
    // buffer, each plane a view starting at its own byte.
    final chroma = Uint8List.fromList(<int>[90, 240, 0, 0]);
    await screen.write(
      VideoFrame.threePlane(
        luma: VideoPlane(
          Uint8List.fromList(<int>[81, 81, 9, 9, 81, 81, 9, 9]),
          rowStride: 4,
        ),
        u: VideoPlane(chroma, rowStride: 4, pixelStride: 2),
        v: VideoPlane(
          Uint8List.sublistView(chroma, 1),
          rowStride: 4,
          pixelStride: 2,
        ),
        width: 2,
        height: 2,
      ),
    );
    expect(
      await _pixel(device, screen.texture, 1, 1, 2),
      _near(<int>[255, 0, 0, 255]),
    );
  });

  test('BGRA with padded rows comes out RGBA', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 1, height: 2);
    await screen.write(
      VideoFrame.bgra(
        Uint8List.fromList(<int>[
          10, 20, 30, 255, 0, 0, 0, 0, // row 0 and its padding
          40, 50, 60, 255, 0, 0, 0, 0,
        ]),
        width: 1,
        height: 2,
        rowStride: 8,
      ),
    );
    expect(await _pixel(device, screen.texture, 0, 1, 1), <int>[
      60,
      50,
      40,
      255,
    ]);
  });

  test('every frame reaches the same texture, which keeps its colour '
      'space', () async {
    final device = _device();
    final screen = VideoTexture(
      device,
      width: 2,
      height: 2,
      colorSpace: TextureColorSpace.linear,
    );
    final texture = screen.texture;
    await screen.write(_nv12(16, 128, 128));
    await screen.write(_nv12(235, 128, 128));
    expect(screen.texture, same(texture));
    expect(screen.framesWritten, 2);
    expect(TextureColorSpace.of(texture), TextureColorSpace.linear);
    expect(
      TextureColorSpace.of(VideoTexture(device, width: 1, height: 1).texture),
      TextureColorSpace.srgb,
    );
  });

  test('a frame asked while the last is still writing is dropped', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 2, height: 2);
    final first = screen.write(_nv12(16, 128, 128));
    final second = screen.write(_nv12(235, 128, 128));
    expect(await first, isTrue);
    expect(await second, isFalse);
    expect(screen.framesDropped, 1);
  });

  test('a frame of another size, or a plane too short, is refused', () async {
    final device = _device();
    final screen = VideoTexture(device, width: 4, height: 4);
    await expectLater(screen.write(_nv12(16, 128, 128)), throwsArgumentError);
    expect(
      () => convertVideoFrame(
        VideoFrame.twoPlane(
          luma: VideoPlane(Uint8List(3), rowStride: 2),
          chroma: VideoPlane(Uint8List(2), rowStride: 2),
          width: 2,
          height: 2,
        ),
        Uint8List(16),
      ),
      throwsArgumentError,
    );
    screen.dispose();
    await expectLater(screen.write(_nv12(16, 128, 128)), throwsStateError);
  });

  test('a platform image the device does not take is told no before the '
      'copy, though it passes the type test', () {
    // Every DOM image is a `JSObject` at run time, so a browser device is
    // asked about the object itself. Mutation: ask only
    // `is PlatformTextures<I>` in copiesPlatformImage, and a bitmap is said
    // to be taken.
    final device = _Kinds();
    final screen = VideoTexture(device, width: 2, height: 2);
    addTearDown(screen.dispose);
    expect(screen.copiesPlatformImage('video'), isTrue);
    expect(screen.copiesPlatformImage('bitmap'), isFalse);
    expect(screen.copiesPlatformImage(3), isFalse);
    screen.writePlatformImage('video');
    expect(device.copied, <String>['video']);
    expect(() => screen.writePlatformImage('bitmap'), throwsUnsupportedError);
    expect(device.copied, <String>['video']);
  });

  group('on the GPU', () {
    // An 8×4 frame whose four 2×2 blocks per row half are different colours,
    // in every YUV layout, with padded rows: converted through the
    // renderer's stage, and on the host, the two pictures agree.
    const w = 8;
    const h = 4;
    const lumaStride = 12;
    final luma = Uint8List(lumaStride * h);
    final us = <int>[];
    final vs = <int>[];
    for (var row = 0; row < h; row++) {
      for (var x = 0; x < w; x++) {
        luma[row * lumaStride + x] = 16 + (x * 29 + row * 53) % 220;
      }
    }
    for (var c = 0; c < (w ~/ 2) * (h ~/ 2); c++) {
      us.add(30 + (c * 37) % 200);
      vs.add(230 - (c * 23) % 200);
    }
    const chromaStride = 10;
    Uint8List pairs({required bool vFirst}) {
      final bytes = Uint8List(chromaStride * (h ~/ 2));
      for (var row = 0; row < h ~/ 2; row++) {
        for (var c = 0; c < w ~/ 2; c++) {
          final i = row * (w ~/ 2) + c;
          bytes[row * chromaStride + c * 2] = vFirst ? vs[i] : us[i];
          bytes[row * chromaStride + c * 2 + 1] = vFirst ? us[i] : vs[i];
        }
      }
      return bytes;
    }

    Uint8List plane(List<int> samples) {
      final bytes = Uint8List(chromaStride * (h ~/ 2));
      for (var row = 0; row < h ~/ 2; row++) {
        for (var c = 0; c < w ~/ 2; c++) {
          bytes[row * chromaStride + c] = samples[row * (w ~/ 2) + c];
        }
      }
      return bytes;
    }

    final frames = <String, VideoFrame>{
      'NV12': VideoFrame.twoPlane(
        luma: VideoPlane(luma, rowStride: lumaStride),
        chroma: VideoPlane(pairs(vFirst: false), rowStride: chromaStride),
        width: w,
        height: h,
      ),
      'NV21 by BT.709 in the full range': VideoFrame.twoPlane(
        luma: VideoPlane(luma, rowStride: lumaStride),
        chroma: VideoPlane(pairs(vFirst: true), rowStride: chromaStride),
        width: w,
        height: h,
        vFirst: true,
        matrix: YuvMatrix.bt709,
        fullRange: true,
      ),
      'three planes by BT.2020': VideoFrame.threePlane(
        luma: VideoPlane(luma, rowStride: lumaStride),
        u: VideoPlane(plane(us), rowStride: chromaStride),
        v: VideoPlane(plane(vs), rowStride: chromaStride),
        width: w,
        height: h,
        matrix: YuvMatrix.bt2020,
      ),
      'NV12 with tight rows': VideoFrame.twoPlane(
        luma: VideoPlane(
          Uint8List.fromList(<int>[
            for (var row = 0; row < h; row++)
              ...luma.sublist(row * lumaStride, row * lumaStride + w),
          ]),
          rowStride: w,
        ),
        chroma: VideoPlane(
          Uint8List.fromList(<int>[
            for (var c = 0; c < us.length; c++) ...<int>[us[c], vs[c]],
          ]),
          rowStride: w,
        ),
        width: w,
        height: h,
      ),
    };

    for (final MapEntry(key: name, value: frame) in frames.entries) {
      test('$name draws what the host converts', () async {
        // Mutation: swap the chroma channels in video_planes.frag's CPU
        // twin, or leave the range's offset out of the rows.
        final device = CpuDevice(
          width: w,
          height: h,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
        );
        final renderer = Renderer.create(device: device);
        final screen = VideoTexture(
          device,
          width: w,
          height: h,
          renderer: renderer,
        );
        expect(screen.convertsOnGpu, isTrue);
        expect(await screen.write(frame), isTrue);
        final drawn = (await device.readback(
          screen.texture,
        )).buffer.asUint8List();
        final host = Uint8List(w * h * 4);
        convertVideoFrame(frame, host);
        expect(drawn, _near(host));
        expect(screen.framesWritten, 1);
        screen.dispose();
      });
    }

    test('an RGBA frame is still copied, and a device that cannot write a '
        'plane converts on the host', () async {
      final device = CpuDevice(
        width: 2,
        height: 2,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      final screen = VideoTexture(
        device,
        width: 1,
        height: 1,
        renderer: Renderer.create(device: device),
      );
      await screen.write(
        VideoFrame.rgba(
          Uint8List.fromList(<int>[10, 20, 30, 255]),
          width: 1,
          height: 1,
        ),
      );
      expect(await _pixel(device, screen.texture, 0, 0, 1), <int>[
        10,
        20,
        30,
        255,
      ]);

      final masked = MaskedDevice(
        CpuDevice(
          width: 2,
          height: 2,
          shaders: CpuShaderLibrary(builtinCpuShaders()),
        ),
        disabledFeatures: const <DeviceFeature>[DeviceFeature.textureWrites],
      );
      final fallback = VideoTexture(
        masked,
        width: 2,
        height: 2,
        renderer: Renderer.create(device: masked),
      );
      expect(fallback.convertsOnGpu, isFalse);
      await fallback.write(_nv12(81, 90, 240));
      expect(
        await _pixel(masked, fallback.texture, 0, 0, 2),
        _near(<int>[255, 0, 0, 255]),
      );
      expect(
        VideoTexture(device, width: 1, height: 1).convertsOnGpu,
        isFalse,
        reason: 'no renderer, no stage',
      );
    });
  });

  test('a device that copies no platform image says so, and refuses one', () {
    // The browser devices copy a `<video>` element; the software device
    // copies nothing (test/video_platform_image_web_test.dart holds the
    // copy itself in a browser).
    final screen = VideoTexture(_device(), width: 2, height: 2);
    expect(screen.copiesPlatformImage(Object()), isFalse);
    expect(() => screen.writePlatformImage(Object()), throwsUnsupportedError);
    expect(screen.framesWritten, 0);
  });
}
