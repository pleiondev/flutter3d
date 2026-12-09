/// One widget that owns an engine — item 25 of the 1.0 scope.
///
/// `SceneSurface` draws a scene a caller already set up: a device opened, a
/// renderer made, a loop stepped, focus, lifecycle and teardown all the
/// caller's. That stays, as the low level. [Flutter3dView] is everything
/// around it, so a first scene is about ten lines:
///
/// ```dart
/// Flutter3dView(
///   onCreated: (engine) => engine.scene.add(
///     MeshNode(
///       DeviceMesh.upload(engine.device, CuboidShape().build()),
///       RenderMaterial(baseColor: LinearColor.fromSrgb(0.9, 0.5, 0.2, 1.0)),
///     ),
///   ),
/// )
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show kDebugMode, kReleaseMode, ValueListenable, ValueNotifier;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show ParticleSystem;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        EngineLoop,
        FrameCadence,
        FrameSpan,
        InputState,
        IsolateSimulation,
        SimulationHandle,
        TimeSource,
        simFormats;

import '../backend_native.dart'
    if (dart.library.js_interop) '../backend_web.dart'
    show nativeApiOf, platformDevices, presentFrame, presentsInOneWidget;
import '../declarative/scene_widgets.dart' show Tap3D;
import '../device/device_readings.dart' show DeviceReadings;
import '../diagnostics/drawn_frames.dart'
    show noteDrawnFrame, registerViewRenderExtensions;
import '../diagnostics/parity_probe.dart' show ParityFrame;
import '../l10n/app_localizations.dart';
import '../surface/scene_surface.dart';
import '../widget_surface/widget_texture.dart';
import '../xr/xr_driver.dart';
import 'fallback_notice.dart';
import 'frame_info.dart';
import 'scope.dart';
import 'shown_devices.dart';
import 'simulation_placing.dart';
import 'view_runtime_shaders.dart';
import 'view_settings.dart';
import 'warm_up_start.dart';

/// What a [Flutter3dView] made, handed to [Flutter3dView.onCreated] once the
/// device is open: the scene to fill, the camera, the loop to add systems
/// and plugins to, and the renderer's single extension point.
///
/// **It says what it owns.** A device or renderer the view was handed is
/// borrowed — [ownsDevice] and [ownsRenderer] are false — and left alone
/// when the view goes; what the view opened or made itself it disposes.
final class Flutter3dEngine {
  Flutter3dEngine._({
    required this.devices,
    required GraphicsDevice device,
    required Renderer renderer,
    required this._scene,
    required this.view,
    required this.loop,
    required this.decoders,
    required this.runtimeShaders,
    required this.simulation,
    required this.log,
    required this.backendRefusals,
    required this.ownsDevice,
    required this.ownsRenderer,
    // A named parameter may not be private, and the two are replaced after
    // a device loss, so they are fields behind getters.
    // ignore: prefer_initializing_formals
  }) : _device = device,
       // ignore: prefer_initializing_formals
       _renderer = renderer,
       _published = ValueNotifier<PublishedState>(simulation.published);

  /// What the simulation published last, as the view saw it after the
  /// frame it drew: its step, its components and positions, its events, and
  /// what every probe read ([PublishedState.probes]).
  ///
  /// **The way a widget beside the view reads the simulation.** A gauge, a
  /// chart or a readout over the picture listens here (a
  /// `ValueListenableBuilder`, or [ProbeBuilder] for one probe) rather than
  /// reaching into the world, so it reads the same wherever the simulation
  /// runs: inline, or in an isolate (`SimulationPlacement.isolate`), where
  /// the state arrives as plain values. It changes at most once a frame the
  /// view draws, and not while the view is paused.
  ValueListenable<PublishedState> get published => _published;
  final ValueNotifier<PublishedState> _published;

  /// Brings [published] up to what [simulation] holds now.
  void _republish() {
    final now = simulation.published;
    if (!identical(now, _published.value)) _published.value = now;
  }

  /// The backends this engine chose its device from — its own registry, not
  /// one shared with other engines in the isolate. The registry it opens a
  /// device from again when the one it had is lost for good.
  final DeviceRegistry devices;

  /// The device the engine draws with.
  ///
  /// **Not the same object for the engine's whole life.** A device lost for
  /// good (a WebGPU device, a GPU reset) is replaced by one the engine opens
  /// from [devices], when it opened the first itself; see
  /// [Flutter3dView.onDeviceRestored]. Read it where it is used rather than
  /// keeping it.
  GraphicsDevice get device => _device;
  GraphicsDevice _device;

  /// The renderer. Its `renderSteps` is the one place a frame is extended,
  /// and the loop's plugins are handed it as a registry.
  ///
  /// Made again after a device loss, over the device that came back; the
  /// new one takes over the old one's `renderSteps`, so the loop's plugins,
  /// installed again, extend it. Read it where it is used.
  Renderer get renderer => _renderer;
  Renderer _renderer;

  /// The loss the engine is waiting out, or null while the device works:
  /// a WebGL context the browser has not given back yet.
  DeviceLoss? get loss => _loss;
  DeviceLoss? _loss;

  /// Carries [particles]' live particles with every origin shift of this
  /// engine's scenes, until the registration is cancelled: the engine holds
  /// the origin, and the argument is what it carries. Particles hold
  /// positions in the scene's space and are not nodes the shift moves.
  ///
  /// Through `ParticleSystem.followOrigin` on [scene], and again on the
  /// scene a game swaps in: the system's one handler per scene, so a system
  /// a `Particles3D` draws as well moves once a shift, not twice.
  Registration carryWithOrigin(ParticleSystem particles) {
    final follower = _shiftFollowers.putIfAbsent(
      particles,
      () => _Follower(particles.followOrigin(_scene)),
    );
    follower.holders++;
    var cancelled = false;
    return Registration(() {
      if (cancelled) return;
      cancelled = true;
      if (--follower.holders > 0) return;
      follower.onScene.cancel();
      _shiftFollowers.remove(particles);
    });
  }

  final Map<ParticleSystem, _Follower> _shiftFollowers =
      Map<ParticleSystem, _Follower>.identity();

  /// What the engine does with an origin shift the loop published: the
  /// scene's nodes move, and its handlers move what follows it — the
  /// particles among them.
  void _shiftOrigin(OriginShifted shift) => _scene.shiftOrigin(shift.to);

  /// The world being drawn: the one the view was given or made, until a
  /// game hands it another.
  ///
  /// **Settable, for a game whose levels are scenes of their own** —
  /// `LevelLoader.build` makes one per level. The next frame draws the new
  /// one, an origin shift moves it, and [camera] moves into it when it stood
  /// in the old one. The old scene is the game's: the view neither keeps nor
  /// disposes it.
  Scene get scene => _scene;
  set scene(Scene value) {
    if (identical(value, _scene)) return;
    final eye = camera;
    if (identical(eye.scene, _scene)) {
      eye.removeFromParent();
      value.add(eye);
    }
    _scene = value;
    for (final MapEntry(key: particles, value: follower)
        in _shiftFollowers.entries) {
      follower.onScene.cancel();
      follower.onScene = particles.followOrigin(value);
    }
  }

  Scene _scene;

  /// The view onto it: the camera, the settings, the history the temporal
  /// resolve keeps.
  final CameraView view;

  /// The loop: systems, plugins, input and the fixed step, advanced once a
  /// frame while the view is shown and the application in the foreground.
  final EngineLoop loop;

  /// The readers the loop's plugins brought: their model and material
  /// decoders, the asset schemes they read and their image formats
  /// (`ModelDecoders.textureCodecs`). The one among
  /// `PluginSettings.registries`, or a `Decoders` of the view's own handed
  /// to the loop beside the renderer's steps.
  ///
  /// **What a load in this engine passes**, with the renderer's lighting
  /// models, so a plugin's format, image codec and lit model reach the files
  /// it reads: `loadModelAsset(path, decoders: engine.decoders,
  /// lightingModels: engine.renderer.lightingModels)`, and
  /// `ModelAsset.fromDocument(..., codecs: engine.decoders.textureCodecs)`.
  final ModelDecoders decoders;

  /// What a data plugin's materials and render steps compile through while
  /// the game runs: the `RuntimeShaders` among `PluginSettings.registries`,
  /// or one the view built for [device]'s backend.
  ///
  /// **The view's own needs nothing from the application.** The software
  /// rasteriser evaluates a material's source; WebGL2 translates it against
  /// the engine's GLSL headers, read from `runtimeShaderHeadersAsset`;
  /// WebGPU splices it into the engine's compiled stage; Impeller finds the
  /// stage the build hook compiled (`pluginMaterialAssetFor`), through
  /// `PluginSettings.readBundle` when one is given. Its `statuses` say, by
  /// name, which material or step is off and why.
  final RuntimeShaders runtimeShaders;

  /// The simulation, wherever `LoopSettings.simulation` placed it: what a
  /// game submits input to and the view reads published state from.
  ///
  /// Inline (the default) it is a `LocalSimulation` over [loop]. Placed in
  /// an isolate it is an `IsolateSimulation`, stepped by the view once a
  /// frame and paused with it; [loop] then runs the view's own frame
  /// systems and plugins, and the world is the isolate's. On the web the
  /// same factory's loop runs here, stepped the same way.
  final SimulationHandle simulation;

  /// What the engine says about itself: the device it opened, a backend
  /// that would not start, a device lost, a callback that threw. The one
  /// the view was handed, or one of its own.
  final EngineLog log;

  /// Why the backends tried before the one that draws would not start, one
  /// line each; empty when the first one did. Not empty on a phone or a
  /// desktop with Impeller off, where the software rasteriser draws.
  final List<String> backendRefusals;

  /// Whether [device] was opened by the view and is disposed with it.
  final bool ownsDevice;

  /// Whether [renderer] was made by the view and is disposed with it.
  final bool ownsRenderer;

  /// The camera [view] looks through.
  CameraNode get camera => view.camera;

  /// Draws one frame at the next display refresh, for a view that draws on
  /// request (`FrameDemand.onRequest`): what a change made once calls — a
  /// turn of the camera by hand, a scroll of the wheel, a model that landed.
  /// The frame draws the scene as it stands, as a rebuild of the view does:
  /// nothing is stepped for it and no frame callback is called.
  ///
  /// **Not for motion that goes on by itself.** A fling, a clip, a camera
  /// travelling somewhere advance only in stepped frames; what moves with
  /// time holds [keepDrawing] until it stops instead.
  ///
  /// A view that draws on every refresh, or is held, draws that frame
  /// anyway, and one that has gone draws nothing; neither is an error.
  void requestFrame() => _onRequest?.call();

  /// What [requestFrame] tells the view, while it is shown.
  VoidCallback? _onRequest;

  /// What the ray through [position] hits first, as a [Tap3D], or null
  /// when it hits nothing or the view has not been laid out: [position] in
  /// the view's own logical pixels from its top-left corner, cast through
  /// [camera] into [scene].
  ///
  /// **The same cast `Flutter3dView.onTap` makes**, for an application
  /// that answers a pointer of its own — a long press, a menu at the place
  /// under the cursor, a drop. [kind] and [buttons] are carried into the
  /// answer as the pointer gave them.
  ///
  /// **A view drawing through several cameras casts through the pane under
  /// the point** — since 1.0.0-rc.3. With `ViewSettings.views` (a split
  /// screen, an editor's plan beside its perspective) the ray goes through
  /// the camera of the view whose viewport holds [position], within that
  /// rectangle and through its layers, the one drawn last where two
  /// overlap; a point in no view's rectangle hits nothing. It used to cast
  /// through [camera] across the whole view, whatever pane was tapped.
  Tap3D? hitTest(
    Offset position, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
    int buttons = kPrimaryButton,
  }) {
    final size = _size;
    if (size.isEmpty) return null;
    final views = _views;
    final pane = views == null ? null : _paneAt(views, position, size);
    if (views != null && pane == null) return null;
    final (eye, rect, layers) = switch (pane) {
      final CameraView view => (
        view.camera,
        Rect.fromLTWH(
          view.viewportFraction.x * size.width,
          view.viewportFraction.y * size.height,
          view.viewportFraction.width * size.width,
          view.viewportFraction.height * size.height,
        ),
        view.layerMask,
      ),
      null => (camera, Offset.zero & size, RenderLayers.all),
    };
    if (rect.isEmpty) return null;
    final hit =
        (Raycaster()
              ..setFromScreen(
                eye,
                position.dx - rect.left,
                position.dy - rect.top,
                width: rect.width,
                height: rect.height,
              )
              ..clipping = _clipping)
            .intersectScene(_scene, layerMask: layers);
    if (hit == null) return null;
    return Tap3D(
      hit: hit,
      localPosition: position,
      kind: kind,
      buttons: buttons,
    );
  }

  /// The view's size in logical pixels, as it was last laid out.
  Size _size = Size.zero;

  /// The views it draws through when `ViewSettings.views` gives several, as
  /// it was last laid out; null when it draws through [view] alone.
  List<CameraView>? _views;

  /// The view of [views] whose viewport holds [position] in a view of
  /// [size], the one drawn last where two do: views draw in ascending
  /// priority, and in list order within one.
  static CameraView? _paneAt(
    List<CameraView> views,
    Offset position,
    Size size,
  ) {
    final u = position.dx / size.width;
    final v = position.dy / size.height;
    final drawn = views.indexed.toList()
      ..sort(
        ((int, CameraView) a, (int, CameraView) b) =>
            a.$2.priority != b.$2.priority
            ? a.$2.priority.compareTo(b.$2.priority)
            : a.$1.compareTo(b.$1),
      );
    for (final (_, view) in drawn.reversed) {
      final r = view.viewportFraction;
      if (u >= r.x && u < r.x + r.width && v >= r.y && v < r.y + r.height) {
        return view;
      }
    }
    return null;
  }

  /// The section cuts the view draws with, as it was last laid out: a cast
  /// passes through what they take away, as the picture does.
  ClippingSettings? _clipping;

  /// Has a view that draws on request (`FrameDemand.onRequest`) draw and
  /// step on every display refresh, exactly as `FrameDemand.continuous`
  /// does, until the registration is cancelled: for whatever moves with
  /// time and would otherwise stand still between requests — a fling
  /// slowing down, a camera travelling to a place, a clip playing.
  ///
  /// **Held while it moves, cancelled when it stops.** The holds are
  /// counted: the view draws every refresh while any is live, and when the
  /// last is cancelled it draws one frame more, so the state the last step
  /// left is what stays on screen, and goes back to drawing on request.
  ///
  /// A view drawing continuously already does all this, and a hold changes
  /// nothing there. A hold taken on an engine whose view has gone does
  /// nothing, and cancelling one twice is cancelling it once.
  Registration keepDrawing() {
    if (_holds++ == 0) _onHoldsChanged?.call();
    return Registration(() {
      if (--_holds == 0) _onHoldsChanged?.call();
    });
  }

  /// How many registrations from [keepDrawing] are live.
  int _holds = 0;

  /// What the view is told when [_holds] leaves nought or comes back to
  /// it, while it is shown.
  VoidCallback? _onHoldsChanged;

  void _dispose() {
    _onRequest = null;
    _onHoldsChanged = null;
    for (final id in loop.plugins.order.toList().reversed) {
      if (loop.plugins.isEnabled(id)) loop.plugins.disable(id);
    }
    view.dispose();
    if (ownsRenderer) renderer.dispose();
    if (ownsDevice) device.dispose();
    _published.dispose();
  }
}

/// How many device pixels a [Flutter3dView] draws per logical pixel — its
/// resolution policy. An open set: a later minor may add a policy.
final class ViewResolution {
  const ViewResolution._(this._scale, this._maxPixels);

  /// The screen's resolution times [factor] — 0.5 draws a quarter of the
  /// pixels, which a phone may want for a 3D view behind its UI.
  const ViewResolution.scaled(double factor) : this._(factor, null);

  /// The screen's own, lowered until the view is no more than [maxPixels]
  /// device pixels in all.
  const ViewResolution.capped(int maxPixels) : this._(1.0, maxPixels);

  /// The screen's own: every device pixel drawn.
  static const ViewResolution native = ViewResolution._(1.0, null);

  final double _scale;
  final int? _maxPixels;

  /// The pixel ratio to draw a view of [size] logical pixels at, on a screen
  /// of [devicePixelRatio].
  double pixelRatioFor(double devicePixelRatio, Size size) {
    final ratio = devicePixelRatio * _scale;
    final cap = _maxPixels;
    if (cap == null || size.isEmpty) return ratio;
    final pixels = size.width * ratio * size.height * ratio;
    if (pixels <= cap) return ratio;
    return ratio * math.sqrt(cap / pixels);
  }
}

/// An engine as a widget: it opens a device, makes a renderer, runs an
/// [EngineLoop] with the plugins of [plugins], draws [scene] through a
/// [CameraView], and owns focus, input, lifecycle and teardown — item 25 of
/// the 1.0 scope. `SceneSurface` stays as the low level it is built on, and
/// `Scene3D` is sugar over this widget for a scene written as widgets.
///
/// **Its options come in four groups**: [device] (a device to borrow or
/// where to open one, what shows its frames, what a loss does), [view]
/// (settings, resolution, when it draws, the warm-up), [loop] (the step,
/// the input, where the simulation runs, the origin) and [plugins]. What is
/// left at the top is what a first scene names: the scene, the camera, the
/// callbacks, focus, restoration and the log.
///
/// **Focus.** [autofocus] is false by default: a 3D view is often one
/// widget on a page, and taking the keyboard from a text field is not its
/// call. A tap on the view focuses it. Key events reach [onKeyEvent] only
/// while it has focus — the input of this view, not the application's;
/// an `ActionMap` from `flutter3d_game` consumes them there.
///
/// **Lifecycle.** The loop and [onPausedChanged] pause when the view stops
/// being shown — `TickerMode` off, which a route that is not current and an
/// offstage subtree turn off — and when the application leaves the
/// foreground (`AppLifecycleState` other than resumed). An audio engine
/// pauses on [onPausedChanged]; it is the seam because this package does not
/// depend on one.
///
/// **One audio listener per view.** [onListenerMoved] is told where the
/// camera is and which way it faces after every frame: where the
/// application's `AudioListener` goes.
///
/// **Restoration.** With a [restorationId], [saveState] is asked for a
/// JSON-encodable value whenever the view pauses, and [restoreState] is
/// handed it back when the route is restored — a run snapshot and its save
/// slot, typically.
///
/// **Ownership.** A device or renderer handed in through [device] is
/// borrowed and left alone at dispose; one the view opened or made it
/// disposes, with the view and the loop's plugins. See [Flutter3dEngine].
///
/// **Under a [Flutter3dScope]** a view whose [device] names no device, no
/// renderer and no registry, as the default does, borrows the scope's
/// device and renderer and draws on its ticker: many views, one device,
/// one renderer, one cache of models. Until the scope's device is open the
/// view shows its placeholder; when the scope starts over on a device the
/// view starts again on it, [onCreated] called again.
///
/// **When the GPU backend will not start**, the view draws with the next
/// one it can open — the software rasteriser where Impeller is off — and
/// says so in a banner over the picture, which can be closed and which
/// `DeviceSettings.fallbackBanner` turns off. The reasons go to [log].
final class Flutter3dView extends StatefulWidget {
  /// A view of [scene] (a new, empty one by default) through [camera] (one
  /// at `(0, 1, 5)` looking at the origin by default).
  const Flutter3dView({
    super.key,
    this.scene,
    this.camera,
    this.onCreated,
    this.onBeforeFrame,
    this.onFrame,
    this.device = const DeviceSettings(),
    this.view = const ViewSettings(),
    this.loop = const LoopSettings(),
    this.plugins = const PluginSettings(),
    this.log,
    this.focusNode,
    this.autofocus = false,
    this.onKeyEvent,
    this.restorationId,
    this.saveState,
    this.restoreState,
    this.onPausedChanged,
    this.onListenerMoved,
    this.time,
    this.xr,
    this.onTap,
  });

  /// Called when a tap on the view lands on something in [scene], with the
  /// [Tap3D]: the mesh it landed on first (`tap.hit.node`), where in the
  /// world (`tap.hit.point`), and the pointer. A tap on nothing calls
  /// nothing. The cast is [Flutter3dEngine.hitTest]'s, through the engine's
  /// camera; null listens for no tap, and the view's other gestures and
  /// its focus are as they were.
  final void Function(Tap3D tap)? onTap;

  /// An XR session the view drives, or null for a view of the screen.
  ///
  /// **The runtime paces the frames.** The session is started once the
  /// device is open; from then on a frame is drawn when the runtime hands
  /// one (`XrSession.waitFrame`), and the loop's time is the gap between
  /// the display times it predicts (`DisplayTime`), so [time] is not asked.
  /// The frame's poses, planes and meshes enter the loop's input as
  /// external state, on the tape with their step; its controls drive
  /// `XrSettings.actions`; the camera is where the player stands and the
  /// eyes are placed under it by the runtime's poses and angles; what was
  /// drawn is copied into the runtime's images and the frame ends with the
  /// projection layer and a layer for each `XrSettings.panels`. The screen
  /// shows the eyes side by side. A session that refuses to start, or a
  /// device that cannot feed it, is the view's error ([ViewSettings.errorBuilder]).
  final XrSettings? xr;

  /// Where the simulation's time comes from: how many seconds each frame
  /// the view draws hands the loop. Null is the display's own clock,
  /// `TimeSource.realTime`.
  ///
  /// **The loop's step stays fixed whatever the source**, so a run is as
  /// deterministic at a tenth of real speed as at full: a slower source
  /// hands each frame less time, and the loop runs fewer steps. A
  /// laboratory slows its world with `TimeSource.scaled(0.1)` or steps it by
  /// hand with `TimeSource.manual()` (`ManualTime.advance` from a button); a
  /// digital twin replays a recorded log at the pace it was taken with
  /// `TimeSource.log`. Which display refreshes are drawn is still the
  /// display's ([ViewSettings.frameRateCap]); every frame drawn asks this
  /// source for its seconds, the frame callbacks are told them
  /// ([FrameInfo.seconds]), and a simulation placed in an isolate is
  /// stepped by them too.
  ///
  /// A source handed in is the caller's: the view asks it and never resets
  /// it, so a log goes on where it was when the view's ticker stops and
  /// starts again. Replacing it with another starts the new one from the
  /// next frame.
  final TimeSource? time;

  /// The world to draw; null makes an empty one, with a light.
  final Scene? scene;

  /// The camera to draw through; null makes one.
  final CameraNode? camera;

  /// Called once, when the device is open and the engine made: where a
  /// first scene adds its meshes, and a game its systems.
  final void Function(Flutter3dEngine engine)? onCreated;

  /// Called every frame the view draws, after the loop has stepped and
  /// before the frame is drawn, with one [EngineFrame]: the engine, the
  /// seconds since the last ([FrameInfo.seconds]) and what the renderer
  /// answered for the frame before ([FrameInfo.result]).
  ///
  /// One object, as `DeviceSettings.onDeviceLost` is handed, so it can say
  /// more without breaking a handler.
  final void Function(EngineFrame frame)? onFrame;

  /// Called every frame the view draws, with the engine and the frame (an
  /// [EngineFrame], as [onFrame]), before the loop steps: where a game reads a device that is
  /// polled, a gamepad, and decides whether the loop is paused this frame
  /// (`engine.loop.isPaused`), so the frame that reads a press is the frame
  /// it acts in.
  final void Function(EngineFrame frame)? onBeforeFrame;

  /// The device: one to borrow, where to open one, what shows its frames,
  /// what a loss does, and whether a fallback is said on screen.
  final DeviceSettings device;

  /// What is drawn and how: the frame's settings, the view's own, the
  /// resolution, when frames are drawn, what shows instead, the warm-up.
  final ViewSettings view;

  /// The loop: its step, its input, where the simulation runs, and when the
  /// origin follows the camera.
  final LoopSettings loop;

  /// What the loop installs, and the registries it hands them.
  final PluginSettings plugins;

  /// Where the engine says what it did and what went wrong, and the hook a
  /// crash reporter hangs on (`EngineLog.onCrash`): an error a frame
  /// callback or the loop threw is reported there before it is rethrown.
  /// Null makes one of the view's own, at [LogLevel.info]
  /// (`Flutter3dEngine.log`).
  final EngineLog? log;

  /// The view's focus node; null makes one.
  final FocusNode? focusNode;

  /// Whether the view takes focus when it is first shown. False by default.
  final bool autofocus;

  /// Key events while the view has focus.
  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  /// The restoration id of the view's saved state; null saves nothing.
  final String? restorationId;

  /// The state to save, as JSON-encodable values; asked when the view
  /// pauses.
  final Object? Function()? saveState;

  /// Hands back what [saveState] saved, when the route is restored.
  final void Function(Object? saved)? restoreState;

  /// Told when the view pauses (true) and resumes (false): where an audio
  /// engine pauses.
  final void Function(bool paused)? onPausedChanged;

  /// Told after every frame where the camera is in the world, which way it
  /// faces and which way is up, as one [ListenerPose]: where the view's
  /// audio listener goes.
  final void Function(ListenerPose ears)? onListenerMoved;

  @override
  State<Flutter3dView> createState() => _Flutter3dViewState();
}

class _Flutter3dViewState extends State<Flutter3dView>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        RestorationMixin {
  /// What the view says it did, under this source in the engine's log.
  static const String _source = 'flutter3d_app.view';

  /// The devices live views show, and the refusal of a second live view
  /// on one where a device shows in one widget only — nowhere since the web
  /// presenters own a canvas a placement.
  static final ShownDevices _showing = ShownDevices(
    oneWidgetPerDevice: presentsInOneWidget,
  );

  Flutter3dEngine? _engine;
  PlacedSimulation? _placed;

  /// What drives `widget.xr`, once its session has started.
  XrDriver? _xr;
  Flutter3dViewFailure? _failure;
  Ticker? _ticker;
  bool _shown = true;
  bool _foreground = true;
  bool _paused = false;
  FocusNode? _ownFocus;
  EngineLog? _ownLog;
  final RestorableStringN _saved = RestorableStringN(null);
  Object? _pendingRestore;
  bool _hasPendingRestore = false;
  StreamSubscription<DeviceLoss>? _losses;
  StreamSubscription<DeviceError>? _errors;
  late final FrameCadence _cadence = FrameCadence(time: widget.time);

  /// What an XR session's clock is asked with, set before every frame.
  final FrameSpan _xrSpan = FrameSpan();

  /// The vsync time the ticker's own count is added to: a ticker counts
  /// from nought each time it starts, and the cadence is handed one clock
  /// that only goes forward, so the source is asked across a stop and a
  /// start as if the stop had not happened rather than reset.
  Duration _ticks = Duration.zero;

  /// The last vsync time handed to the cadence, on that one clock.
  Duration _vsync = Duration.zero;

  /// What a material reads as `time`, `deltaTime` and `frame` (version 5 of
  /// the material language): the seconds [Flutter3dView.time] has answered
  /// since the view began, the last answer, and the frames drawn. The
  /// world's time rather than the display's, so a replay from a log draws
  /// its materials as they were.
  MaterialTime _materialTime = const MaterialTime(seconds: 0.0);

  /// Whether the fallback banner was closed.
  bool _bannerClosed = false;

  /// Whether the view has been laid out with a size, which starts the
  /// warm-up once.
  bool _laidOut = false;

  /// The size the warm-up starts at, laid out and waiting for the first
  /// frame of the scene to be presented, where it waits for that
  /// ([warmUpWaitsForPresent]); null otherwise.
  (int, int)? _warmUpWaiting;

  /// The warm-up's pending yield between two slices, while it runs: what
  /// [dispose] cancels so no slice runs on a renderer the view has let go.
  Timer? _warmUpYield;
  bool _warmUpStopped = false;

  /// What the renderer answered for the last frame drawn, for
  /// [FrameInfo.result].
  FrameResult? _drawn;

  /// Whether the view reads a [Flutter3dScope] above it: there is one, and
  /// the view's device settings name no device, renderer or registry.
  bool _underScope = false;

  /// What the scope shares now, once its device is open.
  Flutter3dScopeData? _scope;

  /// What the scope shared when the engine was made on it.
  Flutter3dScopeData? _openedOn;

  /// Why the scope has no device, as the view last heard it.
  Flutter3dViewFailure? _scopeFailure;

  /// Whether [_open] is between its start and its engine.
  bool _opening = false;

  /// The view's hold on the scope's ticker, while it draws every refresh.
  Registration? _driven;

  /// What the scope's clock is ahead of the view's, set on the first frame
  /// after the view joins it.
  Duration? _driverBase;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  EngineLog get _log => widget.log ?? (_ownLog ??= EngineLog());

  @override
  String? get restorationId => widget.restorationId;

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_saved, 'state');
    final text = _saved.value;
    if (text == null) return;
    final saved = jsonDecode(text);
    if (_engine == null) {
      _pendingRestore = saved;
      _hasPendingRestore = true;
    } else {
      widget.restoreState?.call(saved);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  /// Opens the engine, unless one is opening or the view waits for its
  /// scope's device.
  Future<void> _start() async {
    if (_opening) return;
    _opening = true;
    try {
      await _open();
    } finally {
      _opening = false;
    }
  }

  Future<void> _open() async {
    // Never inside `initState`, even with a device handed in: `onCreated`
    // may set state on a widget above this one, which is being built now.
    await Future<void>.value();
    if (!mounted) return;
    // Under a scope whose device is not open yet: the scope says when.
    final scope = _scope;
    if (_underScope && scope == null) return;
    _openedOn = scope;
    final log = _log;
    final options = widget.device;
    final refusals = <String>[...?scope?.backendRefusals];
    try {
      final devices = options.devices ?? scope?.devices ?? platformDevices();
      final borrowed = options.device ?? scope?.device;
      final device =
          borrowed ??
          await devices.open(
            width: options.canvasSize.width ?? 1280,
            height: options.canvasSize.height ?? 720,
            onIssue: (Issue issue) {
              refusals.add(issue.message);
              log.warning(issue.message, source: _source);
            },
          );
      if (!mounted) {
        if (borrowed == null) device.dispose();
        return;
      }
      _showing.claim(device, this);
      if (refusals.isNotEmpty) {
        log.warning(
          'drawing with ${device.backendName}, not the preferred backend',
          source: _source,
        );
      } else if (borrowed == null) {
        log.info('opened ${device.backendName}', source: _source);
      }
      final borrowedRenderer = options.renderer ?? scope?.renderer;
      final renderer = borrowedRenderer ?? Renderer.create(device: device);
      final scene = widget.scene ?? _defaultScene();
      final camera = widget.camera ?? _defaultCamera();
      if (camera.parent == null) scene.add(camera);
      final loopOptions = widget.loop;
      final plugins = widget.plugins;
      final given = plugins.registries.whereType<ModelDecoders>().firstOrNull;
      final decoders = given ?? Decoders();
      // The application's run-time shaders win; without them the view
      // builds its own for the device, so a data plugin's materials and
      // render steps draw with no code in the application. They load and
      // add through the engine's device and renderer as they are now, which
      // a lost device replaces.
      final handed = plugins.registries.whereType<RuntimeShaders>().firstOrNull;
      final shaders =
          handed ??
          await viewRuntimeShaders(
            backend: device.backendId,
            loadShaders: (ByteData bundle) =>
                (_engine?.device ?? device).loadShaders(bundle),
            addMaterials: (ShaderLibrary library) =>
                (_engine?.renderer ?? renderer).renderSteps.addMaterials(
                  library,
                ),
            read: plugins.readBundle ?? _bundled,
            warn: (String message, Object error) =>
                log.warning(message, source: _source, error: error),
            device: device,
          );
      if (!mounted) {
        if (borrowedRenderer == null) renderer.dispose();
        if (borrowed == null) device.dispose();
        return;
      }
      final loop = EngineLoop(
        input: loopOptions.input ?? InputState(),
        drainLook: loopOptions.drainLook,
        timing: loopOptions.timing,
        profile: loopOptions.profile,
        plugins: plugins.plugins,
        // The device's id, the word every manifest's `backends` is matched
        // by: a plugin for another backend is installed switched off, with
        // the reason.
        backend: device.backendId,
        // What the device reports, by the names every manifest's `requires`
        // and `nativeApis` use: a plugin the device does not meet is
        // installed switched off, with the key that refused it.
        pluginDevice: PluginDevice(
          features: <String>{
            for (final feature in device.features.all) feature.name,
          },
          limits: device.limits.toMap(),
          nativeApi: nativeApiOf(device),
        ),
        registries: <PluginRegistry>[
          ...plugins.registries,
          renderer.renderSteps,
          if (handed == null) shaders,
          // A plugin's model format, asset scheme and image codec land here,
          // where the engine's loads read them.
          if (given == null) decoders,
          // A plugin asks the loop for these by type; without them a format
          // or a VM extension it brings had nowhere to go.
          if (!plugins.registries.any((r) => r is FormatRegistry))
            FormatRegistry(<FormatSpec>[
              ...coreFormats,
              ...simFormats,
              ...plugins.formats,
            ]),
          if (!plugins.registries.any((r) => r is VmExtensions)) VmExtensions(),
          // The physical materials need no line here: the loop installs the
          // built-in `MaterialCatalog` itself, or the one among these.
        ],
      );
      final placed = await placeSimulation(
        loopOptions.simulation,
        loop,
        isolates: IsolateSimulation.isSupported,
      );
      if (!mounted) {
        unawaited(placed.dispose());
        if (borrowedRenderer == null) renderer.dispose();
        if (borrowed == null) device.dispose();
        return;
      }
      _placed = placed;
      // The picture and the simulation share one origin: a shift the loop
      // publishes moves the scene graph the same distance.
      loop.onOriginShift((shift) => _engine?._shiftOrigin(shift));
      final engine = Flutter3dEngine._(
        devices: devices,
        device: device,
        renderer: renderer,
        scene: scene,
        view: CameraView(camera: camera, settings: widget.view.camera),
        loop: loop,
        decoders: decoders,
        runtimeShaders: shaders,
        simulation: placed.handle,
        log: log,
        backendRefusals: List<String>.unmodifiable(refusals),
        ownsDevice: borrowed == null,
        ownsRenderer: borrowedRenderer == null,
      );
      setState(() => _engine = engine);
      // `ext.flutter3d.render.*` and `scene.*` on this view's own renderer
      // and scene unless the game registered its own, and `parity` drawing
      // the frame this view lays out either way.
      noteDrawnFrame(renderer, () => _drawnFrame(engine));
      if (!kReleaseMode) {
        registerViewRenderExtensions(
          () => identical(_engine, engine) ? engine.renderer : null,
          () => identical(_engine, engine) ? engine.scene : null,
        );
      }
      _loadPluginMaterials(engine);
      _guarded('onCreated', () => widget.onCreated?.call(engine));
      if (_hasPendingRestore) {
        widget.restoreState?.call(_pendingRestore);
        _hasPendingRestore = false;
        _pendingRestore = null;
      }
      _watchDevice(engine);
      engine
        .._onRequest = _requested
        .._onHoldsChanged = _holdsChanged;
      if (widget.xr case final xr?) {
        final driver = XrDriver(
          settings: xr,
          renderer: renderer,
          origin: camera,
          drawPanel: (XrPanelRequest panel) =>
              WidgetTexture(device)
                  .draw(panel.widget, width: panel.width, height: panel.height),
        );
        await driver.start(input: loop.input);
        if (!mounted) {
          unawaited(driver.close());
          return;
        }
        _xr = driver;
        log.info('started ${xr.session.runtimeName}', source: _source);
      }
      if (_everyRefresh) _startTicker();
    } on Object catch (error, stack) {
      log.error(
        switch (error) {
          DeviceUnavailableException(:final DeviceReport report) =>
            'the view could not start: ${report.describe()}',
          _ => 'the view could not start',
        },
        source: _source,
        error: error,
        stackTrace: stack,
      );
      if (mounted) {
        setState(
          () => _failure = Flutter3dViewFailure(
            error: error,
            stackTrace: stack,
            refusals: List<String>.unmodifiable(refusals),
          ),
        );
      }
    }
  }

  /// Runs [call], one of the application's callbacks or the loop, and
  /// reports what it throws to the log's crash reporters before it goes on
  /// to Flutter as it would have.
  void _guarded(String what, void Function() call) {
    try {
      call();
    } on Object catch (error, stack) {
      _log.reportCrash(
        error,
        stack,
        source: _source,
        message: '$what threw: $error',
      );
      rethrow;
    }
  }

  /// The stage names of the plugins' lighting models whose compiled stages
  /// the view has asked for, so each is read once per renderer.
  final Set<String> _materialsAsked = <String>{};

  /// Loads, for every lighting model a plugin registered with [engine]'s
  /// renderer, the stages the build hook compiled for it
  /// (`pluginMaterialAssetFor`), and hands them to the renderer: a lit-model
  /// plugin draws by being installed, with no loader of its own.
  ///
  /// **The project's copy, compiled for this SDK, in front.** Added through
  /// the application's `renderSteps.addMaterials`, so it is asked before
  /// whatever bundle the plugin shipped and loaded itself. A model the build
  /// compiled nothing for is left to the plugin; one whose bundle the device
  /// refuses is said in the log. Asked again once the plugins are ready
  /// (`PluginManager.whenReady`), and after a frame that switched plugins,
  /// for the models registered since.
  void _loadPluginMaterials(Flutter3dEngine engine) {
    for (final model in engine.renderer.lightingModels.registered) {
      final name = model.shaderName;
      if (!_materialsAsked.add(name)) continue;
      unawaited(_loadPluginMaterial(engine, name));
    }
    unawaited(
      engine.loop.plugins.whenReady().then((_) {
        if (!mounted || !identical(_engine, engine)) return;
        for (final model in engine.renderer.lightingModels.registered) {
          final name = model.shaderName;
          if (!_materialsAsked.add(name)) continue;
          unawaited(_loadPluginMaterial(engine, name));
        }
      }),
    );
  }

  Future<void> _loadPluginMaterial(Flutter3dEngine engine, String name) async {
    final asset = pluginMaterialAssetFor(name);
    final renderer = engine.renderer;
    ByteData? bytes;
    try {
      bytes = await (widget.plugins.readBundle ?? _bundled)(asset);
    } on Object {
      bytes = null;
    }
    if (bytes == null || !mounted || !identical(engine.renderer, renderer)) {
      return;
    }
    try {
      final library = await loadShaderBundleBytes(
        engine.device,
        bytes,
        asset: asset,
      );
      if (!mounted || !identical(engine.renderer, renderer)) return;
      renderer.renderSteps.addMaterials(library);
      engine.log.debug('loaded $asset', source: _source);
    } on Object catch (error, stack) {
      engine.log.warning(
        'the stages the build compiled for "$name" would not load',
        source: _source,
        error: error,
        stackTrace: stack,
      );
    }
  }

  /// [asset] from the application's bundle, or null when it has none.
  static Future<ByteData?> _bundled(String asset) async {
    try {
      return await loadRevalidatedAsset(asset);
    } on FlutterError {
      return null;
    }
  }

  static Scene _defaultScene() =>
      Scene()..add(LightNode()..lookAt(Vector3(-0.4, -1.0, -0.6)));

  static CameraNode _defaultCamera() => CameraNode()
    ..setPosition(0.0, 1.0, 5.0)
    ..lookAt(Vector3.zero());

  /// Links the scene's pipelines a slice at a time once the view has been
  /// laid out at [width] by [height] device pixels, so the first frames of
  /// play do not stall on each material's first draw; the frames drawn
  /// meanwhile are ordinary ones.
  void _warmUp(Flutter3dEngine engine, int width, int height) {
    if (!widget.view.warmUp) return;
    final views = widget.view.views ?? <CameraView>[engine.view];
    // The slices yield through a timer; run in a zone that keeps the one
    // pending, so a view that goes mid-way stops the warm-up there rather
    // than letting its next slice draw with a disposed renderer (and leave
    // a timer behind it).
    final yielding = ZoneSpecification(
      createTimer:
          (
            Zone self,
            ZoneDelegate parent,
            Zone zone,
            Duration duration,
            void Function() callback,
          ) {
            if (_warmUpStopped) return _StoppedTimer();
            return _warmUpYield = parent.createTimer(zone, duration, () {
              _warmUpYield = null;
              callback();
            });
          },
    );
    unawaited(
      runZoned(
        () => engine.renderer.warmUpInSlices(
          width: width,
          height: height,
          scene: engine.scene,
          views: views,
          settings: widget.view.settings,
          onProgress: (double done) {
            if (mounted) widget.view.onWarmUpProgress?.call(done);
          },
        ),
        zoneSpecification: yielding,
      ).then(
        (_) => engine.log.debug('warm-up done', source: _source),
        onError: (Object error, StackTrace stack) => engine.log.warning(
          'the warm-up stopped; the rest links on first draw',
          source: _source,
          error: error,
          stackTrace: stack,
        ),
      ),
    );
  }

  /// Follows [engine]'s device: what is done when it is lost, and when it
  /// comes back.
  void _watchDevice(Flutter3dEngine engine) {
    unawaited(_losses?.cancel());
    _losses = engine.device.lost.listen(
      (DeviceLoss loss) => unawaited(_onLoss(engine, loss)),
    );
    // What the API refused after the call returned: a stage WebGPU would not
    // compile arrives here at the next frame, and the device's broadcast
    // stream drops it when nobody listens. Once per operation, since a
    // refusal repeats every frame that asks again.
    final heard = <String>{};
    unawaited(_errors?.cancel());
    _errors = engine.device.errors.listen((DeviceError error) {
      if (!heard.add(error.operation)) return;
      engine.log.error(
        'the device refused ${error.operation}',
        source: _source,
        error: error.exception,
      );
      if (kDebugMode) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error.exception,
            library: 'flutter3d',
            context: ErrorDescription(
              'the device refused ${error.operation} after the call returned',
            ),
          ),
        );
      }
    });
  }

  Future<void> _onLoss(Flutter3dEngine engine, DeviceLoss loss) async {
    if (!mounted) return;
    if (loss.restored) {
      engine.log.info('the device came back', source: _source);
      // The same device, with every resource it held gone: the renderer
      // makes its own again from its registry, and the plugins are
      // installed again on it.
      _recover(engine, sameDevice: true);
      return;
    }
    engine.log.warning(
      'the device was lost: ${loss.reason}'
      '${loss.isRecoverable ? ', waiting for it' : ' for good'}',
      source: _source,
    );
    setState(() => engine._loss = loss);
    widget.device.onDeviceLost?.call(
      DeviceLostEvent(engine: engine, loss: loss),
    );
    if (loss.isRecoverable) return;
    // For good. A device the view opened is opened again from the same
    // registry; a borrowed one is its owner's, and so is the failure.
    if (!engine.ownsDevice || !engine.ownsRenderer) {
      engine.log.error('a borrowed device was lost for good', source: _source);
      setState(() => _failure = Flutter3dViewFailure(error: loss));
      return;
    }
    try {
      final canvas = widget.device.canvasSize;
      final device = await engine.devices.open(
        width: canvas.width ?? 1280,
        height: canvas.height ?? 720,
      );
      if (!mounted) {
        device.dispose();
        return;
      }
      _showing
        ..release(engine.device, this)
        ..claim(device, this);
      engine._device = device;
      _watchDevice(engine);
      _recover(engine);
    } on Object catch (error, stack) {
      engine.log.error(
        'no device would open again',
        source: _source,
        error: error,
        stackTrace: stack,
      );
      if (mounted) {
        setState(
          () =>
              _failure = Flutter3dViewFailure(error: error, stackTrace: stack),
        );
      }
    }
  }

  /// The renderer drawing on [engine]'s device as it is now, and the loop's
  /// plugins switched off and on again at the next step boundary so what
  /// they add is made on it.
  ///
  /// On the [sameDevice], restored, the renderer stays and makes what it
  /// held again from its registry (`Renderer.recoverFromLoss`): its steps,
  /// settings and history are kept. On a new device a new renderer takes
  /// over the old one's steps; the old one is dropped rather than disposed,
  /// since what it held went with the device, and giving it back to a
  /// device that no longer has it is not a call to make. Either way every
  /// node still placed — the application's own, which no reinstall places
  /// again — is told by the renderer (`RenderNode.restored`).
  ///
  /// A borrowed renderer is its owner's to recover, with the same two calls,
  /// and its nodes are told the same way.
  void _recover(Flutter3dEngine engine, {bool sameDevice = false}) {
    if (!engine.ownsRenderer) {
      // A borrowed renderer is its owner's to make again.
      setState(
        () => _failure = Flutter3dViewFailure(
          error: engine._loss ?? 'the device was lost',
        ),
      );
      return;
    }
    final plugins = engine.loop.plugins;
    final enabled = <String>[
      for (final id in plugins.order)
        if (plugins.isEnabled(id)) id,
    ];
    for (final id in enabled.reversed) {
      plugins.disable(id);
    }
    if (sameDevice) {
      final made = engine.renderer.recoverFromLoss();
      for (final failure in made.failed) {
        engine.log.error(
          '${failure.resource.what} could not be made again',
          source: _source,
          error: failure.error,
          stackTrace: failure.stackTrace,
        );
      }
    } else {
      engine._renderer = Renderer.create(
        device: engine.device,
        replacing: engine.renderer,
      );
    }
    // The stages loaded for the old device went with it.
    _materialsAsked.clear();
    for (final id in enabled) {
      plugins.enable(id);
    }
    setState(() => engine._loss = null);
    widget.device.onDeviceRestored?.call(engine);
  }

  /// Whether the view draws on every display refresh.
  bool get _continuous => widget.view.frames == FrameDemand.continuous;

  /// Whether the view draws and steps on every display refresh: it draws
  /// continuously, or something holds it (`Flutter3dEngine.keepDrawing`).
  bool get _everyRefresh => _continuous || (_engine?._holds ?? 0) > 0;

  /// The engine's first hold was taken or its last let go: the ticker runs
  /// while the view draws every refresh, and the frame after the last hold
  /// shows where the last step left the scene.
  void _holdsChanged() {
    if (!mounted || _engine == null) return;
    if (_everyRefresh) {
      _startTicker();
      return;
    }
    _stopTicker();
    _requested();
  }

  /// A frame [Flutter3dEngine.requestFrame] asked for: the view built
  /// again, which draws it, unless the ticker draws one anyway.
  void _requested() {
    if (!mounted || _everyRefresh) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      // Asked while a frame is laid out, where a rebuild cannot be marked:
      // the next one draws it.
      SchedulerBinding.instance.addPostFrameCallback((_) => _requested());
      return;
    }
    setState(() {});
  }

  void _startTicker() {
    // Under a scope, on its one ticker, carried on from where the view's
    // clock stood as a ticker of its own is.
    if (_openedOn?.frames case final frames?) {
      if (_driven == null) {
        _driverBase = null;
        _driven = frames.listen(_drivenTick);
      }
      return;
    }
    _ticker ??= createTicker(_tick);
    if (!_ticker!.isActive) {
      // A ticker counts from nought each time it starts: carry on the one
      // clock the cadence reads from where it stopped, so it neither waits
      // for the old count nor hands the source the time the view was away.
      // The source itself is not reset; a log goes on where it was.
      _ticks = _vsync;
      _ticker!.start();
    }
  }

  void _stopTicker() {
    _ticker?.stop();
    _driven?.cancel();
    _driven = null;
  }

  /// A refresh of the scope's ticker, on the view's own clock.
  void _drivenTick(Duration vsync) {
    final base = _driverBase ??= vsync - _vsync;
    _ticks = Duration.zero;
    _tick(vsync - base);
  }

  /// [settings] at the row [ViewSettings.quality] chose, or as they are
  /// when the view names no controller.
  RenderSettings _atQuality(RenderSettings settings) =>
      widget.view.quality?.apply(settings) ?? settings;

  /// The settings a frame is drawn with: the view's, for a stereo pair
  /// when [eyes] are two or more, at the quality row, with the material
  /// clock.
  RenderSettings _frameSettings(List<CameraView> eyes) => _atQuality(
    eyes.length > 1 ? widget.view.settings.forStereo() : widget.view.settings,
  ).withExtension(MaterialTime.slot, _materialTime);

  /// What the picture was last laid out at, in device pixels.
  (int, int) _drawnPixels = (0, 0);

  /// The frame this view draws through [engine], as
  /// `ext.flutter3d.render.parity` draws it again: the scene through the
  /// views and at the size of the last layout, with the frame's settings.
  /// Null before a layout with pixels, and once [engine] is not the view's.
  ParityFrame? _drawnFrame(Flutter3dEngine engine) {
    final (width, height) = _drawnPixels;
    if (!mounted || !identical(_engine, engine) || width <= 0 || height <= 0) {
      return null;
    }
    final eyes = _xr?.views ?? const <CameraView>[];
    return ParityFrame(
      scene: engine.scene,
      views: eyes.isNotEmpty
          ? eyes
          : widget.view.views ?? <CameraView>[engine.view],
      width: width,
      height: height,
      settings: _frameSettings(eyes),
    );
  }

  /// Feeds a drawn frame to [ViewSettings.quality] with the device's heat.
  /// A held frame drew nothing and took no time, so it says nothing about
  /// the row, and the device is not read for a view without a controller.
  void _recordQuality(FrameResult? result) {
    final quality = widget.view.quality;
    if (quality == null || result == null || result.held) return;
    final passes = result.passes;
    quality.recordFrame(
      _frameMicros(result),
      thermalPressure: DeviceReadings.instance.read().thermalPressure,
      passes: passes.isEmpty ? null : passes,
    );
  }

  void _tick(Duration elapsed) {
    final engine = _engine;
    if (engine == null) return;
    final vsync = _vsync = _ticks + elapsed;
    // A cap of nought or less is none, and a display that says nought hertz
    // does not know its rate: the cadence measures it from the timestamps.
    final cap = _usable(widget.view.frameRateCap);
    // The device is read only when a low-power cap is set, and at most once
    // a second (`DeviceReadings.read`); the lower of the two caps wins.
    final saving = _usable(widget.view.lowPowerFrameRateCap);
    final hertz = View.maybeOf(context)?.display.refreshRate;
    _cadence
      ..cap = saving != null && DeviceReadings.instance.read().lowPower == true
          ? math.min(saving, cap ?? saving)
          : cap
      ..refreshRate = hertz != null && hertz > 0.0 && hertz.isFinite
          ? hertz
          : null;
    if (_paused) {
      // Counted as drawn against a clock that stands still, so the time away
      // is handed to nothing: not to the loop when the view comes back, and
      // not out of a log or a hand-moved clock while nobody watches.
      _cadence.due(vsync, clock: const _StandingStill());
      return;
    }
    // A refresh the cap skips is not drawn, and the next frame drawn asks
    // the source for all the time since the last one. With a session the
    // runtime decides instead: a frame is drawn when it hands one, and
    // brings the gap between its display times.
    final xr = _xr;
    if (xr != null) {
      final begun = xr.beginFrame(engine.loop.input);
      if (begun == null) return;
      // A simulation placed apart steps its own world, so the frame's poses
      // and controls go to it too, before the seconds that step it.
      final placed = _placed;
      if (placed != null) {
        begun.toInputs().forEach(placed.feedExternal);
        placed.feedXrControls(begun.controlReadings);
      }
    }
    final seconds = xr != null
        ? xr.time.elapsed(
            _xrSpan
              ..from = vsync
              ..to = vsync,
          )
        : _cadence.due(vsync);
    if (seconds == null) return;
    _materialTime = MaterialTime(
      seconds: _materialTime.seconds + seconds,
      deltaSeconds: seconds,
      frame: _materialTime.frame + 1,
    );
    final frame = EngineFrame(
      engine: engine,
      frame: FrameInfo(seconds: seconds, result: _drawn),
    );
    _guarded('onBeforeFrame', () => widget.onBeforeFrame?.call(frame));
    final switching = engine.loop.plugins.hasPending;
    _guarded('the loop', () {
      engine.loop.frame(seconds);
      // A simulation placed apart is stepped by the same seconds, so it
      // pauses with the view and runs no faster than the frames.
      _placed?.advance(seconds);
    });
    // A plugin switched on at this step boundary may have brought a model.
    if (switching) _loadPluginMaterials(engine);
    // What an isolate published arrives between frames; what the loop here
    // published, during this one. Either way the widgets hear it once.
    engine._republish();
    _guarded('onFrame', () => widget.onFrame?.call(frame));
    _followCamera(engine);
    final listener = widget.onListenerMoved;
    if (listener != null) {
      final m = engine.camera.sceneMatrix.storage;
      listener(
        ListenerPose(
          position: engine.camera.worldPosition,
          forward: Vector3(-m[8], -m[9], -m[10])..normalize(),
          up: Vector3(m[4], m[5], m[6])..normalize(),
          origin: engine.scene.origin,
        ),
      );
    }
    setState(() {});
  }

  /// Moves the origin to the camera when it has wandered further than
  /// [LoopSettings.originShift] from it — through the loop, whose hooks move
  /// the bodies and, through [Flutter3dEngine._shiftOrigin], the scene.
  /// Rounded to whole metres, as `Scene.rebaseAround` rounds, so a shift
  /// moves nothing by a fraction float32 would round.
  void _followCamera(Flutter3dEngine engine) {
    final beyond = widget.loop.originShift;
    if (beyond == null) return;
    final at = engine.camera.worldPosition;
    if (at.distanceSquaredTo(engine.scene.origin) <= beyond * beyond) return;
    engine.loop.shiftOrigin(
      WorldPosition(
        at.x.roundToDouble(),
        at.y.roundToDouble(),
        at.z.roundToDouble(),
      ),
    );
  }

  void _updatePaused() {
    final paused = !_shown || !_foreground;
    if (paused == _paused) return;
    _paused = paused;
    _engine?.loop.isPaused = paused;
    if (paused && widget.restorationId != null) {
      final save = widget.saveState;
      if (save != null) _saved.value = jsonEncode(save());
    }
    widget.onPausedChanged?.call(paused);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _updatePaused();
    _readScope();
  }

  /// Whether the view's device settings leave the device to a scope.
  bool get _leavesDeviceToScope {
    final options = widget.device;
    return options.device == null &&
        options.renderer == null &&
        options.devices == null;
  }

  /// Reads the scope above, and starts the engine on what it shares when
  /// that is new: its device opened, or a new one after a loss.
  void _readScope() {
    _underScope = _leavesDeviceToScope && Flutter3dScope.isUnder(context);
    if (!_underScope) {
      _scope = null;
      return;
    }
    _scope = Flutter3dScope.maybeOf(context);
    final failure = Flutter3dScope.failureOf(context);
    if (failure != null && !identical(failure, _scopeFailure)) {
      _failure = failure;
    }
    _scopeFailure = failure;
    final scope = _scope;
    if (scope == null || identical(scope, _openedOn)) return;
    if (_engine != null || _failure != null) _restart();
    unawaited(_start());
  }

  /// Lets go of the engine and what drives it, for [dispose] or for a
  /// start on the scope's new device.
  void _teardown() {
    _warmUpStopped = true;
    _warmUpYield?.cancel();
    _warmUpYield = null;
    unawaited(_losses?.cancel());
    unawaited(_errors?.cancel());
    _losses = null;
    _errors = null;
    _stopTicker();
    unawaited(_xr?.close());
    _xr = null;
    unawaited(_placed?.dispose());
    _placed = null;
    if (_engine case final engine?) _showing.release(engine.device, this);
    _engine?._dispose();
    _engine = null;
  }

  /// The engine let go, to be made again on what the scope shares now.
  void _restart() {
    _teardown();
    _warmUpStopped = false;
    _laidOut = false;
    _warmUpWaiting = null;
    _drawn = null;
    _failure = null;
    _materialsAsked.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updatePaused();
  }

  @override
  void didUpdateWidget(Flutter3dView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.time, oldWidget.time)) {
      _cadence.time = widget.time ?? const TimeSource.realTime();
    }
    if (_engine == null) return;
    if (_everyRefresh) {
      _startTicker();
    } else {
      _stopTicker();
    }
  }

  @override
  void dispose() {
    _teardown();
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _ownFocus?.dispose();
    _saved.dispose();
    super.dispose();
  }

  /// [picture] answering a tap through [Flutter3dView.onTap], or as it is
  /// with no handler.
  Widget _withTap(Flutter3dEngine engine, Widget picture) {
    final onTap = widget.onTap;
    if (onTap == null) return picture;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (TapUpDetails details) {
        final tap = engine.hitTest(details.localPosition, kind: details.kind);
        if (tap != null) _guarded('onTap', () => onTap(tap));
      },
      child: picture,
    );
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    final view = widget.view;
    if (failure != null) {
      final error = failure.error;
      return view.errorBuilder?.call(context, failure) ??
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: Text(
                Flutter3dAppLocalizations.of(context).viewDidNotStart(error),
              ),
            ),
          );
    }
    final engine = _engine;
    if (engine == null || engine.loss != null) return view.placeholder;
    final presenter = widget.device.presenter;
    final picture = Focus(
      focusNode: _focus,
      autofocus: widget.autofocus,
      onKeyEvent: (FocusNode node, KeyEvent event) =>
          widget.onKeyEvent?.call(event) ?? KeyEventResult.ignored,
      child: Listener(
        onPointerDown: (_) => _focus.requestFocus(),
        child: _withTap(
          engine,
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final size = constraints.biggest.isFinite
                  ? constraints.biggest
                  : Size.zero;
              engine
                .._size = size
                .._views = view.views
                .._clipping = (view.camera.settings ?? view.settings).clipping;
              final ratio = view.resolution.pixelRatioFor(
                MediaQuery.devicePixelRatioOf(context),
                size,
              );
              final canvas = widget.device.canvasSize;
              final width = canvas.width ?? (size.width * ratio).round();
              final height = canvas.height ?? (size.height * ratio).round();
              _drawnPixels = (width, height);
              if (!_laidOut && width > 0 && height > 0) {
                _laidOut = true;
                if (warmUpWaitsForPresent) {
                  // In a browser, once the first frame drawn is on screen.
                  _warmUpWaiting = (width, height);
                } else {
                  // After this frame: the warm-up's first slice is not this
                  // frame's work.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && identical(_engine, engine)) {
                      _warmUp(engine, width, height);
                    }
                  });
                }
              }
              // A session's eyes, once its first frame has placed them; the
              // view's own until then.
              final eyes = _xr?.views ?? const <CameraView>[];
              final views = eyes.isNotEmpty ? eyes : view.views;
              return SceneSurface(
                renderer: engine.renderer,
                scene: engine.scene,
                view: views?.first ?? engine.view,
                moreViews: views?.skip(1).toList() ?? const <CameraView>[],
                settings: () => _frameSettings(eyes),
                onBeforeDraw: () {
                  // Every frame rather than once, so a rebuild with another
                  // pacing reaches the renderer on the next frame.
                  if (widget.view.pacing case final pacing?) {
                    engine.renderer.pacing = pacing;
                  }
                },
                onFrameDrawn: (FrameInfo frame) {
                  _drawn = frame.result;
                  if (_warmUpWaiting case (final int w, final int h)) {
                    _warmUpWaiting = null;
                    afterPresented(() {
                      if (mounted && identical(_engine, engine)) {
                        _warmUp(engine, w, h);
                      }
                    });
                  }
                  _recordQuality(frame.result);
                  final xr = _xr;
                  if (xr != null) unawaited(xr.endFrame());
                },
                presentFrame:
                    presenter ??
                    (
                      GraphicsDevice device,
                      TextureHandle frame, {
                      BoxFit fit = BoxFit.fill,
                      FilterQuality quality = FilterQuality.none,
                    }) => presentFrame(
                      device,
                      frame,
                      fit: fit,
                      quality: quality,
                      registry: engine.devices,
                    ),
                pixelRatio: ratio,
                // A session's frame is as large as its swapchain's views,
                // whatever the widget's size: the picture on the screen is
                // a mirror, and the headset's image is copied whole.
                canvasSize: _xr?.frameSize ?? canvas,
              );
            },
          ),
        ),
      ),
    );
    if (engine.backendRefusals.isEmpty ||
        !widget.device.fallbackBanner ||
        _bannerClosed) {
      return picture;
    }
    return Stack(
      textDirection: TextDirection.ltr,
      children: <Widget>[
        Positioned.fill(child: picture),
        Positioned(
          left: 0,
          top: 0,
          right: 0,
          child: _FallbackBanner(
            device: engine.device,
            onClose: () => setState(() => _bannerClosed = true),
          ),
        ),
      ],
    );
  }
}

/// What a [Flutter3dView] shows over its picture when the backend it
/// preferred would not start and another one draws: which one, and how to
/// get the GPU back. Closed by a tap on its cross.
final class _FallbackBanner extends StatelessWidget {
  const _FallbackBanner({required this.device, required this.onClose});

  final GraphicsDevice device;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final words = Flutter3dAppLocalizations.of(context);
    const foreground = Color(0xFFFFFFFF);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xCC8A4B00),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  fallbackNotice(words, device),
                  style: const TextStyle(color: foreground, fontSize: 13),
                ),
              ),
              Semantics(
                button: true,
                label: words.close,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      '✕',
                      style: TextStyle(color: foreground, fontSize: 16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A particle system an engine moves with its scene's origin: the system's
/// registration on the scene drawn now, and how many
/// [Flutter3dEngine.carryWithOrigin] registrations hold it.
final class _Follower {
  _Follower(this.onScene);

  Registration onScene;
  int holders = 0;
}

/// [cap] as a cadence takes it: null for nought, less, or not finite.
double? _usable(double? cap) =>
    cap != null && cap > 0.0 && cap.isFinite ? cap : null;

/// What a frame of [result] took, for `AdaptiveQuality.recordFrame`: the
/// passes' GPU time where the device measured every pass that ran, which is
/// the cost the rows are tables of, and otherwise the renderer's own time on
/// the thread.
int _frameMicros(FrameResult result) {
  final ran = result.passes.where((FramePass pass) => pass.active).toList();
  return ran.isNotEmpty && ran.every((FramePass pass) => pass.gpuMicros != null)
      ? ran.fold(0, (int sum, FramePass pass) => sum + pass.gpuMicros!)
      : result.cpuMicros;
}

/// The clock a paused view counts its refreshes against: no time passes.
final class _StandingStill extends TimeSource {
  const _StandingStill();

  @override
  double elapsed(FrameSpan span) => 0.0;
}

/// What the warm-up's zone hands out once the view has gone: a timer that
/// never fires, so the slice after it never runs.
final class _StoppedTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}
