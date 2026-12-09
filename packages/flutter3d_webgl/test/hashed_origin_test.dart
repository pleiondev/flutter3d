/// A shift of the scene's origin leaves every hashed speck and every
/// cross-fade's share of the pixels where it was, on the GPU's own shaders.
///
///     flutter test --platform chrome test/hashed_origin_test.dart
///
/// `test/alpha_hash_test.dart` in `flutter3d` holds the same claim on the
/// software rasteriser, which transcribes `HashedAlphaNoise` and the fade's
/// pattern; this holds it on the GLSL those were transcribed from, as this
/// backend's tables carry it. Readiness review §2.1.14: the noise was taken
/// on the scene-space position, so `Scene.shiftOrigin` — which moves every
/// node and the camera and the world not at all — re-rolled the pattern of
/// every hashed surface in the frame it happened.
///
/// Mutation: take the origin out of the anchor (`_hashedCutoffAt` answering
/// -2 whatever the origin) — about half the pixels of each hashed case
/// change.
@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 96;
const int _height = 96;

void main() {
  test('a hashed surface keeps its pattern through a shift', () async {
    final here = await _drawAt();
    final shifted = await _drawAt(
      move: (scene, _) =>
          scene.shiftOrigin(const WorldPosition(3.0, -1.0, 2.5)),
    );
    expect(_kept(here), greaterThan(0.1));
    expect(_differing(here, shifted), lessThan(0.02));
  });

  test('and where the lit stage makes the cut itself', () async {
    // No depth written, so no pre-draw: the noise is `surface.glsl`'s copy
    // rather than `depth_predraw.frag`'s.
    final here = await _drawAt(depthWrite: false);
    final shifted = await _drawAt(
      depthWrite: false,
      move: (scene, _) =>
          scene.shiftOrigin(const WorldPosition(-6.0, 4.0, 11.0)),
    );
    expect(_kept(here), greaterThan(0.1));
    expect(_differing(here, shifted), lessThan(0.02));
  });

  test('a rebase kilometres out draws the frame drawn at home', () async {
    final home = await _drawAt();
    final far = await _drawAt(
      move: (scene, camera) {
        scene.shiftOrigin(const WorldPosition(40000.0, 0.0, -25000.0));
        expect(scene.rebaseAround(camera, beyond: 1.0), isTrue);
      },
    );
    expect(_differing(home, far), lessThan(0.02));
  });

  test('a cross-fade splits the same pixels after a shift', () async {
    final here = await _drawAt(
      mode: MaterialAlphaMode.opaque,
      alpha: 1.0,
      lodFade: 0.5,
    );
    final shifted = await _drawAt(
      mode: MaterialAlphaMode.opaque,
      alpha: 1.0,
      lodFade: 0.5,
      move: (scene, _) =>
          scene.shiftOrigin(const WorldPosition(3.0, -1.0, 2.5)),
    );
    expect(_kept(here), greaterThan(0.1));
    expect(_differing(here, shifted), lessThan(0.02));
  });
}

/// The share of the frame's pixels that the surface covers.
double _kept(Uint8List rgba) {
  var lit = 0;
  for (var at = 0; at < rgba.length; at += 4) {
    if (rgba[at + 1] > 128) lit++;
  }
  return lit / (rgba.length ~/ 4);
}

/// The share of pixels that are kept in one of [a] and [b] and not the other.
/// A few may sit on a cell's boundary that the float32 move of the nodes puts
/// a hair either side; a re-rolled pattern is about half.
double _differing(Uint8List a, Uint8List b) {
  var differ = 0;
  for (var at = 0; at < a.length; at += 4) {
    if ((a[at + 1] > 128) != (b[at + 1] > 128)) differ++;
  }
  return differ / (a.length ~/ 4);
}

/// A white unlit quad filling most of the frame on black, half-opaque and
/// hashed unless told otherwise, after [move] has moved the scene's origin.
Future<Uint8List> _drawAt({
  void Function(Scene scene, CameraNode camera)? move,
  MaterialAlphaMode mode = MaterialAlphaMode.hashed,
  double alpha = 0.5,
  bool depthWrite = true,
  double lodFade = 1.0,
}) async {
  final device = await WebGlDevice.open(
    width: _width,
    height: _height,
    sources: webGlEngineShaders,
  );
  try {
    TextureHandle texel(List<int> rgba) => device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(Uint8List.fromList(rgba)),
    );
    final renderer = Renderer.create(
      device: device,
      fallbackAlbedo: texel(<int>[255, 255, 255, 255]),
      fallbackNormal: texel(<int>[128, 128, 255, 255]),
    );
    final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(3.0, 3.0, 0.1)).build(),
          ),
          RenderMaterial(
            name: 'leaf',
            baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, alpha),
            lighting: LightingModel.unlit,
            alphaMode: mode,
            depthWrite: depthWrite,
          ),
        )..lodFade = lodFade,
      )
      ..add(camera);
    move?.call(scene, camera);
    final frame = renderer.render(
      width: _width,
      height: _height,
      scene: scene,
      views: <CameraView>[
        CameraView(
          camera: camera,
          clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
        ),
      ],
      settings: const RenderSettings(tonemap: false),
    );
    return (await device.readback(frame.frame)).buffer.asUint8List();
  } finally {
    device.dispose();
  }
}
