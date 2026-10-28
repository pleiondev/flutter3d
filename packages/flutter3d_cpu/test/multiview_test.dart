/// A pass that draws several views at once on the software rasteriser:
/// each draw once a view, into that view's layer, through its transform.
///
///     dart test test/multiview_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 8;
const int _height = 4;

const VertexLayoutDescriptor _layout = VertexLayoutDescriptor(<BufferLayout>[
  BufferLayout(
    strideInBytes: 12,
    attributes: <InputAttribute>[
      InputAttribute(name: 'position', format: VertexFormat.float32x3),
    ],
  ),
  BufferLayout(
    strideInBytes: 16,
    attributes: <InputAttribute>[
      InputAttribute(name: 'color', format: VertexFormat.float32x4),
    ],
  ),
]);

/// The left half of clip space, as two triangles at depth [z].
List<double> _leftHalf(double z) => <double>[
  -1, -1, z, 0, -1, z, -1, 1, z, //
  0, -1, z, 0, 1, z, -1, 1, z,
];

/// A two-layer colour target and depth of [_width] × [_height] on [device].
(TextureHandle, TextureHandle) _eyes(CpuDevice device) => (
  device.createTexture(
    const TextureDescriptor(
      width: _width,
      height: _height,
      format: TextureFormat.r16g16b16a16Float,
      dimension: TextureDimension.d2Array,
      depthOrArrayLayers: 2,
      usage: TextureUsage.renderTarget,
    ),
  ),
  device.createTexture(
    const TextureDescriptor(
      width: _width,
      height: _height,
      format: TextureFormat.d32Float,
      dimension: TextureDimension.d2Array,
      depthOrArrayLayers: 2,
      usage: TextureUsage.renderTarget,
    ),
  ),
);

CpuDevice _device({bool multiview = true}) => CpuDevice(
  width: _width,
  height: _height,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
  multiview: multiview,
);

/// One white draw of [positions] into both views of [color] and [depth].
void _draw(
  CpuDevice device,
  TextureHandle color,
  TextureHandle depth,
  List<double> positions, {
  List<Float32List>? transforms,
}) {
  final vertex = device.shaders['DebugLineVertex']!;
  final fragment = device.shaders['DebugLine']!;
  final count = positions.length ~/ 3;
  device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(texture: color, clearValue: ClearColor.transparentBlack),
        ],
        depth: DepthTarget(texture: depth),
        viewMask: 0x3,
        viewTransforms: transforms,
      ),
    )
    ..bindPipeline(device.createPipeline(vertex, fragment, layout: _layout))
    ..setDepthWrite(enabled: true)
    ..setDepthCompare(CompareFunction.less)
    ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
      'view_projection': Float32List.fromList(Matrix4.identity().storage),
    })
    ..bindVertexData(
      ByteData.sublistView(Float32List.fromList(positions)),
      count,
    )
    ..bindVertexData(
      ByteData.sublistView(
        Float32List.fromList(List<double>.filled(count * 4, 1)),
      ),
      count,
      slot: 1,
    )
    ..draw()
    ..submit();
}

/// Which columns of row 1 of [layer] of [color] are lit.
List<int> _litColumns(TextureHandle color, int layer) {
  final pixels = (color.backend as CpuTexture).subresource(layer: layer).pixels;
  return <int>[
    for (var x = 0; x < _width; x++)
      if (pixels[(_width + x) * 4] > 0.5) x,
  ];
}

/// The depth at the middle of [layer] of [depth].
double _depthAt(TextureHandle depth, int layer, int x) =>
    (depth.backend as CpuTexture).plane(z: layer).depthBuffer()[_width + x];

void main() {
  test('one draw lands in every view\'s layer, each through its own '
      'transform', () {
    // The second view sees the scene moved right by half the frame and
    // nearer. Mutation: draw the views without their transforms, and both
    // layers hold the left half; draw every view into layer 0, and the
    // second layer is empty.
    final device = _device();
    final (color, depth) = _eyes(device);
    final shifted = Matrix4.identity()
      ..setEntry(0, 3, 1.0)
      ..setEntry(2, 2, 0.5);
    _draw(
      device,
      color,
      depth,
      _leftHalf(0.8),
      transforms: <Float32List>[
        Float32List.fromList(Matrix4.identity().storage),
        Float32List.fromList(shifted.storage),
      ],
    );
    expect(_litColumns(color, 0), <int>[0, 1, 2, 3]);
    expect(_litColumns(color, 1), <int>[4, 5, 6, 7]);
    // Each view tests and writes its own layer of the depth.
    expect(_depthAt(depth, 0, 1), closeTo(0.8, 1e-6));
    expect(_depthAt(depth, 1, 5), closeTo(0.4, 1e-6));
    expect(_depthAt(depth, 1, 1), 1.0, reason: 'cleared, then not drawn');
  });

  test('without transforms each view draws what the stage wrote', () {
    // Mutation: clear only the first layer, and the second keeps what was
    // there before.
    final device = _device();
    final (color, depth) = _eyes(device);
    _draw(device, color, depth, _leftHalf(0.5));
    expect(_litColumns(color, 0), <int>[0, 1, 2, 3]);
    expect(_litColumns(color, 1), <int>[0, 1, 2, 3]);
  });

  test('multiview is asked for, and transforms only with a mask', () {
    final plain = _device(multiview: false);
    expect(plain.features.has(DeviceFeature.multiview), isFalse);
    expect(plain.limits.maxMultiviewViews, 0);
    final (color, depth) = _eyes(plain);
    expect(
      () => _draw(plain, color, depth, _leftHalf(0.5)),
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    final device = _device();
    expect(device.limits.maxMultiviewViews, CpuDevice.maxMultiviewViews);
    final (eyes, eyesDepth) = _eyes(device);
    // Mutation: drop the count check, and the second view reads past the
    // list.
    expect(
      () => _draw(
        device,
        eyes,
        eyesDepth,
        _leftHalf(0.5),
        transforms: <Float32List>[Float32List(16)],
      ),
      throwsArgumentError,
    );
    expect(
      () => RenderPassDescriptor(
        colors: <ColorTarget>[ColorTarget(texture: eyes)],
        viewTransforms: <Float32List>[Float32List(16)],
      ).checkFeatures(device.features, backend: device.backendName),
      throwsArgumentError,
      reason: 'no mask, one view, placed by its stage',
    );
  });

  test('the conformance check of one draw in every view passes here, and '
      'declines without multiview', () async {
    final check = drawnOutputChecks.singleWhere(
      (ConformanceCheck c) =>
          c.name == outputChecks[DeviceFeature.multiview.name],
    );
    await check.run(_device());
    await expectLater(
      check.run(_device(multiview: false)),
      throwsA(isA<ConformanceDeclinedException>()),
    );
  });
}
