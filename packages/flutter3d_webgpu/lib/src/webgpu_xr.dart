/// Where a browser's XR session reads a WebGPU frame from.
@JS()
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'webgpu_device.dart';
import 'webgpu_formats.dart';
import 'webgpu_interop.dart';
import 'webgpu_types.dart';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external JSObject createElement(String tag);
}

extension type _Canvas._(JSObject _) implements JSObject {
  external int get width;
  external set width(int value);
  external int get height;
  external set height(int value);
}

/// The canvas a device copies its XR frames into, and its context.
final class _XrCanvas {
  _XrCanvas(this.canvas, this.context);

  final _Canvas canvas;
  final GPUCanvasContext context;
  TextureFormat? format;
}

final Expando<_XrCanvas> _canvases = Expando<_XrCanvas>('WebXR canvas');

/// A frame of a WebGPU device as an element a WebXR session's own context
/// can copy from — since 1.0.0-rc.3.
///
/// Reached as `device.extension<WebGpuXrCanvas>()`, so it answers through a
/// wrapper (a `ValidatingDevice`, a `MaskedDevice`) as a match on the
/// device's class would not.
///
/// **A copy, not a shared texture.** A WebXR layer belongs to a WebGL2
/// context, and WebXR's binding for WebGPU is not in a browser a page can
/// count on yet. So the frame is copied into a canvas of this device's own,
/// and the session's context uploads from that canvas (`texImage2D` of an
/// element) in the same task, while the canvas still holds it. Drawing into
/// an `XRGPUBinding`'s layer directly is a later step.
final class WebGpuXrCanvas extends DeviceExtension {
  const WebGpuXrCanvas._(this._device);

  final WebGpuDevice _device;

  @override
  String get name => 'webgpu.xrCanvas';

  /// Copies [frame] into a canvas kept for XR on this device and returns
  /// it: the frame upright, at its size. Read it before the task ends; the
  /// browser may let a WebGPU canvas's picture go once it has shown it.
  JSObject canvasShowing(TextureHandle frame) {
    final gpuDevice = _device.gpuDevice;
    final held = _canvases[_device] ??= () {
      final canvas = _document.createElement('canvas') as _Canvas;
      return _XrCanvas(canvas, GpuCanvas(canvas).getContext('webgpu')!);
    }();
    final _XrCanvas(:canvas, :context) = held;
    if (canvas.width != frame.width || canvas.height != frame.height) {
      canvas
        ..width = frame.width
        ..height = frame.height;
    }
    if (held.format != frame.format) {
      context.configure(
        GPUCanvasConfiguration(
          device: gpuDevice,
          format: gpuTextureFormat(frame.format)!,
          usage: GpuTextureUsage.copyDst,
          alphaMode: 'premultiplied',
          toneMapping: GPUCanvasToneMapping(mode: 'standard'),
        ),
      );
      held.format = frame.format;
    }
    _device.guard('the copy that hands a frame to an XR session', () {
      final target = context.getCurrentTexture();
      final source = frame.backend as WebGpuTexture;
      final encoder = gpuDevice.createCommandEncoder()
        ..copyTextureToTexture(
          GPUTexelCopyTextureInfo(
            texture: source.texture,
            mipLevel: 0,
            origin: GPUOrigin3DDict(x: 0, y: 0, z: 0),
            aspect: 'all',
          ),
          GPUTexelCopyTextureInfo(
            texture: target,
            mipLevel: 0,
            origin: GPUOrigin3DDict(x: 0, y: 0, z: 0),
            aspect: 'all',
          ),
          GPUExtent3DDict(
            width: frame.width,
            height: frame.height,
            depthOrArrayLayers: 1,
          ),
        );
      gpuDevice.queue.submit(<GPUCommandBuffer>[encoder.finish()].toJS);
    });
    return canvas;
  }
}

/// The [WebGpuXrCanvas] [device] lists among its extensions. Not exported.
WebGpuXrCanvas webGpuXrCanvasOf(WebGpuDevice device) =>
    WebGpuXrCanvas._(device);
