/// The widget `presentFrame` in `flutter3d_app` returns for a [WebGlDevice].
///
/// Not shared with `flutter3d_webgpu`'s own presenter, deliberately: there is
/// no package both already depend on that isn't going flat in this exact
/// change, and the two backends already ship in the same web binary when
/// `FLUTTER3D_WEBGPU=true`, so a shared helper would save source lines and not
/// a single byte of the bundle — below this codebase's own bar for extracting
/// something.
///
/// **A canvas per placement.** The device's canvas is where its context
/// draws, and a canvas is one element of the page, so it was shown in one
/// widget and a second took it from the first. Now each presenter owns a
/// canvas of its own and the frame is copied into it: blitted onto the
/// device's canvas, then drawn from there onto this one in the same task,
/// before the browser may clear it. One device shows in any number of
/// widgets — a page of product cards over one `Flutter3dScope` — and the
/// page holds one WebGL context, not one a card, under the browser's cap on
/// live contexts. The placements' canvases are 2D ones, which that cap does
/// not count.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgl_device.dart';

/// Shows [frame] from [device] on a canvas of this widget's own, styled by
/// [fit] and [quality] through CSS on the element rather than through
/// Flutter, since Flutter does not composite these pixels.
final class WebGlFramePresenter extends StatelessWidget {
  /// Shows [frame] from [device], stretched to fill by default and with no
  /// smoothing.
  const WebGlFramePresenter({
    super.key,
    required this.device,
    required this.frame,
    this.fit = BoxFit.fill,
    this.quality = FilterQuality.none,
  });

  /// The device that drew [frame], through whose canvas it is copied.
  final WebGlDevice device;

  /// The finished frame, copied to this widget's canvas on every build.
  final TextureHandle frame;

  /// How the canvas fits its box, as CSS `object-fit`: `fitWidth`, `fitHeight`,
  /// `none` and `scaleDown` all fall back to `contain`.
  final BoxFit fit;

  /// [FilterQuality.none] shows the canvas `pixelated`; anything else lets the
  /// browser smooth it.
  final FilterQuality quality;

  @override
  Widget build(BuildContext context) =>
      _Placement(device: device, frame: frame, fit: fit, quality: quality);
}

/// One place a frame is shown: the canvas there.
final class _Placement extends StatefulWidget {
  const _Placement({
    required this.device,
    required this.frame,
    required this.fit,
    required this.quality,
  });

  final WebGlDevice device;
  final TextureHandle frame;
  final BoxFit fit;
  final FilterQuality quality;

  @override
  State<_Placement> createState() => _PlacementState();
}

class _PlacementState extends State<_Placement> {
  web.HTMLCanvasElement? _canvas;
  web.CanvasRenderingContext2D? _context;

  void _created(Object element) {
    if (!mounted) return;
    final canvas = _canvas = element as web.HTMLCanvasElement;
    // A display surface, not a control: never in the tab order, never the
    // target of a click, so the keyboard stays with Flutter's focus.
    canvas
      ..tabIndex = -1
      ..setAttribute('aria-hidden', 'true');
    _context = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    _show();
  }

  /// Blits the frame onto the device's canvas and copies it from there onto
  /// this placement's, replacing what was there.
  void _show() {
    final canvas = _canvas;
    final context = _context;
    if (canvas == null || context == null) return;
    final frame = widget.frame;
    widget.device.blitToCanvas(frame);
    if (canvas.width != frame.width || canvas.height != frame.height) {
      canvas
        ..width = frame.width
        ..height = frame.height;
    }
    // `copy`, not the default `source-over`: a frame whose alpha is below
    // one replaces the last rather than settling over it.
    context
      ..globalCompositeOperation = 'copy'
      ..drawImage(widget.device.canvas, 0, 0);
    canvas.style
      ..width = '100%'
      ..height = '100%'
      // Left interactive, the canvas takes the pointer events over it and
      // the Flutter widgets above the platform view never see them — which
      // reads as an application whose camera does not turn while its
      // keyboard works fine.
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
