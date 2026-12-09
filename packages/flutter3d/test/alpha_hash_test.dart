/// `gfx-16n`: a fourth alpha mode, for foliage and nets.
///
///     flutter test test/alpha_hash_test.dart
///
/// **The choice this removes.** A leaf texture at 40% opacity is either
/// entirely there or entirely gone under a threshold, so a fern comes out as a
/// hard-edged cut-out; blending draws it correctly and wants the geometry
/// sorted, which costs a sort every frame and defeats instancing. Hashed keeps
/// 40% of the *pixels*, in the opaque half, writing depth, with no sorting at
/// all — and that fraction is what this file measures, because "40% of the
/// pixels survive" is the whole claim and a picture of a noisy quad is not.
///
/// The price is noise anywhere the result is not averaged down, and this
/// engine has no temporal accumulation to average it. Said in
/// [MaterialAlphaMode.hashed] rather than discovered.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 96;
const int _height = 96;

/// One flat quad filling most of the frame at [alpha] opacity, unlit and
/// white, on black — so a surviving pixel is white and a discarded one is the
/// background, and counting is not a judgement call.
Future<Uint8List> _draw(
  double alpha,
  MaterialAlphaMode mode, {
  double shift = 0.0,
}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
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
          alphaCutoff: 0.5,
        ),
      )..setPosition(shift, 0.0, 0.0),
    );
  final frame = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: CameraNode()..setPosition(shift, 0.0, 3.0),
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: const RenderSettings(tonemap: false),
  );
  return (await device.readback(frame.frame)).buffer.asUint8List();
}

/// What fraction of the quad's own area survived.
double _survivingFraction(Uint8List rgba) {
  var lit = 0;
  var total = 0;
  for (var at = 0; at < rgba.length; at += 4) {
    total++;
    if (rgba[at + 1] > 128) lit++;
  }
  // The quad covers the middle of the frame; the fraction is of the frame,
  // so a fully opaque draw is the denominator rather than one.
  return lit / total;
}

void main() {
  group('the fraction that survives is the alpha', () {
    late double opaqueArea;

    setUpAll(() async {
      opaqueArea = _survivingFraction(
        await _draw(1.0, MaterialAlphaMode.hashed),
      );
      expect(
        opaqueArea,
        greaterThan(0.3),
        reason: 'the quad has to cover a good part of the frame',
      );
    });

    test('a half-opaque surface keeps about half its pixels', () async {
      final half = _survivingFraction(
        await _draw(0.5, MaterialAlphaMode.hashed),
      );
      expect(half / opaqueArea, closeTo(0.5, 0.08));
    });

    test(
      'a quarter keeps about a quarter, and a fifth about a fifth',
      () async {
        final quarter = _survivingFraction(
          await _draw(0.25, MaterialAlphaMode.hashed),
        );
        final fifth = _survivingFraction(
          await _draw(0.2, MaterialAlphaMode.hashed),
        );
        expect(quarter / opaqueArea, closeTo(0.25, 0.08));
        expect(fifth / opaqueArea, closeTo(0.2, 0.08));
        expect(fifth, lessThan(quarter));
      },
    );

    test('and a threshold cannot do that at all', () async {
      // The comparison the mode exists for. At 40% a cutoff of 0.5 drops the
      // whole surface; at 60% it keeps all of it. There is no setting of a
      // threshold that gives a fern its own density.
      final under = _survivingFraction(
        await _draw(0.4, MaterialAlphaMode.mask),
      );
      final over = _survivingFraction(await _draw(0.6, MaterialAlphaMode.mask));
      expect(under, 0.0);
      expect(over / opaqueArea, closeTo(1.0, 0.01));

      final hashed = _survivingFraction(
        await _draw(0.4, MaterialAlphaMode.hashed),
      );
      expect(hashed / opaqueArea, closeTo(0.4, 0.08));
    });
  });

  group('zero changes in opaque scenes', () {
    test('an opaque material draws what it always drew', () async {
      // The row's own second clause. Nothing about the fourth mode may reach
      // a material that did not ask for it, and the sentinel lives in the
      // same uniform component as the cutoff — so this is the check that the
      // encoding did not leak.
      final a = await _draw(1.0, MaterialAlphaMode.opaque);
      final b = await _draw(1.0, MaterialAlphaMode.opaque);
      expect(a, b);
      // And an opaque surface ignores its alpha: a faint one keeps every
      // pixel, where a leaked hash would keep about 40% of them.
      final faint = await _draw(0.4, MaterialAlphaMode.opaque);
      expect(_survivingFraction(faint), _survivingFraction(a));
    });

    test('a fully opaque hashed surface keeps every pixel', () async {
      // Alpha 1 is never below any noise in [0, 1), so the mode costs a hash
      // and drops nothing — which is what makes it safe on a material whose
      // texture is opaque in places.
      final opaque = _survivingFraction(
        await _draw(1.0, MaterialAlphaMode.opaque),
      );
      final hashed = _survivingFraction(
        await _draw(1.0, MaterialAlphaMode.hashed),
      );
      expect(hashed, closeTo(opaque, 0.001));
    });
  });

  group('the noise travels with the surface', () {
    test('moving the surface moves the pattern with it', () async {
      // **The test that separates a world-anchored hash from a screen-space
      // one.** The quad and the camera move together, so the surface covers
      // exactly the same pixels either way: a hash on screen position would
      // draw the identical frame, and one anchored to the world cannot.
      //
      // Shifted by a third of the hash's own cell — 1/16 of a metre — so the
      // move lands between cells rather than on a multiple of them, which
      // would alias back onto the same pattern.
      final here = await _draw(0.5, MaterialAlphaMode.hashed);
      final moved = await _draw(0.5, MaterialAlphaMode.hashed, shift: 0.0208);

      expect(here, isNot(moved));

      // And the coverage is the same, which is what makes the comparison
      // above mean what it says rather than merely reporting that the quad
      // went somewhere else.
      expect(
        _survivingFraction(moved),
        closeTo(_survivingFraction(here), 0.03),
      );
    });

    test('standing still draws the same frame twice', () async {
      expect(
        await _draw(0.5, MaterialAlphaMode.hashed),
        await _draw(0.5, MaterialAlphaMode.hashed),
      );
    });

    test(
      'a shift of the scene\'s origin leaves the pattern where it was',
      () async {
        // Readiness review §2.1.14. The hash was taken on the scene-space
        // position, so `Scene.shiftOrigin` — which moves every node and the
        // camera by the same amount and the world not at all — re-rolled the
        // pattern of every hashed surface in the frame it happened.
        //
        // Mutation: drop the origin from the anchor (a cutoff of -2 for every
        // hashed draw, as before), or from the pre-draw's copy of the noise
        // alone — about half the pixels change.
        final here = await _drawAt();
        final shifted = await _drawAt(
          move: (scene, _) =>
              scene.shiftOrigin(const WorldPosition(3.0, -1.0, 2.5)),
        );
        // A few pixels may sit on a cell's boundary that the float32 move of
        // the nodes puts a hair either side; a re-rolled pattern is half.
        expect(_differing(here, shifted), lessThan(0.02));
        expect(_survivingFraction(here), greaterThan(0.1));
      },
    );

    test('and so does it where the lit stage makes the cut itself', () async {
      // A surface that writes no depth has no pre-draw: the hash is
      // `ReadSurface`'s, in `surface.glsl`, rather than `depth_predraw.frag`'s.
      // The two are separate copies, and each has to take the origin out.
      //
      // Mutation: drop the origin from the lit stage's copy alone; the
      // pre-draw's copy, which the test above holds, then changes nothing.
      final here = await _drawAt(depthWrite: false);
      final shifted = await _drawAt(
        depthWrite: false,
        move: (scene, _) =>
            scene.shiftOrigin(const WorldPosition(-6.0, 4.0, 11.0)),
      );
      expect(_differing(here, shifted), lessThan(0.02));
      expect(_survivingFraction(here), greaterThan(0.1));
    });

    test('a rebase far from the world\'s start keeps it too', () async {
      // What a large world does: the origin already kilometres out, and
      // `Scene.rebaseAround` moving it again to whole metres under the camera.
      // The frame is the one drawn at the world's start, speck for speck.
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
      // `A1.3`: two levels of detail share the pixels through one pattern,
      // and a pattern that re-rolled with the origin would swap which level
      // covers each pixel for a frame. It is the screen's, so it cannot.
      //
      // Mutation: take the pattern at the scene-space position instead of
      // the pixel — about half the kept pixels change.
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
      expect(_differing(here, shifted), lessThan(0.02));
      expect(_survivingFraction(here), greaterThan(0.1));
    });
  });
}

/// The share of pixels that are kept in one of [a] and [b] and not the other.
double _differing(Uint8List a, Uint8List b) {
  var differ = 0;
  for (var at = 0; at < a.length; at += 4) {
    if ((a[at + 1] > 128) != (b[at + 1] > 128)) differ++;
  }
  return differ / (a.length ~/ 4);
}

/// [_draw]'s quad, half-opaque and hashed unless told otherwise, with the
/// camera in the scene, after [move] has moved the scene's origin when one is
/// given. [depthWrite] off leaves the cut to the lit stage; [lodFade] below
/// one is a level of detail's share of a cross-fade.
Future<Uint8List> _drawAt({
  void Function(Scene scene, CameraNode camera)? move,
  MaterialAlphaMode mode = MaterialAlphaMode.hashed,
  double alpha = 0.5,
  bool depthWrite = true,
  double lodFade = 1.0,
}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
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
}
