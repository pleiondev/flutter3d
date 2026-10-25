/// `ReflectionProbeNode.box` — `F1`: a probe's reflection projected onto
/// the room's walls, drawn as the lit stage draws it.
///
///     dart test test/probe_box_projection_test.dart
///
/// **A mirror beside a wall.** The room is eight metres a side, each wall
/// its own colour, with a probe at its centre. A small polished slab stands
/// half a metre from the red +X wall, facing +Z, and the camera looks at it
/// so that it reflects along (0.6, 0, 0.8). Read from the probe's centre by
/// direction alone, that direction meets the blue +Z wall first; followed
/// from the slab, it meets the red wall half a metre away. Which colour the
/// mirror shows is the whole test.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 32;

/// Copies the lit scene out as floats before the composite.
final class _Hdr extends RenderNode {
  _Hdr(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'probe box hdr';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.frame,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    last = _device.readHdrPixels(
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

/// The centre pixel, red, green, blue, of the mirror in the room, its probe
/// given [box].
List<double> _mirror({ProbeBox? box, double turn = 0.0}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  MeshNode wall(Vector3 size, Vector3 at, LinearColor colour) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    RenderMaterial(lighting: LightingModel.unlit, baseColor: colour),
  )..setPosition(at.x, at.y, at.z);

  final black = LinearColor.black;
  final mirror = MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.6, 0.6, 0.02)).build(),
    ),
    RenderMaterial(baseColor: LinearColor.white, metallic: 1.0, roughness: 0.0),
  )..setPosition(3.5, 0.0, 0.0);
  final probe = ReflectionProbeNode(faceSize: 16, levels: 2, box: box)
    ..excluded.add(mirror)
    ..setRotationYawPitchRoll(turn, 0.0, 0.0);
  final camera = CameraNode()
    ..setPosition(3.5 - 0.6 * 2.0, 0.0, 0.8 * 2.0)
    ..lookAt(Vector3(3.5, 0.0, 0.0));
  final scene = Scene()
    ..add(
      wall(
        Vector3(0.1, 8.0, 8.0),
        Vector3(4.05, 0, 0),
        const LinearColor(1, 0, 0),
      ),
    )
    ..add(
      wall(
        Vector3(0.1, 8.0, 8.0),
        Vector3(-4.05, 0, 0),
        const LinearColor(0, 1, 0),
      ),
    )
    ..add(
      wall(
        Vector3(8.0, 8.0, 0.1),
        Vector3(0, 0, 4.05),
        const LinearColor(0, 0, 1),
      ),
    )
    ..add(wall(Vector3(8.0, 8.0, 0.1), Vector3(0, 0, -4.05), black))
    ..add(wall(Vector3(8.0, 0.1, 8.0), Vector3(0, 4.05, 0), black))
    ..add(wall(Vector3(8.0, 0.1, 8.0), Vector3(0, -4.05, 0), black))
    ..add(mirror)
    ..add(probe)
    ..add(camera)
    ..defaultLightWhenUnlit = false;
  final hdr = _Hdr(device);
  final renderer = Renderer.create(device: device)..renderSteps.addNode(hdr);
  for (var frame = 0; frame < 2; frame++) {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        tonemap: false,
        bloom: const BloomSettings(enabled: false),
        shadows: const ShadowSettings(enabled: false),
      ),
    );
  }
  final pixels = hdr.last!;
  final at = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
  return <double>[pixels[at], pixels[at + 1], pixels[at + 2]];
}

void main() {
  test('by direction alone, the mirror shows the wall behind the probe', () {
    final bare = _mirror();
    expect(bare[2], greaterThan(bare[0] * 4.0));
  });

  test('with a box, it shows the wall beside it', () {
    // Mutation: drop `ProbeBoxDirection` from the lit stage (here,
    // `probeBoxDirection` in `cpu_shaders_lit.dart`) or leave the box out
    // of `FragInfo`: the mirror shows blue as it does with no box.
    final boxed = _mirror(box: ProbeBox(size: Vector3.all(8.0)));
    expect(boxed[0], greaterThan(boxed[2] * 4.0));
  });

  test('a mesh outside every box takes no boxed probe', () {
    // Four metres along x stops short of the mirror at 3.5: nothing lights
    // it but the scene's environment, which this scene has none of.
    final outside = _mirror(box: ProbeBox(size: Vector3(4.0, 8.0, 8.0)));
    expect(outside, everyElement(lessThan(1e-3)));
  });

  test('a turned probe turns its box', () {
    // The same narrow box a quarter turn round lies along x and holds the
    // mirror. Mutation: read the box unturned (`boxTurn` nought), and the
    // mirror is outside it as above.
    final turned = _mirror(
      box: ProbeBox(size: Vector3(4.0, 8.0, 8.0)),
      turn: 1.5707963267948966,
    );
    expect(turned[0], greaterThan(turned[2] * 4.0));
  });
}
