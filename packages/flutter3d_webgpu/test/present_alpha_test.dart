/// A frame's alpha reaches the page, premultiplied, as on the other three
/// presenters.
///
///     flutter test --platform chrome test/present_alpha_test.dart
///
/// A view whose drawn alpha is below one shows what is behind it — a product
/// on a page, a model over a camera's picture. The canvas here was configured
/// `opaque`, so a clear alpha of nought showed black on WebGPU and the page
/// on WebGL2, the CPU and Impeller.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quad_stages.dart';

void main() {
  test('the canvas composites alpha premultiplied, before and after a '
      'frame of another format', () async {
    // Mutation: configure the canvas `opaque` again, in `open` or in the
    // reconfigure `copyToCanvas` does for an extended-range frame.
    final WebGpuDevice device;
    try {
      device = await WebGpuDevice.open(width: 8, height: 8, stages: quadStages);
    } on DeviceUnavailableException {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    addTearDown(device.dispose);
    expect(device.debugCanvasAlphaMode, 'premultiplied');

    for (final format in <TextureFormat>[
      TextureFormat.r16g16b16a16Float,
      TextureFormat.r8g8b8a8UNormInt,
    ]) {
      final frame = device.createTexture(
        RenderTargetDescriptor(width: 8, height: 8, format: format),
      );
      device
          .beginRenderPass(
            RenderPassDescriptor(
              colors: <ColorTarget>[
                ColorTarget(
                  texture: frame,
                  clearValue: ClearColor(0.0, 0.0, 0.0, 0.0),
                ),
              ],
            ),
          )
          .submit();
      device.copyToCanvas(frame);
      expect(device.debugCanvasAlphaMode, 'premultiplied', reason: '$format');
    }
  });
}
