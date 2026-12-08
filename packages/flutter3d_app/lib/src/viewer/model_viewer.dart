// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A product viewer in one widget: [ModelViewer3D].
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform, immutable;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';

import '../declarative/scene_widgets.dart';
import '../l10n/app_localizations.dart';
import '../photo/photo_image.dart';
import '../view/flutter3d_view.dart';
import '../view/scope.dart';
import '../view/view_settings.dart';
import 'network_asset_source.dart';
import 'viewer_ar.dart';
import 'viewer_environment.dart';

/// A model on a page, turned by the hand: what a product page, a
/// configurator or a catalogue card shows.
///
///     ModelViewer3D(
///       source: 'https://example.com/chair.glb',
///       semanticsLabel: 'An oak chair',
///       autoRotate: true,
///       hotspots: <Hotspot3D>[
///         Hotspot3D(
///           point: Vector3(0.0, 0.45, 0.2),
///           child: const Text('Oiled oak'),
///         ),
///       ],
///       ar: ViewerAr(usdz: Uri.parse('https://example.com/chair.usdz')),
///     )
///
/// **[source] is read wherever it says.** An `http:` or `https:` URL is read
/// over the network by a [NetworkAssetSource] of the viewer's own, through
/// [cache] (the [NetworkAssetCache.shared] one by default), with [headers];
/// nothing has to be registered. A path whose scheme the view's
/// [ModelDecoders] knows (an application's `cdn:`, a plugin's pak) is read
/// by that source, and an `https:` source the application registered wins
/// over the viewer's own. Any other path is the application's asset: a
/// source under `assets_src/` through the build hook's converted file, any
/// other bundled path as it stands (`loadModelByPath`). Under a
/// [Flutter3dScope], a source under `assets_src/` is read through the
/// scope's [ModelAssetCache], so a page of viewers of one model decodes it
/// once; the views share the scope's device either way.
///
/// **Framed when it arrives.** The camera turns round the model's middle,
/// at the distance its bounding sphere fills the view from, and that is
/// where [ModelViewer3DController.orbit]'s `reset` goes back to. The pitch
/// and yaw limits, [minDistance] and [maxDistance] bound the hand and the
/// controller alike; [autoRotate] idles on a turntable that a drag stops.
///
/// **It yields to a page that scrolls.** In a list, a vertical drag scrolls
/// the list and a horizontal one turns the model; the turntable holds while
/// the list moves; and a mouse wheel scrolls the page rather than zooming,
/// unless [wheelZoom] says otherwise.
///
/// **Says how far it has come.** [placeholder] stands over the view until
/// the model is in the scene; a thin bar shows the bytes as they arrive
/// and the stages after ([progressBuilder] draws another); a model that
/// will not load shows [errorBuilder]'s widget or a line saying so, and
/// tells [onError].
///
/// **What a configurator needs**, as values on every build: [variant]
/// dresses the model in one of the file's material variants, [parts] hides
/// or tints parts by name, [hotspots] pin widgets to points of its surface
/// (an [onTap] hands one where the finger landed), [environment] lights it.
///
/// **Sleeps between touches**: by default the view draws on request
/// ([FrameDemand.onRequest]), so a page of viewers at rest costs nothing.
///
/// [semanticsLabel] is what a screen reader says for the picture.
///
/// **The package's words, not the web's.** A page moving from the web's
/// `<model-viewer>` element finds its attributes here under the names the
/// other widgets use: `src` is [source], `alt` is [semanticsLabel],
/// `poster` is [placeholder], `background-color` is [clearColor],
/// `auto-rotate` is [autoRotate], `variant-name` is [variant].
final class ModelViewer3D extends StatefulWidget {
  /// A viewer of [source], framed when it loads, in the [ViewerEnvironment.neutral]
  /// light on a transparent background, unless said otherwise.
  const ModelViewer3D({
    super.key,
    required this.source,
    this.semanticsLabel,
    this.controller,
    this.headers = const <String, String>{},
    this.cache,
    this.placeholder,
    this.progressBuilder,
    this.errorBuilder,
    this.onProgress,
    this.onLoaded,
    this.onError,
    this.onTap,
    this.autoRotate = false,
    this.minPitch = -0.2,
    this.maxPitch,
    this.minYaw,
    this.maxYaw,
    this.minDistance,
    this.maxDistance,
    this.yaw = 0.6,
    this.pitch = 0.3,
    this.wheelZoom,
    this.pans = false,
    this.variant,
    this.parts = const <String, Part3D>{},
    this.hotspots = const <Hotspot3D>[],
    this.environment = ViewerEnvironment.neutral,
    this.clearColor = const LinearColor(0.0, 0.0, 0.0, 0.0),
    this.showsEnvironment = false,
    this.ar,
    this.arButtonBuilder,
    this.device = const DeviceSettings(),
    this.view = const ViewSettings(frames: FrameDemand.onRequest),
    this.plugins = const PluginSettings(),
  });

  /// Where the model is: a URL, a path with a registered scheme, or an
  /// asset path. Another [source] is another model, loaded in place of this
  /// one. The web's `src`.
  final String source;

  /// What a screen reader says for the picture: "An oak chair". Null says
  /// nothing. The web's `alt`.
  final String? semanticsLabel;

  /// What the application turns, frames and photographs the model with;
  /// null leaves it to the hand and the widget.
  final ModelViewer3DController? controller;

  /// Sent with every request when [source] is read over the network by the
  /// viewer's own source: an `Authorization`, a CDN's token.
  final Map<String, String> headers;

  /// Where a model read over the network by the viewer's own source is
  /// kept and revalidated from; null is [NetworkAssetCache.shared].
  final NetworkAssetCache? cache;

  /// What stands over the view until the model is in the scene: a picture
  /// of it, so a page does not jump. Null shows the view's [clearColor].
  /// The web's `poster`.
  final Widget? placeholder;

  /// What shows the load's progress over the view while it runs; null
  /// draws a thin bar along the bottom edge.
  final Widget Function(BuildContext context, ModelViewerProgress progress)?
  progressBuilder;

  /// What stands in the view when the model will not load; null says so in
  /// a line of text, in the app's language.
  final Widget Function(BuildContext context, Model3DFailure failure)?
  errorBuilder;

  /// Told as the load moves: the bytes, then each stage.
  final void Function(ModelViewerProgress progress)? onProgress;

  /// Told once the model is in the scene, with what it became: its parts,
  /// its variants, its materials.
  final void Function(ModelInstance instance)? onLoaded;

  /// Told once when the model will not load.
  final void Function(Model3DFailure failure)? onError;

  /// Called when a tap lands on the model, with the point of its surface:
  /// `tap.hotspot(child)` pins a widget there.
  final void Function(ModelViewerTap tap)? onTap;

  /// Whether the model turns on a turntable until a drag takes it. Read at
  /// the start and when it changes; [controller]'s orbit says whether it
  /// turns now.
  final bool autoRotate;

  /// The lowest the camera tilts, in radians; a little below level by
  /// default, so the underside of a product stays out of view. Null is the
  /// orbit's own limit, short of straight up.
  final double? minPitch;

  /// The highest the camera tilts, in radians; null is short of straight
  /// down.
  final double? maxPitch;

  /// The least yaw the camera turns to, in radians; null for no limit.
  final double? minYaw;

  /// The greatest yaw the camera turns to, in radians; null for no limit.
  final double? maxYaw;

  /// The closest a pinch brings the camera, in metres; null is a little
  /// outside the model's bounding sphere.
  final double? minDistance;

  /// The farthest a pinch takes it, in metres; null is three times the
  /// framing distance.
  final double? maxDistance;

  /// Where round the model the camera starts, in radians about world Y.
  final double yaw;

  /// How high above level the camera starts, in radians.
  final double pitch;

  /// Whether a mouse wheel zooms. Null zooms unless the viewer is in
  /// something that scrolls, where the wheel scrolls the page.
  final bool? wheelZoom;

  /// Whether a two-finger drag slides the model across the view.
  final bool pans;

  /// The material variant to wear, as the file names it; null wears the
  /// default look.
  final String? variant;

  /// What to change of the parts it names: shown, tinted, layered
  /// ([Part3D]).
  final Map<String, Part3D> parts;

  /// Widgets pinned to points of the model, shown once it has loaded.
  final List<Hotspot3D> hotspots;

  /// The light the model is lit with.
  final ViewerEnvironment environment;

  /// The colour behind the model, in linear light; transparent by default,
  /// so the page shows through. The web's `background-color`.
  final LinearColor clearColor;

  /// Whether the [environment] the model is lit with stands behind it, in
  /// place of [clearColor]: the studio or the street, turned as its light
  /// is (`SkySettings.showsEnvironment`). False by default, the colour.
  final bool showsEnvironment;

  /// [view] with the environment as its sky when [showsEnvironment] asks,
  /// which the view draws and a still is taken with.
  ViewSettings get _view => showsEnvironment
      ? view.copyWith(
          settings: view.settings.copyWith(
            sky: view.settings.sky.copyWith(
              enabled: true,
              showsEnvironment: true,
            ),
          ),
        )
      : view;

  /// How the model is handed to the phone's own AR viewer; null offers no
  /// AR.
  final ViewerAr? ar;

  /// What stands in the corner as the AR button, given a [ViewerArButton]
  /// that opens AR and names the route it takes; null draws a small
  /// labelled button. Shown only where [ar] can open.
  final Widget Function(BuildContext context, ViewerArButton button)?
  arButtonBuilder;

  /// The view's device: one to borrow, where to open one; under a
  /// [Flutter3dScope] the default borrows the scope's.
  final DeviceSettings device;

  /// The view's settings; it draws on request by default.
  final ViewSettings view;

  /// What the view's loop installs: plugins, and the registries a model is
  /// read with — a [ModelDecoders] among them whose schemes [source] may name.
  final PluginSettings plugins;

  @override
  State<ModelViewer3D> createState() => _ModelViewer3DState();
}

/// What the application turns, frames and photographs a [ModelViewer3D]
/// with, and what it reads the load from.
///
/// **The application's object**, made and disposed by the state that holds
/// it, held by one viewer at a time. Listenable: listeners hear the
/// progress move and the model arrive.
final class ModelViewer3DController extends ChangeNotifier {
  /// A controller turning the camera through [orbit], or one of its own.
  ModelViewer3DController({OrbitCamera3DController? orbit})
    : _ownsOrbit = orbit == null,
      orbit = orbit ?? OrbitCamera3DController();

  /// The camera's controller: `reset`, `flyTo`, the turntable, the hand
  /// held off.
  final OrbitCamera3DController orbit;
  final bool _ownsOrbit;

  _ModelViewer3DState? _viewer;

  /// Whether a [ModelViewer3D] holds this controller now.
  bool get isAttached => _viewer != null;

  /// Where the load stands.
  ModelViewerProgress get progress =>
      _viewer?._progress ?? ModelViewerProgress.queued;

  /// The scene underneath, once the view has a device: the engine, the
  /// graph and the camera, for what the viewer does not say itself.
  Scene3DController? get scene => _viewer?._scene;

  /// The model as it is in the scene, once it has loaded.
  ModelInstance? get instance => _viewer?._instance;

  /// The material variants the model has, as the file names them.
  List<String> get variants => instance?.variants ?? const <String>[];

  /// Frames the model again, from where the camera looks now.
  void frame({Duration duration = OrbitCamera3DController.defaultDuration}) =>
      _attached('frame')._frame(duration);

  /// The view as a picture of [width] × [height] pixels — the viewer's own
  /// size times the device pixel ratio when not given — on the background,
  /// or with [alpha] [PhotoAlpha.keep] cut out of it. The caller owns the
  /// image. Throws a [StateError] before the scene exists.
  Future<ui.Image> capture({
    int? width,
    int? height,
    PhotoAlpha alpha = PhotoAlpha.opaque,
  }) => _attached('capture')._capture(width, height, alpha);

  /// Opens the phone's AR viewer on the model, where the viewer's `ar` can;
  /// answers whether it opened. For an application that opens AR from a
  /// control of its own, outside the viewer: the button the viewer draws
  /// takes the same path.
  Future<bool> openAr() => _attached('open AR')._openAr();

  _ModelViewer3DState _attached(String what) =>
      _viewer ??
      (throw StateError(
        'ModelViewer3DController cannot $what: no ModelViewer3D holds it',
      ));

  void _changed() => notifyListeners();

  @override
  void dispose() {
    if (_ownsOrbit) orbit.dispose();
    super.dispose();
  }
}

/// Where a [ModelViewer3D]'s load stands: the bytes while its file arrives,
/// then the stage ([AssetLoadState]).
@immutable
final class ModelViewerProgress {
  /// The load at [state], with [bytes] of the file so far.
  const ModelViewerProgress(this.state, {this.bytes});

  /// Nothing asked yet.
  static const ModelViewerProgress queued = ModelViewerProgress(
    AssetLoadState.queued,
  );

  /// The stage.
  final AssetLoadState state;

  /// The file's bytes so far, and its length where the source knows it;
  /// null before any arrived, and for a model read from a cache.
  final AssetProgress? bytes;

  /// Whether the model is in the scene.
  bool get isDone => identical(state, AssetLoadState.uploaded);

  /// Whether the load failed.
  bool get hasFailed => identical(state, AssetLoadState.failed);

  /// How far along, nought to one, for a bar: the file's bytes are the
  /// first nine tenths, decoding the rest; null while the length is not
  /// known, and for a failure.
  double? get fraction {
    if (isDone) return 1.0;
    if (hasFailed) return null;
    if (identical(state, AssetLoadState.decoded)) return 0.95;
    final arrived = bytes?.fraction;
    return arrived == null ? null : arrived * 0.9;
  }

  @override
  bool operator ==(Object other) =>
      other is ModelViewerProgress &&
      identical(other.state, state) &&
      other.bytes?.received == bytes?.received &&
      other.bytes?.total == bytes?.total;

  @override
  int get hashCode => Object.hash(state, bytes?.received, bytes?.total);

  @override
  String toString() => 'ModelViewerProgress(${state.name}, $bytes)';
}

/// A Flutter widget pinned to a point of a [ModelViewer3D]'s model: a label
/// on a part, a button over a feature.
///
/// **[point] is in the model's own space**, as a tap on it answers
/// ([ModelViewerTap.point]) and as the file's coordinates are; the
/// viewer never moves the model, so the point stays on it as the camera
/// turns. With [normal], the surface's direction there, the anchor stands a
/// hair off the surface so the surface does not hide it.
///
/// Hidden behind the model while [occlude], as [Anchored3D] is.
@immutable
final class Hotspot3D {
  /// [child] at [point], centred on it, hidden when the model is in
  /// front, unless said otherwise.
  const Hotspot3D({
    required this.point,
    required this.child,
    this.normal,
    this.id,
    this.alignment = Alignment.center,
    this.offset = Offset.zero,
    this.occlude = true,
    this.leader,
  });

  /// The point, in the model's space.
  final Vector3 point;

  /// The surface's direction at [point], when known.
  final Vector3? normal;

  /// What tells this hotspot from the others across a rebuild; null uses
  /// its place in the list.
  final Object? id;

  /// What is pinned there.
  final Widget child;

  /// Which point of [child] sits on the point, plus [offset].
  final Alignment alignment;

  /// How far from the point [child] is placed, in logical pixels.
  final Offset offset;

  /// Whether the model hides it when it is behind.
  final bool occlude;

  /// A line from the point to [child], when given.
  final AnchorLeader3D? leader;
}

/// A tap on a [ModelViewer3D]'s model: where on its surface, and which part.
final class ModelViewerTap {
  ModelViewerTap._(this.tap);

  /// The tap as the scene had it.
  final Tap3D tap;

  /// The point of the surface, in the model's space.
  Vector3 get point => tap.hit.point.clone();

  /// The surface's direction there.
  Vector3 get normal => tap.hit.normal.clone();

  /// The part tapped, named as the file names it.
  MeshNode? get part => tap.hit.node;

  /// [child] pinned where the tap landed.
  Hotspot3D hotspot(Widget child, {Object? id}) => Hotspot3D(
    point: point.clone(),
    normal: normal.clone(),
    id: id,
    child: child,
  );
}

class _ModelViewer3DState extends State<ModelViewer3D> {
  late final ModelViewer3DController _own = ModelViewer3DController();
  ModelViewer3DController get _controller => widget.controller ?? _own;
  OrbitCamera3DController get _orbit => _controller.orbit;

  Scene3DController? _scene;
  ModelInstance? _instance;
  Model3DFailure? _failure;
  ModelViewerProgress _progress = ModelViewerProgress.queued;

  /// Bumped with each new [ModelViewer3D.source]: the model widget's key.
  int _generation = 0;

  /// Calls off the load of the generation it was made for.
  AssetCancel _cancel = AssetCancel();

  /// The model a scope's cache holds for this viewer, while it is shown.
  ResourceHandle<ModelAsset>? _shared;

  /// The framing: the middle of the model and the distance its bounding
  /// sphere fills the view from.
  Vector3? _target;
  double _distance = 5.0;
  double _radius = 0.0;

  /// The environment on the scene now, and the cube it was built into.
  ViewerEnvironment? _environment;
  TextureHandle? _environmentTexture;
  double? _ambient;

  /// The list this viewer scrolls in, whose motion holds the turntable.
  ValueListenable<bool>? _scrolling;
  bool _heldForScroll = false;

  @override
  void initState() {
    super.initState();
    _controller._viewer = this;
    _orbit.isAutoRotating = widget.autoRotate;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrolling = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (!identical(scrolling, _scrolling)) {
      _scrolling?.removeListener(_scrolled);
      // ignore: always-remove-listener, removed through _scrolling on the next change and in dispose.
      scrolling?.addListener(_scrolled);
      _scrolling = scrolling;
    }
    _underScope = Flutter3dScope.isUnder(context);
    _shareFromScope();
  }

  /// Whether a [Flutter3dScope] lends this viewer its device, which then
  /// outlives it.
  bool _underScope = false;

  @override
  void didUpdateWidget(ModelViewer3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      (oldWidget.controller ?? _own)._viewer = null;
      _controller._viewer = this;
    }
    if (oldWidget.autoRotate != widget.autoRotate) {
      _orbit.isAutoRotating = widget.autoRotate;
    }
    if (oldWidget.source != widget.source) _restart();
    _applyEnvironment();
  }

  /// A new [ModelViewer3D.source]: the old load called off, the model widget
  /// made again under a new key.
  void _restart() {
    _cancel.cancel();
    _cancel = AssetCancel();
    _shared?.release();
    _shared = null;
    _generation++;
    _instance = null;
    _failure = null;
    _target = null;
    _report(ModelViewerProgress.queued);
    _shareFromScope();
  }

  /// The list started or stopped scrolling: the turntable holds while it
  /// moves, and turns again after unless a drag stopped it meanwhile.
  void _scrolled() {
    final moving = _scrolling?.value ?? false;
    if (moving && _orbit.isAutoRotating) {
      _heldForScroll = true;
      _orbit.isAutoRotating = false;
    } else if (!moving && _heldForScroll) {
      _heldForScroll = false;
      if (_orbit.isAttached) _orbit.isAutoRotating = true;
    }
  }

  static bool _isNetwork(String src) =>
      src.startsWith('https:') || src.startsWith('http:');

  /// Under a [Flutter3dScope], a source under `assets_src/` borrowed from
  /// the scope's cache, so a page of viewers decodes it once.
  void _shareFromScope() {
    if (_shared != null || !widget.source.startsWith('assets_src/')) return;
    final scope = Flutter3dScope.maybeOf(context);
    if (scope == null) return;
    final generation = _generation;
    _progress = const ModelViewerProgress(AssetLoadState.loading);
    final asked = scope.assets.acquire(widget.source);
    unawaited(
      asked.then(
        (ResourceHandle<ModelAsset> handle) {
          if (!mounted || generation != _generation) {
            handle.release();
            return;
          }
          setState(() => _shared = handle);
        },
        onError: (Object error, StackTrace stack) {
          if (mounted && generation == _generation) {
            _failed(
              Model3DFailure(
                error: error,
                stackTrace: stack,
                source: widget.source,
              ),
            );
          }
        },
      ),
    );
  }

  bool get _fromScope =>
      widget.source.startsWith('assets_src/') &&
      Flutter3dScope.maybeOf(context) != null;

  /// What the model widget is handed to load: the file read as
  /// [ModelViewer3D.source] says, decoded, and uploaded on [device].
  Future<ModelAsset> _load(GraphicsDevice device) async {
    final generation = _generation;
    final engine = _scene!.engine;
    final decoders = engine.decoders;
    final src = widget.source;
    _report(const ModelViewerProgress(AssetLoadState.loading));
    final read = AssetRead(
      onProgress: (AssetProgress bytes) {
        if (generation == _generation) {
          _report(ModelViewerProgress(AssetLoadState.loading, bytes: bytes));
        }
      },
      cancel: _cancel,
    );
    final lightingModels = engine.renderer.lightingModels;
    final document = decoders.sources.handles(src) || !_isNetwork(src)
        ? await loadModelByPath(
            src,
            decoders: decoders,
            read: read,
            lightingModels: lightingModels,
          )
        : await decodeModelInIsolate(
            decoders.withDecoders(
              ModelLoadRequest(
                source: NetworkAssetSource(
                  Uri.parse(src),
                  headers: widget.headers,
                  cache: widget.cache ?? NetworkAssetCache.shared,
                ),
                lightingModels: lightingModels,
              ),
            ),
            read: read,
          );
    if (generation == _generation) {
      _report(
        ModelViewerProgress(AssetLoadState.decoded, bytes: _progress.bytes),
      );
    }
    return ModelAsset.fromDocument(
      document,
      device: device,
      codecs: decoders.textureCodecs,
    );
  }

  /// [progress] taken, the controller's listeners and [onProgress] told; a
  /// rebuild after the frame being built, where it is told during one.
  void _report(ModelViewerProgress progress) {
    if (progress == _progress) return;
    void apply() {
      if (!mounted) return;
      setState(() => _progress = progress);
      widget.onProgress?.call(progress);
      _controller._changed();
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      // Taken now, so the controller reads it; drawn and told after the
      // frame being built.
      _progress = progress;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {});
        widget.onProgress?.call(progress);
        _controller._changed();
      });
    } else {
      apply();
    }
  }

  void _loaded(ModelInstance instance) {
    setState(() => _instance = instance);
    _report(
      ModelViewerProgress(AssetLoadState.uploaded, bytes: _progress.bytes),
    );
    _frameOn(instance, Duration.zero);
    widget.onLoaded?.call(instance);
  }

  void _failed(Model3DFailure failure) {
    setState(() => _failure = failure);
    _report(const ModelViewerProgress(AssetLoadState.failed));
    widget.onError?.call(failure);
  }

  void _frame(Duration duration) {
    final instance = _instance;
    if (instance != null) _frameOn(instance, duration);
  }

  /// The camera turned round [instance]'s middle, at the distance its
  /// bounding sphere fills the view from; that framing is where `reset`
  /// returns to.
  void _frameOn(ModelInstance instance, Duration duration) {
    final bounds = instance.root.subtreeBounds;
    if (bounds == null) return;
    final center = (bounds.min + bounds.max)..scale(0.5);
    final radius = math.max(
      ((bounds.max - bounds.min)..scale(0.5)).length,
      1e-4,
    );
    const fieldOfView = math.pi / 4;
    setState(() {
      _target = center;
      _radius = radius;
      _distance = radius / math.sin(fieldOfView * 0.5) * 1.25;
    });
    if (_orbit.isAttached) {
      _orbit.frame(bounds, duration: duration);
    }
  }

  void _created(Scene3DController scene) {
    _scene = scene;
    _ambient = scene.scene.ambientIntensity;
    _environment = null;
    _environmentTexture = null;
    _applyEnvironment();
  }

  /// [ModelViewer3D.environment] built into a cube on the scene's device and
  /// put on the scene, once per change; the cube before it given back.
  void _applyEnvironment() {
    final scene = _scene;
    final wanted = widget.environment;
    if (scene == null || wanted == _environment) return;
    final before = _environment;
    _environment = wanted;
    _releaseEnvironment(scene);
    // A source's cube is the `Environment3D` child's (see `build`), which
    // also turns it; a gradient after one starts from the scene's own turn.
    if (before?.source != null && wanted.source == null) {
      scene.scene
        ..environmentRotation = 0.0
        ..environmentIntensity = 1.0;
    }
    final sky = wanted.sky;
    if (sky != null && EnvironmentMap.isSupportedOn(scene.device)) {
      final cube = EnvironmentMap.fromSky(scene.device, sky);
      _environmentTexture = cube.texture;
      scene.scene
        ..environment = cube.texture
        ..environmentLevels = cube.levels;
    }
    scene.scene.ambientIntensity =
        wanted.intensity ?? _ambient ?? scene.scene.ambientIntensity;
    scene.engine.requestFrame();
  }

  void _releaseEnvironment(Scene3DController scene) {
    final texture = _environmentTexture;
    _environmentTexture = null;
    if (texture == null) return;
    if (identical(scene.scene.environment, texture)) {
      scene.scene
        ..environment = null
        ..environmentLevels = 0;
    }
    scene.device.releaseTexture(texture);
  }

  /// The device came back from a loss: the old cube went with the old
  /// device, and a new one is built on this.
  void _restored(Flutter3dEngine engine) {
    _environment = null;
    _environmentTexture = null;
    _applyEnvironment();
    widget.device.onDeviceRestored?.call(engine);
  }

  Future<ui.Image> _capture(int? width, int? height, PhotoAlpha alpha) {
    final scene = _scene;
    if (scene == null) {
      throw StateError('ModelViewer3D has no scene to capture yet');
    }
    final box = context.findRenderObject() as RenderBox?;
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final size = box != null && box.hasSize ? box.size : const Size(512, 512);
    return capturePhotoImage(
      renderer: scene.renderer,
      scene: scene.scene,
      camera: scene.camera,
      width: width ?? math.max(1, (size.width * ratio).round()),
      height: height ?? math.max(1, (size.height * ratio).round()),
      settings: widget._view.settings,
      clearColor: widget.clearColor,
      alpha: alpha,
    );
  }

  Future<bool> _openAr() async =>
      await widget.ar?.open(source: widget.source) ?? false;

  @override
  void dispose() {
    _cancel.cancel();
    _scrolling?.removeListener(_scrolled);
    _shared?.release();
    if (identical(_controller._viewer, this)) _controller._viewer = null;
    _own.dispose();
    // The view underneath went first and took its own device with it; a
    // borrowed one (a scope's) outlives this and gets the cube back.
    final scene = _scene;
    if (scene != null && (widget.device.device != null || _underScope)) {
      _releaseEnvironment(scene);
    }
    super.dispose();
  }

  Widget _model() {
    final shared = _shared;
    final hotspots = _instance == null
        ? const <Widget>[]
        : <Widget>[
            for (final (index, spot) in widget.hotspots.indexed)
              Node3D(
                key: ValueKey<Object>(spot.id ?? index),
                position: _lifted(spot),
                children: <Widget>[
                  Anchored3D(
                    alignment: spot.alignment,
                    offset: spot.offset,
                    occlude: spot.occlude,
                    leader: spot.leader,
                    child: spot.child,
                  ),
                ],
              ),
          ];
    final onTap = widget.onTap;
    return Model3D(
      key: ValueKey<int>(_generation),
      asset: shared?.value,
      load: shared == null ? _load : null,
      variant: widget.variant,
      parts: widget.parts,
      onLoaded: _loaded,
      onError: _failed,
      onTap: onTap == null ? null : (Tap3D tap) => onTap(ModelViewerTap._(tap)),
      children: hotspots,
    );
  }

  /// [spot]'s point, a thousandth of the model's size off the surface along
  /// its normal when it has one.
  Vector3 _lifted(Hotspot3D spot) {
    final normal = spot.normal;
    if (normal == null || normal.length2 == 0.0) return spot.point;
    return spot.point + normal.normalized() * (_radius * 1e-3);
  }

  @override
  Widget build(BuildContext context) {
    final wheel = widget.wheelZoom ?? Scrollable.maybeOf(context) == null;
    final framed = _target != null;
    final model = _fromScope && _shared == null ? null : _model();
    final scene = Scene3D(
      device: widget.device.copyWith(onDeviceRestored: _restored),
      view: widget._view,
      plugins: widget.plugins,
      clearColor: widget.clearColor,
      onCreated: _created,
      children: <Widget>[
        OrbitCamera3D(
          controller: _orbit,
          target: _target,
          distance: _distance,
          yaw: widget.yaw,
          pitch: widget.pitch,
          minPitch: widget.minPitch,
          maxPitch: widget.maxPitch,
          minYaw: widget.minYaw,
          maxYaw: widget.maxYaw,
          minDistance: widget.minDistance ?? (framed ? _radius * 1.1 : 0.5),
          maxDistance: widget.maxDistance ?? (framed ? _distance * 3.0 : 100.0),
          zoomSpeed: wheel ? 0.002 : 0.0,
          pans: widget.pans,
        ),
        if (widget.environment.source case final source?)
          Environment3D(
            source: source,
            rotation: widget.environment.rotation,
            size: ViewerEnvironment.sourceSize,
          ),
        ?model,
      ],
    );
    final failure = _failure;
    final ar = widget.ar;
    return Semantics(
      label: widget.semanticsLabel,
      image: widget.semanticsLabel != null,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ExcludeSemantics(
            excluding: widget.semanticsLabel != null,
            child: scene,
          ),
          if (!_progress.isDone && failure == null)
            if (widget.placeholder case final placeholder?)
              IgnorePointer(child: placeholder),
          if (failure != null)
            widget.errorBuilder?.call(context, failure) ??
                _DidNotLoad(failure: failure)
          else if (!_progress.isDone)
            IgnorePointer(
              child:
                  widget.progressBuilder?.call(context, _progress) ??
                  _ProgressBar(progress: _progress),
            ),
          if (ar != null &&
              _progress.isDone &&
              ar.isAvailable(source: widget.source))
            Positioned(
              right: 12.0,
              bottom: 12.0,
              child:
                  widget.arButtonBuilder?.call(
                    context,
                    ViewerArButton(
                      // Available means a platform with a route.
                      route: ViewerAr.routeFor(defaultTargetPlatform)!,
                      press: _openArPressed,
                    ),
                  ) ??
                  _ArButton(onPressed: _openArPressed),
            ),
        ],
      ),
    );
  }

  void _openArPressed() => unawaited(_openAr());
}

/// The default progress: a thin bar along the bottom edge, indeterminate
/// while the length is unknown.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress});

  final ModelViewerProgress progress;

  @override
  Widget build(BuildContext context) {
    final fraction = progress.fraction;
    return Align(
      alignment: Alignment.bottomLeft,
      child: SizedBox(
        height: 3.0,
        child: FractionallySizedBox(
          widthFactor: fraction ?? 0.3,
          alignment: Alignment.centerLeft,
          child: const ColoredBox(color: Color(0x99FFFFFF)),
        ),
      ),
    );
  }
}

/// The default for a model that will not load: one line, in the app's
/// language, the reason under it for whoever reads logs.
class _DidNotLoad extends StatelessWidget {
  const _DidNotLoad({required this.failure});

  final Model3DFailure failure;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      Flutter3dAppLocalizations.of(context).modelDidNotLoad,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Color(0xFF808080), fontSize: 14.0),
    ),
  );
}

/// The default AR button: a small rounded label.
class _ArButton extends StatelessWidget {
  const _ArButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = Flutter3dAppLocalizations.of(context).viewInAr;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onPressed,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xE6FFFFFF),
            borderRadius: BorderRadius.circular(18.0),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14.0,
              vertical: 8.0,
            ),
            child: ExcludeSemantics(
              child: Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF202020),
                  fontSize: 14.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
