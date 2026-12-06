/// What an XR runtime takes from a frame and what it gives one, as nodes of
/// the frame graph: the views copied into the layers of the runtime's
/// image, and the depth of the real world for a node that occludes with it
/// — 1.0.
///
/// **The frame stays one frame.** The renderer draws a headset's views as
/// it draws a stereo pair, side by side in one target, one viewport each
/// (`FrameContext.views`, from the runtime's poses and angles). A runtime
/// wants each view in a layer of its own image, so the last node of the
/// frame copies each view's rectangle into its layer: the one-pass-per-view
/// path every device with texture copies has. With
/// `RenderSettings.multiview`, on a device with `DeviceFeature.multiview`,
/// the scene pass draws the views into the layers of a target of its own in
/// one pass and copies them to their rectangles; the picture this node
/// reads is the same either way.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart'
    show EnvironmentOcclusionInfoBlock;

import 'frame_graph.dart';
import 'frame_plan.dart';
import 'pass_contributor.dart' show FullscreenDraw;
import 'render_node.dart';

/// The node that hands each view of a frame to the layer of a runtime's
/// image it belongs in: the projection layer an XR session submits.
///
/// **It reads the finished picture and gives it back unchanged** (`frame`
/// in, `frame` out), so it runs last at [RenderAnchor.beforePresent] and is
/// never culled; on the way it copies the rectangle of each of
/// `FrameContext.views` into layer `FrameView.index` of [target], from the
/// top left. A frame with no [target] copies nothing.
///
/// [target] is the image the runtime handed out for this frame — an array
/// texture with a layer per view, imported from the runtime's swapchain
/// (`GraphicsDevice.importTexture`) where the device can, or one of the
/// engine's own that the session copies out where it cannot. It is set
/// before each frame and read once, by [execute].
final class ProjectionLayerNode extends RenderNode {
  /// A node with no image yet.
  ProjectionLayerNode();

  /// The image the next frame's views are copied into, or null to copy
  /// none: an array texture of a layer per view, in the format of the
  /// frame's picture, at least as large as each view's rectangle.
  TextureHandle? target;

  /// How many views the last frame copied.
  int get copied => _copied;
  int _copied = 0;

  /// How many frames have been copied into a [target].
  int get frames => _frames;
  int _frames = 0;

  @override
  String get name => 'projection layer';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.frame];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  /// Once a frame: it walks `frame.views` itself, a layer per view.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  /// Throws the refusal a frame drawn on [device] would meet copying into
  /// [image]: an [UnsupportedCapabilityException] naming
  /// `DeviceFeature.textureCopy` on a device without copies, and an
  /// [ArgumentError] for an image that is not a texture with a layer per
  /// view in [format]. What a session asks before its first frame, so a
  /// runtime that cannot be fed is refused once, by name, and not every
  /// frame.
  static void check(
    GraphicsDevice device,
    TextureHandle image, {
    required int views,
    required TextureFormat format,
  }) {
    if (!device.features.has(DeviceFeature.textureCopy)) {
      throw UnsupportedCapabilityException(
        DeviceFeature.textureCopy,
        backend: device.backendName,
        reason:
            "a headset's views are copied into the layers of its image, "
            'and this device copies no texture',
      );
    }
    if (image.depthOrArrayLayers < views) {
      throw ArgumentError(
        'the image holds ${image.depthOrArrayLayers} layers and the frame '
        'has $views views; a projection layer needs a layer per view',
      );
    }
    if (_base(image.format) != _base(format)) {
      throw ArgumentError(
        'the image is ${image.format.name} and the frame is drawn in '
        '${format.name}; a copy keeps the format, so ask the runtime for '
        'an image in the frame\'s',
      );
    }
  }

  /// [format] with the sRGB-ness taken off: a copy may cross it.
  static String _base(TextureFormat format) =>
      format.name.replaceAll('Srgb', '').replaceAll('SRGB', '');

  @override
  void execute(RenderFrame frame) {
    final picture = frame.resources.texture(FrameResourceIds.frame);
    frame.resources.provide(FrameResourceIds.frame, picture);
    _copied = 0;
    final image = target;
    if (image == null) return;
    final views = frame.views;
    check(frame.device, image, views: views.length, format: picture.format);
    final copies = frame.device.beginTransferPass(label: name);
    for (final view in views) {
      final rect = view.viewport;
      final x = (rect.x * picture.width).round();
      final y = (rect.y * picture.height).round();
      final width = (rect.width * picture.width).round().clamp(0, image.width);
      final height = (rect.height * picture.height).round().clamp(
        0,
        image.height,
      );
      if (width == 0 || height == 0) continue;
      copies.copyTextureToTexture(
        TextureCopyLocation(picture, x: x, y: y),
        TextureCopyLocation(image, z: view.index),
        width: width,
        height: height,
      );
      _copied++;
    }
    copies.submit();
    _frames++;
  }
}

/// How far away the real world is, from one view, as an AR runtime
/// measures it: [width] × [height] distances in meters, row-major from the
/// top left, for the view at [view].
///
/// Infinity where the runtime saw nothing: nothing there occludes, and
/// neither does nought, which is how some runtimes say the same.
final class EnvironmentDepth {
  /// [distances] over [width] × [height], which must hold exactly as many;
  /// [fromView], when given, six numbers.
  EnvironmentDepth({
    required this.width,
    required this.height,
    required this.distances,
    this.view = 0,
    Float32List? fromView,
  }) : fromView = fromView ?? Float32List.fromList(_identity) {
    if (width < 1 || height < 1 || distances.length != width * height) {
      throw ArgumentError(
        'a depth image of ${width}x$height holds ${width * height} '
        'distances, not ${distances.length}',
      );
    }
    if (this.fromView.length != 6) {
      throw ArgumentError(
        'fromView is two affine rows, six numbers, not '
        '${this.fromView.length}',
      );
    }
  }

  static const List<double> _identity = <double>[1, 0, 0, 0, 1, 0];

  /// How the image sits on its view, since 1.0.0-rc.3: the image's u and v,
  /// both nought to one from the top left, as two affine rows of the view's
  /// own, `[a, b, c, d, e, f]` for `u' = a·u + b·v + c` and
  /// `v' = d·u + e·v + f`. The identity, the default, where the image covers
  /// the view's field exactly; a runtime that measures a wider or a turned
  /// field says so here (WebXR's `normDepthBufferFromNormView`).
  final Float32List fromView;

  /// Distances across.
  final int width;

  /// Distances down.
  final int height;

  /// The distances, in meters.
  final Float32List distances;

  /// Which of the frame's views it was measured from.
  final int view;
}

/// The node that puts the real world's depth in the frame, as a texture
/// under [id] that a node occluding virtual things with real ones reads.
///
/// **The frame's half of depth occlusion.** An AR session hands [depth]
/// each frame; this uploads it as one `r32Float` texture of meters and
/// writes it under [id], before the opaque scene. A frame with no depth
/// gets a single texel at infinity, so a reader never starves. The engine's
/// own reader is [EnvironmentOcclusionNode]; a plugin's node or a material
/// that declares [id] reads it too, and the graph orders it after this one.
final class EnvironmentDepthNode extends RenderNode {
  /// A node with no depth yet.
  EnvironmentDepthNode();

  /// Where the frame carries the real world's depth.
  static const ResourceId id = ResourceId('f3d.environment_depth');

  /// The depth the next frame uploads, or null for none.
  EnvironmentDepth? depth;

  /// A depth for each view measured, the left eye's and the right's, which
  /// the next frame uploads in place of [depth] when not empty — since
  /// 1.0.0-rc.3.
  ///
  /// **Per eye, where the runtime measures per eye.** A headset's
  /// environment depth is one image a view; [EnvironmentOcclusionNode] hides
  /// each view by its own (`EnvironmentDepth.view`), where [depth] alone
  /// hides one view and passes the others through. The first is written
  /// under [id], so a reader that takes one image takes the first view's.
  List<EnvironmentDepth> depths = const <EnvironmentDepth>[];

  /// The images of the last frames, a list a frame, newest last: one is
  /// given back only once as many frames as can be in flight have been
  /// drawn after it.
  final List<List<_Upload>> _uploaded = <List<_Upload>>[];

  /// What the last frame uploaded, each depth with its texture: what
  /// [EnvironmentOcclusionNode] compares with, view by view.
  List<(EnvironmentDepth, TextureHandle)> _measured =
      const <(EnvironmentDepth, TextureHandle)>[];

  /// How many frames of uploads are kept before the oldest is given back.
  static const int _kept = 4;

  @override
  String get name => 'environment depth';

  @override
  List<ResourceId> get writes => const <ResourceId>[id];

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforeOpaque;

  @override
  void execute(RenderFrame frame) {
    final device = frame.device;
    TextureHandle upload(EnvironmentDepth image) =>
        device.createTextureFromPixels(
          width: image.width,
          height: image.height,
          format: TextureFormat.r32Float,
          pixels: ByteData.sublistView(image.distances),
        );
    final measured = depths.isNotEmpty ? depths : <EnvironmentDepth>[?depth];
    _measured = <(EnvironmentDepth, TextureHandle)>[
      for (final image in measured) (image, upload(image)),
    ];
    final first = _measured.isEmpty
        ? upload(
            EnvironmentDepth(
              width: 1,
              height: 1,
              distances: Float32List.fromList(<double>[double.infinity]),
            ),
          )
        : _measured.first.$2;
    _uploaded.add(<_Upload>[
      if (_measured.isEmpty) _Upload(device, first),
      for (final (_, texture) in _measured) _Upload(device, texture),
    ]);
    while (_uploaded.length > _kept) {
      for (final upload in _uploaded.removeAt(0)) {
        upload.release();
      }
    }
    frame.resources.provide(id, first);
  }

  /// Once a frame: the world's depth is one image whatever the views.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  /// Gives back every texture uploaded: when the session that fed it ends,
  /// and when the registration that added the node is cancelled. Since
  /// 1.0.0-rc.1, `release`.
  @override
  void dispose() {
    for (final frame in _uploaded) {
      for (final upload in frame) {
        upload.release();
      }
    }
    _uploaded.clear();
    _measured = const <(EnvironmentDepth, TextureHandle)>[];
  }
}

/// The node that hides the scene behind the real world: where the room's
/// depth ([EnvironmentDepthNode]) is nearer than what the scene drew, the
/// scene's light is taken away, colour and alpha together, so a runtime
/// that shows its camera's picture behind the frame shows the hand held in
/// front of a model, the table leg in front of a chair — since 1.0.0-rc.3.
///
/// **The surface buffer's depth against the room's**, both metres along the
/// view axis, per pixel of the view [environment]'s depth was measured from
/// (`EnvironmentDepth.view`, placed on it by `EnvironmentDepth.fromView`);
/// the frame's other views pass through. Where the runtime measures every
/// view (`EnvironmentDepthNode.depths`, since 1.0.0-rc.3), each eye is
/// hidden by its own depth. The scene is kept whole up to the
/// room's depth and gone [feather] metres behind it, so the coarse edge of a
/// depth image fades instead of flickering.
///
/// **What it costs is the surface buffer.** It reads it, so the scene pass
/// attaches it, and a scene pass with it attached does not multisample. A
/// device that cannot attach it skips this pass, and says so, as it skips
/// every reader of the buffer; a bundle built before the
/// `EnvironmentOcclusion` stage existed draws the picture unchanged.
///
/// After the whole scene and before any post step (`RenderAnchor.afterScene`),
/// so a hidden light does not bloom. Off unless added: an AR session adds it
/// with the depth node when depth occlusion is asked for.
final class EnvironmentOcclusionNode extends RenderNode {
  /// A node hiding the scene behind what [environment] uploads, faded over
  /// [feather] metres.
  EnvironmentOcclusionNode({required this.environment, double feather = 0.05})
    : _feather = _checkedFeather(feather);

  /// The depth it compares with: the node that uploads it, which says which
  /// view it was measured from and how it sits on that view.
  final EnvironmentDepthNode environment;

  /// The name of the stage it draws with.
  static const String stage = 'EnvironmentOcclusion';

  /// How far behind the room's depth the scene is gone entirely, in metres,
  /// above nought: 5 cm unless set.
  double get feather => _feather;
  set feather(double value) => _feather = _checkedFeather(value);
  double _feather;

  static double _checkedFeather(double value) {
    if (!(value > 0.0) || !value.isFinite) {
      throw ArgumentError.value(value, 'feather', 'is not above nought');
    }
    return value;
  }

  /// One block a measured view, so no draw's numbers are written over by
  /// the next draw's before it is submitted.
  final List<EnvironmentOcclusionInfoBlock> _infos =
      <EnvironmentOcclusionInfoBlock>[];
  GraphicsDevice? _stageDevice;
  ShaderHandle? _stage;

  @override
  String get name => 'environment occlusion';

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.hdrColor,
    FrameResourceIds.surfaceBuffer,
    EnvironmentDepthNode.id,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.afterScene;

  /// Once a frame: each depth image is drawn for the view it was measured
  /// from, all in the one run.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  /// Each view's depth, one draw a measured view: the frame's picture goes
  /// through as many draws as the runtime measured views, each hiding its
  /// own view's rectangle and passing the rest through (since 1.0.0-rc.3,
  /// per eye; one draw where the runtime measures one view).
  @override
  void execute(RenderFrame frame) {
    var source = frame.resources.texture(FrameResourceIds.hdrColor);
    final stage = _stageOn(frame.device);
    final views = frame.views;
    final measured = <(EnvironmentDepth, TextureHandle)>[
      for (final pair in environment._measured)
        if (pair.$1.view < views.length) pair,
    ];
    if (stage == null || measured.isEmpty) {
      frame.resources.provide(FrameResourceIds.hdrColor, source);
      return;
    }
    final surface = frame.resources.texture(FrameResourceIds.surfaceBuffer);
    while (_infos.length < measured.length) {
      _infos.add(EnvironmentOcclusionInfoBlock());
    }
    for (final (i, (depth, texture)) in measured.indexed) {
      final info = _infos[i];
      final rect = views[depth.view].viewport;
      final from = depth.fromView;
      info.viewRect
        ..[0] = rect.x
        ..[1] = rect.y
        ..[2] = rect.width
        ..[3] = rect.height;
      info.depthU
        ..[0] = from[0]
        ..[1] = from[1]
        ..[2] = from[2];
      info.depthV
        ..[0] = from[3]
        ..[1] = from[4]
        ..[2] = from[5];
      info.params
        ..[0] = _feather
        ..[1] = 1.0;
      final target = frame.resources.transient(
        RenderTargetDescriptor(
          width: source.width,
          height: source.height,
          format: source.format,
        ),
      );
      frame.services.drawFullscreen(
        FullscreenDraw(
          target: target,
          fragment: stage,
          textures: <String, TextureHandle>{
            'scene_texture': source,
            'surface_texture': surface,
            'environment_depth_texture': texture,
          },
          uniforms: <String, Map<String, Float32List>>{info.name: info.members},
          sampler: SamplerDescriptor.nearestClamp,
        ),
      );
      source = target;
    }
    frame.resources.provide(FrameResourceIds.hdrColor, source);
  }

  /// The stage on [device], looked up once per device; null where the
  /// bundle predates it.
  ShaderHandle? _stageOn(GraphicsDevice device) {
    if (!identical(device, _stageDevice)) {
      _stageDevice = device;
      _stage = device.shaders[stage];
    }
    return _stage;
  }

  /// The stage went with the device; the next frame looks it up again.
  @override
  void restored(RestoredContext context) {
    _stageDevice = null;
    _stage = null;
  }
}

/// One frame's depth texture and the device that made it.
final class _Upload {
  const _Upload(this.device, this.texture);

  final GraphicsDevice device;
  final TextureHandle texture;

  /// Gives [texture] back to [device].
  void release() => device.releaseTexture(texture);
}
