/// Eye-dome lighting per pixel: `RenderSettings.eyeDome` shades the whole
/// picture by the surface buffer's depth, off by default, so a mesh in front
/// of a cloud darkens the points behind its edge as a step in one surface
/// darkens the far side of the step.
///
///     dart test test/eye_dome_pixels_test.dart
///
/// A red box in front of a green wall, both flat and unlit, the camera
/// looking down the middle: the only shading the picture can show is the
/// one under test.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 48;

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

final class _Stage {
  _Stage({bool cloudWall = false}) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    front = MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(2.0)).build()),
      RenderMaterial(
        name: 'front',
        lighting: LightingModel.unlit,
        baseColor: const LinearColor(1, 0, 0),
      ),
      name: 'front',
    )..setPosition(0.0, 0.0, -4.0);
    camera = CameraNode()..lookAt(Vector3(0.0, 0.0, -1.0));
    scene = Scene()
      ..add(front)
      ..add(camera);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
    if (cloudWall) {
      // A wall of points, a dense grid of green squares that overlap.
      const n = 120;
      final positions = Float32List(n * n * 3);
      final colors = Uint8List(n * n * 4);
      for (var j = 0; j < n; j++) {
        for (var i = 0; i < n; i++) {
          final k = j * n + i;
          positions
            ..[k * 3] = (i / (n - 1) - 0.5) * 12.0
            ..[k * 3 + 1] = (j / (n - 1) - 0.5) * 12.0
            ..[k * 3 + 2] = -8.0;
          colors
            ..[k * 4 + 1] = 255
            ..[k * 4 + 3] = 255;
        }
      }
      final node = PointCloudNode(
        PointCloud(positions: positions, colors: colors),
        pointSize: 0.25,
        sizing: PointSizing.scene,
      );
      scene.add(node);
      cloud = PointCloudContributor(node);
      renderer.renderSteps.addContributor(cloud!);
    } else {
      scene.add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(20.0, 20.0, 0.2)).build(),
          ),
          RenderMaterial(
            name: 'wall',
            lighting: LightingModel.unlit,
            baseColor: const LinearColor(0, 1, 0),
          ),
          name: 'wall',
        )..setPosition(0.0, 0.0, -8.0),
      );
    }
  }

  late final CpuDevice device;
  late final MeshNode front;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;
  PointCloudContributor? cloud;
  FrameResult? result;

  Float32List frame(EyeDomeLighting? eyeDome) {
    result = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        bloom: const BloomSettings(enabled: false),
        tonemap: false,
        eyeDome: eyeDome,
      ),
    );
    return Float32List.fromList(probe.last!);
  }
}

/// The red and green of the middle row's pixel [x].
({double r, double g}) _at(Float32List frame, int x) {
  final i = ((_size ~/ 2) * _size + x) * 4;
  return (r: frame[i], g: frame[i + 1]);
}

/// The first column right of the middle that is not the red box.
int _edge(Float32List frame) {
  for (var x = _size ~/ 2; x < _size; x++) {
    if (_at(frame, x).r < 0.5) return x;
  }
  throw StateError('the box fills the row');
}

const EyeDomeLighting _dome = EyeDomeLighting(strength: 1.0, radius: 2.0);

void main() {
  test('off by default, and off draws the picture it always drew', () {
    expect(const RenderSettings().eyeDome, isNull);
    final it = _Stage();
    final before = it.frame(null);
    expect(
      it.result!.skipped.map((SkippedPass s) => s.name),
      contains('eye dome'),
    );
    expect(it.frame(const EyeDomeLighting(strength: 0.0)), before);
  });

  test('the far side of a silhouette darkens; the near side and a flat '
      'face keep their colour', () {
    // Mutation: drop the node's draw (provide the scene unshaded) — the wall
    // beside the box keeps its green; take the step the other way round —
    // the box's own edge darkens and the wall does not.
    final it = _Stage();
    final flat = it.frame(null);
    final shaded = it.frame(_dome);
    expect(
      it.result!.passes.map((FramePass p) => p.name),
      contains('eye dome'),
    );
    final edge = _edge(flat);
    // The wall a pixel past the box's edge, two metres behind it.
    expect(_at(shaded, edge).g, lessThan(_at(flat, edge).g * 0.5));
    // The box's own last column, in front of the wall: untouched.
    expect(_at(shaded, edge - 1).r, _at(flat, edge - 1).r);
    // The box's middle and the wall's far corner: flat, untouched.
    expect(_at(shaded, _size ~/ 2).r, _at(flat, _size ~/ 2).r);
    expect(_at(shaded, _size - 1).g, _at(flat, _size - 1).g);
  });

  test('a stronger setting darkens more, a wider radius reaches further', () {
    final it = _Stage();
    final flat = it.frame(null);
    final edge = _edge(flat);
    final weak = _at(
      it.frame(const EyeDomeLighting(strength: 0.05, radius: 2.0)),
      edge,
    ).g;
    final strong = _at(
      it.frame(const EyeDomeLighting(strength: 0.5, radius: 2.0)),
      edge,
    ).g;
    expect(strong, lessThan(weak));
    final narrow = _at(
      it.frame(const EyeDomeLighting(strength: 1.0, radius: 1.0)),
      edge + 3,
    ).g;
    final wide = _at(
      it.frame(const EyeDomeLighting(strength: 1.0, radius: 6.0)),
      edge + 3,
    ).g;
    expect(narrow, _at(flat, edge + 3).g);
    expect(wide, lessThan(narrow));
  });

  test('a mesh shades the cloud behind it, which the host cannot', () {
    // The host's shading compares a point with its own cloud only: the
    // points beside the box are as green as the rest. Per pixel they are
    // behind the box's edge and darken.
    final it = _Stage(cloudWall: true);
    final flat = it.frame(null);
    final edge = _edge(flat);
    it.cloud!.eyeDome = _dome;
    final host = it.frame(null);
    expect(_at(host, edge + 1).g, closeTo(_at(flat, edge + 1).g, 1e-6));
    it.cloud!.eyeDome = null;
    final pixels = it.frame(_dome);
    expect(_at(pixels, edge).g, lessThan(_at(flat, edge).g * 0.5));
  });

  test('settings compare by value and copy it', () {
    const settings = RenderSettings(eyeDome: _dome);
    expect(settings.copyWith(), settings);
    expect(settings.copyWith().eyeDome, _dome);
    expect(settings.copyWith(clearEyeDome: true).eyeDome, isNull);
    expect(settings, isNot(const RenderSettings()));
    expect(settings.hashCode, const RenderSettings(eyeDome: _dome).hashCode);
  });
}
