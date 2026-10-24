/// `ModelStudio` drawing a decoded model on the software rasteriser — the
/// stills and turns `flutter3d render` writes for a catalogue, with no GPU.
///
///     dart test test/render_model_test.dart
///
/// The device-free half (the animated PNG, the alpha) is
/// `flutter3d_model_core/test/render_model_test.dart`.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_model_core/flutter3d_model_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

CpuDevice device(int width, int height) => CpuDevice(
  width: width,
  height: height,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// A one-metre box painted by a one-pixel image of [rgb] over a white base
/// colour, so only the texture can make it that colour; and, when [marker],
/// a small blue box stuck to its `+X` side, which tells one side of the
/// model from another.
PlainModelDocument box({
  List<int> rgb = const <int>[230, 30, 20],
  bool marker = false,
  Uint8List? image,
}) => PlainModelDocument(
  surfaces: <ModelSurface>[
    ModelSurface(
      mesh: CuboidShape().build(layout: VertexLayout.standard),
      materialIndex: 0,
      name: 'box',
    ),
    if (marker)
      ModelSurface(
        mesh: CuboidShape(size: Vector3.all(0.4))
            .build(layout: VertexLayout.standard)
            .transformed(Matrix4.translationValues(0.7, 0, 0)),
        materialIndex: 1,
        name: 'marker',
      ),
  ],
  materials: <SurfaceMaterial>[
    SurfaceMaterial(
      name: 'painted',
      baseColorTexture: const TextureBinding(imageIndex: 0),
    ),
    SurfaceMaterial(
      name: 'blue',
      baseColor: LinearColor.fromSrgb(0.1, 0.2, 0.9, 1),
    ),
  ],
  images: <EncodedImage>[
    EncodedImage(
      bytes:
          image ??
          encodeCompressedPng(1, 1, Uint8List.fromList(<int>[...rgb, 255])),
      mimeType: 'image/png',
    ),
  ],
  nodes: <ModelNode>[
    ModelNode(name: 'product', surfaces: <int>[0, if (marker) 1]),
  ],
);

/// The RGBA of pixel ([x], [y]) of a [width]-wide picture.
List<int> at(Uint8List rgba, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return rgba.sublist(i, i + 4);
}

void main() {
  test(
    'a still draws the model in its texture, over a transparent page',
    () async {
      // Mutation: leave the base-colour map off the material, and the box is
      // the white base colour lit, not red; clear opaque, and the corner is
      // black where a page should show through.
      final gpu = device(48, 48);
      final studio = await ModelStudio.open(
        box(),
        device: gpu,
        width: 48,
        height: 48,
      );
      final still = await studio.shoot();
      studio.dispose();

      final middle = at(still, 48, 24, 24);
      expect(middle[3], 255, reason: 'the model is opaque');
      expect(middle[0], greaterThan(middle[1] + 60), reason: 'red: $middle');
      expect(middle[0], greaterThan(middle[2] + 60), reason: 'red: $middle');
      expect(at(still, 48, 0, 0)[3], 0, reason: 'the page shows at a corner');
      expect(studio.warnings, isEmpty);
    },
  );

  test('the model fills the narrower side and touches no edge', () async {
    // Mutation: fit the sphere to the vertical field alone, and a tall
    // picture cuts the box off at its sides.
    for (final (w, h) in <(int, int)>[(64, 24), (24, 64)]) {
      final studio = await ModelStudio.open(
        box(),
        device: device(w, h),
        width: w,
        height: h,
      );
      final still = await studio.shoot();
      studio.dispose();
      var edge = 0;
      var covered = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (at(still, w, x, y)[3] == 0) continue;
          covered++;
          if (x == 0 || y == 0 || x == w - 1 || y == h - 1) edge++;
        }
      }
      expect(edge, 0, reason: '$w×$h: the box reaches the frame');
      expect(
        covered,
        greaterThan(w * h ~/ 10),
        reason: '$w×$h: the box is a speck',
      );
    }
  });

  test(
    'a turntable turns: the marker crosses from one side to the other',
    () async {
      // Mutation: keep the yaw fixed across frames, and every frame is the
      // same picture.
      final studio = await ModelStudio.open(
        box(marker: true),
        device: device(40, 40),
        width: 40,
        height: 40,
      );
      final frames = await studio.turntable(frames: 4, pitch: 0);
      studio.dispose();
      expect(frames, hasLength(4));

      /// Where the blue marker's pixels sit across the frame, as a mean column.
      double? blueColumn(Uint8List rgba) {
        var sum = 0;
        var count = 0;
        for (var y = 0; y < 40; y++) {
          for (var x = 0; x < 40; x++) {
            final p = at(rgba, 40, x, y);
            if (p[3] > 0 && p[2] > p[0] + 40 && p[2] > p[1]) {
              sum += x;
              count++;
            }
          }
        }
        return count == 0 ? null : sum / count;
      }

      // From the front the marker on +X is on the right; half a turn later,
      // from the back, it is on the left.
      final front = blueColumn(frames[0]);
      final back = blueColumn(frames[2]);
      expect(front, isNotNull, reason: 'no marker from the front');
      expect(back, isNotNull, reason: 'no marker from the back');
      expect(front!, greaterThan(22));
      expect(back!, lessThan(18));
    },
  );

  test('an image nothing decodes is said, and the model still draws', () async {
    // Mutation: let the decode failure escape, and one broken texture loses
    // a whole catalogue's run.
    final studio = await ModelStudio.open(
      box(image: Uint8List.fromList(<int>[1, 2, 3, 4])),
      device: device(32, 32),
      width: 32,
      height: 32,
    );
    final still = await studio.shoot();
    studio.dispose();
    expect(studio.warnings.single, contains('images[0]'));
    expect(at(still, 32, 16, 16)[3], 255);
  });

  test('a still is the same bytes every time', () async {
    // Mutation: anything time- or order-dependent on the render path, and
    // a catalogue built twice differs.
    Future<Uint8List> once() async {
      final studio = await ModelStudio.open(
        box(marker: true),
        device: device(24, 24),
        width: 24,
        height: 24,
      );
      final png = await studio.shootPng();
      studio.dispose();
      return png;
    }

    expect(await once(), await once());
  });
}
