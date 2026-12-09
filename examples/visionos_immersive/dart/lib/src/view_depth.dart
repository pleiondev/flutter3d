// The engine's distances, for the compositor's depth: a node after the
// scene that copies the surface buffer, whose alpha holds each pixel's
// distance along the view axis in metres, into a texture of its own, which
// the compositor target turns into the drawable's depth.
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// Copies the surface buffer out of the frame after the scene is drawn.
///
/// **Declared as a pass over the scene's light that leaves it as it is**:
/// a read of the surface buffer is what makes the scene pass write it, and
/// a node is kept only for what it writes, so it reads and writes
/// `hdr_color` and hands the same texture back.
final class ViewDepthNode extends RenderNode {
  /// The distances of the last frame drawn, the surface buffer's size and
  /// format; null until a frame had one.
  TextureHandle? texture;

  @override
  String get name => 'visionos.view_depth';

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.hdrColor,
    FrameResourceIds.surfaceBuffer,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  ViewRuns get viewRuns => ViewRuns.once;

  @override
  void execute(RenderFrame frame) {
    final light = frame.resources.texture(FrameResourceIds.hdrColor);
    final surface = frame.resources.texture(FrameResourceIds.surfaceBuffer);
    frame.resources.provide(FrameResourceIds.hdrColor, light);
    if (surface.sampleCount != 1) return;
    final device = frame.device;
    final held = texture;
    final copy =
        held != null &&
            held.width == surface.width &&
            held.height == surface.height &&
            held.format == surface.format
        ? held
        : _replace(device, held, surface);
    device.beginTransferPass(label: name)
      ..copyTextureToTexture(
        TextureCopyLocation(surface),
        TextureCopyLocation(copy),
        width: surface.width,
        height: surface.height,
      )
      ..submit();
  }

  TextureHandle _replace(
    GraphicsDevice device,
    TextureHandle? held,
    TextureHandle surface,
  ) {
    if (held != null) device.releaseTexture(held);
    return texture = device.createTexture(
      RenderTargetDescriptor(
        width: surface.width,
        height: surface.height,
        format: surface.format,
      ),
    );
  }
}
