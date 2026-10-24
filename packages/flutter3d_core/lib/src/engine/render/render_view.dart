import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../../formats/pipeline_document.dart' show PipelineDocument;
import '../scene/camera_node.dart';
import '../scene/mesh_node.dart';
import 'render_settings.dart';

/// How a sub-list of draws is ordered.
///
/// Modes rather than one hardcoded policy: the right order
/// depends on what is being drawn, and the caller knows that better than the
/// renderer does.
///
/// A `final class` with const instances rather than an enum, so a mode added
/// later does not break a `switch` outside. [name] is its wire name.
final class SortMode {
  const SortMode._(this.name);

  /// The stable name, as a file or a tool writes it.
  final String name;

  /// Group by pipeline, then material, then near-to-far. The default for opaque
  /// geometry: it minimises pipeline changes, which here are the most
  /// expensive state change there is.
  static const SortMode stateThenDepth = SortMode._('stateThenDepth');

  /// Far-to-near. Required for correct alpha blending.
  static const SortMode backToFront = SortMode._('backToFront');

  /// Near-to-far, to let early-z reject more fragments.
  static const SortMode frontToBack = SortMode._('frontToBack');

  /// Respect only `RenderMaterial.drawBucket`, leaving the rest in submission order.
  static const SortMode manual = SortMode._('manual');

  /// Submission order.
  static const SortMode none = SortMode._('none');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static SortMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every mode.
  static const List<SortMode> values = <SortMode>[
    stateThenDepth,
    backToFront,
    frontToBack,
    manual,
    none,
  ];

  @override
  String toString() => 'SortMode.$name';
}

/// The render layers a node is on and a view draws: a 32-bit mask, bit 0
/// the default layer a node is on.
///
/// **Thirty-two bits on every platform.** A default of `~0` was all 64 bits
/// on the VM and all 32 under dart2js, so a node on bit 40 was drawn by a
/// default view on one and by none on the other. Bits 32 and up are not a
/// layer anywhere; light channels (`LightChannels`) and collision layers
/// (`Layers`) have the same width.
abstract final class RenderLayers {
  /// Every layer: what a view, a ray and a reflection see by default.
  static const int all = 0xFFFFFFFF;

  /// No layer: a node on none is drawn by no view.
  static const int none = 0;

  /// The layer a node is on unless it says otherwise, bit 0.
  static const int standard = 1;

  /// Layer [index] alone, from 0 to 31.
  static int only(int index) {
    assert(index >= 0 && index < 32, 'a layer is a bit from 0 to 31');
    return 1 << index;
  }
}

/// One camera drawing into one target, as an object that lives across frames
/// — item 26 of the 1.0 scope.
///
/// **What a view owns.** Its [camera], where it draws ([texture], or the
/// frame's surface when that is null), its own settings and visibility hook
/// in [settings], and what a frame remembers for the next one: the temporal
/// resolve's history, the reprojection's last view-projection and the
/// effects carried across frames. Those are kept by the renderer **per
/// view**, not per renderer and not per [CameraNode], so two views of one
/// camera — a stereo pair, an editor's viewports, a picture-in-picture —
/// each keep their own and none blends another's last frame into its own.
/// What is shared is everything that is not about one view: pipelines,
/// meshes, textures, the shadow maps of a frame.
///
/// **Two kinds of target.**
///
///  * The surface: `Renderer.render` draws every surface view of the call
///    into the frame it hands back, each into its [viewportFraction] of it —
///    a split screen is two views. This is what the constructor makes.
///  * A texture: [CameraView.texture] makes a view that draws into a texture
///    of its own, for a material to show — a security monitor, a portal, a
///    minimap. Added to a scene with `Scene.addTextureView`, it is drawn
///    every frame (or once, see [CameraViewSettings.refreshEveryFrame]) with
///    the scene's lights and shadows, before the scene that shows it. It is
///    what `RenderTexture` was before 1.0.
///
/// **Owned by whoever made it**, and released with [dispose]: the texture
/// of a texture view and the history every renderer kept for it.
///
/// The fields a frame reads directly — [camera], [viewportFraction],
/// [layerMask], [priority], [clearColor], the two sorts and [cut] — stay
/// mutable fields, as they were on the descriptor this grew from; anything
/// added from 1.0 on arrives in [settings], so the constructor does not grow.
final class CameraView {
  /// A view of [camera] onto the frame's surface.
  CameraView({
    required this.camera,
    this.viewportFraction = const ViewportRect(0.0, 0.0, 1.0, 1.0),
    this.layerMask = RenderLayers.all,
    this.priority = 0,
    LinearColor? clearColor,
    this.opaqueSort = SortMode.stateThenDepth,
    this.transparentSort = SortMode.backToFront,
    this.cut = false,
    this.settings = const CameraViewSettings(),
  }) : clearColor = clearColor ?? defaultClearColor,
       _texture = null,
       _device = null;

  /// A view of [camera] into a texture of [width] × [height] of its own, made
  /// on [device] — what `RenderTexture.create` made before 1.0.
  ///
  /// [texture] holds sRGB bytes, the way a picture loaded from a file does,
  /// so it goes into a material's albedo or emissive slot as one. The light
  /// is multiplied by the view's exposure ([CameraViewSettings.exposure],
  /// by default the one its settings expose a frame at) and clipped at one; tone
  /// mapping is left to the frame that shows it. Its first row is the top of
  /// the picture on every backend, as an uploaded image's is.
  ///
  /// Drawn by the same pass as a planar reflection's: the scene's meshes
  /// with the frame's lights and shadows and its sky, before the frame's own
  /// scene, with no post chain and nothing a contributor draws.
  factory CameraView.texture(
    GraphicsDevice device, {
    required CameraNode camera,
    required int width,
    required int height,
    int layerMask = RenderLayers.all,
    LinearColor? clearColor,
    CameraViewSettings settings = const CameraViewSettings(),
  }) {
    if (width < 1 || height < 1) {
      throw ArgumentError(
        'a texture view of ${width}x$height has no pixels to draw into; ask '
        'for at least one each way',
      );
    }
    return CameraView._texture(
      device,
      device.createTexture(
        RenderTargetDescriptor(
          width: width,
          height: height,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      ),
      camera: camera,
      layerMask: layerMask,
      clearColor: clearColor ?? defaultClearColor,
      settings: settings,
    );
  }

  CameraView._texture(
    GraphicsDevice this._device,
    TextureHandle this._texture, {
    required this.camera,
    required this.layerMask,
    required this.clearColor,
    required this.settings,
  }) : viewportFraction = const ViewportRect(0.0, 0.0, 1.0, 1.0),
       priority = 0,
       opaqueSort = SortMode.stateThenDepth,
       transparentSort = SortMode.backToFront,
       cut = false;

  /// Whether this frame is a cut: the camera jumped rather than moved, and
  /// nothing the temporal resolve remembers is worth keeping — `R2`. Set for
  /// the one frame after a jump and cleared again; a cut every frame is a
  /// resolve that never resolves anything.
  bool cut;

  /// Where the view looks from, with its own projection; the aspect is the
  /// view's own rectangle's.
  CameraNode camera;

  /// Normalized rectangle within the target. Fractions rather
  /// than pixels so a view survives a resize unchanged. A texture view
  /// covers its whole texture.
  ViewportRect viewportFraction;

  /// Nodes are drawn only where `node.layerMask & view.layerMask != 0`; a
  /// 32-bit mask, every layer ([RenderLayers.all]) by default.
  int layerMask;

  /// Views are rendered in ascending priority: a lower number draws first.
  int priority;

  /// What shows where nothing was drawn and the sky is off: a linear color
  /// like every other the engine takes. A color a picker shows, in sRGB,
  /// goes in through `LinearColor.fromSrgb`. Assigned whole, and read every
  /// frame.
  LinearColor clearColor;

  /// The dark slate a view clears to when it is given no color.
  static final LinearColor defaultClearColor = LinearColor.fromSrgb(
    0.055,
    0.062,
    0.078,
  );

  /// How the opaque draws are ordered.
  SortMode opaqueSort;

  /// How the transparent draws are ordered.
  SortMode transparentSort;

  /// Everything about this view that is not one of the fields above, as one
  /// value — replaced whole, `view.settings = view.settings.copyWith(...)`.
  CameraViewSettings settings;

  final TextureHandle? _texture;
  final GraphicsDevice? _device;

  /// What a texture view draws into; null for a view of the surface.
  TextureHandle? get texture => _texture;

  /// Whether this view draws into a [texture] of its own — what a caller
  /// holding views of both kinds asks before reading [texture].
  bool get isTextureView => _texture != null;

  /// The size of [texture], or zero for a surface view (its size is the
  /// frame's).
  int get width => _texture?.width ?? 0;

  /// See [width].
  int get height => _texture?.height ?? 0;

  /// Meshes this view leaves out — the screen showing a texture view's
  /// picture, most often, which would otherwise show itself.
  final Set<MeshNode> excluded = <MeshNode>{};

  /// Whether this view is drawn this frame: [CameraViewSettings.visible]
  /// asked, or true when there is no hook.
  bool get isVisible => settings.visible?.call() ?? true;

  /// Asks for a texture view's picture to be drawn again on the next frame.
  void invalidate() => _generation++;

  int _generation = 0;
  int _drawnGeneration = -1;

  /// Whether [texture] holds a picture rather than an allocation's contents.
  bool get isDrawn => _drawnGeneration >= 0;

  /// Whether the next frame has to draw this texture view.
  bool get isDue =>
      settings.refreshEveryFrame || _drawnGeneration != _generation;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;
  bool _disposed = false;

  final List<void Function()> _onDispose = <void Function()>[];

  /// Gives back what this view owns: the history each renderer kept for it
  /// and, for a texture view, its [texture]. A disposed view is not drawn
  /// again; a second call does nothing.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final release in List<void Function()>.of(_onDispose)) {
      release();
    }
    _onDispose.clear();
    final texture = _texture;
    if (texture != null) _device?.releaseTexture(texture);
  }
}

/// What a renderer keeps per view: called by the renderer, not an
/// application. Not exported by `flutter3d_core.dart`.
extension CameraViewInternals on CameraView {
  /// Runs [release] when the view is disposed — how a renderer gives back
  /// the history textures it kept for this view.
  void whenDisposed(void Function() release) => _onDispose.add(release);

  /// Called by the renderer once the picture is in [CameraView.texture].
  void markDrawn() => _drawnGeneration = _generation;
}

/// The settings of one [CameraView] that are not its camera, target or
/// rectangle — the object its growing parameters go into, so that adding one
/// in a minor release changes no constructor.
///
/// Immutable; [copyWith] makes the next one.
final class CameraViewSettings {
  /// Options with every default: the frame's own settings and exposure,
  /// always visible, redrawn every frame.
  const CameraViewSettings({
    this.settings,
    this.visible,
    this.refreshEveryFrame = true,
    this.exposure,
    this.label,
    this.depthNear,
    this.window,
    this.pipeline,
    this.tags = const <String>{},
    this.eye,
  });

  /// The pipeline this view draws with, on top of what the renderer has
  /// applied: the steps its `off` list and the `offWhen` entries that hold
  /// for this view switch off in the frames the view leads, as
  /// `RendererSteps.settingsFor` would; null draws the frame as it is.
  ///
  /// So one file describes the phone, desktop and headset frames, and a
  /// rear-view mirror drawn by a view of its own drops its post-processing
  /// with a pipeline that switches the post steps off. Its nodes are not
  /// placed by naming it here — `RendererSteps.fromDocument` places them —
  /// and a placed node's `when` is asked about this view's [tags] and [eye].
  ///
  /// Read for a surface view leading a frame, where [settings] is read. A
  /// texture view is drawn without the post chain and the nodes already.
  final PipelineDocument? pipeline;

  /// What a pipeline's `when: {view: [...]}` matches this view by: a
  /// project's own names for its views — `mirror`, `minimap`, `editor`.
  /// Empty by default, which no `view` condition matches.
  final Set<String> tags;

  /// Which eye of a stereo pair this view is, `left` or `right`, for a
  /// pipeline's `when: {eye: [...]}`; null for a view that is no eye.
  final String? eye;

  /// This view's own settings, in place of the ones the frame was rendered
  /// with; null uses the frame's. Read for a texture view, and for a
  /// surface view drawn alone (the first view of a `render` call decides the
  /// frame's).
  final RenderSettings? settings;

  /// The visibility hook: asked before each frame, and a view that answers
  /// false is not drawn and keeps its history for when it is again — a
  /// minimap behind a closed panel, a monitor in a room nobody is in.
  /// Null is always visible.
  final bool Function()? visible;

  /// For a texture view: whether every frame draws it again. False draws it
  /// once and then only after `CameraView.invalidate`: a portrait of a room
  /// nobody changes is one picture, not sixty a second.
  final bool refreshEveryFrame;

  /// For a texture view: what the light is multiplied by before it is
  /// clipped and encoded, in place of the exposure its settings give.
  /// A linear multiplier.
  ///
  /// Null, the default, exposes the view as a frame drawn with its
  /// [settings] would be, or with the frame's where it has none
  /// (`RenderSettings.cameraExposure`): a monitor or a mirror of the scene
  /// shows it as bright as the screen does. A texture view does not meter,
  /// so the frame's auto exposure does not reach it.
  final double? exposure;

  /// The exposure a texture view with these settings draws at, inside a
  /// frame drawn with [frame]: [exposure], or else [settings]' camera
  /// exposure, or else [frame]'s.
  double exposureIn(RenderSettings frame) =>
      exposure ?? (settings ?? frame).cameraExposure;

  /// A name for a GPU debugger, a capture and the frame's report.
  final String? label;

  /// The near plane, in metres, this view's depth is drawn from where the
  /// frame's depth is reversed, in place of the one fitted to what the view
  /// holds; null fits it. Never nearer than the camera's own plane.
  ///
  /// For a picture drawn in parts, each part a view of a crop of one camera:
  /// fitted per part, the plane would follow what each part sees, and one
  /// surface would come out at a different depth in each. Ask
  /// `Renderer.depthNearFor` with the whole picture's view and hand every
  /// part the answer, as `capturePhoto` does.
  final double? depthNear;

  /// The larger frame the target is one window of; null draws the view as
  /// a frame of its own.
  ///
  /// The view's camera keeps the whole frame's projection, and the view
  /// fills the target, which is [FrameWindow.left], [FrameWindow.top] and the
  /// target's own size of the frame. Where the device lists
  /// `DeviceFeature.viewportBeyondTarget` and the frame is no larger than
  /// its largest texture, the scene's draws go through the frame's own
  /// projection and a viewport the size of the frame, placed so that only
  /// the window lands on the target: every pixel of it is shaded from the
  /// inputs the whole frame would give it — the same position, depth and
  /// shadow lookup. Everything that works on the finished target — bloom,
  /// ambient occlusion, the composite — and every device without the
  /// feature see the camera through a crop of its projection to the window
  /// instead, which is the same picture to within rounding.
  ///
  /// The window is drawn at its own size: a frame whose settings scale the
  /// render or resolve it over time is refused.
  final FrameWindow? window;

  /// These options with the given fields replaced. [settings], [visible],
  /// [exposure], [label], [depthNear], [window], [pipeline] and [eye] are
  /// reset to null by passing [clearSettings], [clearVisible],
  /// [clearExposure], [clearLabel], [clearDepthNear], [clearWindow],
  /// [clearPipeline] or [clearEye].
  CameraViewSettings copyWith({
    RenderSettings? settings,
    bool Function()? visible,
    bool? refreshEveryFrame,
    double? exposure,
    String? label,
    double? depthNear,
    FrameWindow? window,
    PipelineDocument? pipeline,
    Set<String>? tags,
    String? eye,
    bool clearSettings = false,
    bool clearVisible = false,
    bool clearExposure = false,
    bool clearLabel = false,
    bool clearDepthNear = false,
    bool clearWindow = false,
    bool clearPipeline = false,
    bool clearEye = false,
  }) => CameraViewSettings(
    settings: clearSettings ? null : settings ?? this.settings,
    visible: clearVisible ? null : visible ?? this.visible,
    refreshEveryFrame: refreshEveryFrame ?? this.refreshEveryFrame,
    exposure: clearExposure ? null : exposure ?? this.exposure,
    label: clearLabel ? null : label ?? this.label,
    depthNear: clearDepthNear ? null : depthNear ?? this.depthNear,
    window: clearWindow ? null : window ?? this.window,
    pipeline: clearPipeline ? null : pipeline ?? this.pipeline,
    tags: tags ?? this.tags,
    eye: clearEye ? null : eye ?? this.eye,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CameraViewSettings &&
          other.settings == settings &&
          other.refreshEveryFrame == refreshEveryFrame &&
          other.exposure == exposure &&
          other.label == label &&
          other.depthNear == depthNear &&
          other.window == window &&
          identical(other.pipeline, pipeline) &&
          other.tags.length == tags.length &&
          other.tags.containsAll(tags) &&
          other.eye == eye;

  @override
  int get hashCode => Object.hash(
    settings,
    refreshEveryFrame,
    exposure,
    label,
    depthNear,
    window,
    identityHashCode(pipeline),
    Object.hashAllUnordered(tags),
    eye,
  );
}

/// Where a render target sits in a larger frame: the frame is [width] ×
/// [height] pixels, and the target's top-left pixel is the frame's pixel
/// ([left], [top]). See [CameraViewSettings.window].
///
/// A photo drawn in tiles names one per tile, each with the photo's size
/// and the tile's corner, margin included.
final class FrameWindow {
  /// A window at [left], [top] of a [width] by [height] frame, in pixels.
  const FrameWindow({
    required this.width,
    required this.height,
    this.left = 0,
    this.top = 0,
  });

  /// The whole frame's width, in pixels.
  final int width;

  /// The whole frame's height, in pixels.
  final int height;

  /// The frame column the target's first column is, in pixels from the
  /// frame's left edge; negative where the target starts before the frame.
  final int left;

  /// The frame row the target's first row is, in pixels from the frame's
  /// top edge; negative where the target starts above the frame.
  final int top;

  @override
  bool operator ==(Object other) =>
      other is FrameWindow &&
      other.width == width &&
      other.height == height &&
      other.left == left &&
      other.top == top;

  @override
  int get hashCode => Object.hash(width, height, left, top);

  @override
  String toString() => 'FrameWindow(${width}x$height at $left, $top)';
}

/// Normalized viewport rectangle.
///
/// A local type rather than `dart:ui`'s `Rect`, so the render layer stays free of
/// Flutter's UI library and remains usable from a plain Dart test. Named
/// distinctly on purpose: `Rect` would collide with Flutter's in every file that
/// imports both.
final class ViewportRect {
  /// Fractions of the target, so every one of these belongs in `[0, 1]` and
  /// the rectangle has to stay inside it.
  ///
  /// Asserted rather than clamped, and rather than nothing — which is what it
  /// was. A rectangle running off the attachment is clipped by the driver, so
  /// it produces a picture rather than an error, and a different picture on
  /// each backend: the split-screen that is half off the bottom looks like a
  /// layout bug in the application and is a value nobody checked.
  const ViewportRect(this.x, this.y, this.width, this.height)
    : assert(x >= 0.0 && x <= 1.0, 'x is a fraction of the target'),
      assert(y >= 0.0 && y <= 1.0, 'y is a fraction of the target'),
      assert(width > 0.0 && width <= 1.0, 'width is a fraction, and not zero'),
      assert(
        height > 0.0 && height <= 1.0,
        'height is a fraction, and not zero',
      ),
      assert(x + width <= 1.0, 'the viewport runs off the right of the target'),
      assert(
        y + height <= 1.0,
        'the viewport runs off the bottom of the target',
      );

  /// Left edge, a 0..1 fraction of the target's width.
  final double x;

  /// Top edge, a 0..1 fraction of the target's height.
  final double y;

  /// A 0..1 fraction of the target's width.
  final double width;

  /// A 0..1 fraction of the target's height.
  final double height;

  /// Whether this viewport is the whole target.
  ///
  /// Nothing here asks: the engine sets the viewport either way and lets the
  /// hardware clip. It is for a caller writing a pass of its own that has a
  /// faster path when it owns the whole target — a full-target clear, or a blit
  /// that can skip the scissor — and needs to know which case it is in.
  bool get isFullTarget =>
      x == 0.0 && y == 0.0 && width == 1.0 && height == 1.0;

  @override
  String toString() => 'ViewportRect($x, $y, $width, $height)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewportRect &&
          other.x == x &&
          other.y == y &&
          other.width == width &&
          other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}
