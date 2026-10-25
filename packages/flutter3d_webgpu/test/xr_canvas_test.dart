/// A frame handed to a browser's XR session arrives upright in a canvas
/// another context can read in the same task.
///
///     flutter test --platform chrome test/xr_canvas_test.dart
///
/// `WebXrSession` in `flutter3d_app` uploads this canvas into its own
/// WebGL2 context, so the test reads it the way that session does: through
/// a WebGL2 context of its own, `texImage2D` from the element, flipped as
/// the session flips it, and the pixels read back.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reads [canvas] through a WebGL2 context of its own, uploaded with its
/// top row up, and answers the pixel at ([x], [y]) counted from the
/// bottom, as GL counts.
const String _reader = r'''
(function (canvas, x, y) {
  const gl = document.createElement('canvas').getContext('webgl2');
  const texture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, canvas);
  const framebuffer = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0,
      gl.TEXTURE_2D, texture, 0);
  const out = new Uint8Array(4);
  gl.readPixels(x, y, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, out);
  return Array.from(out);
})
''';

void main() {
  test('the canvas holds the frame upright, at its size', () async {
    final WebGpuDevice device;
    try {
      device = await WebGpuDevice.open(
        width: 4,
        height: 4,
        stages: webGpuEngineShaders,
      );
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no WebGPU adapter in this browser: ${refused.message}');
      return;
    }
    addTearDown(device.dispose);
    final red = <int>[255, 0, 0, 255];
    final green = <int>[0, 255, 0, 255];
    final frame = device.createTextureFromPixels(
      width: 4,
      height: 4,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(
        Uint8List.fromList(<int>[
          for (var row = 0; row < 4; row++)
            for (var column = 0; column < 4; column++)
              ...(row < 2 ? red : green),
        ]),
      ),
    );
    // Mutation: hand back a canvas nothing was copied into — every pixel
    // reads transparent. Leave it out of the device's extensions, and a
    // wrapped device has no canvas to hand over.
    final xr = ValidatingDevice(device).extension<WebGpuXrCanvas>()!;
    expect(xr.name, 'webgpu.xrCanvas');
    final canvas = xr.canvasShowing(frame);
    expect(canvas.getProperty<JSNumber>('width'.toJS).toDartInt, 4);
    final read = globalContext.callMethod<JSFunction>(
      'eval'.toJS,
      _reader.toJS,
    );
    List<int> pixel(int x, int y) => <int>[
      for (final channel
          in (read.callAsFunction(null, canvas, x.toJS, y.toJS)!
                  as JSArray<JSNumber>)
              .toDart)
        channel.toDartInt,
    ];
    expect(pixel(1, 3), red);
    expect(pixel(1, 0), green);
  });
}
