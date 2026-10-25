/// Eye-dome lighting: a point cloud shaded by how far each point sits behind
/// the front-most points round it on screen, so a scan without normals
/// reads as a shape — `PointCloudContributor.eyeDome`, off by default.
///
///     dart test test/eye_dome_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 64;

final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

/// A square of [n] × [n] points [side] metres across at depth [z], in [rgb].
PointCloud _square(int n, double side, double z, List<int> rgb) {
  final positions = Float32List(n * n * 3);
  final colors = Uint8List(n * n * 4);
  for (var j = 0; j < n; j++) {
    for (var i = 0; i < n; i++) {
      final k = j * n + i;
      positions
        ..[k * 3] = (i / (n - 1) - 0.5) * side
        ..[k * 3 + 1] = (j / (n - 1) - 0.5) * side
        ..[k * 3 + 2] = z;
      colors
        ..[k * 4] = rgb[0]
        ..[k * 4 + 1] = rgb[1]
        ..[k * 4 + 2] = rgb[2]
        ..[k * 4 + 3] = 255;
    }
  }
  return PointCloud(positions: positions, colors: colors);
}

/// [a] and [b] as one cloud: the shading compares the points of one cloud.
PointCloud _both(PointCloud a, PointCloud b) => PointCloud(
  positions: Float32List.fromList(<double>[...a.positions, ...b.positions]),
  colors: Uint8List.fromList(<int>[...?a.colors, ...?b.colors]),
);

final class _Stage {
  _Stage(List<PointCloud> clouds) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode()
      ..setPosition(0.0, 0.0, 5.0)
      ..lookAt(Vector3.zero());
    scene = Scene()..add(camera);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
    for (final cloud in clouds) {
      final node = PointCloudNode(cloud, pointSize: 3.0);
      scene.add(node);
      final contributor = PointCloudContributor(node);
      contributors.add(contributor);
      renderer.renderSteps.addContributor(contributor);
    }
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;
  final List<PointCloudContributor> contributors = <PointCloudContributor>[];

  set eyeDome(EyeDomeLighting? value) {
    for (final c in contributors) {
      c.eyeDome = value;
    }
  }

  Float32List draw() {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        tonemap: false,
      ),
    );
    return Float32List.fromList(probe.last!);
  }
}

/// Green at every pixel: the white far wall has it, the red patch does not.
List<double> _green(Float32List frame) => <double>[
  for (var p = 0; p < _size * _size; p++) frame[p * 4 + 1],
];

void main() {
  test('off by default', () {
    expect(
      PointCloudContributor(PointCloudNode.live(capacity: 1)).eyeDome,
      isNull,
    );
  });

  test(
    'a wall facing the eye keeps its colour: nothing is behind anything',
    () {
      // Mutation: compare a point with its own cell too, or count an empty
      // cell as nearer; the wall's edge darkens.
      final it = _Stage(<PointCloud>[
        _square(48, 3.0, -1.0, <int>[255, 255, 255]),
      ]);
      final flat = it.draw();
      it.eyeDome = const EyeDomeLighting(strength: 1.0);
      expect(it.draw(), flat);
    },
  );

  test('the wall darkens along the edge of what stands in front of it', () {
    // Mutation: skip `_shadeEyeDome`, or take the step the other way round;
    // the far side of the patch's edge then stays as bright as the corners.
    final it = _Stage(<PointCloud>[
      _both(
        _square(48, 3.0, -1.0, <int>[255, 255, 255]),
        _square(16, 0.8, 2.0, <int>[255, 0, 0]),
      ),
    ]);
    final flat = _green(it.draw());
    it.eyeDome = const EyeDomeLighting(strength: 1.0, radius: 3.0);
    final shaded = _green(it.draw());

    // Where the wall shows in both frames: darker or the same, never lighter.
    var darkened = 0;
    var kept = 0;
    for (var p = 0; p < flat.length; p++) {
      if (flat[p] < 0.5) continue;
      expect(shaded[p], lessThanOrEqualTo(flat[p] + 1e-6));
      if (shaded[p] < flat[p] * 0.6) darkened++;
      if ((shaded[p] - flat[p]).abs() < 1e-6) kept++;
    }
    // A ring round the patch is shaded; the rest of the wall is not. (About
    // three hundred pixels shaded and nine hundred kept at this size.)
    expect(darkened, greaterThan(100));
    expect(kept, greaterThan(darkened * 2));
  });

  test('what stands in front keeps its colour', () {
    final it = _Stage(<PointCloud>[
      _both(
        _square(48, 3.0, -1.0, <int>[255, 255, 255]),
        _square(16, 0.8, 2.0, <int>[255, 0, 0]),
      ),
    ]);
    final flat = it.draw();
    it.eyeDome = const EyeDomeLighting(strength: 1.0, radius: 3.0);
    final shaded = it.draw();
    // The middle of the frame is the red patch, in front of everything.
    final middle = (_size ~/ 2 * _size + _size ~/ 2) * 4;
    expect(flat[middle], greaterThan(0.5));
    expect(flat[middle + 1], lessThan(0.1));
    expect(shaded[middle], flat[middle]);
  });

  test('a change of strength rebuilds the squares', () {
    final it = _Stage(<PointCloud>[
      _both(
        _square(48, 3.0, -1.0, <int>[255, 255, 255]),
        _square(16, 0.8, 2.0, <int>[255, 0, 0]),
      ),
    ]);
    it.eyeDome = const EyeDomeLighting(strength: 0.2, radius: 3.0);
    final light = _green(it.draw()).fold(0.0, (a, b) => a + b);
    it.eyeDome = const EyeDomeLighting(strength: 2.0, radius: 3.0);
    final strong = _green(it.draw()).fold(0.0, (a, b) => a + b);
    expect(strong, lessThan(light));
  });
}
