/// A frame's alpha reaches the canvas, and the page reads it premultiplied.
///
///     flutter test --platform chrome test/present_alpha_test.dart
///
/// A view whose drawn alpha is below one shows what is behind it — a product
/// on a page, a model over a camera's picture — and the four presenters
/// show it the same way: the frame's colour is premultiplied by its alpha.
/// Here that is the canvas's context: alpha kept, premultiplied, and the
/// presenting blit carrying a transparent pixel through as one.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgl/src/webgl_device.dart'
    show WebGlDeviceInternals;
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

const int _size = 16;

void main() {
  test('a transparent frame presents transparent, premultiplied', () async {
    // Mutation: open the context with `alpha: false` — the canvas reads
    // every pixel back opaque, and the page behind a view is black; or
    // with `premultipliedAlpha: false`, and an edge over a transparent
    // clear is darkened twice.
    final device = await WebGlDevice.open(
      width: _size,
      height: _size,
      sources: webGlEngineShaders,
    );
    addTearDown(device.dispose);

    final context =
        device.canvas.getContext('webgl2')! as web.WebGL2RenderingContext;
    final attributes = context.getContextAttributes()!;
    expect(attributes.alpha, isTrue);
    expect(attributes.premultipliedAlpha, isTrue);

    final frame = device.createTexture(
      const RenderTargetDescriptor(
        width: _size,
        height: _size,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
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
    device.blitToCanvas(frame);

    expect(device.debugCanvasPixelAt(_size ~/ 2, _size ~/ 2), <int>[
      0,
      0,
      0,
      0,
    ]);
  });
}
