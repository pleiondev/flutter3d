/// The widget `presentFrame` in `flutter3d_app` returns for a [WebGpuDevice].
///
/// Not shared with `flutter3d_webgl`'s own presenter, deliberately: there is
/// no package both already depend on that isn't going flat in this exact
/// change, and the two backends already ship in the same web binary when
/// `FLUTTER3D_WEBGPU=true`, so a shared helper would save source lines and not
/// a single byte of the bundle — below this codebase's own bar for extracting
/// something.
///
/// **A canvas per placement, and a context per canvas.** Each presenter in
/// the tree owns a canvas element of its own, configured for the device, and
/// copies the frame into it; the device's own canvas is shown nowhere. So
/// one device shows in any number of widgets — a page of product cards over
/// one `Flutter3dScope` — and the page holds one device, not one a card.
@JS()
library;

import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'webgpu_device.dart';
import 'webgpu_formats.dart';
import 'webgpu_interop.dart';
import 'webgpu_types.dart';

/// Copies [frame] into a canvas of this widget's own and shows it, styled by
/// [fit] and [quality] through CSS on the element rather than through
/// Flutter, since Flutter does not composite these pixels.
final class WebGpuFramePresenter extends StatelessWidget {
  /// A presenter of [frame] on [device], stretched to fill with
  /// nearest-neighbour scaling unless told otherwise.
  const WebGpuFramePresenter({
    super.key,
    required this.device,
    required this.frame,
    this.fit = BoxFit.fill,
    this.quality = FilterQuality.none,
  });

  /// The device that drew the frame, and that this widget's canvas is
  /// configured for.
  final WebGpuDevice device;

  /// The rendered texture copied into the canvas on every build.
  final TextureHandle frame;

  /// How the canvas is fitted into the widget's box, as CSS `object-fit`;
  /// [BoxFit.fill] by default.
  final BoxFit fit;

  /// How the browser scales the canvas, as CSS `image-rendering`;
  /// [FilterQuality.none] by default, which keeps pixels sharp.
  final FilterQuality quality;

  @override
  Widget build(BuildContext context) =>
      _Placement(device: device, frame: frame, fit: fit, quality: quality);
}

extension type _Canvas._(JSObject _) implements JSObject {
  external set width(int value);
  external set height(int value);
  // Read as well as written, because assigning either one resets the
  // drawing buffer.
  external int get width;
  external int get height;
  external set tabIndex(int value);
  external _Style get style;
  external void setAttribute(String name, String value);
}

extension type _Style._(JSObject _) implements JSObject {
  external set width(String value);
  external set height(String value);
  external set pointerEvents(String value);
  external set objectFit(String value);
  external set imageRendering(String value);
}

/// One place a frame is shown: the canvas there, and its context.
final class _Placement extends StatefulWidget {
  const _Placement({
    required this.device,
    required this.frame,
    required this.fit,
    required this.quality,
  });

  final WebGpuDevice device;
  final TextureHandle frame;
  final BoxFit fit;
  final FilterQuality quality;

  @override
  State<_Placement> createState() => _PlacementState();
}

class _PlacementState extends State<_Placement> {
  _Canvas? _canvas;
  GPUCanvasContext? _context;

  /// The device and the format [_context] is configured for, or null
  /// before the first frame.
  WebGpuDevice? _configuredFor;
  TextureFormat? _format;

  void _created(Object element) {
    if (!mounted) return;
    final canvas = _canvas = (element as JSObject) as _Canvas;
    // A display surface, not a control: never in the tab order, never the
    // target of a click, so the keyboard stays with Flutter's focus.
    canvas
      ..tabIndex = -1
      ..setAttribute('aria-hidden', 'true');
    _context = GpuCanvas(canvas).getContext('webgpu');
    _show();
  }

  /// Copies the frame into this placement's canvas, configuring its context
  /// for the device and the frame's format when either changed.
  void _show() {
    final canvas = _canvas;
    final context = _context;
    if (canvas == null || context == null) return;
    final device = widget.device;
    final frame = widget.frame;
    // A placement has shown a frame: draws that meet a new state build
    // their pipeline off the frame from now on, unless told otherwise.
    device.deferPipelineBuilds ??= true;
    if (canvas.width != frame.width || canvas.height != frame.height) {
      canvas
        ..width = frame.width
        ..height = frame.height;
    }
    if (!identical(device, _configuredFor) || frame.format != _format) {
      final extended = frame.format != TextureFormat.r8g8b8a8UNormInt;
      context.configure(
        GPUCanvasConfiguration(
          device: device.gpuDevice,
          format: gpuTextureFormat(frame.format)!,
          usage: GpuTextureUsage.copyDst,
          // What is behind shows where the frame's alpha is below one, as
          // on the other presenters.
          alphaMode: 'premultiplied',
          toneMapping: GPUCanvasToneMapping(
            mode: extended ? 'extended' : 'standard',
          ),
        ),
      );
      _configuredFor = device;
      _format = frame.format;
    }
    device.guard('the copy that presents a frame', () {
      final target = context.getCurrentTexture();
      final source = frame.backend as WebGpuTexture;
      final width = frame.width < target.width ? frame.width : target.width;
      final height = frame.height < target.height
          ? frame.height
          : target.height;
      final encoder = device.gpuDevice.createCommandEncoder()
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
          GPUExtent3DDict(width: width, height: height, depthOrArrayLayers: 1),
        );
      device.gpuDevice.queue.submit(<GPUCommandBuffer>[encoder.finish()].toJS);
    });
    canvas.style
      ..width = '100%'
      ..height = '100%'
      // Left interactive, the canvas takes the pointer events over it and
      // the Flutter widgets above the platform view never see them.
      ..pointerEvents = 'none'
      ..objectFit = switch (widget.fit) {
        BoxFit.contain => 'contain',
        BoxFit.cover => 'cover',
        BoxFit.fill => 'fill',
        BoxFit.fitWidth ||
        BoxFit.fitHeight ||
        BoxFit.none ||
        BoxFit.scaleDown => 'contain',
      }
      ..imageRendering = widget.quality == FilterQuality.none
          ? 'pixelated'
          : 'auto';
  }

  @override
  void dispose() {
    if (_configuredFor != null) _context?.unconfigure();
    _context = null;
    _canvas = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _show();
    // The platform view's focus node is left out of Flutter's traversal: a
    // keyboard user tabs past the picture, and a click on it does not move
    // the focus into an element that hands no key back.
    return ExcludeFocus(
      child: HtmlElementView.fromTagName(
        tagName: 'canvas',
        onElementCreated: _created,
      ),
    );
  }
}
