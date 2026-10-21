/// The canvas takes the size of the frame it shows.
///
///     flutter test --platform chrome test/present_size_test.dart
///
/// A view laid out at 1600×900 on a display of ratio two draws a 3200×1800
/// frame. The canvas kept the 1280×720 the device was opened at, so the blit
/// scaled the frame down and CSS stretched it back up: a sharp window showed
/// a blurred 720p picture, and a resize kept it.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgl/src/webgl_device.dart'
    show WebGlDeviceInternals;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a frame of the layout\'s size opens the canvas to it, and a resize '
      'follows', () async {
    // Mutation: leave the canvas at the size `open` was given — it stays
    // 1280×720 for both frames.
    final device = await WebGlDevice.open(
      width: 1280,
      height: 720,
      sources: webGlEngineShaders,
    );
    addTearDown(device.dispose);

    for (final _Size(:width, :height) in const <_Size>[
      _Size(3200, 1800),
      _Size(1600, 1200),
    ]) {
      final frame = device.createTexture(
        RenderTargetDescriptor(
          width: width,
          height: height,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      device
          .beginRenderPass(
            RenderPassDescriptor(
              colors: <ColorTarget>[
                ColorTarget(
                  texture: frame,
                  clearValue: ClearColor(0.0, 1.0, 0.0, 1.0),
                ),
              ],
            ),
          )
          .submit();
      device.blitToCanvas(frame);
      expect(device.canvas.width, width);
      expect(device.canvas.height, height);
      expect(device.debugCanvasPixelAt(width - 1, height - 1)[1], 255);
      device.releaseTexture(frame);
    }
  });
}

/// A frame size in pixels.
final class _Size {
  const _Size(this.width, this.height);

  final int width;
  final int height;
}
