/// A still with a transparent background: `PhotoAlpha.keep` on
/// `capturePhoto`, `savePhoto` and `capturePhotoImage`.
///
///     flutter test test/photo_alpha_test.dart
///
/// A photo was always opaque, which is right for a screenshot and wrong for
/// a product cut out to lay over a page: the sky came along as a box of the
/// clear colour. Kept, the alpha is the frame's coverage, the colour is
/// premultiplied by it in the rows and in the image, and the PNG holds it
/// unpremultiplied as the format says.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 32;
const int _height = 24;

const RenderSettings _plain = RenderSettings(
  bloom: BloomSettings(enabled: false),
  look: LookSettings(dither: 0.0),
);

/// A red box in the middle of the picture and nothing round it.
({Renderer renderer, Scene scene, CameraNode camera}) _studio() {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode(
    projection: const PerspectiveProjection(fieldOfView: 0.9),
  )..setPosition(0.0, 0.0, 4.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(lighting: LightingModel.unlit)
          ..baseColor = const LinearColor(1.0, 0.0, 0.0, 1.0),
      ),
    )
    ..add(camera);
  return (
    renderer: Renderer.create(device: device),
    scene: scene,
    camera: camera,
  );
}

/// The whole picture [capturePhoto] hands over, and what its rows said.
Future<(Uint8List, List<PhotoAlpha>)> _capture(PhotoAlpha alpha) async {
  final studio = _studio();
  final pixels = Uint8List(_width * _height * 4);
  final said = <PhotoAlpha>[];
  await capturePhoto(
    renderer: studio.renderer,
    scene: studio.scene,
    camera: studio.camera,
    width: _width,
    height: _height,
    settings: _plain,
    alpha: alpha,
    onRows: (PhotoRows rows) {
      said.add(rows.alpha);
      pixels.setAll(rows.top * rows.width * 4, rows.bytes);
    },
  );
  return (pixels, said);
}

List<int> _at(Uint8List rgba, int x, int y) {
  final at = (y * _width + x) * 4;
  return rgba.sublist(at, at + 4);
}

void main() {
  test('kept, the corner is transparent and the box is opaque red', () async {
    // Mutation: write 255 into every alpha whatever was asked, as before —
    // the corner comes back opaque.
    final (pixels, said) = await _capture(PhotoAlpha.keep);
    expect(said, everyElement(PhotoAlpha.keep));
    expect(_at(pixels, 0, 0), <int>[0, 0, 0, 0]);
    final middle = _at(pixels, _width ~/ 2, _height ~/ 2);
    expect(middle[3], 255);
    expect(middle[0], greaterThan(200));
    // Premultiplied everywhere: no channel above its pixel's alpha.
    for (var i = 0; i < pixels.length; i += 4) {
      expect(pixels[i], lessThanOrEqualTo(pixels[i + 3]));
      expect(pixels[i + 1], lessThanOrEqualTo(pixels[i + 3]));
      expect(pixels[i + 2], lessThanOrEqualTo(pixels[i + 3]));
    }
  });

  test('by default the photo is opaque, as it was', () async {
    final (pixels, said) = await _capture(PhotoAlpha.opaque);
    expect(said, everyElement(PhotoAlpha.opaque));
    expect(_at(pixels, 0, 0)[3], 255);
  });

  test('savePhoto writes the cut-out as a PNG with its alpha', () async {
    // Mutation: hand `PngStripWriter` the rows premultiplied, or leave
    // `alpha` off the capture — the corner is opaque in the file.
    final studio = _studio();
    final shelf = MemoryPhotoShelf();
    final taken = await savePhoto(
      renderer: studio.renderer,
      scene: studio.scene,
      camera: studio.camera,
      width: _width,
      height: _height,
      shelf: shelf,
      name: 'cut.png',
      settings: _plain,
      alpha: PhotoAlpha.keep,
    );
    expect(taken.saved.kept, isTrue);
    final decoded = decodePng(shelf.photos['cut.png']!);
    expect(_at(decoded.rgba, 0, 0)[3], 0);
    final middle = _at(decoded.rgba, _width ~/ 2, _height ~/ 2);
    expect(middle[3], 255);
    expect(middle[0], greaterThan(200));
  });

  test('capturePhotoImage keeps the alpha for an image over a page', () async {
    final studio = _studio();
    final image = await capturePhotoImage(
      renderer: studio.renderer,
      scene: studio.scene,
      camera: studio.camera,
      width: _width,
      height: _height,
      settings: _plain,
      alpha: PhotoAlpha.keep,
    );
    addTearDown(image.dispose);
    final rgba = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!.buffer.asUint8List();
    expect(_at(rgba, 0, 0)[3], 0);
    expect(_at(rgba, _width ~/ 2, _height ~/ 2)[3], 255);
  });

  test('PhotoAlpha is an open set, named', () {
    expect(PhotoAlpha.values, <PhotoAlpha>[PhotoAlpha.opaque, PhotoAlpha.keep]);
    expect(PhotoAlpha.byName('keep'), same(PhotoAlpha.keep));
    expect(PhotoAlpha.byName('later'), isNull);
  });
}
