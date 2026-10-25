/// Where a browser's XR session reads a WebGL2 frame from.
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'webgl_device.dart';

/// A frame of a WebGL2 device as an element a WebXR session's own context
/// can copy from — since 1.0.0-rc.3.
///
/// Reached as `device.extension<WebGlXrCanvas>()`, so it answers through a
/// wrapper (a `ValidatingDevice`, a `MaskedDevice`) as a match on the
/// device's class would not.
///
/// **A copy, not a shared texture.** A WebXR layer belongs to a WebGL2
/// context made XR-compatible, and two contexts share no texture. The
/// session keeps a context of its own and uploads from the canvas this
/// returns (`texImage2D` of an element), which the browser does on the
/// GPU. Zero-copy, drawing into the layer's framebuffer from this device's
/// own context, is a later step.
final class WebGlXrCanvas extends DeviceExtension {
  const WebGlXrCanvas._(this._device);

  final WebGlDevice _device;

  @override
  String get name => 'webgl.xrCanvas';

  /// Blits [frame] onto the device's canvas, as presenting does, and
  /// returns that canvas: the frame upright, its top row the canvas's top
  /// row, at the frame's size. Valid until the device draws the next frame
  /// there.
  JSObject canvasShowing(TextureHandle frame) {
    _device.blitToCanvas(frame);
    return _device.canvas;
  }
}

/// The [WebGlXrCanvas] [device] lists among its extensions. Not exported.
WebGlXrCanvas webGlXrCanvasOf(WebGlDevice device) => WebGlXrCanvas._(device);
