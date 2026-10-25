/// The node mask: `MeshNode.maskColor` where the scene shows the node, read
/// by `FullscreenEffect(readsNodeMask: true)`.
///
///     dart test test/node_mask_test.dart
///
/// Two cubes side by side, the left one marked. The effect paints the mask
/// itself over the frame, so the pixels say what a pass of an application's
/// own would read.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 32;

/// The node mask, as it is: what the effect was handed.
final class _ShowMask extends CpuFragmentShader {
  const _ShowMask();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final mask = b.textures[FullscreenEffect.nodeMaskSlot]?.sample(v[0], v[1]);
    if (mask == null) return Vector4(0.0, 0.0, 1.0, 1.0);
    return Vector4(mask.x, mask.y, mask.z, 1.0);
  }
}

final class _Rig {
  _Rig({required bool reads, LinearColor? mark}) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'ShowMask': const CpuStage.fragment(_ShowMask()),
      }),
    );
    renderer = Renderer.create(device: device)
      ..renderSteps.addNode(
        FullscreenEffect.present(
          name: 'show mask',
          shader: device.shaders['ShowMask']!,
          readsNodeMask: reads,
        ),
      );
    MeshNode cube(double x) => MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(0.8)).build()),
      RenderMaterial(
        name: 'cube',
        lighting: LightingModel.unlit,
        baseColor: LinearColor(0.5, 0.5, 0.5),
      ),
    )..setPosition(x, 0.0, 0.0);
    scene
      ..add(cube(-0.6)..maskColor = mark)
      ..add(cube(0.6))
      ..add(camera);
  }

  late final CpuDevice device;
  late final Renderer renderer;
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()..setPosition(0.0, 0.0, 3.0);

  List<CameraView> get views => <CameraView>[CameraView(camera: camera)];

  /// The frame, and its pixels as RGBA bytes.
  Future<({FrameResult result, ByteData bytes})> render() async {
    final result = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: views,
    );
    return (result: result, bytes: await device.readback(result.frame));
  }

  /// Every pass the frame registered, run or culled.
  List<String> registered() {
    final plan = renderer.planFrame(scene: scene, views: views);
    return <String>[
      for (final node in plan.order) node.name,
      for (final node in plan.culled) node.name,
    ];
  }
}

/// The red, green and blue at pixel ([x], [y]).
List<int> _rgb(ByteData bytes, int x, int y) {
  final at = (y * _size + x) * 4;
  return <int>[
    bytes.getUint8(at),
    bytes.getUint8(at + 1),
    bytes.getUint8(at + 2),
  ];
}

void main() {
  // The left cube's centre, the right one's, and a corner of empty frame.
  const left = (x: 9, y: 16);
  const right = (x: 22, y: 16);
  const empty = (x: 1, y: 1);

  test('a marked node writes its colour where it shows, as it is', () async {
    final frame = await _Rig(
      reads: true,
      mark: LinearColor(1.0, 0.5, 0.0),
    ).render();
    expect(frame.result.passes.map((p) => p.name), contains('node mask'));
    final marked = _rgb(frame.bytes, left.x, left.y);
    expect(marked[0], 255);
    // Data, not a display colour: a half is written as a half, where an
    // sRGB encoding would have made it 188.
    expect(marked[1], closeTo(128, 1));
    expect(marked[2], 0);
    expect(_rgb(frame.bytes, right.x, right.y), <int>[0, 0, 0]);
    expect(_rgb(frame.bytes, empty.x, empty.y), <int>[0, 0, 0]);
  });

  test('with nothing marked the reader is handed a transparent mask', () async {
    final frame = await _Rig(reads: true).render();
    expect(
      frame.result.passes.map((p) => p.name),
      isNot(contains('node mask')),
    );
    expect(_rgb(frame.bytes, left.x, left.y), <int>[0, 0, 0]);
  });

  test('a frame with no reader registers no node mask', () {
    final marked = LinearColor(1.0, 0.0, 0.0);
    expect(
      _Rig(reads: false, mark: marked).registered(),
      isNot(contains('node mask')),
    );
    expect(_Rig(reads: true, mark: marked).registered(), contains('node mask'));
  });

  test('an effect that does not ask binds no mask', () async {
    // The stage paints blue when the slot is empty.
    final frame = await _Rig(
      reads: false,
      mark: LinearColor(1.0, 0.0, 0.0),
    ).render();
    expect(_rgb(frame.bytes, left.x, left.y), <int>[0, 0, 255]);
  });
}
