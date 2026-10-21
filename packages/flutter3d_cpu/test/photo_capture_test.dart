/// Photo mode's capture — `N8`: a picture of any size drawn in tiles on the
/// game's own device, finished over the whole frame and written out a strip
/// at a time.
///
///     dart test test/photo_capture_test.dart
///
/// The reference every claim is held to is the same scene drawn as one frame
/// on one device, with the settings the capture says it used.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
// ignore: implementation_imports
import 'package:flutter3d_core/src/engine/render/renderer.dart'
    show RendererInternals;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 480;
const int _height = 360;

/// Two cubes off the axes, one of them bright enough to bloom, so a tile edge
/// in the wrong place moves geometry and a tile edge with no margin cuts a
/// glow.
_Built _scene(GraphicsDevice device) {
  final scene = Scene()
    ..add(
      LightNode(type: LightType.directional, name: 'key')
        ..intensity = 3.0 * LightNode.legacyUnit
        ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
    )
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.4)).build()),
        RenderMaterial(
          lighting: LightingModel.pbr,
          baseColor: LinearColor.fromSrgb(0.8, 0.3, 0.2, 1.0),
        ),
        name: 'a',
      )..setPosition(0.6, 0.2, 0.0),
    )
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(0.5)).build()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
          emissive: Vector3.all(12.0).toLinearColor(),
        ),
        name: 'lamp',
      )..setPosition(-0.55, 0.15, 0.4),
    );
  final camera =
      CameraNode(
          name: 'eye',
          projection: const PerspectiveProjection(fieldOfView: 0.9),
        )
        ..setPosition(2.2, 1.4, 3.4)
        ..lookAt(Vector3.zero());
  scene.add(camera);
  return _Built(scene: scene, camera: camera);
}

/// A scene and the camera that looks at it.
final class _Built {
  const _Built({required this.scene, required this.camera});

  final Scene scene;
  final CameraNode camera;
}

/// A renderer ready to draw a scene through its camera.
final class _Game {
  const _Game({
    required this.renderer,
    required this.scene,
    required this.camera,
  });

  final Renderer renderer;
  final Scene scene;
  final CameraNode camera;
}

/// A stitched capture: its pixels, the report, and the camera it was taken
/// through.
final class _Capture {
  const _Capture({
    required this.pixels,
    required this.report,
    required this.camera,
  });

  final Uint8List pixels;
  final PhotoCaptureReport report;
  final CameraNode camera;
}

/// A block of rows as handed over: where it starts, how many rows, how wide
/// they are and how many bytes came with them.
final class _RowBlock {
  const _RowBlock({
    required this.top,
    required this.count,
    required this.width,
    required this.length,
  });

  final int top;
  final int count;
  final int width;
  final int length;

  @override
  bool operator ==(Object other) =>
      other is _RowBlock &&
      other.top == top &&
      other.count == count &&
      other.width == width &&
      other.length == length;

  @override
  int get hashCode => Object.hash(top, count, width, length);

  @override
  String toString() =>
      '(top: $top, count: $count, width: $width, length: $length)';
}

/// A wall of the yard: its centre on the ground and its two sides, in
/// metres.
final class _Wall {
  const _Wall(this.x, this.z, this.w, this.d);

  final double x;
  final double z;
  final double w;
  final double d;
}

/// A strip of rows handed to the writer: its first row and how many.
final class _Strip {
  const _Strip(this.top, this.rows);

  final int top;
  final int rows;
}

_Game _game() {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final built = _scene(device);
  return _Game(
    renderer: Renderer.create(device: device),
    scene: built.scene,
    camera: built.camera,
  );
}

/// The scene as one frame, opaque, with [settings] as they stand.
Future<Uint8List> _whole(RenderSettings settings) async {
  final game = _game();
  final result = game.renderer.render(
    width: _width,
    height: _height,
    scene: game.scene,
    views: <CameraView>[CameraView(camera: game.camera)],
    settings: settings,
  );
  final pixels = (await game.renderer.device.readback(
    result.frame,
  )).buffer.asUint8List();
  for (var i = 3; i < pixels.length; i += 4) {
    pixels[i] = 255;
  }
  return pixels;
}

/// The capture, stitched back into one buffer.
Future<_Capture> _capture(
  RenderSettings settings, {
  PhotoFilter filter = PhotoFilter.none,
  int margin = 32,
}) async {
  final game = _game();
  final out = Uint8List(_width * _height * 4);
  final report = await capturePhoto(
    renderer: game.renderer,
    scene: game.scene,
    camera: game.camera,
    width: _width,
    height: _height,
    settings: settings,
    filter: filter,
    // Ragged on purpose: three columns of 200, 200 and 80, three rows of 152,
    // 152 and 56. Multiples of four, so the composite's 4x4 dither cell lines
    // up across tiles and is not a difference this file has to explain.
    tileWidth: 200,
    tileHeight: 152,
    margin: margin,
    onRows: (rows) => out.setRange(
      rows.top * _width * 4,
      (rows.top + rows.count) * _width * 4,
      rows.bytes,
    ),
  );
  return _Capture(pixels: out, report: report, camera: game.camera);
}

/// The worst difference in any channel, over the pixels within [band] of a
/// tile edge.
int _worstAtSeams(Uint8List a, Uint8List b, {int band = 3}) {
  bool nearEdge(int v, int tile, int size) {
    for (var edge = tile; edge < size; edge += tile) {
      if ((v - edge).abs() <= band) return true;
    }
    return false;
  }

  var worst = 0;
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      if (!nearEdge(x, 200, _width) && !nearEdge(y, 152, _height)) continue;
      for (var c = 0; c < 3; c++) {
        final i = (y * _width + x) * 4 + c;
        final d = (a[i] - b[i]).abs();
        if (d > worst) worst = d;
      }
    }
  }
  return worst;
}

const RenderSettings _noBloom = RenderSettings(
  bloom: BloomSettings(enabled: false),
);

void main() {
  test('a ragged grid of tiles stitches into the whole frame', () async {
    final capture = await _capture(_noBloom, margin: 0);
    final reference = await _whole(_noBloom);
    // Mutation: give a window's scene pass a viewport the target's size
    // rather than the frame's (`viewRect` in `renderer_scene_pass.dart`). The
    // 200 x 152 tiles and the 80-pixel column each squash the cubes their own
    // way, and thousands of pixels move.
    //
    // Within one step, which the test below tightens to none for a scene
    // with a shadow in it.
    final difference = compareFrames(
      capture.pixels,
      reference,
      channel: 1,
      alpha: true,
    );
    expect(difference.differing, 0, reason: '$difference');
  });

  test('each block of rows says where it sits and how wide it is', () async {
    // The rows arrive as one value a minor grows by fields (a format, an
    // alpha mode, a frame index), never as more positional parameters.
    // Mutation: hand over the tile's width rather than the photo's — the
    // first block reads 200 wide and its bytes no longer match.
    final game = _game();
    final blocks = <_RowBlock>[];
    await capturePhoto(
      renderer: game.renderer,
      scene: game.scene,
      camera: game.camera,
      width: _width,
      height: _height,
      settings: _noBloom,
      tileWidth: 200,
      tileHeight: 152,
      margin: 0,
      onRows: (rows) => blocks.add(
        _RowBlock(
          top: rows.top,
          count: rows.count,
          width: rows.width,
          length: rows.bytes.length,
        ),
      ),
    );
    expect(blocks, const <_RowBlock>[
      _RowBlock(top: 0, count: 152, width: _width, length: _width * 152 * 4),
      _RowBlock(top: 152, count: 152, width: _width, length: _width * 152 * 4),
      _RowBlock(top: 304, count: 56, width: _width, length: _width * 56 * 4),
    ]);
  });

  test('a margin round each tile takes the seams out of a bloom', () async {
    const bloom = RenderSettings(
      bloom: BloomSettings(enabled: true, intensity: 0.6),
    );
    final reference = await _whole(bloom);
    final bare = await _capture(bloom, margin: 0);
    final framed = await _capture(bloom, margin: 32);
    final bareSeam = _worstAtSeams(bare.pixels, reference);
    final framedSeam = _worstAtSeams(framed.pixels, reference);
    // Mutation: crop the tile without the margin (`from` at row `row`, column
    // 0). The glow is cut off at every tile edge it reaches, which is the
    // seam with no margin at all.
    expect(
      framedSeam,
      lessThan(bareSeam),
      reason: 'seams: $bareSeam without a margin, $framedSeam with one',
    );
    expect(framedSeam, lessThanOrEqualTo(6), reason: 'seam $framedSeam');
  });

  test(
    'the vignette darkens the picture\'s corners, not every tile\'s',
    () async {
      final look = const RenderSettings(
        bloom: BloomSettings(enabled: false),
      ).copyWith(look: const LookSettings(vignette: 0.6));
      final capture = await _capture(look, margin: 0);
      final reference = await _whole(look);
      // Mutation: leave `vignette` in the tiles' look in `photoSettings`. Every
      // tile darkens its own corners, and the picture has nine vignettes — the
      // centre of the frame, a tile corner, comes out darker than its edges.
      //
      // Within two steps: the reference darkens linear light before the
      // encode, the finish decodes a byte, darkens it and encodes again.
      final difference = compareFrames(
        capture.pixels,
        reference,
        channel: 2,
        alpha: true,
      );
      expect(difference.differing, 0, reason: '$difference');
    },
  );

  test(
    'every tile draws its depth from the whole photo\'s near plane',
    () async {
      // A near cube on the left half of the picture and a far one on the
      // right, so each half alone would fit its plane to a different box.
      final device = CpuDevice(
        width: _width,
        height: _height,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      MeshNode cube(String name, Vector3 at) => MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(0.5)).build()),
        RenderMaterial(baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0)),
        name: name,
      )..setPositionFrom(at);
      final camera = CameraNode(
        name: 'eye',
        projection: const PerspectiveProjection(fieldOfView: 0.9),
      )..lookAt(Vector3(0.0, 0.0, -1.0));
      final scene = Scene()
        ..add(cube('near', Vector3(-1.0, 0.0, -4.0)))
        ..add(cube('far', Vector3(2.0, 0.0, -8.0)))
        ..add(camera);
      final renderer = Renderer.create(device: device);

      renderer.render(
        width: _width,
        height: _height,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
        settings: _noBloom,
      );
      final screen = renderer.debugFittedNears.single;

      final tiles = <double>[];
      await capturePhoto(
        renderer: renderer,
        scene: scene,
        camera: camera,
        width: _width,
        height: _height,
        settings: _noBloom,
        tileWidth: _width ~/ 2,
        tileHeight: _height,
        margin: 16,
        onRows: (_) {},
        onProgress: (_) => tiles.add(renderer.debugFittedNears.single),
      );

      // Fitted in front of the near cube, 3.75 m out along the axis.
      expect(screen, closeTo(0.9 * 3.75, 1e-6));
      // Mutation: draw each tile with a view that fits its own plane, as the
      // capture did. The left tile fits to the near cube and the right one,
      // which sees only the far cube, to 0.9 × 7.75 m, so a surface lands at a
      // different depth on each side of the seam.
      expect(tiles, <double>[screen, screen]);
    },
  );

  test('a tiled photo of a shadow at a wall\'s foot is the frame, byte for '
      'byte', () async {
    // The showcase's photo-mode room: a floor, low walls round it, a pillar
    // and a crate under a sun, and a lens looking across it at the far wall,
    // whose foot is where a shadow lookup sits on a tie.
    final device = CpuDevice(
      width: 320,
      height: 180,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    MeshNode block(String name, Vector3 size, Vector4 colour, Vector3 at) =>
        MeshNode(
          DeviceMesh.upload(device, CuboidShape(size: size).build()),
          RenderMaterial(
            name: name,
            baseColor: LinearColor.fromSrgb(
              colour.x,
              colour.y,
              colour.z,
              colour.w,
            ),
            roughness: 0.8,
          ),
          name: name,
        )..setPositionFrom(at);
    final lens = CameraNode(
      name: 'photo lens',
      projection: const PerspectiveProjection(fieldOfView: 0.9),
    );
    final scene = Scene()
      ..ambientColor = const LinearColor(0.5, 0.55, 0.65)
      ..ambientIntensity = 0.3 * LightNode.legacyUnit
      ..add(
        block(
          'floor',
          Vector3(8.0, 0.1, 8.0),
          Vector4(0.34, 0.38, 0.36, 1.0),
          Vector3(0.0, -0.05, 0.0),
        ),
      )
      ..add(
        block(
          'pillar',
          Vector3(1.0, 3.0, 1.0),
          Vector4(0.7, 0.62, 0.5, 1.0),
          Vector3(1.5, 1.5, -1.0),
        ),
      )
      ..add(
        block(
          'crate',
          Vector3.all(0.8),
          Vector4(0.8, 0.3, 0.2, 1.0),
          Vector3(-1.5, 0.4, 1.0),
        ),
      );
    for (final _Wall(:x, :z, :w, :d) in const <_Wall>[
      _Wall(4.1, 0.0, 0.2, 8.4),
      _Wall(-4.1, 0.0, 0.2, 8.4),
      _Wall(0.0, 4.1, 8.4, 0.2),
      _Wall(0.0, -4.1, 8.4, 0.2),
    ]) {
      scene.add(
        block(
          'wall',
          Vector3(w, 0.4, d),
          Vector4(0.55, 0.57, 0.6, 1.0),
          Vector3(x, 0.2, z),
        ),
      );
    }
    scene
      ..add(lens)
      ..add(
        LightNode(name: 'sun', intensity: 2.8 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.35, -1.0, -0.45)),
      );
    lens
      ..setPosition(0.3, 1.5, 3.2)
      ..lookAt(Vector3(0.0, 1.0, 0.0));

    const width = 640;
    const height = 360;
    final clear = LinearColor.fromSrgb(0.05, 0.05, 0.07);
    final renderer = Renderer.create(device: device);
    final photo = Uint8List(width * height * 4);
    final made = await capturePhoto(
      renderer: renderer,
      scene: scene,
      camera: lens,
      width: width,
      height: height,
      settings: _noBloom,
      clearColor: clear,
      tileWidth: 320,
      tileHeight: 180,
      margin: 16,
      onRows: (rows) => photo.setRange(
        rows.top * width * 4,
        (rows.top + rows.count) * width * 4,
        rows.bytes,
      ),
    );
    final frame = renderer.render(
      width: width,
      height: height,
      scene: scene,
      views: <CameraView>[CameraView(camera: lens, clearColor: clear)],
      settings: photoSettings(_noBloom, PhotoFilter.none, made.exposure).tile,
    );
    final reference = (await renderer.device.readback(
      frame.frame,
    )).buffer.asUint8List();

    String where(int pixel, int channel) {
      final at = pixel * 4 + channel;
      return '(${pixel % width}, ${pixel ~/ width}) channel $channel: '
          '${photo[at]} against ${reference[at]}';
    }

    final differing = <String>[
      for (var i = 0; i < width * height; i++)
        for (var c = 0; c < 3; c++)
          if (photo[i * 4 + c] != reference[i * 4 + c]) where(i, c),
    ];
    // Mutation: draw the window through the crop of the projection
    // (`exact: false` in `Renderer._openWindows`), as tiles were drawn
    // before. The floor at the far wall's foot, (300, 198), sits a few
    // millionths of a metre elsewhere in the bottom-left tile, one tap of
    // the shadow filter lands the other side of the wall's stored depth, and
    // the pixel comes out ten steps brighter than the frame's.
    //
    // Mutation: add the viewport's corner to each window position in the
    // software rasteriser rather than to the pixel's index. Every position
    // in the right-hand and lower tiles rounds another way.
    //
    // Mutation: drop the sub-texel snap in `BoundTexture._sampleLevel`. The
    // composite reads each texel's centre a few hundred-thousandths of a
    // texel off, differently at each target size, and eight pixels of sky
    // over the far wall's top come out a step apart.
    expect(differing, isEmpty);
  });

  test('a capture says what it could not carry over, and puts the camera '
      'back', () async {
    final settings = const RenderSettings(
      bloom: BloomSettings(enabled: false),
      autoExposure: AutoExposureSettings(enabled: true),
      motionBlur: MotionBlurSettings(enabled: true),
    );
    final capture = await _capture(settings, filter: PhotoFilter.noir);
    // Mutation: drop the `finally` in `Renderer.render` that gives a window's
    // camera its projection back. The game's next frame is drawn through the
    // last tile's crop — the bottom-right
    // corner of the picture, magnified to fill the screen.
    expect(capture.camera.projection, isA<PerspectiveProjection>());
    expect(capture.report.tilesX, 3);
    expect(capture.report.tilesY, 3);
    expect(
      capture.report.setAside.join('\n'),
      allOf(contains('auto exposure is held'), contains('motion blur')),
    );
  });

  test('a filter composes onto the game\'s own look', () {
    const game = LookSettings(saturation: 0.8, temperature: -0.2);
    final graded = PhotoFilter.warm.applyTo(game);
    // Mutation: replace the game's look with the filter's. A night level
    // graded cold turns orange under "warm" rather than a little less cold.
    expect(graded.temperature, closeTo(0.15, 1e-12));
    expect(graded.saturation, closeTo(0.84, 1e-12));
    expect(PhotoFilter.named('noir'), same(PhotoFilter.noir));
    expect(PhotoFilter.named('gone in this build'), same(PhotoFilter.none));
  });

  group('PngStripWriter', () {
    Uint8List gradient(int width, int height) {
      final out = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          out
            ..[i] = x * 7 & 0xFF
            ..[i + 1] = y * 11 & 0xFF
            ..[i + 2] = (x ^ y) & 0xFF
            ..[i + 3] = 255 - x;
        }
      }
      return out;
    }

    test('three strips read back as one picture, checksum and all', () {
      const width = 37;
      const height = 23;
      final pixels = gradient(width, height);
      final file = BytesBuilder();
      final writer = PngStripWriter(
        width: width,
        height: height,
        sink: file.add,
      );
      for (final _Strip(:top, :rows) in const <_Strip>[
        _Strip(0, 10),
        _Strip(10, 1),
        _Strip(11, 12),
      ]) {
        writer.addRows(Uint8List.sublistView(pixels, top * width * 4), rows);
      }
      writer.close();
      final bytes = file.toBytes();

      final decoded = decodePng(bytes);
      expect(decoded.width, width);
      expect(decoded.rgba, pixels);

      // The decoder above does not check the Adler-32; zlib does. Mutation:
      // fold the filter bytes out of the running checksum, and a picture
      // that decodes perfectly is refused by every browser.
      final idat = BytesBuilder();
      var at = 8;
      while (at < bytes.length) {
        final length = ByteData.sublistView(bytes, at).getUint32(0);
        final type = String.fromCharCodes(bytes.sublist(at + 4, at + 8));
        if (type == 'IDAT') idat.add(bytes.sublist(at + 8, at + 8 + length));
        at += 12 + length;
      }
      expect(ZLibDecoder().convert(idat.toBytes()), hasLength(height * 149));
    });

    test('a file closed short is refused rather than written damaged', () {
      final writer = PngStripWriter(width: 4, height: 4, sink: (_) {});
      writer.addRows(Uint8List(4 * 2 * 4), 2);
      // Mutation: let `close` write the end with rows missing. The file is a
      // valid-looking PNG that every reader rejects at the end of the data.
      expect(writer.close, throwsStateError);
      expect(() => writer.addRows(Uint8List(4 * 3 * 4), 3), throwsStateError);
    });
  });
}
