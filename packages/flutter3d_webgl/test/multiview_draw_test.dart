/// A multiview pass on the real WebGL2, where the context offers
/// `OVR_multiview2`: one draw through an engine stage lands in both layers,
/// each through its own `RenderPassDescriptor.viewTransforms`.
///
///     flutter test --platform chrome test/multiview_draw_test.dart
///
/// Skipped on a context without the extension, which is most headless
/// browsers; the headset's browser is where it has to run.
@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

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

void main() {
  test('one draw, two layers, each view through its own matrix', () async {
    final device = await WebGlDevice.open(
      width: 8,
      height: 4,
      sources: webGlEngineShaders,
    );
    addTearDown(device.dispose);
    if (!device.features.has(DeviceFeature.multiview)) {
      markTestSkipped('this context has no OVR_multiview2');
      return;
    }
    final eyes = device.createTexture(
      const TextureDescriptor(
        width: 8,
        height: 4,
        format: TextureFormat.r8g8b8a8UNormInt,
        dimension: TextureDimension.d2Array,
        depthOrArrayLayers: 2,
        usage: TextureUsage.renderTarget,
      ),
    );
    // The left half of clip space; the second view sees it moved right by
    // half the frame. Mutation: link the stage without the transforms, and
    // both layers hold the left half.
    final positions = Float32List.fromList(<double>[
      -1, -1, 0.5, 0, -1, 0.5, -1, 1, 0.5, //
      0, -1, 0.5, 0, 1, 0.5, -1, 1, 0.5,
    ]);
    final vertex = device.shaders['DebugLineVertex']!;
    final fragment = device.shaders['DebugLine']!;
    device.beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[
            ColorTarget(texture: eyes, clearValue: ClearColor.transparentBlack),
          ],
          viewMask: 0x3,
          viewTransforms: <Float32List>[
            Float32List.fromList(Matrix4.identity().storage),
            Float32List.fromList(
              (Matrix4.identity()..setEntry(0, 3, 1.0)).storage,
            ),
          ],
        ),
      )
      ..bindPipeline(device.createPipeline(vertex, fragment, layout: _layout))
      ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
        'view_projection': Float32List.fromList(Matrix4.identity().storage),
      })
      ..bindVertexData(ByteData.sublistView(positions), 6)
      ..bindVertexData(
        ByteData.sublistView(Float32List.fromList(List<double>.filled(24, 1))),
        6,
        slot: 1,
      )
      ..draw()
      ..submit();
    Future<List<int>> litColumns(int layer) async {
      final flat = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 4,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      device.beginTransferPass(label: 'layer $layer')
        ..copyTextureToTexture(
          TextureCopyLocation(eyes, z: layer),
          TextureCopyLocation(flat),
          width: 8,
          height: 4,
        )
        ..submit();
      final pixels = (await device.readback(flat)).buffer.asUint8List();
      return <int>[
        for (var x = 0; x < 8; x++)
          if (pixels[(8 + x) * 4] > 128) x,
      ];
    }

    expect(await litColumns(0), <int>[0, 1, 2, 3]);
    expect(await litColumns(1), <int>[4, 5, 6, 7]);
  });
}
