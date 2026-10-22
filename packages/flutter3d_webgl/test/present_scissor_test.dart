/// The blit that presents a frame must cover the canvas, not a corner of it.
///
///     flutter test --platform chrome test/present_scissor_test.dart
///
/// **This bug was live on the public demo pages and looked like a layout
/// mistake.** `blitFramebuffer` is one of the operations the scissor test
/// clips, and a render pass here enables `SCISSOR_TEST` with its own rectangle
/// and has no reason to put it back. So the presenting blit was clipped to
/// whatever the last pass had been drawing into: the frame appeared in the
/// bottom-left corner of the canvas — bottom left, because that is where GL
/// puts its origin — and the rest stayed black.
///
/// **Why nobody saw it for so long.** It only shows when the frame is *smaller*
/// than the canvas. On a 2x display the requested frame is larger, the scissor
/// covers the whole canvas, and the picture is perfect; on a 1x display in a
/// small embedded frame it is smaller, and three quarters of the canvas is
/// black. The person who found it was on a laptop looking at an embedded demo.
/// The one who could not reproduce it was on a retina screen.
///
/// And `debugCanvasState` reads the *middle* of the canvas, which is the last
/// place a shrinking blit stops reaching. Every diagnostic said the frame was
/// fine.
///
/// **The canvas takes the frame's size now** (it kept the size the device was
/// opened at), so a frame smaller than its canvas is gone; a last pass
/// smaller than the frame is not, and that is the case held here.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';

/// The frame, which the canvas takes the size of, and a smaller target a pass
/// draws into after it: the pass leaves its scissor behind, which is the
/// whole of the case being tested — a frame whose last pass was a corner of
/// it, a viewport or a small target of its own.
const int _frame = 16;
const int _small = 4;

void main() {
  test(
    'presenting covers the canvas even when the last pass was smaller',
    () async {
      final device = await WebGlDevice.open(
        width: 64,
        height: 64,
        sources: webGlEngineShaders,
      );
      addTearDown(device.dispose);

      TextureHandle target(int size) => device.createTexture(
        RenderTargetDescriptor(
          width: size,
          height: size,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      void clear(TextureHandle texture, ClearColor colour) => device
          .beginRenderPass(
            RenderPassDescriptor(
              colors: <ColorTarget>[
                ColorTarget(texture: texture, clearValue: colour),
              ],
            ),
          )
          .submit();

      final frame = target(_frame);
      clear(frame, ClearColor(0.0, 1.0, 0.0, 1.0));
      // A pass over the small target, which is what leaves the scissor set to
      // four by four. Clearing is enough — what is being tested is the state
      // the pass leaves behind, not what it drew.
      clear(target(_small), ClearColor(0.0, 0.0, 0.0, 1.0));

      device.blitToCanvas(frame);

      // The far corner from GL's origin, and the one the clipped blit missed.
      final List<int> farCorner = device.debugCanvasPixelAt(
        _frame - 1,
        _frame - 1,
      );
      final List<int> nearCorner = device.debugCanvasPixelAt(0, 0);

      expect(
        nearCorner[1],
        greaterThan(200),
        reason: 'the blit did not happen at all',
      );
      expect(
        farCorner[1],
        greaterThan(200),
        reason:
            'the far corner of the canvas is black: the presenting blit was '
            'clipped by the scissor the last pass left enabled',
      );
    },
  );
}
