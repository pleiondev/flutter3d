/// The real world in front of the virtual one: an AR runtime's depth image
/// hiding what the scene drew behind it.
///
///     flutter test test/environment_occlusion_test.dart
///
/// The software rasteriser, because the claim is about pixels: a wall two
/// metres away, a depth image that puts the room nearer than it on one side
/// and farther (or nowhere) on the other, and the frame shows the wall only
/// where the room is behind it.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 32;
const int _height = 16;

/// A wall filling the view two metres in front of the camera, unlit white,
/// so every pixel of it is the same bright grey once tone mapped and every
/// hidden one is black.
({Scene scene, CameraNode camera}) _wall(GraphicsDevice device) {
  final camera = CameraNode()..setPosition(0.0, 0.0, 2.0);
  final scene = Scene()
    ..add(camera)
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(20.0, 20.0, 0.01)).build(),
        ),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: const LinearColor(1.0, 1.0, 1.0),
        ),
      ),
    );
  return (scene: scene, camera: camera);
}

/// The frame drawn through [views] (one camera across the target unless
/// given) with [depth] uploaded, and with the occlusion node or without it.
Future<Uint8List> _frame({
  EnvironmentDepth? depth,
  List<EnvironmentDepth> depths = const <EnvironmentDepth>[],
  bool occlude = true,
  double feather = 0.05,
  int views = 1,
}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
  final world = _wall(device);
  final environment = EnvironmentDepthNode()
    ..depth = depth
    ..depths = depths;
  renderer.renderSteps.addNode(environment);
  if (occlude) {
    renderer.renderSteps.addNode(
      EnvironmentOcclusionNode(environment: environment, feather: feather),
    );
  }
  final result = renderer.render(
    width: _width,
    height: _height,
    scene: world.scene,
    views: <CameraView>[
      for (var i = 0; i < views; i++)
        CameraView(
          camera: world.camera,
          viewportFraction: ViewportRect(i / views, 0.0, 1 / views, 1.0),
          clearColor: const LinearColor(0.0, 0.0, 0.0, 0.0),
        ),
    ],
    settings: const RenderSettings(bloom: BloomSettings(enabled: false)),
  );
  final bytes = await device.readback(result.frame);
  return Uint8List.fromList(<int>[
    for (var i = 0; i < _width * _height * 4; i++) bytes.getUint8(i),
  ]);
}

/// The red byte at [x], [y].
int _red(Uint8List pixels, int x, int y) => pixels[(y * _width + x) * 4];

/// The alpha byte at [x], [y].
int _alpha(Uint8List pixels, int x, int y) => pixels[(y * _width + x) * 4 + 3];

/// A depth image of one row: [left] metres over the left half, [right] over
/// the right.
EnvironmentDepth _halves(double left, double right, {int view = 0}) =>
    EnvironmentDepth(
      width: 2,
      height: 1,
      distances: Float32List.fromList(<double>[left, right]),
      view: view,
    );

void main() {
  test('the room nearer than the wall hides it, and only there', () async {
    // Mutation: compare the other way round, and the half the room is
    // behind goes black instead.
    final pixels = await _frame(depth: _halves(1.0, double.infinity));
    expect(_red(pixels, 4, 8), lessThan(8), reason: 'a hand a metre away');
    expect(
      _alpha(pixels, 4, 8),
      lessThan(8),
      reason: 'the camera shows through',
    );
    expect(
      _red(pixels, 27, 8),
      greaterThan(200),
      reason: 'nothing measured there',
    );
    expect(_alpha(pixels, 27, 8), greaterThan(250));
  });

  test('without the node the depth hides nothing', () async {
    // Mutation: none to make — this is what a frame was before the node.
    final pixels = await _frame(
      depth: _halves(1.0, double.infinity),
      occlude: false,
    );
    expect(_red(pixels, 4, 8), greaterThan(200));
    expect(_red(pixels, 27, 8), greaterThan(200));
  });

  test(
    'a room behind the wall, or measured as nought, hides nothing',
    () async {
      // Mutation: treat nought as a distance, and the unmeasured half is
      // hidden by a room at the camera.
      final pixels = await _frame(depth: _halves(3.0, 0.0));
      expect(_red(pixels, 4, 8), greaterThan(200));
      expect(_red(pixels, 27, 8), greaterThan(200));
    },
  );

  test('the wall fades over the feather behind the room', () async {
    // The wall is at two metres; a room at 1.9 with a feather of 0.2 leaves
    // half of it. Mutation: a hard test, and it is all or nothing.
    final pixels = await _frame(depth: _halves(1.9, 1.9), feather: 0.2);
    expect(_alpha(pixels, 16, 8), inInclusiveRange(118, 138));
    expect(
      () => EnvironmentOcclusionNode(
        environment: EnvironmentDepthNode(),
        feather: 0.0,
      ),
      throwsArgumentError,
    );
  });

  test('the image is read from the top, and placed by fromView', () async {
    // A column: the top row near, the bottom row unmeasured. Mutation: read
    // the image from the bottom, and the bottom half is hidden instead.
    final column = EnvironmentDepth(
      width: 1,
      height: 2,
      distances: Float32List.fromList(<double>[1.0, double.infinity]),
    );
    final pixels = await _frame(depth: column);
    expect(_red(pixels, 16, 3), lessThan(8));
    expect(_red(pixels, 16, 12), greaterThan(200));

    // The same column turned on its side by fromView: the view's u reads the
    // image's v. Mutation: ignore fromView, and the halves are top and
    // bottom again.
    final turned = EnvironmentDepth(
      width: 1,
      height: 2,
      distances: Float32List.fromList(<double>[1.0, double.infinity]),
      fromView: Float32List.fromList(<double>[0, 0, 0.5, 1, 0, 0]),
    );
    final sideways = await _frame(depth: turned);
    expect(_red(sideways, 4, 12), lessThan(8));
    expect(_red(sideways, 27, 3), greaterThan(200));
    expect(
      () => EnvironmentDepth(
        width: 1,
        height: 1,
        distances: Float32List(1),
        fromView: Float32List(4),
      ),
      throwsArgumentError,
    );
  });

  test('only the view the depth was measured from is hidden', () async {
    // Two views side by side, the depth measured from the second. Mutation:
    // read the image across the whole picture, and the first view is hidden
    // too.
    final pixels = await _frame(depth: _halves(1.0, 1.0, view: 1), views: 2);
    expect(_red(pixels, 8, 8), greaterThan(200), reason: 'the first view');
    expect(_red(pixels, 24, 8), lessThan(8), reason: 'the second view');
  });

  test('each eye is hidden by its own depth', () async {
    // Two eyes, each measured: the left eye's room near on its left half,
    // the right eye's near on its right half. Mutation: hide by the first
    // depth alone, and the right eye shows the wall all across.
    final pixels = await _frame(
      depths: <EnvironmentDepth>[
        _halves(1.0, double.infinity),
        _halves(double.infinity, 1.0, view: 1),
      ],
      views: 2,
    );
    expect(_red(pixels, 3, 8), lessThan(8), reason: "left eye's left");
    expect(_red(pixels, 12, 8), greaterThan(200), reason: "left eye's right");
    expect(_red(pixels, 19, 8), greaterThan(200), reason: "right eye's left");
    expect(_red(pixels, 28, 8), lessThan(8), reason: "right eye's right");

    // The per-eye list stands in for the single depth when both are set.
    // Mutation: read `depth` first, and the left eye is hidden all across.
    final both = await _frame(
      depth: _halves(1.0, 1.0),
      depths: <EnvironmentDepth>[_halves(double.infinity, 1.0)],
      views: 2,
    );
    expect(_red(both, 3, 8), greaterThan(200));
    expect(_red(both, 12, 8), lessThan(8));
  });
}
