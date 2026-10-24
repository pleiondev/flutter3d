/// Shows a frame the wgpu drawing device drew, by copy — since 1.0.0-rc.3.
///
/// **What presents a GPU frame with no runner code.** Impeller hands its
/// frame to Flutter as an image it already shares; the wgpu device draws on
/// Vulkan (or Direct3D 12, or Metal) beside Flutter's own renderer, and the
/// two share nothing yet. So each frame is read back — eight-bit RGBA, the
/// contract's readback — and handed to Flutter as an image, which is the
/// software rasteriser's road with a GPU behind it. The zero-copy road (a
/// dma-buf the GTK embedder imports as an EGLImage, `NativeHandleKind.dmaBuf`
/// and `eglImage`) needs C in the runner and is a later release's.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// [frame], a texture [device] drew, on screen: read back and decoded on
/// every build, the newest decode winning.
final class WgpuFrame extends StatefulWidget {
  /// A frame showing [frame], fitted by [fit] and filtered at [quality].
  const WgpuFrame({
    super.key,
    required this.device,
    required this.frame,
    required this.fit,
    required this.quality,
  });

  /// The device that drew [frame].
  final GraphicsDevice device;

  /// The finished frame, eight-bit RGBA.
  final TextureHandle frame;

  /// How the image fills the widget's box.
  final BoxFit fit;

  /// How the image is filtered when it is scaled to the box.
  final FilterQuality quality;

  @override
  State<WgpuFrame> createState() => _WgpuFrameState();
}

class _WgpuFrameState extends State<WgpuFrame> {
  ui.Image? _image;

  /// Which copy may land: a copy is asked for on every build, and two in
  /// flight need not finish in order.
  int _sequence = 0;

  @override
  void initState() {
    super.initState();
    _copy();
  }

  @override
  void didUpdateWidget(WgpuFrame old) {
    super.didUpdateWidget(old);
    // Every build: the device draws into the same target each frame, so an
    // unchanged handle is new pixels, as the software frame learnt.
    _copy();
  }

  Future<void> _copy() async {
    final sequence = ++_sequence;
    final frame = widget.frame;
    if (frame.isDisposed || widget.device.isLost) return;
    final ByteData pixels;
    try {
      pixels = await widget.device.readback(frame);
    } on Object {
      // A frame released or a device lost between the build and the copy:
      // the next build asks again, and the last picture stays meanwhile.
      return;
    }
    if (!mounted || sequence != _sequence) return;
    ui.decodeImageFromPixels(
      Uint8List.sublistView(pixels),
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      (ui.Image image) {
        if (!mounted || sequence != _sequence) {
          image.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = image;
        });
      },
    );
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.shrink();
    return RawImage(
      image: image,
      fit: widget.fit,
      filterQuality: widget.quality,
    );
  }
}
